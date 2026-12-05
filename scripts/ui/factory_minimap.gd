extends Control
## 공장 미니맵(MX-22 site_minimap.gd 변형). A1 get_minimap_zones() 사각형(XZ), 지게차 화살표,
## NPC 점(show_npcs일 때만), 목적지 깜박임. 위 = -Z(북), 오른쪽 = +X.
## 원본 참고: Excavator-Simulation/site-prototype/scripts/site_minimap.gd

const UiKit = preload("res://scripts/ui/ui_kit.gd")

var zones: Array[Dictionary] = []
var bounds := Rect2(-35, -22.5, 70, 45)
var forklift_pos := Vector2.ZERO
var forklift_yaw := 0.0  # 라디안, 0 = +Z 진행
var has_forklift := false
var npc_points: PackedVector2Array = PackedVector2Array()
var show_npcs := false
var target := Vector2.INF
var blink := 0.0
var font: Font


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(220, 142)
	font = UiKit.ui_font(true)


func set_zones(list: Array) -> void:
	zones.clear()
	var b := Rect2()
	for z in list:
		if not (z is Dictionary) or not (z.get("rect") is Rect2):
			continue
		zones.append(z)
		b = z["rect"] if b.size == Vector2.ZERO else b.merge(z["rect"])
	if b.size != Vector2.ZERO:
		bounds = b.grow(2.0)
	queue_redraw()


func set_forklift(xform: Transform3D) -> void:
	has_forklift = true
	forklift_pos = Vector2(xform.origin.x, xform.origin.z)
	var fwd := xform.basis.z
	forklift_yaw = atan2(fwd.x, fwd.z)


func set_npcs(points: PackedVector2Array) -> void:
	npc_points = points


func set_target(world_xz: Vector2) -> void:
	target = world_xz


func _process(delta: float) -> void:
	blink += delta
	queue_redraw()


## 월드 XZ → 미니맵 좌표(비율 유지, 가운데 정렬).
func to_map(p: Vector2) -> Vector2:
	var inner := Rect2(Vector2(6, 6), size - Vector2(12, 12))
	var k := minf(inner.size.x / bounds.size.x, inner.size.y / bounds.size.y)
	var used := bounds.size * k
	var origin := inner.position + (inner.size - used) * 0.5
	return origin + (p - bounds.position) * k


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), UiKit.LCD)
	for x in range(12, int(size.x), 12):
		draw_line(Vector2(x, 0), Vector2(x, size.y), Color(0.47, 0.60, 0.64, 0.13))
	for y in range(12, int(size.y), 12):
		draw_line(Vector2(0, y), Vector2(size.x, y), Color(0.47, 0.60, 0.64, 0.13))
	for z in zones:
		if z.get("polyline") is PackedVector2Array and (z["polyline"] as PackedVector2Array).size() >= 2:
			continue
		var r: Rect2 = z["rect"]
		var a := to_map(r.position)
		var b := to_map(r.end)
		var rect := Rect2(a, b - a)
		var col: Color = z.get("color", Color("#7d8a8e"))
		var steel := Color("#8b999e").lerp(col, 0.34)
		draw_rect(rect, Color(steel, 0.24))
		draw_rect(rect, Color(steel, 0.78), false, 1.0)
	# 보행 통로(A1: polyline) — 점선 띠로.
	for z in zones:
		var line: Variant = z.get("polyline")
		if line is PackedVector2Array and line.size() >= 2:
			var pts := PackedVector2Array()
			for p in line:
				pts.append(to_map(p))
			draw_polyline(pts, Color(UiKit.GOLD, 0.72), 3.0, true)
			for i in range(pts.size() - 1):
				draw_dashed_line(pts[i], pts[i + 1], Color(UiKit.LCD, 0.8), 1.0, 4.0)
	if target != Vector2.INF and fmod(blink, 0.8) < 0.5:
		var t := to_map(target)
		draw_circle(t, 6.0, Color(UiKit.BAD, 0.85), false, 2.0, true)
		draw_circle(t, 2.5, UiKit.BAD, true, -1.0, true)
	if show_npcs:
		for p in npc_points:
			draw_circle(to_map(p), 2.6, UiKit.BAD, true, -1.0, true)
	if has_forklift:
		var c := to_map(forklift_pos)
		# 화면 위 = -Z이므로 +Z 진행(yaw 0)은 화면 아래.
		var dir := Vector2(sin(forklift_yaw), cos(forklift_yaw))
		var side := Vector2(-dir.y, dir.x)
		var tri := PackedVector2Array([c + dir * 8.0, c - dir * 5.0 + side * 5.0, c - dir * 5.0 - side * 5.0])
		draw_colored_polygon(tri, Color("#bfe8f1"))
