extends RefCounted
## 마스트 최상단 위치(A7 공통 제공: E01 마스트 상단 충돌, E06 고압선 접근).
## 리그의 InnerMast 상단 좌·우 모서리를 InnerMast 로컬로 한 번 계산해 두고, 매 호출 현재 리그 자세
## (차체 자세 + 틸트 + 리프트)로 변환한다. 실시간 주행과 스냅샷 재생(apply_snapshot) 모두 리그 노드를
## 같은 방식으로 움직이므로 같은 값을 준다.

const Markers := preload("res://scripts/vehicle/vehicle_markers.gd")
## 실제 리그 Col_Mast 상자(forklift_controller._build_fork_body와 같은 값).
const COL_MAST_SIZE := Vector3(0.714, 1.89, 0.135)
## Col_Mast가 없는 플레이스홀더: OuterMast 원점 위 1.0 m 중심, 높이 1.90 m.
const FALLBACK_CENTER := Vector3(0, 1.0, 0)
const FALLBACK_SIZE := Vector3(0.72, 1.90, 0.12)

var _inner: Node3D
var _corners_local := PackedVector3Array()  # InnerMast 로컬 좌·우 상단 모서리


func setup(visual: Node3D) -> void:
	var outer := Markers.find(visual, "OuterMast")
	_inner = Markers.find(visual, "InnerMast")
	if outer == null:
		return
	if _inner == null:
		_inner = outer
	var col := Markers.find(outer, "Col_Mast")
	var center := FALLBACK_CENTER
	var size := FALLBACK_SIZE
	var col_xf := Transform3D.IDENTITY
	if col:
		col_xf = outer.global_transform.affine_inverse() * col.global_transform
		center = Vector3.ZERO
		size = COL_MAST_SIZE
	# OuterMast 로컬 상단 모서리 → 리프트 0 기준 InnerMast 로컬(현재 단 이동량만큼 내린다).
	var to_inner := _inner.global_transform.affine_inverse() * outer.global_transform
	var travel := _inner.position.y if _inner != outer else 0.0
	_corners_local.clear()
	for side in [1.0, -1.0]:
		var p_outer := col_xf * (center + Vector3(side * size.x * 0.5, size.y * 0.5, 0.0))
		_corners_local.append(to_inner * p_outer - Vector3(0, travel, 0))


func is_ready() -> bool:
	return _inner != null and is_instance_valid(_inner) and _corners_local.size() == 2


## 좌(+X)·우(−X) 상단 모서리(월드).
func corners() -> PackedVector3Array:
	var out := PackedVector3Array()
	if not is_ready():
		return out
	for p in _corners_local:
		out.append(_inner.global_transform * p)
	return out


## 상단 중심(두 모서리 중점, y는 높은 쪽).
func top() -> Vector3:
	var c := corners()
	if c.size() < 2:
		return Vector3.ZERO
	var mid := (c[0] + c[1]) * 0.5
	mid.y = maxf(c[0].y, c[1].y)
	return mid
