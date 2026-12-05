extends RefCounted
## 캐시된 9슬라이스 강철 프레임과 장비용 주의 띠.

const STEEL := Color("#858e92")
const AMBER := Color("#ffc245")
const GRAPHITE := Color("#1b2125")
const SIZE := Vector2i(160, 80)
const PATCH := 20

static var _textures: Dictionary = {}


static func plate(face: Color, pad_x: int, pad_y: int, lit := false) -> StyleBoxTexture:
	var key := [face, lit]
	if not _textures.has(key):
		_textures[key] = _texture(face, lit)
	var box := StyleBoxTexture.new()
	box.texture = _textures[key]
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		box.set_texture_margin(side, PATCH)
		box.set_content_margin(side, pad_x if side in [SIDE_LEFT, SIDE_RIGHT] else pad_y)
	return box


static func _texture(face: Color, lit: bool) -> ImageTexture:
	var image := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
	for y in SIZE.y:
		for x in SIZE.x:
			var side := minf(x, SIZE.x - 1 - x)
			var end := minf(y, SIZE.y - 1 - y)
			var edge := minf(minf(side, end), (side + end - 10.0) * 0.707)
			if edge < -0.8:
				continue
			var brush := float((y * 73 + floori(x / 9.0) * 11) % 23) / 380.0
			var fleck := float((x * 79 + y * 137 + x * y * 3) % 31) / 1200.0
			var color := face.darkened(0.20 + 0.26 * y / SIZE.y + brush + fleck)
			if edge < 1.0:
				color = Color("#191d20")
			elif edge < 2.5:
				color = STEEL.lightened(0.25) if y < SIZE.y * 0.5 else STEEL.darkened(0.34)
			elif edge < 8.5:
				color = STEEL.darkened(0.18 + brush + 0.42 * y / SIZE.y)
			elif edge < 10.0:
				color = Color("#14181b")
			elif edge < 11.5:
				color = face.lightened(0.13) if y < SIZE.y * 0.5 else face.darkened(0.4)
			elif lit:
				color = face.darkened(0.025 + 0.15 * y / SIZE.y + brush + fleck)
			if side < 17 and end < 17:
				var screw := Vector2(side - 11.0, end - 11.0)
				var radius := screw.length()
				if radius <= 4.6:
					color = STEEL if radius >= 3.4 else Color("#292f32")
					if radius < 2.8 and minf(absf(screw.x), absf(screw.y)) < 0.8:
						color = Color("#101315")
			if edge < 0.0:
				color.a = 0.45
			image.set_pixel(x, y, color)
	return ImageTexture.create_from_image(image)


static func slider_track(active: bool) -> StyleBoxTexture:
	var key := "gauge-lit" if active else "gauge-off"
	if not _textures.has(key):
		var segment := Image.create_empty(12, 14, false, Image.FORMAT_RGBA8)
		segment.fill(Color("#151b1e"))
		segment.fill_rect(Rect2i(1, 1, 9, 12), AMBER.darkened(0.10) if active else Color("#465055"))
		segment.fill_rect(Rect2i(1, 1, 9, 2), AMBER.lightened(0.2) if active else Color("#586469"))
		_textures[key] = ImageTexture.create_from_image(segment)
	var box := StyleBoxTexture.new()
	box.texture = _textures[key]
	box.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	box.content_margin_top = 7
	box.content_margin_bottom = 7
	return box


class HazardStripe extends Control:
	func _init() -> void:
		custom_minimum_size.y = 9
		mouse_filter = MOUSE_FILTER_IGNORE

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color("#15191b"))
		for x in range(0, int(size.x) - 19, 26):
			draw_colored_polygon(PackedVector2Array([Vector2(x + 8, 1), Vector2(x + 20, 1),
				Vector2(x + 12, size.y - 1), Vector2(x, size.y - 1)]), AMBER.darkened(0.17))
		draw_line(Vector2.ZERO, Vector2(size.x, 0), STEEL.darkened(0.35))
