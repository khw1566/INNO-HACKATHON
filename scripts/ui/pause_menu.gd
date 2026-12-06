extends CanvasLayer
## 원본: Excavator-Simulation/site-prototype/scripts/pause_menu.gd
## 일시정지(Esc): 계속하기, 설정, 시프트 다시 시작, 로비로(확인 대화상자).
## 열리면 SimClock.paused와 get_tree().paused를 함께 건다. HUD가 자식으로 붙인다.

signal resumed

const Style = preload("res://scripts/ui/menu_style.gd")
const Kit = preload("res://scripts/ui/ui_kit.gd")
const Rugged = preload("res://scripts/ui/rugged_surface.gd")
const Settings = preload("res://scripts/ui/lobby_settings.gd")
const SceneFlowScript = preload("res://scripts/ui/scene_flow.gd")

var menu: VBoxContainer
var menu_shell: PanelContainer
var settings: Settings
var resume_button: Button
var settings_button: Button
var restart_button: Button
var finish_button: Button
var lobby_button: Button
var confirmation: ConfirmationDialog
var pending := ""
var end_shift_requested: Callable
var restart_requested: Callable
var tutorial_mode := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 8
	hide()
	var screen := Control.new()
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.theme = Style.lobby_theme()
	add_child(screen)
	Style.add_scrim(screen)
	menu_shell = PanelContainer.new()
	menu_shell.add_theme_stylebox_override("panel", Rugged.plate(Color("#2d353b"), 29, 24))
	screen.add_child(menu_shell)
	menu = VBoxContainer.new()
	menu.add_theme_constant_override("separation", 10)
	menu.custom_minimum_size.x = 416
	menu_shell.add_child(menu)
	menu.add_child(Kit.label("일시정지", 42, Kit.INK, true))
	menu.add_child(Rugged.HazardStripe.new())
	resume_button = add_action("계속하기  [Esc]", resume)
	Style.primary(resume_button)
	settings_button = add_action("설정", open_settings)
	finish_button = add_action("시프트 종료", confirm.bind("finish"))
	restart_button = add_action("시프트 다시 시작", confirm.bind("restart"))
	lobby_button = add_action("로비로 나가기", confirm.bind("lobby"))
	Style.place_center(menu_shell)

	settings = Settings.new()
	settings.in_game = true
	screen.add_child(settings)
	Style.place_center(settings)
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
	menu_shell.show()
	finish_button.visible = end_shift_requested.is_valid()
	if restart_requested.is_valid():
		restart_button.text = "시연 초기화"
	else:
		restart_button.text = "튜토리얼 다시 시작" if tutorial_mode else "시프트 다시 시작"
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
	menu_shell.hide()
	settings.open_settings()


func close_settings() -> void:
	settings.hide()
	menu_shell.show()
	settings_button.grab_focus()


func confirm(what: String) -> void:
	pending = what
	var actions := {"restart": restart_button.text, "lobby": "로비로 나가기", "finish": "시프트 종료"}
	var action: String = actions[what]
	confirmation.title = action
	confirmation.ok_button_text = action
	confirmation.dialog_text = "현재 기록을 저장하고 훈련 결과를 확인합니다." if what == "finish" else "이번 시프트의 진행과 기록은 저장되지 않습니다."
	if what == "restart" and restart_requested.is_valid():
		confirmation.dialog_text = "차량과 화물을 시연 시작 상태로 되돌립니다."
	elif tutorial_mode:
		confirmation.dialog_text = "현재 연습 진행은 저장되지 않습니다."
	confirmation.popup_centered()


func leave() -> void:
	set_paused(false)
	if pending == "finish":
		if end_shift_requested.is_valid():
			end_shift_requested.call()
		return
	var flow := SceneFlowScript.get_flow(get_tree())
	if pending == "restart":
		if restart_requested.is_valid():
			resume()
			restart_requested.call()
		elif tutorial_mode:
			flow.start_tutorial(flow.tutorial_difficulty)
		else:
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
