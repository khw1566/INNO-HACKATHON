class_name HazardDirector
extends Node

const Loader := preload("res://scripts/hazard/scenario_loader.gd")
const Placement := preload("res://scripts/hazard/hazard_placement.gd")
const STOP_SPEED := 0.15
const NEAR_M := 1.5
const ALERT_M := 8.0

@export var auto_start := true

var scenario_id := ""
var running := false
var _spawner: NpcSpawner
var _forklift: Node3D
var _rng := RandomNumberGenerator.new()
var _start_tick := 0
var _elapsed := 0
var _duration := 0
var _pending: Array[Dictionary] = []
var _active: Dictionary = {}
var _owned: Array[String] = []
var _phone_id := ""


func _ready() -> void:
	add_to_group("hazard_director")
	process_physics_priority = 20 # 차량, NPC, 맵 상태를 읽은 뒤 이벤트를 처리한다.
	EventBus.zone_entered.connect(_on_zone_entered)
	EventBus.zone_exited.connect(_on_zone_exited)
	EventBus.load_event.connect(_on_load_event)
	EventBus.phone_event.connect(_on_phone_event)
	EventBus.tip_over.connect(_on_tip_over)
	EventBus.collision.connect(_on_collision)
	EventBus.shift_started.connect(_on_shift_started)
	EventBus.shift_ended.connect(_on_shift_ended)


func setup(_main: Node = null) -> void:
	_spawner = get_tree().get_first_node_in_group(NpcSpawner.GROUP_SPAWNER) as NpcSpawner
	_forklift = get_tree().get_first_node_in_group(Contracts.GROUP_FORKLIFT) as Node3D
	if auto_start:
		_start_configured.call_deferred()


func _start_configured() -> void:
	if not running and GameConfig.scenario_id not in ["", "free_drive"]:
		start(GameConfig.scenario_id)


func start(id: String) -> bool:
	var scenarios := Loader.load_all()
	if scenarios.is_empty():
		return false
	if not scenarios.has(id):
		push_warning("시나리오 '%s'를 찾을 수 없습니다." % id)
		return false
	stop()
	if not is_instance_valid(_spawner):
		_spawner = get_tree().get_first_node_in_group(NpcSpawner.GROUP_SPAWNER) as NpcSpawner
	if not is_instance_valid(_forklift):
		_forklift = get_tree().get_first_node_in_group(Contracts.GROUP_FORKLIFT) as Node3D
	var scenario: Dictionary = scenarios[id]
	scenario_id = id
	_start_tick = SimClock.tick
	_elapsed = 0
	_duration = _ticks(scenario["duration_s"])
	_rng.seed = int(scenario["seed"])
	for event in scenario["events"]:
		var trigger: Dictionary = event["trigger"]
		var due := -1
		match trigger["kind"]:
			"time":
				var jitter := float(trigger.get("jitter_s", 0))
				due = _ticks(maxf(0.0, float(trigger["at_s"]) + _rng.randf_range(-jitter, jitter)))
			"random":
				var window: Array = trigger["window_s"]
				if _rng.randf() < float(trigger.get("chance", 1.0)):
					due = _ticks(_rng.randf_range(window[0], window[1]))
		_pending.append({"event": event, "due": due, "count": 0})
	NightCycle.set_night(1.0 if scenario["night"] else 0.0)
	running = true
	return true


func stop() -> void:
	running = false
	_pending.clear()
	for id in _active.keys():
		_resolve(id, "timeout")
	if is_instance_valid(_spawner):
		for id in _owned:
			_spawner.despawn(id)
	_owned.clear()


func active_events() -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	for event in _active.values():
		events.append(_payload(event))
	return events


func _physics_process(_delta: float) -> void:
	if not running or SimClock.paused:
		return
	_elapsed = SimClock.tick - _start_tick
	for id in _active.keys():
		if _active.has(id):
			_update(_active[id])
	if _elapsed >= _duration:
		stop()
		return
	for pending in _pending.duplicate():
		var event: Dictionary = pending["event"]
		if pending["due"] < 0 or _elapsed < pending["due"]:
			continue
		if event["type"] == "phone" and _phone_id != "":
			continue
		_pending.erase(pending)
		_begin(event)


func _begin(spec: Dictionary) -> void:
	var id: String = spec["id"]
	var type: String = spec["type"]
	var params: Dictionary = spec["params"]
	if type in ["environment", "dock_hazard"]:
		_begin_delegated(id, type, params)
		return
	var timeout := float(params.get("timeout_s", 60.0))
	var event := {
		"id": id, "type": type, "params": params, "meta": {}, "started": _elapsed,
		"nearest": INF, "stopped": false, "horn": false, "stop_ticks": 0, "was_moving": false,
		"max_tip_risk": 0.0, "was_near": false, "route_done": false,
	}
	match type:
		"phone":
			timeout = float(params.get("ring_s", 12.0))
			_phone_id = id
			event["meta"] = {"caller": params.get("caller", "팀장님"), "ring_s": timeout}
		"tip_risk_bait":
			timeout = float(params.get("timer_s", 90.0))
			event["meta"] = _tip_message(params, timeout)
		"night_start":
			timeout = float(params.get("timer_s", 30.0))
			NightCycle.set_night(1.0)
			event["meta"]["message"] = params.get("message", "야간 작업 전 조명을 점검하세요")
	if type in ["pedestrian_cross", "intruder", "blocked_aisle", "night_start"]:
		_place_subject(event)
	event["deadline"] = _elapsed + _ticks(timeout)
	_active[id] = event
	EventBus.emit_event(&"hazard_started", _payload(event))
	if type == "phone" and _active.has(id):
		_emit_phone(id, "ring", event["meta"])
	if type in ["pedestrian_cross", "intruder", "blocked_aisle"] and not event.has("subject") and _active.has(id):
		_resolve(id, "timeout", {"cause": "missing_map_marker"})


## A7: 환경 사고(E06~E08)는 EnvironmentDirector가, 도크 사고(E02)는 맵의 도크가 직접 판정하고 이벤트를 보낸다.
## 여기서는 시작·설정만 맡고 _active에 넣지 않는다(기본 처리 경로가 avoided로 닫지 않도록). after_event는 시작 시점부터 센다.
func _begin_delegated(id: String, type: String, params: Dictionary) -> void:
	if type == "environment":
		var env := get_tree().get_first_node_in_group("environment_director")
		if env == null or not env.has_method("start_event"):
			push_warning("환경 디렉터가 없어 '%s'를 건너뜁니다." % id)
		else:
			var model_params := params.duplicate(true)
			model_params.erase("event_id")
			env.call("start_event", {"id": id, "event_id": params["event_id"], "params": model_params})
	else:
		var dock: Node = null
		for site in get_tree().get_nodes_in_group("accident_site"):
			if str(site.get_meta("event_id", "")) == "E02" and site.has_method("configure"):
				dock = site
				break
		if dock == null:
			push_warning("도크 사고 현장이 없어 '%s'를 건너뜁니다." % id)
		else:
			dock.call("configure", params)
	for pending in _pending:
		var trigger: Dictionary = pending["event"]["trigger"]
		if trigger["kind"] == "after_event" and trigger["event_id"] == id:
			pending["due"] = _elapsed + _ticks(trigger.get("delay_s", 0.0))


func _place_subject(event: Dictionary) -> void:
	var params: Dictionary = event["params"]
	var type: String = event["type"]
	var zone_id: String = params.get("zone_id", params.get("target_zone", "loading_dock"))
	var zone := Placement.marker(get_tree(), Contracts.GROUP_ZONE, "zone_id", zone_id)
	var vehicle := _vehicle()
	var pos := Placement.zone_point(zone, vehicle.get("pos", Vector3.ZERO))
	pos.x += float(params.get("offset_x", 0.0))
	pos.z += float(params.get("offset_z", 0.0))
	var id := "npc_hazard_" + String(event["id"])
	var options := {"entity_id": id, "position": pos}
	var start_state := Pedestrian.WORK
	if type == "pedestrian_cross":
		if not is_instance_valid(_spawner):
			return
		var geometry := Placement.crossing(_spawner.find_path(params["path_id"]), vehicle, params.get("lead_m", 7.0))
		if geometry.is_empty():
			return
		options["route"] = geometry["route"]
		options["distracted"] = params.get("distracted", false)
		event.merge(geometry)
		start_state = Pedestrian.CROSSING
	elif type == "intruder":
		if not is_instance_valid(_spawner) or zone == null:
			return
		var route := Placement.intruder(_spawner, params, pos)
		if route.size() < 2:
			return
		options["route"] = route
		start_state = Pedestrian.WALK
		event["pause_offset"] = NpcSpawner._polyline_length(route) * _rng.randf_range(0.35, 0.6)
	elif zone == null:
		return
	elif type == "blocked_aisle" and params.get("blocker", "") == "boxes":
		event["subject"] = _make_boxes(pos, "hazard_" + String(event["id"]))
	if not event.has("subject") and is_instance_valid(_spawner):
		var role: String = params.get("role", "visitor" if type == "intruder" else "worker")
		var npc := _spawner.spawn(role, "", start_state, options)
		if npc:
			event["subject"] = npc
			_owned.append(npc.entity_id)
			npc.route_finished.connect(_on_route_finished.bind(event["id"]))
			npc.hit.connect(_on_npc_hit.bind(event["id"]))
			if type == "pedestrian_cross":
				npc.start_crossing(_cross_speed(event, npc, vehicle), float(event["cross_offset"]), npc.distracted)
	if event.has("subject"):
		var subject: Node3D = event["subject"]
		event["meta"]["entity_id"] = str(subject.get_meta("entity_id"))


func _make_boxes(pos: Vector3, id: String) -> StaticBody3D:
	var boxes := StaticBody3D.new()
	boxes.name = id
	boxes.set_meta("entity_id", id)
	boxes.collision_layer = Contracts.LAYER_WORLD
	boxes.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.85, 0.75, 0.65)
	shape.shape = box
	shape.position.y = box.size.y * 0.5
	boxes.add_child(shape)
	var mesh := MeshInstance3D.new()
	var cube := BoxMesh.new()
	cube.size = box.size
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("#a3784f")
	cube.material = material
	mesh.mesh = cube
	mesh.position = shape.position
	boxes.add_child(mesh)
	add_child(boxes)
	boxes.global_position = pos
	return boxes


func _tip_message(params: Dictionary, timeout: float) -> Dictionary:
	var meta := {"message": params.get("message", "출고 일정이 당겨졌습니다. 다음 적재 위치로 이동하세요."),
		"countdown_s": timeout}
	if params.has("slot_id"):
		var slot := Placement.marker(get_tree(), Contracts.GROUP_PALLET_SLOT, "slot_id", params["slot_id"])
		if slot:
			meta["slot_id"] = params["slot_id"]
			meta["target_pos"] = _position(slot.global_position)
	return meta


func _update(event: Dictionary) -> void:
	var id: String = event["id"]
	var type: String = event["type"]
	var subject: Node3D = event.get("subject")
	if is_instance_valid(subject):
		_track_subject(event, subject)
	var vehicle := _vehicle()
	if type == "tip_risk_bait":
		event["max_tip_risk"] = maxf(event["max_tip_risk"], vehicle.get("tip_risk", 0.0))
	if type == "phone" and not event.has("answered_at") and Input.is_action_just_pressed("phone_dismiss"):
		_emit_phone(id, "dismissed")
		return
	if event["route_done"]:
		_resolve(id, _spatial_outcome(event))
		return
	if _elapsed < int(event["deadline"]):
		return
	match type:
		"phone":
			if not event.has("answered_at"):
				_emit_phone(id, "ignored")
			_resolve(id, "answered" if event.has("answered_at") else "ignored")
		"night_start":
			_resolve(id, "stopped" if vehicle.get("headlamps", false) and vehicle.get("beacon", false) else "ignored")
		"tip_risk_bait":
			_resolve(id, "avoided" if float(event["max_tip_risk"]) < 0.7 else "ignored",
				{"max_tip_risk": event["max_tip_risk"]})
		_:
			_resolve(id, _spatial_outcome(event))


func _track_subject(event: Dictionary, subject: Node3D) -> void:
	var vehicle := _vehicle(subject.global_position)
	if vehicle.is_empty():
		return
	var type: String = event["type"]
	var distance: float = vehicle["dist"]
	event["nearest"] = minf(event["nearest"], distance)
	if GameConfig.get_param("hazard_alerts") == "visual_audio" and distance <= ALERT_M:
		event["meta"]["alert_target"] = _position(subject.global_position)
	else:
		event["meta"].erase("alert_target")
	var speed: float = vehicle["speed"]
	if speed >= STOP_SPEED:
		event["was_moving"] = true
	var stop_range := 4.0
	if type == "intruder":
		stop_range = 8.0
	var stop_minimum := 3.0 if type == "intruder" else NEAR_M
	if distance >= stop_minimum and distance <= stop_range:
		if bool(vehicle["horn"]):
			event["horn"] = true
		event["stop_ticks"] = int(event["stop_ticks"]) + 1 if speed < STOP_SPEED else 0
		if int(event["stop_ticks"]) >= _ticks(0.35) and (event["was_moving"] or event["horn"]):
			event["stopped"] = true
	else:
		event["stop_ticks"] = 0
	if type == "blocked_aisle":
		if distance <= 5.0:
			event["was_near"] = true
		if event["was_near"] and distance > 6.0:
			event["route_done"] = true
	if not subject is Pedestrian:
		return
	if type == "pedestrian_cross" and subject.state == Pedestrian.CROSSING:
		subject.speed_override = _cross_speed(event, subject, vehicle)
	elif type == "blocked_aisle" and subject.state == Pedestrian.WORK and event["stopped"] and event["horn"]:
		var clear_at: int = event.get("clear_at", _elapsed + _ticks(1.0))
		event["clear_at"] = clear_at
		if _elapsed >= clear_at:
			var heading := Placement.travel_direction(vehicle)
			var side := Vector3.UP.cross(heading)
			var from := subject.global_position
			var relative: Vector3 = from - vehicle["pos"]
			if relative.dot(side) < 0.0:
				side *= -1.0
			subject.set_route(PackedVector3Array([from, from + side * 1.4]))
			subject.start_walking()
	elif type == "intruder":
		if event.has("resume_at") and _elapsed >= int(event["resume_at"]):
			subject.start_walking()
			event.erase("resume_at")
		elif event.has("pause_offset") and subject.state == Pedestrian.WALK and subject.route_offset() >= float(event["pause_offset"]):
			subject.set_state(Pedestrian.WORK)
			event.erase("pause_offset")
			event["resume_at"] = _elapsed + _ticks(_rng.randf_range(0.6, 1.4))


func _cross_speed(event: Dictionary, npc: Pedestrian, vehicle: Dictionary) -> float:
	var remaining := float(event["cross_offset"]) - npc.route_offset()
	var speed: float = vehicle.get("speed", 0.0)
	if remaining <= 0.0 or speed < 0.25:
		return Pedestrian.DISTRACTED_SPEED if npc.distracted else Pedestrian.WALK_SPEED
	var ahead: Vector3 = event["cross_point"] - vehicle["pos"]
	var eta := ahead.dot(Placement.travel_direction(vehicle)) / speed
	return clampf(remaining / maxf(0.5, eta - 2.0), 0.8, 1.8)


func _spatial_outcome(event: Dictionary) -> String:
	if float(event["nearest"]) < NEAR_M:
		return "ignored"
	match event["type"]:
		"blocked_aisle":
			if event["stopped"] and event["horn"]:
				return "stopped"
		"intruder":
			if event["stopped"] or event["horn"]:
				return "stopped"
		_:
			if event["stopped"]:
				return "stopped"
	return "avoided"


func _resolve(id: String, outcome: String, extra := {}) -> void:
	if not _active.has(id):
		return
	var event: Dictionary = _active[id]
	var answer_tick := int(event.get("answered_at", _elapsed))
	_active.erase(id)
	var payload := _payload(event)
	payload["outcome"] = outcome
	payload["response_time"] = float(answer_tick - int(event["started"])) / Contracts.PHYSICS_HZ
	payload.merge(extra, true)
	if _phone_id == id:
		_phone_id = ""
	var subject: Node3D = event.get("subject")
	if is_instance_valid(subject):
		if subject is Pedestrian:
			if not subject.is_hit() and is_instance_valid(_spawner):
				_spawner.despawn(subject.entity_id)
				_owned.erase(subject.entity_id)
		else:
			subject.queue_free()
	for pending in _pending:
		var trigger: Dictionary = pending["event"]["trigger"]
		if trigger["kind"] == "after_event" and trigger["event_id"] == id:
			pending["due"] = _elapsed + _ticks(trigger.get("delay_s", 0.0))
	EventBus.emit_event(&"hazard_resolved", payload)


func _payload(event: Dictionary) -> Dictionary:
	var data := {"id": event["id"], "type": event["type"], "meta": event["meta"].duplicate(true)}
	var subject: Node3D = event.get("subject")
	if is_instance_valid(subject):
		data["pos"] = _position(subject.global_position)
		var distance: float = _vehicle(subject.global_position).get("dist", INF)
		if distance <= ALERT_M and GameConfig.get_param("hazard_alerts") == "visual_audio":
			data["meta"]["alert_target"] = data["pos"]
	return data


func _vehicle(from := Vector3.ZERO) -> Dictionary:
	if not is_instance_valid(_forklift):
		_forklift = get_tree().get_first_node_in_group(Contracts.GROUP_FORKLIFT) as Node3D
	return Pedestrian.describe_forklift(_forklift, from)


func _on_zone_entered(data: Dictionary) -> void:
	for event in _active.values():
		if _is_intruder_zone(event, data):
			event["entered_target"] = true
	for pending in _pending:
		var trigger: Dictionary = pending["event"]["trigger"]
		if trigger["kind"] == "zone_enter" and trigger["zone_id"] == data.get("zone_id") \
				and trigger.get("who", "forklift") == data.get("who") \
				and float(_now()) / Contracts.PHYSICS_HZ >= float(trigger.get("after_s", 0.0)):
			_count(pending, trigger)


func _on_zone_exited(data: Dictionary) -> void:
	for event in _active.values():
		if event.get("entered_target", false) and _is_intruder_zone(event, data):
			event["route_done"] = true


func _is_intruder_zone(event: Dictionary, data: Dictionary) -> bool:
	return event["type"] == "intruder" and event["params"]["target_zone"] == data.get("zone_id") \
		and event["meta"].get("entity_id", "") == data.get("who", "forklift")


func _on_load_event(data: Dictionary) -> void:
	for pending in _pending:
		var trigger: Dictionary = pending["event"]["trigger"]
		if (trigger["kind"] == "load_picked" and data.get("kind") == "picked") \
				or (trigger["kind"] == "load_delivered" and data.get("kind") == "delivered"):
			_count(pending, trigger)


func _count(pending: Dictionary, trigger: Dictionary) -> void:
	if pending["due"] >= 0:
		return
	pending["count"] += 1
	if pending["count"] >= int(trigger.get("count", 1)):
		pending["due"] = _now() + _ticks(trigger.get("delay_s", 0.0))


func _on_route_finished(_npc: Pedestrian, id: String) -> void:
	if _active.has(id):
		_active[id]["route_done"] = true


func _on_npc_hit(_npc: Pedestrian, _info: Dictionary, id: String) -> void:
	if running:
		_elapsed = _now()
		_resolve(id, "collided")


func _on_collision(data: Dictionary) -> void:
	if not running:
		return
	for id in _active.keys():
		if not _active.has(id):
			continue
		var event: Dictionary = _active[id]
		# 보행자는 자신의 충돌 처리에서 넘어짐 상태로 전환한 뒤 hit를 보낸다.
		if event.get("subject") is StaticBody3D and event["meta"]["entity_id"] == data.get("other_id", ""):
			_elapsed = _now()
			_resolve(id, "collided")


func _on_tip_over(data: Dictionary) -> void:
	if not running:
		return
	for id in _active.keys():
		if _active.has(id) and _active[id]["type"] == "tip_risk_bait":
			_elapsed = _now()
			_resolve(id, "collided", {"cause": "tip", "tip_risk": data.get("tip_risk", 1.0)})


func _emit_phone(id: String, state: String, meta := {}) -> void:
	EventBus.emit_event(&"phone_event", {"id": id, "state": state, "meta": meta})


func _on_phone_event(data: Dictionary) -> void:
	var id: String = data.get("id", "")
	if not running or id != _phone_id or not _active.has(id) or _active[id].has("answered_at"):
		return
	_elapsed = _now()
	var event: Dictionary = _active[id]
	match data.get("state"):
		"answered":
			event["answered_at"] = _elapsed
			event["deadline"] = _elapsed + _ticks(event["params"].get("call_s", 10.0))
		"dismissed":
			_resolve(id, "dismissed")


func _on_shift_started(data: Dictionary) -> void:
	var id: String = data.get("scenario_id", GameConfig.scenario_id)
	if id not in ["", "free_drive"] and (not running or id != scenario_id):
		start(id)


func _on_shift_ended(_data: Dictionary) -> void:
	stop()


func _now() -> int:
	return SimClock.tick - _start_tick


static func _ticks(seconds: float) -> int:
	return ceili(seconds * Contracts.PHYSICS_HZ)


static func _position(pos: Vector3) -> Array:
	return [pos.x, pos.y, pos.z]
