extends Node
## 물리에 관여하지 않는 차체·마스트·운반 화물의 동적 연출.
## - 차체 쏠림: 제동 시 앞쪽 숙임, 선회 시 바깥쪽 기울어짐(시각 리그 루트 회전).
## - 마스트 출렁임: 하중이 무겁고 포크가 높을수록 크게, 감쇠가 작아 멈춘 뒤에도 몇 번 흔들린다.
## - 운반 화물 지연: 제동·선회·노면 충격에 팔레트 화물이 포크 위에서 살짝 밀리고 기우뚱한다.
## 스프링 상태는 물리 틱(step)에서 고정 dt로 적분하고, 렌더 프레임(apply)에서 자세만 입힌다.
## 물리 틱 시작 전 restore()로 원래 자세로 되돌려 포크 충돌체·ForkTip·화물 위치 계산에는 섞이지 않는다.

const P := preload("res://scripts/vehicle/vehicle_params.gd")

const ACCEL_TAU := 0.06  # s, 가속도 저역통과
const ACCEL_MAX := 9.0  # m/s², 충돌 순간 튐 제한
## 차체 쏠림(rad per m/s²)·고유진동수(Hz)·감쇠비
const BODY_PITCH_GAIN := deg_to_rad(0.22)
const BODY_ROLL_GAIN := deg_to_rad(0.30)
const BODY_HZ := 2.2
const BODY_ZETA := 0.45
const BODY_MAX := deg_to_rad(3.0)
## 마스트: 기본 강성 + (하중 t × 포크 높이 m)에 비례해 이득이 커지고 진동수가 낮아진다.
const MAST_GAIN_BASE := deg_to_rad(0.06)
const MAST_GAIN_LOADED := deg_to_rad(0.30)  # per (t·m)
const MAST_HZ_EMPTY := 3.2
const MAST_HZ_LOADED := 1.3
const MAST_ZETA := 0.09
const MAST_MAX := deg_to_rad(2.5)
const MAST_SPIN_KICK := 0.06  # 차체 각가속도(rad/s²) → 마스트 각속도 입력
## 운반 화물: 포크 위 미끄럼(m per m/s²)과 그에 따른 기울기(rad per m)
const LOAD_SLIDE_GAIN := 0.004
const LOAD_HZ := 3.4
const LOAD_ZETA := 0.28
const LOAD_SLIDE_MAX := 0.035
const LOAD_ROCK_PER_M := deg_to_rad(55.0)
const LOAD_BOUNCE_GAIN := 0.0012
const TOP_SCALE := 1.8  # 다단 상단 상자는 더 크게 흔들린다

var vehicle: RigidBody3D
var visual: Node3D
var enabled := true

var _visual_base := Transform3D.IDENTITY
var _pivot := Vector3(0.0, 0.0, -0.3)
var _accel := Vector3.ZERO
var _prev_v := Vector3.ZERO
var _prev_w := Vector3.ZERO
var _has_prev := false
## 스프링 상태: [값, 속도]
var _body_pitch := Vector2.ZERO
var _body_roll := Vector2.ZERO
var _mast_pitch := Vector2.ZERO
var _mast_roll := Vector2.ZERO
var _load_x := Vector2.ZERO
var _load_z := Vector2.ZERO
var _load_y := Vector2.ZERO
var _applied := false
var _posed_loads: Array[Node3D] = []  # 자세를 입힌 화물 Visual 노드


func setup(body: RigidBody3D, rig: Node3D) -> void:
	vehicle = body
	visual = rig
	_visual_base = rig.transform
	var mast := rig.get_node_or_null("OuterMast") as Node3D
	if mast:
		# 쏠림 회전축: 앞바퀴 축과 뒷바퀴 축 사이 노면(차체 로컬).
		_pivot = Vector3(0.0, 0.0, -P.WHEELBASE * 0.5 + 0.35)


func reset() -> void:
	restore()
	_has_prev = false
	_accel = Vector3.ZERO
	for s in ["_body_pitch", "_body_roll", "_mast_pitch", "_mast_roll", "_load_x", "_load_z", "_load_y"]:
		set(s, Vector2.ZERO)


## 물리 틱 시작: 연출 자세를 걷어 낸다(포크 충돌체·마스트 센서·화물 위치는 원래 자세로 계산).
func restore() -> void:
	if not _applied or visual == null:
		return
	_applied = false
	visual.transform = _visual_base
	for n in _posed_loads:
		if is_instance_valid(n):
			n.transform = Transform3D.IDENTITY
	_posed_loads.clear()


## 물리 틱 끝: 스프링 적분. load_mass(kg)·fork_height(m)는 이번 틱 값.
func step(dt: float, load_mass: float, fork_height: float, tipped: bool) -> void:
	if vehicle == null or dt <= 0.0:
		return
	var inv := vehicle.global_basis.orthonormalized().inverse()
	var v := vehicle.linear_velocity
	var w := inv * vehicle.angular_velocity
	var a := Vector3.ZERO
	var alpha := Vector3.ZERO
	if _has_prev:
		a = inv * ((v - _prev_v) / dt)
		alpha = (w - _prev_w) / dt
	_prev_v = v
	_prev_w = w
	_has_prev = true
	a = a.limit_length(ACCEL_MAX)
	_accel = _accel.lerp(a, clampf(dt / (ACCEL_TAU + dt), 0.0, 1.0))
	var ax := _accel.x
	var az := _accel.z
	# 차체: 제동(az<0) → 앞 숙임(+X 회전), 왼쪽 원심(ax>0) → 오른쪽(-X쪽)으로 기울어짐(+Z 회전).
	var body_scale := 1.0 + 0.4 * clampf(load_mass / P.RATED_LOAD, 0.0, 1.0)
	var pitch_target := 0.0 if tipped else clampf(-az * BODY_PITCH_GAIN * body_scale, -BODY_MAX, BODY_MAX)
	var roll_target := 0.0 if tipped else clampf(ax * BODY_ROLL_GAIN * body_scale, -BODY_MAX, BODY_MAX)
	_body_pitch = _spring(_body_pitch, pitch_target, BODY_HZ, BODY_ZETA, dt)
	_body_roll = _spring(_body_roll, roll_target, BODY_HZ, BODY_ZETA, dt)
	# 마스트: 관성으로 꼭대기가 제동 방향(앞)·원심 방향(바깥)으로 쏠린다.
	var lever := clampf(load_mass / 1000.0, 0.0, 2.0) * clampf(fork_height, 0.0, 3.0)
	var k := clampf(lever / 1.5, 0.0, 1.0)
	var gain := MAST_GAIN_BASE + MAST_GAIN_LOADED * lever
	var hz := lerpf(MAST_HZ_EMPTY, MAST_HZ_LOADED, k)
	_mast_pitch.y += -alpha.x * MAST_SPIN_KICK * dt * (0.3 + k)
	_mast_roll.y += -alpha.z * MAST_SPIN_KICK * dt * (0.3 + k)
	_mast_pitch = _spring(_mast_pitch, clampf(-az * gain, -MAST_MAX, MAST_MAX), hz, MAST_ZETA, dt)
	_mast_roll = _spring(_mast_roll, clampf(ax * gain, -MAST_MAX, MAST_MAX), hz, MAST_ZETA, dt)
	_mast_pitch.x = clampf(_mast_pitch.x, -MAST_MAX, MAST_MAX)
	_mast_roll.x = clampf(_mast_roll.x, -MAST_MAX, MAST_MAX)
	# 운반 화물: 제동 → 앞으로(+Z), 왼쪽 원심 → 오른쪽(-X)으로 밀린다. 수직 가속엔 살짝 튄다.
	if load_mass > 0.0 and not tipped:
		_load_z = _spring(_load_z, clampf(-az * LOAD_SLIDE_GAIN, -LOAD_SLIDE_MAX, LOAD_SLIDE_MAX), LOAD_HZ, LOAD_ZETA, dt)
		_load_x = _spring(_load_x, clampf(-ax * LOAD_SLIDE_GAIN, -LOAD_SLIDE_MAX, LOAD_SLIDE_MAX), LOAD_HZ, LOAD_ZETA, dt)
		_load_y = _spring(_load_y, clampf(-_accel.y * LOAD_BOUNCE_GAIN, -0.01, 0.01), LOAD_HZ * 1.6, LOAD_ZETA, dt)
	else:
		_load_x = Vector2.ZERO
		_load_z = Vector2.ZERO
		_load_y = Vector2.ZERO


## 렌더 프레임: 현재 스프링 값을 시각 리그와 운반 화물 외형에 입힌다.
## loads: [[RigidBody3D, 포크 마운트 기준 상대 변환(Transform3D), 흔들림 배율], ...]
func apply(fork_mount: Node3D, loads: Array) -> void:
	if not enabled or visual == null:
		return
	restore()
	_applied = true
	var lean := Basis(Vector3.RIGHT, _body_pitch.x) * Basis(Vector3.BACK, _body_roll.x)
	var around := Transform3D(Basis.IDENTITY, _pivot) * Transform3D(lean, Vector3.ZERO) * Transform3D(Basis.IDENTITY, -_pivot)
	visual.transform = around * _visual_base
	if visual.has_method("pose_sway"):
		visual.pose_sway(_mast_pitch.x, _mast_roll.x)
	if fork_mount == null:
		return
	for entry in loads:
		var body := entry[0] as RigidBody3D
		if body == null or not is_instance_valid(body):
			continue
		var vis := body.get_node_or_null("Visual") as Node3D
		if vis == null:
			continue
		var s: float = entry[2]
		var slide := Vector3(_load_x.x, _load_y.x, _load_z.x) * s
		# 앞으로 밀리면 앞쪽이 내려가고(+X 회전), 옆으로 밀리면 그쪽으로 기운다.
		var rock := Basis(Vector3.RIGHT, slide.z * LOAD_ROCK_PER_M) * Basis(Vector3.BACK, -slide.x * LOAD_ROCK_PER_M)
		var mount_basis := fork_mount.global_basis.orthonormalized()
		var target: Transform3D = fork_mount.global_transform * (entry[1] as Transform3D)
		target.origin += mount_basis * slide
		target.basis = mount_basis * rock * mount_basis.inverse() * target.basis
		vis.transform = body.global_transform.affine_inverse() * target
		_posed_loads.append(vis)


## 질량-스프링-감쇠기(고정 dt, 반암시적 오일러). s = [값, 속도]
static func _spring(s: Vector2, target: float, hz: float, zeta: float, dt: float) -> Vector2:
	var w := TAU * hz
	var acc := w * w * (target - s.x) - 2.0 * zeta * w * s.y
	var vel := s.y + acc * dt
	return Vector2(s.x + vel * dt, vel)
