@tool
extends RefCounted
## 바닥 표시를 한 알베도 텍스처로 합쳐 맵 표면에 투영한다.

const RECEIVER_LAYER := 1 << 11
const PIXELS_PER_METER := 36.0
const MAX_TEXTURE_SIDE := 2048.0
const PROJECTION_DEPTH := 0.28
const SUPERSAMPLE := 2
const TILE_OVERLAP_M := 0.05

var _bounds := Rect2()
var _quads: Array[PackedVector2Array] = []
var _colors: Array[Color] = []


func flat(a: Vector2, b: Vector2, color: Color) -> void:
	quad(a, Vector2(b.x, a.y), b, Vector2(a.x, b.y), color)


func strip(a: Vector2, b: Vector2, width: float, color: Color) -> void:
	var direction := b - a
	if direction.length_squared() < 0.000001:
		return
	var side := direction.orthogonal().normalized() * width * 0.5
	quad(a - side, b - side, b + side, a + side, color)


func quad(a: Vector2, b: Vector2, c: Vector2, d: Vector2, color: Color) -> void:
	if _quads.is_empty():
		_bounds = Rect2(a, Vector2.ZERO)
	var points := PackedVector2Array([a, b, c, d])
	for point in points:
		_bounds = _bounds.expand(point)
	_quads.append(points)
	_colors.append(color)


func attach(parent: Node3D, label: String, surface_y: float) -> void:
	if _quads.is_empty():
		return
	# 패딩으로 텍스처 밖과 아틀라스 경계에서 선 색이 번지지 않게 한다.
	var region := _bounds.grow(0.15)
	# 넓은 구역은 여러 장의 데칼로 나눠 해상도 상한에 걸려 선이 1~2픽셀로 깨지지 않게 한다.
	var tile_m := MAX_TEXTURE_SIDE / PIXELS_PER_METER
	var tiles := Vector2i(ceili(region.size.x / tile_m), ceili(region.size.y / tile_m))
	var step := region.size / Vector2(tiles)
	for tx in tiles.x:
		for tz in tiles.y:
			var cell := Rect2(region.position + step * Vector2(tx, tz), step).grow(TILE_OVERLAP_M)
			var suffix := "" if tiles == Vector2i.ONE else "_%d_%d" % [tx, tz]
			_attach_tile(parent, label + suffix, surface_y, cell)


func _attach_tile(parent: Node3D, label: String, surface_y: float, cell: Rect2) -> void:
	var pixels := Vector2i(ceili(cell.size.x * PIXELS_PER_METER), ceili(cell.size.y * PIXELS_PER_METER))
	pixels = pixels.min(Vector2i(int(MAX_TEXTURE_SIDE), int(MAX_TEXTURE_SIDE)))
	# 2배로 그린 뒤 줄여 사선 가장자리를 부드럽게 한다(계단·끊김 방지).
	var big := pixels * SUPERSAMPLE
	var image := Image.create_empty(big.x, big.y, false, Image.FORMAT_RGBA8)
	var scale := Vector2(big) / cell.size
	var drawn := false
	for index in _quads.size():
		var points := PackedVector2Array()
		var box := Rect2(_quads[index][0], Vector2.ZERO)
		for point in _quads[index]:
			box = box.expand(point)
			points.append((point - cell.position) * scale)
		if not box.intersects(cell):
			continue
		_fill_quad(image, points, _colors[index])
		drawn = true
	if not drawn:
		return
	# 투명 픽셀에 이웃 색을 채운 뒤 줄여야 반투명 가장자리가 검게 물들지 않는다.
	image.fix_alpha_edges()
	image.resize(pixels.x, pixels.y, Image.INTERPOLATE_TRILINEAR)
	image.fix_alpha_edges()
	image.generate_mipmaps()

	var decal := Decal.new()
	decal.name = label
	var center := cell.get_center()
	decal.position = Vector3(center.x, surface_y, center.y)
	decal.size = Vector3(cell.size.x, PROJECTION_DEPTH, cell.size.y)
	decal.texture_albedo = ImageTexture.create_from_image(image)
	decal.cull_mask = RECEIVER_LAYER
	decal.normal_fade = 0.85
	parent.add_child(decal)


## 볼록 사각형을 한 줄씩 채운다. 겹친 표시는 마지막 색으로 합쳐진다.
static func _fill_quad(image: Image, points: PackedVector2Array, color: Color) -> void:
	var first := points[0].y
	var last := first
	for point in points:
		first = minf(first, point.y)
		last = maxf(last, point.y)
	for row in range(ceili(first - 0.5), ceili(last - 0.5)):
		var y := row + 0.5
		var left := INF
		var right := -INF
		for i in points.size():
			var a := points[i]
			var b := points[(i + 1) % points.size()]
			if y < minf(a.y, b.y) or y >= maxf(a.y, b.y):
				continue
			var x := lerpf(a.x, b.x, (y - a.y) / (b.y - a.y))
			left = minf(left, x)
			right = maxf(right, x)
		var start := ceili(left - 0.5)
		var end := ceili(right - 0.5)
		if end > start:
			image.fill_rect(Rect2i(start, row, end - start, 1), color)
