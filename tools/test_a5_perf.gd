extends SceneTree
## 1080p 중간 품질에서 demo_short 자동 주행 중 FPS와 물리 시간을 수집한다.
## godot --path game --fullscreen --resolution 1920x1080 --script res://tools/test_a5_perf.gd

const Common = preload("res://tools/test_a5_common.gd")
const SCENARIO := "demo_short"
const SEED_VALUE := 3101
const FPS_TARGET := 60.0
const LOW_TARGET := 45.0
const PHYSICS_TARGET_MS := 3.0
const TOTAL_TICKS := 180 * Contracts.PHYSICS_HZ
const WARMUP_FRAMES := 60


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("성능 측정에는 실제 렌더러가 필요합니다.")
		quit(1)
		return
	var config := root.get_node("GameConfig")
	config.set("seed", SEED_VALUE)
	config.set("scenario_id", SCENARIO)
	config.call("set_difficulty", "normal")
	var built := Common.build_main()
	var main: Node = built["main"]
	if built["mocked"]:
		main.free()
		printerr("메인 씬에 실제 차량이 필요합니다.")
		quit(1)
		return
	main.get_node("Directors/Shift").enabled = false
	var driver := Common.AutoDriver.new()
	driver.vehicle = built["vehicle"]
	driver.source = Common.auto_input
	main.add_child(driver)
	root.add_child(main)
	current_scene = main
	main.get_node("PerfGovernor").apply_quality(1)
	main.get_node("Directors/HazardDirector").start(SCENARIO)
	paused = true
	for i in WARMUP_FRAMES:
		await process_frame
	var recorder: ReplayRecorder = built["recorder"]
	recorder.begin()
	var frames := PackedFloat64Array()
	var total_usec := 0.0
	var physics_samples := 0
	var physics_total_ms := 0.0
	var max_physics_ms := 0.0
	var last_tick := 0
	paused = false
	var last_usec := Time.get_ticks_usec()
	var clock := root.get_node("SimClock")
	while int(clock.get("tick")) < TOTAL_TICKS:
		await process_frame
		if current_scene != main or paused or bool(clock.get("paused")):
			printerr("데모 씬이 변경되었거나 시뮬레이션이 일시정지되어 측정이 중단되었습니다.")
			quit(1)
			return
		var now := Time.get_ticks_usec()
		var frame_usec := float(now - last_usec)
		frames.append(frame_usec)
		total_usec += frame_usec
		last_usec = now
		var physics_tick := int(clock.get("tick"))
		if physics_tick > last_tick:
			var physics_ms := Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
			physics_total_ms += physics_ms
			max_physics_ms = maxf(max_physics_ms, physics_ms)
			physics_samples += 1
			last_tick = physics_tick
	var hazard_count := 0
	for event in recorder.events:
		if event["signal"] == "hazard_started":
			hazard_count += 1
	recorder.abort()
	frames.sort()
	var slow_count := maxi(1, ceili(frames.size() * 0.01))
	var slow_usec := 0.0
	for i in range(frames.size() - slow_count, frames.size()):
		slow_usec += frames[i]
	var fps := frames.size() * 1000000.0 / total_usec
	var low := slow_count * 1000000.0 / slow_usec
	var physics_avg := physics_total_ms / maxi(1, physics_samples)
	print("[test_a5_perf] %s | %s | %s | ticks=%d, frames=%d, hazards=%d, wall=%.2fs" % [
		SCENARIO, root.size, RenderingServer.get_video_adapter_name(), last_tick, frames.size(), hazard_count, total_usec / 1000000.0,
	])
	print("  mean_fps=%.2f, low_1pct=%.2f, physics_mean_ms=%.3f, physics_max_ms=%.3f" % [
		fps, low, physics_avg, max_physics_ms,
	])
	quit(0 if fps >= FPS_TARGET and low >= LOW_TARGET and physics_avg <= PHYSICS_TARGET_MS else 1)
