extends Control

const Style = preload("res://scripts/ui/menu_style.gd")
const Kit = preload("res://scripts/ui/ui_kit.gd")
const Devices = preload("res://scripts/ui/device_widgets.gd")
const Lobby = preload("res://scripts/ui/lobby.gd")
const Mock = preload("res://scripts/ui/mock_data.gd")
const Timeline = preload("res://scripts/ui/review_timeline.gd")
const JUDGMENT_LABELS := {"passive": "수동", "active": "능동"}

var violations: Array[Dictionary] = []
var violation_list: ItemList
var timeline: Timeline
var replay_violation: Button
var feedback_text: Label


func _ready() -> void:
	theme = Style.lobby_theme()
	var rep: Dictionary = SceneFlow.last_report
	var box := page(self, Color("#151d17"))
	var descriptor := "%s  /  %s" % [Lobby.scenario_name(str(rep.get("scenario_id", ""))), Lobby.difficulty_name(str(rep.get("difficulty", "")))]
	box.add_child(Kit.label("예시 시프트 결과" if SceneFlow.sample_review else "시프트 결과", 42, Kit.INK, true))
	if rep.is_empty():
		box.add_child(Kit.label("표시할 시프트 결과가 없습니다.", 20, Kit.SUB))
		button(box, "로비로", SceneFlow.to_lobby).grab_focus()
		return
	box.add_child(Kit.label(descriptor, 19, Kit.SUB))
	build_metrics(box, rep)
	var metrics: Dictionary = rep.get("metrics", {})
	var duration := float(metrics.get("duration_s", 0.0))
	for item: Dictionary in rep.get("violations", []):
		violations.append(item)
		duration = maxf(duration, float(item.get("tick", 0)) / Contracts.PHYSICS_HZ)
	var strip := section(box, "위반 타임라인")
	timeline = Timeline.new()
	timeline.custom_minimum_size.y = 25
	strip.add_child(timeline)
	timeline.set_markers(violations, roundi(duration * Contracts.PHYSICS_HZ))
	var times := HBoxContainer.new()
	strip.add_child(times)
	var beginning := Kit.label("00:00", 15, Kit.SUB)
	beginning.size_flags_horizontal = SIZE_EXPAND_FILL
	times.add_child(beginning)
	times.add_child(Kit.label(time_text(duration), 15, Kit.SUB))

	var columns := HBoxContainer.new()
	columns.size_flags_vertical = SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 14)
	box.add_child(columns)
	var list_panel := section(columns, "위반 목록")
	violation_list = ItemList.new()
	violation_list.size_flags_vertical = SIZE_EXPAND_FILL
	list_panel.add_child(violation_list)
	for item in violations:
		var severity := str(item.get("severity", "info"))
		var title := str(item.get("title", ""))
		var judgment: String = JUDGMENT_LABELS.get(item.get("judgment_type", ""), "")
		if not judgment.is_empty():
			title = "[%s] %s" % [judgment, title]
		var time := time_text(float(item.get("t", float(item.get("tick", 0)) / Contracts.PHYSICS_HZ)))
		var index := violation_list.add_item("%s   %s   %s" % [time, Kit.severity_text(severity), title])
		violation_list.set_item_custom_fg_color(index, Kit.severity_color(severity))
		violation_list.set_item_tooltip(index, str(item.get("detail", "")))
	if violations.is_empty():
		list_panel.add_child(Kit.label("기록된 위반이 없습니다.", 17, Kit.SUB))
	violation_list.item_selected.connect(func(_index: int) -> void: replay_violation.disabled = not has_replay())
	violation_list.item_activated.connect(func(_index: int) -> void: open_violation())
	violation_list.item_clicked.connect(func(_index: int, _position: Vector2, mouse_button: int) -> void:
		if mouse_button == MOUSE_BUTTON_LEFT:
			open_violation()
	)
	var notes := section(columns, "플레이 분석")
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	notes.add_child(scroll)
	feedback_text = Kit.label("", 18, Kit.INK)
	feedback_text.size_flags_horizontal = SIZE_EXPAND_FILL
	feedback_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	scroll.add_child(feedback_text)
	SceneFlow.feedback_changed.connect(refresh_feedback)
	refresh_feedback()

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	box.add_child(buttons)
	var replay := button(buttons, "다시 보기", func() -> void: SceneFlow.open_replay())
	replay.disabled = not has_replay()
	replay_violation = button(buttons, "위반 5초 전부터 다시 보기", open_violation)
	replay_violation.disabled = true
	var reward := button(buttons, "보상 확인", show_reward)
	reward.disabled = SceneFlow.last_reward.is_empty()
	button(buttons, "로비로", SceneFlow.to_lobby).grab_focus()


func build_metrics(box: VBoxContainer, rep: Dictionary) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	box.add_child(row)
	var score_box := section(row, "점수 / 등급")
	score_box.get_parent().size_flags_stretch_ratio = 0.43
	var figures := HBoxContainer.new()
	figures.add_theme_constant_override("separation", 25)
	score_box.add_child(figures)
	var score := Devices.SegDisplay.new().configure("888", Vector2(29, 53))
	score.set_text(str(int(rep.get("score", 0))))
	var lcd := Kit.lcd(12, 8)
	lcd.add_child(score)
	figures.add_child(lcd)
	var grade := Kit.label(str(rep.get("grade", "–")), 46, Kit.GOLD)
	grade.add_theme_font_override("font", Kit.display_font())
	figures.add_child(grade)
	var metrics_box := section(row, "훈련 지표")
	var m: Dictionary = rep.get("metrics", {})
	metrics_box.add_child(Kit.label("운반 %d/%d      최고 속도 %.1f km/h      아차사고 %d회" % [
		int(m.get("loads_delivered", 0)), int(m.get("loads_total", 0)), float(m.get("max_speed_kmh", 0)), int(m.get("near_miss_count", 0)),
	], 19, Kit.INK))
	metrics_box.add_child(Kit.label("최대 전도 위험 %.2f      평균 대처 %.1f초" % [
		float(m.get("max_tip_risk", 0)), float(m.get("avg_hazard_response_s", 0)),
	], 19, Kit.INK))


func refresh_feedback() -> void:
	var feedback: Dictionary = SceneFlow.last_feedback
	if feedback.get("pending", false) and not feedback.get("ok", false):
		feedback_text.text = "분석 중…"
		return
	if feedback.is_empty() or not feedback.get("ok", true):
		feedback = Mock.feedback(SceneFlow.last_report)
	var lines := PackedStringArray()
	if feedback.get("pending", false):
		lines.append("Gemini 분석 중… 아래에 기본 훈련 요약을 먼저 표시합니다.")
	elif feedback.get("offline", false):
		lines.append("기본 훈련 분석 · 오프라인")
	else:
		lines.append("Gemini 플레이 분석")
	lines.append(str(feedback.get("summary", "")))
	if not feedback.get("strengths", []).is_empty():
		lines.append("잘한 점")
	for strength in feedback.get("strengths", []):
		lines.append("• %s" % strength)
	if not feedback.get("improvements", []).is_empty():
		lines.append("개선할 점")
	for improvement: Dictionary in feedback.get("improvements", []):
		lines.append("• %s   %s" % [time_text(float(improvement.get("tick", 0)) / Contracts.PHYSICS_HZ), improvement.get("advice", "")])
	lines.append("다음 훈련 목표\n%s" % feedback.get("next_tip", ""))
	feedback_text.text = "\n\n".join(lines)


func has_replay() -> bool:
	return SceneFlow.sample_review or not SceneFlow.last_replay_path.is_empty()


func open_violation() -> void:
	var selected := violation_list.get_selected_items()
	if selected.is_empty() or not has_replay():
		return
	var item := violations[selected[0]]
	var tick := int(item.get("tick", roundi(float(item.get("t", 0)) * Contracts.PHYSICS_HZ)))
	SceneFlow.open_replay("", maxi(0, tick - 5 * Contracts.PHYSICS_HZ))


func show_reward() -> void:
	var reward: Dictionary = SceneFlow.last_reward
	var dialog := AcceptDialog.new()
	dialog.title = "시프트 보상"
	dialog.dialog_text = "보유금 %s원   /   숙련도 %s XP   /   등급 T%s" % [reward.get("cash", "–"), reward.get("xp", "–"), reward.get("tier", "–")]
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered()


static func page(parent: Control, color: Color) -> VBoxContainer:
	var fill := ColorRect.new()
	fill.color = color
	fill.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(fill)
	fill.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var margins := MarginContainer.new()
	parent.add_child(margins)
	margins.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margins.add_theme_constant_override("margin_" + side, 66)
	for side in ["top", "bottom"]:
		margins.add_theme_constant_override("margin_" + side, 39)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 13)
	margins.add_child(box)
	return box


static func section(parent: Control, caption: String) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", Style.surface(Color("#252e27"), 18, 12, true))
	parent.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	box.add_child(Kit.label(caption, 18, Kit.GOLD, true))
	return box


static func button(parent: Control, caption: String, callback: Callable) -> Button:
	var control := Button.new()
	control.text = caption
	control.custom_minimum_size.y = 44
	Style.bind_press_sound(control)
	control.pressed.connect(callback)
	parent.add_child(control)
	return control


static func time_text(seconds: float) -> String:
	var whole := maxi(0, int(seconds))
	return "%02d:%02d" % [whole / 60, whole % 60]
