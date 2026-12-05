extends Node
## 적재 화물 이탈 판정(A7 에이전트 A).
## E04 · 경사로를 전진으로 내려가며 화물 쪽이 아래를 향할 때 팔레트가 포크 위에서 미끄러져 이탈한다.
## E03 · 다단 화물(stacked_load.gd)의 상단 박스가 급제동·급선회·마스트 흔들림으로 팔레트에서 떨어진다.
## 두 판정 모두 화물이 느끼는 겉보기 중력 f = g − a(차체 가속도)를 지지면 좌표로 나눠
## 접선 성분 ÷ (마찰계수 × 수직 성분) = 이탈 비율을 만든다. 비율이 WARN을 넘으면 사전 경고,
## 1을 HOLD 동안 넘으면 이탈을 확정한다. 낙하 사고 한 건에는 load_event "fell" 한 개만 보낸다.
## 컨트롤러가 매 물리 틱 load_model.update 다음에 update()를 부른다.

const P := preload("res://scripts/vehicle/vehicle_params.gd")

# --- E04 경사로 전진 하강 ---
## 포크 위 목재 팔레트의 유효 마찰계수(게임 조정값). 뒤로 기울이지 않은 채 전진 하강 중
## 강하게 제동하면 넘고, 마스트를 끝까지 뒤로 기울이면 넘지 않는다.
const E04_FORK_MU := 0.14
const E04_MIN_SLOPE_DEG := 3.0  # 진행 방향 노면 하강 경사
const E04_MIN_SPEED := 0.10  # m/s, 전진 이동
const E04_HOLD := 0.15  # s

# --- E03 다단 화물 상단 ---
const E03_STACK_MU := 0.30  # 골판지 상자끼리
## 포크 높이(m)당 마스트 흔들림에 의한 수평 가속 증폭.
const E03_SWAY_PER_M := 0.8
const E03_HOLD := 0.12  # s
const E03_SLIDE_SPEED := 1.2  # m/s, 이탈 순간 미끄러지는 방향으로 더하는 속도
## 이탈 직후 미끄러지는 동안의 마찰(정지 마찰을 넘은 상태). 착지 무렵 원래 재질로 돌린다.
const E03_SLIDE_FRICTION := 0.05
const E03_SLIDE_TIME := 1.2  # s

const WARN_RATIO := 0.7
const REARM_RATIO := 0.5

var vehicle: RigidBody3D
var load_model: Node

## 디버그·HUD용 마지막 비율.
var e04_ratio := 0.0
var e03_ratio := 0.0
var e04_active := false  # 이번 틱에 E04 조건(전진 하강 + 적재)이 성립했는지
var slope_deg := 0.0  # 진행 방향 노면 경사(+ = 내리막)

var _pallet: RigidBody3D = null
var _top: RigidBody3D = null
var _top_rel := Transform3D.IDENTITY
var _top_mass := 0.0
var _e04_timer := 0.0
var _e03_timer := 0.0
var _e04_warn := {}  # 이번 위험 구간의 사전 경고 {tick, ratio}
var _e03_warn := {}


func setup(body: RigidBody3D, loads: Node) -> void:
	vehicle = body
	load_model = loads
	if not load_model.load_changed.is_connected(_on_load_changed):
		load_model.load_changed.connect(_on_load_changed)


func reset() -> void:
	_unbind_top()
	_pallet = null
	_e04_timer = 0.0
	_e03_timer = 0.0
	_e04_warn = {}
	_e03_warn = {}
	e04_ratio = 0.0
	e03_ratio = 0.0
	e04_active = false


## 상단 박스가 아직 팔레트에 묶여 있는지.
func has_stack_top() -> bool:
	return _top != null and is_instance_valid(_top)


## accel_local: 저역통과된 차체 가속도(차량 로컬, ForkliftTipModel.accel_local). fork_height: 포크 상승량(m).
func update(dt: float, accel_local: Vector3, fork_height: float, grounded: int, ground_normal: Vector3) -> void:
	e04_active = false
	if not load_model.is_attached() or _pallet == null:
		e04_ratio = 0.0
		e03_ratio = 0.0
		return
	if has_stack_top():
		_top.global_transform = _pallet.global_transform * _top_rel
	var basis := vehicle.global_basis.orthonormalized()
	var force := Vector3(0, -P.GRAVITY, 0) - basis * accel_local  # 겉보기 중력(m/s²)
	_update_e04(dt, force, grounded, ground_normal)
	if not load_model.is_attached():
		return
	if has_stack_top():
		_update_e03(dt, basis, accel_local, fork_height)


# --- E04 ---

func _update_e04(dt: float, force: Vector3, grounded: int, ground_normal: Vector3) -> void:
	var fwd := vehicle.global_basis.z.normalized()
	slope_deg = 0.0
	if grounded >= 3:
		var along := (fwd - ground_normal * fwd.dot(ground_normal)).normalized()
		slope_deg = rad_to_deg(asin(clampf(-along.y, -1.0, 1.0)))
	var speed := vehicle.linear_velocity.dot(fwd)
	e04_active = slope_deg >= E04_MIN_SLOPE_DEG and speed > E04_MIN_SPEED
	if not e04_active:
		e04_ratio = 0.0
		_e04_timer = 0.0
		_e04_warn = {}
		return
	var mount: Node3D = load_model.fork_mount
	var fork_fwd := mount.global_basis.z.normalized()
	var fork_up := mount.global_basis.y.normalized()
	var tangential := force.dot(fork_fwd)  # + = 포크 끝 방향
	var normal := maxf(-force.dot(fork_up), 0.1)
	e04_ratio = tangential / (E04_FORK_MU * normal)
	if e04_ratio >= WARN_RATIO and _e04_warn.is_empty():
		_e04_warn = {"tick": SimClock.tick, "ratio": e04_ratio}
		_emit_warning("E04", load_model.load_id, e04_ratio, "ramp_forward_descent",
			{"slope_deg": slope_deg, "tilt": _tilt_deg()})
	elif e04_ratio < REARM_RATIO:
		_e04_warn = {}
	if e04_ratio >= 1.0:
		_e04_timer += dt
		if _e04_timer >= E04_HOLD:
			_drop_pallet_e04()
	else:
		_e04_timer = 0.0


func _drop_pallet_e04() -> void:
	var extra := {"event_id": "E04", "target_id": load_model.load_id, "slope_deg": slope_deg,
		"tilt_deg": _tilt_deg(), "speed_kmh": vehicle.linear_velocity.dot(vehicle.global_basis.z) * 3.6,
		"slip_ratio": e04_ratio, "warned": not _e04_warn.is_empty(),
		"warn_tick": int(_e04_warn.get("tick", -1))}
	if has_stack_top():
		extra["includes"] = [_top_id()]
	_e04_timer = 0.0
	_e04_warn = {}
	load_model.event_extra = extra
	load_model.drop_fell("ramp_forward_descent")


# --- E03 ---

func _update_e03(dt: float, basis: Basis, accel_local: Vector3, fork_height: float) -> void:
	var sway := 1.0 + E03_SWAY_PER_M * maxf(fork_height, 0.0)
	var a := Vector3(accel_local.x * sway, accel_local.y, accel_local.z * sway)
	var force := Vector3(0, -P.GRAVITY, 0) - basis * a
	var up := _pallet.global_basis.y.normalized()
	var normal := maxf(-force.dot(up), 0.1)
	var tangential := force + up * normal  # 지지면 위 접선 성분
	e03_ratio = tangential.length() / (E03_STACK_MU * normal)
	var top_id := _top_id()
	if e03_ratio >= WARN_RATIO and _e03_warn.is_empty():
		_e03_warn = {"tick": SimClock.tick, "ratio": e03_ratio}
		_emit_warning("E03", top_id, e03_ratio, _e03_cause(accel_local), {"fork_height": fork_height})
	elif e03_ratio < REARM_RATIO:
		_e03_warn = {}
	if e03_ratio >= 1.0:
		_e03_timer += dt
		if _e03_timer >= E03_HOLD:
			_drop_top(tangential.normalized(), _e03_cause(accel_local), fork_height)
	else:
		_e03_timer = 0.0


func _e03_cause(accel_local: Vector3) -> String:
	if absf(accel_local.x) > absf(accel_local.z):
		return "stack_top_sharp_turn"
	return "stack_top_hard_brake" if accel_local.z * signf(vehicle.linear_velocity.dot(vehicle.global_basis.z)) < 0.0 \
		else "stack_top_hard_accel"


func _drop_top(direction: Vector3, cause: String, fork_height: float) -> void:
	var top := _top
	var top_id := _top_id()
	var pos := top.global_position
	var payload := {"kind": "fell", "load_id": top_id, "target_id": top_id, "zone_id": "",
		"mass_kg": _top_mass, "pos": [pos.x, pos.y, pos.z], "cause": cause, "event_id": "E03",
		"partial": true, "parent_load_id": load_model.load_id, "fork_height": fork_height,
		"slip_ratio": e03_ratio, "speed_kmh": vehicle.linear_velocity.dot(vehicle.global_basis.z) * 3.6,
		"warned": not _e03_warn.is_empty(), "warn_tick": int(_e03_warn.get("tick", -1))}
	var velocity := vehicle.linear_velocity + direction * E03_SLIDE_SPEED
	_unbind_top(velocity)
	var material := top.physics_material_override
	var sliding := PhysicsMaterial.new()
	sliding.friction = E03_SLIDE_FRICTION
	top.physics_material_override = sliding
	get_tree().create_timer(E03_SLIDE_TIME, true, true).timeout.connect(func() -> void:
		if is_instance_valid(top):
			top.physics_material_override = material)
	_e03_timer = 0.0
	_e03_warn = {}
	# 차량 하중에서 상단 박스 질량을 뺀다.
	load_model.load_mass = maxf(load_model.load_mass - _top_mass, 0.0)
	load_model._apply_mass()
	vehicle.wheels.compute_static_targets(vehicle.mass, vehicle.center_of_mass)
	_pallet.set_meta("mass_kg", float(_pallet.get_meta("mass_kg", _pallet.mass)) - _top_mass)
	_pallet.set_meta("stack_top_mass", 0.0)
	_pallet.remove_meta("stack_top_body")
	_top_mass = 0.0
	top.set_meta("fell_cause", cause)
	EventBus.emit_event(&"load_event", payload)


# --- 상단 박스 결속 ---

func _on_load_changed(attached: bool) -> void:
	if attached:
		_pallet = load_model.attached
		_e04_timer = 0.0
		_e03_timer = 0.0
		_bind_top()
	else:
		_unbind_top(_pallet.linear_velocity if _pallet and is_instance_valid(_pallet) else Vector3.ZERO)
		_pallet = null


func _bind_top() -> void:
	_top = null
	_top_mass = 0.0
	if _pallet == null or not _pallet.has_meta("stack_top_body"):
		return
	var top := _pallet.get_meta("stack_top_body") as RigidBody3D
	var top_mass := float(_pallet.get_meta("stack_top_mass", 0.0))
	if top == null or not is_instance_valid(top) or not top.is_inside_tree():
		_shed_phantom(top_mass)
		return
	# 상단 박스가 아직 다단 위에 놓여 있어야 함께 들어 올린다.
	var local := _pallet.global_transform.affine_inverse() * top.global_position
	var seat_y := float(_pallet.get_meta("stack_top_seat_y", 1.05))
	if absf(local.x) > 0.35 or absf(local.z) > 0.35 or absf(local.y - seat_y) > 0.12:
		_pallet.remove_meta("stack_top_body")
		_shed_phantom(top_mass)
		return
	_top = top
	_top_mass = top_mass
	_top_rel = _pallet.global_transform.affine_inverse() * top.global_transform
	top.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	top.freeze = true
	for other: CollisionObject3D in _exceptions():
		top.add_collision_exception_with(other)


## 상단 박스가 이미 내려진 팔레트: 팔레트 메타에 포함된 질량을 뺀다.
func _shed_phantom(top_mass: float) -> void:
	if top_mass <= 0.0:
		return
	_pallet.set_meta("mass_kg", float(_pallet.get_meta("mass_kg", _pallet.mass)) - top_mass)
	_pallet.set_meta("stack_top_mass", 0.0)
	load_model.load_mass = maxf(load_model.load_mass - top_mass, 0.0)
	load_model._apply_mass()


func _unbind_top(velocity := Vector3.ZERO) -> void:
	if not has_stack_top():
		_top = null
		return
	var top := _top
	_top = null
	top.freeze = false
	for other: CollisionObject3D in _exceptions():
		top.remove_collision_exception_with(other)
	top.linear_velocity = velocity


func _exceptions() -> Array:
	var out := [vehicle]
	if load_model.fork_body:
		out.append(load_model.fork_body)
	if _pallet and is_instance_valid(_pallet):
		out.append(_pallet)
	return out


func _top_id() -> String:
	if not has_stack_top():
		return ""
	return str(_top.get_meta("cargo_id", _top.name))


func _tilt_deg() -> float:
	return vehicle.hydraulics.tilt * P.MAX_TILT_DEG


func _emit_warning(event_id: String, load_id: String, ratio: float, cause: String, extra: Dictionary) -> void:
	var pos := vehicle.global_position
	var payload := {"kind": "slip_warning", "event_id": event_id, "load_id": load_id, "target_id": load_id,
		"zone_id": "", "cause": cause, "slip_ratio": ratio, "pos": [pos.x, pos.y, pos.z]}
	payload.merge(extra)
	EventBus.emit_event(&"load_event", payload)
