extends SceneTree
## --headless --fixed-fps 60 --script res://tools/test_a2_ramp.gd

const TestDrive := preload("res://tools/test_a2_common.gd")
const Pallets := preload("res://scripts/map/pallet_builder.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var test := TestDrive.new(self)
	for loaded in [false, true]:
		await _round_trip(test, loaded)
	test.finish("test_a2_ramp")


func _round_trip(test: RefCounted, loaded: bool) -> void:
	const ROAD_START := -18.0
	const LANE_Z := 23.0
	var pose := Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(ROAD_START, -0.6, LANE_Z))
	test.setup_world(pose, true, false)
	var map: Node3D = load("res://scenes/factory_map.tscn").instantiate()
	map.auto_spawn_cargo = false
	test.world.add_child(map)
	await test.ticks(80)
	await test.start_engine()
	var truck: RigidBody3D = test.vehicle
	if loaded:
		var pallet := Pallets.build("drums", "ramp_load")
		pallet.position = truck.to_global(Vector3(0.0, 0.25, 1.0))
		truck.hydraulics.reset(0.14)
		await test.ticks(5)
		test.world.add_child(pallet)
		truck.load_model._attach(pallet)
	var label := "loaded" if loaded else "unloaded"
	test.input.throttle = 0.75
	for i in 780:
		if truck.position.x >= 2.0:
			break
		await physics_frame
	test.check(truck.position.x >= 2.0 and absf(truck.position.y) < 0.14, "%s climbs to yard: %s" % [label, truck.position])
	test.input.throttle = 0.0
	test.input.service_brake = 1.0
	for i in 260:
		if absf(test.state().speed_kmh) < 0.15:
			break
		await physics_frame
	test.check(absf(test.state().speed_kmh) < 0.15, "%s stops before selecting reverse at %.2f km/h" % [label, test.state().speed_kmh])
	test.input.direction = -1
	test.input.service_brake = 0.0
	test.input.throttle = 0.65
	for i in 1400:
		if truck.position.x <= -16.0:
			break
		await physics_frame
	test.check(truck.position.x <= -16.0 and absf(truck.position.y + 0.6) < 0.14,
		"%s descends to road: %s, %+.2f km/h, direction %d (%s)" % [label, truck.position,
			test.state().speed_kmh, test.state().direction, test.state().interlock_reason])
	test.check(absf(truck.position.z - LANE_Z) < 0.45 and not truck.tipped, "%s stays in lane without tipping" % label)
	if loaded:
		test.check(truck.load_model.is_attached(), "pallet stays attached throughout the ramp")
	test.world.queue_free()
	await process_frame
