extends RefCounted
## 녹화 스냅샷과 이벤트에 같은 판정기를 적용한다. 틱은 리플레이 시작 시점 기준이다.

const RULES_PATH := "res://data/rules.json"
const DEFAULT_HZ := 60
const MOVING_KMH := 0.5
const SAFE_OUTCOMES := ["avoided", "stopped", "dismissed"]
const CAMERA_HINTS := {"R03": "side", "R04": "side", "R07": "top", "R09": "top", "R11": "side", "R12": "side", "R13": "side"}
## A7 낙하 이벤트(load_event fell)의 event_id → R10 세부 판정 키. 낙하 한 건은 R10 한 건으로만 감점한다.
const FALL_CHECKS := {"E03": "stack_top_fall", "E04": "ramp_descent_fall"}
## 사고 확정 판정이 같은 대상의 앞선 절차 위반·접촉을 흡수한다(기록은 남기고 감점만 한 번). 값: [흡수할 check_id, 창(초)].
const SUPERSEDES := {"facility_damage": [["overhead_contact"], 5.0], "truck_bed_fall": [["dock_unsafe_entry"], 30.0],
	"power_line_arc": [["power_line_approach"], 30.0], "vapor_ignition": [["ungrounded_vapor_entry"], 60.0]}
## E02 적재함 이탈 직후 전도는 같은 사고로 보고 한 번만 감점한다.
const DOCK_TIP_WINDOW_S := 5.0

var _config: Dictionary
var _rules: Dictionary
var _difficulty: String
var _hz: int
var _tick := 0
var _position := Vector3.ZERO
var _has_position := false
var _distance := 0.0
var _max_speed := 0.0
var _max_risk := 0.0
var _violations: Array[Dictionary] = []
var _segments: Dictionary = {}
var _handling_since: Dictionary = {}
var _zones: Dictionary = {}
var _hazards: Dictionary = {}
var _hazard_moments: Array[Dictionary] = []
var _approaches: Dictionary = {}
var _delivered: Dictionary = {}
var _orders := -1
var _confirmed_deliveries := -1
var _last_horn := -100000
var _last_look := -100000
var _horn_held := false
var _look_held := false
var _belt_reported := false
var _reversing := false
var _seated := false
var _call_until := -1
var _phone_id := ""
var _phone_move_reported := false
var _night_since := -1
var _night_reported := false
var _ending := false
var _engine_running := false
var _parking_findings: Dictionary = {}
var _vehicle: Dictionary = {}
var _check_rules: Dictionary = {}  # check_id → rule_id
var _env_models: Array = []  # 환경 사고(E06~E08) 판정 모델. 실시간과 재평가가 같은 스냅샷을 넣는다.


func _init(difficulty := "normal", hz := DEFAULT_HZ) -> void:
	_config = JSON.parse_string(FileAccess.get_file_as_string(RULES_PATH))
	_rules = _config["rules"].duplicate(true)
	for rule: Dictionary in _rules.values():
		rule.merge(rule.get(difficulty, {}), true)
	_difficulty = difficulty
	_hz = maxi(1, hz)
	for rule_id: String in _rules:
		for check_id: String in _rules[rule_id].get("checks", {}):
			_check_rules[check_id] = rule_id


static func evaluate(replay: Dictionary, difficulty := "") -> Dictionary:
	var header: Dictionary = replay.get("header", {})
	var level := difficulty if not difficulty.is_empty() else str(header.get("difficulty", "normal"))
	var engine := new(level, int(header.get("physics_hz", DEFAULT_HZ)))
	var events: Array = replay.get("events", [])
	var inputs: Array = replay.get("inputs", [])
	var index := 0
	var input_index := 0
	for snapshot: Dictionary in replay.get("snapshots", []):
		var tick := int(snapshot["tick"])
		var start := index
		while index < events.size() and int(events[index].get("tick", 0)) <= tick:
			index += 1
		var input_start := input_index
		while input_index < inputs.size() and int(inputs[input_index]["tick"]) <= tick:
			input_index += 1
		engine.push(snapshot, events.slice(start, index), inputs.slice(input_start, input_index))
	for event: Dictionary in events.slice(index):
		engine._event(event)
	engine._finish_parking()
	return engine.report(str(header.get("scenario_id", "")))


func push(snapshot: Dictionary, events: Array, inputs: Array = []) -> Array[Dictionary]:
	var previous_count := _violations.size()
	_tick = int(snapshot["tick"])
	_vehicle = snapshot.get("forklift", {})
	var pos := _vec(_vehicle.get("pos", []))
	if _has_position:
		_distance += pos.distance_to(_position)
	_position = pos
	_has_position = true
	for event: Dictionary in events:
		_event(event)
	_update_input_history(inputs)
	_step_env(_vehicle)
	_check_vehicle(snapshot)
	_finish_parking()
	return _violations.slice(previous_count)


func _update_input_history(inputs: Array) -> void:
	for row: Dictionary in inputs:
		var tick := int(row["tick"])
		var delta: Dictionary = row["in"]
		if delta.has("horn"):
			if _horn_held:
				_last_horn = maxi(_last_horn, tick - 1)
			_horn_held = bool(delta["horn"])
		if delta.has("look"):
			if _look_held:
				_last_look = maxi(_last_look, tick - 1)
			var look: Array = delta["look"]
			_look_held = not look.is_empty() and absf(float(look[0])) > deg_to_rad(100.0)
	if _horn_held:
		_last_horn = _tick
	if _look_held:
		_last_look = _tick


func _event(event: Dictionary) -> void:
	var tick := int(event.get("tick", _tick))
	var id := str(event.get("id", ""))
	var kind := str(event.get("kind", ""))
	var pos: Array = _coords(_vec(event.get("pos", _coords(_position))))
	match str(event.get("signal", "")):
		"collision":
			if kind == "npc":
				_add_incident("R01", "pedestrian_collision", "보행자와 충돌했습니다.", event, pos,
					str(event.get("other_id", "")), "contact")
			elif kind == "rack" and float(event.get("impulse", 0.0)) >= float(_rules.R10.rack_impulse):
				_add_incident("R10", "rack_collision", "적재 랙에 강하게 충돌했습니다.", event, pos,
					str(event.get("other_id", "")), "contact")
			elif kind == "overhead_structure":
				_add_incident("R11", "overhead_contact", "마스트나 화물 상단이 높이 제한 구조물에 닿았습니다.", event, pos,
					_target(event), str(event.get("cause", "")))
			elif kind == "facility_damage":
				_add_incident("R11", "facility_damage", "마스트 상단 충돌로 시설물이 파손됐습니다.", event, pos,
					_target(event), str(event.get("cause", "")), "critical")
			elif kind == "truck_bed_fall":
				_add_incident("R12", "truck_bed_fall", "도크 적재함 진입 중 바퀴가 지지를 잃고 떨어졌습니다.", event, pos,
					_target(event), str(event.get("cause", "")), "critical")
		"tip_over":
			var tip := _add_incident("R03", "tip_over", "차량이 전도됐습니다.", event, pos, "forklift",
				str(event.get("trigger", event.get("cause", ""))), "critical")
			var fall := _recent("truck_bed_fall", "", tick, DOCK_TIP_WINDOW_S)
			if not fall.is_empty():
				_absorb(tip, fall)
		"phone_event":
			match str(event.get("state", "")):
				"answered":
					_call_until = tick + _ticks(_rules.R05.call_s)
					_phone_id = id
					_phone_move_reported = false
					_add("R05", "phone_answered", tick, "훈련 중 전화를 받았습니다.", {"phone_id": id}, "", pos)
				"dismissed", "ignored", "ended":
					_call_until = -1
					_phone_id = ""
		"hazard_started":
			var type := str(event.get("type", ""))
			_hazards[id] = {"id": id, "tick": tick, "t": float(tick) / _hz, "type": type}
			if event.has("env_event_id"):
				_start_env(event, tick)
			_hazard_moments.append(_moment(tick, _hazard_name(type), "top" if type == "night_start" else "follow"))
			if type in ["intruder", "blocked_aisle"]:
				_approaches[id] = {"pos": _vec(pos), "has_pos": event.has("pos"), "near_tick": -1, "late_tick": -1}
		"hazard_resolved":
			var outcome := str(event.get("outcome", ""))
			var hazard: Dictionary = _hazards.get(id, {"id": id, "type": event.get("type", "")})
			hazard["outcome"] = outcome
			hazard["response_time"] = event.get("response_time", 0.0)
			_hazards[id] = hazard
			_close_approach(id, outcome, tick)
			if event.has("env_event_id") and bool(event.get("external", false)):
				for model: EnvHazardModel in _env_models:
					if model.hazard_id == id:
						model.finish(tick)
			if str(hazard.get("type", "")) == "vehicle_rollaway":
				_add_rollaway(event, hazard, pos)
		"zone_entered", "zone_exited":
			if event.get("who") == "forklift":
				var zone := str(event.get("zone_id", ""))
				if event["signal"] == "zone_entered":
					_zones[zone] = true
					if str(event.get("result", "")) == "procedure_violation" and str(event.get("event_id", "")) == "E02":
						_add_incident("R12", "dock_unsafe_entry", "도크 신호가 빨강인 상태에서 연결판에 진입했습니다.",
							event, pos, str(event.get("target_id", "e02_cargo_truck")), str(event.get("cause", "")))
				else:
					_zones.erase(zone)
		"load_event":
			if kind == "fell":
				var fall_event := str(event.get("event_id", ""))
				var detail := "운반 중 화물이 떨어졌습니다."
				if fall_event == "E03":
					detail = "급조작으로 다단 화물의 상단 박스가 떨어졌습니다."
				elif fall_event == "E04":
					detail = "경사로를 전진으로 내려가다 화물이 앞으로 미끄러져 떨어졌습니다."
				_add_incident("R10", FALL_CHECKS.get(fall_event, "cargo_fall"), detail, event, pos,
					str(event.get("target_id", event.get("load_id", ""))), str(event.get("cause", "")), "critical")
			elif kind == "delivered":
				var load_id := str(event.get("load_id", ""))
				if not load_id.is_empty():
					_delivered[load_id] = true
		"shift_ended":
			_ending = true
			_tick = maxi(_tick, tick)
			_orders = int(event.get("loads_total", -1))
			_confirmed_deliveries = int(event.get("loads_delivered", -1))
			for pending_id: String in _approaches.keys():
				_close_approach(pending_id, "", tick)


func _check_vehicle(snapshot: Dictionary) -> void:
	var flags: Dictionary = _vehicle.get("flags", {})
	var signed_speed := float(_vehicle.get("speed_kmh", 0.0))
	var speed := absf(signed_speed)
	var risk := float(_vehicle.get("tip_risk", 0.0))
	var height := _fork_height()
	_max_speed = maxf(_max_speed, speed)
	_max_risk = maxf(_max_risk, risk)
	if flags.get("horn", false):
		_last_horn = _tick
	if flags.get("looking_back", false):
		_last_look = _tick
	_check_people(snapshot.get("npcs", []), speed)
	_segment("R03", "tip_risk", risk >= float(_rules.R03.tip_risk_warn),
		"전도 위험 수치가 기준을 넘었습니다.", {"tip_risk": risk})
	var lateral := absf(float(_vehicle.get("lateral_accel", 0.0)))
	var handling: Dictionary = _rules.R04
	var raised_speed := _handling_sustained("raised",
		height > float(handling.raised_fork_m) and speed > float(handling.raised_speed_kmh),
		float(handling.raised_hold_s))
	var fast_turn := _handling_sustained("turn",
		speed >= float(handling.turn_min_speed_kmh) and lateral > float(handling.lateral_accel),
		float(handling.turn_hold_s))
	_segment("R04", "handling", fast_turn or raised_speed,
		"횡가속이 급조작 기준을 넘었습니다." if fast_turn else "포크를 높이 올린 상태에서 빠르게 이동했습니다.",
		{"lateral_accel": lateral, "fork_height_m": height, "speed_kmh": speed},
		"fast_turn" if fast_turn else "raised_fork_speed")
	if _tick < _call_until and speed > float(_rules.R05.move_speed_kmh) and not _phone_move_reported:
		_phone_move_reported = true
		_add("R05", "phone_movement", _tick, "통화 중 차량을 움직였습니다.",
			{"speed_kmh": speed, "phone_id": _phone_id})
	_check_night(float(snapshot.get("night_factor", 0.0)), flags, speed)
	_check_driving(flags, signed_speed)
	var mass := float(_vehicle.get("load_mass", 0.0))
	_segment("R10", "overload", mass > float(_rules.R10.overload_kg),
		"정격 기준보다 무거운 화물을 운반했습니다.", {"load_mass": mass})
	var seated := bool(flags.get("seated", false))
	var engine := bool(flags.get("engine", false))
	if speed > MOVING_KMH:
		_parking_findings.clear()
	if (_seated and not seated) or (_engine_running and not engine and speed <= MOVING_KMH):
		_check_parking()
	_seated = seated
	_engine_running = engine


func _check_people(npcs: Array, speed: float) -> void:
	var closest := INF
	var closest_id := ""
	var npc_positions := {}
	for npc: Dictionary in npcs:
		var id := str(npc.get("id", ""))
		var pos := _vec(npc.get("pos", []))
		npc_positions[id] = pos
		var distance := _horizontal_distance(pos, _position)
		if str(npc.get("state", "")).to_lower() != "hit" and distance < closest:
			closest = distance
			closest_id = id
	var rule: Dictionary = _rules.R02
	var near := closest < float(rule.distance_m) and speed > float(rule.speed_kmh)
	_segment("R02", "pedestrian_near_miss", near, "보행자 가까이에서 충분히 서행하지 않았습니다.",
		{"distance_m": closest, "speed_kmh": speed, "npc_id": closest_id,
			"penalty_factor": 0.5 if _tick - _last_horn <= _ticks(rule.horn_window_s) else 1.0})
	for id: String in _approaches:
		var approach: Dictionary = _approaches[id]
		var npc_id := "npc_hazard_" + id
		if npc_positions.has(npc_id):
			approach["pos"] = npc_positions[npc_id]
			approach["has_pos"] = true
		if not approach["has_pos"] or approach.get("stopped", false):
			continue
		if int(approach["near_tick"]) < 0:
			if _horizontal_distance(approach["pos"], _position) > float(_rules.R06.distance_m):
				continue
			approach["near_tick"] = _tick
		if _tick - int(approach["near_tick"]) > _ticks(_rules.R06.stop_within_s) and int(approach["late_tick"]) < 0:
			approach["late_tick"] = _tick
			approach["late_pos"] = _coords(_position)
		if speed <= float(_rules.R06.stop_speed_kmh):
			approach["stopped"] = true


func _close_approach(id: String, outcome: String, tick: int) -> void:
	if not _approaches.has(id):
		return
	var approach: Dictionary = _approaches[id]
	var late_tick := int(approach["late_tick"])
	if late_tick >= 0 and outcome != "collided":
		_add("R06", "hazard_stop_delay", late_tick, "돌발 접근 후 정지까지 허용 시간을 넘겼습니다.",
			{"hazard_id": id, "stop_within_s": _rules.R06.stop_within_s, "resolved_tick": tick},
			"", approach["late_pos"])
	_approaches.erase(id)


func _check_night(night: float, flags: Dictionary, speed: float) -> void:
	if night < float(_rules.R07.night_factor) or speed <= MOVING_KMH or (flags.get("headlamps", false) and flags.get("beacon", false)):
		_night_since = -1
		_night_reported = false
		return
	if _night_since < 0:
		_night_since = _tick
	if not _night_reported and _tick - _night_since >= _ticks(_rules.R07.grace_s):
		_night_reported = true
		_add("R07", "night_lights_off", _tick, "야간에 전조등과 경광등을 모두 켜지 않고 주행했습니다.",
			{"headlamps": flags.get("headlamps", false), "beacon": flags.get("beacon", false)})


func _check_driving(flags: Dictionary, signed_speed: float) -> void:
	var speed := absf(signed_speed)
	if not _belt_reported and speed > MOVING_KMH and not flags.get("seat_belt", false):
		_belt_reported = true
		_add("R08", "seat_belt_off", _tick, "안전벨트를 매지 않고 주행했습니다.", {"speed_kmh": speed})
	var warehouse := _zones.has("warehouse")
	var limit: float = _rules.R08.warehouse_speed_kmh if warehouse else _rules.R08.yard_speed_kmh
	_segment("R08", "overspeed", speed > limit, "%s 제한 속도를 초과했습니다." % ("창고" if warehouse else "야드"),
		{"speed_kmh": speed, "limit_kmh": limit})
	var reverse := signed_speed < -MOVING_KMH or (int(flags.get("direction", 0)) < 0 and speed > MOVING_KMH)
	if reverse and not _reversing and _tick - maxi(_last_horn, _last_look) > _ticks(_rules.R08.reverse_horn_window_s):
		_add("R08", "unchecked_reverse", _tick, "경적을 울리거나 후방을 확인하지 않고 후진했습니다.", {}, "info")
	_reversing = reverse


func _finish_parking() -> void:
	if _ending:
		_check_parking()
		_ending = false


func _check_parking() -> void:
	if _vehicle.is_empty():
		return
	var flags: Dictionary = _vehicle.get("flags", {})
	var height := _fork_height()
	# 실차 리그의 최저 자세에도 마커 오프셋이 있으므로 상승 상태도 함께 확인한다.
	var high := height > float(_rules.R09.fork_lowered_m) and float(_vehicle.get("lift", 0.0)) > 0.01
	_parking_finding("fork_not_lowered", high, "포크를 내리지 않고 작업을 마쳤습니다.", {"fork_height_m": height})
	_parking_finding("parking_brake_off", not flags.get("parking_brake", true), "주차 브레이크를 걸지 않았습니다.", {})
	_parking_finding("engine_left_running", flags.get("engine", false), "시동을 끄지 않고 작업을 마쳤습니다.", {})


func _parking_finding(id: String, active: bool, detail: String, evidence: Dictionary) -> void:
	if not active:
		_parking_findings.erase(id)
	elif not _parking_findings.has(id):
		_parking_findings[id] = true
		_add("R09", id, _tick, detail, evidence)


func _handling_sustained(key: String, active: bool, hold_s: float) -> bool:
	if not active:
		_handling_since.erase(key)
		return false
	if not _handling_since.has(key):
		_handling_since[key] = _tick
	return _tick - int(_handling_since[key]) >= _ticks(hold_s)


func _segment(id: String, key: String, active: bool, detail: String, evidence: Dictionary, check_id := "") -> void:
	if not active:
		_segments.erase(key)
		return
	if not _segments.has(key):
		_segments[key] = _add(id, key if check_id.is_empty() else check_id, _tick, detail, evidence)
	var violation: Dictionary = _segments[key]
	violation["evidence"]["duration_s"] = float(_tick - int(violation["tick"])) / _hz


func _add_incident(id: String, check_id: String, detail: String, event: Dictionary,
		pos: Array, target_id: String, cause: String, severity := "") -> Dictionary:
	var tick := int(event.get("tick", _tick))
	var violation := _add(id, check_id, tick, detail, event, severity, pos)
	violation["incident"] = {"tick": tick, "target_id": target_id, "cause": cause, "outcome": check_id}
	if SUPERSEDES.has(check_id):
		var rule: Array = SUPERSEDES[check_id]
		for prior_check: String in rule[0]:
			var prior := _recent(prior_check, target_id, tick, float(rule[1]))
			if not prior.is_empty():
				_absorb(prior, violation)
	return violation


static func _target(event: Dictionary) -> String:
	return str(event.get("target_id", event.get("other_id", "")))


## tick 이전 window_s 안의 같은 check_id(대상이 비면 대상 무관) 기록 중 가장 최근 것.
func _recent(check_id: String, target_id: String, tick: int, window_s: float) -> Dictionary:
	for i in range(_violations.size() - 1, -1, -1):
		var item: Dictionary = _violations[i]
		if item["check_id"] != check_id or int(item["tick"]) > tick or tick - int(item["tick"]) > _ticks(window_s):
			continue
		if target_id.is_empty() or item.get("incident", {}).get("target_id", "") == target_id:
			return item
	return {}


## 같은 사고로 묶인 기록은 남기고 감점만 없앤다.
func _absorb(item: Dictionary, into: Dictionary) -> void:
	item["evidence"]["penalty_factor"] = 0.0
	item["merged_into"] = {"check_id": into["check_id"], "tick": into["tick"]}


## E05: 하차 뒤 차량이 밀린 사고. 발생 틱은 밀림이 확정된 hazard_started 틱이다.
func _add_rollaway(event: Dictionary, hazard: Dictionary, pos: Array) -> void:
	var record := event.duplicate(true)
	record["tick"] = int(hazard.get("tick", event.get("tick", _tick)))
	var result := str(event.get("result", event.get("outcome", "")))
	var collided := result == "collided" or str(event.get("outcome", "")) == "collided"
	var violation := _add_incident("R09", "vehicle_rollaway",
		"주차 브레이크를 걸지 않고 내린 뒤 차량이 밀려 %s." % ("충돌했습니다" if collided else "움직였습니다"),
		record, pos, str(event.get("target_id", "forklift_player")), str(event.get("cause", "parking_brake_off_exit")),
		"critical" if collided else "warn")
	violation["incident"]["result"] = result


func _start_env(event: Dictionary, tick: int) -> void:
	for model: EnvHazardModel in _env_models:
		if model.hazard_id == str(event.get("id", "")):
			return
	var model := EnvHazardModel.create({"id": event.get("id", ""), "event_id": event["env_event_id"],
		"params": event.get("params", {})}, tick)
	if model:
		_env_models.append(model)


## EnvHazardModel 기록 중 감점 대상(scored)만 규칙 위반으로 옮긴다. 감점 없는 기록은 리플레이 이벤트에 남아 있다.
func _step_env(forklift: Dictionary) -> void:
	for model: EnvHazardModel in _env_models:
		for record: Dictionary in model.step(_tick, forklift):
			if not bool(record.get("scored", false)):
				continue
			var check_id := str(record["check_id"])
			var rule_id := str(_check_rules.get(check_id, ""))
			if rule_id.is_empty():
				continue
			var evidence: Dictionary = record.get("evidence", {}).duplicate(true)
			evidence["hazard_id"] = record.get("hazard_id", "")
			evidence["event_id"] = record.get("event_id", "")
			evidence["tick"] = int(record.get("env_tick", _tick))
			_add_incident(rule_id, check_id, str(record.get("detail", "")), evidence, record.get("pos", []),
				str(record.get("target_id", "")), str(record.get("cause", "")), str(record.get("severity", "")))


func _add(id: String, check_id: String, tick: int, detail: String, evidence: Dictionary,
		severity := "", pos := []) -> Dictionary:
	var rule: Dictionary = _rules[id]
	var violation := {"rule_id": id, "check_id": check_id, "judgment_type": rule["checks"][check_id],
		"tick": tick, "t": float(tick) / _hz, "title": rule["title"],
		"pos": _coords(_position) if pos.is_empty() else pos, "detail": detail, "evidence": evidence.duplicate(true),
		"severity": rule["severity"] if severity.is_empty() else severity}
	_violations.append(violation)
	return violation


func report(scenario_id: String) -> Dictionary:
	var hazards := _hazards.values()
	var delivered := _confirmed_deliveries if _confirmed_deliveries >= 0 else _delivered.size()
	var weights: Dictionary = _config["score"]
	var multiplier := float(_config["difficulty_multiplier"].get(_difficulty, 1.0))
	var points := float(weights["start"]) + delivered * float(weights["bonus_delivery"])
	var clean := 0
	var response_sum := 0.0
	for hazard: Dictionary in hazards:
		if hazard.get("outcome") in SAFE_OUTCOMES:
			clean += 1
			response_sum += float(hazard.get("response_time", 0.0))
	points += clean * float(weights["bonus_clean_hazard"])
	var violations := _violations.duplicate(true)
	violations.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["tick"]) < int(b["tick"]))
	var moments := _hazard_moments.duplicate(true)
	var warned := 0
	var near_misses := 0
	for violation: Dictionary in violations:
		var id := str(violation["rule_id"])
		var severity := str(violation["severity"])
		points -= float(weights[severity]) * multiplier * float(violation["evidence"].get("penalty_factor", 1.0))
		if id == "R02":
			near_misses += 1
		if severity == "critical" or (severity == "warn" and warned < 5):
			moments.append(_moment(int(violation["tick"]), violation["title"], CAMERA_HINTS.get(id, "follow")))
		if severity == "warn":
			warned += 1
	moments.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["tick"]) < int(b["tick"]))
	var score := clampi(roundi(points), 0, 100)
	var grade := "D"
	for boundary: Array in _config["grades"]:
		if score >= int(boundary[0]):
			grade = str(boundary[1])
			break
	return {"schema": Contracts.REPORT_SCHEMA, "scenario_id": scenario_id, "difficulty": _difficulty,
		"score": score, "grade": grade, "violations": violations, "key_moments": moments, "hazards": hazards,
		"metrics": {"duration_s": float(_tick) / _hz, "distance_m": _distance, "max_speed_kmh": _max_speed,
			"max_tip_risk": _max_risk, "loads_total": maxi(0, _orders), "loads_delivered": delivered,
			"near_miss_count": near_misses, "clean_hazards": clean,
			"avg_hazard_response_s": response_sum / maxi(1, clean)}}


func _fork_height() -> float:
	return float(_vehicle.get("fork_tip_height", _position.y + 1.5 * float(_vehicle.get("lift", 0.0)))) - _position.y


func _ticks(seconds: float) -> int:
	return roundi(seconds * _hz)


func _moment(tick: int, label: String, camera: String) -> Dictionary:
	return {"tick": tick, "t": float(tick) / _hz, "label": label, "camera_hint": camera}


static func _vec(pos: Array) -> Vector3:
	return Vector3(float(pos[0]), float(pos[1]), float(pos[2])) if pos.size() >= 3 else Vector3.ZERO


static func _coords(pos: Vector3) -> Array:
	return [pos.x, pos.y, pos.z]


static func _horizontal_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z))


static func _hazard_name(type: String) -> String:
	return {"pedestrian_cross": "보행자 횡단", "phone": "전화 알림", "intruder": "돌발 접근",
		"tip_risk_bait": "운반 독촉", "blocked_aisle": "통로 장애물", "night_start": "야간 전환",
		"dock_transfer": "도크 적재 작업", "vehicle_rollaway": "하차 후 차량 밀림", "power_line_arc": "고압선 접근",
		"static_ignition": "정전기 착화 위험", "low_visibility": "저시정"}.get(type, "위험 이벤트")
