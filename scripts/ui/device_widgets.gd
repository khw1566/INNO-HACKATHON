extends RefCounted
## 원본: Excavator-Simulation/site-prototype/scripts/device_widgets.gd
## HUD 기기 부품: 7세그먼트, 칸 막대, 나사, 다이얼, 반원 게이지, 경고 램프, 액정 유리, 안테나, 전선.
## 모두 _draw로 그려서 이미지 에셋 없이 쓴다. 나중에 상위 기종은 색과 그리기 함수만 바꾼다.

const UiKit = preload("res://scripts/ui/ui_kit.gd")
const ControlIcons = preload("res://scripts/ui/control_icons.gd")

const SEGMENTS := {
	"0": "abcdef", "1": "bc", "2": "abdeg", "3": "abcdg", "4": "bcfg",
	"5": "acdfg", "6": "acdefg", "7": "abc", "8": "abcdefg", "9": "abcdfg", "-": "g",
}


## 7세그먼트 표시기. pattern은 꺼진 칸(8과 :)이 그려질 자리, text는 오른쪽 정렬로 켜진다.
class SegDisplay extends Control:
	var pattern := "8888"
	var text := ""
	var cell := Vector2(13, 24)
	var gap := 4.0
	var on_color := UiKit.LCD_INK
	var off_color := Color(0.95, 0.65, 0.23, 0.12)

	func configure(new_pattern: String, new_cell: Vector2) -> SegDisplay:
		pattern = new_pattern
		cell = new_cell
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		update_minimum_size()
		return self

	func cell_width(ch: String) -> float:
		return cell.x * 0.45 if ch == ":" or ch == "." else cell.x

	func _get_minimum_size() -> Vector2:
		var total := 0.0
		for ch in pattern:
			total += cell_width(ch) + gap
		return Vector2(total - gap, cell.y)

	func set_text(value: String) -> void:
		if value != text:
			text = value
			queue_redraw()

	func _draw() -> void:
		var xs: Array[float] = []
		var x := 0.0
		for ch in pattern:
			xs.append(x)
			x += cell_width(ch) + gap
		for i in pattern.length():
			draw_cell(pattern[i], xs[i], off_color, true)
		var offset := pattern.length() - text.length()
		for i in text.length():
			var index := offset + i
			if index >= 0:
				draw_cell(text[i], xs[index], on_color, false)

	func draw_cell(ch: String, x: float, color: Color, ghost: bool) -> void:
		if ch == ":" or ch == ".":
			var d := cell.x * 0.32
			var cx := x + cell_width(ch) * 0.5
			if ch == ":":
				draw_rect(Rect2(cx - d * 0.5, cell.y * 0.30 - d * 0.5, d, d), color)
				draw_rect(Rect2(cx - d * 0.5, cell.y * 0.72 - d * 0.5, d, d), color)
			else:
				draw_rect(Rect2(cx - d * 0.5, cell.y - d, d, d), color)
			return
		var lit: String = "abcdefg" if ghost else SEGMENTS.get(ch, "")
		var w := cell.x
		var h := cell.y
		var t := maxf(2.0, h * 0.13)
		var m := h * 0.5
		var s := t * 0.9
		var lines := {
			"a": [Vector2(s, t * 0.5), Vector2(w - s, t * 0.5)],
			"g": [Vector2(s, m), Vector2(w - s, m)],
			"d": [Vector2(s, h - t * 0.5), Vector2(w - s, h - t * 0.5)],
			"f": [Vector2(t * 0.5, s), Vector2(t * 0.5, m - s * 0.3)],
			"b": [Vector2(w - t * 0.5, s), Vector2(w - t * 0.5, m - s * 0.3)],
			"e": [Vector2(t * 0.5, m + s * 0.3), Vector2(t * 0.5, h - s)],
			"c": [Vector2(w - t * 0.5, m + s * 0.3), Vector2(w - t * 0.5, h - s)],
		}
		for key in lit:
			var seg: Array = lines[key]
			draw_line(Vector2(x, 0) + seg[0], Vector2(x, 0) + seg[1], color, t, false)


## 칸 막대. 값을 숫자 대신 켜진 칸의 수로 보인다.
class CellBar extends Control:
	var cells := 8
	var cell_size := Vector2(9, 12)
	var gap := 3.0
	var fraction := 0.0
	var on_color := UiKit.LCD_INK
	var off_color := Color(0.95, 0.65, 0.23, 0.14)

	func configure(count: int, new_size: Vector2) -> CellBar:
		cells = count
		cell_size = new_size
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		update_minimum_size()
		return self

	func _get_minimum_size() -> Vector2:
		return Vector2(cells * (cell_size.x + gap) - gap, cell_size.y)

	func set_fraction(value: float) -> void:
		value = clampf(value, 0.0, 1.0)
		if not is_equal_approx(value, fraction):
			fraction = value
			queue_redraw()

	func _draw() -> void:
		var lit := int(floor(fraction * cells + 0.0001))
		for i in cells:
			var rect := Rect2(i * (cell_size.x + gap), 0, cell_size.x, cell_size.y)
			draw_rect(rect, on_color if i < lit else off_color)


## 구석 나사. 부모 패널의 안쪽 여백만큼 바깥쪽 모서리에 그린다.
class Screws extends Control:
	var pad := Vector2(10, 10)
	var inset := 7.0

	func configure(pad_x: float, pad_y: float, inset_px := 7.0) -> Screws:
		pad = Vector2(pad_x, pad_y)
		inset = inset_px
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		return self

	func _draw() -> void:
		var parent := get_parent_control()
		if parent == null:
			return
		var total := parent.size
		for corner in 4:
			var cx := inset if corner % 2 == 0 else total.x - inset
			var cy := inset if corner < 2 else total.y - inset
			var at := Vector2(cx, cy) - pad
			draw_circle(at, 3.1, Color(0.10, 0.11, 0.11, 0.8))
			draw_circle(at, 2.4, Color(0.62, 0.65, 0.62))
			draw_circle(at + Vector2(-0.5, -0.6), 1.2, Color(0.88, 0.9, 0.88))
			var slot := Vector2.from_angle(0.5 + corner * 0.9) * 2.0
			draw_line(at - slot, at + slot, Color(0.22, 0.24, 0.24), 1.0)


## 액정 유리: 가는 주사선과 비스듬한 반사. 화면 위에 덮는다.
class LcdGlass extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var y := 1.0
		while y < size.y:
			draw_line(Vector2(0, y), Vector2(size.x, y), Color(0, 0.08, 0, 0.07), 1.0)
			y += 3.0
		var glare := PackedVector2Array([Vector2(0, 0), Vector2(size.x * 0.46, 0), Vector2(0, size.y * 0.55)])
		draw_colored_polygon(glare, Color(1, 1, 1, 0.035))


## 큰 원형 다이얼 외형. 안쪽 얼굴 위에 장비도를 올린다.
class Dial extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5
		draw_circle(c + Vector2(0, 5), r, Color(0, 0, 0, 0.30), true, -1.0, true)
		draw_circle(c, r, Color("#15191a"), true, -1.0, true)
		for k in 9:
			var shade := Color("#d3d8d2").lerp(Color("#6f7772"), k / 8.0)
			draw_arc(c, r - 3.0 - k * 1.55, 0, TAU, 72, shade, 1.7, true)
		draw_circle(c, r - 18.0, Color("#0f1314"), true, -1.0, true)
		draw_circle(c, r - 20.0, Color("#222a2d"), true, -1.0, true)
		for i in 60:
			var dir := Vector2.from_angle(TAU * i / 60.0)
			var major := i % 5 == 0
			draw_line(c + dir * (r - 24.0), c + dir * (r - (33.0 if major else 28.0)), Color(0.78, 0.80, 0.72, 0.55 if major else 0.25), 1.6 if major else 1.0, true)
		draw_arc(c, r - 12.0, deg_to_rad(200), deg_to_rad(250), 16, Color(1, 1, 1, 0.18), 3.0, true)


## 반원 게이지. 눈금, 위험 구간, 바늘, 아이콘.
class HalfGauge extends Control:
	var value := 0.0
	var shown := 0.0
	var danger := 0.0
	var icon: Texture2D

	func configure(symbol_kind: String, danger_fraction: float) -> HalfGauge:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		danger = danger_fraction
		icon = ControlIcons.symbol(symbol_kind, Color("#e9e2c8"))
		return self

	func set_value(fraction: float) -> void:
		value = clampf(fraction, 0.0, 1.0)

	func _process(delta: float) -> void:
		if absf(value - shown) > 0.002:
			shown = lerpf(shown, value, minf(1.0, delta * 7.0))
			queue_redraw()

	func _draw() -> void:
		var r := size.x * 0.5 - 2.0
		var c := Vector2(size.x * 0.5, size.y - 6.0)
		var rim := PackedVector2Array()
		for i in 33:
			rim.append(c + Vector2.from_angle(PI + PI * i / 32.0) * r)
		rim.append(c + Vector2(r, 8))
		rim.append(c + Vector2(-r, 8))
		draw_colored_polygon(rim, Color("#15191a"))
		var face := PackedVector2Array()
		for i in 33:
			face.append(c + Vector2.from_angle(PI + PI * i / 32.0) * (r - 6.0))
		face.append(c + Vector2(r - 6.0, 4))
		face.append(c + Vector2(-(r - 6.0), 4))
		draw_colored_polygon(face, Color("#222a2d"))
		draw_arc(c, r - 3.0, PI, TAU, 40, Color("#9aa19b"), 2.0, true)
		if danger > 0.0:
			draw_arc(c, r - 12.0, PI, PI + PI * danger, 12, UiKit.BAD, 4.0, true)
		for i in 11:
			var dir := Vector2.from_angle(PI + PI * i / 10.0)
			var major := i % 5 == 0
			draw_line(c + dir * (r - 9.0 if not major else r - 11.0), c + dir * (r - 19.0 if major else r - 16.0), Color(0.86, 0.88, 0.78, 0.8 if major else 0.45), 1.6 if major else 1.0, true)
		if icon:
			draw_texture_rect(icon, Rect2(c + Vector2(-9, -r * 0.62), Vector2(18, 18)), false)
		var tip := c + Vector2.from_angle(PI + PI * shown) * (r - 12.0)
		draw_line(c, tip + Vector2(1, 1.5), Color(0, 0, 0, 0.5), 3.0, true)
		draw_line(c, tip, Color("#ffe39a"), 2.6, true)
		draw_circle(c, 5.0, Color("#0c0f10"), true, -1.0, true)
		draw_circle(c, 3.2, Color("#a7aea8"), true, -1.0, true)


## 경고 램프. 정상은 꺼짐, 주의는 호박색, 고장은 깜박이는 빨강.
class Lamp extends Control:
	var level := 0
	var icons: Array[Texture2D] = []
	var blink := 0.0

	func configure(symbol_kind: String) -> Lamp:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(36, 36)
		size = custom_minimum_size
		icons = [
			ControlIcons.symbol(symbol_kind, Color("#7b867d")),
			ControlIcons.symbol(symbol_kind, UiKit.WARN),
			ControlIcons.symbol(symbol_kind, Color("#ff7058")),
		]
		return self

	func set_level(value: int) -> void:
		if value != level:
			level = value
			set_process(level == 2)
			queue_redraw()

	func _process(delta: float) -> void:
		blink += delta
		queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		var lit := level == 1 or (level == 2 and fmod(blink, 0.8) < 0.5)
		draw_circle(c, 17.0, Color("#0e1112"), true, -1.0, true)
		draw_circle(c, 15.0, Color("#262d2f"), true, -1.0, true)
		if lit:
			var glow: Color = UiKit.WARN if level == 1 else UiKit.BAD
			draw_circle(c, 15.0, Color(glow, 0.22), true, -1.0, true)
			draw_arc(c, 15.0, 0, TAU, 32, Color(glow, 0.8), 2.0, true)
		draw_texture_rect(icons[level], Rect2(c - Vector2(11, 11), Vector2(22, 22)), false)


## 무전기 안테나. 차체가 움직이면 흔들린다.
class Antenna extends Control:
	var sway := 0.0
	var phase := 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(120, 44)

	func _process(delta: float) -> void:
		phase += delta * 9.0
		queue_redraw()

	func _draw() -> void:
		var base := Vector2(size.x - 24.0, size.y)
		var tip := base + Vector2(sin(phase) * sway * 7.0 + sway * 3.0, -size.y + 4.0)
		draw_line(base, tip, Color("#0d0f10"), 6.0, true)
		draw_line(base, tip, Color("#4b5154"), 3.0, true)
		draw_circle(tip, 4.0, Color("#0d0f10"), true, -1.0, true)
		draw_circle(tip, 2.5, Color("#8a9290"), true, -1.0, true)


## 무전기 아래 슬롯 3칸. 미션 진행에 따라 왼쪽 LED가 켜진다.
class SlotBars extends Control:
	var lit := 0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(104, 44)

	func set_lit(value: int) -> void:
		if value != lit:
			lit = value
			queue_redraw()

	func _draw() -> void:
		for i in 3:
			var rect := Rect2(0, i * 15.0, size.x, 11)
			draw_rect(rect, Color("#0b0d0e"))
			draw_rect(rect.grow(-1), Color("#2d3335"))
			var on := i < lit
			draw_rect(Rect2(rect.position + Vector2(4, 3), Vector2(5, 5)), UiKit.WARN if on else Color("#4a3a1c"))
			draw_line(rect.position + Vector2(14, 5.5), rect.position + Vector2(size.x - 6, 5.5), Color(0.55, 0.58, 0.55, 0.5), 1.0)


## 스피커 구멍 장식.
class Grille extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(16, 100)

	func _draw() -> void:
		var y := 6.0
		while y < size.y - 4.0:
			draw_line(Vector2(3, y), Vector2(size.x - 3, y), Color(0.12, 0.12, 0.11, 0.85), 3.0, true)
			y += 8.0


## 기기 사이를 잇는 얽힌 전선. 장비가 움직이면 출렁인다.
class Wires extends Control:
	var shake := 0.0
	var phase := 0.0
	var walkie: Control
	var nav: Control
	const COLORS := [Color("#d8493b"), Color("#e6c13c"), Color("#4a86d6"), Color("#58b46a"), Color("#e4e0d0")]

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func _process(delta: float) -> void:
		phase += delta * (1.5 + shake * 7.0)
		queue_redraw()

	func curve(a: Vector2, b: Vector2, drop: float, seed_value: float) -> PackedVector2Array:
		var sway := 3.0 + shake * 16.0
		var p1 := a + Vector2(sin(phase + seed_value) * sway, drop)
		var p2 := b + Vector2(sin(phase * 0.9 + seed_value * 1.7) * sway, drop * 0.7)
		var points := PackedVector2Array()
		for i in 25:
			var t := i / 24.0
			var u := 1.0 - t
			points.append(u * u * u * a + 3.0 * u * u * t * p1 + 3.0 * u * t * t * p2 + t * t * t * b)
		return points

	func _draw() -> void:
		if walkie == null or nav == null or not walkie.is_visible_in_tree() or not nav.is_visible_in_tree():
			return
		var w := walkie.get_global_rect()
		var n := nav.get_global_rect()
		var exit_x := size.x + 30.0
		var runs := [
			[Vector2(w.position.x + w.size.x * 0.30, w.end.y - 2), Vector2(n.position.x + n.size.x * 0.20, n.end.y - 2), 110.0],
			[Vector2(w.position.x + w.size.x * 0.55, w.end.y - 2), Vector2(n.position.x + n.size.x * 0.45, n.end.y - 2), 150.0],
			[Vector2(w.position.x + w.size.x * 0.78, w.end.y - 2), Vector2(exit_x, n.end.y + 170.0), 190.0],
			[Vector2(n.position.x + n.size.x * 0.68, n.end.y - 2), Vector2(exit_x, n.end.y + 90.0), 120.0],
			[Vector2(n.position.x + n.size.x * 0.84, n.end.y - 2), Vector2(exit_x, n.end.y + 230.0), 170.0],
		]
		for i in runs.size():
			var points := curve(runs[i][0], runs[i][1], runs[i][2], i * 1.9)
			draw_polyline(points, Color(0, 0, 0, 0.45), 7.0, true)
			draw_polyline(points, COLORS[i % COLORS.size()], 4.0, true)
			draw_polyline(points, Color(1, 1, 1, 0.22), 1.2, true)
