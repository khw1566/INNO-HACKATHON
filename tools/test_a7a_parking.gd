extends SceneTree
## A7 에이전트 A · E05 주차 브레이크 미체결 하차 및 차량 밀림, 마스트 최상단 위치(E01·E06 공통).
## godot --headless --path game --fixed-fps 60 --script res://tools/test_a7a_parking.gd

const TestDrive := preload("res://tools/test_a2_common.gd")

const SLOPE_DEG := 6.0

var hazards: Array[Dictionary] = []
var collisions: Array[Dictionary] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var bus := root.get_node("EventBus")
	bus.hazard_started.connect(func(e: Dictionary) -> void:
		e["phase"] = "started"
		hazards.append(e))
	bus.hazard_resolved.connect(func(e: Dictionary) -> void:
		e["phase"] = "resolved"
		hazards.append(e))
	bus.collision.connect(func(e: Dictionary) -> void: collisions.append(e))
	var test := TestDrive.new(self)
	print("E05 · 하차 후 차량 밀림")
	await _e05(test, "slope_brake_off_wall", true, false, true)
	await _e05(test, "flat_brake_off", false, false, false)
	await _e05(test, "slope_brake_on", true, true, false)
	await _e05_recover(test)
	print("마스트 최상단 위치")
	await _mast(test)
	test.finish("test_a7a_parking")


func _slope(world: Node3D) -> void:
	var body := StaticBody3D.new()
	body.name = "Slope"
	body.collision_layer = Contracts.LAYER_WORLD | Contracts.LAYER_DRIVE
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(60, 0.2, 200)
	cs.shape = box
	body.add_child(cs)
	var b := Basis(Vector3.RIGHT, deg_to_rad(SLOPE_DEG))
	body.transform = Transform3D(b, -b.y * 0.1)
	world.add_child(body)


func _wall(world: Node3D, pos: Vector3, size: Vector3, basis := Basis.IDENTITY, entity := "wall") -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = entity
	body.set_meta("entity_id", entity)
	body.collision_layer = Contracts.LAYER_BUILDING
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	body.add_child(cs)
	body.transform = Transform3D(basis, pos)
	world.add_child(body)
	return body


func _setup(test: RefCounted, on_slope: bool) -> void:
	hazards.clear()
	collisions.clear()
	var b := Basis(Vector3.RIGHT, deg_to_rad(SLOPE_DEG)) if on_slope else Basis.IDENTITY
	test.setup_world(Transform3D(b, Vector3(0, 0.02, 0)), true, not on_slope)
	if on_slope:
		_slope(test.world)
	test.input.parking_brake = true
	await test.ticks(60)
	await test.start_engine()
	# 시동 후 중립 + 주차 체결로 정지 상태를 만든다.
	test.input.direction = 0
	test.input.parking_brake = true
	test.input.service_brake = 1.0
	await test.ticks(60)
	test.input.service_brake = 0.0


func _rollaway(phase: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e in hazards:
		if e.get("type") == "vehicle_rollaway" and e.get("phase") == phase:
			out.append(e)
	return out


func _e05(test: RefCounted, label: String, on_slope: bool, parking: bool, wall: bool) -> void:
	await _setup(test, on_slope)
	var truck: RigidBody3D = test.vehicle
	if wall:
		var down := Basis(Vector3.RIGHT, deg_to_rad(SLOPE_DEG))
		_wall(test.world, truck.global_position + down.z * 6.5 + down.y * 0.8, Vector3(6, 1.6, 0.4), down, "dock_wall")
	test.input.parking_brake = parking
	await test.ticks(2)
	var start := truck.global_position
	truck.exit_vehicle()
	# 하차 뒤 운전자 입력은 무시돼야 한다.
	test.input.throttle = 1.0
	test.input.parking_brake = true
	await test.ticks(2)
	test.check(truck.is_exited() and not truck.get_state().seated, "E05 %s driver is out (seated=false)" % label)
	test.check(truck.last_input.throttle == 0.0 and truck.last_input.parking_brake == parking,
		"E05 %s controls frozen at exit" % label)
	for i in 600:
		await physics_frame
		if not _rollaway("resolved").is_empty():
			break
	var moved := Vector2(truck.global_position.x - start.x, truck.global_position.z - start.z).length()
	var started := _rollaway("started")
	var resolved := _rollaway("resolved")
	print("  %s: moved %.2f m, started %d, resolved %d, collisions %d" % [label, moved, started.size(),
		resolved.size(), collisions.size()])
	if label == "slope_brake_off_wall":
		test.check(started.size() == 1 and started[0].get("event_id") == "E05"
			and started[0].get("cause") == "parking_brake_off_exit"
			and started[0]["exit_flags"].get("parking_brake") == false, "E05 rollaway starts with exit cause")
		test.check(resolved.size() == 1 and resolved[0].get("outcome") == "collided"
			and "dock_wall" in resolved[0].get("collision_ids", []), "E05 rollaway ends against the wall (collided)")
		if started.size() == 1 and resolved.size() == 1:
			test.check(int(started[0]["tick"]) > int(started[0]["exit_tick"]) and int(resolved[0]["tick"]) > int(started[0]["tick"])
				and started[0].get("target_id") == "forklift_player", "E05 ticks ordered exit < start < resolve with target id")
			test.check(float(resolved[0].get("distance_m", 0.0)) > 3.0 and float(resolved[0].get("max_speed_kmh", 0.0)) > 3.0,
				"E05 records distance %.2f m and max speed %.2f km/h" % [resolved[0].get("distance_m", 0.0), resolved[0].get("max_speed_kmh", 0.0)])
	else:
		test.check(moved < 0.08 and started.is_empty(), "E05 %s vehicle does not move, no accident" % label)
	test.world.queue_free()
	await process_frame


func _e05_recover(test: RefCounted) -> void:
	await _setup(test, true)
	var truck: RigidBody3D = test.vehicle
	test.input.parking_brake = false
	await test.ticks(2)
	truck.exit_vehicle()
	for i in 300:
		await physics_frame
		if not _rollaway("started").is_empty():
			break
	test.check(_rollaway("started").size() == 1, "E05 recover: rollaway started")
	await test.ticks(20)
	truck.enter_vehicle()
	test.input.throttle = 0.0
	test.input.service_brake = 1.0
	test.input.parking_brake = true
	for i in 300:
		await physics_frame
		if not _rollaway("resolved").is_empty():
			break
	var resolved := _rollaway("resolved")
	test.check(truck.get_state().seated and resolved.size() == 1 and resolved[0].get("result") == "driver_recovered"
		and resolved[0].get("outcome") == "ignored", "E05 recover: driver re-enters and stops it (no safe-outcome bonus)")
	test.world.queue_free()
	await process_frame


func _mast(test: RefCounted) -> void:
	test.setup_world(Transform3D.IDENTITY, true)
	var truck: RigidBody3D = test.vehicle
	await test.ticks(30)
	var low: Vector3 = truck.mast_top_global()
	var low_h := low.y - truck.global_position.y
	truck.hydraulics.reset(1.0)
	await test.ticks(3)
	var high: Vector3 = truck.mast_top_global()
	var rise := high.y - low.y
	truck.hydraulics.reset(1.0, -1.0)
	await test.ticks(3)
	var tilted: Vector3 = truck.mast_top_global()
	print("  mast top: lift0 %.3f m, lift1 rise %.3f m, forward tilt dz %+.3f m, fork tip %.3f m" % [low_h, rise,
		tilted.z - high.z, truck.get_state().fork_tip_height])
	test.check(low_h > 1.7 and low_h < 2.4, "mast top at lift 0 is %.2f m above ground" % low_h)
	test.check(rise > 0.55 and rise < 0.85, "mast top rises with the inner mast at lift 1 (%.2f m)" % rise)
	test.check(tilted.z - high.z > 0.15, "forward tilt moves the mast top forward")
	var info: Dictionary = truck.mast_top_info()
	test.check(info.has("mast_top") and info.has("overhead_height") and truck.mast_top_corners().size() == 2,
		"mast_top_info / corners available")
	# 상단 감지: 리프트 0으로는 지나가고, 리프트 1에서는 보에 닿는다.
	truck.hydraulics.reset(0.0)
	await test.ticks(3)
	var beam_bottom := truck.global_position.y + low_h + 0.25
	_wall(test.world, Vector3(0, beam_bottom + 0.2, 3.0), Vector3(4, 0.4, 0.3), Basis.IDENTITY, "door_header")
	var contacts: Array = []
	truck.mast_top_contact.connect(func(other: Node, info2: Dictionary) -> void: contacts.append([other.name, info2]))
	await test.start_engine()
	test.input.throttle = 0.4
	for i in 300:
		await physics_frame
		if truck.global_position.z > 3.5:
			break
	test.check(contacts.is_empty() and truck.global_position.z > 3.0, "lift 0 passes under the header without mast contact")
	test.input.throttle = 0.0
	test.input.service_brake = 1.0
	await test.ticks(60)
	# 뒤로 빠진 뒤 마스트를 올리고 다시 진입.
	test.input.service_brake = 0.0
	test.input.direction = -1
	test.input.throttle = 0.5
	for i in 600:
		await physics_frame
		if truck.global_position.z < -0.5:
			break
	test.input.throttle = 0.0
	test.input.service_brake = 1.0
	await test.ticks(80)
	truck.hydraulics.reset(1.0)
	test.input.service_brake = 0.0
	test.input.direction = 1
	test.input.throttle = 0.4
	for i in 400:
		await physics_frame
		if not contacts.is_empty():
			break
	print("  header contacts: ", contacts.size(), " ", contacts[0][1] if not contacts.is_empty() else {})
	test.check(not contacts.is_empty() and contacts[0][0] == "door_header"
		and float(contacts[0][1].get("height", 0.0)) > beam_bottom - truck.global_position.y,
		"raised mast reports mast_top_contact on the header")
	test.world.queue_free()
	await process_frame
