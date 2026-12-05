extends HTTPRequest
## 로컬 피드백 브리지 요청. 실패하면 즉시 사용할 수 있는 템플릿을 반환한다.

signal completed(feedback: Dictionary)

const URL := "http://127.0.0.1:8765/feedback"
const Templates := preload("res://scripts/feedback/feedback_templates.gd")

var _report: Dictionary
var _allowed: Dictionary = {}


func ask(report: Dictionary, recent_grades: Array) -> void:
	_report = report
	timeout = 20.0
	body_size_limit = 16384
	max_redirects = 0
	request_completed.connect(_on_response, CONNECT_ONE_SHOT)
	var violations: Array[Dictionary] = []
	for violation: Dictionary in report.get("violations", []).slice(0, 15):
		var item := {}
		for key in ["rule_id", "tick", "t", "title", "detail"]:
			item[key] = violation[key]
		violations.append(item)
		var ticks: Array = _allowed.get(item["rule_id"], [])
		ticks.append(int(item["tick"]))
		_allowed[item["rule_id"]] = ticks
	var payload := {"score": report["score"], "grade": report["grade"], "difficulty": report["difficulty"],
		"metrics": report["metrics"], "violations": violations, "recent_grades": recent_grades.slice(0, 5)}
	if request(URL, PackedStringArray(["Content-Type: application/json"]), HTTPClient.METHOD_POST, JSON.stringify(payload)) != OK:
		_finish({})


func _on_response(result: int, status: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var parsed: Variant
	if result == RESULT_SUCCESS and status == 200:
		parsed = JSON.parse_string(body.get_string_from_utf8())
	_finish(parsed if parsed is Dictionary and _valid(parsed) else {})


func _valid(feedback: Dictionary) -> bool:
	if feedback.get("ok") != true or not _valid_text(feedback.get("summary"), 300) or not _valid_text(feedback.get("next_tip"), 160):
		return false
	var strengths: Variant = feedback.get("strengths")
	var improvements: Variant = feedback.get("improvements")
	if not strengths is Array or strengths.size() > 3 or not improvements is Array or improvements.size() > 5:
		return false
	for text: Variant in strengths:
		if not _valid_text(text, 160):
			return false
	for item: Variant in improvements:
		if not item is Dictionary or not _valid_text(item.get("advice"), 160):
			return false
		var tick: Variant = item.get("tick")
		if not (tick is int or tick is float) or tick != floorf(float(tick)):
			return false
		if int(tick) not in _allowed.get(item.get("rule_id"), []):
			return false
	return true


static func _valid_text(value: Variant, limit: int) -> bool:
	return value is String and not value.strip_edges().is_empty() and value.length() <= limit


func _finish(feedback: Dictionary) -> void:
	completed.emit(Templates.make(_report) if feedback.is_empty() else feedback)
	queue_free()
