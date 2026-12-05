extends SceneTree
## A5 G1 검사: 체크섬 성질, 입력 델타 왕복, 합성 3분 리플레이 쓰기·읽기·체크섬 재계산, 헤더 읽기, 손상 파일 오류.
## godot --headless --path game --fixed-fps 60 --script res://tools/test_a5_io.gd

const DIR := "user://a5_test"
const TICKS := 3 * 60 * 60  # 3분
const NPC_COUNT := 6
const CARGO_COUNT := 10

var failures: PackedStringArray = []
var sections_done := 0
const SECTIONS := 5  # 스크립트 오류로 섹션이 중간에 끊기면 PASS하지 않도록


func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok  ", what)
	else:
		failures.append(what)
		printerr("  FAIL ", what)


func _initialize() -> void:
	print("[test_a5_io]")
	DirAccess.make_dir_recursive_absolute(DIR)
	check_checksum()
	check_delta()
	check_file_round_trip()
	check_corrupt()
	check_prune()
	check(sections_done == SECTIONS, "all sections ran to the end (%d/%d)" % [sections_done, SECTIONS])
	if failures.is_empty():
		print("[test_a5_io] PASS")
		quit(0)
	else:
		printerr("[test_a5_io] FAIL %d: %s" % [failures.size(), ", ".join(failures)])
		quit(1)


func check_checksum() -> void:
	var a := synthetic_snapshot(120)
	var b := a.duplicate(true)
	check(ReplayChecksum.compute(a) == ReplayChecksum.compute(b), "checksum: same input -> same value")
	check(ReplayChecksum.compute(a).length() == 8, "checksum: 8 hex chars")
	var c := a.duplicate(true)
	c["forklift"]["pos"][0] = float(a["forklift"]["pos"][0]) + 0.0004
	check(ReplayChecksum.compute(a) == ReplayChecksum.compute(c), "checksum: 0.4 mm -> same")
	var d := a.duplicate(true)
	d["forklift"]["pos"][0] = float(a["forklift"]["pos"][0]) + 0.002
	check(ReplayChecksum.compute(a) != ReplayChecksum.compute(d), "checksum: 2 mm -> different")
	var e := a.duplicate(true)
	(e["npcs"] as Array).reverse()
	check(ReplayChecksum.compute(a) == ReplayChecksum.compute(e), "checksum: npc order independent (id sort)")
	var f := a.duplicate(true)
	var r: Array = f["forklift"]["rot"]
	f["forklift"]["rot"] = [-float(r[0]), -float(r[1]), -float(r[2]), -float(r[3])]
	check(ReplayChecksum.compute(a) == ReplayChecksum.compute(f), "checksum: q and -q same")
	var g := a.duplicate(true)
	g["forklift"]["flags"]["seat_belt"] = not bool(a["forklift"]["flags"]["seat_belt"])
	check(ReplayChecksum.compute(a) != ReplayChecksum.compute(g), "checksum: flag change -> different")
	var h: Dictionary = JSON.parse_string(JSON.stringify(a))
	check(ReplayChecksum.compute(a) == ReplayChecksum.compute(h), "checksum: survives JSON round trip (int->float)")
	var with_sum := a.duplicate(true)
	with_sum["checksum"] = "deadbeef"
	check(ReplayChecksum.compute(a) == ReplayChecksum.compute(with_sum), "checksum: ignores its own key")
	check(ReplayChecksum.chain("00000000", "abc") == ReplayChecksum.chain("00000000", "abc") \
		and ReplayChecksum.chain("00000000", "abc") != ReplayChecksum.chain("00000001", "abc"), "chain deterministic, prev-dependent")
	var diffs := ReplayChecksum.field_diffs(a, d)
	check(diffs.size() == 1 and diffs.has("forklift.pos"), "field_diffs names forklift.pos (%s)" % [diffs.keys()])
	sections_done += 1


func check_delta() -> void:
	var frames := synthetic_inputs(TICKS)
	var enc := ReplayIO.encode_inputs(frames)
	var dec := ReplayIO.decode_inputs(enc, TICKS)
	var ok := dec.size() == TICKS
	for i in range(0, TICKS, 7):
		if not Contracts.InputState.from_dict(dec[i]).equals(frames[i]):
			ok = false
			printerr("    delta mismatch at tick %d" % i)
			break
	check(ok, "delta: decode(encode(frames)) == frames (%d ticks -> %d entries)" % [TICKS, enc.size()])
	check(enc.size() < TICKS / 4, "delta: compact (%d entries)" % enc.size())
	check((enc[0]["in"] as Dictionary).size() == Contracts.InputState.FIELDS.size(), "delta: first frame full")
	var at := ReplayIO.input_at(enc, 5000)
	check(at.equals(frames[5000]), "input_at matches frame")
	sections_done += 1


func check_file_round_trip() -> void:
	var replay := synthetic_replay()
	var size := JSON.stringify(replay["snapshots"][10]).length()
	print("    snapshot size %d bytes (6 NPC, 10 cargo)" % size)
	check(size <= 2048, "snapshot <= 2 KB")
	var path := DIR.path_join("synthetic_3min.json")
	var io := ReplayIO.new()
	var t0 := Time.get_ticks_msec()
	check(io.write(path, replay) == OK, "write ok " + io.error)
	check(not FileAccess.file_exists(path + ".tmp"), "tmp file renamed away")
	var bytes := FileAccess.get_file_as_bytes(path).size()
	var back := io.read(path)
	print("    file %d KB, write+read %d ms" % [bytes / 1024, Time.get_ticks_msec() - t0])
	check(not back.is_empty() and io.error == "", "read ok " + io.error)
	if back.is_empty():
		return
	check((back["snapshots"] as Array).size() == (replay["snapshots"] as Array).size(), "snapshot count kept (%d)" % (back["snapshots"] as Array).size())
	var all_ok := true
	var sums: Array = []
	for s in back["snapshots"]:
		var c := ReplayChecksum.compute(s)
		sums.append(c)
		if c != s["checksum"]:
			all_ok = false
	check(all_ok, "every snapshot checksum recomputes equal after read")
	check(ReplayChecksum.chain_all(sums) == back["chain_checksum"], "chain_checksum recomputes equal")
	var dec := ReplayIO.decode_inputs(back["inputs"], TICKS)
	check(Contracts.InputState.from_dict(dec[9000]).equals(synthetic_inputs(9001)[9000]), "inputs survive file round trip")
	var h := io.read_header(path)
	check(h.get("scenario_id") == "a5_synthetic" and int(h.get("seed", -1)) == 4321, "read_header reads first lines only")
	var first := FileAccess.open(path, FileAccess.READ).get_line()
	check(first.begins_with("{\"schema\":"), "schema is first key in file")
	var list := io.list_replays(DIR)
	check(list.size() >= 1 and str(list[0]["path"]).ends_with(".json"), "list_replays finds file")
	# 체크섬 위조 감지
	var tampered: Dictionary = back.duplicate(true)
	tampered["snapshots"][50]["forklift"]["pos"][0] = float(tampered["snapshots"][50]["forklift"]["pos"][0]) + 0.05
	check(ReplayChecksum.compute(tampered["snapshots"][50]) != tampered["snapshots"][50]["checksum"], "tampered snapshot detected by checksum")
	check(not io.validate(tampered) and io.error.contains("체크섬"), "normal validation rejects tampered snapshot")
	sections_done += 1


func check_corrupt() -> void:
	var io := ReplayIO.new()
	var p1 := DIR.path_join("broken.json")
	var f := FileAccess.open(p1, FileAccess.WRITE)
	f.store_string("{\"schema\":\"inno-forklift-replay-v1\",\n\"header\":{\"map_id\":")
	f.close()
	check(io.read(p1).is_empty() and io.error != "", "truncated file -> error: " + io.error)
	var p2 := DIR.path_join("wrong_schema.json")
	f = FileAccess.open(p2, FileAccess.WRITE)
	f.store_string(JSON.stringify({"schema": "mx22-demo-v1", "header": {}}))
	f.close()
	check(io.read(p2).is_empty() and io.error.contains("형식"), "wrong schema -> error: " + io.error)
	var bad := synthetic_replay(60)
	bad["snapshots"][3]["tick"] = 0
	var p3 := DIR.path_join("bad_order.json")
	io.write(p3, bad)
	check(io.read(p3).is_empty() and io.error != "", "snapshot order broken -> error: " + io.error)
	check(io.read(DIR.path_join("nope.json")).is_empty() and io.error != "", "missing file -> error: " + io.error)
	check(io.read_header(p1).is_empty(), "read_header on broken header -> {}")
	sections_done += 1


func check_prune() -> void:
	var dir := DIR.path_join("prune")
	DirAccess.make_dir_recursive_absolute(dir)
	for i in 23:
		var f := FileAccess.open(dir.path_join("2026010%d_%06d_x_normal.json" % [1, i]), FileAccess.WRITE)
		f.store_string("{}")
		f.close()
	var oldest_sidecar := dir.path_join("20260101_000000_x_normal.report.json")
	var newest_sidecar := dir.path_join("20260101_000022_x_normal.feedback.json")
	for path: String in [oldest_sidecar, newest_sidecar]:
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_string("{}")
		f.close()
	var removed := ReplayIO.prune(dir, 20)
	var left := 0
	for n in DirAccess.get_files_at(dir):
		if n.ends_with(".json") and not n.ends_with(".feedback.json") and not n.ends_with(".report.json"):
			left += 1
	check(removed == 3 and left == 20, "prune keeps newest 20 (removed %d, left %d)" % [removed, left])
	check(not FileAccess.file_exists(dir.path_join("20260101_000000_x_normal.json")), "prune removed oldest")
	check(not FileAccess.file_exists(oldest_sidecar) and FileAccess.file_exists(newest_sidecar),
		"prune keeps sidecars with their recordings")
	check(ReplayIO.make_path("free_drive", "hard").begins_with("user://replays/") and ReplayIO.make_path("free_drive", "hard").ends_with("_free_drive_hard.json"), "make_path format")
	sections_done += 1


# ---------- 합성 데이터: 반지름 12 m 원을 도는 지게차 ----------

func synthetic_inputs(n: int) -> Array:
	var out: Array = []
	var s := Contracts.InputState.new()
	s.key_state = 1
	s.direction = 1
	s.seat_belt = true
	s.headlamps = true
	for t in n:
		if t % 240 == 0:
			s = s.duplicate_state()
			s.steer = snappedf(0.35 + 0.1 * sin(t * 0.01), 0.01)
			s.throttle = 0.6 if (t / 240) % 5 != 4 else 0.0
			s.service_brake = 0.0 if (t / 240) % 5 != 4 else 0.5
			s.lift = 0.0 if (t / 240) % 7 != 3 else 0.5
			s.horn = (t / 240) % 11 == 0
		out.append(s)
	return out


func synthetic_snapshot(tick: int) -> Dictionary:
	var ang := tick * 0.002
	var vs := Contracts.VehicleState.new()
	vs.transform = Transform3D(Basis(Vector3.UP, -ang), Vector3(12.0 * cos(ang), 0.0, 12.0 * sin(ang)))
	vs.linear_velocity = Vector3(-sin(ang), 0, cos(ang)) * 1.44
	vs.speed_kmh = 5.2
	vs.steer_angle = 0.21
	vs.wheel_travel = tick * 0.024
	vs.lift = 0.1
	vs.tip_risk = 0.12
	vs.fork_tip_height = 0.25
	vs.engine_running = true
	vs.key_state = 1
	vs.direction = 1
	vs.seat_belt = true
	vs.seated = true
	vs.headlamps = true
	vs.parking_brake = false
	vs.load_attached = true
	vs.load_id = "pallet_03"
	vs.load_mass = 820.0
	var npcs: Array = []
	for i in NPC_COUNT:
		var a := ang * 0.5 + i
		npcs.append({"id": "npc_%02d" % (i + 1), "pos": [snappedf(20 * cos(a), 0.001), 0.0, snappedf(20 * sin(a), 0.001)],
			"yaw": snappedf(a, 0.0001), "state": "walk"})
	var cargo: Array = []
	for i in CARGO_COUNT:
		cargo.append({"id": "pallet_%02d" % (i + 1), "pos": [i * 1.5, 0.0, -8.0], "rot": [0.0, 0.0, 0.0, 1.0], "attached": i == 2})
	var snap := {"tick": tick, "forklift": ReplayProbe.forklift_snapshot(vs), "npcs": npcs, "cargo": cargo, "night_factor": 0.0}
	snap["checksum"] = ReplayChecksum.compute(snap)
	return snap


func synthetic_replay(ticks := TICKS) -> Dictionary:
	var snaps: Array = []
	var chain := ReplayChecksum.EMPTY_CHAIN
	for t in range(0, ticks + 1, 6):
		var s := synthetic_snapshot(t)
		chain = ReplayChecksum.chain(chain, s["checksum"])
		snaps.append(s)
	var events: Array = [
		{"signal": "hazard_started", "tick": 600, "t": 10.0, "id": "hz_01", "type": "pedestrian_cross", "pos": [5.0, 0.0, 3.0], "meta": {}},
		{"signal": "violation", "tick": 900, "t": 15.0, "rule_id": "R01", "pos": [8.0, 0.0, 9.0]},
	]
	return {"schema": Contracts.REPLAY_SCHEMA,
		"header": {"build": "test", "map_id": Contracts.MAP_ID, "scenario_id": "a5_synthetic", "difficulty": "normal",
			"seed": 4321, "physics_hz": 60, "snapshot_hz": 10, "started_at": "2026-12-05T00:00:00Z", "start_tick": 0},
		"inputs": ReplayIO.encode_inputs(synthetic_inputs(ticks)), "snapshots": snaps, "events": events, "chain_checksum": chain}
