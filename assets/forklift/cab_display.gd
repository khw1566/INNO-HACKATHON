extends Control
## 운전석 LCD의 렌더 텍스처에 그리는 차량 계기.

const UiKit := preload("res://scripts/ui/ui_kit.gd")
const HW := preload("res://scripts/ui/hud_widgets.gd")
const W := preload("res://scripts/ui/device_widgets.gd")
const RESOLUTION := Vector2i(448, 168)

var direction_lamps: HW.DirLamps
var speed: W.SegDisplay
var font := UiKit.ui_font(true)
var readings: Dictionary = {}


func _ready() -> void:
	size = Vector2(RESOLUTION)
	speed = W.SegDisplay.new().configure("88.8", Vector2(35, 52))
	speed.position = Vector2(14, 15)
	speed.size = speed.get_minimum_size()
	add_child(speed)
	direction_lamps = HW.DirLamps.new()
	direction_lamps.show_captions = false
	direction_lamps.position = Vector2(210, 13)
	direction_lamps.size = Vector2(224, 52)
	add_child(direction_lamps)


func update_from_state(st: Contracts.VehicleState) -> bool:
	var next := {
		"speed": "%.1f" % absf(st.speed_kmh),
		"direction": st.direction,
		"gear": st.gear,
		"fork_height": "%.2f" % maxf(0.0, st.fork_tip_height - st.transform.origin.y),
		"engine": st.engine_running,
		"parking": st.parking_brake,
		"belt": st.seat_belt,
		"status": HW.drive_status(st),
		"status_color": HW.drive_color(st),
	}
	if readings == next:
		return false
	readings = next
	speed.set_text(readings.speed)
	direction_lamps.set_direction(readings.direction)
	queue_redraw()
	return true


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), UiKit.LCD)
	draw_rect(Rect2(Vector2(1, 1), size - Vector2(2, 2)), UiKit.LCD_BEZEL, false, 2.0)
	if readings.is_empty():
		return
	draw_string(font, Vector2(151, 61), "km/h", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, UiKit.SUB)
	draw_string(font, Vector2(16, 104), "%d단   포크 %s m" % [readings.gear, readings.fork_height],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 23, UiKit.LCD_INK)
	draw_indicator(Vector2(223, 94), "시동", readings.engine, UiKit.OK)
	draw_indicator(Vector2(290, 94), "주차", readings.parking, UiKit.LCD_INK)
	draw_indicator(Vector2(359, 94), "벨트", readings.belt, UiKit.OK)
	var tint: Color = readings.status_color
	draw_rect(Rect2(12, 120, 424, 36), UiKit.LCD.lerp(tint, 0.1))
	draw_rect(Rect2(12, 120, 4, 36), tint)
	draw_string(font, Vector2(22, 146), readings.status, HORIZONTAL_ALIGNMENT_LEFT, 404, 24, tint)


func draw_indicator(center: Vector2, title: String, active: bool, tint: Color) -> void:
	draw_circle(center, 5.0, tint if active else UiKit.LCD_BEZEL, true, -1.0, true)
	draw_string(font, center + Vector2(10, 7), title, HORIZONTAL_ALIGNMENT_LEFT,
		-1, 19, tint if active else UiKit.SUB)
