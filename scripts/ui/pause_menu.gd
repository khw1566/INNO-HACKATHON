extends CanvasLayer
## 원본: Excavator-Simulation/site-prototype/scripts/pause_menu.gd
## 일시정지(Esc): 계속하기, 설정, 시프트 다시 시작, 로비로(확인 대화상자).
## 열리면 SimClock.paused와 get_tree().paused를 함께 건다. HUD가 자식으로 붙인다.

signal resumed

const Style = preload("res://scripts/ui/menu_style.gd")
const Settings = preload("res://scripts/ui/lobby_settings.gd")
const SceneFlowScript = preload("res://scripts/ui/scene_flow.gd")

var menu: VBoxContainer
var settings: Settings
var resume_button: Button
var settings_button: Button
var restart_button: Button
var lobby_button: Button
var confirmation: ConfirmationDialog
var pending := ""  # "restart" | "lobby"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 8
	hide()
	var screen := Control.new()
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.theme = Style.lobby_theme()
	add_child(screen)
	Style.add_backdrop(screen)
	menu = VBoxContainer.new()
	menu.add_theme_constant_override("separation", 7)
	screen.add_child(menu)
	Style.place_left(menu, -212)
	var heading := Label.new()
	heading.text = "일시정지"
	heading.add_theme_color_override("font_color", Style.CREAM)
	heading.add_theme_font_size_override("font_size", 46)
	menu.add_child(heading)
	var gap := Control.new()
	gap.custom_minimum_size.y = 12
	menu.add_child(gap)
	resume_button = add_action("계속하기", resume)
	settings_button = add_action("설정", open_settings)
	restart_button = add_action("시프트 다시 시작", confirm.bind("restart"))
	lobby_button = add_action("로비로 나가기", confirm.bind("lobby"))

	settings = Settings.new()
	settings.in_game = true
	settings.add_theme_stylebox_override("panel", Style.surface(Color(0.080, 0.102, 0.088, 0.966), 25, 21, true))
	screen.add_child(settings)
	Style.place_left(settings, -242)
	settings.hide()
	settings.closed.connect(close_settings)

	confirmation = ConfirmationDialog.new()
	confirmation.theme = screen.theme
	confirmation.cancel_button_text = "취소"
	confirmation.confirmed.connect(leave)
	add_child(confirmation)


func add_action(caption: String, action: Callable) -> Button:
	var button := Style.menu_action(caption)
	button.pressed.connect(action)
	menu.add_child(button)
	return button


func open() -> void:
	settings.hide()
	menu.show()
	show()
	set_paused(true)
	resume_button.grab_focus()


func resume() -> void:
	hide()
	set_paused(false)
	resumed.emit()


func set_paused(on: bool) -> void:
	get_tree().paused = on
	SimClock.paused = on


func open_settings() -> void:
	menu.hide()
	settings.open_settings()


func close_settings() -> void:
	settings.hide()
	menu.show()
	settings_button.grab_focus()


func confirm(what: String) -> void:
	pending = what
	var action := "시프트 다시 시작" if what == "restart" else "로비로 나가기"
	confirmation.title = action
	confirmation.ok_button_text = action
	confirmation.dialog_text = "이번 시프트의 진행과 기록은 저장되지 않습니다."
	confirmation.popup_centered()


func leave() -> void:
	set_paused(false)
	var flow := SceneFlowScript.get_flow(get_tree())
	if pending == "restart":
		flow.start_shift()
	else:
		flow.to_lobby()


func _unhandled_input(event: InputEvent) -> void:
	if not visible or event.is_echo():
		return
	if not (event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause")):
		return
	get_viewport().set_input_as_handled()
	if confirmation.visible:
		confirmation.hide()
	elif settings.visible:
		close_settings()
	else:
		resume()
