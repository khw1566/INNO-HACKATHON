extends Node
## 실제 플레이의 주문, 위험 이벤트, 녹화, 결과를 하나의 시프트로 묶는다.

const RuleEngine := preload("res://scripts/rules/rule_engine.gd")
const Progress := preload("res://scripts/mission/shift_progress.gd")
const Feedback := preload("res://scripts/feedback/feedback_templates.gd")
const StackedLoad := preload("res://scripts/vehicle/stacked_load.gd")
## 하차·재탑승 기록(리플레이 이벤트). 재시뮬레이션이 같은 틱에 exit_vehicle/enter_vehicle을 다시 부른다.
const CAB_ZONE := "forklift_cab"
const EXIT_MAX_KMH := 1.0
const MISSION_PATH := "res://data/missions.json"
const ZONE_NAMES := {"warehouse": "창고", "truck_bay": "트럭", "loading_dock": "하역장"}
const MissionMarkers := preload("res://scripts/mission/mission_markers.gd")
## 운반 완료 판정(완화). 슬롯 마커 0.4 m 스냅 대신 목적지 구역 안에 화물이 멈춰 있으면 인정한다.
const SCAN_TICKS := 10  # 이 틱마다 구역 안 화물을 검사
const SETTLE_SPEED := 0.6  # m/s, 이보다 느리면 놓인 것으로 본다
const TRUCK_MARGIN := 1.3  # m, 트럭 슬롯 묶음 경계에서 수평 여유(적재함 전체를 덮는다)
const TRUCK_MIN_DY := -0.35  # m, 적재함 상면 대비 화물 바닥 최소 높이(지면에 둔 화물은 제외)
const NEAR_CARGO_M := 4.5  # m, 이 안이면 '포크 넣고 들기' 단계
const NEAR_DEST_M := 5.0  # m, 목적지 구역 경계에서 이 안이면 '내려놓기' 단계
const TRUCK_LIFT_M := 1.4  # m, 적재함(1.25 m) 위로 진입할 포크 높이 안내
const CREDIT_NOTICE_S := 3.0
## 단계 안내(세분화). 1 이동 → 2 집기 → 3 운반 → 4 내려놓기.
const STEP_TITLES := ["", "표시된 화물로 이동", "포크를 넣고 들어 올리기", "목적지로 운반", "내려놓기"]

@export var enabled := true

var running := false
var progress_path := Progress.PATH
var _map: Node
var _recorder: ReplayRecorder
var _vehicle: ForkliftController
var _rules: RefCounted
var _scenario := ""
var _duration := 0.0
var _orders: Array = []
var _total := 0
var _done := 0
var _progress: Dictionary
var _slots: Dictionary = {}
var _cargo_slot: Dictionary = {}
var _cargo_source: Dictionary = {}
var _completed: Dictionary = {}
var _carried := ""
var _target: Variant = null
var _event_cursor := 0
var _input_cursor := 0
var _starting := false
var _finishing := false
var _regions: Dictionary = {}  # zone_id → {rect: Rect2, min_y: float}
var _assigned := ""  # 지금 운반하라고 표시한 화물 id
var _scan_tick := 0
var _credit_notice_until := -1
var _credit_notice := ""
var _markers: Node3D


func setup(main: Node) -> void:
	set_physics_process(false)
	if not enabled:
		return
	_map = main.get_shift_map() if main.has_method("get_shift_map") else main.get_node("World/FactoryMap")
	_recorder = main.get_node("Directors/Recorder") as ReplayRecorder
	_vehicle = main.get_node("Forklift") as ForkliftController
	_vehicle.tip_locked.connect(_on_tip_locked)
	_recorder.snapshot_taken.connect(_on_snapshot)
	EventBus.load_event.connect(_on_load)
	process_physics_priority = _recorder.process_physics_priority + 1
	begin.call_deferred()


func begin() -> void:
	if running or _starting or _finishing:
		return
	_starting = true
	_scenario = GameConfig.scenario_id
	var missions: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MISSION_PATH))
	if not missions.has(_scenario):
		_starting = false
		return
	var mission: Dictionary = missions[_scenario]
	_orders = mission.get("orders", []).duplicate(true)
	_duration = float(mission.get("duration_s", 0))
	_progress = Progress.load_data(progress_path)
	for order: Dictionary in _orders:
		order["done"] = 0
		_total += int(order["count"])
	for marker: Marker3D in _map.get_slots():
		_slots[str(marker.get_meta("slot_id"))] = marker
	for entry: Dictionary in _map.spawn_cargo(str(mission.get("layout", "default")), GameConfig.seed):
		var id := str(entry["cargo_id"])
		var slot: Marker3D = _slots.get(entry["slot_id"])
		if slot:
			_cargo_source[id] = str(slot.get_meta("zone_id"))
			_cargo_slot[id] = slot
	_place_stacked_cargo()
	_build_regions()
	_markers = MissionMarkers.new()
	_markers.name = "MissionMarkers"
	add_child(_markers)
	_update_target()
	_rules = RuleEngine.new(GameConfig.difficulty)
	running = true
	_starting = false
	_recorder.begin({"map_id": _map.replay_map_id()} if _map.has_method("replay_map_id") else {})
	EventBus.emit_event(&"shift_started", {"scenario_id": _scenario, "difficulty": GameConfig.difficulty, "seed": GameConfig.seed})
	set_physics_process(true)


func _physics_process(_delta: float) -> void:
	if Input.is_action_just_pressed("exit_vehicle"):
		toggle_seat()
	if _duration > 0.0 and SimClock.tick - _recorder.start_tick >= roundi(_duration * Contracts.PHYSICS_HZ):
		request_end("time")
		return
	_scan_tick += 1
	if _scan_tick >= SCAN_TICKS:
		_scan_tick = 0
		_scan_deliveries()
		_update_target()
	_update_markers()


func _on_snapshot(snapshot: Dictionary) -> void:
	if not running:
		return
	var next := _recorder.events.size()
	var events := _recorder.events.slice(_event_cursor, next)
	_event_cursor = next
	var next_input := _recorder.inputs.size()
	var inputs := _recorder.inputs.slice(_input_cursor, next_input)
	_input_cursor = next_input
	var violations: Array = _rules.push(snapshot, events, inputs)
	if GameConfig.difficulty == "hard":
		return
	for violation: Dictionary in violations:
		var payload := violation.duplicate(true)
		payload["tick"] = int(snapshot["tick"]) + _recorder.start_tick
		payload["t"] = float(payload["tick"]) / Contracts.PHYSICS_HZ
		EventBus.emit_event(&"violation", payload)


func _on_load(event: Dictionary) -> void:
	if not running:
		return
	var id := str(event.get("load_id", ""))
	match str(event.get("kind", "")):
		"picked":
			_carried = id
			_cargo_slot.erase(id)
		"dropped", "fell":
			# E03 다단 화물은 상단 박스만 떨어지고 팔레트는 포크에 남는다.
			if not bool(event.get("partial", false)):
				_carried = ""
		"delivered":
			var slot: Marker3D = _slots.get(event.get("slot_id", ""))
			if slot:
				_cargo_slot[id] = slot
				_credit_delivery(id, str(slot.get_meta("zone_id")))
		_:
			return
	if str(event.get("kind", "")) in ["dropped", "fell"]:
		_scan_deliveries()
	_update_target()


## 시나리오 stacked_cargo: 바닥 슬롯 화물을 같은 cargo_id의 다단 화물(E03)로 바꾼다. 랙 슬롯은 위 보에 닿아 쓰지 않는다.
func _place_stacked_cargo() -> void:
	var scenario: Dictionary = HazardScenarioLoader.load_all().get(_scenario, {})
	var spec: Dictionary = scenario.get("stacked_cargo", {})
	var left := int(spec.get("count", 0))
	if left <= 0:
		return
	for id: String in _cargo_slot.keys():
		var slot: Marker3D = _cargo_slot[id]
		if left <= 0:
			break
		if _cargo_source.get(id) != spec.get("from_zone") or str(slot.get_meta("kind", "")) != "floor":
			continue
		for cargo: Node in get_tree().get_nodes_in_group(Contracts.GROUP_CARGO):
			if str(cargo.get_meta("cargo_id", "")) != id or not cargo is Node3D:
				continue
			var parent := cargo.get_parent()
			var xf := (cargo as Node3D).transform
			parent.remove_child(cargo)
			cargo.queue_free()
			StackedLoad.spawn(parent, id, xf)
			left -= 1
			break


## 하차/재탑승(E05). 거의 정지했을 때만 내린다. 리플레이에는 운전자 구역 이벤트로 남긴다.
func toggle_seat() -> void:
	if not running or not is_instance_valid(_vehicle) or not _vehicle.has_method("exit_vehicle"):
		return
	if _vehicle.is_exited():
		_vehicle.enter_vehicle()
		EventBus.emit_event(&"zone_entered", {"who": "driver", "zone_id": CAB_ZONE})
	elif absf(_vehicle.state.speed_kmh) <= EXIT_MAX_KMH:
		_vehicle.exit_vehicle()
		EventBus.emit_event(&"zone_exited", {"who": "driver", "zone_id": CAB_ZONE})


## 목적지 구역별 판정 영역. 트럭은 적재함 위(슬롯 묶음 + 여유, 상면 근처 높이)만, 나머지는 구역 사각형 전체.
func _build_regions() -> void:
	_regions.clear()
	var rects := {}
	if _map.has_method("get_minimap_zones"):
		for zone: Dictionary in _map.get_minimap_zones():
			if not rects.has(zone["zone_id"]) and zone["rect"] is Rect2:
				rects[zone["zone_id"]] = zone["rect"]
	for order: Dictionary in _orders:
		var zone := str(order["to_zone"])
		if _regions.has(zone):
			continue
		var slots: Array[Marker3D] = _map.get_slots(zone)
		if zone == "truck_bay" and not slots.is_empty():
			var bounds := Rect2(Vector2(slots[0].global_position.x, slots[0].global_position.z), Vector2.ZERO)
			var min_y := INF
			for slot: Marker3D in slots:
				bounds = bounds.expand(Vector2(slot.global_position.x, slot.global_position.z))
				min_y = minf(min_y, slot.global_position.y)
			_regions[zone] = {"rect": bounds.grow(TRUCK_MARGIN), "min_y": min_y + TRUCK_MIN_DY}
		elif rects.has(zone):
			_regions[zone] = {"rect": rects[zone], "min_y": -INF}
		elif not slots.is_empty():
			var bounds := Rect2(Vector2(slots[0].global_position.x, slots[0].global_position.z), Vector2.ZERO)
			for slot: Marker3D in slots:
				bounds = bounds.expand(Vector2(slot.global_position.x, slot.global_position.z))
			_regions[zone] = {"rect": bounds.grow(2.0), "min_y": -INF}


func _in_zone(pos: Vector3, zone: String) -> bool:
	var region: Dictionary = _regions.get(zone, {})
	if region.is_empty():
		return false
	return (region["rect"] as Rect2).has_point(Vector2(pos.x, pos.z)) and pos.y >= float(region["min_y"])


func _zone_distance(pos: Vector3, zone: String) -> float:
	var region: Dictionary = _regions.get(zone, {})
	if region.is_empty():
		return INF
	var rect: Rect2 = region["rect"]
	var p := Vector2(pos.x, pos.z)
	return p.distance_to(p.clamp(rect.position, rect.end))


## 놓인(포크에서 떨어져 거의 멈춘) 화물이 미완료 주문의 목적지 구역 안에 있으면 운반 완료로 인정한다.
func _scan_deliveries() -> void:
	if not running:
		return
	for node: Node in get_tree().get_nodes_in_group(Contracts.GROUP_CARGO):
		var cargo := node as RigidBody3D
		if cargo == null or not cargo.is_inside_tree():
			continue
		var id := str(cargo.get_meta("cargo_id", ""))
		if id.is_empty() or id == _carried or _completed.has(id) or not _cargo_source.has(id):
			continue
		if cargo.linear_velocity.length() > SETTLE_SPEED:
			continue
		for order: Dictionary in _orders:
			if int(order["done"]) >= int(order["count"]):
				continue
			var zone := str(order["to_zone"])
			if _in_zone(cargo.global_position, zone) and _credit_delivery(id, zone):
				break
		if not running or _finishing:
			return


## 운반 인정. 출발 구역이 맞는 주문을 먼저 채우고, 없으면 다른 출발 구역 화물도 받는다(남은 주문을 막지 않을 때만).
func _credit_delivery(id: String, zone: String) -> bool:
	if _completed.has(id):
		return false
	var source := str(_cargo_source.get(id, ""))
	if source.is_empty() or source == zone:
		return false
	var chosen: Dictionary = {}
	for order: Dictionary in _orders:
		if int(order["done"]) >= int(order["count"]) or zone != order["to_zone"]:
			continue
		if source == order["from_zone"]:
			chosen = order
			break
		if chosen.is_empty() and _can_substitute(id, source):
			chosen = order
	if chosen.is_empty():
		return false
	chosen["done"] = int(chosen["done"]) + 1
	_completed[id] = true
	_done += 1
	if _assigned == id:
		_assigned = ""
	_credit_notice = "%s 완료 (%d/%d)" % ["상차" if zone == "truck_bay" else "운반", _done, _total]
	_credit_notice_until = SimClock.tick + roundi(CREDIT_NOTICE_S * Contracts.PHYSICS_HZ)
	EventBus.emit_event(&"load_event", {"kind": "credited", "load_id": id, "zone_id": zone,
		"loads_delivered": _done, "loads_total": _total})
	if _done == _total:
		request_end("complete")
	return true


## source 구역 화물 id를 다른 주문에 써도, source에서 출발하는 주문을 채울 화물이 충분히 남는지.
func _can_substitute(id: String, source: String) -> bool:
	var needed := 0
	for order: Dictionary in _orders:
		if order["from_zone"] == source:
			needed += int(order["count"]) - int(order["done"])
	if needed == 0:
		return true
	var available := 0
	for other: String in _cargo_source:
		if other != id and _cargo_source[other] == source and not _completed.has(other):
			available += 1
	return available >= needed


## 들고 있는 화물을 받아 줄 미완료 주문(출발 구역 일치 우선). 없으면 빈 사전.
func _order_for_cargo(id: String) -> Dictionary:
	if id.is_empty() or _completed.has(id):
		return {}
	var source := str(_cargo_source.get(id, ""))
	var fallback: Dictionary = {}
	for order: Dictionary in _orders:
		if int(order["done"]) >= int(order["count"]) or source == order["to_zone"]:
			continue
		if source == order["from_zone"]:
			return order
		if fallback.is_empty() and _can_substitute(id, source):
			fallback = order
	return fallback


func _find_cargo(id: String) -> Node3D:
	for cargo: Node in get_tree().get_nodes_in_group(Contracts.GROUP_CARGO):
		if cargo is Node3D and str(cargo.get_meta("cargo_id", "")) == id:
			return cargo
	return null


## 목적지 표시 위치: 비어 있는 가장 가까운 슬롯(없으면 구역 중심).
func _destination_point(zone: String, from: Vector3) -> Vector3:
	var best := Vector3.INF
	var best_d := INF
	for slot: Marker3D in _map.get_slots(zone):
		if slot.has_meta("decor") or int(slot.get_meta("level", 0)) > 0:
			continue
		var taken := false
		for cargo: Node in get_tree().get_nodes_in_group(Contracts.GROUP_CARGO):
			if cargo is Node3D and str(cargo.get_meta("cargo_id", "")) != _carried \
					and (cargo as Node3D).global_position.distance_to(slot.global_position) < 0.9:
				taken = true
				break
		if taken:
			continue
		var d := slot.global_position.distance_to(from)
		if d < best_d:
			best_d = d
			best = slot.global_position
	if best == Vector3.INF:
		var region: Dictionary = _regions.get(zone, {})
		if region.is_empty():
			return from
		var c := (region["rect"] as Rect2).get_center()
		best = Vector3(c.x, maxf(0.0, float(region["min_y"]) - TRUCK_MIN_DY) if region["min_y"] > -INF else 0.0, c.y)
	return best


## 지금 표시할 화물을 고른다. 들고 있는 화물이 주문 대상이면 그것, 아니면 지정 화물을 유지하고, 없으면 가장 가까운 대상.
func _update_target() -> void:
	_target = null
	var pending := _current_order()
	if pending.is_empty() or not is_instance_valid(_vehicle):
		_assigned = ""
		return
	var here := _vehicle.global_position
	if not _carried.is_empty() and not _order_for_cargo(_carried).is_empty():
		_assigned = _carried
		_target = _destination_point(str(_order_for_cargo(_carried)["to_zone"]), here)
		return
	var current: Node3D = _find_cargo(_assigned) if not _assigned.is_empty() else null
	if current == null or _order_for_cargo(_assigned).is_empty():
		_assigned = ""
		var best_d := INF
		for order_pass in 2:
			for cargo: Node in get_tree().get_nodes_in_group(Contracts.GROUP_CARGO):
				var body := cargo as Node3D
				if body == null:
					continue
				var id := str(body.get_meta("cargo_id", ""))
				if not _cargo_source.has(id) or _completed.has(id) or id == _carried:
					continue
				# 1차: 현재 주문의 출발 구역, 2차: 받아 줄 주문이 있는 아무 화물.
				if order_pass == 0 and _cargo_source[id] != pending["from_zone"]:
					continue
				if order_pass == 1 and _order_for_cargo(id).is_empty():
					continue
				var d := body.global_position.distance_to(here)
				if d < best_d:
					best_d = d
					_assigned = id
					current = body
			if not _assigned.is_empty():
				break
	if is_instance_valid(current):
		_target = current.global_position


## 단계(1~4)와 안내문. 들고 있는 화물이 주문 대상이 아니면 0.
func _step_info() -> Dictionary:
	var pending := _current_order()
	if pending.is_empty() or not is_instance_valid(_vehicle):
		return {"step": 0, "title": "", "hint": ""}
	var here := _vehicle.global_position
	var st := _vehicle.state
	if not _carried.is_empty():
		var order := _order_for_cargo(_carried)
		if order.is_empty():
			return {"step": 0, "title": "주문 대상이 아닌 화물",
				"hint": "이 화물은 운반 수량에 들어가지 않습니다. 내려놓고 노란 표시 화물을 집으세요."}
		var zone := str(order["to_zone"])
		var zone_name: String = ZONE_NAMES.get(zone, zone)
		if _zone_distance(here, zone) > NEAR_DEST_M:
			var hint := "%s(청록 표시)로 이동하세요." % zone_name
			if zone == "truck_bay":
				hint = "트럭 적재함 옆(청록 표시)으로 이동하세요. 이동 중에는 포크를 낮게 유지합니다."
			return {"step": 3, "title": "%s(으)로 운반" % zone_name, "hint": hint}
		if zone == "truck_bay":
			var fork := st.fork_tip_height if st else 0.0
			if fork < TRUCK_LIFT_M:
				return {"step": 4, "title": "적재함 높이로 포크 올리기",
					"hint": "정지한 뒤 포크를 %.1f m 이상 올리세요 (현재 %.1f m)." % [TRUCK_LIFT_M, fork]}
			return {"step": 4, "title": "적재함 위에 내려놓기",
				"hint": "천천히 전진해 화물을 적재함 위에 올리고 포크를 내리세요. 적재함 어디에 놓아도 인정됩니다."}
		return {"step": 4, "title": "%s에 내려놓기" % zone_name,
			"hint": "%s 구역 안 아무 곳에나 포크를 내려 화물을 놓으세요." % zone_name}
	var cargo := _find_cargo(_assigned) if not _assigned.is_empty() else null
	if cargo != null and cargo.global_position.distance_to(here) <= NEAR_CARGO_M:
		return {"step": 2, "title": STEP_TITLES[2],
			"hint": "포크를 팔레트 구멍 높이로 맞추고 끝까지 넣은 뒤 들어 올리세요."}
	var source_name: String = ZONE_NAMES.get(_cargo_source.get(_assigned, pending["from_zone"]), pending["from_zone"])
	return {"step": 1, "title": STEP_TITLES[1],
		"hint": "%s의 노란 ▼ 표시 화물로 가세요. 미니맵의 목표 점도 같은 화물입니다." % source_name}


func _update_markers() -> void:
	if _markers == null or not is_instance_valid(_markers):
		return
	var cargo: Node3D = null
	var dest: Variant = null
	if _current_order().is_empty():
		_markers.show_targets(null, null)
		return
	if not _carried.is_empty() and not _order_for_cargo(_carried).is_empty():
		dest = _target
	elif not _assigned.is_empty():
		cargo = _find_cargo(_assigned)
	_markers.show_targets(cargo, dest)


func _current_order() -> Dictionary:
	for order: Dictionary in _orders:
		if int(order["done"]) < int(order["count"]):
			return order
	return {}


func get_hud_data() -> Dictionary:
	var elapsed := float(SimClock.tick - _recorder.start_tick) / Contracts.PHYSICS_HZ if _recorder else 0.0
	var seconds := maxi(0, int(elapsed))
	var order := _current_order()
	var order_text := "자유 주행" if _total == 0 else "모든 주문 완료"
	var info := _step_info()
	if not order.is_empty():
		order_text = "주문 %d/%d · %s → %s (%d/%d)" % [_orders.find(order) + 1, _orders.size(),
			ZONE_NAMES.get(order["from_zone"], order["from_zone"]), ZONE_NAMES.get(order["to_zone"], order["to_zone"]),
			int(order["done"]), int(order["count"])]
	var step_text := ""
	if int(info["step"]) > 0:
		step_text = "단계 %d/4 · %s" % [int(info["step"]), info["title"]]
	elif not str(info["title"]).is_empty():
		step_text = "! %s" % info["title"]
	var hint := str(info["hint"])
	if SimClock.tick < _credit_notice_until:
		step_text = "★ %s" % _credit_notice
		hint = "포크를 빼고 다음 표시 화물로 이동하세요." if _done < _total else "모든 주문을 완료했습니다."
	@warning_ignore("integer_division")
	return {"cash": _progress.get("cash", 0), "xp": _progress.get("xp", 0), "tier": _progress.get("tier", 1),
		"clock_text": "%02d:%02d" % [seconds / 60, seconds % 60], "order_text": order_text,
		"step": int(info["step"]), "step_text": step_text, "step_hint": hint, "target_id": _assigned,
		"progress": [_done, _total], "time_left_s": maxf(0.0, _duration - elapsed), "target_pos": _target}


func _on_tip_locked() -> void:
	request_end("tip_over")


func request_end(reason := "manual") -> void:
	if not running or _finishing:
		return
	if _vehicle.tipped and not _vehicle.tip_lock:
		return
	_finishing = true
	_finish.call_deferred(reason)


func _finish(reason: String) -> void:
	if _vehicle.tipped:
		if not _vehicle.tip_lock:
			_finishing = false
			return
		reason = "tip_over"
	running = false
	set_physics_process(false)
	if is_instance_valid(_markers):
		_markers.show_targets(null, null)
	EventBus.emit_event(&"shift_ended", {"scenario_id": _scenario, "difficulty": GameConfig.difficulty,
		"reason": reason, "loads_delivered": _done, "loads_total": _total})
	var path := _recorder.finish()
	var replay := ReplayIO.new().read(path) if not path.is_empty() else {}
	if replay.is_empty():
		replay = _recorder.document()
	var report := RuleEngine.evaluate(replay)
	report["end_reason"] = reason
	var feedback := Feedback.make(report)
	var reward := Progress.award(_progress, report)
	if Progress.save(reward, progress_path) != OK:
		push_warning("시프트 진행 데이터를 저장하지 못했습니다.")
	if not path.is_empty():
		var base := path.trim_suffix(".json")
		var io := ReplayIO.new()
		var report_error := io.write(base + ".report.json", report)
		var feedback_error := io.write(base + ".feedback.json", feedback)
		if report_error != OK or feedback_error != OK:
			push_warning("훈련 보고서 또는 피드백을 저장하지 못했습니다.")
	SceneFlow.end_shift(path, report, feedback, reward)
	SceneFlow.request_feedback(path, report, _progress["recent_grades"])
