extends RigidBody3D
## A5 검사 전용 대역 차량(A2 컨트롤러가 main.tscn에 들어오기 전용). A2 계약 API만 흉내 낸다:
## last_input, get_state(), set_input_override(i), set_frozen(b). 운동은 얼린(kinematic) 차체에 단순 자전거 모델.
## 포크 높이는 Visual(ForkliftRig)의 ForkTip 마커에서 읽는다. 자동 입력은 SimClock 틱으로만 결정(결정적).

const WHEELBASE := 1.55
const MAX_STEER_DEG := 41.0
const ACCEL := 1.6  # m/s²
const BRAKE := 4.0
const DRAG := 0.25
const MAX_SPEED := 4.2  # m/s (약 15 km/h)
const LIFT_RATE := 0.25  # 비율/초
const TILT_RATE := 0.5

var last_input := Contracts.InputState.new()
var auto_drive := true
var lift := 0.0
var tilt := 0.0
var speed := 0.0
var steer_angle := 0.0
var wheel_travel := 0.0
var frozen := false
var _override: Contracts.InputState
var _visual: Node
var _tip: Node3D
var _lat := 0.0


func _ready() -> void:
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = true
	_visual = get_node_or_null("Visual")
	_tip = _visual.call("socket", "", "ForkTip") if _visual else null


func set_input_override(i: Contracts.InputState) -> void:
	_override = i
	auto_drive = false


func set_frozen(b: bool) -> void:
	frozen = b


static func auto_input(tick: int) -> Contracts.InputState:
	var s := Contracts.InputState.new()
	s.key_state = Contracts.KEY_START if tick < 10 else Contracts.KEY_ON
	s.seat_belt = true
	s.direction = Contracts.DIR_FORWARD if tick >= 30 else Contracts.DIR_NEUTRAL
	s.parking_brake = tick < 30
	s.throttle = 0.55 if tick >= 60 and (tick / 600) % 5 != 4 else 0.0
	s.service_brake = 0.6 if (tick / 600) % 5 == 4 else 0.0
	s.steer = [0.0, 0.45, 0.0, -0.3, 0.6][(tick / 360) % 5]
	s.lift = 1.0 if (tick % 1800) >= 300 and (tick % 1800) < 700 else (-1.0 if (tick % 1800) >= 1100 and (tick % 1800) < 1500 else 0.0)
	s.tilt = 0.5 if (tick % 900) < 120 else 0.0
	s.headlamps = (tick / 1200) % 2 == 1
	s.horn = (tick % 1000) < 20
	return s


func _physics_process(delta: float) -> void:
	if frozen:
		return
	var clock := get_node("/root/SimClock")
	var tick: int = clock.tick
	var i: Contracts.InputState = auto_input(tick) if auto_drive else (_override if _override else Contracts.InputState.new())
	last_input = i.duplicate_state()
	var dir := float(i.direction)
	var drive := i.throttle * ACCEL * dir if not i.parking_brake else 0.0
	var v := speed + drive * delta
	var stop := (i.service_brake * BRAKE + DRAG) * delta
	v = move_toward(v, 0.0, stop) if absf(v) > 0.0 else v
	speed = clampf(v, -MAX_SPEED * 0.5, MAX_SPEED)
	steer_angle = deg_to_rad(MAX_STEER_DEG) * clampf(i.steer, -1, 1)
	var yaw_rate := speed * tan(steer_angle) / WHEELBASE
	_lat = speed * yaw_rate
	var t := global_transform
	t.basis = Basis(Vector3.UP, yaw_rate * delta) * t.basis
	t.origin += t.basis.z * speed * delta
	global_transform = t.orthonormalized()
	wheel_travel += speed * delta
	lift = clampf(lift + i.lift * LIFT_RATE * delta, 0.0, 1.0)
	tilt = clampf(tilt + (i.tilt * TILT_RATE - tilt * 0.3) * delta, -1.0, 1.0)
	if _visual:
		_visual.call("pose_mechanisms", lift, tilt, 0.0)
		_visual.call("pose_wheels", i.steer, wheel_travel)
		_visual.call("pose_lights", i.headlamps, i.service_brake, i.beacon, float(tick) / 60.0)


func get_state() -> Contracts.VehicleState:
	var s := Contracts.VehicleState.new()
	s.tick = get_node("/root/SimClock").tick
	s.transform = global_transform
	s.linear_velocity = global_transform.basis.z * speed
	s.angular_velocity = Vector3(0, speed * tan(steer_angle) / WHEELBASE, 0)
	s.speed_kmh = speed * 3.6
	s.steer_angle = steer_angle
	s.wheel_travel = wheel_travel
	s.lift = lift
	s.tilt = tilt
	s.fork_tip_height = _tip.global_position.y if _tip else 0.0
	s.tip_risk = clampf(absf(_lat) / 6.0 + lift * 0.2, 0.0, 1.0)
	s.lateral_accel = _lat
	s.engine_running = last_input.key_state != Contracts.KEY_OFF
	s.key_state = last_input.key_state
	s.direction = last_input.direction
	s.parking_brake = last_input.parking_brake
	s.seated = true
	s.seat_belt = last_input.seat_belt
	s.headlamps = last_input.headlamps
	s.beacon = last_input.beacon
	s.horn = last_input.horn
	s.brake_light = last_input.service_brake > 0.05
	return s
