extends Control

const Kit = preload("res://scripts/ui/ui_kit.gd")

var duration_ticks := 1
var markers: Array[Dictionary] = []


func set_markers(entries: Array[Dictionary], total: int) -> void:
	markers = entries
	duration_ticks = maxi(1, total)
	queue_redraw()


func _draw() -> void:
	draw_line(Vector2(9, size.y - 2), Vector2(size.x - 9, size.y - 2), Color("#626b5e"), 2)
	for entry in markers:
		var x := lerpf(9, size.x - 9, clampf(float(entry.get("tick", 0)) / duration_ticks, 0.0, 1.0))
		var color: Color = entry.get("color", Kit.severity_color(str(entry.get("severity", "info"))))
		var top := Vector2(x, 4)
		draw_line(top + Vector2(0, 6), Vector2(x, size.y - 2), color, 2)
		draw_colored_polygon(PackedVector2Array([
			top + Vector2(-5, 0), top + Vector2(5, 0), top + Vector2(0, 8),
		]), color)
