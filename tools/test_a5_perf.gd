extends SceneTree
## 중간 품질에서 demo_short 자동 주행 중 FPS와 물리 시간을 수집한다(실제 렌더러 필요).
## godot --path game --resolution 1600x900 --script res://tools/test_a5_perf.gd
## 원인 분리 실험용 사용자 인수(-- 뒤, 여러 개 가능):
##   ticks=3600  quality=0|1|2  npc=0  cargo=freeze|sleep  shadows=0  scenery=0  scripts=0  headless=1
##   msaa=0|1|2  shadow_mode=0|1|2(직교|2분할|4분할)  shadow_dist=40
##   scripts=0: 지게차와 자동 주행 외 노드의 _physics_process를 끈다(스크립트 비용 분리).
##   headless=1: 물리 시간만 볼 때 헤드리스 실행을 허용한다(FPS 판정 생략).

const Common = preload("res://tools/test_a5_common.gd")
const SCENARIO := "demo_short"
const SEED_VALUE := 3101
const FPS_TARGET := 60.0
const LOW_TARGET := 45.0
const PHYSICS_TARGET_MS := 3.0
const MIN_SPEED_KMH := 5.0
const MIN_DISTANCE_M := 50.0
const WARMUP_FRAMES := 60


## 물리 틱 비용을 직접 잰다. Performance.TIME_PHYSICS_PROCESS는 1초마다 갱신되는 '최근 1초 최대값'이라
## 평균으로 쓰면 과대평가된다. 여기서는 틱마다 스크립트 구간(physics_frame 신호 → 마지막 우선순위 노드)과
## 엔진 구간(마지막 노드 → 다음 physics_frame 또는 process_frame 신호: Jolt step, 동기화, 영역 신호)을 나눈다.
class PhysTimer:
	extends Node
	var tick_start := 0
	var script_end := 0
	var open := false
	var script_us := PackedFloat64Array()
	var total_us := PackedFloat64Array()
	var spikes: Array = []  # [SimClock 틱, ms] (16 ms 초과)

	func _init() -> void:
		process_physics_priority = 1000000

	func attach(tree: SceneTree) -> void:
		tree.physics_frame.connect(_on_tick_start)
		tree.process_frame.connect(_close)

	func _on_tick_start() -> void:
		_close()
		tick_start = Time.get_ticks_usec()
		open = true

	func _physics_process(_d: float) -> void:
		script_end = Time.get_ticks_usec()

	func _close() -> void:
		if not open:
			return
		open = false
		var now := Time.get_ticks_usec()
		script_us.append(float(script_end - tick_start))
		total_us.append(float(now - tick_start))
		if now - tick_start > 16000 and is_inside_tree():
			spikes.append([int(get_node("/root/SimClock").tick), (now - tick_start) / 1000.0])


var _args := {}


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		_args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	_run.call_deferred()


func _arg(key: String, fallback: String) -> String:
	return str(_args.get(key, fallback))


func _run() -> void:
	var headless := DisplayServer.get_name() == "headless"
	if headless and _arg("headless", "0") != "1":
		printerr("성능 측정에는 실제 렌더러가 필요합니다.")
		quit(1)
		return
	var total_ticks := int(_arg("ticks", str(180 * Contracts.PHYSICS_HZ)))
	var quality := int(_arg("quality", "1"))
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
	if _arg("npc", "1") == "0":
		main.get_node("Npcs").spawn_background = false
	if _arg("scenery", "1") == "0":
		main.get_node("World/FactoryMap").build_scenery = false
	var driver := Common.AutoDriver.new()
	driver.vehicle = built["vehicle"]
	driver.source = Common.auto_input
	driver.route = Common.perf_route()
	main.add_child(driver)
	var timer := PhysTimer.new()
	main.add_child(timer)
	timer.attach(self)
	root.add_child(main)
	current_scene = main
	main.get_node("PerfGovernor").apply_quality(quality)
	if _args.has("msaa"):
		root.msaa_3d = int(_arg("msaa", "0")) as Viewport.MSAA
	for light: DirectionalLight3D in main.find_children("*", "DirectionalLight3D", true, false):
		if _args.has("shadow_mode"):
			light.directional_shadow_mode = int(_arg("shadow_mode", "0")) as DirectionalLight3D.ShadowMode
		if _args.has("shadow_dist"):
			light.directional_shadow_max_distance = float(_arg("shadow_dist", "50"))
	if _arg("shadows", "1") == "0":
		for light: Light3D in main.find_children("*", "Light3D", true, false):
			light.shadow_enabled = false
	main.get_node("Directors/HazardDirector").start(SCENARIO)
	paused = true
	for i in WARMUP_FRAMES:
		await process_frame
	_apply_cargo_mode(main, _arg("cargo", ""))
	if _arg("scripts", "1") == "0":
		for n in main.find_children("*", "", true, false):
			if n != built["vehicle"] and n != driver and n != timer and not built["vehicle"].is_ancestor_of(n):
				n.set_physics_process(false)
	var recorder: ReplayRecorder = built["recorder"]
	recorder.begin()
	timer.script_us.clear()
	timer.total_us.clear()
	timer.spikes.clear()
	var frames := PackedFloat64Array()
	var total_usec := 0.0
	var monitor_samples := 0
	var monitor_total_ms := 0.0
	var monitor_max_ms := 0.0
	var draw_total := 0.0
	var draw_max := 0.0
	var objects_total := 0.0
	var body_samples := 0
	var active_total := 0.0
	var active_max := 0
	var rigid_total := 0
	var npc_count := 0
	var last_tick := 0
	var next_body_tick := 0
	paused = false
	var last_usec := Time.get_ticks_usec()
	var clock := root.get_node("SimClock")
	while int(clock.get("tick")) < total_ticks:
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
		var draws := Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		draw_total += draws
		draw_max = maxf(draw_max, draws)
		objects_total += Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
		var physics_tick := int(clock.get("tick"))
		if physics_tick > last_tick:
			var physics_ms := Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
			monitor_total_ms += physics_ms
			monitor_max_ms = maxf(monitor_max_ms, physics_ms)
			monitor_samples += 1
			last_tick = physics_tick
		if physics_tick >= next_body_tick:
			next_body_tick = physics_tick + Contracts.PHYSICS_HZ
			var active := 0
			var bodies := main.find_children("*", "RigidBody3D", true, false)
			for body: RigidBody3D in bodies:
				if not body.freeze and not body.sleeping:
					active += 1
			rigid_total = bodies.size()
			active_total += active
			active_max = maxi(active_max, active)
			body_samples += 1
			npc_count = maxi(npc_count, main.find_children("*", "CharacterBody3D", true, false).size())
	var spike_text := PackedStringArray()
	for sp in timer.spikes.slice(0, 12):
		var near := PackedStringArray()
		for event in recorder.events:
			if absi(int(event.get("tick", -999)) - int(sp[0])) <= 2:
				near.append(str(event["signal"]))
		spike_text.append("t%d:%.0fms%s" % [sp[0], sp[1], "(" + ",".join(near) + ")" if not near.is_empty() else ""])
	var hazard_count := 0
	for event in recorder.events:
		if event["signal"] == "hazard_started":
			hazard_count += 1
	recorder.abort()
	var n_frames := frames.size()
	frames.sort()
	var slow_count := maxi(1, ceili(n_frames * 0.01))
	var slow_usec := 0.0
	for i in range(n_frames - slow_count, n_frames):
		slow_usec += frames[i]
	var fps := n_frames * 1000000.0 / total_usec
	var low := slow_count * 1000000.0 / slow_usec
	var monitor_avg := monitor_total_ms / maxi(1, monitor_samples)
	var tick_stats: Dictionary = _stats(timer.total_us)
	var script_stats: Dictionary = _stats(timer.script_us)
	print("[test_a5_perf] %s | %s | %s | q=%d args=%s | ticks=%d, frames=%d, hazards=%d, wall=%.2fs" % [
		SCENARIO, root.size, RenderingServer.get_video_adapter_name(), quality, _args, last_tick, n_frames, hazard_count, total_usec / 1000000.0,
	])
	print("  mean_fps=%.2f, low_1pct=%.2f, frame_max_ms=%.1f" % [fps, low, frames[n_frames - 1] / 1000.0])
	print("  physics_tick_ms mean=%.3f p99=%.3f max=%.1f | scripts mean=%.3f p99=%.3f | engine mean=%.3f" % [
		tick_stats["mean"], tick_stats["p99"], tick_stats["max"], script_stats["mean"], script_stats["p99"], tick_stats["mean"] - script_stats["mean"],
	])
	print("  monitor_physics_ms(1s max) mean=%.3f max=%.3f" % [monitor_avg, monitor_max_ms])
	print("  draw_calls mean=%.0f max=%.0f, objects mean=%.0f | rigid=%d active mean=%.1f max=%d | npc=%d" % [
		draw_total / maxi(1, n_frames), draw_max, objects_total / maxi(1, n_frames), rigid_total, active_total / maxi(1, body_samples), active_max, npc_count,
	])
	print("  physics_spikes(>16ms) count=%d %s" % [timer.spikes.size(), " ".join(spike_text)])
	print("  drive max_speed_kmh=%.2f distance_m=%.1f recoveries=%d" % [driver.max_speed_kmh, driver.distance_m, driver.recoveries])
	var drove := driver.max_speed_kmh >= MIN_SPEED_KMH and driver.distance_m >= MIN_DISTANCE_M
	if not drove:
		printerr("자동 주행 실패: 최대 속도 %.2f km/h, 이동 거리 %.1f m" % [driver.max_speed_kmh, driver.distance_m])
	var perf_ok: bool = float(tick_stats["mean"]) <= PHYSICS_TARGET_MS and (headless or (fps >= FPS_TARGET and low >= LOW_TARGET))
	quit(0 if drove and perf_ok else 1)


func _stats(samples: PackedFloat64Array) -> Dictionary:
	if samples.is_empty():
		return {"mean": 0.0, "p99": 0.0, "max": 0.0}
	var s := samples.duplicate()
	s.sort()
	var total := 0.0
	for v in s:
		total += v
	return {"mean": total / s.size() / 1000.0, "p99": s[mini(s.size() - 1, int(s.size() * 0.99))] / 1000.0, "max": s[s.size() - 1] / 1000.0}


func _apply_cargo_mode(main: Node, mode: String) -> void:
	if mode == "":
		return
	var vehicle: Node = main.get_node("Forklift")
	for body: RigidBody3D in main.find_children("*", "RigidBody3D", true, false):
		if body == vehicle or vehicle.is_ancestor_of(body):
			continue
		if mode == "freeze":
			body.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
			body.freeze = true
		elif mode == "sleep":
			body.sleeping = true
