extends RefCounted

const Rules := preload("res://scripts/rules/rule_engine.gd")
const REAR_YAW_DEG := 100.0
const REAR_LOOK := "후방 방향 확인"
const HORN_ONLY := "경적 확인 · 후방 방향 확인 기록 없음"
const NO_LOOK := "운전석 기록에서 후방 방향 확인 없음"
const UNKNOWN := "후방 방향 확인 판정 불가"


static func from_file(path: String) -> Dictionary:
	var replay := ReplayIO.new().read(path)
	if replay.get("snapshots", []).is_empty():
		return {}
	var report := ReplayIO.read_report(path)
	if report.is_empty():
		report = Rules.evaluate(replay)
	return analyze(replay, report)


static func analyze(replay: Dictionary, report: Dictionary) -> Dictionary:
	var header: Dictionary = replay.header
	var hz := maxi(1, int(header.get("physics_hz", Contracts.PHYSICS_HZ)))
	var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Rules.RULES_PATH))
	var rule: Dictionary = config.rules.R08
	var difficulty: String = str(header.get("difficulty", "normal"))
	var window := float(rule.get(difficulty, {}).get("reverse_horn_window_s", rule.reverse_horn_window_s))
	var window_ticks := roundi(window * hz)
	var inputs: Array = replay.inputs
	var snapshots: Array = replay.snapshots
	var input_index := 0
	var look_start := -1
	var last_look := -1
	var last_horn := -1
	var looking := false
	var honking := false
	var reversing := false
	var cab_start := -1
	var peak_yaw := 0.0
	var reverse: Array[Dictionary] = []
	var view_seconds := {}
	var moving_seconds := 0.0
	var max_lateral := 0.0
	for index in snapshots.size():
		var sample: Dictionary = snapshots[index]
		var tick := int(sample.tick)
		while input_index < inputs.size() and int(inputs[input_index].tick) <= tick:
			var row: Dictionary = inputs[input_index]
			var delta: Dictionary = row["in"]
			var input_tick := int(row.tick)
			if delta.has("look") and delta.look is Array and delta.look.size() >= 2:
				if look_start < 0:
					look_start = input_tick
				if looking:
					last_look = input_tick - 1
				var yaw := absf(rad_to_deg(float(delta.look[0])))
				peak_yaw = maxf(peak_yaw, yaw)
				looking = yaw > REAR_YAW_DEG
			if delta.has("horn"):
				if honking:
					last_horn = input_tick - 1
				honking = bool(delta.horn)
			input_index += 1

		var truck: Dictionary = sample.forklift
		var flags: Dictionary = truck.get("flags", {})
		if looking or flags.get("looking_back", false):
			last_look = tick
		if honking or flags.get("horn", false):
			last_horn = tick
		var mode := str(sample.get("view", {}).get("mode", ""))
		if mode == "first_person":
			if cab_start < 0:
				cab_start = tick
		else:
			cab_start = -1
		var speed := float(truck.get("speed_kmh", 0.0))
		var is_moving := absf(speed) > Rules.MOVING_KMH
		var is_reverse := speed < -Rules.MOVING_KMH
		if is_reverse and not reversing:
			var first_tick := tick - window_ticks
			var rear := last_look >= maxi(0, first_tick)
			var horn := last_horn >= maxi(0, first_tick)
			var observable := cab_start >= 0 and look_start >= 0 and maxi(cab_start, look_start) <= first_tick
			reverse.append({"tick": tick, "rear": rear, "horn": horn, "observable": observable,
				"look_age": float(tick - last_look) / hz if rear else -1.0,
				"horn_age": float(tick - last_horn) / hz if horn else -1.0})
		reversing = is_reverse
		max_lateral = maxf(max_lateral, absf(float(truck.get("lateral_accel", 0.0))))
		if index + 1 < snapshots.size():
			var seconds := float(int(snapshots[index + 1].tick) - tick) / hz
			view_seconds[mode] = float(view_seconds.get(mode, 0.0)) + seconds
			if is_moving:
				moving_seconds += seconds

	var violations: Array = report.get("violations", [])
	var rules := {}
	var critical := 0
	for violation: Dictionary in violations:
		var id := str(violation.get("rule_id", ""))
		rules[id] = int(rules.get(id, 0)) + 1
		if violation.get("severity") == "critical":
			critical += 1
	var tips := 0
	for event: Dictionary in replay.events:
		if event.get("signal") == "tip_over":
			tips += 1
	return {"hz": hz, "window": window, "reverse": reverse, "view_seconds": view_seconds,
		"peak_yaw": peak_yaw, "moving_seconds": moving_seconds, "max_lateral": max_lateral, "tips": tips, "rules": rules,
		"critical": critical, "violations": violations, "metrics": report.get("metrics", {})}


static func reverse_status(moment: Dictionary) -> String:
	if moment.rear:
		return REAR_LOOK
	if moment.horn:
		return HORN_ONLY
	return NO_LOOK if moment.observable else UNKNOWN


static func review_detail(violation: Dictionary) -> String:
	var detail := str(violation.get("detail", violation.get("title", "위반")))
	if violation.get("rule_id") == "R08" and detail.contains("후진"):
		return "후진 경고 · 게임이 경적 또는 후방 확인 입력을 감지하지 못했습니다."
	return detail
