extends SceneTree
## A7 통합 스모크: 합성 리플레이로 E01~E08 판정 키, 사고 묶음 감점, 시나리오 검증을 확인한다.
## godot --headless --path game --fixed-fps 60 --script res://tools/test_a7_integration.gd

const EngineRules := preload("res://scripts/rules/rule_engine.gd")
const Loader := preload("res://scripts/hazard/scenario_loader.gd")

var _errors := 0


func _initialize() -> void:
	_check(Loader.validate(JSON.parse_string(FileAccess.get_file_as_string(Loader.PATH))) == "", "scenarios.json 검증 통과")
	var report: Dictionary = EngineRules.evaluate(_replay())
	var by_check := {}
	for v: Dictionary in report["violations"]:
		by_check[v["check_id"]] = v
	for pair: Array in [["overhead_contact", "R11"], ["facility_damage", "R11"], ["dock_unsafe_entry", "R12"],
			["truck_bed_fall", "R12"], ["tip_over", "R03"], ["stack_top_fall", "R10"], ["ramp_descent_fall", "R10"],
			["vehicle_rollaway", "R09"], ["power_line_approach", "R13"], ["power_line_arc", "R13"]]:
		_check(by_check.has(pair[0]) and by_check[pair[0]]["rule_id"] == pair[1], "%s → %s" % pair)
	if by_check.has("overhead_contact"):
		_check(by_check["overhead_contact"].has("merged_into"), "E01 접촉은 파손에 묶여 감점 없음")
	if by_check.has("tip_over"):
		_check(by_check["tip_over"].has("merged_into"), "E02 이탈 직후 전도는 한 건으로 감점")
	if by_check.has("stack_top_fall"):
		_check(by_check["stack_top_fall"]["incident"]["target_id"] == "c01_top", "E03 대상은 상단 박스")
	if by_check.has("vehicle_rollaway"):
		_check(by_check["vehicle_rollaway"]["tick"] == 1200 and by_check["vehicle_rollaway"]["severity"] == "critical",
			"E05 발생 틱은 밀림 시작, 충돌이면 critical")
	var falls := (report["violations"] as Array).filter(func(v: Dictionary) -> bool: return v["rule_id"] == "R10")
	_check(falls.size() == 2, "낙하 두 건은 R10 두 건(중복 없음)")
	print("[test_a7_integration] 오류 %d건, 점수 %d" % [_errors, report["score"]])
	quit(1 if _errors > 0 else 0)


func _replay() -> Dictionary:
	var events := [
		{"signal": "collision", "tick": 60, "kind": "overhead_structure", "result": "contact", "event_id": "E01",
			"target_id": "e01_pipe_bridge", "cause": "mast_raised"},
		{"signal": "collision", "tick": 62, "kind": "facility_damage", "result": "damaged", "event_id": "E01",
			"target_id": "e01_pipe_bridge", "cause": "mast_raised"},
		{"signal": "zone_entered", "tick": 300, "who": "forklift", "zone_id": "e02_dock_plate", "event_id": "E02",
			"result": "procedure_violation", "cause": "plate_unsecured", "target_id": "e02_cargo_truck"},
		{"signal": "collision", "tick": 330, "kind": "truck_bed_fall", "result": "support_lost",
			"target_id": "e02_cargo_truck", "cause": "plate_unsecured"},
		{"signal": "tip_over", "tick": 400, "trigger": "support_lost"},
		{"signal": "load_event", "tick": 600, "kind": "fell", "event_id": "E03", "partial": true,
			"load_id": "c01_top", "target_id": "c01_top", "parent_load_id": "c01", "cause": "stack_top_hard_brake"},
		{"signal": "load_event", "tick": 900, "kind": "fell", "event_id": "E04", "load_id": "c02",
			"target_id": "c02", "cause": "ramp_forward_descent"},
		{"signal": "hazard_started", "tick": 1200, "id": "rollaway_1", "type": "vehicle_rollaway", "event_id": "E05"},
		{"signal": "hazard_resolved", "tick": 1300, "id": "rollaway_1", "type": "vehicle_rollaway", "outcome": "collided",
			"result": "collided", "target_id": "forklift_player", "cause": "parking_brake_off_exit"},
		{"signal": "hazard_started", "tick": 1500, "id": "line", "type": "power_line_arc", "env_event_id": "E06",
			"params": {"lines": [[[10.0, 3.2, -5.0], [10.0, 3.2, 5.0]]]}},
	]
	var snapshots := []
	for i in range(0, 300):
		var tick := i * 6
		# 1500틱부터 마스트 최상단이 전선 쪽으로 다가간다(2.4 m → 3.1 m).
		var top_y := 2.4 if tick < 1500 else minf(3.1, 2.4 + float(tick - 1500) / 300.0)
		snapshots.append({"tick": tick, "forklift": {"pos": [10.0, 0.0, 0.0], "rot": [0, 0, 0, 1], "speed_kmh": 0.0,
			"lift": 0.0, "fork_tip_height": 0.1, "mast_top": [10.0, top_y, 0.0],
			"flags": {"seat_belt": true, "engine": false, "parking_brake": true}}, "npcs": [], "night_factor": 0.0})
	return {"header": {"difficulty": "normal", "physics_hz": 60, "scenario_id": "test"}, "events": events,
		"snapshots": snapshots, "inputs": []}


func _check(ok: bool, label: String) -> void:
	if not ok:
		_errors += 1
		printerr("실패: ", label)
	else:
		print("통과: ", label)
