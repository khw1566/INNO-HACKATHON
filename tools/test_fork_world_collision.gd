extends SceneTree
## --headless --fixed-fps 60 --script res://tools/test_fork_world_collision.gd
## 포크·운반 화물이 정적 지형(트럭 적재함 높이의 벽)을 뚫지 않는지.

const TestDrive := preload("res://tools/test_a2_common.gd")
const Pallets := preload("res://scripts/map/pallet_builder.gd")
const PropBuilder := preload("res://scripts/map/prop_builder.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var test := TestDrive.new(self)
	await _loaded_into_wall(test)
	await _empty_forks_into_wall(test)
	test.finish("test_fork_world_collision")


## 바닥에서 떠 있는 벽(y 0.6~3.0): 차체·마스트보다 화물이 먼저 닿는다.
func _wall(test: RefCounted, z: float, y0 := 0.6) -> void:
	var h := 3.0 - y0
	PropBuilder.static_boxes(test.world, "Wall", Contracts.LAYER_BUILDING,
		[[Vector3(0, y0 + h * 0.5, z + 0.15), Vector3(4.0, h, 0.3)]])


func _drive_into(test: RefCounted, seconds: float) -> void:
	test.input.direction = 1
	test.input.service_brake = 0.0
	test.input.throttle = 0.6
	await test.ticks(int(seconds * 60))
	test.input.throttle = 0.0
	test.input.service_brake = 1.0
	await test.ticks(30)


func _loaded_into_wall(test: RefCounted) -> void:
	test.setup_world(Transform3D.IDENTITY, true)
	var pallet := Pallets.build("boxes", "test_pallet")
	pallet.position = Vector3(0.0, 0.015, 4.55)
	test.world.add_child(pallet)
	await test.ticks(90)
	await test.start_engine()
	test.input.throttle = 0.35
	for i in 520:
		if test.vehicle.position.z >= 2.90:
			break
		await physics_frame
	test.input.throttle = 0.0
	test.input.service_brake = 1.0
	await test.ticks(65)
	test.input.lift = 1.0
	for i in 110:
		if test.state().load_attached:
			break
		await physics_frame
	await test.ticks(40)
	test.input.lift = 0.0
	test.check(test.state().load_attached, "pallet picked up")
	var wall_z := pallet.global_position.z + Pallets.PALLET_SIZE.z * 0.5 + 0.8
	_wall(test, wall_z)
	await test.ticks(2)
	await _drive_into(test, 4.0)
	# 벽 아랫면(0.6 m)보다 낮은 팔레트 갑판은 벽 밑으로 들어갈 수 있다. 상자 앞면으로 잰다.
	var cargo_front := pallet.global_position.z + 0.5
	var pen := cargo_front - wall_z
	test.check(pen < 0.05, "loaded pallet stops at the wall (penetration %.3f m)" % pen)
	test.check(test.state().load_attached or pallet.global_position.z < wall_z,
		"pallet stays on the near side of the wall")
	test.check(not test.vehicle.tipped and test.vehicle.global_basis.y.y > 0.95, "vehicle stays upright")
	test.world.queue_free()
	await process_frame


func _empty_forks_into_wall(test: RefCounted) -> void:
	test.setup_world(Transform3D.IDENTITY, true)
	await test.ticks(90)
	await test.start_engine()
	test.input.lift = 1.0
	await test.ticks(40)
	test.input.lift = 0.0
	var tip: Node3D = test.vehicle._fork_tip
	var wall_z := tip.global_position.z + 0.8
	# 포크 높이에만 걸치는 얇은 띠(차체·마스트는 아래·뒤라 닿지 않음)
	var y := tip.global_position.y
	PropBuilder.static_boxes(test.world, "Beam", Contracts.LAYER_WORLD,
		[[Vector3(0, y, wall_z + 0.15), Vector3(4.0, 0.25, 0.3)]])
	await test.ticks(2)
	await _drive_into(test, 3.0)
	var pen: float = tip.global_position.z - wall_z
	test.check(pen < 0.05, "empty fork tips stop at a beam (penetration %.3f m)" % pen)
	test.world.queue_free()
	await process_frame
