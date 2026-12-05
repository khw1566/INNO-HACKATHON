extends RefCounted
## A5 검사 공용: main.tscn 조립(녹화기 부착, 컨트롤러가 없으면 대역 차량), 자동 입력 주입 노드.

const MAIN := "res://scenes/main.tscn"
const MOCK := "res://tools/test_a5_mock_vehicle.gd"
const DIR := "user://a5_test"
const RECORD_COPY := "user://a5_test/record_latest.json"


## 자동 입력을 SimClock 틱마다 차량에 넣는 노드(SimClock 다음, 차량 이전에 실행).
## route가 비어 있으면 source(tick)를 그대로 넣는다(녹화·재생 검사용 개방 루프).
## route가 있으면 조향·가감속을 경로 추종으로 바꾸고, 막히면 후진해서 빠져나온다(성능 검사용).
class AutoDriver:
	extends Node
	const LOOKAHEAD := 3.5
	const CRUISE_KMH := 10.0
	const TURN_KMH := 6.0
	const STUCK_TICKS := 60
	const RECOVER_TICKS := 100
	var vehicle: Node
	var source: Callable  # func(tick:int) -> Contracts.InputState
	var route := PackedVector2Array()  # XZ 순환 경로
	var max_speed_kmh := 0.0
	var distance_m := 0.0
	var recoveries := 0
	var _wp := 0
	var _stuck := 0
	var _recover := 0
	var _last_pos := Vector3.INF

	func _init() -> void:
		process_physics_priority = -500

	func _physics_process(_d: float) -> void:
		if not (vehicle and vehicle.has_method("set_input_override") and source.is_valid()):
			return
		var tick: int = get_node("/root/SimClock").tick
		var input: Contracts.InputState = source.call(tick)
		var body := vehicle as Node3D
		var pos := body.global_position
		if _last_pos != Vector3.INF:
			distance_m += Vector2(pos.x - _last_pos.x, pos.z - _last_pos.z).length()
		_last_pos = pos
		var speed_kmh := 0.0
		if vehicle.has_method("get_state"):
			speed_kmh = float(vehicle.call("get_state").speed_kmh)
		max_speed_kmh = maxf(max_speed_kmh, absf(speed_kmh))
		if not route.is_empty() and tick >= 30:
			_follow_route(input, body, speed_kmh)
		vehicle.call("set_input_override", input)

	func _follow_route(input: Contracts.InputState, body: Node3D, speed_kmh: float) -> void:
		var p := Vector2(body.global_position.x, body.global_position.z)
		while p.distance_to(route[_wp]) < LOOKAHEAD:
			_wp = (_wp + 1) % route.size()
		var fwd3 := body.global_basis.z
		var fwd := Vector2(fwd3.x, fwd3.z).normalized()
		var to := (route[_wp] - p).normalized()
		# 위에서 볼 때 +조향 = +Y 회전. Vector3.signed_angle_to와 같은 부호.
		var err := Vector3(fwd.x, 0.0, fwd.y).signed_angle_to(Vector3(to.x, 0.0, to.y), Vector3.UP)
		input.parking_brake = false
		input.lift = minf(input.lift, 0.0)  # 포크를 올린 채 고속 선회하면 전도 위험
		if _recover > 0:
			_recover -= 1
			input.direction = Contracts.DIR_REVERSE
			input.throttle = 0.5
			input.service_brake = 0.0
			input.steer = -signf(err) if absf(err) > 0.1 else 0.0
			return
		input.direction = Contracts.DIR_FORWARD
		input.steer = clampf(err * 1.6, -1.0, 1.0)
		var target := lerpf(CRUISE_KMH, TURN_KMH, clampf(absf(err) / 0.8, 0.0, 1.0))
		input.throttle = clampf((target - speed_kmh) * 0.25 + 0.3, 0.0, 0.8)
		input.service_brake = 0.4 if speed_kmh > target + 2.0 else 0.0
		if input.service_brake > 0.0:
			input.throttle = 0.0
		if absf(speed_kmh) < 1.0:
			_stuck += 1
			if _stuck > STUCK_TICKS:
				_stuck = 0
				_recover = RECOVER_TICKS
				recoveries += 1
		else:
			_stuck = 0


## main.tscn을 띄울 준비. 반환 {main, recorder, vehicle, mocked}. 트리에 넣는 건 호출자.
static func build_main(with_recorder := true) -> Dictionary:
	var main: Node = (load(MAIN) as PackedScene).instantiate()
	var vehicle: Node = main.get_node("Forklift")
	var mocked := false
	if not vehicle.has_method("get_state"):
		vehicle.set_script(load(MOCK))
		mocked = true
	var rec: ReplayRecorder = null
	if with_recorder:
		var slot := main.get_node("Directors/Recorder")
		if slot is ReplayRecorder:
			rec = slot
		else:
			rec = ReplayRecorder.new()
			rec.name = "ReplayRecorder"
			slot.add_child(rec)
		rec.replay_dir = DIR.path_join("replays")
	return {"main": main, "recorder": rec, "vehicle": vehicle, "mocked": mocked}


static func auto_input(tick: int) -> Contracts.InputState:
	return (load(MOCK) as GDScript).call("auto_input", tick)


## 성능 검사 순환 경로(야드 중앙, 창고 앞 소품·트럭 베이·하역장 사이 빈 구역). 스폰(14.5, 25.2)에서 동쪽으로 출발.
static func perf_route() -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(24.0, 25.0), Vector2(46.0, 25.0), Vector2(48.0, 21.0), Vector2(46.0, 17.5),
		Vector2(14.0, 17.5), Vector2(11.0, 21.0), Vector2(14.0, 25.0),
	])
