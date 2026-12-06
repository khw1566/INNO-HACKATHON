extends PanelContainer

signal closed

const Style := preload("res://scripts/ui/menu_style.gd")
const Kit := preload("res://scripts/ui/ui_kit.gd")
const Rugged := preload("res://scripts/ui/rugged_surface.gd")
const Flow := preload("res://scripts/ui/scene_flow.gd")
const Analysis := preload("res://scripts/replay/driving_analysis.gd")

var _entries: Array[Dictionary] = []
var _stats: Array[Dictionary] = []
var _summary: Label
var _records: OptionButton
var _detail: VBoxContainer
var _scroll: ScrollContainer
var _preferred_path := ""


func _ready() -> void:
	add_theme_stylebox_override("panel", Rugged.plate(Color("#262e33"), 26, 19))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	add_child(box)
	var heading := HBoxContainer.new()
	box.add_child(heading)
	var title := Kit.label("운전 통계", 34, Kit.INK, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title)
	_button(heading, "뒤로", func() -> void: closed.emit())
	box.add_child(Rugged.HazardStripe.new())
	_summary = _label(box, "저장된 시프트를 읽는 중입니다.", Kit.INK)
	_records = OptionButton.new()
	_records.hide()
	_records.fit_to_longest_item = false
	_records.item_selected.connect(_show_record)
	box.add_child(_records)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(_scroll)
	_detail = VBoxContainer.new()
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail.add_theme_constant_override("separation", 8)
	_scroll.add_child(_detail)


func load_history(entries: Array[Dictionary], preferred_path := "") -> void:
	_entries = entries
	_preferred_path = preferred_path
	if _entries.is_empty():
		_summary.text = "저장된 지게차 시프트가 없습니다."
		return
	for entry in _entries:
		await get_tree().process_frame
		if is_queued_for_deletion() or not is_visible_in_tree():
			return
		_stats.append(Analysis.from_file(entry.path))
		_summary.text = "시프트 분석 중  %d / %d" % [_stats.size(), _entries.size()]
	_build_summary()


func _build_summary() -> void:
	var loaded := 0
	var driven := 0
	var clean := 0
	var violations := 0
	var critical := 0
	var tips := 0
	var handling := 0
	var delivered := 0
	var orders := 0
	var all_reverse: Array = []
	var preferred := 0
	for i in _stats.size():
		var stats := _stats[i]
		if stats.is_empty():
			continue
		var entry := _entries[i]
		var score := " · %d점" % entry.score if int(entry.score) >= 0 else ""
		var difficulty: String = {"easy": "쉬움", "normal": "보통", "hard": "어려움"}.get(entry.difficulty, entry.difficulty)
		var scenario: String = {
			"day_shift_01": "주간", "night_shift_01": "야간", "demo_short": "데모",
			"harbor_day": "부두 · 주간", "harbor_night": "부두 · 야간",
		}.get(entry.scenario_id, entry.scenario_id)
		var stamp := str(entry.started_at).replace("T", " ").replace("Z", " UTC")
		_records.add_item("%s  ·  %s / %s%s" % [stamp, scenario, difficulty, score], i)
		if entry.path == _preferred_path:
			preferred = loaded
		loaded += 1
		if stats.moving_seconds > 0.0:
			driven += 1
			if stats.violations.is_empty():
				clean += 1
		violations += stats.violations.size()
		critical += int(stats.critical)
		tips += int(stats.tips)
		handling += int(stats.rules.get("R04", 0))
		delivered += int(stats.metrics.get("loads_delivered", 0))
		orders += int(stats.metrics.get("loads_total", 0))
		all_reverse.append_array(stats.reverse)
	var clean_text := "%d / %d회" % [clean, driven] if driven > 0 else "주행 기록 없음"
	_summary.text = "분석 %d / %d회  ·  배송 %d / %d  ·  급조작 %d건  ·  전도 %d건\n위반 %d건 (중대 %d건)  ·  주행한 시프트 중 위반 0건 %s\n%s" % [
		loaded, _entries.size(), delivered, orders, handling, tips, violations, critical, clean_text,
		_reverse_summary(all_reverse)]
	if loaded == 0:
		return
	_records.show()
	_records.select(preferred)
	_show_record(preferred)
	_records.grab_focus()


func _show_record(index: int) -> void:
	for child in _detail.get_children():
		_detail.remove_child(child)
		child.queue_free()
	_scroll.scroll_vertical = 0
	var key := _records.get_item_id(index)
	var stats := _stats[key]
	var path: String = _entries[key].path
	var metrics: Dictionary = stats.metrics
	_label(_detail, "조작 능력", Kit.GOLD, true)
	_label(_detail, "주행 %.1f초 / %.1f m  ·  최고 속도 %.1f km/h  ·  최대 횡가속 %.1f m/s²" % [
		stats.moving_seconds, metrics.get("distance_m", 0), metrics.get("max_speed_kmh", 0), stats.max_lateral])
	_label(_detail, "배송 %d / %d  ·  급조작 %d건  ·  전도 %d건  ·  최고 전도 위험 %.0f%%" % [
		metrics.get("loads_delivered", 0), metrics.get("loads_total", 0), stats.rules.get("R04", 0),
		stats.tips, 100.0 * float(metrics.get("max_tip_risk", 0))])
	_label(_detail, "산업안전 준수", Kit.GOLD, true)
	var finding := "기록된 위반 %d건  ·  중대 %d건" % [stats.violations.size(), stats.critical]
	if stats.moving_seconds <= 0.0:
		finding += "  ·  주행 평가 자료 부족"
	_label(_detail, finding)

	_label(_detail, "후진 시작 전 %.1f초의 시점과 경적" % stats.window, Kit.GOLD, true)
	_label(_detail, _reverse_summary(stats.reverse))
	var views: PackedStringArray = []
	for mode in stats.view_seconds:
		var caption: String = {"first_person": "운전석", "follow": "추적", "fixed": "고정", "free": "자유", "": "미기록"}.get(mode, mode)
		views.append("%s %.1f초" % [caption, stats.view_seconds[mode]])
	if not views.is_empty():
		_label(_detail, "카메라 사용 시간  %s" % "  /  ".join(views), Kit.SUB)
	if stats.peak_yaw > 0.0:
		_label(_detail, "기록된 운전석 최대 좌우 각도 %.0f°" % stats.peak_yaw, Kit.SUB)
	_label(_detail, "운전석 좌우 각도 %d° 초과를 후방 방향 확인으로 집계합니다. 각도가 기록된 이전 시프트도 같은 기준을 적용합니다." % Analysis.REAR_YAW_DEG, Kit.SUB)

	var actions := HBoxContainer.new()
	_detail.add_child(actions)
	_button(actions, "이 기록 재생", _open_replay.bind(path, 0))
	var moments: Array[Dictionary] = []
	for moment: Dictionary in stats.reverse:
		var timing := ""
		if moment.rear:
			timing += "  ·  시점 %.2f초 전" % moment.look_age
		if moment.horn:
			timing += "  ·  경적 %.2f초 전" % moment.horn_age
		moments.append({"tick": moment.tick, "text": "후진 시작  ·  %s%s" % [Analysis.reverse_status(moment), timing]})
	for violation: Dictionary in stats.violations:
		moments.append({"tick": int(violation.get("tick", 0)),
			"text": "게임 판정  ·  %s" % Analysis.review_detail(violation)})
	if moments.is_empty():
		return
	moments.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.tick < b.tick)
	_label(_detail, "후진 및 안전 위반 구간", Kit.GOLD, true)
	_label(_detail, "항목을 선택하면 해당 시점 5초 전부터 재생합니다.", Kit.SUB)
	for moment in moments:
		var button := _button(_detail, "%s   %s" % [_timestamp(moment.tick, stats.hz), moment.text],
			_open_replay.bind(path, maxi(0, moment.tick - 5 * stats.hz)))
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.tooltip_text = moment.text


static func _timestamp(tick: int, hz: int) -> String:
	var seconds := float(tick) / hz
	return "%02d:%04.1f" % [floori(seconds / 60.0), fmod(seconds, 60.0)]


static func _reverse_summary(moments: Array) -> String:
	if moments.is_empty():
		return "후진 시작 기록 없음"
	var rear := 0
	var horn_only := 0
	var no_look := 0
	var unknown := 0
	for moment: Dictionary in moments:
		if moment.rear:
			rear += 1
		elif moment.horn:
			horn_only += 1
		elif moment.observable:
			no_look += 1
		else:
			unknown += 1
	return "후진 %d회  ·  후방 방향 확인 %d  /  경적만 확인 %d  /  운전석 내 확인 없음 %d  /  판정 불가 %d" % [
		moments.size(), rear, horn_only, no_look, unknown]


func _open_replay(path: String, tick: int) -> void:
	SceneFlow.open_replay(path, tick, "history")


static func _label(parent: Control, caption: String, color := Kit.INK, bold := false) -> Label:
	var label := Kit.label(caption, 17, color, bold)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
	return label


static func _button(parent: Control, caption: String, callback: Callable) -> Button:
	var button := Style.menu_action(caption)
	button.custom_minimum_size = Vector2(0, 35)
	button.pressed.connect(callback)
	parent.add_child(button)
	return button
