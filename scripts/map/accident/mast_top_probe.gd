extends RefCounted
## A7 E01·E06 공용: 차량 자세가 반영된 마스트 최상단 점(월드 좌표)을 구한다.
## 1순위: 차량이 get_mast_top()을 제공하면(A7 에이전트 A 계약) 그 값을 쓴다.
##   Vector3(최상단 중심) 또는 {"point": Vector3, "half_width": float, "points": Array[Vector3]}.
## 2순위: 시각 리그의 OuterMast·InnerMast·Carriage 메시 AABB 윗면 꼭짓점을 매 틱 월드로 변환한다.
## 적재 중이면 적재물 충돌 박스의 윗면 꼭짓점도 함께 돌려준다(높은 화물이 먼저 닿는 경우).

const Markers := preload("res://scripts/vehicle/vehicle_markers.gd")
const MAST_NODES := ["OuterMast", "InnerMast", "Carriage"]
const TOP_BAND := 0.06  # 최상단에서 이 높이 안의 꼭짓점만 탐지점으로 쓴다

var vehicle: Node3D
var _corners: Array = []  # [MeshInstance3D, PackedVector3Array(로컬 윗면 꼭짓점 4개)]


func _init(v: Node3D) -> void:
	vehicle = v
	_cache()


func _cache() -> void:
	_corners.clear()
	var visual: Node3D = vehicle.get("visual") as Node3D if vehicle else null
	if visual == null:
		return
	var seen := {}
	for n: String in MAST_NODES:
		var node := Markers.find(visual, n)
		if node == null:
			continue
		var meshes: Array = node.find_children("*", "MeshInstance3D", true, false)
		if node is MeshInstance3D:
			meshes.append(node)
		for m: MeshInstance3D in meshes:
			if seen.has(m) or m.mesh == null:
				continue
			seen[m] = true
			var a := m.get_aabb()
			var top := a.position.y + a.size.y
			var pts := PackedVector3Array([
				Vector3(a.position.x, top, a.position.z), Vector3(a.end.x, top, a.position.z),
				Vector3(a.position.x, top, a.end.z), Vector3(a.end.x, top, a.end.z)])
			_corners.append([m, pts])


## 최상단 탐지점 목록(월드). 비어 있으면 차량 정보가 없는 것이다.
func points() -> PackedVector3Array:
	var out := PackedVector3Array()
	if vehicle == null or not is_instance_valid(vehicle):
		return out
	if vehicle.has_method("get_mast_top"):
		var r: Variant = vehicle.call("get_mast_top")
		if r is Vector3:
			var side: Vector3 = vehicle.global_transform.basis.x.normalized() * 0.36
			out.append_array([r, r + side, r - side])
		elif r is Dictionary:
			if r.has("points"):
				for p: Vector3 in r["points"]:
					out.append(p)
			elif r.has("point"):
				var c: Vector3 = r["point"]
				var hw := float(r.get("half_width", 0.36))
				var side2: Vector3 = vehicle.global_transform.basis.x.normalized() * hw
				out.append_array([c, c + side2, c - side2])
	if out.is_empty():
		var all := PackedVector3Array()
		var max_y := -INF
		for e in _corners:
			var m: MeshInstance3D = e[0]
			if not is_instance_valid(m):
				continue
			var xf := m.global_transform
			for p: Vector3 in e[1]:
				var w := xf * p
				all.append(w)
				max_y = maxf(max_y, w.y)
		for w: Vector3 in all:
			if w.y >= max_y - TOP_BAND:
				out.append(w)
	out.append_array(load_points())
	return out


## 적재물 윗면 꼭짓점(월드). 적재하지 않았으면 빈 배열.
func load_points() -> PackedVector3Array:
	var out := PackedVector3Array()
	var lm: Object = vehicle.get("load_model")
	if lm == null or not lm.has_method("is_attached") or not lm.is_attached():
		return out
	var body: Node3D = lm.get("attached")
	for cs: CollisionShape3D in body.find_children("*", "CollisionShape3D", true, false):
		var box := cs.shape as BoxShape3D
		if box == null or cs.disabled:
			continue
		var h := box.size * 0.5
		var xf := cs.global_transform
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				for sy in [-1.0, 1.0]:
					out.append(xf * Vector3(h.x * sx, h.y * sy, h.z * sz))
	# 가장 높은 꼭짓점들만 남긴다.
	var max_y := -INF
	for p in out:
		max_y = maxf(max_y, p.y)
	var top := PackedVector3Array()
	for p in out:
		if p.y >= max_y - TOP_BAND:
			top.append(p)
	return top


## 최상단 높이(m, 월드 Y). 탐지점이 없으면 -INF.
func top_height() -> float:
	var best := -INF
	for p in points():
		best = maxf(best, p.y)
	return best
