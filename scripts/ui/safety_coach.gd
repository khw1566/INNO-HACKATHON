extends CanvasLayer

const Kit := preload("res://scripts/ui/ui_kit.gd")
const Style := preload("res://scripts/ui/menu_style.gd")
const Client := preload("res://scripts/feedback/feedback_client.gd")
const UiSound := preload("res://scripts/ui/ui_sound.gd")
const Templates := preload("res://scripts/feedback/feedback_templates.gd")
const Widgets := preload("res://scripts/ui/hud_widgets.gd")
const HangulInput := preload("res://scripts/ui/hangul_chat_input.gd")

const NEXT_QUESTION := "지금 무엇을 하면 되나요?"
const SAFETY_QUESTION := "이 상황에서 어떤 점을 조심해야 하나요?"
const AUTO_COOLDOWN := 12.0
const STALLED_SECONDS := 35.0
const MAX_HISTORY := 6
const MESSAGE_LIMIT := 240
const PHONE_FRAME := Color("#161e22")
const PHONE_RIM := Color("#66767c")
const CHAT_BG := Color("#edf2ef")
const CHAT_INK := Color("#142820")
const CHAT_MUTED := Color("#486358")
const CHAT_GREEN := Color("#174b3d")
const OUTGOING := Color("#cfe9dc")

var _session: Node
var _vehicle: Node
var _practice: bool
var _controls := ""
var _screen: Control
var _modal: ColorRect
var _launcher: Button
var _toast: Label
var _status: Label
var _transcript: ScrollContainer
var _messages: VBoxContainer
var _phone: PanelContainer
var _entry: HangulInput
var _mode_button: Button
var _input_note: Label
var _send_button: Button
var _quick_buttons: Array[Button] = []
var _history: Array[Dictionary] = []
var _pending: HTTPRequest
var _manual_pending := false
var _pending_question := ""
var _stage := ""
var _stage_seconds := 0.0
var _stall_noted := false
var _auto_wait := 0.0
var _sample_left := 0.0
var _toast_left := 0.0
var _queued := ""
var _recent := ""
var _recent_age := 0.0
var _recent_hazard := ""
var _latest_tip := ""
var _latest_source := ""
var _prior_clock_paused := false


func setup(session: Node, vehicle: Node, practice: bool, controls: Array) -> void:
	_session = session
	_vehicle = vehicle
	_practice = practice
	var lines := PackedStringArray()
	for item: Array in controls:
		lines.append("%s · %s" % [item[0], item[2]])
	if practice:
		lines.append("E · 상태 확인 또는 하차 시도\nBackspace · 구간 다시 시작")
	_controls = "\n".join(lines)


func _ready() -> void:
	layer = 7
	process_mode = Node.PROCESS_MODE_ALWAYS
	_screen = Control.new()
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen.theme = Style.lobby_theme()
	add_child(_screen)

	var dock := VBoxContainer.new()
	dock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dock.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	dock.offset_left = -177
	dock.offset_right = 177
	dock.offset_top = 82
	dock.add_theme_constant_override("separation", 8)
	_screen.add_child(dock)
	_launcher = _button(dock, "안전 코치  [F2]", _open)
	_launcher.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_launcher.focus_mode = Control.FOCUS_NONE
	var note := Kit.glass(12, 8)
	note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dock.add_child(note)
	_toast = Kit.label("", 16, Kit.INK)
	_toast.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast.custom_minimum_size.x = 330
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.max_lines_visible = 4
	_toast.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	note.add_child(_toast)
	note.hide()
	_build_chat()

	EventBus.interlock_blocked.connect(_on_interlock)
	EventBus.violation.connect(_on_violation)
	EventBus.hazard_started.connect(_on_hazard_started)
	EventBus.hazard_resolved.connect(_on_hazard_resolved)


func _build_chat() -> void:
	_modal = ColorRect.new()
	_modal.color = Color(0.025, 0.055, 0.065, 0.66)
	_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_screen.add_child(_modal)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal.add_child(center)
	_phone = _panel(center, _surface(PHONE_FRAME, 44, 13, 12, PHONE_RIM))
	var frame: StyleBoxFlat = _phone.get_theme_stylebox("panel")
	frame.shadow_color = Color(0.01, 0.025, 0.03, 0.72)
	frame.shadow_size = 24
	frame.shadow_offset = Vector2(0, 13)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	_phone.add_child(body)
	_phone_detail(body, Vector2(66, 6), Color("#43535a"))

	var display := _panel(body, _surface(CHAT_BG, 29, 8, 8))
	display.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var screen := VBoxContainer.new()
	screen.add_theme_constant_override("separation", 9)
	display.add_child(screen)

	var header_panel := _panel(screen, _surface(CHAT_GREEN, 22, 18, 13))
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 13)
	header_panel.add_child(header)
	var avatar := _panel(header, _surface(Color("#d9efdf"), 13, 0, 0))
	avatar.custom_minimum_size = Vector2(52, 52)
	avatar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var badge := Kit.label("안전", 17, CHAT_GREEN, true)
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	avatar.add_child(badge)
	var contact := VBoxContainer.new()
	contact.add_theme_constant_override("separation", 2)
	contact.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(contact)
	contact.add_child(Kit.label("안전 코치", 28, Color.WHITE, true))
	_status = Kit.label("", 16, Color("#d6eadf"))
	contact.add_child(_status)
	_phone_button(header, "닫기  Esc", _close, Vector2(106, 44))

	_transcript = ScrollContainer.new()
	_transcript.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_transcript.size_flags_vertical = Control.SIZE_EXPAND_FILL
	screen.add_child(_transcript)
	var inset := MarginContainer.new()
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inset.add_theme_constant_override("margin_left", 14)
	inset.add_theme_constant_override("margin_right", 14)
	inset.add_theme_constant_override("margin_top", 10)
	inset.add_theme_constant_override("margin_bottom", 8)
	_transcript.add_child(inset)
	_messages = VBoxContainer.new()
	_messages.add_theme_constant_override("separation", 13)
	inset.add_child(_messages)

	var composer := _panel(screen, _surface(Color.WHITE, 23, 16, 12))
	var compose := VBoxContainer.new()
	compose.add_theme_constant_override("separation", 9)
	composer.add_child(compose)
	var quick := HBoxContainer.new()
	quick.add_theme_constant_override("separation", 8)
	compose.add_child(quick)
	_quick_buttons.append(_phone_button(quick, "다음 단계", _ask.bind(NEXT_QUESTION), Vector2(106, 36)))
	_quick_buttons.append(_phone_button(quick, "안전 수칙", _ask.bind(SAFETY_QUESTION), Vector2(106, 36)))
	var input_row := HBoxContainer.new()
	input_row.add_theme_constant_override("separation", 8)
	compose.add_child(input_row)
	_entry = HangulInput.new()
	_entry.placeholder_text = "메시지 입력"
	_entry.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_entry.caret_multiple = false
	_entry.caret_blink = true
	_entry.tab_input_mode = false
	_entry.custom_minimum_size.y = 88
	_entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_entry.add_theme_font_size_override("font_size", 22)
	_entry.add_theme_color_override("font_color", CHAT_INK)
	_entry.add_theme_color_override("font_placeholder_color", CHAT_MUTED)
	_entry.add_theme_color_override("caret_color", CHAT_GREEN)
	_entry.add_theme_color_override("selection_color", Color("#a8d1bc"))
	_entry.add_theme_stylebox_override("normal", _surface(Color("#f3f7f4"), 14, 12, 12, Color("#bacdc2")))
	var focus := _surface(Color.TRANSPARENT, 14, 0, 0, CHAT_GREEN)
	focus.draw_center = false
	_entry.add_theme_stylebox_override("focus", focus)
	_entry.submit_requested.connect(_submit)
	_entry.text_changed.connect(_refresh_composer)
	input_row.add_child(_entry)
	_mode_button = _phone_button(input_row, "한", _toggle_hangul, Vector2(53, 46))
	_mode_button.tooltip_text = "한글/영문 전환 (Ctrl+Space)"
	_mode_button.focus_mode = Control.FOCUS_NONE
	_entry.mode_changed.connect(func(hangul: bool) -> void: _mode_button.text = "한" if hangul else "A")
	_send_button = _phone_button(input_row, "보내기", _submit, Vector2(96, 46), true)
	_input_note = Kit.label("", 15, CHAT_MUTED)
	compose.add_child(_input_note)
	_phone_detail(body, Vector2(110, 5), Color("#718287"))
	_modal.resized.connect(_layout_phone)
	_layout_phone()
	_modal.hide()


func _layout_phone() -> void:
	_phone.custom_minimum_size = Vector2(minf(808, _modal.size.x - 32), minf(842, _modal.size.y - 28))


static func _surface(fill: Color, radius: int, x_pad: int, y_pad: int,
		edge := Color.TRANSPARENT) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.set_corner_radius_all(radius)
	style.content_margin_left = x_pad
	style.content_margin_right = x_pad
	style.content_margin_top = y_pad
	style.content_margin_bottom = y_pad
	if edge.a > 0.0:
		style.border_color = edge
		style.set_border_width_all(2)
	return style


static func _panel(parent: Control, style: StyleBoxFlat) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)
	return panel


static func _phone_detail(parent: Control, dimensions: Vector2, color: Color) -> void:
	var detail := _panel(parent, _surface(color, 4, 0, 0))
	detail.custom_minimum_size = dimensions
	detail.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	detail.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _phone_button(parent: Control, caption: String, action: Callable,
		dimensions: Vector2, primary := false) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = dimensions
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.add_theme_font_override("font", Kit.ui_font(true))
	button.add_theme_font_size_override("font_size", 17)
	var fill := CHAT_GREEN if primary else Color("#e5f0e9")
	var ink := Color.WHITE if primary else CHAT_GREEN
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, ink)
	button.add_theme_color_override("font_disabled_color", CHAT_MUTED)
	button.add_theme_stylebox_override("normal", _surface(fill, 12, 10, 3))
	button.add_theme_stylebox_override("hover", _surface(fill.lightened(0.10), 12, 10, 3))
	button.add_theme_stylebox_override("pressed", _surface(fill.darkened(0.10), 12, 10, 3))
	button.add_theme_stylebox_override("disabled", _surface(Color("#e5ebe7"), 12, 10, 3))
	var ring := _surface(Color.TRANSPARENT, 12, 0, 0, Color("#629b81"))
	ring.draw_center = false
	button.add_theme_stylebox_override("focus", ring)
	Style.bind_press_sound(button)
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _button(parent: Control, caption: String, action: Callable) -> Button:
	var button := Style.menu_action(caption)
	button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.custom_minimum_size = Vector2(104, 38)
	button.add_theme_font_size_override("font_size", 16)
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if _modal.visible and event.physical_keycode in [KEY_ESCAPE, KEY_F2]:
		if event.physical_keycode == KEY_ESCAPE and _entry.has_focus() and _entry.has_ime_text():
			return
		get_viewport().set_input_as_handled()
		_close()
	elif not get_tree().paused and event.physical_keycode == KEY_F2:
		get_viewport().set_input_as_handled()
		_open()


func _open() -> void:
	if get_tree().paused:
		return
	_prior_clock_paused = SimClock.paused
	get_tree().paused = true
	SimClock.paused = true
	_modal.show()
	_refresh_chat()
	_entry.grab_focus()


func _close() -> void:
	_modal.hide()
	_entry.release_focus()
	SimClock.paused = _prior_clock_paused
	get_tree().paused = false


func _process(delta: float) -> void:
	if get_tree().paused:
		return
	_toast_left = maxf(0.0, _toast_left - delta)
	_toast.get_parent().visible = _toast_left > 0.0
	if not _practice and GameConfig.difficulty == "hard":
		return
	_auto_wait = maxf(0.0, _auto_wait - delta)
	_recent_age += delta
	_sample_left -= delta
	if _sample_left > 0.0:
		return
	_sample_left = 0.5
	var current := _context()
	var stage := _stage_key(current)
	if stage != _stage:
		_stage = stage
		_stage_seconds = 0.0
		_stall_noted = false
		if current.get("complete", false):
			_intervene("완료 기록을 보고 다음 훈련 목표를 한 가지 알려 주세요.", _local_tip(current))
		elif _queued.is_empty() and (_practice or not str(current["goal"]).is_empty()):
			_queued = NEXT_QUESTION
	else:
		_stage_seconds += 0.5
	if _practice and not current.get("complete", false) and not _stall_noted and _stage_seconds >= STALLED_SECONDS:
		_stall_noted = true
		_intervene("같은 구간에 머물러 있습니다. 지금 확인할 조작을 한 가지 알려 주세요.", _local_tip(current))
	if not _queued.is_empty() and not is_instance_valid(_pending) and _auto_wait <= 0.0:
		var question := _queued
		_queued = ""
		_auto_wait = AUTO_COOLDOWN
		_request(question, current, false)


func _stage_key(context: Dictionary) -> String:
	return "%s/%s" % [context["goal"], context.get("guided_retry", false)]


func _context() -> Dictionary:
	var hud_data: Dictionary = _session.get_hud_data()
	var state: Contracts.VehicleState = _vehicle.get_state()
	var data := {
		"mode": "튜토리얼" if _practice else "지게차 주행",
		"goal": str(hud_data.get("step_text", hud_data.get("order_text", ""))),
		"hint": str(hud_data.get("step_hint", "")),
		"progress": hud_data.get("progress", []),
		"elapsed": hud_data.get("clock_text", ""),
		"controls": _controls,
		"vehicle": {"speed_kmh": snappedf(state.speed_kmh, 0.1), "engine_running": state.engine_running,
			"direction": state.direction, "gear": state.gear, "parking_brake": state.parking_brake,
			"seat_belt": state.seat_belt, "lift_ratio": snappedf(state.lift, 0.01), "load_attached": state.load_attached},
	}
	if _practice:
		data.merge(_session.get_coach_data(), true)
	if not _recent.is_empty() and _recent_age < 20.0:
		data["recent_event"] = _recent
	return data


func _on_interlock(event: Dictionary) -> void:
	if not _practice and GameConfig.difficulty == "hard":
		return
	var reason := str(event.get("reason", ""))
	var note: String = Widgets.INTERLOCK_TEXT.get(reason, "")
	if note.is_empty():
		return
	var local := _local_tip(_context()) if _practice else note
	_safety_event("조작 차단 · %s" % note, local)


func _on_violation(event: Dictionary) -> void:
	if GameConfig.difficulty == "hard":
		return
	var title := str(event.get("title", "안전 위반"))
	var advice := Templates.advice_for(str(event.get("rule_id", "")))
	_safety_event("%s · %s" % [title, advice], advice)


func _on_hazard_started(event: Dictionary) -> void:
	if GameConfig.difficulty == "hard":
		return
	var rule: String = {
		"pedestrian_cross": "R01", "phone": "R05", "intruder": "R06",
		"tip_risk_bait": "R04", "night_start": "R07", "dock_hazard": "R12",
	}.get(event.get("type", ""), "")
	if not rule.is_empty():
		var advice := Templates.advice_for(rule)
		_safety_event(advice, advice, str(event.get("id", "")))


func _on_hazard_resolved(event: Dictionary) -> void:
	if not _recent_hazard.is_empty() and _recent_hazard == str(event.get("id", "")):
		_recent = ""
		_recent_hazard = ""
		_toast_left = 0.0
		if _queued == SAFETY_QUESTION:
			_queued = ""


func _safety_event(event: String, local: String, hazard_id := "") -> void:
	if _recent == event and _recent_age < AUTO_COOLDOWN:
		return
	_recent = event
	_recent_age = 0.0
	_recent_hazard = hazard_id
	_intervene(SAFETY_QUESTION, local)


func _intervene(question: String, local: String) -> void:
	_queued = question
	_show_tip(local, "훈련 안내")


func _local_tip(context: Dictionary) -> String:
	if context.get("complete", false):
		return "튜토리얼 전 구간 완료 · 구간 재시작 %d회. 다음 훈련에서도 출발 전 점검과 안전한 하차를 반복하세요." % context["restarts"]
	for field in ["blocker", "recent_event", "hint"]:
		var value := str(context.get(field, ""))
		if not value.is_empty():
			var action := str(context.get("available_action", ""))
			if field == "hint" and not action.is_empty():
				return "%s\n%s" % [value, action]
			return value
	return "출발 전에 주변을 확인하세요. 이동할 때는 포크를 낮게 유지하고, 정밀 작업은 4로 1단을 선택하세요."


func _show_tip(tip: String, source: String) -> void:
	_latest_tip = tip
	_latest_source = source
	_toast.text = tip
	_toast_left = 10.0
	if _modal.visible:
		_refresh_chat()


func _toggle_hangul() -> void:
	_entry.set_hangul_mode(not _entry.hangul_mode)
	_entry.grab_focus()


func _submit() -> void:
	var question := _entry.text.strip_edges()
	if question.is_empty() or question.length() > MESSAGE_LIMIT or _manual_pending:
		return
	_entry.text = ""
	_entry.clear_undo_history()
	_entry.grab_focus()
	_ask(question)


func _ask(question: String) -> void:
	question = question.strip_edges()
	if question.is_empty() or _manual_pending:
		return
	if is_instance_valid(_pending):
		_pending.cancel_request()
		_pending.queue_free()
		_pending = null
	_queued = ""
	_request(question, _context(), true)


func _request(question: String, context: Dictionary, manual: bool) -> void:
	_manual_pending = manual
	_pending_question = question if manual else ""
	var client := Client.new()
	_pending = client
	add_child(client)
	var payload := {"question": question, "context": context, "history": _history}
	client.completed.connect(_answer.bind(question, context, manual), CONNECT_ONE_SHOT)
	_refresh_chat()
	client.ask_coach(payload)


func _answer(reply: Dictionary, question: String, context: Dictionary, manual: bool) -> void:
	_pending = null
	_manual_pending = false
	_pending_question = ""
	var offline: bool = reply.get("offline", true)
	var source := "훈련 안내 · 오프라인" if offline else "Gemini 안전 코치"
	var answer := str(reply.get("answer", _local_tip(context)))
	var shown := manual
	if manual:
		_history.append({"role": "player", "text": question})
		_history.append({"role": "coach", "text": answer, "source": source})
		if _history.size() > MAX_HISTORY:
			_history = _history.slice(-MAX_HISTORY)
	elif _queued.is_empty():
		var current := _context()
		if _stage_key(context) == _stage_key(current) and context.get("recent_event") == current.get("recent_event"):
			_show_tip(_local_tip(current) if offline else answer, source)
			shown = true
	_refresh_chat()
	if shown and not offline:
		UiSound.play_advice(self)


func _refresh_chat() -> void:
	_status.text = "일시정지 · 답변 작성 중…" if _manual_pending else "시뮬레이션 일시정지"
	_refresh_composer()
	for button: Button in _quick_buttons:
		button.disabled = _manual_pending
	for child: Node in _messages.get_children():
		_messages.remove_child(child)
		child.queue_free()
	if not _latest_tip.is_empty():
		_add_bubble(_latest_tip, _latest_source, false)
	for turn: Dictionary in _history:
		var outgoing: bool = turn["role"] == "player"
		_add_bubble(turn["text"], "" if outgoing else turn.get("source", "안전 코치"), outgoing)
	if not _pending_question.is_empty():
		_add_bubble(_pending_question, "", true)
	if _latest_tip.is_empty() and _history.is_empty():
		if _pending_question.is_empty():
			_add_bubble(_local_tip(_context()), "훈련 안내", false)
	_scroll_to_latest.call_deferred()


func _refresh_composer() -> void:
	var length := _entry.text.strip_edges().length()
	_send_button.disabled = _manual_pending or length == 0 or length > MESSAGE_LIMIT
	_input_note.text = "최대 %d자 · 현재 %d자" % [MESSAGE_LIMIT, length] if length > MESSAGE_LIMIT \
		else "한/영  Ctrl+Space     줄바꿈  Shift+Enter"


func _add_bubble(message: String, caption: String, outgoing: bool) -> void:
	var bubble := _panel(_messages, _surface(OUTGOING if outgoing else Color.WHITE, 20, 16, 12))
	bubble.size_flags_horizontal = Control.SIZE_SHRINK_END if outgoing else Control.SIZE_SHRINK_BEGIN
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 5)
	bubble.add_child(content)
	if not caption.is_empty():
		content.add_child(Kit.label(caption, 15, CHAT_MUTED, true))
	var text := Kit.label(message, 22, CHAT_INK)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_theme_constant_override("line_spacing", 5)
	var longest := 0.0
	var font := Kit.ui_font()
	for line: String in message.split("\n"):
		longest = maxf(longest, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x)
	text.custom_minimum_size.x = clampf(longest + 2.0, 56.0, minf(552.0, _phone.custom_minimum_size.x - 108.0))
	content.add_child(text)


func _scroll_to_latest() -> void:
	if _modal.visible and _messages.get_child_count() > 0:
		_transcript.ensure_control_visible(_messages.get_child(-1))
