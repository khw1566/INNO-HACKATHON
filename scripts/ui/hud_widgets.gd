extends RefCounted
## 지게차 HUD 전용 위젯: 측면 실루엣(포크 높이·틸트·화물), 전도 위험 막대, 원형 속도계,
## F/N/R 셀렉터 램프, 위험 비네트(방향 화살표). device_widgets.gd와 같은 _draw 방식.

const UiKit = preload("res://scripts/ui/ui_kit.gd")

const BODY_COLOR := Color("#e2a83b")
const BODY_EDGE := Color("#2a2418")
const MAST_COLOR := Color("#c9a25c")
const FORK_COLOR := Color("#ded6bd")


## 지게차 측면 실루엣. 포크 높이(m)를 display_max_m 기준 비율로 그린다(표시 범위일 뿐, 높이 값은 VehicleState).
class ForkliftSide extends Control:
	var fork_height := 0.0
	var tilt := 0.0
	var loaded := false
	var display_max_m := 2.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(150, 96)

	func set_pose(height_m: float, tilt_ratio: float, has_load: bool) -> void:
		if absf(height_m - fork_height) > 0.002 or absf(tilt_ratio - tilt) > 0.002 or has_load != loaded:
			fork_height = height_m
			tilt = tilt_ratio
			loaded = has_load
			queue_redraw()

	func _draw() -> void:
		var s := size.y / 96.0
		var ground := size.y - 4.0 * s
		# 지면
		draw_line(Vector2(0, ground), Vector2(size.x, ground), Color("#526066"), 2.0)
		# 차체(왼쪽 카운터웨이트 → 오른쪽 마스트)
		var ox := 8.0 * s
		var body := PackedVector2Array([Vector2(ox, ground - 34 * s), Vector2(ox + 18 * s, ground - 34 * s),
			Vector2(ox + 22 * s, ground - 40 * s), Vector2(ox + 70 * s, ground - 40 * s), Vector2(ox + 80 * s, ground - 32 * s),
			Vector2(ox + 80 * s, ground - 12 * s), Vector2(ox + 4 * s, ground - 12 * s), Vector2(ox, ground - 18 * s)])
		draw_colored_polygon(body, Color("#a7b4b8"))
		# 오버헤드 가드
		var guard := PackedVector2Array([Vector2(ox + 26 * s, ground - 40 * s), Vector2(ox + 26 * s, ground - 74 * s),
			Vector2(ox + 62 * s, ground - 74 * s), Vector2(ox + 70 * s, ground - 40 * s)])
		draw_polyline(guard, Color("#a7b4b8"), 3.0 * s)
		# 바퀴
		for w in [[ox + 18 * s, 9.0], [ox + 64 * s, 11.0]]:
			draw_circle(Vector2(w[0], ground - w[1] * s), w[1] * s, Color("#a7b4b8"))
			draw_circle(Vector2(w[0], ground - w[1] * s), w[1] * s * 0.4, UiKit.LCD)
		# 마스트: 아래 힌지 기준으로 tilt(+후경 = 왼쪽으로 기움) 최대 6°
		var hinge := Vector2(ox + 86 * s, ground - 8 * s)
		var lean := deg_to_rad(-6.0 * tilt)
		var up := Vector2(sin(lean), -cos(lean))
		var mast_h := 80.0 * s
		draw_line(hinge, hinge + up * mast_h, Color("#a7b4b8"), 5.0 * s)
		# 포크: 높이 비율
		var frac := clampf(fork_height / maxf(display_max_m, 0.1), 0.0, 1.0)
		var carriage := hinge + up * (frac * (mast_h - 14.0 * s) + 2.0 * s)
		var right := Vector2(cos(lean), sin(lean))
		draw_line(carriage, carriage + up * 12.0 * s, Color("#a7b4b8"), 4.0 * s)
		draw_line(carriage + right * 2.0 * s, carriage + right * 44.0 * s, Color("#a7b4b8"), 3.0 * s)
		if loaded:
			var box := Rect2(carriage + right * 6.0 * s + up * 20.0 * s, Vector2(36 * s, 18 * s))
			draw_rect(box, Color("#806947"))
			draw_rect(box, Color("#a7b4b8"), false, 1.5)
		# 높이 눈금(0.5 m 간격)
		var m := 0.0
		while m <= display_max_m + 0.001:
			var y := hinge.y - (m / display_max_m) * (mast_h - 14.0 * s) - 2.0 * s
			draw_line(Vector2(size.x - 8 * s, y), Vector2(size.x - 2 * s, y), Color("#526066"), 1.0)
			m += 0.5


## 전도 위험 막대: 0..1, 초록 → 호박 → 빨강. emphasis면 0.7 이상에서 깜박인다.
class TipMeter extends Control:
	var value := 0.0
	var emphasis := false
	var blink := 0.0
	const CELLS := 14

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(150, 16)

	func set_value(v: float) -> void:
		v = clampf(v, 0.0, 1.0)
		if absf(v - value) > 0.001:
			value = v
			queue_redraw()

	func _process(delta: float) -> void:
		if emphasis and value >= 0.7:
			blink += delta
			queue_redraw()

	static func color_at(f: float) -> Color:
		if f < 0.5:
			return UiKit.OK
		if f < 0.7:
			return UiKit.WARN
		return UiKit.BAD

	func _draw() -> void:
		var gap := 2.0
		var w := (size.x - gap * (CELLS - 1)) / CELLS
		var lit := int(ceil(value * CELLS - 0.0001))
		var flash := emphasis and value >= 0.7 and fmod(blink, 0.6) < 0.3
		for i in CELLS:
			var f := float(i + 1) / CELLS
			var c := color_at(f)
			var rect := Rect2(i * (w + gap), 0, w, size.y)
			draw_rect(rect, Color("#14181a"))
			if i < lit:
				draw_rect(rect.grow(-1.5), c.lightened(0.25) if flash else c)
			else:
				draw_rect(rect.grow(-1.5), Color(c, 0.14))


## 원형 속도계(0..max_kmh). 바늘은 절댓값, 후진이면 'R' 표시.
class Speedometer extends Control:
	var speed := 0.0
	var shown := 0.0
	var max_kmh := 20.0
	var limit_kmh := 10.0
	var font: Font

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(168, 168)
		font = UiKit.ui_font(true)

	func set_speed(kmh: float) -> void:
		speed = kmh

	func _process(delta: float) -> void:
		if absf(absf(speed) - shown) > 0.01:
			shown = lerpf(shown, absf(speed), minf(1.0, delta * 8.0))
			queue_redraw()

	func angle_for(kmh: float) -> float:
		return deg_to_rad(135.0) + deg_to_rad(270.0) * clampf(kmh / max_kmh, 0.0, 1.0)

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5
		draw_circle(c + Vector2(0, 4), r, Color(0, 0, 0, 0.3), true, -1.0, true)
		draw_circle(c, r, Color("#15191a"), true, -1.0, true)
		for k in 6:
			draw_arc(c, r - 3.0 - k * 1.5, 0, TAU, 64, Color("#d3d8d2").lerp(Color("#6f7772"), k / 5.0), 1.6, true)
		draw_circle(c, r - 12.0, Color("#222a2d"), true, -1.0, true)
		draw_arc(c, r - 20.0, angle_for(limit_kmh), angle_for(max_kmh), 24, UiKit.BAD, 4.0, true)
		var step := 1
		for i in range(0, int(max_kmh) + 1, step):
			var a := angle_for(float(i))
			var dir := Vector2.from_angle(a)
			var major := i % 5 == 0
			draw_line(c + dir * (r - 16.0), c + dir * (r - (28.0 if major else 22.0)), Color(UiKit.LCD_INK, 0.95 if major else 0.48), 2.0 if major else 1.0, true)
			if major:
				var txt := str(i)
				var at := c + dir * (r - 40.0) - Vector2(font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x * 0.5, -5)
				draw_string(font, at, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UiKit.LCD_INK)
		draw_string(font, c + Vector2(-16, r * 0.45), "km/h", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UiKit.SUB)
		var tip := c + Vector2.from_angle(angle_for(shown)) * (r - 22.0)
		draw_line(c, tip + Vector2(1, 2), Color(0, 0, 0, 0.5), 4.0, true)
		draw_line(c, tip, Color("#ff9e46"), 3.0, true)
		draw_circle(c, 7.0, Color("#0c0f10"), true, -1.0, true)
		draw_circle(c, 4.5, Color("#a7aea8"), true, -1.0, true)


## F/N/R 셀렉터 램프. direction: 1=F, 0=N, -1=R.
class DirLamps extends Control:
	const LETTERS := ["F", "N", "R"]
	const CAPTIONS := ["전진", "중립", "후진"]
	const COLORS := [UiKit.OK, UiKit.LCD_INK, UiKit.BAD]

	var direction := 0
	var font := UiKit.ui_font(true)
	var show_captions := true

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(204, 48)
		resized.connect(queue_redraw)

	func set_direction(d: int) -> void:
		if d != direction:
			direction = d
			queue_redraw()

	func _draw() -> void:
		var cell_width := size.x / 3.0
		for i in 3:
			var cell := Rect2(i * cell_width + 2.0, 2.0, cell_width - 4.0, size.y - 4.0)
			var on := 1 - i == direction
			var tint: Color = COLORS[i] if on else UiKit.SUB
			draw_rect(cell, UiKit.LCD.lerp(tint, 0.19) if on else UiKit.LCD)
			draw_rect(cell, tint if on else UiKit.LCD_BEZEL, false, 2.0 if on else 1.0)
			if on:
				draw_circle(cell.position + Vector2(8, 8), 2.5, tint, true, -1.0, true)
			var baseline := 25.0 if show_captions else cell.get_center().y + 10.0
			draw_string(font, Vector2(cell.position.x, baseline), LETTERS[i],
				HORIZONTAL_ALIGNMENT_CENTER, cell.size.x, 24 if show_captions else 34, tint)
			if show_captions:
				draw_string(font, Vector2(cell.position.x, 40), CAPTIONS[i],
					HORIZONTAL_ALIGNMENT_CENTER, cell.size.x, 11, tint)


## 쉬움 난이도 위험 비네트: 화면 테두리 붉은 띠 + 위험 방향 화살표. bearing은 차량 기준 각도(0 = 정면, + = 오른쪽).
class HazardVignette extends Control:
	var strength := 0.0
	var bearing := 0.0
	var has_bearing := false
	var pulse := 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func set_alert(value: float, bearing_rad: float, with_bearing: bool) -> void:
		strength = clampf(value, 0.0, 1.0)
		bearing = bearing_rad
		has_bearing = with_bearing
		queue_redraw()

	func _process(delta: float) -> void:
		if strength > 0.0:
			pulse += delta
			queue_redraw()

	func _draw() -> void:
		if strength <= 0.0:
			return
		var a := strength * (0.55 + 0.25 * sin(pulse * 7.0))
		var band := 46.0
		for k in 6:
			var t := float(k) / 6.0
			var col := Color(UiKit.BAD, a * (1.0 - t) * 0.35)
			var g := band * t
			draw_rect(Rect2(0, 0, size.x, band - g), col)
			draw_rect(Rect2(0, size.y - band + g, size.x, band - g), col)
			draw_rect(Rect2(0, 0, band - g, size.y), col)
			draw_rect(Rect2(size.x - band + g, 0, band - g, size.y), col)
		if has_bearing:
			# 화면 가운데 기준 타원 위 화살표. 위 = 정면.
			var c := size * 0.5
			var dir := Vector2(sin(bearing), -cos(bearing))
			var at := c + Vector2(dir.x * size.x * 0.40, dir.y * size.y * 0.38)
			var side := Vector2(-dir.y, dir.x)
			var arc := PackedVector2Array()
			for step in range(-10, 11):
				var t := step / 10.0
				arc.append(at + side * (t * 70.0) - dir * (t * t * 21.0))
			draw_polyline(arc, Color(UiKit.BAD, a * 0.30), 16.0, true)
			draw_polyline(arc, Color(UiKit.BAD, a * 0.60), 7.0, true)
			draw_polyline(arc, Color("#ff8171", a), 2.0, true)
			var tri := PackedVector2Array([at + dir * 26.0, at + dir * 8.0 + side * 11.0, at + dir * 8.0 - side * 11.0])
			draw_colored_polygon(tri, Color(UiKit.BAD, minf(1.0, a + 0.35)))
			draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), Color(0, 0, 0, 0.6), 2.0, true)
const INTERLOCK_TEXT := {
	"not_seated": "운전석에 앉으세요",
	"no_engine": "시동을 거세요 (K)",
	"seat_belt": "안전벨트를 매세요",
	"neutral": "전진 또는 후진을 선택하세요",
	"parking_brake": "주차 브레이크를 푸세요",
	"direction_change_moving": "정지한 뒤 방향을 바꾸세요",
	"tipped_over": "전도로 주행이 차단됐습니다",
}


static func drive_status(st: Contracts.VehicleState) -> String:
	var reason := st.interlock_reason
	if not reason.is_empty() and reason != "no_engine":
		return INTERLOCK_TEXT.get(reason, reason)
	if not st.engine_running:
		if st.direction != Contracts.DIR_NEUTRAL:
			return "시동 전 중립으로 바꾸세요"
		if not st.parking_brake:
			return "시동 전 주차 브레이크를 거세요"
		return INTERLOCK_TEXT["no_engine"]
	return "주행 중" if absf(st.speed_kmh) > 0.5 else "출발 가능"


static func drive_color(st: Contracts.VehicleState) -> Color:
	if st.interlock_reason == "tipped_over":
		return UiKit.BAD
	return UiKit.OK if st.engine_running and st.interlock_reason.is_empty() else UiKit.LCD_INK
