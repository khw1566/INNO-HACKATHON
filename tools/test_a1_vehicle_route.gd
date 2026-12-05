extends SceneTree
## A2 차량에 게임 입력을 주입해 진입로, 양쪽 창고 통로, 트럭 적재를 검사한다.
## godot --headless --path game --fixed-fps 60 --script res://tools/test_a1_vehicle_route.gd

const MAP := preload("res://scenes/factory_map.tscn")
const PALLET := preload("res://scripts/map/pallet_builder.gd")
const MAIN_PATH := "res://scenes/main.tscn"

var _map: Node3D
var _vehicle: RigidBody3D
var _vehicle_scene: PackedScene
var _visual_scene: PackedScene
var _visual_lift_min := 0.0
var _input := Contracts.InputState.new()
var _delivered_slot := ""
var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main := (load(MAIN_PATH) as PackedScene).instantiate()
	var configured_vehicle := main.get_node("Forklift")
	_vehicle_scene = load(configured_vehicle.scene_file_path) as PackedScene
	_visual_scene = configured_vehicle.visual_scene
	_visual_lift_min = configured_vehicle.visual_lift_min
	main.free()
	print("vehicle visual: ", _visual_scene.resource_path if _visual_scene else "default")
	_map = MAP.instantiate()
	_map.auto_spawn_cargo = false
	root.add_child(_map)
	current_scene = _map
	var clock := root.get_node("SimClock")
	clock.reset()
	root.get_node("EventBus").load_event.connect(_on_load_event)
	await _spawn_vehicle(Vector3(-18.0, _map.ROAD_Y, 23.0), Vector3.RIGHT)
	var t0: int = clock.tick
	var climbed := await _drive_to(Vector3(2.0, 0.0, 23.0), Vector3.RIGHT, 1.0)
	var ramp_ok := climbed and absf(_vehicle.position.y) < 0.08 and absf(_vehicle.position.z - 23.0) < 0.35
	_check(ramp_ok, "진입로 주행 %.2f초, 차량 위치 %s" % [(clock.tick - t0) / 60.0, _vehicle.position])
	for x: float in _map.SHUTTERS_X:
		await _spawn_vehicle(Vector3(x, 0.0, 16.0), Vector3.FORWARD)
		var entered := await _drive_to(Vector3(x, 0.0, 2.0), Vector3.FORWARD, 0.7)
		_check(entered and absf(_vehicle.position.x - x) < 0.25, "셔터·랙 통로 X=%.0f, 차량 위치 %s" % [x, _vehicle.position])
	await _load_truck()
	print("PASS test_a1_vehicle_route" if _failures.is_empty() else "FAIL test_a1_vehicle_route")
	quit(0 if _failures.is_empty() else 1)


func _spawn_vehicle(pos: Vector3, forward: Vector3) -> void:
	if is_instance_valid(_vehicle):
		_vehicle.queue_free()
		await process_frame
	_vehicle = _vehicle_scene.instantiate()
	_vehicle.visual_scene = _visual_scene
	_vehicle.visual_lift_min = _visual_lift_min
	_input = Contracts.InputState.new()
	_vehicle.transform = Transform3D(Basis.looking_at(forward, Vector3.UP, true), pos)
	_map.add_child(_vehicle)
	_vehicle.set_input_override(_input)
	_input.parking_brake = true
	_input.seat_belt = true
	await _steps(60)
	_input.key_state = Contracts.KEY_START
	await _steps(2)
	_input.key_state = Contracts.KEY_ON
	_input.direction = 1
	_input.parking_brake = false
	await _steps(2)


func _drive_to(target: Vector3, forward: Vector3, max_throttle: float, direction := 1) -> bool:
	_input.direction = direction
	for tick in 1200:
		var remaining := (target - _vehicle.position).dot(forward)
		var speed := _vehicle.linear_velocity.dot(forward)
		var stopping_distance := maxf(speed, 0.0) ** 2 / 2.5
		var brake := remaining < maxf(0.03, stopping_distance)
		_input.throttle = 0.0 if brake else clampf(remaining * 0.8, 0.2, max_throttle)
		_input.service_brake = 1.0 if brake else 0.0
		if remaining < 0.08 and absf(speed) < 0.05:
			return remaining > -0.3
		await physics_frame
	_input.throttle = 0.0
	_input.service_brake = 1.0
	return false


func _load_truck() -> void:
	var slot: Marker3D
	for marker: Marker3D in _map.get_slots("truck_bay"):
		if marker.get_meta("slot_id") == "truck_n2":
			slot = marker
			break
	if slot == null:
		_check(false, "트럭 근거리 슬롯 truck_n2")
		return
	var origin := Vector3(slot.global_position.x, 0.0, 24.0)
	var pallet := PALLET.build("boxes", "a1_integration")
	pallet.position = origin + Vector3.UP * 0.005
	_map.add_child(pallet)
	await _spawn_vehicle(origin - Vector3.BACK * 4.0, Vector3.BACK)
	var pick_at := origin - Vector3.BACK * 1.4
	var approached := await _drive_to(pick_at, Vector3.BACK, 0.35)
	_input.lift = 1.0
	for tick in 65:
		await physics_frame
		if _vehicle.get_state().load_attached:
			break
	var picked: bool = _vehicle.get_state().load_attached
	_check(approached and picked, "팔레트 집기, 차축 Z=%.3f, 팔레트 Z=%.3f" % [_vehicle.position.z, pallet.position.z])
	if not picked:
		return
	for tick in 300:
		await physics_frame
		if pallet.position.y > slot.global_position.y + 0.09:
			break
	_input.lift = 0.0
	var raised_y := pallet.position.y
	_check(raised_y > slot.global_position.y + 0.05, "적재함 위까지 팔레트 상승 %.3f m" % raised_y)
	var target := slot.global_position - (pallet.global_position - _vehicle.global_position)
	var aligned := await _drive_to(target, Vector3.BACK, 0.5)
	_input.lift = -1.0
	for tick in 90:
		await physics_frame
		if not _vehicle.get_state().load_attached:
			break
	# 분리 직후에는 포크가 아직 포켓 천장과 닿으므로, 빼기 전에 조금 더 내린다.
	await _steps(8)
	_input.lift = 0.0
	var reverse_target := _vehicle.global_position - Vector3.BACK * 1.8
	var withdrawn := await _drive_to(reverse_target, Vector3.FORWARD, 0.3, -1)
	await _steps(60)
	var error := pallet.global_position - slot.global_position
	_check(aligned and withdrawn and _delivered_slot == "truck_n2" and absf(error.y) < 0.03 and Vector2(error.x, error.z).length() < 0.25,
		"트럭 슬롯 적재 %s, 슬롯 기준 오차 %s" % [_delivered_slot, error])


func _steps(n: int) -> void:
	for tick in n:
		await physics_frame


func _on_load_event(data: Dictionary) -> void:
	if data.get("kind") == "delivered":
		_delivered_slot = str(data.get("slot_id", ""))


func _check(ok: bool, label: String) -> void:
	if ok:
		print("OK   ", label)
	else:
		_failures.append(label)
		printerr("FAIL ", label)
