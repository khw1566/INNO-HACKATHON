extends SceneTree
## --headless --fixed-fps 60 --script res://tools/test_a2_pallet.gd

const TestDrive := preload("res://tools/test_a2_common.gd")
const Pallets := preload("res://scripts/map/pallet_builder.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var test := TestDrive.new(self)
	for real_rig in [false, true]:
		print("  rig: ", "real" if real_rig else "placeholder")
		await _transport(test, real_rig)
	print("  rig: real, cargo: drums")
	await _transport(test, true, "drums")
	test.finish("test_a2_pallet")


func _transport(test: RefCounted, real_rig: bool, cargo_type := "boxes") -> void:
	test.setup_world(Transform3D.IDENTITY, real_rig)
	var pallet := Pallets.build(cargo_type, "test_pallet")
	pallet.position = Vector3(0.0, 0.015, 4.55)
	test.world.add_child(pallet)
	var events: Array[String] = []
	var on_load := func(e: Dictionary) -> void:
		if e.get("load_id") == "test_pallet":
			events.append(str(e["kind"]))
	var bus := root.get_node("EventBus")
	bus.load_event.connect(on_load)
	await test.ticks(90)
	await test.start_engine()
	var ground_y := pallet.position.y

	test.input.throttle = 0.35
	for i in 520:
		if test.vehicle.position.z >= 2.90:
			break
		await physics_frame
	test.input.throttle = 0.0
	test.input.service_brake = 1.0
	await test.ticks(65)
	test.check(test.vehicle.position.z > 2.8, "approach from 3 m away")
	test.input.lift = 1.0
	for i in 110:
		if test.state().load_attached:
			break
		await physics_frame
	test.input.lift = 0.0
	await test.ticks(12)
	test.check(test.state().load_attached and pallet.freeze, "both forks pick up the A1 pallet")
	test.check(is_equal_approx(test.vehicle.mass, 2600.0 + pallet.mass), "payload adds to vehicle mass")

	test.input.lift = 1.0
	await test.ticks(44)
	test.input.lift = 0.0
	test.check(pallet.position.y > ground_y + 0.20, "pallet lifted clear of the floor")
	if cargo_type == "drums":
		await _check_loaded_turn(test)
	var start_z: float = test.vehicle.position.z
	test.input.direction = -1
	test.input.service_brake = 0.0
	test.input.throttle = 0.45
	for i in 420:
		if test.vehicle.position.z <= start_z - 2.0:
			break
		await physics_frame
	test.input.throttle = 0.0
	test.input.service_brake = 1.0
	await test.ticks(90)
	test.check(test.vehicle.position.z <= start_z - 2.0 and test.state().load_attached,
		"reverse 2 m with pallet attached")
	test.input.lift = -1.0
	await test.ticks(120)
	test.check(not test.state().load_attached and not pallet.freeze, "lower until supported and release")
	test.check(absf(pallet.position.y - ground_y) < 0.04 and is_equal_approx(test.vehicle.mass, 2600.0),
		"pallet rests on floor and vehicle mass resets")
	test.check(events == ["picked", "dropped"], "one picked and one dropped event: %s" % [events])
	bus.load_event.disconnect(on_load)
	test.world.queue_free()
	await process_frame


func _check_loaded_turn(test: RefCounted) -> void:
	var truck: RigidBody3D = test.vehicle
	var heading := truck.global_basis.z
	test.input.gear = Contracts.START_GEAR
	test.input.service_brake = 0.0
	test.input.throttle = 1.0
	await test.ticks(120)
	test.check(test.state().speed_kmh >= 4.0,
		"heavy load accelerates in the default gear (%.2f km/h after 2 s)" % test.state().speed_kmh)
	test.input.steer = 0.65
	await test.ticks(60)
	var angle := rad_to_deg(heading.signed_angle_to(truck.global_basis.z, Vector3.UP))
	test.check(angle >= 12.0 and test.state().load_attached and not truck.tipped,
		"heavy load follows the steering input (%.1f° in 1 s)" % angle)
	test.input.steer = 0.0
	test.input.throttle = 0.0
	test.input.service_brake = 1.0
	await test.ticks(100)
