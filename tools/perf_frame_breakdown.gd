extends SceneTree
## 프레임 시간을 개별 요소로 나눠 잰다(실제 렌더러 필요, --headless 금지).
## godot --path game --resolution 1600x900 --script res://tools/perf_frame_breakdown.gd -- [ticks=1800] [quality=1] [sweep=1|0|settings]
##
## 1단계(주행): demo_short 자동 주행 중 매 프레임을 나눈다.
##   물리 스크립트 / 물리 엔진(Jolt·동기화) / _process 스크립트 / 렌더 CPU(frame_pre_draw→post_draw)
##   / 기타(입력·오디오·대기) 와 GPU 시간(뷰포트 측정).
##   노드별 비용: 처리 중인 노드마다 사이에 탐침 노드를 끼워(우선순위를 순서대로 다시 매김) 노드 하나씩 잰다.
##   탐침 자체 비용(호출당 약 1 µs)이 각 노드에 조금씩 더해진다.
## 2단계(sweep=1이 기본, settings는 설정만): 시뮬레이션을 멈추고 같은 카메라에서 그룹을 하나씩 숨기거나 설정을 바꿔 GPU·CPU 렌더 시간 차이를 잰다.

const Common = preload("res://tools/test_a5_common.gd")
const SCENARIO := "demo_short"
const SEED_VALUE := 3101
const WARMUP_FRAMES := 90
const SWEEP_FRAMES := 40


## 노드별 탐침. stamps[slot]에 시각을 남긴다.
class Probe:
	extends Node
	var book: Book
	var slot := 0
	var physics := true

	func _physics_process(_d: float) -> void:
		if physics:
			book.phys_stamps[slot] = Time.get_ticks_usec()

	func _process(_d: float) -> void:
		if not physics:
			book.proc_stamps[slot] = Time.get_ticks_usec()


## _process 구간 끝 표시(가장 마지막 우선순위).
class EndMark:
	extends Node
	var book: Book

	func _init() -> void:
		process_priority = 1 << 30
		set_physics_process(false)

	func _process(_d: float) -> void:
		book.proc_end = Time.get_ticks_usec()


class Book:
	extends Node
	var proc_end := 0
	var phys_names := PackedStringArray()
	var proc_names := PackedStringArray()
	var phys_stamps := PackedInt64Array()
	var proc_stamps := PackedInt64Array()
	var phys_cost := PackedFloat64Array()
	var proc_cost := PackedFloat64Array()
	var phys_max := PackedFloat64Array()
	var proc_max := PackedFloat64Array()
	var recording := false
	# 프레임 구간 누적(µs)
	var tick_start := 0
	var tick_open := false
	var frame_phys_script := 0.0
	var frame_phys_total := 0.0
	var frame_ticks := 0
	var proc_start := 0
	var prev_proc_start := 0
	var draw_start := 0
	var draw_us := 0.0

	func attach(tree: SceneTree) -> void:
		tree.physics_frame.connect(_on_tick)
		tree.process_frame.connect(_on_process)
		RenderingServer.frame_pre_draw.connect(func() -> void: draw_start = Time.get_ticks_usec())
		RenderingServer.frame_post_draw.connect(func() -> void: draw_us = float(Time.get_ticks_usec() - draw_start))

	func _on_tick() -> void:
		_close_tick()
		tick_start = Time.get_ticks_usec()
		phys_stamps[0] = tick_start
		tick_open = true

	func _close_tick() -> void:
		if not tick_open:
			return
		tick_open = false
		var now := Time.get_ticks_usec()
		var last := phys_stamps.size() - 1
		frame_phys_script += float(phys_stamps[last] - tick_start)
		frame_phys_total += float(now - tick_start)
		frame_ticks += 1
		if recording:
			for i in range(1, phys_stamps.size()):
				var d := float(phys_stamps[i] - phys_stamps[i - 1])
				phys_cost[i] += d
				phys_max[i] = maxf(phys_max[i], d)

	func _on_process() -> void:
		_close_tick()
		prev_proc_start = proc_start
		proc_start = Time.get_ticks_usec()
		proc_stamps[0] = proc_start

	## 앞 프레임의 _process 구간을 닫는다. 이번 프레임에 돌지 않은 탐침(오래된 시각)은 건너뛴다.
	func close_process(prev_start: int) -> float:
		if recording:
			var prev := prev_start
			for i in range(1, proc_stamps.size()):
				if proc_stamps[i] < prev_start:
					continue
				var d := float(proc_stamps[i] - prev)
				proc_cost[i] += d
				proc_max[i] = maxf(proc_max[i], d)
				prev = proc_stamps[i]
		return float(proc_end - prev_start)


var _args := {}


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		_args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	_run.call_deferred()


func _arg(key: String, fallback: String) -> String:
	return str(_args.get(key, fallback))


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("렌더러가 필요합니다(--headless 없이 실행).")
		quit(1)
		return
	var total_ticks := int(_arg("ticks", "1800"))
	var quality := int(_arg("quality", "1"))
	var config := root.get_node("GameConfig")
	config.set("seed", SEED_VALUE)
	config.set("scenario_id", SCENARIO)
	config.call("set_difficulty", "normal")
	var built := Common.build_main()
	var main: Node = built["main"]
	main.get_node("Directors/Shift").enabled = false
	var driver := Common.AutoDriver.new()
	driver.vehicle = built["vehicle"]
	driver.source = Common.auto_input
	driver.route = Common.perf_route()
	main.add_child(driver)
	root.add_child(main)
	current_scene = main
	main.get_node("PerfGovernor").apply_quality(quality)
	main.get_node("Directors/HazardDirector").start(SCENARIO)
	paused = true
	for i in WARMUP_FRAMES:
		await process_frame
	var book := Book.new()
	book.name = "PerfBook"
	root.add_child(book)
	_install_probes(book)
	book.attach(self)
	var vp := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)

	var clock := root.get_node("SimClock")
	var recorder: ReplayRecorder = built["recorder"]
	recorder.begin()
	paused = false
	for i in 30:
		await process_frame
	book.recording = true
	var start_tick := int(clock.get("tick"))
	var seg := {"frame": PackedFloat64Array(), "phys_script": PackedFloat64Array(), "phys_engine": PackedFloat64Array(),
		"process": PackedFloat64Array(), "render_cpu": PackedFloat64Array(), "other": PackedFloat64Array(),
		"vp_cpu": PackedFloat64Array(), "gpu": PackedFloat64Array(), "ticks": PackedFloat64Array()}
	var info := {"draw_visible": 0.0, "draw_shadow": 0.0, "prim_visible": 0.0, "prim_shadow": 0.0, "obj_visible": 0.0, "obj_shadow": 0.0}
	var rd_gpu := {}
	var rd_frames := 0
	var last := Time.get_ticks_usec()
	book.frame_phys_script = 0.0
	book.frame_phys_total = 0.0
	book.frame_ticks = 0
	while int(clock.get("tick")) - start_tick < total_ticks:
		await process_frame
		# process_frame 신호 직후라 아직 이번 프레임 _process 전이다. 앞 프레임 값을 닫는다.
		var now := Time.get_ticks_usec()
		var frame := float(now - last)
		last = now
		var proc: float = book.close_process(book.prev_proc_start) if seg["frame"].size() > 0 else 0.0
		var phys_total := book.frame_phys_total
		var phys_script := book.frame_phys_script
		seg["frame"].append(frame)
		seg["phys_script"].append(phys_script)
		seg["phys_engine"].append(phys_total - phys_script)
		seg["process"].append(proc)
		seg["render_cpu"].append(book.draw_us)
		seg["other"].append(maxf(0.0, frame - phys_total - proc - book.draw_us))
		seg["vp_cpu"].append(RenderingServer.viewport_get_measured_render_time_cpu(vp) * 1000.0 + RenderingServer.get_frame_setup_time_cpu() * 1000.0)
		seg["gpu"].append(RenderingServer.viewport_get_measured_render_time_gpu(vp) * 1000.0)
		seg["ticks"].append(book.frame_ticks)
		book.frame_phys_script = 0.0
		book.frame_phys_total = 0.0
		book.frame_ticks = 0
		_add_info(info, vp)
		rd_frames += _add_rd_timestamps(rd_gpu)
	book.recording = false
	var frames: int = seg["frame"].size()
	print("[perf_breakdown] %s | %s | q=%d | frames=%d ticks=%d | drive %.1f km/h max, %.0f m" % [
		root.size, RenderingServer.get_video_adapter_name(), quality, frames, total_ticks, driver.max_speed_kmh, driver.distance_m])
	print("== 프레임 구간(ms, 평균 / p95 / 최대) ==")
	var mean_frame: float = _mean(seg["frame"])
	print("  FPS 평균 %.1f, 1%% 최저 %.1f" % [1000.0 / mean_frame, _low1(seg["frame"])])
	for key in ["frame", "phys_script", "phys_engine", "process", "render_cpu", "other", "vp_cpu", "gpu"]:
		var arr: PackedFloat64Array = seg[key]
		print("  %-12s %7.3f / %7.3f / %7.2f  (%4.1f%%)" % [key, _mean(arr), _pct(arr, 0.95), _pct(arr, 1.0), 100.0 * _mean(arr) / mean_frame])
	print("  물리 틱/프레임 평균 %.2f" % [_mean(seg["ticks"]) * 1000.0])
	print("== 렌더 정보(프레임 평균) ==")
	for k in info:
		print("  %-13s %.0f" % [k, info[k] / frames])
	if rd_frames > 0:
		print("== GPU 패스(RD 타임스탬프, ms/프레임) ==")
		var names := rd_gpu.keys()
		names.sort_custom(func(a, b) -> bool: return rd_gpu[a] > rd_gpu[b])
		for n in names.slice(0, 25):
			print("  %-40s %.3f" % [n, rd_gpu[n] / rd_frames])
	var tick_count := float(total_ticks)
	print("== 물리 스크립트 노드별(µs/틱, 상위 25) ==")
	_print_nodes(book.phys_names, book.phys_cost, book.phys_max, tick_count)
	print("== _process 스크립트 노드별(µs/프레임, 상위 25) ==")
	_print_nodes(book.proc_names, book.proc_cost, book.proc_max, float(frames))
	recorder.abort()
	if _arg("sweep", "1") != "0":
		await _sweep(main, vp)
	quit(0)


## 처리 중인 노드를 원래 순서대로 정렬해 우선순위를 다시 매기고 사이에 탐침을 넣는다.
func _install_probes(book: Book) -> void:
	var phys: Array[Node] = []
	var proc: Array[Node] = []
	for n in root.find_children("*", "", true, false):
		if n is Probe or n == book:
			continue
		if n.is_physics_processing() and n.has_method("_physics_process"):
			phys.append(n)
		if n.is_processing() and n.has_method("_process"):
			proc.append(n)
	phys.sort_custom(func(a: Node, b: Node) -> bool: return a.process_physics_priority < b.process_physics_priority)
	proc.sort_custom(func(a: Node, b: Node) -> bool: return a.process_priority < b.process_priority)
	book.phys_names.append("(tick start)")
	book.proc_names.append("(frame start)")
	var holder := Node.new()
	holder.name = "Probes"
	book.add_child(holder)
	var end := EndMark.new()
	end.book = book
	holder.add_child(end)
	for i in phys.size():
		phys[i].process_physics_priority = -1000000 + i * 2
		book.phys_names.append(_label(phys[i]))
		var p := Probe.new()
		p.book = book
		p.physics = true
		p.slot = i + 1
		p.process_physics_priority = -1000000 + i * 2 + 1
		p.set_process(false)
		holder.add_child(p)
	for i in proc.size():
		proc[i].process_priority = -1000000 + i * 2
		book.proc_names.append(_label(proc[i]))
		var p := Probe.new()
		p.book = book
		p.physics = false
		p.slot = i + 1
		p.process_priority = -1000000 + i * 2 + 1
		p.set_physics_process(false)
		holder.add_child(p)
	for arr in [book.phys_stamps, book.phys_cost, book.phys_max]:
		arr.resize(book.phys_names.size())
	for arr in [book.proc_stamps, book.proc_cost, book.proc_max]:
		arr.resize(book.proc_names.size())
	book.phys_stamps.fill(0)
	book.proc_stamps.fill(0)
	book.phys_cost.fill(0.0)
	book.proc_cost.fill(0.0)
	book.phys_max.fill(0.0)
	book.proc_max.fill(0.0)
	print("탐침: 물리 노드 %d, _process 노드 %d" % [phys.size(), proc.size()])


func _label(n: Node) -> String:
	var script := n.get_script() as Script
	var file := script.resource_path.get_file() if script else n.get_class()
	if file == "" and script:
		file = "inner class of " + script.get_base_script().resource_path.get_file() if script.get_base_script() else "inner class"
	return "%s [%s]" % [str(root.get_path_to(n)).replace("Main/", ""), file]


func _print_nodes(names: PackedStringArray, cost: PackedFloat64Array, peak: PackedFloat64Array, count: float) -> void:
	var order: Array = range(1, names.size())
	order.sort_custom(func(a: int, b: int) -> bool: return cost[a] > cost[b])
	var total := 0.0
	for i in order:
		total += cost[i]
	for i in order.slice(0, 25):
		print("  %8.1f  (최대 %7.1f)  %s" % [cost[i] / count, peak[i], names[i]])
	print("  합계 %.1f µs" % [total / count])


func _add_info(info: Dictionary, vp: RID) -> void:
	var v := RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE
	var s := RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW
	info["draw_visible"] += RenderingServer.viewport_get_render_info(vp, v, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
	info["draw_shadow"] += RenderingServer.viewport_get_render_info(vp, s, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
	info["prim_visible"] += RenderingServer.viewport_get_render_info(vp, v, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
	info["prim_shadow"] += RenderingServer.viewport_get_render_info(vp, s, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
	info["obj_visible"] += RenderingServer.viewport_get_render_info(vp, v, RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME)
	info["obj_shadow"] += RenderingServer.viewport_get_render_info(vp, s, RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME)


## 렌더러가 남긴 RD 타임스탬프가 있으면 이름별 GPU 구간을 더한다(없으면 0).
func _add_rd_timestamps(acc: Dictionary) -> int:
	var rd := RenderingServer.get_rendering_device()
	if rd == null:
		return 0
	var count := rd.get_captured_timestamps_count()
	if count < 2:
		return 0
	for i in range(count - 1):
		var name := rd.get_captured_timestamp_name(i)
		var d := float(rd.get_captured_timestamp_gpu_time(i + 1) - rd.get_captured_timestamp_gpu_time(i)) / 1000000.0
		acc[name] = acc.get(name, 0.0) + d
	return 1


## 같은 화면에서 그룹을 하나씩 숨기거나 설정을 바꿔 렌더 비용 차이를 잰다.
## 기준과 변경을 번갈아 재서(A/B) 측정 흔들림을 줄인다. 삼각형·드로우 차이는 정확하고 시간 차이는 ±0.5 ms 정도 흔들린다.
func _sweep(main: Node, vp: RID) -> void:
	# 카메라·차량·NPC를 모두 멈춰 같은 화면을 유지한다(렌더링은 계속된다).
	root.get_node("SimClock").set("paused", true)
	main.process_mode = Node.PROCESS_MODE_DISABLED
	var map := main.get_node("World/FactoryMap")
	var variants: Array = []
	var hide := func(nodes: Array) -> Array:
		return [func() -> void:
			for n in nodes:
				n.visible = false,
			func() -> void:
				for n in nodes:
					n.visible = true]
	var only_settings := _arg("sweep", "1") == "settings"
	for c in ([] if only_settings else map.get_children()):
		if c is Node3D:
			variants.append(["map/" + c.name] + hide.call([c]))
	for key in (["Forklift"] if only_settings else ["Forklift", "Npcs", "Hud"]):
		variants.append([key] + hide.call([main.get_node(key)]))
	var veg := map.get_node_or_null("Scenery/Vegetation")
	if veg and not only_settings:
		for c in veg.get_children():
			variants.append(["Vegetation/" + c.name] + hide.call([c]))
	var lights: Array = []
	for l: Light3D in main.find_children("*", "Light3D", true, false):
		if l.shadow_enabled:
			lights.append(l)
	variants.append(["(모든 그림자 끔)",
		func() -> void:
			for l in lights:
				l.shadow_enabled = false,
		func() -> void:
			for l in lights:
				l.shadow_enabled = true])
	# 지게차 셰이더 비용 확인: 셰이더 재질을 팔레트 텍스처만 쓰는 표준 재질로 잠시 바꾼다.
	var fl_meshes: Array = []
	var plain := StandardMaterial3D.new()
	plain.albedo_texture = load("res://assets/forklift/meshes/M13_Chassis_Forklift_Base_Color.png")
	plain.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	for mi: MeshInstance3D in main.get_node("Forklift").find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			if mi.get_active_material(i) is ShaderMaterial:
				fl_meshes.append(mi)
				break
	variants.append(["(지게차 셰이더→표준 재질)",
		func() -> void:
			for mi in fl_meshes:
				mi.material_override = plain,
		func() -> void:
			for mi in fl_meshes:
				mi.material_override = null])
	var fl_shadow: Array = []
	for g: GeometryInstance3D in main.get_node("Forklift").find_children("*", "GeometryInstance3D", true, false):
		if g.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			fl_shadow.append(g)
	variants.append(["(지게차 그림자 끔)",
		func() -> void:
			for g in fl_shadow:
				g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		func() -> void:
			for g in fl_shadow:
				g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON])
	var msaa := root.msaa_3d
	var ssaa := root.screen_space_aa
	variants.append(["(안티에일리어싱 전부 끔)",
		func() -> void:
			root.msaa_3d = Viewport.MSAA_DISABLED
			root.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED,
		func() -> void:
			root.msaa_3d = msaa
			root.screen_space_aa = ssaa])
	variants.append(["(2× MSAA로 바꿈, 음수=추가 비용)",
		func() -> void:
			root.msaa_3d = Viewport.MSAA_2X
			root.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED,
		func() -> void:
			root.msaa_3d = msaa
			root.screen_space_aa = ssaa])
	variants.append(["(그림자 소프트 필터 끔)",
		func() -> void: RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD),
		func() -> void: RenderingServer.directional_soft_shadow_filter_set_quality(int(ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/soft_shadow_filter_quality")) as RenderingServer.ShadowQuality)])
	variants.append(["(3D 해상도 0.77배)",
		func() -> void: root.scaling_3d_scale = 0.77,
		func() -> void: root.scaling_3d_scale = 1.0])
	var base := await _measure(vp)
	print("== 숨김·설정 비교(같은 화면, A/B %d프레임) 기준: 프레임 %.2f ms, GPU %.2f ms, 렌더CPU %.2f ms, 드로우 %d, 삼각형 %d ==" % [SWEEP_FRAMES, base[0], base[1], base[2], base[3], base[4]])
	var rows: Array = []
	for v in variants:
		var d := [0.0, 0.0, 0.0, 0, 0]
		for rep in 2:
			var a := await _measure(vp)
			v[1].call()
			var b := await _measure(vp)
			v[2].call()
			for k in 5:
				d[k] += (a[k] - b[k]) / 2.0
		rows.append([v[0]] + d)
	rows.sort_custom(func(x, y) -> bool: return x[2] > y[2])
	print("  %-34s %8s %8s %8s %6s %9s" % ["바꾼 항목", "프레임↓", "GPU↓", "렌더CPU↓", "드로우↓", "삼각형↓"])
	for r in rows:
		print("  %-34s %8.2f %8.2f %8.2f %6d %9d" % r)


func _measure(vp: RID) -> Array:
	for i in 10:
		await process_frame
	var frame := PackedFloat64Array()
	var gpu := PackedFloat64Array()
	var cpu := 0.0
	var draws := 0.0
	var prims := 0.0
	var last := Time.get_ticks_usec()
	for i in SWEEP_FRAMES:
		await process_frame
		var now := Time.get_ticks_usec()
		frame.append(float(now - last))
		last = now
		gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp) * 1000.0)
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu()
		draws += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		prims += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	return [_pct(frame, 0.5), _pct(gpu, 0.5), cpu / SWEEP_FRAMES, int(draws / SWEEP_FRAMES), int(prims / SWEEP_FRAMES)]


func _mean(a: PackedFloat64Array) -> float:
	var t := 0.0
	for v in a:
		t += v
	return t / maxi(1, a.size()) / 1000.0


func _pct(a: PackedFloat64Array, p: float) -> float:
	var s := a.duplicate()
	s.sort()
	return s[clampi(int((s.size() - 1) * p), 0, s.size() - 1)] / 1000.0


func _low1(a: PackedFloat64Array) -> float:
	var s := a.duplicate()
	s.sort()
	var n := maxi(1, ceili(s.size() * 0.01))
	var t := 0.0
	for i in range(s.size() - n, s.size()):
		t += s[i]
	return n * 1000000.0 / t
