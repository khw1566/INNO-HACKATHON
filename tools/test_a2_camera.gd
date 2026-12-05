extends SceneTree
## --headless --fixed-fps 60 --script res://tools/test_a2_camera.gd

const TestDrive := preload("res://tools/test_a2_common.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var test := TestDrive.new(self)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	var vehicle: RigidBody3D = main.get_node("Forklift")
	var rig = main.get_node("CameraRig")
	var camera: Camera3D = rig.camera
	var config := root.get_node("GameConfig")
	var picker := vehicle.get_node("CockpitPicker")
	await test.ticks(6)
	var eye: Node3D = vehicle.get_node("Visual/DriverView")
	test.check(rig.mode == "first_person" and camera.global_position.distance_to(eye.global_position) < 0.02,
		"normal starts at the real driver's eye marker")
	test.check((-camera.global_basis.z).dot(vehicle.global_basis.z) > 0.98, "cab camera faces forwards")

	var default_fov := camera.fov
	var eye_position := camera.global_position
	for i in 20:
		_camera_button(MOUSE_BUTTON_WHEEL_DOWN)
	var wide_fov := camera.fov
	test.check(wide_fov > default_fov and wide_fov <= 100.0
		and camera.global_position.is_equal_approx(eye_position), "wheel down widens the cab view without moving the camera")
	_toggle_view()
	var chase_distance: float = rig._distance
	_camera_button(MOUSE_BUTTON_WHEEL_DOWN)
	test.check(rig.mode == "follow" and is_equal_approx(camera.fov, default_fov)
		and rig._distance > chase_distance, "chase view scroll changes distance and keeps its lens")
	_toggle_view()
	test.check(rig.mode == "first_person" and is_equal_approx(camera.fov, wide_fov),
		"returning to the cab restores its zoom")
	for i in 20:
		_camera_button(MOUSE_BUTTON_WHEEL_UP)
	test.check(camera.fov < default_fov and camera.fov >= 35.0, "wheel up zooms in within the cab FOV limit")
	_camera_button(MOUSE_BUTTON_MIDDLE)
	test.check(is_equal_approx(camera.fov, default_fov), "middle click restores the authored cab FOV")

	var key: Area3D = picker._areas["key"]
	test.check(picker.enabled and picker._pick(camera.unproject_position(key.global_position)) == "key",
		"cab camera ray selects the real ignition key")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.button_mask = MOUSE_BUTTON_MASK_LEFT
	click.pressed = true
	click.position = camera.unproject_position(key.global_position)
	click.global_position = click.position
	root.push_input(click, true)
	await test.ticks(35)
	var start_details := "picked=%s held=%.2f key=%d interlock=%s" % [
		picker._active, picker._press_time, vehicle.last_input.key_state, vehicle.get_state().interlock_reason]
	click.pressed = false
	click.button_mask = 0
	root.push_input(click, true)
	await test.ticks(2)
	test.check(vehicle.get_state().engine_running, "mouse hold starts the engine in neutral (%s)" % start_details)

	var look := InputEventMouseMotion.new()
	look.relative = Vector2(4000, 0)
	look.button_mask = MOUSE_BUTTON_MASK_RIGHT
	root.push_input(look)
	await test.ticks(2)
	test.check(vehicle.get_state().looking_back and vehicle.last_input.look.x < -1.8,
		"right drag records rearward view for R08")
	_toggle_view()
	await test.ticks(2)
	test.check(rig.mode == "follow" and not picker.enabled and not vehicle.get_state().looking_back,
		"F1 switches to chase view and clears cab input")
	var pivot := vehicle.global_position + Vector3.UP * 1.35
	var wall := StaticBody3D.new()
	wall.collision_layer = Contracts.LAYER_BUILDING
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(3.0, 4.0, 0.25)
	shape.shape = box
	wall.add_child(shape)
	main.add_child(wall)
	# 스폰 방향이 축 정렬이 아니므로 벽 면(로컬 XY)을 차량 진행 방향에 수직으로 돌린다.
	var heading := vehicle.global_basis.z
	wall.global_transform = Transform3D(Basis(Vector3.UP, atan2(heading.x, heading.z)), pivot - heading * 2.0)
	await test.ticks(5)
	test.check(camera.global_position.distance_to(pivot) < 2.2, "chase camera retracts in front of a wall")

	config.set_difficulty("hard")
	_toggle_view()
	await test.ticks(2)
	test.check(rig.mode == "first_person" and is_equal_approx(vehicle.hydraulics.delay, 0.15),
		"hard prevents F1 and applies hydraulic delay")
	config.set_difficulty("easy")
	test.check(rig.mode == "follow", "easy defaults to chase view")
	vehicle.reset_to(vehicle.global_transform)
	Input.action_press("throttle")
	Input.action_press("tilt_forward")
	await test.ticks(24)
	Input.action_release("throttle")
	Input.action_release("tilt_forward")
	var state: Contracts.VehicleState = vehicle.get_state()
	test.check(state.engine_running and state.seat_belt and not state.parking_brake and state.direction == 1,
		"easy throttle starts the engine, fastens the belt and selects forward")
	test.check(is_zero_approx(state.tilt), "easy keeps the mast level while driving")
	var fixed := Marker3D.new()
	main.add_child(fixed)
	fixed.position = Vector3(8.0, 5.0, 7.0)
	rig.set_mode("fixed", fixed)
	test.check(camera.global_transform.is_equal_approx(fixed.global_transform), "fixed replay camera uses marker transform")
	rig.set_mode("free")
	var before := camera.global_position
	Input.action_press("throttle")
	await test.ticks(12)
	Input.action_release("throttle")
	test.check(camera.global_position.distance_to(before) > 1.0, "free replay camera flies with WASD")
	rig.set_mode("follow", vehicle)
	test.check(rig.mode == "follow", "replay can return to following the selected vehicle")
	main.queue_free()
	await process_frame
	test.finish("test_a2_camera")


func _toggle_view() -> void:
	var event := InputEventAction.new()
	event.action = &"camera_toggle"
	event.pressed = true
	root.push_input(event)


func _camera_button(button: MouseButton) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = true
	event.position = root.get_visible_rect().get_center()
	event.global_position = event.position
	root.push_input(event, true)
