extends RefCounted
## 원본: Excavator-Simulation/site-prototype/scripts/menu_style.gd
## 역할: 메뉴 화면(로비·일시정지·설정) 공통 테마와 버튼.

const UiKit = preload("res://scripts/ui/ui_kit.gd")
const UiSound = preload("res://scripts/ui/ui_sound.gd")
const Rugged = preload("res://scripts/ui/rugged_surface.gd")
const CREAM := UiKit.INK
const GOLD := UiKit.GOLD
const MUTED := UiKit.SUB
const LEFT := 62.0

static func place_left(panel: Control, top: float) -> void:
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	panel.grow_horizontal = Control.GROW_DIRECTION_END
	panel.grow_vertical = Control.GROW_DIRECTION_END
	panel.offset_left = LEFT
	panel.offset_right = LEFT
	panel.offset_top = top
	panel.offset_bottom = top


static func menu_action(caption: String) -> Button:
	var button := Button.new()
	button.text = caption
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.custom_minimum_size = Vector2(350, 62)
	button.add_theme_font_override("font", UiKit.ui_font(true))
	button.add_theme_font_size_override("font_size", 20)
	bind_press_sound(button)
	return button


static func primary(button: Button) -> void:
	button.add_theme_stylebox_override("normal", Rugged.plate(GOLD, 26, 8, true))
	button.add_theme_stylebox_override("hover", Rugged.plate(GOLD.lightened(0.21), 26, 8, true))
	button.add_theme_stylebox_override("pressed", Rugged.plate(Color("#eeb141"), 26, 8, true))
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, Color("#130f08"))


static func place_center(panel: Control) -> void:
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH


static func add_scrim(screen: Control) -> void:
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.035, 0.045, 0.73)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


static func bind_press_sound(button: Button) -> void:
	button.pressed.connect(func() -> void:
		var host := button.get_node_or_null("/root/SceneFlow")
		if host:
			UiSound.play(host)
	)


static func add_backdrop(screen: Control) -> void:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.40, 0.66, 1.0])
	gradient.colors = PackedColorArray([Color("#101519"), Color(0.052, 0.068, 0.079, 0.95),
		Color(0.047, 0.064, 0.074, 0.54), Color(0.05, 0.07, 0.08, 0)])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 512
	texture.height = 8
	var shade := TextureRect.new()
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.texture = texture
	screen.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.anchor_right = 0.69


static func lobby_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font = UiKit.ui_font()
	theme.default_font_size = 17
	theme.set_color("font_color","Label",CREAM)
	for kind in ["Button","OptionButton"]:
		theme.set_color("font_color",kind,CREAM)
		theme.set_color("font_hover_color",kind,CREAM)
		theme.set_color("font_pressed_color",kind,Color("#15110b"))
		theme.set_color("font_focus_color",kind,CREAM)
		theme.set_color("font_disabled_color",kind,Color("#9da4a7"))
		theme.set_stylebox("normal",kind,Rugged.plate(Color("#3e474d"),22,8))
		theme.set_stylebox("hover",kind,Rugged.plate(Color("#59646a"),22,8))
		theme.set_stylebox("pressed",kind,Rugged.plate(GOLD,22,8,true))
		theme.set_stylebox("hover_pressed",kind,Rugged.plate(GOLD.lightened(0.16),22,8,true))
		theme.set_color("font_hover_pressed_color",kind,Color("#15110b"))
		theme.set_stylebox("disabled",kind,Rugged.plate(Color("#23282b"),22,8))
		var focus := surface(Color.TRANSPARENT,14,6,true)
		focus.draw_center = false
		focus.border_color = GOLD
		theme.set_stylebox("focus",kind,focus)
	theme.set_color("font_selected_color","TabContainer",CREAM)
	theme.set_color("font_unselected_color","TabContainer",MUTED)
	var active := surface(Color("#41484c"),18,10)
	active.border_width_bottom = 2
	active.border_color = GOLD
	theme.set_stylebox("tab_selected","TabContainer",active)
	theme.set_stylebox("tab_unselected","TabContainer",surface(Color("#252c31"),18,10))
	theme.set_stylebox("tab_hovered","TabContainer",surface(Color("#353d42"),18,10))
	theme.set_color("font_color","PopupMenu",CREAM)
	theme.set_stylebox("panel","PopupMenu",surface(Color("#252c31"),9,6,true))
	theme.set_stylebox("hover","PopupMenu",surface(Color("#424c52"),7,4))
	theme.set_stylebox("panel","ItemList",surface(Color("#11171a"),10,9,true))
	theme.set_stylebox("selected","ItemList",surface(Color("#55401c"),7,6))
	theme.set_stylebox("selected_focus","ItemList",surface(Color("#55401c"),7,6,true))
	theme.set_stylebox("slider", "HSlider", Rugged.slider_track(false))
	theme.set_stylebox("grabber_area", "HSlider", Rugged.slider_track(true))
	theme.set_stylebox("grabber_area_highlight", "HSlider", Rugged.slider_track(true))
	var grip := GradientTexture2D.new()
	grip.width = 16
	grip.height = 24
	grip.gradient = Gradient.new()
	grip.gradient.colors = PackedColorArray([Color("#d3dadd"), Color("#495258")])
	theme.set_icon("grabber", "HSlider", grip)
	theme.set_icon("grabber_highlight", "HSlider", grip)
	return theme


static func display_font(weight: int) -> SystemFont:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Bahnschrift","Segoe UI","Arial"])
	font.font_weight = weight
	font.fallbacks = [UiKit.ui_font(weight >= 600)]
	return font


static func surface(tint: Color, pad_x: int, pad_y: int, bordered := false) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = tint
	style.set_corner_radius_all(2)
	style.set_content_margin_all(pad_x)
	style.content_margin_top = pad_y
	style.content_margin_bottom = pad_y
	if bordered:
		style.set_border_width_all(1)
		style.border_color = Rugged.STEEL
	return style
