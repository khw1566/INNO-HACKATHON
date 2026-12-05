extends SceneTree
## --headless --fixed-fps 60 --script res://tools/test_vehicle_cosmetics.gd
## 차체 쏠림·마스트 출렁임·운반 화물 흔들림 연출의 방향과, 물리 틱에서 원래 자세로 되돌아가는지.

const TestDrive := preload("res://tools/test_a2_common.gd")
const Pallets := preload("res://scripts/map/pallet_builder.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var test := TestDrive.new(self)
	test.setup_world(Transform3D.IDENTITY, true)
	var pallet := Pallets.build("drums", "test_pallet")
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
	await test.ticks(100)
	test.input.lift = 0.0
	test.check(test.state().load_attached, "drum pallet lifted (fork %.2f m)" % test.state().fork_tip_height)
	var c: Node = test.vehicle.cosmetics
	test.input.service_brake = 0.0
	test.input.direction = -1
	test.input.throttle = 0.8
	await test.ticks(150)
	# 후진 중 제동: 차체는 뒤로 숙이고(pitch<0) 마스트·화물은 뒤(−Z)로 쏠린다.
	test.input.throttle = 0.0
	test.input.service_brake = 1.0
	var min_body := 0.0
	var min_mast := 0.0
	var min_load := 0.0
	var max_mast_after := 0.0
	var restored := true
	var base: Transform3D = c._visual_base
	var mast := test.vehicle.visual.get_node("OuterMast") as Node3D
	for i in 150:
		await physics_frame
		min_body = minf(min_body, c._body_pitch.x)
		min_mast = minf(min_mast, c._mast_pitch.x)
		min_load = minf(min_load, c._load_z.x)
		if i > 40:
			max_mast_after = maxf(max_mast_after, c._mast_pitch.x)
		await process_frame
		if not test.vehicle.visual.transform.is_equal_approx(base) and absf(c._body_pitch.x) > 0.0005:
			pass  # 렌더 프레임에선 기울어져 있어야 한다
	# 물리 틱 안에서 확인: restore 직후 원래 자세인지
	var probe := func() -> void:
		restored = restored and test.vehicle.visual.transform.is_equal_approx(base) and absf(mast.rotation.z) < 1e-6
	test.vehicle.state_updated.connect(func(_s) -> void: probe.call(), CONNECT_ONE_SHOT)
	await test.ticks(2)
	print("  body %.2f°  mast %.2f° (rebound %.2f°)  load %.1f mm" % [rad_to_deg(min_body), rad_to_deg(min_mast), rad_to_deg(max_mast_after), min_load * 1000.0])
	test.check(min_body < deg_to_rad(-0.2), "body pitches back when braking in reverse")
	test.check(min_mast < deg_to_rad(-0.3), "high loaded mast sways backward")
	test.check(max_mast_after > 0.0, "mast rebounds past center (springy)")
	test.check(min_load < -0.003, "carried load slides back on the forks")
	test.check(restored, "physics tick sees the unposed rig")
	test.check(test.state().load_attached, "load still attached")
	test.finish("test_vehicle_cosmetics")
