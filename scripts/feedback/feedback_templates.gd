extends RefCounted
## 판정 보고서만으로 만드는 오프라인 훈련 피드백.

static func make(report: Dictionary) -> Dictionary:
	var violations: Array = report.get("violations", []).duplicate()
	var rank := {"info": 0, "warn": 1, "critical": 2}
	violations.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_rank := int(rank.get(a.get("severity"), 0))
		var b_rank := int(rank.get(b.get("severity"), 0))
		return int(a["tick"]) < int(b["tick"]) if a_rank == b_rank else a_rank > b_rank)
	var improvements: Array[Dictionary] = []
	var added := {}
	for violation: Dictionary in violations:
		var id := str(violation["rule_id"])
		if added.has(id):
			continue
		added[id] = true
		improvements.append({"rule_id": id, "tick": int(violation["tick"]), "advice": advice_for(id)})
		if improvements.size() == 5:
			break
	var metrics: Dictionary = report.get("metrics", {})
	var delivered := int(metrics.get("loads_delivered", 0))
	var clean := int(metrics.get("clean_hazards", 0))
	var strengths: Array[String] = []
	if delivered > 0:
		strengths.append("지정 구역에 화물 %d개를 운반했습니다." % delivered)
	if clean > 0:
		strengths.append("위험 이벤트 %d건을 안전하게 해소했습니다." % clean)
	if violations.is_empty() and float(metrics.get("distance_m", 0.0)) > 0.5:
		strengths.append("이번 주행 중 기록된 안전 수칙 위반이 없습니다.")
	var tip := str(improvements[0]["advice"]) if not improvements.is_empty() else "다음 시프트에서도 출발 전에 벨트와 주변을 확인하세요."
	var summary := "이번 시프트의 안전 점수는 %d점(%s 등급)입니다." % [report.get("score", 0), report.get("grade", "D")]
	if not violations.is_empty():
		summary += " 리플레이에서 위반 %d건을 확인할 수 있습니다." % violations.size()
	return {"ok": true, "offline": true, "summary": summary, "strengths": strengths,
		"improvements": improvements, "next_tip": tip}


static func advice_for(rule_id: String) -> String:
	match rule_id:
		"R01", "R02": return "보행자 통로 근처에서는 3 km/h 이하로 서행하고, 사람이 보이면 경적을 울린 뒤 멈추세요."
		"R03", "R04": return "포크를 바닥 가까이 내린 상태로 이동하고, 선회 전에는 충분히 감속하세요."
		"R05": return "운전 중 전화는 받지 말고, 차를 세우고 주차 브레이크를 건 뒤 확인하세요."
		"R06": return "돌발 접근자가 보이면 즉시 정지하고 경적으로 존재를 알리세요."
		"R07": return "야간에는 출발 전에 전조등과 경광등을 켜세요."
		"R08": return "출발 전 안전벨트를 매고, 창고 안에서는 10 km/h 이하로 주행하세요."
		"R09": return "하차 전 포크를 내리고 주차 브레이크를 건 뒤 시동을 끄세요."
		"R10": return "화물을 올리기 전 포크 깊이와 중심을 확인하고 천천히 들어 올리세요. 다단 화물은 급제동·급선회를 피하고, 경사로는 화물을 위쪽에 두고 후진으로 내려가세요."
		"R11": return "높이 제한 구조물 아래에서는 마스트와 포크를 끝까지 내리고 통과하세요."
		"R12": return "도크 신호등이 초록(연결판 고정, 고임목 설치)이 된 뒤에 천천히 적재함에 진입하세요."
		"R13": return "고압선 아래에서는 마스트와 포크를 내리고, 접근 한계 거리를 지키며 통과하세요."
		"R14": return "유증기 구역에 들어가기 전 접지 지점에서 정차해 차량을 접지하세요."
		"R15": return "가시거리가 3 m 이하로 떨어지면 즉시 정지하고 시야가 회복될 때까지 기다리세요."
	return "위반 지점을 리플레이로 다시 확인하세요."
