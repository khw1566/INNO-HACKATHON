extends CanvasLayer

signal opening
signal closed

const Catalog = preload("res://excavator/skill-tree/skill_catalog.gd")
const Style = preload("res://excavator/scripts/menu_style.gd")
const TOGGLE_KEY := KEY_K
const INK := Color("#171e19")
const PANEL := Color("#222c24")
const SOFT_GOLD := Color("#cfb781")

var launch_button: Button
var overlay: Control
var close_button: Button
var branch_row: HBoxContainer
var group_row: HBoxContainer
var item_scroll: ScrollContainer
var item_list: VBoxContainer
var item_buttons := ButtonGroup.new()
var detail_title: Label
var detail_effect: Label
var detail_connection: Label
var prerequisite: Label
var branch := 0
var equipment_group := 0
var selected := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 7
	var screen := Control.new()
	screen.theme = Style.lobby_theme()
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	launch_button = Button.new()
	launch_button.name = "SkillTreeButton"
	launch_button.text = "스킬트리  [K]"
	launch_button.tooltip_text = "장비, 기술, 자동화의 효과와 연계 조건을 봅니다."
	screen.add_child(launch_button)
	launch_button.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	launch_button.offset_left = -76
	launch_button.offset_right = 76
	launch_button.offset_top = 20
	launch_button.offset_bottom = 62
	launch_button.pressed.connect(open)
	build_overlay(screen)
	refresh()


func build_overlay(screen: Control) -> void:
	overlay = Control.new()
	overlay.name = "SkillTreeOverlay"
	screen.add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.color = Color(0.026, 0.04, 0.031, 0.74)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Style.surface(INK, 26, 22, true))
	overlay.add_child(panel)
	panel.set_anchor_and_offset(SIDE_RIGHT, 0.85, 0)
	panel.set_anchor_and_offset(SIDE_BOTTOM, 0.89, 0)
	panel.set_anchor_and_offset(SIDE_LEFT, 0.15, 0)
	panel.set_anchor_and_offset(SIDE_TOP, 0.11, 0)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 14)
	panel.add_child(content)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	content.add_child(header)
	var heading := label("스킬트리", 34)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(heading)
	close_button = Button.new()
	close_button.text = "닫기  [Esc]"
	close_button.tooltip_text = "스킬트리를 닫고 현장으로 돌아갑니다."
	close_button.pressed.connect(close)
	header.add_child(close_button)

	branch_row = HBoxContainer.new()
	branch_row.add_theme_constant_override("separation", 8)
	content.add_child(branch_row)
	var branch_buttons := ButtonGroup.new()
	for i in Catalog.BRANCHES.size():
		var button := tab(branch_row, branch_buttons, Catalog.BRANCHES[i], select_branch.bind(i))
		button.tooltip_text = Catalog.BRANCH_HELP[i]
		button.set_pressed_no_signal(i == branch)

	group_row = HBoxContainer.new()
	group_row.add_theme_constant_override("separation", 8)
	content.add_child(group_row)
	var group_buttons := ButtonGroup.new()
	for i in Catalog.EQUIPMENT.size():
		var button := tab(group_row, group_buttons, Catalog.EQUIPMENT[i], select_group.bind(i))
		button.set_pressed_no_signal(i == equipment_group)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 14)
	content.add_child(body)

	var sidebar := PanelContainer.new()
	sidebar.custom_minimum_size.x = 305
	sidebar.add_theme_stylebox_override("panel", Style.surface(PANEL, 12, 12))
	body.add_child(sidebar)
	item_scroll = ScrollContainer.new()
	item_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	item_scroll.follow_focus = true
	sidebar.add_child(item_scroll)
	item_list = VBoxContainer.new()
	item_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	item_list.add_theme_constant_override("separation", 7)
	item_scroll.add_child(item_list)

	var detail := PanelContainer.new()
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.add_theme_stylebox_override("panel", Style.surface(PANEL, 26, 22))
	body.add_child(detail)
	var detail_scroll := ScrollContainer.new()
	detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	detail.add_child(detail_scroll)
	var detail_text := VBoxContainer.new()
	detail_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_text.add_theme_constant_override("separation", 12)
	detail_scroll.add_child(detail_text)
	detail_title = label("", 28)
	detail_effect = label("", 19)
	prerequisite = label("", 16, Style.GOLD)
	detail_connection = label("", 18, Style.MUTED)
	for entry in [detail_title, detail_effect, prerequisite, label("연계 활용", 16, SOFT_GOLD), detail_connection]:
		entry.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		detail_text.add_child(entry)
	content.add_child(label("효과와 해금 조건을 살펴보는 계획 화면", 15, Style.MUTED))
	overlay.hide()


func label(caption: String, font_size: int, color: Color = Style.CREAM) -> Label:
	var text := Label.new()
	text.text = caption
	text.add_theme_font_size_override("font_size", font_size)
	text.add_theme_color_override("font_color", color)
	return text


func tab(row: HBoxContainer, group: ButtonGroup, caption: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size.y = 43
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.toggle_mode = true
	button.button_group = group
	button.pressed.connect(callback)
	row.add_child(button)
	return button


func select_branch(index: int) -> void:
	if branch == index:
		return
	branch = index
	selected = 0
	refresh()


func select_group(index: int) -> void:
	if equipment_group == index:
		return
	equipment_group = index
	selected = 0
	refresh()


func entries() -> Array:
	var group: String = Catalog.EQUIPMENT[equipment_group] if branch == 0 else Catalog.BRANCHES[branch]
	return Catalog.GROUPS[group]


func refresh() -> void:
	group_row.visible = branch == 0
	for child in item_list.get_children():
		item_list.remove_child(child)
		child.queue_free()
	item_scroll.scroll_vertical = 0
	var items := entries()
	for i in items.size():
		var item: Array = items[i]
		if branch == 2 and i > 0:
			var arrow := label("↓", 16, SOFT_GOLD)
			arrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			item_list.add_child(arrow)
		var button := Button.new()
		button.text = "%02d   %s" % [i + 1, item[0]] if branch == 2 else item[0]
		button.tooltip_text = item[1]
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size.y = 45
		button.toggle_mode = true
		button.button_group = item_buttons
		button.pressed.connect(show_entry.bind(i))
		item_list.add_child(button)
		button.set_pressed_no_signal(i == selected)
	show_entry(selected)


func show_entry(index: int) -> void:
	selected = index
	var items := entries()
	var item: Array = items[index]
	detail_title.text = item[0]
	detail_effect.text = item[1]
	detail_connection.text = item[2]
	prerequisite.visible = branch == 2
	if branch == 2:
		prerequisite.text = "시작 단계" if index == 0 else "선행 단계 · %s" % items[index - 1][0]


func open() -> void:
	if get_tree().paused:
		return
	opening.emit()
	get_tree().paused = true
	launch_button.hide()
	overlay.show()
	close_button.grab_focus()


func close() -> void:
	overlay.hide()
	get_tree().paused = false
	launch_button.show()
	closed.emit()


func _input(event: InputEvent) -> void:
	if overlay.visible and not event.is_echo() and (event.is_action_pressed("ui_cancel") or is_toggle(event)):
		get_viewport().set_input_as_handled()
		close()


func _unhandled_key_input(event: InputEvent) -> void:
	if not get_tree().paused and is_toggle(event):
		get_viewport().set_input_as_handled()
		open()


func is_toggle(event: InputEvent) -> bool:
	return event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == TOGGLE_KEY
