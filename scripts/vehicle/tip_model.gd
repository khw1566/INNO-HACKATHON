class_name ForkliftTipModel
extends Node
## 전도 위험(A2-30). 3점 지지(앞바퀴 좌·우 접지점 + 후륜 액슬 중앙 피벗) 안정 삼각형.
## 합성 무게중심(차체 + 하중)을 유효 중력 g_eff = g − a 방향으로 지면에 투영하고, 삼각형 변까지의
## 최소 거리 d로 tip_risk = (1 − d / d_ref) / tip_threshold_scale 를 만든다(0..1.5, 경고·판정 표시용).
## 실제 전도는 화물을 싣고(TIP_MIN_LOAD_KG 이상) 포크를 TIP_MIN_FORK_M 이상 든 상태에서, 합성 무게중심의
## 투영점이 삼각형 밖(d ≤ 0)으로 나갈 때만 일어난다(is_beyond_edge). 빈 차나 포크를 내린 운반은 전도하지 않는다.

const P := preload("res://scripts/vehicle/vehicle_params.gd")

const TRI := [Vector2(P.FRONT_HALF_TRACK, 0.0), Vector2(-P.FRONT_HALF_TRACK, 0.0), Vector2(0.0, -P.WHEELBASE)]

var tip_risk := 0.0
var margin := 0.0  # d(m)
var d_ref := 1.0
var threshold_scale := 1.0
var tip_enabled := false  # 지금 자세에서 실제 전도가 가능한가(하중 + 포크 높이)
var critical_edge := -1  # 0 = 앞액슬, 1 = 오른쪽(-X) 변, 2 = 왼쪽(+X) 변
var combined_com := P.CENTER_OF_MASS
var accel_local := Vector3.ZERO  # 저역통과된 차체 가속도(로컬)
var _prev_velocity := Vector3.ZERO
var _has_prev := false


func _ready() -> void:
	d_ref = static_margin()


## 정지·무부하 상태의 여유 거리(m).
static func static_margin() -> float:
	var r := margin_for(P.CENTER_OF_MASS, Vector3(0, -P.GRAVITY, 0))
	return maxf(r["d"], 0.01)


## 무게중심 com(로컬)과 유효 중력 g(로컬)로 {d, edge, p} 계산. 순수 함수.
static func margin_for(com: Vector3, g: Vector3) -> Dictionary:
	var gy := g.y
	if gy > -0.5:
		gy = -0.5  # 거의 수평/역전된 중력: 극단값 방지
	var t := com.y / -gy
	var p := Vector2(com.x + g.x * t, com.z + g.z * t)
	var best := INF
	var edge := -1
	for i in 3:
		var a: Vector2 = TRI[i]
		var b: Vector2 = TRI[(i + 1) % 3]
		var e := (b - a).normalized()
		# 삼각형이 반시계(로컬 X–Z 평면에서 A→B→C)이므로 안쪽은 cross >= 0 쪽.
		var dist := e.cross(p - a)
		if dist < best:
			best = dist
			edge = i
	return {"d": best, "edge": edge, "p": p}


func reset() -> void:
	tip_risk = 0.0
	tip_enabled = false
	critical_edge = -1
	accel_local = Vector3.ZERO
	_has_prev = false


## body: 차체. load_mass·load_com(로컬): 부착된 하중. fork_height: 포크 상승량(m).
func update(body: RigidBody3D, dt: float, load_mass: float, load_com: Vector3, fork_height: float) -> void:
	var v := body.linear_velocity
	var a_world := Vector3.ZERO
	if _has_prev and dt > 0.0:
		a_world = (v - _prev_velocity) / dt
	_prev_velocity = v
	_has_prev = true
	var basis_inv := body.global_transform.basis.orthonormalized().inverse()
	var a_local := basis_inv * a_world
	# 전도 모멘트는 타이어가 지면에 전달하는 수평력에서 생긴다. 서스펜션 튐(수직 가속)은 버리고,
	# 접지력 한계를 넘는 수평 가속(벽·화물 충돌 순간의 속도 튐)은 한계값으로 자른다.
	a_local.y = 0.0
	a_local = a_local.limit_length(P.TIP_ACCEL_MAX_G * P.GRAVITY)
	var k := clampf(dt / (P.TIP_ACCEL_TAU + dt), 0.0, 1.0)
	accel_local = accel_local.lerp(a_local, k)
	var g_local := basis_inv * Vector3(0, -P.GRAVITY, 0)
	var com := P.CENTER_OF_MASS
	com.y += P.TIP_MAST_COM_RISE * clampf(fork_height / (2.0 * P.LIFT_STAGE_TRAVEL), 0.0, 1.0)
	if load_mass > 0.0:
		com = (com * P.MASS + load_com * load_mass) / (P.MASS + load_mass)
	combined_com = com
	var sway := 1.0 + P.MAST_SWAY_K * maxf(fork_height, 0.0) * load_mass / 1000.0
	var a_eff := Vector3(accel_local.x * sway, 0.0, accel_local.z)
	var r := margin_for(com, g_local - a_eff)
	margin = r["d"]
	critical_edge = r["edge"]
	tip_risk = clampf((1.0 - margin / d_ref) / maxf(threshold_scale, 0.1), 0.0, 1.5)
	tip_enabled = load_mass >= P.TIP_MIN_LOAD_KG and fork_height >= P.TIP_MIN_FORK_M
	if not tip_enabled:
		tip_risk = minf(tip_risk * P.TIP_IDLE_RISK_SCALE, P.TIP_WARN * 0.95)


## 합성 무게중심의 투영점이 안정 삼각형 변에 닿았거나 넘었는가.
func is_beyond_edge() -> bool:
	return tip_enabled and margin <= 0.0
