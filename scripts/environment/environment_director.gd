class_name EnvironmentDirector
extends Node
## A7 C파트 환경 사고 이벤트(E06·E07·E08)의 실시간 실행기. 그룹 "environment_director".
## 녹화 중이면 ReplayRecorder.snapshot_taken의 스냅샷을, 아니면 6틱마다 같은 형식의 스냅샷을 EnvHazardModel에 넣는다.
## 시작: start_event({"id", "event_id": "E06"|"E07"|"E08", "params": {...}}). 통합 담당이 HazardDirector나 시나리오에서 호출한다.

signal record_added(record: Dictionary)
signal event_resolved(payload: Dictionary)

const GROUP := "environment_director"
const Visuals := preload("res://scripts/environment/env_visuals.gd")
const GROUP_SITE := "accident_site"
const GROUND_POST_OFFSET_M := 2.5
const SAMPLE_EVERY := Contracts.PHYSICS_HZ / Contracts.SNAPSHOT_HZ

## 감점 대상 기록을 EventBus.violation으로도 보낸다(HUD 표시). RuleEngine이 EnvHazardModel로 같은 판정을
## 직접 하게 되면 false로 바꿔 중복 표시를 막는다. 감점 없는 기록은 proximity_alert(kind "env")로 보낸다.
@export var emit_violations := true
## 전선·드럼·안개 같은 표시 노드를 만든다(헤드리스 검사에서는 꺼도 된다).
@export var show_visuals := true
## 맵의 사고 현장 마커(그룹 "accident_site", B 담당)에서 전선 경로·드럼 구역을 읽어 params 기본값으로 쓴다.
@export var use_map_sites := true
## 시작 시 바로 실행할 이벤트 ID(시험 장면용). 예: ["E06", "E07", "E08"]
@export var autostart_events: Array[String] = []

var live_records: Array[Dictionary] = []
var resolved: Array[Dictionary] = []

var _models: Dictionary = {}  # hazard_id → EnvHazardModel
var _visuals: Dictionary = {}  # hazard_id → Node3D
var _fog: RefCounted = null
var _fog_owner := ""
var _forklift: Node
var _recorder: Node
var _origin := 0
var _next_scan := 0


func _ready() -> void:
	add_to_group(GROUP)
	process_physics_priority = 900  # 차량 다음, 녹화기(1000) 앞
	EventBus.shift_ended.connect(func(_e: Dictionary) -> void: stop_all("shift_ended"))
	if not autostart_events.is_empty():
		_autostart.call_deferred()


func setup(_main: Node = null) -> void:
	_find_nodes()


func _autostart() -> void:
	for id in autostart_events:
		start_event({"id": "env_" + id.to_lower(), "event_id": id})


func active_ids() -> Array:
	return _models.keys()


func model(hazard_id: String) -> EnvHazardModel:
	return _models.get(hazard_id)


## 이벤트를 시작하고 hazard_id를 돌려준다. 같은 id가 진행 중이면 무시한다.
func start_event(spec: Dictionary) -> String:
	_find_nodes()
	var tick: int = SimClock.tick
	if use_map_sites:
		var merged := site_params(get_tree(), str(spec.get("event_id", "")))
		merged.merge(spec.get("params", {}), true)
		spec = spec.duplicate()
		spec["params"] = merged
	var m := EnvHazardModel.create(spec, tick)
	if m == null:
		push_warning("EnvironmentDirector: 알 수 없는 이벤트 %s" % spec.get("event_id", ""))
		return ""
	if _models.has(m.hazard_id):
		return m.hazard_id
	if _models.is_empty():
		_origin = tick
	_models[m.hazard_id] = m
	var payload := m.start_payload()
	payload["tick"] = tick
	EventBus.emit_event(&"hazard_started", payload)
	if show_visuals:
		_build_visual(m)
	return m.hazard_id


## 사고 현장 마커 → 모델 params. E06은 전선 평면 경로만 쓰고 높이는 리그 도달 높이에 맞춘 line_height_m을 쓴다.
## E07은 드럼 적재 위치(pickup_point)를 누출원으로, 하역 위치(drop_point) 옆을 접지 지점으로 둔다.
static func site_params(tree: SceneTree, event_id: String, line_height_m := 3.2) -> Dictionary:
	var out := {}
	if tree == null:
		return out
	for node in tree.get_nodes_in_group(GROUP_SITE):
		if str(node.get_meta("event_id", "")) != event_id:
			continue
		match event_id:
			"E06":
				var line: Array = node.get_meta("line", [])
				if line.size() >= 2:
					out["lines"] = [[[float(line[0][0]), line_height_m, float(line[0][2])],
						[float(line[1][0]), line_height_m, float(line[1][2])]]]
					out["target_id"] = str(node.get_meta("zone_id", "hv_line_01"))
					out["site_line_height_m"] = float(line[0][1])
			"E07":
				if node.has_meta("pickup_point") and node.has_meta("drop_point"):
					var pickup: Array = node.get_meta("pickup_point")
					var drop: Array = node.get_meta("drop_point")
					out["vapor_center"] = [float(pickup[0]), 0.0, float(pickup[2])]
					out["ground_post"] = [float(drop[0]) + GROUND_POST_OFFSET_M, 0.0, float(drop[2])]
					out["target_id"] = str(node.get_meta("zone_id", "drum_vapor_01"))
		break
	return out


func stop_all(cause := "stopped") -> void:
	for id: String in _models.keys():
		var m: EnvHazardModel = _models[id]
		m.finish(SimClock.tick, cause)
		_resolve(m)


func _physics_process(_delta: float) -> void:
	if _models.is_empty() or SimClock.paused:
		return
	_update_fog()
	_bind_recorder()
	if _recording():
		return
	if (SimClock.tick - _origin) % SAMPLE_EVERY != 0:
		return
	if not is_instance_valid(_forklift):
		_find_nodes()
	if _forklift == null:
		return
	_feed(ReplayProbe.forklift_snapshot(ReplayProbe.vehicle_state(_forklift)))


func _on_snapshot(snapshot: Dictionary) -> void:
	if not _models.is_empty():
		_feed(snapshot.get("forklift", {}))


func _feed(forklift: Dictionary) -> void:
	var tick: int = SimClock.tick
	for id: String in _models.keys():
		var m: EnvHazardModel = _models[id]
		for record in m.step(tick, forklift):
			_publish(record)
		if m.done:
			_resolve(m)


func _publish(record: Dictionary) -> void:
	live_records.append(record)
	var payload := record.duplicate(true)
	payload.erase("env_tick")  # 이벤트 틱은 EventBus가 SimClock으로 채우고 녹화기가 상대 틱으로 바꾼다.
	if bool(record["scored"]) and emit_violations:
		EventBus.emit_event(&"violation", payload)
	else:
		payload["kind"] = "env"
		EventBus.emit_event(&"proximity_alert", payload)
	if show_visuals and record["check_id"] in ["power_line_arc", "vapor_ignition"]:
		Visuals.flash(self, EnvHazardModel._vec(record["pos"]) + Vector3(0, 0.3, 0), record["check_id"] == "power_line_arc")
	record_added.emit(record)


func _resolve(m: EnvHazardModel) -> void:
	if not _models.has(m.hazard_id):
		return
	_models.erase(m.hazard_id)
	var payload := m.resolve_payload()
	payload.erase("env_tick")
	resolved.append(payload)
	EventBus.emit_event(&"hazard_resolved", payload)
	var node: Node = _visuals.get(m.hazard_id)
	if is_instance_valid(node):
		node.queue_free()
	_visuals.erase(m.hazard_id)
	if _fog_owner == m.hazard_id and _fog:
		_fog.release()
		_fog = null
		_fog_owner = ""
	event_resolved.emit(payload)


func _build_visual(m: EnvHazardModel) -> void:
	var node: Node3D = null
	match m.event_id:
		"E06":
			node = Visuals.power_line(m.params)
		"E07":
			node = Visuals.drum_zone(m.params)
		"E08":
			if _fog == null:
				var fog := Visuals.Fog.new()
				if fog.attach(get_tree()):
					_fog = fog
					_fog_owner = m.hazard_id
	if node:
		add_child(node)
		_visuals[m.hazard_id] = node


func _update_fog() -> void:
	if _fog == null or not _models.has(_fog_owner):
		return
	var m: EnvHazardModel = _models[_fog_owner]
	_fog.apply(m.visibility_at(float(SimClock.tick - m.start_tick) / Contracts.PHYSICS_HZ), str(m.params["kind"]))


func _recording() -> bool:
	return is_instance_valid(_recorder) and bool(_recorder.get("recording"))


func _bind_recorder() -> void:
	if is_instance_valid(_recorder) or SimClock.tick < _next_scan:
		return
	_next_scan = SimClock.tick + Contracts.PHYSICS_HZ
	for node in get_tree().root.find_children("*", "Node", true, false):
		if node is ReplayRecorder:
			_recorder = node
			_recorder.snapshot_taken.connect(_on_snapshot)
			return


func _find_nodes() -> void:
	if not is_instance_valid(_forklift):
		_forklift = ReplayProbe.find_vehicle(get_tree())
