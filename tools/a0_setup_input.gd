extends SceneTree
## project.godot 입력 액션 등록기(A0-02). 키보드 기본값만. 조이스틱 축은 A2 input_router가 직접 읽는다.
## godot --headless --path game --script res://tools/a0_setup_input.gd

const KEYS := {
	"steer_left": [KEY_A], "steer_right": [KEY_D],
	"throttle": [KEY_W], "brake": [KEY_S],
	"key_toggle": [KEY_I], "key_start": [KEY_K],
	"dir_forward": [KEY_1], "dir_neutral": [KEY_2], "dir_reverse": [KEY_3],
	"parking_brake": [KEY_SPACE],
	"lift_up": [KEY_R], "lift_down": [KEY_F],
	"tilt_back": [KEY_T], "tilt_forward": [KEY_G],
	"shift_left": [KEY_Y], "shift_right": [KEY_U],
	"horn": [KEY_H], "headlamps": [KEY_L], "beacon": [KEY_B],
	"seat_belt": [KEY_J], "phone_dismiss": [KEY_P],
	"camera_toggle": [KEY_F1], "pause": [KEY_ESCAPE],
	"replay_toggle_play": [KEY_SPACE],
	"debug_night": [KEY_F11],
}
const MOUSE := {"look_drag": MOUSE_BUTTON_RIGHT}


func _initialize() -> void:
	for action in KEYS:
		var events: Array = []
		for code in KEYS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = code
			events.append(ev)
		ProjectSettings.set_setting("input/" + action, {"deadzone": 0.2, "events": events})
	for action in MOUSE:
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE[action]
		ProjectSettings.set_setting("input/" + action, {"deadzone": 0.2, "events": [mb]})
	var err := ProjectSettings.save()
	if err != OK:
		printerr("a0_setup_input: save failed %d" % err)
		quit(1)
		return
	print("a0_setup_input: %d actions" % (KEYS.size() + MOUSE.size()))
	quit(0)
