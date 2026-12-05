extends SceneTree
## A5 G2 검사: test_a5_record가 만든 파일을 main.tscn에서 스냅샷 재생 → 스냅샷 틱마다 차량 위치가 기록과 1 mm 이내,
## ForkTip 높이 재현, 보간·4배속 재생·finished, 궤적 렌더러(점 수·기둥 수), 손상 파일 loaded(false).
## 먼저: godot --headless --path game --fixed-fps 60 --script res://tools/test_a5_record.gd
## godot --headless --path game --fixed-fps 60 --script res://tools/test_a5_playback.gd

const Common = preload("res://tools/test_a5_common.gd")

var failures: PackedStringArray = []


func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok  ", what)
	else:
		failures.append(what)
		printerr("  FAIL ", what)


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	print("[test_a5_playback]")
	if not FileAccess.file_exists(Common.RECORD_COPY):
		check(false, "%s missing: run test_a5_record first" % Common.RECORD_COPY)
	else:
		check(await playback(), "playback section ran to the end")
	if failures.is_empty():
		print("[test_a5_playback] PASS")
		quit(0)
	else:
		printerr("[test_a5_playback] FAIL %d: %s" % [failures.size(), ", ".join(failures)])
		quit(1)


func playback() -> bool:
	var built := Common.build_main(false)
	var main: Node = built["main"]
	var vehicle: Node3D = built["vehicle"]
	var player := ReplayPlayer.new()
	player.name = "ReplayPlayer"
	main.add_child(player)
	var trail := ReplayTrailRenderer.new()
	trail.name = "Trail"
	main.add_child(trail)
	root.add_child(main)
	current_scene = main
	await process_frame
	var got := []
	player.loaded.connect(func(ok: bool, err: String) -> void: got.append([ok, err]))
	var ok := player.load(Common.RECORD_COPY)
	check(ok and got.size() == 1 and got[0][0] == true, "load() -> true, loaded(true)")
	if not ok:
		return false
	var snaps: Array = player.snapshots
	check(player.duration_ticks == int(snaps[-1]["tick"]) and player.duration_ticks > 3000, "duration_ticks %d" % player.duration_ticks)
	check(player.header.get("scenario_id") == "a5_record_test", "header exposed")
	# 1) 스냅샷 시점 위치 오차
	var worst := 0.0
	var worst_tip := 0.0
	var tip := ReplayProbe.fork_tip(vehicle)
	for s in snaps:
		player.seek(int(s["tick"]))
		await physics_frame
		var p: Array = s["forklift"]["pos"]
		worst = maxf(worst, vehicle.global_position.distance_to(Vector3(p[0], p[1], p[2])))
		if tip:
			worst_tip = maxf(worst_tip, absf(tip.global_position.y - float(s["forklift"]["fork_tip_height"])))
	print("    worst position error %.6f m, worst ForkTip error %.4f m over %d snapshots" % [worst, worst_tip, snaps.size()])
	check(worst <= 0.001, "vehicle position within 1 mm at every snapshot tick")
	check(worst_tip <= 0.01, "ForkTip height reproduced (rig posed from snapshot lift)")
	check(player.current_tick == int(snaps[-1]["tick"]), "seek sets current_tick")
	# 2) 물리 정지: 몇 틱 기다려도 차량이 움직이지 않는다
	var before := vehicle.global_position
	for i in 20:
		await physics_frame
	check(vehicle.global_position.distance_to(before) < 0.0001, "vehicle frozen during replay")
	# 3) 보간: 두 스냅샷 사이 위치는 양 끝 사이
	var a: Dictionary = snaps[100]["forklift"]
	var b: Dictionary = snaps[101]["forklift"]
	var mid: Dictionary = player.interpolated_snapshot(float(snaps[100]["tick"]) + 3.0)
	var pa := Vector3(a["pos"][0], a["pos"][1], a["pos"][2])
	var pb := Vector3(b["pos"][0], b["pos"][1], b["pos"][2])
	var pm := Vector3(mid["forklift"]["pos"][0], mid["forklift"]["pos"][1], mid["forklift"]["pos"][2])
	check(pm.distance_to(pa.lerp(pb, 0.5)) < 0.0005, "interpolated position halfway between snapshots")
	var st := player.state_at(float(snaps[100]["tick"]))
	check(st.transform.origin.distance_to(pa) < 0.0005, "state_at returns VehicleState")
	check(player.input_at(int(snaps[200]["tick"])).equals(Common.auto_input(int(player.header["start_tick"]) + int(snaps[200]["tick"]))), "input_at reconstructs recorded controls")
	# 4) 4배속 재생 → tick_changed 증가, 끝에서 finished
	var ticks: Array = []
	var done := [false]
	player.tick_changed.connect(func(t: int) -> void: ticks.append(t))
	player.finished.connect(func() -> void: done[0] = true)
	player.seek(player.duration_ticks - 240)
	ticks.clear()
	player.set_speed(4.0)
	player.play()
	var frames := 0
	while not done[0] and frames < 200:
		await process_frame
		frames += 1
	var monotonic := true
	for i in range(1, ticks.size()):
		if ticks[i] < ticks[i - 1]:
			monotonic = false
	print("    4x: %d process frames for 240 ticks, %d tick_changed" % [frames, ticks.size()])
	check(done[0] and not player.playing and player.current_tick == player.duration_ticks, "4x play reaches end -> finished")
	check(monotonic and ticks.size() >= 3, "tick_changed monotonic during play")
	player.play()
	check(player.playing and player.current_tick == 0, "play() at end restarts from 0")
	player.pause()
	check(not player.playing, "pause()")
	# 5) 이벤트 조회
	check(player.events_between(0, player.duration_ticks, "hazard_started").size() == 1, "events_between filters by signal")
	# 6) 궤적 렌더러
	trail.build(player.data)
	check(trail.trail_points().size() == snaps.size(), "trail points == snapshots (%d)" % trail.trail_points().size())
	check(trail.pillar_count() == 2, "pillars: 1 violation + 1 hazard (%d)" % trail.pillar_count())
	check(trail.mesh is ImmediateMesh and (trail.mesh as ImmediateMesh).get_surface_count() == 1, "trail ImmediateMesh line surface")
	check(ReplayTrailRenderer.speed_color(3) == ReplayTrailRenderer.COLOR_SLOW and ReplayTrailRenderer.speed_color(7) == ReplayTrailRenderer.COLOR_MID \
		and ReplayTrailRenderer.speed_color(12) == ReplayTrailRenderer.COLOR_FAST, "speed colors 0-5/5-10/10+")
	# 7) 손상 파일
	var bad := Common.DIR.path_join("broken_play.json")
	var f := FileAccess.open(bad, FileAccess.WRITE)
	f.store_string("{\"schema\": \"inno-forklift-replay-v1\", \"header\": ")
	f.close()
	got.clear()
	var p2 := ReplayPlayer.new()
	p2.apply_to_scene = false
	root.add_child(p2)
	p2.loaded.connect(func(o: bool, err: String) -> void: got.append([o, err]))
	check(not p2.load(bad) and got.size() == 1 and got[0][0] == false and str(got[0][1]) != "", "broken file -> loaded(false, error): " + (str(got[0][1]) if got.size() > 0 else ""))
	p2.queue_free()
	main.queue_free()
	await process_frame
	return true
