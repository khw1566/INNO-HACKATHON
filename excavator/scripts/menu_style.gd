extends RefCounted

const CREAM := Color("#f6efdc")
const GOLD := Color("#edbd77")
const MUTED := Color("#bdbfb0")

static func place_left(panel: Control, top: float) -> void:
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	panel.grow_horizontal = Control.GROW_DIRECTION_END
	panel.grow_vertical = Control.GROW_DIRECTION_END
	panel.offset_left = 86
	panel.offset_right = 86
	panel.offset_top = top
	panel.offset_bottom = top


static func menu_action(caption: String) -> Button:
	var button := Button.new()
	button.text = caption
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.custom_minimum_size = Vector2(318,49)
	button.add_theme_font_size_override("font_size",19)
	return button


static func add_backdrop(screen: Control) -> void:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0,0.40,0.72,1.0])
	gradient.colors = PackedColorArray([Color("#151d17"),Color(0.083,0.111,0.086,0.94),
		Color(0.091,0.122,0.103,0.44),Color(0.10,0.13,0.11,0.0)])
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
	shade.anchor_right = 0.64


static func lobby_theme() -> Theme:
	var theme := Theme.new()
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Malgun Gothic","맑은 고딕","Noto Sans CJK KR","Arial"])
	theme.default_font = font
	theme.default_font_size = 17
	theme.set_color("font_color","Label",CREAM)
	for kind in ["Button","OptionButton"]:
		theme.set_color("font_color",kind,CREAM)
		theme.set_color("font_hover_color",kind,CREAM)
		theme.set_color("font_pressed_color",kind,CREAM)
		theme.set_color("font_disabled_color",kind,Color("#a7ab9d"))
		theme.set_stylebox("normal",kind,surface(Color(0.17,0.21,0.17,0.84),14,6))
		theme.set_stylebox("hover",kind,surface(Color("#414a38"),14,6,true))
		theme.set_stylebox("pressed",kind,surface(Color("#53523b"),14,6,true))
		theme.set_stylebox("disabled",kind,surface(Color(0.18,0.21,0.17,0.46),14,6))
		var focus := surface(Color.TRANSPARENT,14,6,true)
		focus.draw_center = false
		focus.border_color = GOLD
		theme.set_stylebox("focus",kind,focus)
	theme.set_color("font_selected_color","TabContainer",CREAM)
	theme.set_color("font_unselected_color","TabContainer",MUTED)
	var active := surface(Color("#3b4433"),12,8)
	active.border_width_bottom = 2
	active.border_color = GOLD
	theme.set_stylebox("tab_selected","TabContainer",active)
	theme.set_stylebox("tab_unselected","TabContainer",surface(Color("#232e25"),12,8))
	theme.set_stylebox("tab_hovered","TabContainer",surface(Color("#323c30"),12,8))
	theme.set_color("font_color","PopupMenu",CREAM)
	theme.set_stylebox("panel","PopupMenu",surface(Color("#252e24"),9,6,true))
	theme.set_stylebox("hover","PopupMenu",surface(Color("#47513d"),7,4))
	return theme


static func display_font(weight: int) -> SystemFont:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Bahnschrift","Segoe UI","Arial"])
	font.font_weight = weight
	return font


static func surface(tint: Color, pad_x: int, pad_y: int, bordered := false) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = tint
	style.set_corner_radius_all(5)
	style.set_content_margin_all(pad_x)
	style.content_margin_top = pad_y
	style.content_margin_bottom = pad_y
	if bordered:
		style.set_border_width_all(1)
		style.border_color = Color(0.88,0.75,0.50,0.60)
	return style
