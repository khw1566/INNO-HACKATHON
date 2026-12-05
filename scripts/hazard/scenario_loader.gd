class_name HazardScenarioLoader
extends RefCounted

const PATH := "res://data/scenarios.json"
const TYPES := ["pedestrian_cross", "phone", "intruder", "tip_risk_bait", "blocked_aisle", "night_start",
	"environment", "dock_hazard"]
## A7 환경 사고(EnvironmentDirector에 위임). params.event_id로 고른다.
const ENV_EVENTS := ["E06", "E07", "E08"]
const DOCK_FLAGS := ["plate_secured", "truck_chocked"]
const DOCK_TRIGGERS := ["plate_entry", "bed_entry", "approach"]
const TRIGGERS := ["time", "zone_enter", "load_picked", "load_delivered", "random", "after_event"]


static func load_all(path := PATH) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("시나리오 파일을 열 수 없습니다: %s" % path)
		return {}
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		push_error("시나리오 JSON 오류 (%d행): %s" % [json.get_error_line(), json.get_error_message()])
		return {}
	var error := validate(json.data)
	if error != "":
		push_error("시나리오 설정 오류: " + error)
		return {}
	return json.data


static func validate(data: Variant) -> String:
	if not data is Dictionary or data.is_empty():
		return "최상위에 시나리오 객체가 필요합니다."
	for scenario_id in data:
		var scenario: Variant = data[scenario_id]
		if not scenario is Dictionary or not _text(scenario.get("title")) or not scenario.get("night") is bool:
			return "%s: title과 night를 확인하세요." % scenario_id
		if not _integer(scenario.get("seed"), 0) or not _number(scenario.get("duration_s"), 0.01):
			return "%s: seed와 duration_s를 확인하세요." % scenario_id
		if not scenario.get("events") is Array:
			return "%s: events 배열이 필요합니다." % scenario_id
		var stacked: Variant = scenario.get("stacked_cargo", {})
		if not stacked is Dictionary or (not stacked.is_empty() and (not _text(stacked.get("from_zone")) 				or not _integer(stacked.get("count", 1), 1))):
			return "%s: stacked_cargo(from_zone, count)를 확인하세요." % scenario_id
		var ids := {}
		var dependencies := {}
		for event in scenario["events"]:
			if not event is Dictionary or not _text(event.get("id")) or not _text(event.get("type")):
				return "%s: 이벤트에 id와 type이 필요합니다." % scenario_id
			var id: String = event["id"]
			var label := "%s/%s" % [scenario_id, id]
			if ids.has(id):
				return "%s: 중복 이벤트 ID입니다." % label
			ids[id] = true
			if not event["type"] in TYPES:
				return "%s: 알 수 없는 이벤트 유형 '%s'입니다." % [label, event["type"]]
			var trigger: Variant = event.get("trigger")
			var params: Variant = event.get("params")
			if not trigger is Dictionary or not _valid_trigger(trigger):
				return "%s: trigger 설정을 확인하세요." % label
			if not params is Dictionary or not _valid_params(event["type"], params):
				return "%s: params 설정을 확인하세요." % label
			if trigger["kind"] == "after_event":
				dependencies[id] = trigger["event_id"]
		for id in dependencies:
			var visited := {}
			var parent: String = id
			while dependencies.has(parent):
				if visited.has(parent):
					return "%s/%s: 순환 이벤트 참조입니다." % [scenario_id, id]
				visited[parent] = true
				parent = dependencies[parent]
			if not ids.has(parent):
				return "%s/%s: 참조 이벤트 '%s'가 없습니다." % [scenario_id, id, parent]
	return ""


static func _valid_trigger(t: Dictionary) -> bool:
	match t.get("kind"):
		"time":
			return _number(t.get("at_s")) and _number(t.get("jitter_s", 0))
		"zone_enter":
			return _text(t.get("zone_id")) and _text(t.get("who", "forklift")) \
				and _integer(t.get("count", 1), 1) and _number(t.get("after_s", 0))
		"load_picked", "load_delivered":
			return _integer(t.get("count", 1), 1) and _number(t.get("delay_s", 0))
		"random":
			var window: Variant = t.get("window_s")
			return window is Array and window.size() == 2 and _number(window[0]) \
				and _number(window[1], window[0]) and _number(t.get("chance", 1), 0, 1)
		"after_event":
			return _text(t.get("event_id")) and _number(t.get("delay_s", 0))
	return false


static func _valid_params(type: String, p: Dictionary) -> bool:
	for key in ["path_id", "spawn_source", "target_zone", "zone_id", "caller", "message", "slot_id"]:
		if p.has(key) and not _text(p[key]):
			return false
	for key in ["ring_s", "call_s", "lead_m", "timer_s", "timeout_s"]:
		if p.has(key) and not _number(p[key], 0.01):
			return false
	for key in ["offset_x", "offset_z"]:
		if p.has(key) and not _number(p[key], -INF):
			return false
	if p.has("role") and not p["role"] in ["worker", "guard", "visitor"]:
		return false
	if p.has("distracted") and not p["distracted"] is bool:
		return false
	if type == "pedestrian_cross":
		return _text(p.get("path_id"))
	if type == "intruder":
		return _text(p.get("spawn_source")) and _text(p.get("target_zone"))
	if type == "blocked_aisle":
		return _text(p.get("zone_id")) and p.get("blocker", "worker_crouching") in ["worker_crouching", "boxes"]
	if type == "environment":
		return p.get("event_id") in ENV_EVENTS
	if type == "dock_hazard":
		for key in DOCK_FLAGS:
			if p.has(key) and not p[key] is bool:
				return false
		for key in ["slip_speed_kmh", "depart_delay_s"]:
			if p.has(key) and not _number(p[key]):
				return false
		if p.has("secure_after_s") and not _number(p["secure_after_s"], -1.0):
			return false
		return p.get("depart_trigger", "plate_entry") in DOCK_TRIGGERS
	return true


static func _text(value: Variant) -> bool:
	return value is String and not value.strip_edges().is_empty()


static func _integer(value: Variant, minimum: int) -> bool:
	return _number(value, minimum) and floorf(float(value)) == value


static func _number(value: Variant, minimum := 0.0, maximum := INF) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and value >= minimum and value <= maximum
