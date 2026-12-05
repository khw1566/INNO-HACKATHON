extends CanvasLayer

signal resumed
signal save_requested
signal settings_saved(config: ConfigFile)

const Style = preload("res://excavator/scripts/menu_style.gd")
const Settings = preload("res://excavator/scripts/lobby_settings.gd")

var menu: VBoxContainer
var settings: Settings
var resume_button: Button
var save_button: Button
var settings_button: Button
var main_button: Button
var quit_button: Button
var message: Label
var confirmation: ConfirmationDialog
var quitting := false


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
	menu.add_theme_constant_override("separation",7)
	screen.add_child(menu)
	Style.place_left(menu,-212)
	var heading := Label.new()
	heading.text = "일시정지"
	heading.add_theme_color_override("font_color",Style.CREAM)
	heading.add_theme_font_size_override("font_size",46)
	menu.add_child(heading)
	var gap := Control.new()
	gap.custom_minimum_size.y = 12
	menu.add_child(gap)
	resume_button = add_action("계속하기",resume)
	save_button = add_action("저장하기",func() -> void: save_requested.emit())
	settings_button = add_action("설정",open_settings)
	main_button = add_action("메인화면으로",confirm_leave.bind(false))
	quit_button = add_action("나가기",confirm_leave.bind(true))
	message = Label.new()
	message.custom_minimum_size.y = 25
	message.add_theme_font_size_override("font_size",15)
	menu.add_child(message)

	settings = Settings.new()
	settings.in_game = true
	settings.add_theme_stylebox_override("panel",Style.surface(Color(0.080,0.102,0.088,0.966),25,21,true))
	screen.add_child(settings)
	Style.place_left(settings,-242)
	settings.hide()
	settings.closed.connect(close_settings)
	settings.graphics_saved.connect(func(config: ConfigFile) -> void: settings_saved.emit(config))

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
	message.text = ""
	settings.hide()
	menu.show()
	show()
	get_tree().paused = true
	resume_button.grab_focus()


func resume() -> void:
	hide()
	get_tree().paused = false
	resumed.emit()


func open_settings() -> void:
	menu.hide()
	settings.open_settings()


func close_settings() -> void:
	settings.hide()
	menu.show()
	settings_button.grab_focus()


func confirm_leave(exit_game: bool) -> void:
	quitting = exit_game
	var action := "나가기" if quitting else "메인화면으로"
	confirmation.title = action
	confirmation.ok_button_text = action
	confirmation.dialog_text = "마지막 저장 이후의 진행은 잃게 됩니다."
	confirmation.popup_centered()


func leave() -> void:
	get_tree().paused = false
	if quitting:
		get_tree().quit()
	else:
		SceneFlow.to_lobby()


func show_result(ok: bool, caption: String) -> void:
	message.text = caption
	message.add_theme_color_override("font_color",Color("#afd1aa") if ok else Color("#fa8f83"))


func _unhandled_input(event: InputEvent) -> void:
	if not visible or not event.is_action_pressed("ui_cancel") or event.is_echo():
		return
	get_viewport().set_input_as_handled()
	if confirmation.visible:
		confirmation.hide()
	elif settings.visible:
		close_settings()
	else:
		resume()
