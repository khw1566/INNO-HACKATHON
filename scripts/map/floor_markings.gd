@tool
extends RefCounted
## 바닥 표시를 한 알베도 텍스처로 합쳐 맵 표면에 투영한다.

const RECEIVER_LAYER := 1 << 11
const PIXELS_PER_METER := 36.0
const MAX_TEXTURE_SIDE := 2048.0
const PROJECTION_DEPTH := 0.28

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
	var density := minf(PIXELS_PER_METER, MAX_TEXTURE_SIDE / maxf(region.size.x, region.size.y))
	var pixels := Vector2i(ceili(region.size.x * density), ceili(region.size.y * density))
	var image := Image.create_empty(pixels.x, pixels.y, false, Image.FORMAT_RGBA8)
	var scale := Vector2(pixels) / region.size
	for index in _quads.size():
		var points := PackedVector2Array()
		for point in _quads[index]:
			points.append((point - region.position) * scale)
		_fill_quad(image, points, _colors[index])
	image.fix_alpha_edges()

	var decal := Decal.new()
	decal.name = label
	var center := region.get_center()
	decal.position = Vector3(center.x, surface_y, center.y)
	decal.size = Vector3(region.size.x, PROJECTION_DEPTH, region.size.y)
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
