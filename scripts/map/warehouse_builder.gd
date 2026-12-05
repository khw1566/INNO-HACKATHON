@tool
extends RefCounted
## 창고 건물(벽·지붕·셔터 개구부·측문)과 내부 바닥 표시를 생성한다. 좌표는 맵 좌표(부모 = 맵 루트) 그대로.
## 벽·지붕 충돌은 레이어 9(Buildings). 셔터는 말아 올린 상태(개구부 통과 가능)로 표현한다.

const PropBuilder := preload("res://scripts/map/prop_builder.gd")

const WALL_T := 0.25
const HEIGHT := 7.0
const SHUTTER_W := 4.0
const SHUTTER_H := 4.2
const SIDE_DOOR_W := 1.2
const SIDE_DOOR_H := 2.2


## rect: XZ 평면 사각형(x, z, w, d). shutters_x: 남쪽 벽 셔터 중심 X 목록. side_door_z: 서쪽 벽 측문 중심 Z.
static func build(parent: Node3D, rect: Rect2, shutters_x: Array, side_door_z: float) -> Node3D:
	var root := Node3D.new()
	root.name = "Warehouse"
	parent.add_child(root)
	var x0 := rect.position.x
	var x1 := rect.end.x
	var z0 := rect.position.y
	var z1 := rect.end.y
	var t := WALL_T
	var kit := PropBuilder.kit()
	var wall_col := PropBuilder.color("cream")
	var rib_col := PropBuilder.color("cream_dark")
	var roof_col := PropBuilder.color("roof")
	var boxes: Array = []

	# 남쪽 벽(z1): 셔터 개구부를 뺀 구간
	var cuts: Array = []
	for sx in shutters_x:
		cuts.append([float(sx) - SHUTTER_W * 0.5, float(sx) + SHUTTER_W * 0.5])
	cuts.sort_custom(func(a, b): return a[0] < b[0])
	var cursor := x0
	for c in cuts:
		_wall_x(kit, boxes, cursor, c[0], z1 - t * 0.5, 0.0, HEIGHT, wall_col)
		_wall_x(kit, boxes, c[0], c[1], z1 - t * 0.5, SHUTTER_H, HEIGHT, wall_col)  # 개구부 위 인방
		cursor = c[1]
	_wall_x(kit, boxes, cursor, x1, z1 - t * 0.5, 0.0, HEIGHT, wall_col)
	# 북쪽 벽(z0)
	_wall_x(kit, boxes, x0, x1, z0 + t * 0.5, 0.0, HEIGHT, wall_col)
	# 동쪽 벽(x1)
	_wall_z(kit, boxes, z0, z1, x1 - t * 0.5, 0.0, HEIGHT, wall_col)
	# 서쪽 벽(x0): 측문
	_wall_z(kit, boxes, z0, side_door_z - SIDE_DOOR_W * 0.5, x0 + t * 0.5, 0.0, HEIGHT, wall_col)
	_wall_z(kit, boxes, side_door_z - SIDE_DOOR_W * 0.5, side_door_z + SIDE_DOOR_W * 0.5, x0 + t * 0.5, SIDE_DOOR_H, HEIGHT, wall_col)
	_wall_z(kit, boxes, side_door_z + SIDE_DOOR_W * 0.5, z1, x0 + t * 0.5, 0.0, HEIGHT, wall_col)

	# 외벽 세로 리브(골강판 느낌). 개구부 위치는 피한다.
	var x := x0 + 0.6
	while x < x1 - 0.3:
		var in_cut := false
		for c in cuts:
			if x > c[0] - 0.2 and x < c[1] + 0.2:
				in_cut = true
		var y_from := SHUTTER_H if in_cut else 0.0
		kit.box(Vector3(x, (y_from + HEIGHT) * 0.5, z1 + 0.03), Vector3(0.08, HEIGHT - y_from, 0.06), rib_col)
		kit.box(Vector3(x, HEIGHT * 0.5, z0 - 0.03), Vector3(0.08, HEIGHT, 0.06), rib_col)
		x += 1.0
	var z := z0 + 0.6
	while z < z1 - 0.3:
		kit.box(Vector3(x1 + 0.03, HEIGHT * 0.5, z), Vector3(0.06, HEIGHT, 0.08), rib_col)
		if absf(z - side_door_z) > SIDE_DOOR_W * 0.5 + 0.2:
			kit.box(Vector3(x0 - 0.03, HEIGHT * 0.5, z), Vector3(0.06, HEIGHT, 0.08), rib_col)
		z += 1.0
	# 하단 띠(걸레받이)
	kit.box(Vector3((x0 + x1) * 0.5, 0.4, z0 - 0.05), Vector3(x1 - x0, 0.8, 0.04), PropBuilder.color("roof_dark"))

	# 박공 지붕(용마루 X 방향)
	var roof_kit := PropBuilder.kit()
	var shadow_kit := PropBuilder.kit()
	for box in boxes:
		shadow_kit.box(box[0], box[1], Color.WHITE)
	var mid_z := (z0 + z1) * 0.5
	var ridge_h := 1.2
	var half_d := (z1 - z0) * 0.5 + 0.4
	var slope := atan2(ridge_h, half_d)
	var panel_len := sqrt(half_d * half_d + ridge_h * ridge_h)
	for side in [-1, 1]:
		var basis := Basis(Vector3.RIGHT, slope * side)
		var center := Vector3((x0 + x1) * 0.5, HEIGHT + ridge_h * 0.5, mid_z + side * half_d * 0.5)
		var size := Vector3(x1 - x0 + 0.8, 0.15, panel_len)
		var xf := Transform3D(basis, center)
		roof_kit.box(Vector3.ZERO, size, roof_col, xf)
		shadow_kit.box(Vector3.ZERO, size, Color.WHITE, xf)
	# 박공 벽(삼각형 부분은 박스 계단으로 근사)
	for gx in [x0 + t * 0.5, x1 - t * 0.5]:
		for i in range(4):
			var hgt := ridge_h * (1.0 - float(i) / 4.0)
			var w := (z1 - z0) * (1.0 - float(i) / 4.0)
			kit.box(Vector3(gx, HEIGHT + hgt * 0.5, mid_z), Vector3(t, hgt, w), wall_col)
		shadow_kit.box(Vector3(gx, HEIGHT + ridge_h * 0.25, mid_z), Vector3(t, ridge_h * 0.5, z1 - z0), Color.WHITE)
	boxes.append([Vector3((x0 + x1) * 0.5, HEIGHT + 0.1, mid_z), Vector3(x1 - x0, 0.2, z1 - z0)])

	# 셔터: 말아 올린 드럼 하우징 + 양쪽 가이드 레일
	for c in cuts:
		var cx: float = (c[0] + c[1]) * 0.5
		kit.box(Vector3(cx, SHUTTER_H + 0.3, z1 + 0.25), Vector3(SHUTTER_W + 0.4, 0.6, 0.5), PropBuilder.color("steel_grey"))
		for ex in [c[0] - 0.06, c[1] + 0.06]:
			kit.box(Vector3(ex, SHUTTER_H * 0.5, z1 + 0.06), Vector3(0.12, SHUTTER_H, 0.14), PropBuilder.color("dark"))
		# 노란 경고 띠
		kit.box(Vector3(cx, SHUTTER_H - 0.06, z1 + 0.02), Vector3(SHUTTER_W, 0.12, 0.05), PropBuilder.color("lane_yellow"))
	# 측문 문틀
	kit.box(Vector3(x0 - 0.05, SIDE_DOOR_H + 0.05, side_door_z), Vector3(0.12, 0.1, SIDE_DOOR_W + 0.2), PropBuilder.color("dark"))

	var mi := kit.to_instance(root, "Shell", false)
	mi.set_meta("kind", "warehouse")
	roof_kit.to_instance(root, "Roof", false)
	var shadow := shadow_kit.to_instance(root, "ShadowProxy")
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	PropBuilder.static_boxes(root, "Collision", Contracts.LAYER_BUILDING, boxes)

	# 내부 바닥 표시: 셔터 안쪽 정지선, 통로 노란 라인
	var floor_kit := PropBuilder.kit()
	var y := 0.012
	for c in cuts:
		floor_kit.flat(Vector2(c[0], z1 - 1.6), Vector2(c[1], z1 - 1.3), y, PropBuilder.color("lane_white"))
		floor_kit.flat(Vector2(c[0], z1 - 0.05), Vector2(c[1], z1 + 0.6), y, PropBuilder.color("lane_yellow"))
	floor_kit.flat(Vector2(x0 + 0.4, z0 + 0.4), Vector2(x1 - 0.4, z0 + 0.52), y, PropBuilder.color("lane_yellow"))
	floor_kit.flat(Vector2(x0 + 0.4, z1 - 0.52), Vector2(x1 - 0.4, z1 - 0.4), y, PropBuilder.color("lane_yellow"))
	floor_kit.to_instance(root, "FloorMarks", false)
	root.set_meta("rect", rect)
	return root


static func _wall_x(kit, boxes: Array, xa: float, xb: float, z: float, ya: float, yb: float, col: Color) -> void:
	if xb - xa < 0.01 or yb - ya < 0.01:
		return
	var c := Vector3((xa + xb) * 0.5, (ya + yb) * 0.5, z)
	var s := Vector3(xb - xa, yb - ya, WALL_T)
	kit.box(c, s, col)
	boxes.append([c, s])


static func _wall_z(kit, boxes: Array, za: float, zb: float, x: float, ya: float, yb: float, col: Color) -> void:
	if zb - za < 0.01 or yb - ya < 0.01:
		return
	var c := Vector3(x, (ya + yb) * 0.5, (za + zb) * 0.5)
	var s := Vector3(WALL_T, yb - ya, zb - za)
	kit.box(c, s, col)
	boxes.append([c, s])
