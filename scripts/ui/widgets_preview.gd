extends Control

const Kit = preload("res://scripts/ui/ui_kit.gd")
const Devices = preload("res://scripts/ui/device_widgets.gd")
const Review = preload("res://scripts/ui/results.gd")


func _ready() -> void:
	var box := Review.page(self, Color("#151d17"))
	box.add_child(Kit.label("계기 위젯 미리보기", 42, Kit.INK, true))
	var columns := GridContainer.new()
	columns.columns = 3
	columns.add_theme_constant_override("h_separation", 16)
	columns.add_theme_constant_override("v_separation", 16)
	box.add_child(columns)
	var display := Devices.SegDisplay.new().configure("88.8", Vector2(31, 55))
	display.set_text("14.2")
	var lcd := Kit.lcd(10, 8)
	lcd.add_child(display)
	add_widget(columns, "7세그먼트", lcd)
	var bars := Devices.CellBar.new().configure(8, Vector2(175, 28))
	bars.set_fraction(0.72)
	add_widget(columns, "막대 게이지", bars)
	add_widget(columns, "원형 계기", Devices.Dial.new(), Vector2(156, 156))
	var half := Devices.HalfGauge.new().configure("tilt", 0.72)
	half.set_value(0.58)
	add_widget(columns, "반원 계기", half, Vector2(132, 84))
	var lamp := Devices.Lamp.new().configure("beacon")
	lamp.set_level(1)
	add_widget(columns, "경고 램프", lamp, Vector2(64, 64))
	add_widget(columns, "액정 표면", Devices.LcdGlass.new(), Vector2(156, 76))


func add_widget(parent: Control, caption: String, widget: Control, minimum := Vector2.ZERO) -> void:
	var panel := Review.section(parent, caption)
	(panel.get_parent() as Control).custom_minimum_size = Vector2(240, 238)
	widget.custom_minimum_size = minimum
	widget.size_flags_horizontal = SIZE_SHRINK_CENTER
	widget.size_flags_vertical = SIZE_EXPAND | SIZE_SHRINK_CENTER
	panel.add_child(widget)
