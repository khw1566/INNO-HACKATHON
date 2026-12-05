extends RefCounted
## A4 목업 데이터: 합성 Report(inno-forklift-report-v1), 피드백, 미션 HUD 데이터, 미니맵 구역.
## A6 data/samples/report_sample.json이 있으면 load_report_sample()이 그것을 우선한다.

const REPORT_SAMPLE := "res://data/samples/report_sample.json"
const FeedbackTemplates := preload("res://scripts/feedback/feedback_templates.gd")


## A6 합성 보고서가 있으면 그것, 없으면 내장 목업.
static func load_report_sample() -> Dictionary:
	if FileAccess.file_exists(REPORT_SAMPLE):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(REPORT_SAMPLE))
		if parsed is Dictionary and parsed.get("schema", "") == Contracts.REPORT_SCHEMA:
			return parsed
	return report()


static func report() -> Dictionary:
	var v := func(rule: String, sev: String, sec: float, title: String, detail: String, pos: Array) -> Dictionary:
		return {"rule_id": rule, "severity": sev, "tick": int(sec * Contracts.PHYSICS_HZ), "t": sec, "pos": pos,
			"title": title, "detail": detail, "evidence": {}}
	return {
		"schema": Contracts.REPORT_SCHEMA,
		"score": 74, "grade": "B",
		"scenario_id": "day_shift_01", "difficulty": "normal",
		"metrics": {"duration_s": 412.0, "distance_m": 386.5, "max_speed_kmh": 11.2, "loads_delivered": 5,
			"loads_total": 6, "near_miss_count": 2, "max_tip_risk": 0.82, "avg_hazard_response_s": 1.9},
		"violations": [
			v.call("R08", "warn", 21.0, "안전벨트 미착용 주행", "벨트를 매지 않고 12초간 주행했습니다.", [2.0, 0.0, 6.0]),
			v.call("R02", "warn", 96.5, "보행자 근접 통과", "보행자 1.2 m 옆을 6.4 km/h로 지나갔습니다.", [-8.0, 0.0, 12.0]),
			v.call("R05", "critical", 151.0, "운전 중 전화 받기", "주행 중 휴대폰 통화를 받았습니다.", [4.0, 0.0, -3.0]),
			v.call("R01", "critical", 192.0, "보행자 충돌", "창고 통로에서 보행자와 충돌했습니다.", [-14.0, 0.0, 9.0]),
			v.call("R03", "warn", 240.4, "전도 위험 0.82", "포크를 1.4 m 올린 채 급선회했습니다.", [-20.0, 0.0, 4.0]),
			v.call("R08", "warn", 288.0, "창고 내 과속", "창고 안에서 13 km/h로 주행했습니다.", [-18.0, 0.0, 10.0]),
			v.call("R09", "info", 405.0, "포크 미하강 주차", "시동을 끄기 전에 포크를 내리지 않았습니다.", [0.0, 0.0, 0.0]),
		],
		"key_moments": [
			{"tick": 5790, "t": 96.5, "label": "보행자 근접", "camera_hint": "follow"},
			{"tick": 11520, "t": 192.0, "label": "보행자 충돌", "camera_hint": "top"},
			{"tick": 14424, "t": 240.4, "label": "전도 위험 최고", "camera_hint": "side"},
		],
		"hazards": [
			{"id": "e1", "type": "pedestrian_cross", "t": 94.0, "outcome": "ignored"},
			{"id": "e2", "type": "phone", "t": 148.0, "outcome": "answered"},
			{"id": "e3", "type": "intruder", "t": 189.0, "outcome": "collided"},
			{"id": "e4", "type": "tip_risk_bait", "t": 236.0, "outcome": "ignored"},
		],
	}


## 오프라인 템플릿 피드백(LLM 계약 5.7과 같은 구조). A6 feedback_templates.gd가 없을 때만 쓴다.
static func feedback(rep: Dictionary) -> Dictionary:
	var improvements: Array = []
	for v: Dictionary in rep.get("violations", []):
		if improvements.size() >= 5:
			break
		if v.get("severity", "") == "info":
			continue
		improvements.append({"rule_id": v.get("rule_id", ""), "tick": int(v.get("tick", 0)), "advice": advice_for(str(v.get("rule_id", "")))})
	var score := int(rep.get("score", 0))
	var summary := "훈련 점수는 %d점입니다." % score
	if not improvements.is_empty():
		summary += " 기록된 위반과 개선점을 리플레이에서 확인하세요."
	var strengths: Array[String] = []
	var metrics: Dictionary = rep.get("metrics", {})
	var delivered := int(metrics.get("loads_delivered", 0))
	var assigned := int(metrics.get("loads_total", 0))
	if delivered > 0 and assigned > 0:
		strengths.append("배정된 화물 %d개 중 %d개를 운반했습니다." % [assigned, delivered])
	var next_tip := str(improvements[0].advice) if not improvements.is_empty() else ""
	return {"ok": true, "offline": true, "summary": summary, "strengths": strengths,
		"improvements": improvements, "next_tip": next_tip}


static func advice_for(rule_id: String) -> String:
	return FeedbackTemplates.advice_for(rule_id)


## A6 Shift.get_hud_data()와 같은 키. t초에 따라 값이 바뀐다.
static func hud_data(t: float) -> Dictionary:
	return {"cash": 125000 + int(t) * 10, "xp": int(t * 2.0) % 100, "tier": 2,
		"clock_text": "%02d:%02d" % [9 + int(t / 60.0) % 12, int(t) % 60],
		"order_text": "창고 A-2 → 트럭 3번 슬롯", "progress": [2, 5], "time_left_s": maxf(0.0, 420.0 - t),
		"target_pos": [18.0, 0.0, -12.0]}


## A1 get_minimap_zones() 형식(rect는 XZ 평면). 맵 디자인 배치를 대략 흉내 낸 70 × 45 m.
static func minimap_zones() -> Array[Dictionary]:
	return [
		{"zone_id": "road", "rect": Rect2(-35, -22.5, 8, 45), "color": Color("#6f7470")},
		{"zone_id": "ramp", "rect": Rect2(-27, -4, 8, 8), "color": Color("#8b8f86")},
		{"zone_id": "guardhouse", "rect": Rect2(-27, 6, 6, 5), "color": Color("#9a8b6a")},
		{"zone_id": "dorm", "rect": Rect2(-18, -22.5, 14, 9), "color": Color("#a08f74")},
		{"zone_id": "warehouse", "rect": Rect2(-2, -22.5, 22, 16), "color": Color("#7d8a7a")},
		{"zone_id": "loading_dock", "rect": Rect2(22, -10, 13, 16), "color": Color("#8a8370")},
		{"zone_id": "truck_bay", "rect": Rect2(4, 12, 20, 9), "color": Color("#6d7a86")},
		{"zone_id": "toilet", "rect": Rect2(-10, 15, 5, 5), "color": Color("#8c7f8e")},
		{"zone_id": "pedestrian_walk", "rect": Rect2(-19, -6, 40, 2.5), "color": Color("#c9b25a")},
	]


static func replay(rep: Dictionary) -> Dictionary:
	var duration := maxf(8.0, float(rep.get("metrics", {}).get("duration_s", 0.0)))
	var events: Array = []
	for violation: Dictionary in rep.get("violations", []):
		var event := violation.duplicate()
		event["signal"] = "violation"
		events.append(event)
		duration = maxf(duration, float(event.get("tick", 0)) / Contracts.PHYSICS_HZ)
	for hazard: Dictionary in rep.get("hazards", []):
		events.append({
			"signal": "hazard_started", "tick": roundi(float(hazard.get("t", 0)) * Contracts.PHYSICS_HZ),
			"title": str(hazard.get("type", "")),
		})
	var snapshots: Array = []
	var inputs: Array = []
	var last_tick := ceili(duration * Contracts.PHYSICS_HZ)
	var step := Contracts.PHYSICS_HZ / 2
	for index in range(ceili(float(last_tick) / step) + 1):
		var tick := mini(index * step, last_tick)
		var t := float(tick) / Contracts.PHYSICS_HZ
		var phase := t * 0.12
		var state := Contracts.VehicleState.new()
		state.transform = Transform3D(Basis(Vector3.UP, atan2(12.0 * cos(phase), -8.0 * sin(phase))),
			Vector3(12.0 * sin(phase), 0.0, 8.0 * cos(phase)))
		state.speed_kmh = (Vector2(12.0 * cos(phase), 8.0 * sin(phase))).length() * 0.12 * 3.6
		state.lift = (1.0 + sin(t * 0.24)) * 0.18
		state.fork_tip_height = 0.12 + state.lift * 2.2
		state.tip_risk = 0.2 + 0.6 * pow(maxf(0.0, sin(t * 0.087)), 6.0)
		state.wheel_travel = t * 1.2
		state.engine_running = true
		var input := Contracts.InputState.new()
		input.steer = sin(phase) * 0.35
		input.throttle = 0.42 + 0.14 * cos(phase)
		input.service_brake = maxf(0.0, -cos(phase) * 0.31)
		input.lift = cos(t * 0.24) * 0.24
		input.direction = 1
		input.seat_belt = true
		input.key_state = 1
		inputs.append({"tick": tick, "in": input.to_dict()})
		snapshots.append({"tick": tick, "forklift": ReplayProbe.forklift_snapshot(state)})
	return {
		"schema": Contracts.REPLAY_SCHEMA,
		"header": {"map_id": "factory_v1", "scenario_id": rep.get("scenario_id", "day_shift_01"),
			"difficulty": rep.get("difficulty", "normal"), "seed": 0,
			"physics_hz": Contracts.PHYSICS_HZ, "snapshot_hz": 2},
		"snapshots": snapshots, "inputs": inputs, "events": events,
	}
