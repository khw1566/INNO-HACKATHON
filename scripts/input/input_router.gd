class_name InputRouter
extends Node
## 키보드·조이스틱·콕핏 클릭 → Contracts.InputState(A2-10). 디지털 입력은 램프로 부드럽게 만든다.
## 토글(주차·전조등·경광등·벨트·키)은 여기서 래치한다. 쉬움 난이도(controls = "simple")의
## 자동 시동·자동 방향 전환(A2-45)도 여기서 만든다. 컨트롤러가 매 물리 틱 sample()을 부른다.

const CabSettings := preload("res://scripts/ui/cab_view_settings.gd")
const JOY_STEER_AXIS := JOY_AXIS_LEFT_X
const JOY_THROTTLE_AXIS := JOY_AXIS_TRIGGER_RIGHT
const JOY_BRAKE_AXIS := JOY_AXIS_TRIGGER_LEFT
const SIMPLE_MOVING_KMH := 0.5
const AUTO_LEVEL_GAIN := 5.0

## 키 값이 바뀔 때 콘솔에 출력(A2-10 확인용).
@export var debug_print := false

var controls := "standard"  # simple | standard | realistic
var steer_rate := 1.4
var steer_return_rate := 2.0
var pedal_rate := 3.0
var auto_level_tilt := false

# 래치 상태
var key_state := Contracts.KEY_OFF
var direction := Contracts.DIR_NEUTRAL
var gear := Contracts.START_GEAR
var parking_brake := true
var headlamps := false
var beacon := false
var seat_belt := false

# 램프 상태
var _steer := 0.0
var _throttle := 0.0
var _brake := 0.0
var _last: Contracts.InputState
var _key_start_held := false

## 콕핏 클릭(A2-25)이 넣는 레버 값. 키보드 값과 더해 −1..1로 자른다.
var cockpit_levers := {"lift": 0.0, "tilt": 0.0, "side_shift": 0.0}
var _cockpit_key_start := false

## 차량 상태 조회용(쉬움 자동 조작). forklift_controller가 넣는다.
var vehicle: Node = null


func _ready() -> void:
	apply_difficulty()


## GameConfig 난이도 값을 다시 읽는다.
func apply_difficulty() -> void:
	controls = str(GameConfig.get_param("controls", "standard"))
	steer_rate = float(GameConfig.get_param("steer_rate", 1.4))
	steer_return_rate = float(GameConfig.get_param("steer_return_rate", steer_rate + 0.5))
	pedal_rate = float(GameConfig.get_param("pedal_rate", 3.0))
	auto_level_tilt = bool(GameConfig.get_param("auto_level_tilt", controls == "simple"))
	if controls == "simple":
		seat_belt = true


func reset() -> void:
	key_state = Contracts.KEY_OFF
	direction = Contracts.DIR_NEUTRAL
	gear = Contracts.START_GEAR
	parking_brake = true
	headlamps = false
	beacon = false
	seat_belt = controls == "simple"
	_steer = 0.0
	_throttle = 0.0
	_brake = 0.0
	_last = null
	_key_start_held = false
	_cockpit_key_start = false
	for lever in cockpit_levers:
		cockpit_levers[lever] = 0.0


# --- 콕핏 클릭용 공개 조작 ---

func cockpit_toggle_key() -> void:
	key_state = Contracts.KEY_OFF if key_state != Contracts.KEY_OFF else Contracts.KEY_ON


func cockpit_hold_start(held: bool) -> void:
	_cockpit_key_start = held


func cockpit_set_direction(d: int) -> void:
	direction = clampi(d, -1, 1)


func cockpit_toggle_parking() -> void:
	parking_brake = not parking_brake


func cockpit_toggle_belt() -> void:
	seat_belt = not seat_belt


func cockpit_toggle_headlamps() -> void:
	headlamps = not headlamps


func cockpit_toggle_beacon() -> void:
	beacon = not beacon


func sample(dt: float) -> Contracts.InputState:
	var s := Contracts.InputState.new()
	# --- 토글·래치 ---
	if Input.is_action_just_pressed("key_toggle"):
		key_state = Contracts.KEY_OFF if key_state != Contracts.KEY_OFF else Contracts.KEY_ON
	var start_held := Input.is_action_pressed("key_start") or _cockpit_key_start
	if start_held:
		key_state = Contracts.KEY_START
	elif _key_start_held:
		key_state = Contracts.KEY_ON
	_key_start_held = start_held
	if Input.is_action_just_pressed("dir_forward"):
		direction = Contracts.DIR_FORWARD
	if Input.is_action_just_pressed("dir_neutral"):
		direction = Contracts.DIR_NEUTRAL
	if Input.is_action_just_pressed("dir_reverse"):
		direction = Contracts.DIR_REVERSE
	for selected_gear in range(Contracts.MIN_GEAR, Contracts.MAX_GEAR + 1):
		if Input.is_action_just_pressed("gear_%d" % selected_gear):
			gear = selected_gear
	if Input.is_action_just_pressed("parking_brake"):
		parking_brake = not parking_brake
	if Input.is_action_just_pressed("headlamps"):
		headlamps = not headlamps
	if Input.is_action_just_pressed("beacon"):
		beacon = not beacon
	if Input.is_action_just_pressed("seat_belt"):
		seat_belt = not seat_belt

	# --- 아날로그 목표값 ---
	var steer_target := Input.get_action_strength("steer_left") - Input.get_action_strength("steer_right")
	var throttle_target := Input.get_action_strength("throttle")
	var brake_target := Input.get_action_strength("brake")
	var joy := _joystick()
	if joy.has("steer"):
		steer_target = joy["steer"]
	if joy.has("throttle"):
		throttle_target = maxf(throttle_target, joy["throttle"])
	if joy.has("brake"):
		brake_target = maxf(brake_target, joy["brake"])

	if controls == "simple":
		var auto := _simple_controls(throttle_target, brake_target)
		throttle_target = auto["throttle"]
		brake_target = auto["brake"]

	# --- 램프 ---
	var rate := steer_rate if absf(steer_target) > absf(_steer) or signf(steer_target) != signf(_steer) else steer_return_rate
	if is_zero_approx(steer_target):
		rate = steer_return_rate
	_steer = move_toward(_steer, steer_target, rate * dt)
	_throttle = move_toward(_throttle, throttle_target, pedal_rate * dt)
	_brake = move_toward(_brake, brake_target, pedal_rate * dt)

	s.steer = _steer
	s.throttle = _throttle
	s.service_brake = _brake
	s.key_state = key_state
	s.direction = direction
	s.gear = gear
	s.parking_brake = parking_brake
	s.lift = clampf(Input.get_action_strength("lift_up") - Input.get_action_strength("lift_down") + cockpit_levers["lift"], -1, 1)
	s.tilt = clampf(Input.get_action_strength("tilt_back") - Input.get_action_strength("tilt_forward") + cockpit_levers["tilt"], -1, 1)
	s.side_shift = clampf(Input.get_action_strength("shift_left") - Input.get_action_strength("shift_right") + cockpit_levers["side_shift"], -1, 1)
	if controls == "simple":
		s.side_shift = 0.0
	if auto_level_tilt and vehicle != null:
		var cur_tilt: float = vehicle.get_state().tilt
		s.tilt = clampf(-cur_tilt * AUTO_LEVEL_GAIN, -1, 1) if absf(cur_tilt) > 0.01 else 0.0
	s.horn = Input.is_action_pressed("horn")
	s.headlamps = headlamps
	s.beacon = beacon
	s.seat_belt = seat_belt
	s.phone_dismiss = Input.is_action_just_pressed("phone_dismiss")
	if vehicle != null and "look_angles" in vehicle:
		s.look = vehicle.look_angles
	if debug_print:
		var d := s.diff(_last)
		d.erase("look")
		if not d.is_empty():
			print("[InputRouter] ", d)
	_last = s
	return s


## 쉬움 조작: W = 자동 시동·주차 해제·전진, S = 제동 후 정지하면 후진. 반환 {throttle, brake}.
func _simple_controls(w: float, sv: float) -> Dictionary:
	seat_belt = true
	var out := {"throttle": 0.0, "brake": 0.0}
	if vehicle == null:
		return {"throttle": w, "brake": sv}
	var st = vehicle.get_state()
	var speed: float = st.speed_kmh
	var wants := w > 0.05 or sv > 0.05
	if not st.engine_running:
		if wants:
			# 시동 조건(N + 주차 체결 + START)을 한 틱에 만족시킨다.
			direction = Contracts.DIR_NEUTRAL
			parking_brake = true
			key_state = Contracts.KEY_START
			_key_start_held = true  # 다음 틱 키를 ON으로 되돌림
		return out
	if key_state == Contracts.KEY_START and not Input.is_action_pressed("key_start"):
		key_state = Contracts.KEY_ON
	if wants:
		parking_brake = false
	if w > 0.05:
		if speed < -SIMPLE_MOVING_KMH:
			out["brake"] = w
		else:
			direction = Contracts.DIR_FORWARD
			out["throttle"] = w
	elif sv > 0.05:
		if speed > SIMPLE_MOVING_KMH:
			out["brake"] = sv
		else:
			direction = Contracts.DIR_REVERSE
			out["throttle"] = sv
	elif absf(speed) < 0.3:
		out["brake"] = 1.0  # 정지 유지(경사 미끄럼 방지)
	return out


func _joystick() -> Dictionary:
	var pads := Input.get_connected_joypads()
	if pads.is_empty():
		return {}
	var dev: int = pads[0]
	var out := {}
	var deadzone := CabSettings.joystick_deadzone
	var ax := Input.get_joy_axis(dev, JOY_STEER_AXIS)
	if absf(ax) > deadzone:
		out["steer"] = -ax  # 왼쪽(−1) → steer +1(왼쪽 선회)
	var t := Input.get_joy_axis(dev, JOY_THROTTLE_AXIS)
	if t > deadzone:
		out["throttle"] = t
	var b := Input.get_joy_axis(dev, JOY_BRAKE_AXIS)
	if b > deadzone:
		out["brake"] = b
	return out
