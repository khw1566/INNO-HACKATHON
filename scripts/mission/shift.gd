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


func setup(main: Node) -> void:
	set_physics_process(false)
	if not enabled:
		return
	_map = main.get_node("World/FactoryMap")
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
	_update_target()
	_rules = RuleEngine.new(GameConfig.difficulty)
	running = true
	_starting = false
	_recorder.begin()
	EventBus.emit_event(&"shift_started", {"scenario_id": _scenario, "difficulty": GameConfig.difficulty, "seed": GameConfig.seed})
	set_physics_process(true)


func _physics_process(_delta: float) -> void:
	if Input.is_action_just_pressed("exit_vehicle"):
		toggle_seat()
	if _duration > 0.0 and SimClock.tick - _recorder.start_tick >= roundi(_duration * Contracts.PHYSICS_HZ):
		request_end("time")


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


func _credit_delivery(id: String, zone: String) -> void:
	if _completed.has(id):
		return
	for order: Dictionary in _orders:
		if int(order["done"]) >= int(order["count"]) or zone != order["to_zone"] or _cargo_source.get(id) != order["from_zone"]:
			continue
		order["done"] = int(order["done"]) + 1
		_completed[id] = true
		_done += 1
		if _done == _total:
			request_end("complete")
		return


func _update_target() -> void:
	_target = null
	var pending := _current_order()
	if pending.is_empty():
		return
	var destination := str(pending["to_zone"])
	var assigned_cargo: Node3D
	if not _carried.is_empty() and not _completed.has(_carried):
		for order: Dictionary in _orders:
			if order["from_zone"] == _cargo_source.get(_carried) and int(order["done"]) < int(order["count"]):
				destination = str(order["to_zone"])
				for slot: Marker3D in _map.get_slots(destination):
					if not slot.has_meta("decor") and slot not in _cargo_slot.values():
						_target = slot.global_position
						return
	for cargo: Node3D in get_tree().get_nodes_in_group(Contracts.GROUP_CARGO):
		var id := str(cargo.get_meta("cargo_id", ""))
		if _cargo_source.get(id) == pending["from_zone"] and not _completed.has(id):
			assigned_cargo = cargo
			break
	if is_instance_valid(assigned_cargo):
		_target = assigned_cargo.global_position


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
	if not order.is_empty():
		order_text = "%s → %s" % [ZONE_NAMES.get(order["from_zone"], order["from_zone"]), ZONE_NAMES.get(order["to_zone"], order["to_zone"])]
	@warning_ignore("integer_division")
	return {"cash": _progress.get("cash", 0), "xp": _progress.get("xp", 0), "tier": _progress.get("tier", 1),
		"clock_text": "%02d:%02d" % [seconds / 60, seconds % 60], "order_text": order_text,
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
	EventBus.emit_event(&"shift_ended", {"scenario_id": _scenario, "difficulty": GameConfig.difficulty,
		"reason": reason, "loads_delivered": _done, "loads_total": _total})
	var path := _recorder.finish()
	var replay := ReplayIO.new().read(path) if not path.is_empty() else {}
	if replay.is_empty():
		replay = _recorder.document()
	var report := RuleEngine.evaluate(replay)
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
