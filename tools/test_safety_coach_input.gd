extends SceneTree
## Windows 한글 조합 회귀 테스트. 실제 채팅창의 포커스와 GUI 키 이벤트를 사용한다.
## godot --path game --script res://tools/test_safety_coach_input.gd

var _failures := 0
var _submits := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.get_node("SceneFlow").start_tutorial()
	await scene_changed
	var coach := current_scene.get_node("Hud/SafetyCoach")
	_press(KEY_F2)
	await process_frame
	var entry: TextEdit = coach._entry
	_check(entry.has_focus() and paused, "F2 focuses chat and pauses the game")

	_type_keys("dkssud")
	_check(entry.text == "안녕", "composing the next syllable preserves the previous syllable")
	_press(KEY_SPACE, 32)
	_type_keys("Rk Tkd dlTek Rhkr")
	_check(entry.text == "안녕 까 쌍 있다 꽉", "Shift double consonants, final consonants, and compound vowels")
	_press(KEY_BACKSPACE)
	_check(entry.text.ends_with("꽈"), "Backspace removes the last jamo during composition")
	_press(KEY_ENTER, 0, true)
	_type_keys("rkqt")
	_check(entry.text.ends_with("\n값"), "Shift+Enter inserts a line break before a compound final consonant")

	_press(KEY_SPACE, 32, false, true)
	_type_keys("abc")
	_check(not entry.hangul_mode and coach._mode_button.text == "A" and entry.text.ends_with("값abc"),
		"Ctrl+Space switches to English without deleting Hangul")
	coach._mode_button.pressed.emit()
	_type_keys("gk")
	_check(entry.hangul_mode and coach._mode_button.text == "한" and entry.text.ends_with("값abc하"),
		"the mode button restores Hangul input and focus")

	_press(KEY_ESCAPE)
	_check(not paused and not coach._modal.visible, "Escape closes chat and resumes the game")
	_press(KEY_F2)
	_check(entry.has_focus() and entry.text.ends_with("값abc하"), "reopening the phone keeps the draft")

	entry.submit_requested.connect(func() -> void: _submits += 1)
	entry.text = ""
	_press(KEY_ENTER)
	_check(_submits == 1 and entry.text.is_empty(), "plain Enter requests submission without inserting a line break")
	quit(_failures)


func _type_keys(keys: String) -> void:
	for letter: String in keys:
		var key := KEY_SPACE if letter == " " else OS.find_keycode_from_string(letter.to_upper())
		_press(key, letter.unicode_at(0), letter != letter.to_lower())


func _press(key: int, unicode := 0, shift := false, ctrl := false) -> void:
	if shift:
		_push(KEY_SHIFT, true, 0, true, false)
	_push(key, true, unicode, shift, ctrl)
	_push(key, false, 0, shift, ctrl)
	if shift:
		_push(KEY_SHIFT, false, 0, false, false)


func _push(key: int, pressed: bool, unicode: int, shift: bool, ctrl: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key as Key
	event.keycode = key as Key
	event.unicode = unicode
	event.shift_pressed = shift
	event.ctrl_pressed = ctrl
	event.pressed = pressed
	root.push_input(event)


func _check(ok: bool, description: String) -> void:
	print("PASS " if ok else "FAIL ", description)
	if not ok:
		_failures += 1
