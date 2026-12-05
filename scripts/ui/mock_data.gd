extends RefCounted
## A4 목업 데이터: 합성 Report(inno-forklift-report-v1), 피드백, 미션 HUD 데이터, 미니맵 구역.
## A6 data/samples/report_sample.json이 있으면 load_report_sample()이 그것을 우선한다.

const REPORT_SAMPLE := "res://data/samples/report_sample.json"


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
	var summary := "전반적으로 안전 절차를 잘 지켰습니다." if score >= 85 else ("기본 운반은 해냈지만 사람 주변과 급조작에서 위험한 순간이 있었습니다." if score >= 60 else "사고로 이어질 수 있는 위반이 여러 번 있었습니다. 속도와 주변 확인부터 다시 연습하세요.")
	return {"ok": true, "offline": true, "summary": summary + " 아래 개선점을 리플레이에서 확인해 보세요.",
		"strengths": ["배정된 화물 대부분을 목적지까지 운반했습니다."],
		"improvements": improvements, "next_tip": "사람이 보이면 먼저 멈추고 경적을 울린 뒤 지나가길 기다리세요."}


static func advice_for(rule_id: String) -> String:
	match rule_id:
		"R01", "R02": return "보행자 통로 근처에서는 3 km/h 이하로 서행하고, 사람이 보이면 경적을 울린 뒤 멈추세요."
		"R03", "R04": return "포크를 바닥 가까이 내린 상태로 이동하고, 선회 전에는 충분히 감속하세요."
		"R05": return "운전 중 전화는 받지 말고, 차를 세우고 주차 브레이크를 건 뒤 확인하세요."
		"R06": return "돌발 접근자가 보이면 즉시 정지하고 경적으로 존재를 알리세요."
		"R07": return "야간에는 출발 전에 전조등과 경광등을 켜세요."
		"R08": return "출발 전 안전벨트를 매고, 창고 안에서는 10 km/h 이하로 주행하세요."
		"R09": return "하차 전 포크를 내리고 주차 브레이크를 건 뒤 시동을 끄세요."
		"R10": return "화물을 올리기 전 포크 깊이와 중심을 확인하고 천천히 들어 올리세요."
	return "위반 지점을 리플레이로 다시 확인하세요."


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
