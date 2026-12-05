extends Node
## E05 · 주차 브레이크 미체결 하차 및 차량 밀림(A7 에이전트 A).
## 운전자가 ForkliftController.exit_vehicle()로 내리면 하차 순간의 조작 상태를 고정한다. 비운 차량이
## 하차 위치에서 ROLL_START_M 넘게 움직이거나 ROLL_START_KMH를 넘으면 사고 구간을 연다
## (hazard_started type "vehicle_rollaway"). 차량이 멈추거나, 운전자가 다시 타서 세우면 hazard_resolved로
## 닫는다. 주차 브레이크를 걸고 내렸거나 평지라서 움직이지 않으면 사고는 없다(절차 위반은 R09 판정).
## 판정 키·점수 연결은 통합 담당이 rules.json·RuleEngine에서 한다.

const ROLL_START_M := 0.25
const ROLL_START_KMH := 1.0
const STOP_KMH := 0.2
const STOP_HOLD := 1.0  # s
const MAX_ROLL_S := 30.0

var vehicle: RigidBody3D

var exited := false
var exit_tick := -1
var exit_pos := Vector3.ZERO
var exit_flags := {}
var rolling := false
## 하차 중 고정된 조작(throttle·브레이크·유압 0, 주차·방향·키는 하차 순간 값).
var locked_input: Contracts.InputState = null

var _hazard_id := ""
var _start_tick := -1
var _max_kmh := 0.0
var _collided := false
var _collision_ids: Array[String] = []
var _still := 0.0
var _roll_time := 0.0


func setup(body: RigidBody3D) -> void:
	vehicle = body
	if not EventBus.collision.is_connected(_on_collision):
		EventBus.collision.connect(_on_collision)


func reset() -> void:
	exited = false
	exit_tick = -1
	exit_flags = {}
	locked_input = null
	_clear_roll()


## 하차. input = 하차 직전 틱의 입력.
func on_exit(input: Contracts.InputState) -> void:
	if exited:
		return
	exited = true
	exit_tick = SimClock.tick
	exit_pos = vehicle.global_position
	locked_input = input.duplicate_state()
	locked_input.throttle = 0.0
	locked_input.service_brake = 0.0
	locked_input.lift = 0.0
	locked_input.tilt = 0.0
	locked_input.side_shift = 0.0
	locked_input.horn = false
	locked_input.phone_dismiss = false
	exit_flags = {"parking_brake": input.parking_brake, "direction": input.direction,
		"key_state": input.key_state, "engine_running": vehicle.interlock.engine_running}


## 재탑승. 사고 구간이 열려 있으면 운전자가 세울 때 닫힌다.
func on_enter() -> void:
	exited = false
	locked_input = null


func update(dt: float) -> void:
	var speed_kmh := absf(vehicle.linear_velocity.length() * 3.6)
	if not rolling:
		if not exited:
			return
		var moved := Vector2(vehicle.global_position.x - exit_pos.x, vehicle.global_position.z - exit_pos.z).length()
		if moved > ROLL_START_M or speed_kmh > ROLL_START_KMH:
			_start_roll(moved)
		return
	_roll_time += dt
	_max_kmh = maxf(_max_kmh, speed_kmh)
	_still = _still + dt if speed_kmh < STOP_KMH else 0.0
	if _still >= STOP_HOLD or _roll_time >= MAX_ROLL_S:
		_resolve("rolled_stopped" if exited else "driver_recovered")


func _start_roll(moved: float) -> void:
	rolling = true
	_start_tick = SimClock.tick
	_hazard_id = "E05_%d" % _start_tick
	_max_kmh = 0.0
	_collided = false
	_collision_ids.clear()
	_still = 0.0
	_roll_time = 0.0
	var pos := vehicle.global_position
	EventBus.emit_event(&"hazard_started", {"id": _hazard_id, "type": "vehicle_rollaway", "event_id": "E05",
		"source": "vehicle", "target_id": _entity_id(), "cause": _cause(),
		"exit_tick": exit_tick, "exit_flags": exit_flags.duplicate(), "moved_m": moved,
		"slope_deg": _slope_deg(), "pos": [pos.x, pos.y, pos.z]})


func _resolve(result: String) -> void:
	var pos := vehicle.global_position
	var distance := Vector2(pos.x - exit_pos.x, pos.z - exit_pos.z).length()
	EventBus.emit_event(&"hazard_resolved", {"id": _hazard_id, "type": "vehicle_rollaway", "event_id": "E05",
		"source": "vehicle", "target_id": _entity_id(), "cause": _cause(),
		"outcome": "collided" if _collided else "ignored",
		"result": "collided" if _collided else result, "collision_ids": _collision_ids.duplicate(),
		"distance_m": distance, "max_speed_kmh": _max_kmh,
		"response_time": float(SimClock.tick - _start_tick) / Contracts.PHYSICS_HZ,
		"exit_tick": exit_tick, "start_tick": _start_tick, "pos": [pos.x, pos.y, pos.z]})
	_clear_roll()


func _clear_roll() -> void:
	rolling = false
	_hazard_id = ""
	_start_tick = -1
	_collided = false
	_collision_ids.clear()
	_still = 0.0
	_roll_time = 0.0


func _on_collision(e: Dictionary) -> void:
	if not rolling:
		return
	_collided = true
	var other := str(e.get("other_id", ""))
	if not other.is_empty() and not other in _collision_ids:
		_collision_ids.append(other)


func _cause() -> String:
	if not bool(exit_flags.get("parking_brake", true)):
		return "parking_brake_off_exit"
	return "rolled_with_parking_brake"


func _entity_id() -> String:
	return str(vehicle.get("entity_id"))


func _slope_deg() -> float:
	var n: Vector3 = vehicle.wheels.ground_normal
	return rad_to_deg(acos(clampf(n.dot(Vector3.UP), -1.0, 1.0)))
