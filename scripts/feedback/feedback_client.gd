extends HTTPRequest
## Gemini 피드백 요청. 연결에 실패하면 오프라인 템플릿을 반환한다.

signal completed(feedback: Dictionary)

const MODEL := "gemini-3.5-flash-lite"
const API := "https://generativelanguage.googleapis.com/v1beta/models/"
const BRIDGE := "http://127.0.0.1:8765"
const KEY_PATH := "user://gemini_api_key.txt"
const Templates := preload("res://scripts/feedback/feedback_templates.gd")
const METRIC_KEYS := ["duration_s", "distance_m", "max_speed_kmh", "max_tip_risk", "loads_total",
	"loads_delivered", "near_miss_count", "clean_hazards", "avg_hazard_response_s"]
const SYSTEM_INSTRUCTION := (
	"당신은 지게차 안전 교육 강사입니다. 훈련 판정 데이터에 있는 사실만으로 한국어로 답하세요. "
	+ "비난 없이 다음 행동을 구체적으로 제시하세요. 요약은 300자 이내, 강점·조언·다음 팁은 각각 160자 이내입니다. "
	+ "근거가 있는 강점만 제시하고, 없으면 빈 목록을 반환하세요. 각 개선점의 rule_id와 tick은 동일한 위반에서 그대로 복사하세요."
)
const TEXT_SCHEMA := {"type": "string"}
const RESPONSE_SCHEMA := {
	"type": "object",
	"required": ["summary", "strengths", "improvements", "next_tip"],
	"properties": {
		"summary": TEXT_SCHEMA,
		"strengths": {"type": "array", "maxItems": 3, "items": TEXT_SCHEMA},
		"improvements": {"type": "array", "maxItems": 5, "items": {
			"type": "object", "required": ["rule_id", "tick", "advice"],
			"properties": {"rule_id": TEXT_SCHEMA, "tick": {"type": "integer"}, "advice": TEXT_SCHEMA},
		}},
		"next_tip": TEXT_SCHEMA,
	},
}

var _report: Dictionary
var _allowed: Dictionary = {}
var _direct := false


static func api_key() -> String:
	var key := OS.get_environment("GEMINI_API_KEY").strip_edges()
	if key.is_empty() and FileAccess.file_exists(KEY_PATH):
		key = FileAccess.get_file_as_string(KEY_PATH).strip_edges()
	return key.trim_prefix("\uFEFF").strip_edges()


static func model_url() -> String:
	var model := OS.get_environment("INNO_GEMINI_MODEL").strip_edges()
	return API + (MODEL if model.is_empty() else model.uri_encode())


static func auth_headers(key: String) -> PackedStringArray:
	return PackedStringArray(["Content-Type: application/json", "x-goog-api-key: " + key])


func ask(report: Dictionary, recent_grades: Array) -> void:
	_report = report
	timeout = 20.0
	body_size_limit = 262144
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
	var metrics := {}
	for field: String in METRIC_KEYS:
		var value: Variant = report["metrics"].get(field)
		if value is int or (value is float and is_finite(value)):
			metrics[field] = value
	var payload := {"score": report["score"], "grade": report["grade"], "difficulty": report["difficulty"],
		"metrics": metrics, "violations": violations, "recent_grades": recent_grades.slice(0, 5)}
	var key := api_key()
	_direct = not key.is_empty()
	var url := BRIDGE + "/feedback"
	var headers := PackedStringArray(["Content-Type: application/json"])
	if _direct:
		url = model_url() + ":generateContent"
		headers = auth_headers(key)
		payload = {
			"systemInstruction": {"parts": [{"text": SYSTEM_INSTRUCTION}]},
			"contents": [{"parts": [{"text": JSON.stringify(payload)}]}],
			"generationConfig": {
				"responseMimeType": "application/json",
				"responseJsonSchema": RESPONSE_SCHEMA,
				"maxOutputTokens": 2048,
			},
		}
	if request(url, headers, HTTPClient.METHOD_POST, JSON.stringify(payload)) != OK:
		_finish({})


func _on_response(result: int, status: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var parsed: Variant
	if result == RESULT_SUCCESS and status == 200:
		parsed = JSON.parse_string(body.get_string_from_utf8())
		if _direct and parsed is Dictionary:
			parsed = _parse_gemini(parsed)
	_finish(parsed if parsed is Dictionary and _valid(parsed) else {})


static func _parse_gemini(response: Dictionary) -> Dictionary:
	var candidates: Array = response.get("candidates", [])
	if candidates.is_empty() or candidates[0].get("finishReason") != "STOP":
		return {}
	var text := ""
	for part: Dictionary in candidates[0].get("content", {}).get("parts", []):
		if not part.get("thought", false):
			text += str(part.get("text", ""))
	var data: Variant = JSON.parse_string(text)
	if not data is Dictionary:
		return {}
	return {"ok": true, "offline": false, "summary": data.get("summary"),
		"strengths": data.get("strengths"), "improvements": data.get("improvements"),
		"next_tip": data.get("next_tip")}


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
		var rule_id: Variant = item.get("rule_id")
		if not rule_id is String or int(tick) not in _allowed.get(rule_id, []):
			return false
	return true


static func _valid_text(value: Variant, limit: int) -> bool:
	return value is String and not value.strip_edges().is_empty() and value.length() <= limit


func _finish(feedback: Dictionary) -> void:
	completed.emit(Templates.make(_report) if feedback.is_empty() else feedback)
	queue_free()
