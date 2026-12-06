extends Node
## 별도 플레이 세션에서 녹화 입력을 주입하고 스냅샷 체크섬과 필드 차이를 집계한다.

signal completed(result: Dictionary)

const RECORDING_PRIORITY := 1000

var correct_motion := false
var mismatches: Array[Dictionary] = []
var correction_count := 0
var checked := 0
var error := ""

var _player: ReplayPlayer
var _vehicle: Node
var _clock: Node
var _recording_start := 0
var _index := 0
var _seat_events: Dictionary = {}  # 상대 틱 → [zone_exited|zone_entered]


func _ready() -> void:
	process_physics_priority = RECORDING_PRIORITY + 1
	set_physics_process(false)


## 새 메인 씬에서 첫 물리 틱 전에 호출한다. 뷰어에서는 스냅샷 재생을 사용한다.
func start(replay: Dictionary) -> bool:
	if is_physics_processing():
		error = "재시뮬레이션이 이미 실행 중입니다."
		return false
	_clock = get_node_or_null("/root/SimClock")
	_vehicle = ReplayProbe.find_vehicle(get_tree(), get_parent())
	if _clock == null or _vehicle == null or not _vehicle.has_method("set_input_override"):
		error = "재시뮬레이션에 필요한 시계 또는 차량 컨트롤러가 없습니다."
		return false
	if _player == null:
		_player = ReplayPlayer.new()
		_player.apply_to_scene = false
		add_child(_player)
	if not _player.load_data(replay):
		error = _player.error
		return false
	if int(_player.header["physics_hz"]) != Engine.physics_ticks_per_second:
		error = "기록과 현재 물리 틱 주기가 다릅니다."
		return false
	var main := get_parent()
	var map: Node = main.get_shift_map() if main.has_method("get_shift_map") else null
	var map_id: String = map.replay_map_id() if map and map.has_method("replay_map_id") else Contracts.MAP_ID
	if _player.header["map_id"] != map_id:
		error = "현재 맵과 다른 버전의 기록입니다. 스냅샷 재생을 사용하세요."
		return false
	error = ""
	_recording_start = int(_player.header.get("start_tick", 0))
	_index_seat_events()
	_index = 0
	checked = 0
	mismatches.clear()
	correction_count = 0
	_clock.connect(&"ticked", _inject_input)
	var initial_tick := int(_clock.get("tick")) - _recording_start
	if initial_tick == 0:
		_compare_at(0)
	if _index == _player.snapshots.size():
		_complete.call_deferred()
	else:
		set_physics_process(true)
	return true


func _inject_input(tick: int) -> void:
	if tick >= _recording_start:
		_vehicle.call("set_input_override", _player.input_at(tick - _recording_start))
		_apply_seat_events(tick - _recording_start)


## A7 E05: 하차·재탑승은 입력 스트림에 없으므로 녹화된 운전자 구역 이벤트(shift.gd)로 같은 틱에 다시 부른다.
func _apply_seat_events(rel_tick: int) -> void:
	for signal_name: String in _seat_events.get(rel_tick, []):
		_vehicle.call("exit_vehicle" if signal_name == "zone_exited" else "enter_vehicle")


func _index_seat_events() -> void:
	_seat_events.clear()
	if not _vehicle.has_method("exit_vehicle"):
		return
	for event: Dictionary in _player.events:
		if event.get("who") == "driver" and event.get("zone_id") == "forklift_cab":
			var tick := int(event.get("tick", -1))
			if not _seat_events.has(tick):
				_seat_events[tick] = []
			_seat_events[tick].append(str(event.get("signal", "")))


func _physics_process(_delta: float) -> void:
	var tick := int(_clock.get("tick")) - _recording_start
	_compare_at(tick)
	if _index == _player.snapshots.size():
		_complete()


func _compare_at(tick: int) -> void:
	while _index < _player.snapshots.size():
		var recorded: Dictionary = _player.snapshots[_index]
		var expected_tick := int(recorded["tick"])
		if expected_tick > tick:
			break
		_index += 1
		checked += 1
		if expected_tick < tick:
			mismatches.append({"tick": expected_tick, "field_diffs": {"tick": {"recorded": expected_tick, "current": tick}}})
			continue
		var current := ReplayRecorder.build_snapshot(get_tree(), _vehicle, tick)
		var expected_checksum: String = recorded.get("checksum", "")
		if expected_checksum.is_empty():
			expected_checksum = ReplayChecksum.compute(recorded)
		if current["checksum"] != expected_checksum:
			mismatches.append({"tick": tick, "field_diffs": ReplayChecksum.field_diffs(recorded, current)})
			if correct_motion and _vehicle is RigidBody3D:
				_restore_motion(recorded)
				correction_count += 1


func _restore_motion(snapshot: Dictionary) -> void:
	var body := _vehicle as RigidBody3D
	var state := ReplayProbe.state_from_snapshot(snapshot["forklift"])
	body.global_transform = state.transform
	body.linear_velocity = state.linear_velocity
	body.angular_velocity = state.angular_velocity
	var rid := body.get_rid()
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, state.transform)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, state.linear_velocity)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, state.angular_velocity)
	ReplayProbe.apply_cargo(get_tree(), snapshot.get("cargo", []), false)


func _complete() -> void:
	set_physics_process(false)
	_clock.disconnect(&"ticked", _inject_input)
	_vehicle.call("set_input_override", null)
	completed.emit({
		"checked": checked,
		"matched": checked - mismatches.size(),
		"match_rate": float(checked - mismatches.size()) / maxi(checked, 1),
		"mismatches": mismatches.duplicate(true),
		"correction_count": correction_count,
	})
