extends TextEdit
## 한글 직접 조합 입력창(두벌식).
## 원본: Excavator-Simulation/site-prototype/scripts/command/hangul_input.gd
## Windows IME 조합이 이 환경에서 깨져(한 글자 치고 다음 글자로 넘어가면 이전 글자가 사라짐) Godot 의 IME 경로를
## 쓰지 않는다: 한글 모드에서는 입력창이 포커스일 때 창의 IME 를 끄고, 영문 자판 키(A~Z, Shift)를 두벌식 자모로 읽어
## 이 위젯이 직접 음절을 만든다. 조합 중인 글자는 커서 바로 앞 한 글자이며 새 입력마다 그 글자를 바꾼다.
## Ctrl+Space로 한/영을 바꾼다. Enter는 전송, Shift+Enter는 줄바꿈이다.
## 영문(A) 모드는 아무것도 가로채지 않는다(OS의 IME 설정을 따름).

signal mode_changed(hangul: bool)
signal submit_requested

const CHO := "ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ"
const JUNG := "ㅏㅐㅑㅒㅓㅔㅕㅖㅗㅘㅙㅚㅛㅜㅝㅞㅟㅠㅡㅢㅣ"
const JONG := " ㄱㄲㄳㄴㄵㄶㄷㄹㄺㄻㄼㄽㄾㄿㅀㅁㅂㅄㅅㅆㅇㅈㅊㅋㅌㅍㅎ"   # 첫 칸(공백)은 받침 없음
const KEYS := {
	KEY_Q: "ㅂ", KEY_W: "ㅈ", KEY_E: "ㄷ", KEY_R: "ㄱ", KEY_T: "ㅅ", KEY_Y: "ㅛ", KEY_U: "ㅕ", KEY_I: "ㅑ", KEY_O: "ㅐ", KEY_P: "ㅔ",
	KEY_A: "ㅁ", KEY_S: "ㄴ", KEY_D: "ㅇ", KEY_F: "ㄹ", KEY_G: "ㅎ", KEY_H: "ㅗ", KEY_J: "ㅓ", KEY_K: "ㅏ", KEY_L: "ㅣ",
	KEY_Z: "ㅋ", KEY_X: "ㅌ", KEY_C: "ㅊ", KEY_V: "ㅍ", KEY_B: "ㅠ", KEY_N: "ㅜ", KEY_M: "ㅡ",
}
const SHIFTED := {KEY_Q: "ㅃ", KEY_W: "ㅉ", KEY_E: "ㄸ", KEY_R: "ㄲ", KEY_T: "ㅆ", KEY_O: "ㅒ", KEY_P: "ㅖ"}
const VOWEL_PAIRS := {"ㅗㅏ": "ㅘ", "ㅗㅐ": "ㅙ", "ㅗㅣ": "ㅚ", "ㅜㅓ": "ㅝ", "ㅜㅔ": "ㅞ", "ㅜㅣ": "ㅟ", "ㅡㅣ": "ㅢ"}
const JONG_PAIRS := {"ㄱㅅ": "ㄳ", "ㄴㅈ": "ㄵ", "ㄴㅎ": "ㄶ", "ㄹㄱ": "ㄺ", "ㄹㅁ": "ㄻ", "ㄹㅂ": "ㄼ", "ㄹㅅ": "ㄽ",
	"ㄹㅌ": "ㄾ", "ㄹㅍ": "ㄿ", "ㄹㅎ": "ㅀ", "ㅂㅅ": "ㅄ"}
const NO_JONG := "ㄸㅃㅉ"   # 받침이 될 수 없는 자음

var hangul_mode := true
# 조합 상태: 초성·중성·받침(받침은 겹받침이면 jong1+jong2). 비어 있으면 조합 중이 아님.
var cho := ""
var jung := ""
var jong1 := ""
var jong2 := ""
var expect_line := -1   # 마지막으로 쓴 뒤 커서가 있어야 할 자리. 다르면 조합을 끝낸다.
var expect_col := -1


static func is_vowel(j: String) -> bool:
	return JUNG.contains(j)


func set_hangul_mode(enabled: bool) -> void:
	hangul_mode = enabled
	_reset()
	_sync_ime()
	mode_changed.emit(enabled)


func _ready() -> void:
	focus_entered.connect(func() -> void: _sync_ime.call_deferred())
	focus_exited.connect(_reset)


func _sync_ime() -> void:
	if has_focus():
		DisplayServer.window_set_ime_active(not hangul_mode)


func _process(_delta: float) -> void:
	# Godot 가 포커스 때마다 켜는 창 IME 를 한글 모드에서는 계속 꺼 둔다(조합은 이 위젯이 한다).
	if hangul_mode and has_focus():
		DisplayServer.window_set_ime_active(false)


func _gui_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed:
		if event is InputEventMouseButton and event.pressed:
			_reset()
		return
	if event.keycode in [KEY_SHIFT, KEY_CAPSLOCK]:
		return   # Shift 만 눌러도 조합이 끊기면 쌍자음 받침(ㄲ·ㅆ)을 이을 수 없다
	if event.ctrl_pressed and event.keycode == KEY_SPACE:
		if not event.echo:
			set_hangul_mode(not hangul_mode)
		accept_event()
		return
	if event.keycode in [KEY_ENTER, KEY_KP_ENTER] and not event.shift_pressed \
			and not event.ctrl_pressed and not event.alt_pressed and not event.meta_pressed and not has_ime_text():
		_reset()
		accept_event()
		if not event.echo:
			submit_requested.emit()
		return
	if not hangul_mode:
		return
	if event.ctrl_pressed or event.alt_pressed or event.meta_pressed:
		_reset()
		return
	if event.keycode == KEY_BACKSPACE:
		if _composing() and _caret_ok():
			_backspace_jamo()
			accept_event()
		else:
			_reset()
		return
	var key: int = event.physical_keycode
	if KEYS.has(key):
		var jamo: String = SHIFTED[key] if event.shift_pressed and SHIFTED.has(key) else KEYS[key]
		_feed(jamo)
		accept_event()
	else:
		_reset()   # 숫자·공백·Enter·방향키 등: 조합을 끝내고 기본 동작에 맡긴다


# ---------- 조합 ----------
func _composing() -> bool:
	return cho != "" or jung != ""


func _caret_ok() -> bool:
	return get_caret_line() == expect_line and get_caret_column() == expect_col and not has_selection()


func _reset() -> void:
	cho = ""
	jung = ""
	jong1 = ""
	jong2 = ""
	expect_line = -1
	expect_col = -1


## 현재 조합 상태를 글자 하나로 만든다.
func _current_char() -> String:
	if cho == "" and jung != "":
		return jung
	if jung == "":
		return cho
	var ci := CHO.find(cho)
	var ji := JUNG.find(jung)
	var jo := 0
	if jong1 != "":
		var combined := jong1 if jong2 == "" else String(JONG_PAIRS.get(jong1 + jong2, ""))
		jo = maxi(JONG.find(combined), 0)
	return char(0xAC00 + (ci * 21 + ji) * 28 + jo)


## 커서 앞의 조합 글자를 다른 글자로 바꾼다(처음이면 그냥 넣는다).
func _put(ch: String, replacing: bool) -> void:
	if has_selection():
		delete_selection()
		replacing = false
	if replacing:
		backspace()
	insert_text_at_caret(ch)
	expect_line = get_caret_line()
	expect_col = get_caret_column()


func _begin(jamo: String) -> void:
	_reset()
	if is_vowel(jamo):
		jung = jamo
	else:
		cho = jamo
	_put(_current_char(), false)
	if cho == "" and jung != "":
		_reset()   # 홀로 쓴 모음은 이어 붙이지 않는다(그대로 확정)


func _feed(jamo: String) -> void:
	if not _composing() or not _caret_ok():
		_begin(jamo)
		return
	var vowel := is_vowel(jamo)
	if cho != "" and jung == "":
		if vowel:
			jung = jamo
			_put(_current_char(), true)
		else:
			_begin(jamo)   # 자음 뒤 자음: 앞 글자 확정
		return
	if jong1 == "":   # 초성+중성
		if vowel:
			var pair: String = VOWEL_PAIRS.get(jung + jamo, "")
			if pair != "":
				jung = pair
				_put(_current_char(), true)
			else:
				_begin(jamo)
		elif NO_JONG.contains(jamo):
			_begin(jamo)
		else:
			jong1 = jamo
			_put(_current_char(), true)
		return
	if jong2 == "":   # 받침 하나
		if vowel:
			var moved := jong1   # 받침이 다음 글자의 초성으로 넘어간다
			jong1 = ""
			_put(_current_char(), true)
			_reset()
			cho = moved
			jung = jamo
			_put(_current_char(), false)
		else:
			var pair2: String = JONG_PAIRS.get(jong1 + jamo, "")
			if pair2 != "":
				jong2 = jamo
				_put(_current_char(), true)
			else:
				_begin(jamo)
		return
	# 겹받침
	if vowel:
		var carried := jong2
		jong2 = ""
		_put(_current_char(), true)
		_reset()
		cho = carried
		jung = jamo
		_put(_current_char(), false)
	else:
		_begin(jamo)


func _backspace_jamo() -> void:
	if jong2 != "":
		jong2 = ""
	elif jong1 != "":
		jong1 = ""
	elif jung != "":
		var split := ""
		for k: String in VOWEL_PAIRS:
			if VOWEL_PAIRS[k] == jung:
				split = k.substr(0, 1)
		if split != "":
			jung = split
		else:
			jung = ""
	elif cho != "":
		cho = ""
	if cho == "" and jung == "":
		backspace()
		_reset()
		return
	_put(_current_char(), true)


