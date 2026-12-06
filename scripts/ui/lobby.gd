extends Control

const Style = preload("res://scripts/ui/menu_style.gd")
const Kit = preload("res://scripts/ui/ui_kit.gd")
const Rugged = preload("res://scripts/ui/rugged_surface.gd")
const Icons = preload("res://scripts/ui/control_icons.gd")
const Settings = preload("res://scripts/ui/lobby_settings.gd")
const Flow = preload("res://scripts/ui/scene_flow.gd")
const DrivePreview = preload("res://scenes/lobby_drive.tscn")
const DrivingHistory = preload("res://scripts/ui/driving_history.gd")
const ExcavatorSave = preload("res://excavator/scripts/site_save.gd")
const BRAND_BADGE = preload("res://assets/branding/ai-feedback.png")

const DIFFICULTIES := [
	["easy", "쉬움", "3인칭으로 시작 · F1 전환", "전체 HUD · 방향 경고", "간편 조작"],
	["normal", "보통", "1인칭으로 시작 · F1 전환", "계기 · 미니맵", "표준 조작 · 안전 절차"],
	["hard", "어려움", "운전석 1인칭", "실물 계기 · Tab 주문 확인", "운전석 조작 · 전체 안전 절차"],
]
const SCENARIOS := {"day_shift_01": "주간 시프트", "night_shift_01": "야간 시프트", "demo_short": "데모"}
const HARBOR_SCENARIOS := {"harbor_day": "주간 시프트", "harbor_night": "야간 시프트"}
const TUTORIAL_COLOR := Color("#327b72")
const EQUIPMENT_COLOR := Color("#3a627e")
const REPLAY_COLOR := Color("#635984")
const UTILITY_COLOR := Color("#4b555e")
const EXIT_COLOR := Color("#834d4b")

var menu: VBoxContainer
var start_button: Button
var tutorial_button: Button
var drawer: PanelContainer
var drawer_return_focus: Button
var settings: Settings
var list: ItemList
var play_button: Button
var scenario: OptionButton
var cards: ButtonGroup


func _ready() -> void:
	theme = Style.lobby_theme()
	Settings.load_and_apply(get_viewport())
	var fill := ColorRect.new()
	fill.color = Color("#101519")
	fill.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(fill)
	fill.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	if DisplayServer.get_name() != "headless":
		var drive := DrivePreview.instantiate() as Control
		add_child(drive)
		drive.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	Style.add_backdrop(self)

	menu = VBoxContainer.new()
	menu.add_theme_constant_override("separation", 9)
	add_child(menu)
	Style.place_left(menu, 0)
	menu.grow_vertical = Control.GROW_DIRECTION_BOTH
	var nameplate := PanelContainer.new()
	nameplate.custom_minimum_size.x = 408
	nameplate.add_theme_stylebox_override("panel", Rugged.plate(Color("#232b30"), 27, 22))
	menu.add_child(nameplate)
	var brand := HBoxContainer.new()
	brand.add_theme_constant_override("separation", 16)
	nameplate.add_child(brand)
	var badge := TextureRect.new()
	badge.texture = BRAND_BADGE
	badge.custom_minimum_size = Vector2(76, 76)
	badge.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	badge.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	badge.mouse_filter = MOUSE_FILTER_IGNORE
	brand.add_child(badge)
	var heading := Kit.label("AI피드백\n산업안전 장비 시뮬레이터", 25, Kit.INK, true)
	heading.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	brand.add_child(heading)
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 16
	menu.add_child(spacer)
	start_button = icon_action(menu, "지게차 시프트 시작", show_start, "fork", Kit.GOLD)
	Style.primary(start_button)
	for state in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
		start_button.add_theme_color_override(state, Color("#211807"))
	tutorial_button = icon_action(menu, "지게차 튜토리얼", show_tutorial, "manual", TUTORIAL_COLOR)
	icon_action(menu, "부두 하역장 탐방", SceneFlow.start_harbor, "map", EQUIPMENT_COLOR)
	icon_action(menu, "굴착기 모드", show_excavator, "excavator", EQUIPMENT_COLOR)
	icon_action(menu, "리플레이 보기", show_library, "replay", REPLAY_COLOR)
	icon_action(menu, "설정", show_settings, "gear", UTILITY_COLOR)
	icon_action(menu, "조작 데이터 공유", show_input_sharing, "sharing", UTILITY_COLOR)
	icon_action(menu, "종료", get_tree().quit, "power", EXIT_COLOR)
	start_button.grab_focus()
	add_lobby_readouts()

	settings = Settings.new()
	add_child(settings)
	Style.place_center(settings)
	settings.closed.connect(back_to_menu)
	settings.hide()
	if SceneFlow.replay_return == "history":
		SceneFlow.replay_return = "lobby"
		show_history(SceneFlow.last_replay_path)
	if get_tree().has_meta(ExcavatorSave.LOAD_ERROR_META):
		get_tree().remove_meta(ExcavatorSave.LOAD_ERROR_META)
		show_excavator("저장한 굴착 현장을 복원하지 못했습니다.")


func add_lobby_readouts() -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Rugged.plate(Color("#232b30"), 20, 18))
	panel.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(panel)
	panel.set_anchors_and_offsets_preset(PRESET_BOTTOM_RIGHT, PRESET_MODE_MINSIZE, 30)
	panel.grow_horizontal = GROW_DIRECTION_BEGIN
	panel.grow_vertical = GROW_DIRECTION_BEGIN
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 8)
	panel.add_child(content)
	content.add_child(Kit.label("지게차 기본 조작", 17, Kit.GOLD, true))
	var keys := HBoxContainer.new()
	keys.add_theme_constant_override("separation", 8)
	content.add_child(keys)
	for key in [["W / S", "가속·제동"], ["A / D", "조향"], ["R / F", "포크 승강"]]:
		var cap := PanelContainer.new()
		cap.add_theme_stylebox_override("panel", Kit.key_box(Color("#313a40"), Color("#677277")))
		keys.add_child(cap)
		cap.add_child(Kit.label("%s  %s" % key, 14, Kit.INK, true))


func action(parent: Control, caption: String, callback: Callable) -> Button:
	var button := Style.menu_action(caption)
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func icon_action(parent: Control, caption: String, callback: Callable, symbol: String, face: Color) -> Button:
	var button := action(parent, caption, callback)
	button.icon = Icons.symbol(symbol, Color.WHITE)
	button.add_theme_constant_override("icon_max_width", 26)
	button.add_theme_constant_override("h_separation", 14)
	button.add_theme_stylebox_override("normal", Rugged.plate(face, 26, 8))
	button.add_theme_stylebox_override("hover", Rugged.plate(face.lightened(0.12), 26, 8, true))
	button.add_theme_stylebox_override("pressed", Rugged.plate(face.darkened(0.12), 26, 8, true))
	button.add_theme_color_override("font_pressed_color", Kit.INK)
	var icon_color := face.lightened(0.67)
	for state in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
		button.add_theme_color_override(state, icon_color)
	return button


func open_drawer(title: String, return_focus: Button = null) -> VBoxContainer:
	drawer_return_focus = return_focus
	menu.hide()
	drawer = PanelContainer.new()
	drawer.add_theme_stylebox_override("panel", Rugged.plate(Color("#262e33"), 27, 22))
	add_child(drawer)
	Style.place_left(drawer, -245)
	drawer.position.x -= 20
	var slide := drawer.create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT).set_parallel()
	slide.tween_property(drawer, "position:x", Style.LEFT, 0.15)
	slide.tween_property(drawer, "modulate:a", 1.0, 0.15).from(0.6)
	var box := VBoxContainer.new()
	box.custom_minimum_size.x = 685
	box.add_theme_constant_override("separation", 13)
	drawer.add_child(box)
	box.add_child(Kit.label(title, 34, Kit.INK, true))
	box.add_child(Rugged.HazardStripe.new())
	return box


func show_tutorial() -> void:
	var box := open_drawer("튜토리얼 난이도 선택", tutorial_button)
	var easy := icon_action(box, "쉬움\n3인칭 시점 · 자동 시동 · 간편 조작",
		SceneFlow.start_tutorial.bind("easy"), "steer", TUTORIAL_COLOR)
	easy.custom_minimum_size.y = 94
	var normal := icon_action(box, "보통\n수동 조작 · 사고 상황 체험",
		SceneFlow.start_tutorial, "warn", EQUIPMENT_COLOR)
	normal.custom_minimum_size.y = 94
	icon_action(box, "뒤로", back_to_menu, "return", UTILITY_COLOR)
	easy.grab_focus()


func show_start() -> void:
	var box := open_drawer("시프트 시작")
	var selection := HBoxContainer.new()
	selection.add_theme_constant_override("separation", 14)
	box.add_child(selection)
	var map_panel := VBoxContainer.new()
	selection.add_child(map_panel)
	map_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_panel.add_child(Kit.label("맵", 18, Kit.SUB, true))
	var map_selector := OptionButton.new()
	map_selector.custom_minimum_size.y = 48
	map_selector.add_item("부두 하역장")
	map_selector.add_item("공장 하역장")
	map_panel.add_child(map_selector)
	var time_panel := VBoxContainer.new()
	selection.add_child(time_panel)
	time_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	time_panel.add_child(Kit.label("주야간", 18, Kit.SUB, true))
	scenario = OptionButton.new()
	scenario.custom_minimum_size.y = 48
	time_panel.add_child(scenario)
	map_selector.select(1 if GameConfig.scenario_id in SCENARIOS else 0)
	_fill_shift_options(map_selector.selected)
	map_selector.item_selected.connect(_fill_shift_options)
	box.add_child(Kit.label("난이도", 18, Kit.SUB, true))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	box.add_child(row)
	cards = ButtonGroup.new()
	for entry: Array in DIFFICULTIES:
		var button := Button.new()
		button.text = "%s\n\n%s\n%s\n%s" % [entry[1], entry[2], entry[3], entry[4]]
		button.custom_minimum_size = Vector2(220, 140)
		button.toggle_mode = true
		button.button_group = cards
		button.set_meta("difficulty", entry[0])
		Style.bind_press_sound(button)
		row.add_child(button)
		if entry[0] == GameConfig.difficulty:
			button.button_pressed = true
			button.grab_focus()
	Style.primary(action(box, "훈련 시작", start_shift))
	action(box, "뒤로", back_to_menu)


func _fill_shift_options(map_index: int) -> void:
	var old_id := str(scenario.get_selected_metadata()) if scenario.selected >= 0 else GameConfig.scenario_id
	var was_night := old_id in ["night_shift_01", "harbor_night"]
	var options := HARBOR_SCENARIOS if map_index == 0 else SCENARIOS
	scenario.clear()
	for id: String in options:
		scenario.add_item(options[id])
		scenario.set_item_metadata(scenario.item_count - 1, id)
		if old_id == id or (was_night and id in ["night_shift_01", "harbor_night"]):
			scenario.select(scenario.item_count - 1)


func start_shift() -> void:
	var selected := cards.get_pressed_button()
	GameConfig.set_difficulty(str(selected.get_meta("difficulty")) if selected else "normal")
	GameConfig.scenario_id = str(scenario.get_selected_metadata())
	SceneFlow.start_shift()


func show_excavator(load_error: String = "") -> void:
	var box := open_drawer("굴착기 모드")
	box.add_child(Kit.label("MX-22 굴착 현장", 20, Kit.GOLD, true))
	box.add_child(Kit.label("W A S D 주행 · Q / E 상부 회전 · Tab 조작 안내", 17, Kit.SUB))
	var start := action(box, "새 현장 시작", SceneFlow.start_excavator)
	Style.primary(start)
	start.grab_focus()
	var message := Kit.label(load_error, 17, Kit.GOLD)
	if FileAccess.file_exists(ExcavatorSave.PATH):
		var resume := action(box, "저장한 현장 이어하기", func() -> void:
			var snapshot := ExcavatorSave.read()
			if snapshot.is_empty():
				message.text = "저장한 굴착 현장을 읽지 못했습니다."
				message.show()
			else:
				SceneFlow.start_excavator(snapshot)
		)
		resume.grab_focus()
	box.add_child(message)
	message.visible = not load_error.is_empty()
	action(box, "뒤로", back_to_menu)


func show_library() -> void:
	var box := open_drawer("리플레이 보기")
	var entries := Flow.list_replays()
	list = ItemList.new()
	list.custom_minimum_size.y = 220
	box.add_child(list)
	var empty := Kit.label("저장된 기록이 없습니다. 예시 결과에서 재생 방법을 확인할 수 있습니다.", 17, Kit.SUB)
	box.add_child(empty)
	empty.visible = entries.is_empty()
	list.visible = not entries.is_empty()
	for entry: Dictionary in entries:
		var date := str(entry.started_at).replace("T", " ")
		var recorded_score := "%d점 %s" % [entry.score, entry.grade] if entry.score >= 0 else "점수 없음"
		var index := list.add_item("%s    %s    %s    %s" % [date, scenario_name(entry.scenario_id), difficulty_name(entry.difficulty), recorded_score])
		list.set_item_metadata(index, entry.path)
	play_button = action(box, "선택한 기록 재생", open_selected)
	play_button.visible = not entries.is_empty()
	list.item_activated.connect(func(_index: int) -> void: open_selected())
	action(box, "운전 통계", _history_from_library)
	var sample := action(box, "예시 결과 보기", SceneFlow.open_sample_results)
	action(box, "뒤로", back_to_menu)
	if entries.is_empty():
		sample.grab_focus()
	else:
		list.select(0)
		list.grab_focus()


func _history_from_library() -> void:
	var selected := list.get_selected_items()
	show_history(str(list.get_item_metadata(selected[0])) if not selected.is_empty() else "")


func show_history(preferred_path := "") -> void:
	if is_instance_valid(drawer):
		drawer.hide()
		drawer.queue_free()
	menu.hide()
	var history := DrivingHistory.new()
	drawer = history
	add_child(history)
	history.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	history.offset_left = 36
	history.offset_top = 30
	history.offset_right = -36
	history.offset_bottom = -30
	history.closed.connect(func() -> void:
		back_to_menu()
		show_library()
	)
	history.load_history(Flow.list_replays(), preferred_path)


func open_selected() -> void:
	var selection := list.get_selected_items()
	if not selection.is_empty():
		SceneFlow.open_replay(str(list.get_item_metadata(selection[0])), -1, "lobby")


func show_settings() -> void:
	menu.hide()
	settings.open_settings()


func show_input_sharing() -> void:
	var box := open_drawer("조작 데이터 공유")
	var notice := Kit.label("공유에 동의하면 플레이 중 장비 조작값, 무작위 설치·세션 ID, 장비 종류와 서버 수신 시간을 조작 통계 및 훈련 개선에 사용합니다. 서버 데이터는 30일 후 만료됩니다. 공유를 끄면 새 수집과 전송을 중단하고 기기에 남은 미전송 데이터를 삭제합니다.", 18, Kit.SUB)
	notice.custom_minimum_size.x = 500
	notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(notice)
	var status := Kit.label("", 17, Kit.GOLD)
	var toggle := CheckButton.new()
	toggle.text = "조작 데이터 공유에 동의합니다"
	toggle.button_pressed = InputTelemetry.enabled
	toggle.toggled.connect(func(value: bool) -> void:
		var saved := InputTelemetry.set_sharing(value)
		toggle.set_pressed_no_signal(InputTelemetry.enabled)
		status.text = "설정을 저장했습니다." if saved else "설정을 저장할 수 없습니다."
	)
	box.add_child(toggle)
	box.add_child(status)
	action(box, "돌아가기", back_to_menu)


func back_to_menu() -> void:
	if is_instance_valid(drawer):
		drawer.queue_free()
		drawer = null
	settings.hide()
	menu.show()
	var focus := drawer_return_focus if is_instance_valid(drawer_return_focus) else start_button
	drawer_return_focus = null
	focus.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if not menu.visible and event.is_action_pressed("ui_cancel"):
		back_to_menu()
		get_viewport().set_input_as_handled()


static func scenario_name(id: String) -> String:
	if HARBOR_SCENARIOS.has(id):
		return "부두 · %s" % HARBOR_SCENARIOS[id]
	return SCENARIOS.get(id, id)


static func difficulty_name(id: String) -> String:
	for entry in DIFFICULTIES:
		if entry[0] == id:
			return entry[1]
	return id
