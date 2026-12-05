extends RefCounted
## A2 헤드리스 검사 공용 도우미: 평면 바닥, 차량 생성, 입력 덮어쓰기, 시동 절차.

const VEHICLE := "res://scenes/forklift_vehicle.tscn"

var tree: SceneTree
var world: Node3D
var vehicle: RigidBody3D
var input := Contracts.InputState.new()
var failures: PackedStringArray = []


func _init(t: SceneTree) -> void:
	tree = t


func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok  ", what)
	else:
		failures.append(what)
		printerr("  FAIL ", what)


## 60×60 m 바닥(레이어 1+7)과 차량. 차량은 xf 위치(앞액슬 지면점).
func setup_world(xf := Transform3D.IDENTITY, real_rig := false, floor_enabled := true) -> void:
	world = Node3D.new()
	world.name = "TestWorld"
	tree.root.add_child(world)
	tree.current_scene = world
	var floor_body := StaticBody3D.new()
	floor_body.name = "Floor"
	floor_body.collision_layer = Contracts.LAYER_WORLD | Contracts.LAYER_DRIVE
	floor_body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 0.2, 200)
	cs.shape = box
	cs.position = Vector3(0, -0.1, 0)
	floor_body.add_child(cs)
	if floor_enabled:
		world.add_child(floor_body)
	else:
		floor_body.free()
	vehicle = (load(VEHICLE) as PackedScene).instantiate()
	if real_rig:
		vehicle.visual_scene = load("res://assets/forklift/forklift.tscn")
		vehicle.visual_lift_min = 0.03
	vehicle.transform = xf
	world.add_child(vehicle)
	input = Contracts.InputState.new()
	vehicle.set_input_override(input)


func ticks(n: int) -> void:
	for i in n:
		await tree.physics_frame


## 시동 → 벨트 → 전진 선택 → 주차 해제.
func start_engine(direction := 1) -> void:
	input.key_state = Contracts.KEY_START
	input.direction = 0
	input.parking_brake = true
	input.seat_belt = true
	await ticks(2)
	input.key_state = Contracts.KEY_ON
	await ticks(1)
	input.direction = direction
	input.parking_brake = false
	await ticks(1)


func state() -> Contracts.VehicleState:
	return vehicle.get_state()


func finish(test_name: String) -> void:
	if failures.is_empty():
		print("[%s] PASS" % test_name)
		tree.quit(0)
	else:
		printerr("[%s] FAIL %d: %s" % [test_name, failures.size(), ", ".join(failures)])
		tree.quit(1)
