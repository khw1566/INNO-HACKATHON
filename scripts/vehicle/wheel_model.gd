class_name ForkliftWheelModel
extends Node3D
## 레이캐스트 바퀴 4개(A2-12~14). 서스펜션(스프링·감쇠), 전륜 구동, 4륜 제동·주차, 후륜 조향,
## 횡력(미끄럼 속도 × 횡강성, μ·수직력 한계)을 계산해 차체 RigidBody3D 접지점에 힘으로 준다.
## 자식 Marker3D FL·FR·RL·RR이 허브 위치. 없으면 VehicleParams.WHEEL_HUBS로 만든다.

const P := preload("res://scripts/vehicle/vehicle_params.gd")
const BRAKE_GRIP := 25000.0  # N per m/s, 서비스 브레이크 정지 강성
const ENGINE_BRAKE_GRIP := 6000.0
const ROLL_GRIP := 4000.0
## 주차 브레이크 정지 유지(A7 E05): 속도 비례 마찰만으로는 경사에서 천천히 밀리므로, 체결 위치를
## 기준으로 접지면 방향 변위에 스프링 힘을 더한다(마찰 한계 안). 변위가 HOLD_SLIP을 넘으면 기준을 옮긴다.
const PARK_HOLD_K := 200000.0  # N/m
const PARK_HOLD_SLIP := 0.15  # m

var ray_mask := Contracts.LAYER_WORLD | Contracts.LAYER_DRIVE
var exclude: Array[RID] = []

## 바퀴별 결과(디버그·전도 모델·HUD).
var contacts := {}  # name -> {grounded, point, normal, load, compression}
var grounded_count := 0
var front_speed := 0.0  # 전륜 평균 종방향 속도(m/s)
var ground_normal := Vector3.UP
var _h0 := {}  # 바퀴별 현재 적재 상태의 스프링 기준 높이
var _park_anchor := Vector3.ZERO
var _park_holding := false


func _ready() -> void:
	for n: String in P.WHEEL_NAMES:
		if not has_node(n):
			var m := Marker3D.new()
			m.name = n
			m.position = P.WHEEL_HUBS[n]
			add_child(m)
	compute_static_targets(P.MASS, P.CENTER_OF_MASS)


## 정지 평형에서 루트가 지면 + RIDE_OFFSET에 오도록 바퀴별 스프링 기준 높이를 정한다.
func compute_static_targets(mass: float, com: Vector3) -> void:
	var weight := mass * P.GRAVITY
	# 뒤액슬 기준 모멘트: 전륜 하중 비율 = (L + com.z) / L
	var front_share := clampf((P.WHEELBASE + com.z) / P.WHEELBASE, 0.0, 1.0)
	for n: String in P.WHEEL_NAMES:
		var front := n.begins_with("F")
		var w := weight * (front_share if front else 1.0 - front_share) * 0.5
		var r := P.FRONT_RADIUS if front else P.REAR_RADIUS
		_h0[n] = r + P.RIDE_OFFSET + w / P.SPRING_K


func hub_local(n: String) -> Vector3:
	return (get_node(n) as Node3D).position


## 후륜 애커만 조향각(외부 리그 pose_wheels와 같은 공식). steer +1 = 왼쪽 선회.
static func rear_yaw(steer: float, side_sign: float) -> float:
	var command := clampf(steer, -1, 1)
	var center := deg_to_rad(P.MAX_STEER_DEG) * absf(command)
	if center <= 0.0001:
		return 0.0
	var radius := P.WHEELBASE / tan(center)
	return -signf(command) * atan2(P.WHEELBASE, radius - side_sign * signf(command) * P.REAR_HALF_TRACK)


## drive_force: 전륜 합계 구동력(N, 부호 = 차량 +Z 기준). brake: 0..1. parking: 주차 브레이크.
## engine_brake: 액셀 오프 엔진 브레이크 적용 여부.
func apply_forces(body: RigidBody3D, drive_force: float, brake: float, parking: bool, engine_brake: bool,
		steer: float, grip_scale := 1.0) -> void:
	var space := body.get_world_3d().direct_space_state
	var state := PhysicsServer3D.body_get_direct_state(body.get_rid())
	var xf := body.global_transform
	var up := xf.basis.y.normalized()
	grounded_count = 0
	front_speed = 0.0
	var front_n := 0
	var normal_sum := Vector3.ZERO
	var ex: Array[RID] = [body.get_rid()]
	ex.append_array(exclude)
	for n: String in P.WHEEL_NAMES:
		var front: bool = n.begins_with("F")
		var hub := xf * hub_local(n)
		var h0: float = _h0[n]
		var from := hub + up * P.RAY_LIFT
		var to := hub - up * (h0 + 0.12)
		var q := PhysicsRayQueryParameters3D.create(from, to, ray_mask, ex)
		var hit := space.intersect_ray(q)
		var c := {"grounded": false, "load": 0.0, "compression": 0.0}
		if hit.is_empty():
			contacts[n] = c
			continue
		var point: Vector3 = hit["position"]
		var normal: Vector3 = hit["normal"]
		var d := (point - from).dot(-up) - P.RAY_LIFT  # 허브에서 지면까지
		if d >= h0:
			contacts[n] = c
			continue
		var rel := point - body.global_position
		var v: Vector3 = state.get_velocity_at_local_position(rel) if state else body.linear_velocity
		var spring := P.SPRING_K * (h0 - d) - P.SPRING_C * v.dot(up)
		spring = maxf(spring, 0.0)
		# 타이어 좌표계
		var yaw := 0.0
		if not front:
			yaw = rear_yaw(steer, 1.0 if n.ends_with("L") else -1.0)
		var fwd := (xf.basis * Basis(Vector3.UP, yaw)) * Vector3.FORWARD * -1.0  # 로컬 +Z
		fwd = (fwd - normal * fwd.dot(normal)).normalized()
		var lat := normal.cross(fwd).normalized()
		var v_long := v.dot(fwd)
		var v_lat := v.dot(lat)
		var limit := P.TIRE_MU * spring * grip_scale
		var f_lat := clampf(-v_lat * P.LATERAL_STIFFNESS, -limit, limit)
		var f_long := 0.0
		if front:
			f_long += drive_force * 0.5
			front_speed += v_long
			front_n += 1
			if engine_brake:
				f_long += clampf(-v_long * ENGINE_BRAKE_GRIP, -P.ENGINE_BRAKE_FORCE * 0.5, P.ENGINE_BRAKE_FORCE * 0.5)
		if brake > 0.0:
			var bmax := brake * P.BRAKE_FORCE_MAX * 0.25
			f_long += clampf(-v_long * BRAKE_GRIP, -bmax, bmax)
		if parking:
			f_long += clampf(-v_long * P.PARKING_GRIP, -limit, limit)
		var roll := P.ROLLING_RESIST * spring
		f_long += clampf(-v_long * ROLL_GRIP, -roll, roll)
		# 마찰원
		var total := sqrt(f_long * f_long + f_lat * f_lat)
		if total > limit and total > 0.0:
			var k := limit / total
			f_long *= k
			f_lat *= k
		var force := up * spring + fwd * f_long + lat * f_lat
		body.apply_force(force, rel)
		grounded_count += 1
		normal_sum += normal
		contacts[n] = {"grounded": true, "point": point, "normal": normal, "load": spring,
			"compression": h0 - d, "v_long": v_long, "v_lat": v_lat}
	if front_n > 0:
		front_speed /= front_n
	ground_normal = normal_sum.normalized() if grounded_count > 0 else Vector3.UP
	_park_hold(body, parking, grip_scale)


func _park_hold(body: RigidBody3D, parking: bool, grip_scale: float) -> void:
	if not parking or grounded_count < 3:
		_park_holding = false
		return
	var load := 0.0
	for n: String in contacts:
		load += float(contacts[n].get("load", 0.0))
	var offset := body.global_position - _park_anchor
	offset -= ground_normal * offset.dot(ground_normal)
	if not _park_holding or offset.length() > PARK_HOLD_SLIP:
		_park_anchor = body.global_position
		_park_holding = true
		return
	var force := (-offset * PARK_HOLD_K).limit_length(P.TIRE_MU * load * grip_scale)
	body.apply_central_force(force)
