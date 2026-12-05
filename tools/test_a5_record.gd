extends SceneTree
## A5 G1 검사: main.tscn(플레이스홀더)에서 자동 입력 60초 녹화 → 파일 생성, 스냅샷 600±1, 체크섬·체인 검증,
## 이벤트(Vector3 → 배열) 저장, 포크 높이는 ForkTip 마커 값, 녹화 비용 측정. 결과 파일은 user://a5_test/record_latest.json.
## godot --headless --path game --fixed-fps 60 --script res://tools/test_a5_record.gd

const Common = preload("res://tools/test_a5_common.gd")
const SECONDS := 60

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
	print("[test_a5_record]")
	var finished := await record()
	check(finished, "record section ran to the end")
	if failures.is_empty():
		print("[test_a5_record] PASS")
		quit(0)
	else:
		printerr("[test_a5_record] FAIL %d: %s" % [failures.size(), ", ".join(failures)])
		quit(1)


func record() -> bool:
	var built := Common.build_main()
	var main: Node = built["main"]
	var rec: ReplayRecorder = built["recorder"]
	var vehicle: Node = built["vehicle"]
	root.get_node("GameConfig").seed = 77
	rec.auto_shift = true
	print("    vehicle: %s" % ("A5 mock (no A2 controller yet)" if built["mocked"] else "A2 controller"))
	var driver := Common.AutoDriver.new()
	driver.vehicle = vehicle
	driver.source = Common.auto_input
	main.add_child(driver)
	root.add_child(main)
	current_scene = main
	var bus := root.get_node("EventBus")
	var saved_paths: Array = []
	rec.saved.connect(func(p: String) -> void: saved_paths.append(p))
	bus.emit_event(&"shift_started", {"scenario_id": "a5_record_test", "difficulty": "normal", "seed": 77})
	check(rec.recording, "shift_started -> recorder.begin()")
	var initial_input := ReplayProbe.vehicle_input(vehicle)
	var lift_seen := 0.0
	var tip_low := INF
	var tip_high := -INF
	var usec_sum := 0
	var frames := 0
	for i in SECONDS * 60:
		await physics_frame
		usec_sum += rec.last_frame_usec
		frames += 1
		if i == 600:
			bus.emit_event(&"hazard_started", {"id": "hz_test", "type": "pedestrian_cross", "pos": Vector3(3, 0, 4), "meta": {"npc": &"npc_01"}})
		if i == 1200:
			bus.emit_event(&"violation", {"rule_id": "R03", "pos": (vehicle as Node3D).global_position, "severity": "major"})
		var st := ReplayProbe.vehicle_state(vehicle)
		lift_seen = maxf(lift_seen, st.lift)
		tip_low = minf(tip_low, st.fork_tip_height)
		tip_high = maxf(tip_high, st.fork_tip_height)
	bus.emit_event(&"shift_ended", {"scenario_id": "a5_record_test", "result": "done"})
	await process_frame
	await process_frame
	check(not rec.recording and saved_paths.size() == 1, "shift_ended -> finish() saved file")
	if saved_paths.is_empty():
		return false
	var path: String = saved_paths[0]
	print("    file: %s (%d KB)" % [ProjectSettings.globalize_path(path), FileAccess.get_file_as_bytes(path).size() / 1024])
	check(ReplayRecorder.last_path == path, "ReplayRecorder.last_path set")
	check(path.get_file().ends_with("_a5_record_test_normal.json"), "file name YYYYMMDD_HHMMSS_<scenario>_<difficulty>.json")
	var io := ReplayIO.new()
	var data := io.read(path)
	check(not data.is_empty(), "file reads back: " + io.error)
	if data.is_empty():
		return false
	var snaps: Array = data["snapshots"]
	print("    snapshots %d, inputs %d, events %d" % [snaps.size(), (data["inputs"] as Array).size(), (data["events"] as Array).size()])
	check(absi(snaps.size() - 600) <= 1, "snapshot count 600±1 (got %d)" % snaps.size())
	check(int(snaps[0]["tick"]) == 0 and int(snaps[1]["tick"]) == 6, "snapshot ticks 0, 6, ... (relative)")
	var sums: Array = []
	var bad := 0
	for s in snaps:
		var c := ReplayChecksum.compute(s)
		sums.append(c)
		if c != s["checksum"]:
			bad += 1
	check(bad == 0, "every snapshot checksum verifies (%d bad)" % bad)
	check(ReplayChecksum.chain_all(sums) == data["chain_checksum"], "chain_checksum verifies")
	var h: Dictionary = data["header"]
	check(h["scenario_id"] == "a5_record_test" and int(h["seed"]) == 77 and int(h["physics_hz"]) == 60 and int(h["snapshot_hz"]) == 10, "header from shift_started + constants")
	check(h.has("started_at") and h.has("build") and h.has("map_id") and int(h.get("duration_ticks", 0)) >= 3594, "header has started_at/build/map_id/duration_ticks")
	check(int(h["perf_profile"]["physics_hz"]) == 60 and not str(h["perf_profile"]["physics_engine"]).is_empty(), "header records active physics settings")
	var inputs: Array = data["inputs"]
	check(inputs.size() > 10 and int(inputs[0]["tick"]) == 0, "input deltas recorded from tick 0 (%d)" % inputs.size())
	var dec := ReplayIO.decode_inputs(inputs, int(h["duration_ticks"]) + 1)
	var mismatch := -1
	for t in range(0, dec.size(), 13):
		var expected := initial_input if t == 0 and initial_input else Common.auto_input(int(h["start_tick"]) + t)
		if not Contracts.InputState.from_dict(dec[t]).equals(expected):
			mismatch = t
			break
	check(mismatch == -1, "decoded inputs == injected auto inputs (first mismatch %d)" % mismatch)
	var by_sig := {}
	for e in data["events"]:
		by_sig[e["signal"]] = e
	check(by_sig.has("hazard_started") and by_sig["hazard_started"]["pos"] is Array and (by_sig["hazard_started"]["pos"] as Array).size() == 3, "hazard_started stored, Vector3 -> array")
	check(by_sig.has("violation") and by_sig.has("shift_ended") and by_sig.has("shift_started"), "violation, shift_started, shift_ended stored")
	check(absi(int(by_sig["hazard_started"]["tick"]) - 601) <= 2, "event tick relative to start (%d)" % int(by_sig["hazard_started"]["tick"]))
	var f_mid: Dictionary = snaps[300]["forklift"]
	check(f_mid.has_all(["pos", "rot", "vel", "ang_vel", "lift", "tilt", "shift", "speed_kmh", "steer_angle", "wheel_travel", "tip_risk", "flags"]), "forklift snapshot fields (5.5)")
	check((f_mid["flags"] as Dictionary).has_all(["engine", "key_state", "direction", "parking_brake", "seat_belt", "headlamps", "beacon", "horn", "brake_light", "load_attached", "load_id"]), "forklift flags fields (A5-11)")
	var start: Array = snaps[0]["forklift"]["pos"]
	var furthest := 0.0
	for snap in snaps:
		var pos: Array = snap["forklift"]["pos"]
		furthest = maxf(furthest, Vector2(pos[0], pos[2]).distance_to(Vector2(start[0], start[2])))
	check(furthest > 1.0, "recorded trajectory shows vehicle travel (%.1f m)" % furthest)
	# 포크 높이: 스냅샷 값이 ForkTip 마커 높이와 같고, 리프트에 따라 변한다.
	print("    lift max %.2f, ForkTip y %.3f .. %.3f m" % [lift_seen, tip_low, tip_high])
	check(lift_seen > 0.5 and tip_high - tip_low > 0.3, "fork tip height follows lift (from ForkTip marker)")
	var max_tip := 0.0
	for s in snaps:
		max_tip = maxf(max_tip, float(s["forklift"]["fork_tip_height"]))
	check(absf(max_tip - tip_high) < 0.05, "snapshot fork_tip_height matches marker (%.3f vs %.3f)" % [max_tip, tip_high])
	var avg_usec := float(usec_sum) / maxf(frames, 1)
	print("    recorder cost avg %.1f us/frame, max %d us" % [avg_usec, rec.max_frame_usec])
	check(avg_usec < 300.0, "recorder avg cost < 0.3 ms/frame (A5-14)")
	var snap_size := JSON.stringify(snaps[300]).length()
	check(snap_size <= 2048, "snapshot size %d B <= 2 KB" % snap_size)
	# 재생 검사용 사본
	var io2 := ReplayIO.new()
	check(io2.write(Common.RECORD_COPY, data) == OK, "copy to " + Common.RECORD_COPY)
	# 수동 begin/finish/abort
	rec.begin({"scenario_id": "manual"})
	for i in 30:
		await physics_frame
	rec.abort()
	check(not rec.recording and rec.snapshots.is_empty(), "abort() discards")
	main.queue_free()
	await process_frame
	return true
