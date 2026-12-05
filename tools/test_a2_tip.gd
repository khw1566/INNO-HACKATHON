extends SceneTree
## --headless --fixed-fps 60 --script res://tools/test_a2_tip.gd

const TestDrive := preload("res://tools/test_a2_common.gd")
const Pallets := preload("res://scripts/map/pallet_builder.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var test := TestDrive.new(self)
	for lift_height in [0.10, 1.20]:
		await _turn(test, lift_height)
		test.world.queue_free()
		await process_frame
	for steer in [-1.0, 1.0]:
		await _high_speed_turn(test, steer)
		test.world.queue_free()
		await process_frame
	test.finish("test_a2_tip")


func _turn(test, lift_height: float) -> void:
	test.setup_world(Transform3D.IDENTITY, true)
	var truck: RigidBody3D = test.vehicle
	var pallet := Pallets.build("drums", "tip_load")
	pallet.mass = 1000.0
	pallet.set_meta("mass_kg", pallet.mass)
	var events: Array[Dictionary] = []
	var on_tip := func(event: Dictionary) -> void: events.append(event)
	var bus := root.get_node("EventBus")
	bus.tip_over.connect(on_tip)
	await test.ticks(75)
	await test.start_engine()
	var lift := lift_height / (2.0 * VehicleParams.LIFT_STAGE_TRAVEL)
	truck.hydraulics.reset(lift)
	await test.ticks(3)
	pallet.position = truck.to_global(Vector3(0.0, lift_height, 1.00))
	test.world.add_child(pallet)
	truck.load_model._attach(pallet)
	test.input.throttle = 0.50
	for i in 420:
		if test.state().speed_kmh >= 8.0 or truck.tipped:
			break
		await physics_frame
	test.check(test.state().speed_kmh >= 8.0 and not truck.tipped, "reach 8 km/h at %.2f m" % lift_height)
	test.input.steer = 1.0
	await test.ticks(110)
	if lift_height < 0.5:
		test.check(not truck.tipped and events.is_empty() and truck.load_model.is_attached(), "low load stays stable")
	else:
		test.check(truck.tipped and events.size() == 1, "raised load tips once")
		test.check(not truck.load_model.is_attached() and not pallet.freeze, "tip releases pallet")
		test.check(events.size() == 1 and is_equal_approx(float(events[0]["load_mass"]), 1000.0),
			"tip event reports the load before release")
		await test.ticks(420)
		test.check(truck.tip_lock, "tip locks after the rollover viewing window")
	bus.tip_over.disconnect(on_tip)


func _high_speed_turn(test, steer: float) -> void:
	var config := root.get_node("GameConfig")
	config.set_difficulty("easy" if steer < 0.0 else "hard")
	test.setup_world(Transform3D.IDENTITY, true)
	var truck: RigidBody3D = test.vehicle
	var events: Array[Dictionary] = []
	var on_tip := func(event: Dictionary) -> void: events.append(event)
	var bus := root.get_node("EventBus")
	bus.tip_over.connect(on_tip)
	await test.ticks(60)
	await test.start_engine()
	test.input.gear = 3
	test.input.lift = 1.0
	test.input.throttle = 1.0
	for tick in 660:
		var height: float = test.state().fork_tip_height - truck.global_position.y
		if height >= 1.24:
			test.input.lift = 0.0
		if test.input.lift == 0.0 and test.state().speed_kmh >= 15.5:
			break
		await physics_frame
	test.input.lift = 0.0
	test.check(test.state().speed_kmh >= 15.5 and not truck.tipped,
		"raised empty forks can reach 15 km/h in a straight line (%.2f km/h, lift %.2f)" % [test.state().speed_kmh, test.state().lift])
	var outside := -steer * truck.global_basis.x
	for tick in 60:
		test.input.steer = move_toward(test.input.steer, steer, truck.input_router.steer_rate / 60.0)
		await physics_frame
		if truck.tipped:
			break
	test.check(events.size() == 1 and events[0]["trigger"] == "high_fork_turn"
		and float(events[0]["speed_kmh"]) >= 15.0 and float(events[0]["fork_height"]) >= 1.2,
		"sharp turn tips once outside the turn (steer %.0f, %s)" % [steer, events])
	await test.ticks(60)
	test.check(not truck.tip_lock and truck.global_basis.y.dot(outside) > 0.65,
		"body visibly rolls outward while the scene stays active (%.2f)" % truck.global_basis.y.dot(outside))
	for tick in 420:
		if truck.tip_lock:
			break
		await physics_frame
	test.check(truck.tip_lock and absf(truck.global_basis.y.dot(Vector3.UP)) < 0.20
		and truck.linear_velocity.length() < 0.35 and truck.angular_velocity.length() < 0.35,
		"body comes to rest on its side before the end signal")
	test.check(events.size() == 1, "rollover remains a single event")
	bus.tip_over.disconnect(on_tip)
