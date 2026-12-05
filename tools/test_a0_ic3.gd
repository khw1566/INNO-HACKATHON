extends SceneTree
## 로비에서 3분 데모를 시작하고, 결과·리플레이를 열어 로비로 돌아간다.
## godot --headless --path game --fixed-fps 60 --script res://tools/test_a0_ic3.gd

const DEMO_TICKS := 180 * Contracts.PHYSICS_HZ
const PHONE_WINDOW_TICK := 25 * Contracts.PHYSICS_HZ

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var flow := root.get_node("SceneFlow")
	var clock := root.get_node("SimClock")
	var bus := root.get_node("EventBus")
	var test_dir := "user://a0_ic3_%d" % Time.get_ticks_usec()
	flow.to_lobby()
	await scene_changed
	await start_from_lobby("demo_short", "normal")
	var main := current_scene
	var recorder := main.get_node_or_null("Directors/Recorder") as ReplayRecorder
	var spawner := main.get_node_or_null("Npcs")
	var director := main.get_node_or_null("Directors/HazardDirector")
	check(main.scene_file_path == flow.MAIN, "로비에서 메인 씬으로 이동")
	check(spawner != null and spawner.has_method("get_npcs") and spawner.get_npcs().size() >= 3, "배경 보행자 생성")
	check(director != null and director.get("running") == true, "데모 위험 이벤트 시작")
	check(recorder != null and recorder.recording, "시프트 시작과 동시에 녹화 시작")
	if recorder == null or not recorder.recording:
		quit(1)
		return
	recorder.replay_dir = test_dir
	main.get_node("Directors/Shift").progress_path = test_dir.path_join("progress.save")
	var vehicle := main.get_node("Forklift")
	var hud := main.get_node("Hud")
	var input := Contracts.InputState.new()
	input.seat_belt = true
	input.parking_brake = true
	input.key_state = Contracts.KEY_START
	vehicle.set_input_override(input)
	await advance_to(clock, Contracts.PHYSICS_HZ)
	input.key_state = Contracts.KEY_ON
	input.parking_brake = false
	input.direction = 1
	input.throttle = 0.6
	await advance_to(clock, 3 * Contracts.PHYSICS_HZ)
	check(vehicle.get_state().speed_kmh > 0.5, "실제 지게차 주행")
	check(hud.vehicle == vehicle and hud.hud_data.has("time_left_s") and not hud.hud_data.get("_mock", false),
		"HUD가 차량과 실제 시프트를 사용")
	input.throttle = 0.0
	input.service_brake = 1.0
	await advance_to(clock, PHONE_WINDOW_TICK)
	var phone_events: Array = bus.events_since(0).filter(func(event: Dictionary) -> bool:
		return event["signal"] == "phone_event" and event.get("state") == "ring")
	check(not phone_events.is_empty(), "데모 중 휴대폰 알림 발생")
	await scene_changed
	check(current_scene.scene_file_path == flow.RESULTS, "시프트 종료 후 결과 씬으로 이동")
	check(flow.last_report.get("schema") == Contracts.REPORT_SCHEMA and not flow.last_feedback.is_empty(),
		"실제 판정 보고서와 피드백 생성")
	var path: String = flow.last_replay_path
	var replay := ReplayIO.new().read(path)
	check(not replay.is_empty(), "3분 리플레이 파일 저장 및 로드")
	if not replay.is_empty():
		check(int(replay.header.duration_ticks) == DEMO_TICKS, "녹화가 정확히 10800틱으로 종료")
		var shift_events: Array = replay.events.filter(func(event: Dictionary) -> bool:
			return event["signal"] in ["shift_started", "shift_ended"])
		check(shift_events.size() == 2 and shift_events[0]["signal"] == "shift_started" and shift_events[1]["signal"] == "shift_ended",
			"녹화에 시프트 시작·종료 포함")
		check(not replay.snapshots.front()["npcs"].is_empty(), "첫 스냅샷에 보행자 포함")
		for suffix in [".report.json", ".feedback.json"]:
			check(FileAccess.file_exists(path.trim_suffix(".json") + suffix), "리플레이 옆에 %s 저장" % suffix)
		flow.open_replay("", 8 * Contracts.PHYSICS_HZ)
		await scene_changed
		check(current_scene.scene_file_path == flow.REPLAY and current_scene.available, "실제 리플레이 뷰어에서 재생 가능")
		flow.back_from_replay()
		await scene_changed
		check(current_scene.scene_file_path == flow.RESULTS, "리플레이에서 결과 씬으로 복귀")
		flow.to_lobby()
		await scene_changed
		check(current_scene.scene_file_path == flow.LOBBY, "결과 씬에서 로비로 이동")
		DirAccess.remove_absolute(path)
		for suffix in [".report.json", ".feedback.json"]:
			DirAccess.remove_absolute(path.trim_suffix(".json") + suffix)
		await check_night_difficulties(flow)
	DirAccess.remove_absolute(test_dir.path_join("progress.save"))
	DirAccess.remove_absolute(test_dir)
	print("[test_a0_ic3] %s" % ("PASS" if failures == 0 else "FAIL"))
	quit(0 if failures == 0 else 1)


func check_night_difficulties(flow: Node) -> void:
	var night := root.get_node("NightCycle")
	for difficulty in ["easy", "normal", "hard"]:
		await start_from_lobby("night_shift_01", difficulty)
		var recorder := current_scene.get_node("Directors/Recorder") as ReplayRecorder
		var hud := current_scene.get_node("Hud")
		var camera := current_scene.get_node("CameraRig")
		var camera_mode := "follow" if difficulty == "easy" else "first_person"
		check(hud.profile == difficulty and camera.mode == camera_mode and recorder.header.get("difficulty") == difficulty,
			"%s 난이도 HUD·카메라·녹화 헤더 반영" % difficulty)
		check(is_equal_approx(night.night_factor, 1.0) and is_equal_approx(float(recorder.snapshots[0]["night_factor"]), 1.0),
			"%s 야간 시작부터 녹화에 반영" % difficulty)
		var sun := current_scene.get_node("Sun") as DirectionalLight3D
		var environment := (current_scene.get_node("WorldEnvironment") as WorldEnvironment).environment
		var sky := environment.sky.sky_material as ShaderMaterial
		check(is_equal_approx(sun.light_energy, night.NIGHT_SUN_ENERGY)
			and is_equal_approx(environment.ambient_light_energy, night.NIGHT_AMBIENT_ENERGY)
			and sky != null and is_equal_approx(float(sky.get_shader_parameter("night_blend")), 1.0),
			"%s 실제 씬에 야간 조명 적용" % difficulty)
		flow.to_lobby()
		await scene_changed
	await start_from_lobby("day_shift_01", "normal")
	var day_env := (current_scene.get_node("WorldEnvironment") as WorldEnvironment).environment
	var day_sky := day_env.sky.sky_material as ShaderMaterial
	check(is_zero_approx(night.night_factor) and is_equal_approx(day_env.ambient_light_energy, 0.63)
		and day_sky != null and is_zero_approx(float(day_sky.get_shader_parameter("night_blend"))),
		"야간 시프트 뒤 주간 조명 복원")


func start_from_lobby(scenario_id: String, difficulty: String) -> void:
	var lobby := current_scene
	lobby.show_start()
	for button: BaseButton in lobby.cards.get_buttons():
		if button.get_meta("difficulty") == difficulty:
			button.button_pressed = true
	for index in range(lobby.scenario.item_count):
		if lobby.scenario.get_item_metadata(index) == scenario_id:
			lobby.scenario.select(index)
	lobby.start_shift()
	await scene_changed
	await process_frame


func advance_to(clock: Node, tick: int) -> void:
	while int(clock.tick) < tick:
		await clock.ticked


func check(ok: bool, label: String) -> void:
	if ok:
		print("  ok  ", label)
	else:
		failures += 1
		printerr("  FAIL ", label)
