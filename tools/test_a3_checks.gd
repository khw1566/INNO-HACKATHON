extends Node3D
## Godot --headless --path game --fixed-fps 60 res://scenes/test/test_a3_checks.tscn

const Factory := preload("res://scenes/test/test_a3_factory.tscn")
const Spawner := preload("res://scenes/npc/npc_spawner.tscn")
const Loader := preload("res://scripts/hazard/scenario_loader.gd")

var _failures: Array[String] = []
var _started: Dictionary = {}
var _resolved: Dictionary = {}
var _phone_states: Array[String] = []
var _factory: Node3D
var _director: HazardDirector
var _actual_spawner: NpcSpawner


class MockForklift extends Node3D:
	var reported := Contracts.VehicleState.new()

	func get_state() -> Contracts.VehicleState:
		reported.transform = global_transform
		return reported


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	await _test_npc()
	await _test_scenarios()
	for failure in _failures:
		printerr("FAIL A3: ", failure)
	get_tree().quit(0 if _failures.is_empty() else 1)


func _test_npc() -> void:
	var before := _failures.size()
	var vehicle := MockForklift.new()
	vehicle.add_to_group(Contracts.GROUP_FORKLIFT)
	add_child(vehicle)
	var spawner := Spawner.instantiate() as NpcSpawner
	add_child(spawner)
	spawner.reset(10)
	var route := PackedVector3Array([Vector3.ZERO, Vector3(0, 0, 20)])
	vehicle.position = Vector3(0, 0, 5)
	vehicle.reported.linear_velocity = Vector3(0, 0, -2)
	var npc := spawner.spawn("worker", "", "WALK", {"route": route})
	await _wait_ticks(2)
	_expect(npc.state == Pedestrian.YIELD, "정면 접근 시 양보")
	spawner.despawn(npc.entity_id)
	vehicle.position = Vector3(0, 0, -4)
	vehicle.reported.linear_velocity = Vector3(0, 0, 2)
	npc = spawner.spawn("guard", "", "WALK", {"route": route})
	await _wait_ticks(2)
	_expect(npc.state == Pedestrian.WALK, "경적 없는 후방 접근 시 보행 유지")
	vehicle.reported.horn = true
	await _wait_ticks(2)
	_expect(npc.state == Pedestrian.YIELD, "후방 경적 인지 후 양보")
	spawner.despawn(npc.entity_id)
	vehicle.reported.horn = false
	npc = spawner.spawn("visitor", "", "DISTRACTED", {"route": route})
	await _wait_ticks(2)
	_expect(npc.state == Pedestrian.DISTRACTED, "휴대폰 보행")
	vehicle.reported.horn = true
	await _wait_ticks(2)
	_expect(npc.state == Pedestrian.STARTLED, "휴대폰을 보다가 경적에 놀람")
	EventBus.clear_log()
	vehicle.position = Vector3.ZERO
	await _wait_ticks(6)
	_expect(npc.state == Pedestrian.HIT, "차량 접촉 후 넘어짐")
	var reports := EventBus.event_log.filter(func(e: Dictionary) -> bool: return e["signal"] == "collision")
	_expect(reports.size() == 1, "충돌 기록 한 건")
	_expect(spawner.snapshot()[0]["state"] == "hit", "스냅샷의 넘어짐 상태")
	vehicle.queue_free()
	spawner.queue_free()
	await get_tree().process_frame
	if before == _failures.size():
		print("PASS A3 NPC")


func _test_scenarios() -> void:
	var before := _failures.size()
	var scenarios := Loader.load_all()
	_expect(scenarios.size() == 3, "세 개 시나리오 읽기")
	var bad := {"invalid": {"title": "검사", "night": false, "seed": 1, "duration_s": 30, "events": [
		{"id": "a", "type": "phone", "trigger": {"kind": "after_event", "event_id": "a"}, "params": {}}]}}
	_expect(Loader.validate(bad).contains("순환"), "순환 참조 검사")
	bad["invalid"]["events"][0]["type"] = "unknown"
	_expect(Loader.validate(bad).contains("알 수 없는"), "알 수 없는 유형 검사")
	GameConfig.scenario_id = "free_drive"
	_factory = Factory.instantiate() as Node3D
	_factory.get_node("World/FactoryMap").set("build_scenery", false)
	add_child(_factory)
	_director = _factory.get_node("Directors/HazardDirector")
	_actual_spawner = _factory.get_node("Npcs")
	EventBus.hazard_started.connect(_record_started)
	EventBus.hazard_resolved.connect(_record_resolved)
	EventBus.phone_event.connect(_record_phone)
	await _wait_ticks(4)
	_expect(_actual_spawner.get_npcs().size() >= 3, "실제 공장 맵 배경 NPC 배치")
	var background := _actual_spawner.snapshot()
	_actual_spawner.setup()
	_expect(background.map(func(d: Dictionary) -> String: return d["id"]) ==
		_actual_spawner.snapshot().map(func(d: Dictionary) -> String: return d["id"]), "배경 NPC 시드 재현")
	for npc in _actual_spawner.get_npcs():
		_actual_spawner.despawn(npc.entity_id)
	var actual_forklift := get_tree().get_first_node_in_group(Contracts.GROUP_FORKLIFT)
	actual_forklift.remove_from_group(Contracts.GROUP_FORKLIFT)
	actual_forklift.process_mode = Node.PROCESS_MODE_DISABLED
	if actual_forklift is RigidBody3D:
		actual_forklift.freeze = true
	var vehicle := MockForklift.new()
	vehicle.add_to_group(Contracts.GROUP_FORKLIFT)
	add_child(vehicle)
	vehicle.position = Vector3(22, 0, 22)
	vehicle.rotate_y(PI)
	vehicle.reported.headlamps = true
	vehicle.reported.beacon = true
	_director.setup()

	_expect(_director.start("demo_short"), "데모 시작")
	await _wait_ticks(171 * Contracts.PHYSICS_HZ)
	_expect(_started.size() == 6 and _resolved.size() == 6, "데모 6종 시작·해소")
	_expect(_outcome("demo_phone") == "answered", "전화 응답은 통화 후 해소")
	var phone_time: float = _resolved.get("demo_phone", {}).get("response_time", -1.0)
	_expect(is_zero_approx(phone_time), "전화 응답 시간에 통화 시간이 포함되지 않음")
	_expect(_phone_states == ["ring", "answered"], "전화 수신·응답 신호")
	_expect(_outcome("demo_night") == "stopped", "전조등과 경광등 점검")
	_expect(_outcome("demo_visitor") == "avoided", "방문자 경로 완료")
	_expect(_started.get("demo_urgent", {}).get("meta", {}).has("target_pos"), "실제 적재 위치 목표 게시")
	var first_schedule := _start_ticks()
	var first_cross: Dictionary = _started.get("demo_cross", {})
	_expect(first_cross.has("pos") and first_cross.get("meta", {}).has("entity_id"), "실제 공장 보행 경로에 스폰")
	if before == _failures.size():
		print("PASS A3 demo: 6 hazard types on factory map")

	var seed_before := _failures.size()
	_clear_events()
	_expect(_director.start("demo_short"), "데모 재시작")
	await _wait_ticks(171 * Contracts.PHYSICS_HZ)
	_expect(first_schedule == _start_ticks(), "같은 시나리오 시드의 이벤트 시작 틱 재현")
	if seed_before == _failures.size():
		print("PASS A3 seed")

	var trigger_before := _failures.size()
	_clear_events()
	_expect(_director.start("day_shift_01"), "주간 시작")
	EventBus.emit_event(&"zone_entered", {"zone_id": "warehouse", "who": "npc_unrelated"})
	EventBus.emit_event(&"zone_entered", {"zone_id": "warehouse", "who": "forklift"})
	EventBus.emit_event(&"load_event", {"kind": "picked"})
	await _wait_ticks(16 * Contracts.PHYSICS_HZ)
	_expect(_started.has("day_phone") and not _started.has("day_cross") and not _started.has("day_urgent"),
		"구역 최소 시간·진입 주체·진입 횟수와 화물 지연 트리거")
	EventBus.emit_event(&"zone_entered", {"zone_id": "warehouse", "who": "forklift"})
	await _wait_ticks(2)
	_expect(_started.has("day_cross") and _started.has("day_urgent"), "두 번째 차량 진입 트리거")
	EventBus.emit_event(&"tip_over", {"tip_risk": 1.0})
	_expect(_outcome("day_urgent") == "collided", "전도 이벤트 결과")
	var cross_id: String = _started.get("day_cross", {}).get("meta", {}).get("entity_id", "")
	EventBus.emit_event(&"collision", {"kind": "npc", "other_id": cross_id})
	_expect(_outcome("day_cross") == "collided" and _actual_spawner.get_npc(cross_id) != null, "충돌 후 쓰러진 보행자 유지")
	_director.stop()
	_expect(_actual_spawner.get_npc(cross_id) == null, "시프트 종료 시 이벤트 보행자 제거")

	_clear_events()
	_expect(_director.start("night_shift_01"), "야간 시작")
	vehicle.reported.beacon = false
	EventBus.emit_event(&"load_event", {"kind": "delivered"})
	await _wait_ticks(5 * Contracts.PHYSICS_HZ)
	_expect(_started.has("night_phone") and _started.has("night_check"), "화물 인도와 야간 트리거")
	EventBus.emit_event(&"phone_event", {"id": "night_phone", "state": "dismissed"})
	_expect(_outcome("night_phone") == "dismissed", "전화 거절 처리")
	await _wait_ticks(27 * Contracts.PHYSICS_HZ)
	_expect(_outcome("night_check") == "ignored", "경광등을 켜지 않은 야간 결과")
	if trigger_before == _failures.size():
		print("PASS A3 event triggers and outcomes")


func _wait_ticks(count: int) -> void:
	var until := SimClock.tick + count
	while SimClock.tick < until:
		await get_tree().physics_frame


func _record_started(e: Dictionary) -> void:
	_expect(not _started.has(e["id"]), "이벤트 시작 중복: %s" % e["id"])
	_started[e["id"]] = e


func _record_resolved(e: Dictionary) -> void:
	_expect(not _resolved.has(e["id"]), "이벤트 해소 중복: %s" % e["id"])
	_resolved[e["id"]] = e


func _record_phone(e: Dictionary) -> void:
	_phone_states.append(e["state"])
	if e["id"] == "demo_phone" and e["state"] == "ring":
		EventBus.emit_event(&"phone_event", {"id": e["id"], "state": "answered"})


func _start_ticks() -> Array[int]:
	var result: Array[int] = []
	if not _started.is_empty():
		var origin: int = _started.values()[0]["tick"]
		for e in _started.values():
			result.append(int(e["tick"]) - origin)
	return result


func _outcome(id: String) -> String:
	return _resolved.get(id, {}).get("outcome", "")


func _clear_events() -> void:
	_started.clear()
	_resolved.clear()
	_phone_states.clear()


func _expect(ok: bool, description: String) -> void:
	if not ok:
		_failures.append(description)
