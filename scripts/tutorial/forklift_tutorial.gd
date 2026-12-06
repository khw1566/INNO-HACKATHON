extends Node3D

const Course := preload("res://scripts/tutorial/course.gd")
const Kit := preload("res://scripts/ui/ui_kit.gd")
const Style := preload("res://scripts/ui/menu_style.gd")
const ShiftProgress := preload("res://scripts/mission/shift_progress.gd")
const Pallets := preload("res://scripts/map/pallet_builder.gd")
const WorkerVisual := preload("res://scripts/npc/npc_visual.gd")
const STREET_LIMIT := 12.0
const SPEED_DEMO_THRESHOLD := 10.0
const CURVE_LIMIT := 4.0
const TIP_DEMO_TURN_SECONDS := 0.30
const RECOVERY_SECONDS := 4.0
const STOPPED := 0.25
const UNLOAD_STOP_KMH := 0.65
const TRAVEL_LIFT := 0.17
const PARK_LIFT := 0.015
const PARK_CAMERA_YAW := PI + PI * 0.23
const NPC_X := 22.0
const CONTROL_HINT_SECONDS := 5.0
const KEY_RED := Color("#ff4438")
const KEY_SLOT_SECONDS := 0.55
const KEY_DOWN_FRACTION := 0.42
const FIRST_PERSON_BLEND := 1.6
const INSPECTION_BLEND := 0.8
## 안내문 속 키 이름: 단독 대문자·1~4·Space·Backspace 뒤에 조사(로/를/으로), 괄호, 공백이 올 때만. "4 km/h"는 제외한다.
const KEY_PATTERN := "(?<![A-Za-z0-9가-힣/.%])(Backspace|Space|[A-Z]|[1-4])(?=로|를|으로|\\)|\\s|$)(?!\\s*km)"
const INTERLOCK_HINTS := {
	"not_seated": "운전석에 앉아야 움직일 수 있습니다. 점검을 마치고 착석하세요.",
	"no_engine": "시동이 꺼져 있습니다. 중립(2)과 주차 브레이크를 확인하세요. 전원이 꺼져 있으면 I로 켠 뒤 K로 시동하세요.",
	"seat_belt": "안전벨트가 풀려 있습니다. J로 벨트를 매세요.",
	"neutral": "방향 레버가 중립입니다. 전진은 1, 후진은 3을 누르세요.",
	"parking_brake": "주차 브레이크가 체결되어 있습니다. 주변을 확인한 뒤 Space로 해제하세요.",
	"direction_change_moving": "움직이는 동안에는 반대 방향을 선택할 수 없습니다. S로 멈춘 뒤 방향을 바꾸세요.",
	"start_not_seated": "착석해야 시동을 걸 수 있습니다. 점검을 마치고 운전석에 앉으세요.",
	"start_neutral": "방향 레버가 중립이 아니어서 시동이 걸리지 않습니다. 2로 중립을 선택한 뒤 K를 누르세요.",
	"start_parking_brake": "주차 브레이크가 풀려 있어 시동이 걸리지 않습니다. Space로 체결한 뒤 K를 누르세요.",
}

enum Step { START, SPEED, CROSSING, CRUSH, PICKUP, DROP, TIP, UNLOAD, PARK, DONE }

const PRACTICE_BOUNDS := {
	Step.START: Rect2(-3, -3.1, 10, 6.2),
	Step.SPEED: Rect2(-2, -3.1, 18, 6.2),
	Step.CROSSING: Rect2(11, -3.1, 14.5, 6.2),
	Step.CRUSH: Rect2(22, -3.1, 7.5, 6.2),
	Step.PICKUP: Rect2(25, -3.1, 10, 6.2),
	Step.DROP: Rect2(30, -3.1, 15, 6.2),
	Step.TIP: Rect2(39, -12, 16.5, 15.1),
	Step.UNLOAD: Rect2(49, -18.5, 6, 11),
	Step.PARK: Rect2(52, -28, 7, 15),
}
const TITLES := ["점검과 출발", "속도 관리", "보행자 충돌", "포크 아래 협착", "팔레트 적재",
	"화물 낙하", "곡선 전도", "팔레트 하역", "주차와 하차", "튜토리얼 완료"]
const START_CHECKS := ["타이어 상태를 확인하세요.", "포크와 마스트 상태를 확인하세요.",
	"차량 아래 누유 흔적이 있는지 확인하세요.", "계기판 경고와 작동 상태를 확인하세요."]
const INSPECTION_VIEWS := [
	[Vector3(-3.1, 1.0, -1.5), Vector3(0, 0.4, -0.65)],
	[Vector3(-2.2, 1.4, 3.4), Vector3(0, 0.72, 0.70)],
	[Vector3(-2.8, 0.7, -2.5), Vector3(0, 0.02, -0.60)],
]

@onready var truck: ForkliftController = $Forklift
@onready var course: Node3D = $Course
@onready var hud := $Hud

var step := Step.START
var retry := false
var awaiting := false
var recovery_left := 0.0
var blocked_seconds := 0.0
var hit_wall := false
var inspection := 0
var horn_checked := false
var lift_checked := false
var brake_release_checked := false
var approach_checked := false
var stop_checked := false
var unloaded := false
var started_moving := false
var easy := false
var prior_difficulty := ""
var saved_progress: Dictionary
var cargo: RigidBody3D
var carried_pose := Transform3D.IDENTITY
var worker: Node3D
var goal: Label3D
var parking_bay: Node3D
var unload_markings: Node3D
var inspection_view := Marker3D.new()
var header: Label
var prompt: RichTextLabel
var prompt_raw := ""
var key_row: HBoxContainer
var key_caps: Array[PanelContainer] = []
var key_row_text := ""
var key_anim_time := 0.0
var key_rest_style: StyleBoxFlat
var key_down_style: StyleBoxFlat
var key_regex := RegEx.create_from_string(KEY_PATTERN)
var action_button: Button
var blocker_popup: PanelContainer
var blocker_details: RichTextLabel
var blocker_shown := ""
var blocker_message := ""
var control_hint := ""
var control_hint_left := 0.0
var tip_turn_seconds := 0.0
var dismissed_message := ""
var checking_exit := false


var coach_restarts := 0


func _ready() -> void:
	prior_difficulty = GameConfig.difficulty
	easy = SceneFlow.tutorial_difficulty == "easy"
	GameConfig.set_difficulty("easy" if easy else "normal")
	NightCycle.set_night(0.0, true)
	SimClock.reset()
	saved_progress = ShiftProgress.load_data()
	parking_bay = Course.build(course)
	unload_markings = course.get_node("UnloadMarkings")
	worker = WorkerVisual.new()
	course.add_child(worker)
	worker.setup("worker")
	goal = Course.sign_at(course, "", Vector3.ZERO)
	goal.modulate = Course.CYAN
	add_child(inspection_view)
	$CameraRig.setup(self, false)
	$CameraRig.set_mode("follow")
	hud.setup(self, true)
	hud.speedometer.limit_kmh = STREET_LIMIT
	_make_tutorial_overlay()
	truck.input_filter = _filter_input
	truck.body_entered.connect(_on_truck_body_entered)
	EventBus.interlock_blocked.connect(_on_interlock_blocked)
	_enter(Step.START)


func _exit_tree() -> void:
	if not prior_difficulty.is_empty() and is_instance_valid(GameConfig) and prior_difficulty != GameConfig.difficulty:
		GameConfig.set_difficulty.call_deferred(prior_difficulty)


func _make_tutorial_overlay() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 6
	add_child(layer)
	var panel := Kit.glass(14, 10)
	layer.add_child(panel)
	panel.position = Vector2(24, 102)
	panel.custom_minimum_size.x = 590
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 7)
	panel.add_child(stack)
	header = Kit.label("", 26, Kit.GOLD, true)
	stack.add_child(header)
	prompt = _rich_label(19, 565)
	stack.add_child(prompt)
	_make_key_row(stack)
	action_button = Style.menu_action("")
	action_button.focus_mode = Control.FOCUS_NONE
	action_button.pressed.connect(_action)
	stack.add_child(action_button)

	var controls := HBoxContainer.new()
	controls.add_theme_constant_override("separation", 8)
	stack.add_child(controls)
	for item in [["구간 다시 시작 [Backspace]", _restart], ["로비", SceneFlow.to_lobby]]:
		var button := Style.menu_action(item[0])
		button.custom_minimum_size = Vector2(110, 38)
		button.alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.add_theme_font_size_override("font_size", 16)
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(item[1])
		controls.add_child(button)
	_make_blocker_popup(layer)


## 키 이름을 굵은 빨간 글씨로 칠할 수 있는 안내 라벨.
func _rich_label(size_px: int, width: float) -> RichTextLabel:
	var rich := RichTextLabel.new()
	rich.bbcode_enabled = true
	rich.fit_content = true
	rich.scroll_active = false
	rich.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rich.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rich.custom_minimum_size.x = width
	rich.add_theme_font_override("normal_font", Kit.ui_font(false))
	rich.add_theme_font_override("bold_font", Kit.ui_font(true))
	rich.add_theme_font_size_override("normal_font_size", size_px)
	rich.add_theme_font_size_override("bold_font_size", size_px + 1)
	rich.add_theme_color_override("default_color", Kit.INK)
	return rich


func _highlight_keys(text: String) -> String:
	var escaped := text.replace("[", "[lb]")
	var tag := "[b][color=#%s]$1[/color][/b]" % KEY_RED.to_html(false)
	return key_regex.sub(escaped, tag, true)


func _keys_in(text: String) -> PackedStringArray:
	var keys := PackedStringArray()
	for found in key_regex.search_all(text):
		var key := found.get_string(1)
		if not keys.has(key):
			keys.append(key)
	return keys


## 눌러야 할 키를 키캡으로 보여 주고, 순서대로 한 번씩 눌리는 모습을 반복한다.
func _make_key_row(stack: VBoxContainer) -> void:
	key_rest_style = _keycap_style(Color("#2a2f33"), Color("#0e1113"), 5, 3, 7)
	key_down_style = _keycap_style(Color("#5a1d19"), KEY_RED, 2, 7, 3)
	key_down_style.set_border_width_all(2)
	key_row = HBoxContainer.new()
	key_row.add_theme_constant_override("separation", 8)
	key_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(key_row)
	key_row.hide()


func _keycap_style(face: Color, edge: Color, bottom: int, pad_top: int, pad_bottom: int) -> StyleBoxFlat:
	var style := Kit.key_box(face, edge, 6)
	style.border_width_bottom = bottom
	style.content_margin_left = 11
	style.content_margin_right = 11
	style.content_margin_top = pad_top
	style.content_margin_bottom = pad_bottom
	return style


func _set_key_row(keys: PackedStringArray) -> void:
	var joined := " ".join(keys)
	if joined == key_row_text:
		return
	key_row_text = joined
	key_anim_time = 0.0
	for child in key_row.get_children():
		key_row.remove_child(child)
		child.queue_free()
	key_caps.clear()
	if keys.is_empty():
		key_row.hide()
		return
	var caption := Kit.label("입력", 15, Kit.SUB, true)
	caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	key_row.add_child(caption)
	for key in keys:
		var cap := PanelContainer.new()
		cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cap.custom_minimum_size.x = 40
		cap.add_theme_stylebox_override("panel", key_rest_style)
		var glyph := Kit.label(key, 18, KEY_RED, true)
		glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cap.add_child(glyph)
		key_row.add_child(cap)
		key_caps.append(cap)
	key_row.show()


func _process(dt: float) -> void:
	if key_caps.is_empty():
		return
	key_anim_time += dt
	var active := int(key_anim_time / KEY_SLOT_SECONDS) % key_caps.size()
	var down := fmod(key_anim_time, KEY_SLOT_SECONDS) / KEY_SLOT_SECONDS < KEY_DOWN_FRACTION
	for i in key_caps.size():
		var style := key_down_style if i == active and down else key_rest_style
		if key_caps[i].get_theme_stylebox("panel") != style:
			key_caps[i].add_theme_stylebox_override("panel", style)


func _make_blocker_popup(layer: CanvasLayer) -> void:
	blocker_popup = Kit.message(Kit.WARN, 16, 12)
	blocker_popup.name = "ProgressBlockedPopup"
	blocker_popup.custom_minimum_size.x = 430
	layer.add_child(blocker_popup)
	blocker_popup.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	blocker_popup.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	blocker_popup.offset_right = -24
	blocker_popup.offset_top = 158
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 8)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	blocker_popup.add_child(content)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(row)
	var title := Kit.label("진행이 막힌 이유", 21, Kit.WARN, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	var dismiss := Style.menu_action("닫기")
	dismiss.custom_minimum_size = Vector2(66, 32)
	dismiss.alignment = HORIZONTAL_ALIGNMENT_CENTER
	dismiss.add_theme_font_size_override("font_size", 16)
	dismiss.focus_mode = Control.FOCUS_NONE
	dismiss.pressed.connect(_dismiss_blocker)
	row.add_child(dismiss)
	blocker_details = _rich_label(18, 398)
	content.add_child(blocker_details)
	blocker_popup.hide()


func _on_interlock_blocked(event: Dictionary) -> void:
	if awaiting or truck.tipped or checking_exit or step == Step.DONE:
		return
	var reason := str(event.get("reason", ""))
	var hint: String = INTERLOCK_HINTS.get(reason, "")
	if easy:
		hint = "W를 눌러 시동을 거세요." if reason == "no_engine" and truck.seated and step != Step.CRUSH else ""
	elif step == Step.START and reason == "parking_brake":
		if inspection < 4:
			hint = "출발 전 차량과 계기판 점검을 마치세요."
		elif not horn_checked or not lift_checked or truck.hydraulics.lift > TRAVEL_LIFT:
			hint = "출발 전 H로 경적을 확인하고 R로 포크를 올렸다가 F로 주행 높이까지 내리세요."
		else:
			hint = "S로 풋 브레이크를 밟고 1로 전진을 선택한 상태에서 Space로 주차 브레이크를 해제하세요."
	if not hint.is_empty():
		control_hint = hint
		control_hint_left = CONTROL_HINT_SECONDS
		_refresh_blocker()


func _dismiss_blocker() -> void:
	dismissed_message = blocker_shown
	blocker_popup.hide()


func _refresh_blocker() -> void:
	var message := blocker_message if not blocker_message.is_empty() else control_hint
	if message != blocker_shown:
		dismissed_message = ""
		blocker_shown = message
		blocker_details.text = _highlight_keys(message)
	blocker_popup.visible = not message.is_empty() and message != dismissed_message


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.physical_keycode:
		KEY_E:
			_action()
		KEY_BACKSPACE:
			_restart()
		_:
			return
	get_viewport().set_input_as_handled()


func _restart() -> void:
	_enter(Step.START if step == Step.DONE else step, retry if step != Step.DONE else false)


func _enter(next: Step, safe_run := false) -> void:
	if next == step and not prompt_raw.is_empty():
		coach_restarts += 1
	elif step == Step.DONE and next == Step.START:
		coach_restarts = 0
	if truck.tipped:
		$CameraRig.restore_rollover_view()
	if step in [Step.PARK, Step.DONE] and next != Step.PARK:
		$CameraRig.set_follow_reference(NAN)
	step = next
	retry = safe_run or easy
	awaiting = false
	recovery_left = 0.0
	tip_turn_seconds = 0.0
	blocked_seconds = 0.0
	hit_wall = false
	approach_checked = false
	stop_checked = false
	unloaded = false
	started_moving = false
	blocker_message = ""
	control_hint = ""
	control_hint_left = 0.0
	dismissed_message = ""
	checking_exit = false
	worker.hide()
	goal.hide()
	parking_bay.visible = step == Step.PARK
	unload_markings.visible = step == Step.UNLOAD
	if is_instance_valid(cargo):
		if truck.load_model.is_attached():
			truck.load_model.release()
		remove_child(cargo)
		cargo.queue_free()
		cargo = null
	match step:
		Step.START:
			inspection = 0
			horn_checked = false
			lift_checked = false
			brake_release_checked = false
			_place(Vector3(1.8, 0, 0), Vector3.RIGHT, false)
			truck.seated = false
			_show_inspection()
		Step.SPEED:
			_place(Vector3(3.8, 0, 0), Vector3.RIGHT, true, 0.0, 2 if retry else 3)
			_mark("12 km/h 미만 · 정지선", Vector3(14.7, 2.6, -2.6))
		Step.CROSSING:
			_place(Vector3(15.2, 0, 0), Vector3.RIGHT, true, 0, 1)
			worker.position = Vector3(NPC_X, 0, -3.45)
			worker.rotation.y = 0.0
			worker.show()
			_mark("횡단 전 정지선", Vector3(19.5, 2.6, -2.6))
		Step.CRUSH:
			_place(Vector3(25.5, 0, 0), Vector3.RIGHT, true, 0.85)
			worker.position = Vector3(26.65, 0, 0)
			worker.rotation.y = PI
			worker.set_pose("WORK", false)
			worker.show()
			_mark("포크 아래 작업자", Vector3(26.65, 2.55, 0))
		Step.PICKUP:
			_place(Vector3(29.5, 0, 0), Vector3.RIGHT, true, 0, 1)
			_spawn_cargo(Vector3(33.5, 0.015, 0), Vector3.RIGHT)
			_mark("적재 팔레트", Vector3(33.5, 2.35, 0))
		Step.DROP:
			_place(Vector3(34.7, 0, 0), Vector3.RIGHT, true, 0.12, 1 if easy else 2)
			_restore_cargo()
			_mark("정지선", Vector3(43.5, 2.6, -2.6))
		Step.TIP:
			_place(Vector3(43.2, 0, 0), Vector3.RIGHT, true, 0.12, 1)
			_restore_cargo()
			_mark("왼쪽 곡선 · 4 km/h 미만", Vector3(49.4, 2.55, -3.1))
		Step.UNLOAD:
			_place(Vector3(Course.UNLOAD_CENTER.x, 0, -11.8), Vector3.FORWARD, true, 0.12, 1)
			_restore_cargo()
			_mark("하역 구역", Vector3(Course.UNLOAD_CENTER.x, 2.55, Course.UNLOAD_CENTER.y))
		Step.PARK:
			_place(Vector3(Course.PARK_CENTER.x, 0, -16.5), Vector3.FORWARD, true, 0.10, 1)
			$CameraRig.set_mode("follow")
			$CameraRig.set_follow_reference(PARK_CAMERA_YAW)
	_refresh_prompt()


func _place(position: Vector3, direction := Vector3.RIGHT, running := true, lift := 0.0, gear := 2) -> void:
	truck.reset_to(Transform3D(Basis.looking_at(direction, Vector3.UP, true), position))
	truck.apply_snapshot({"lift": lift, "engine_running": running, "seat_belt": running, "parking_brake": true, "gear": gear})
	truck.set_frozen(false)
	truck.seated = true
	truck.interlock.engine_running = running
	truck.input_router.key_state = Contracts.KEY_ON if running else Contracts.KEY_OFF
	truck.input_router.seat_belt = running or easy
	truck.input_router.gear = gear


func _spawn_cargo(position: Vector3, direction: Vector3) -> void:
	cargo = Pallets.build("boxes", "tutorial_pallet")
	cargo.transform = Transform3D(Basis.looking_at(direction, Vector3.UP, true), position)
	add_child(cargo)


func _restore_cargo() -> void:
	_spawn_cargo(truck.position, truck.basis.z)
	truck.load_model.restore_carried(cargo, carried_pose)


func _mark(caption: String, position: Vector3) -> void:
	goal.position = position
	goal.text = caption
	goal.show()


## 점검 시점 사이를 부드럽게 옮기고, 착석하면 난이도에 맞는 시점으로 전환한다.
func _show_inspection() -> void:
	if inspection >= INSPECTION_VIEWS.size():
		$CameraRig.blend_to_mode("follow" if easy else "first_person", FIRST_PERSON_BLEND)
	else:
		var view: Array = INSPECTION_VIEWS[inspection]
		inspection_view.look_at_from_position(truck.to_global(view[0]), truck.to_global(view[1]), Vector3.UP)
		if inspection == 0:
			$CameraRig.set_mode("fixed", inspection_view)
		else:
			$CameraRig.blend_to_mode("fixed", INSPECTION_BLEND, inspection_view)


func _start_checks_done() -> bool:
	return inspection == 4 and horn_checked and lift_checked and truck.hydraulics.lift <= TRAVEL_LIFT


func _filter_input(input: Contracts.InputState) -> void:
	# 유압 판정 전에 차단해 NPC가 있는 동안 포크가 실제로 움직이지 않게 한다.
	# 출력만 제한하므로 키보드와 콕핏 조작은 같은 연습 절차를 거친다.
	if step == Step.START:
		if easy:
			if inspection < 3:
				input.key_state = Contracts.KEY_OFF
			if not _start_checks_done():
				input.throttle = 0.0
				input.parking_brake = true
				input.direction = Contracts.DIR_NEUTRAL
			return
		if inspection < 3:
			input.key_state = Contracts.KEY_OFF
			input.parking_brake = true
			input.direction = Contracts.DIR_NEUTRAL
		elif inspection < 4 or not horn_checked or not lift_checked or truck.hydraulics.lift > TRAVEL_LIFT:
			input.parking_brake = true
			input.direction = Contracts.DIR_NEUTRAL
		elif not brake_release_checked:
			if input.parking_brake:
				input.throttle = 0.0
			elif input.service_brake >= 0.35 and input.direction == Contracts.DIR_FORWARD:
				brake_release_checked = true
				blocker_message = ""
			else:
				input.parking_brake = true
				input.throttle = 0.0
				blocker_message = "주차 브레이크 해제 조건을 충족하지 않았습니다. S를 밟고 1로 전진을 선택한 뒤 Space를 누르세요."
		if inspection < 4 or not horn_checked or not lift_checked:
			truck.input_router.parking_brake = true
	elif step == Step.CRUSH:
		var worker_under_forks := worker.position.z < 2.8
		if worker_under_forks and (absf(input.lift) > 0.05 or absf(input.tilt) > 0.05 or absf(input.side_shift) > 0.05):
			if retry:
				blocker_message = "작업자가 포크 아래에 있습니다. H로 경적을 울리고 작업자가 벗어날 때까지 기다리세요."
			elif not awaiting:
				_pause("협착 위험. 작업자가 포크 아래에 있을 때는 포크를 조작하지 마세요.", true)
		if worker_under_forks:
			input.lift = 0.0
			input.tilt = 0.0
			input.side_shift = 0.0
		input.parking_brake = true
		input.direction = Contracts.DIR_NEUTRAL
		truck.input_router.parking_brake = true


func _physics_process(dt: float) -> void:
	var st := truck.get_state()
	if control_hint_left > 0.0:
		control_hint_left -= dt
		if control_hint_left <= 0.0 or truck.interlock.drive_allowed:
			control_hint_left = 0.0
			control_hint = ""
			_refresh_blocker()
	if step == Step.DONE:
		return
	if awaiting:
		recovery_left -= dt
		if recovery_left <= 0.0:
			_restart()
		else:
			_refresh_prompt()
		return
	if truck.tipped:
		if truck.tip_lock:
			_enter(step, retry or step == Step.TIP)
			hud.show_message("구간 복구 완료 · 포크를 낮추고 회전 전에 감속하세요.", Kit.OK, 3.0)
		else:
			_refresh_prompt()
		return
	var p := truck.global_position
	var speed := absf(st.speed_kmh)
	var stopped := speed < STOPPED
	var bounds: Rect2 = PRACTICE_BOUNDS[step]
	if p.y < -1.0 or not bounds.has_point(Vector2(p.x, p.z)):
		_pause("연습 구역을 벗어났습니다. 구간을 다시 시작하세요.")
		return
	if hit_wall:
		_pause("차량이 통로 벽에 닿았습니다. 구간 시작 위치로 돌아갑니다.")
		return
	var input := truck.last_input
	var trying_to_drive := truck.interlock.drive_allowed and input.throttle > 0.4 and input.service_brake < 0.05
	blocked_seconds = blocked_seconds + dt if trying_to_drive and stopped else 0.0
	if blocked_seconds >= 2.0:
		_pause("차량이 앞으로 움직이지 못합니다. 구간 시작 위치로 돌아갑니다.")
		return
	if step in [Step.DROP, Step.TIP] and not truck.load_model.is_attached():
		_pause("화물이 작업 위치 밖에서 포크를 벗어났습니다. 이 구간을 다시 시도하세요.")
		return
	match step:
		Step.START:
			if inspection == 4:
				horn_checked = horn_checked or st.horn
				lift_checked = lift_checked or st.lift > 0.085
			if (easy or brake_release_checked) and p.x >= 2.85 and speed > 0.5:
				_enter(Step.SPEED)
		Step.SPEED:
			if not retry and speed >= SPEED_DEMO_THRESHOLD:
				_pause("제한속도에 가까워지면 정지에 더 긴 거리가 필요합니다. 재도전에서는 일찍 감속하세요.", true)
			elif p.x > 14.65:
				_pause("정지선을 넘었습니다. 선 앞에 정지하세요.")
			elif p.x > 12.4 and stopped:
				_enter(Step.CROSSING)
		Step.CROSSING:
			_crossing(dt, st, p, stopped)
		Step.CRUSH:
			if retry and st.horn and stopped and st.parking_brake:
				approach_checked = true
			if approach_checked and worker.position.z < 3.3:
				_walk_worker(dt, 3.3)
			if worker.position.z >= 2.8:
				blocker_message = ""
				if stopped and st.lift <= TRAVEL_LIFT:
					_enter(Step.PICKUP)
		Step.PICKUP:
			if stopped and (easy or st.parking_brake) and st.load_attached and st.lift >= 0.09 and st.lift <= TRAVEL_LIFT:
				carried_pose = truck.load_model.fork_mount.global_transform.affine_inverse() * cargo.global_transform
				_enter(Step.DROP)
			elif st.load_attached:
				blocker_message = _pickup_blocker(st, stopped)
			elif p.x > 34.0:
				_pause("팔레트 정렬 위치를 지나쳤습니다. 포크를 낮추고 팔레트 정면으로 접근하세요.")
			elif not st.load_attached and Vector2(cargo.position.x - 33.5, cargo.position.z).length() > 0.9:
				_pause("팔레트가 적재 위치에서 밀려났습니다. 차량과 팔레트를 시작 위치로 돌립니다.")
			else:
				blocker_message = ""
		Step.DROP:
			_drop(st, p, speed, stopped)
		Step.TIP:
			_curve(st, p, speed, dt)
		Step.UNLOAD:
			_update_unload(speed)
		Step.PARK:
			if checking_exit:
				blocker_message = _exit_blocker(st)
				checking_exit = not blocker_message.is_empty()
	_refresh_prompt()


func _on_truck_body_entered(body: Node) -> void:
	if body is CollisionObject3D and (body.collision_layer & Contracts.LAYER_BUILDING) != 0:
		hit_wall = true


## 화물을 실었는데 다음 단계로 넘어가지 않을 때 빠진 조건을 하나씩 알려 준다.
func _pickup_blocker(st: Contracts.VehicleState, stopped: bool) -> String:
	if st.lift > TRAVEL_LIFT:
		return "화물을 너무 높이 들었습니다(현재 %.2f m). F로 바닥에서 조금 뜬 주행 높이까지 내리세요." \
			% hud.fork_height_above_ground(st)
	if not stopped:
		return "차량이 아직 움직이고 있습니다. S로 감속하고 멈추면 키를 놓으세요." if easy else "차량이 아직 움직이고 있습니다. S로 완전히 멈추세요."
	if not easy and not st.parking_brake:
		return "주차 브레이크가 풀려 있습니다. Space로 체결하세요."
	if st.lift < 0.09:
		return "화물이 아직 바닥에 닿아 있습니다. R로 조금만 들어 올리세요."
	return ""


func _update_unload(speed: float) -> void:
	if truck.load_model.is_attached():
		unloaded = false
		blocker_message = ""
		return
	if cargo.has_meta("fell_cause"):
		_pause("팔레트가 떨어졌습니다. 먼저 멈춘 뒤 포크를 낮춰 하역하세요.")
		return
	if not _pallet_in_unload_bay():
		unloaded = false
		blocker_message = "팔레트가 하역 구역 밖에 있습니다.\n포크를 다시 넣고 R로 들어 표시된 틀 안에 내려놓으세요."
		return
	if speed >= UNLOAD_STOP_KMH:
		if not unloaded:
			blocker_message = "팔레트가 하역 구역에 있습니다. 차량을 멈춘 뒤 포크를 빼세요."
		return
	unloaded = true
	blocker_message = ""
	if not truck.load_model.is_withdrawing_from(cargo):
		_enter(Step.PARK)


func _pallet_in_unload_bay() -> bool:
	var point := cargo.global_position
	return Course.UNLOAD_BAY.has_point(Vector2(point.x, point.z))


func _crossing(dt: float, st: Contracts.VehicleState, p: Vector3, stopped: bool) -> void:
	if p.x >= 16.4 and p.x < 19.55 and st.horn:
		approach_checked = true
	if p.x >= 16.5 or started_moving:
		started_moving = true
		_walk_worker(dt, 3.8)
	if p.x >= 17.0 and p.x < 19.55 and stopped and approach_checked:
		stop_checked = true
	if p.x >= 19.55 and (not stop_checked or worker.position.z < 3.0):
		if not retry:
			# 접촉 직전 상황을 재현한 뒤 안전 주행으로 전환한다.
			worker.position.z = 0.0
			_pause("보행자 충돌 위험. 교차로 전에 감속하고 보행자가 지나갈 때까지 정지하세요.", true)
		else:
			_pause("경적을 울리고 정지선 앞에서 멈춘 뒤, 보행자가 통로 밖으로 나갈 때까지 기다리세요.")
	elif p.x >= 23.5 and absf(p.z) < 2.6:
		_enter(Step.CRUSH)


func _walk_worker(dt: float, end: float) -> void:
	var before := worker.position.z
	worker.position.z = move_toward(before, end, dt * 1.45)
	var moving := worker.position.z < end
	var pose := "WALK" if moving else "IDLE"
	worker.set_pose(pose, false)
	worker.animate(dt, pose, 1.45 if moving else 0.0)


func _drop(st: Contracts.VehicleState, p: Vector3, speed: float, stopped: bool) -> void:
	if not retry and speed >= 3.5 and truck.last_input.service_brake >= 0.64:
		truck.load_model.drop_fell("tutorial_hard_brake")
		_pause("급제동으로 화물이 앞으로 떨어졌습니다. 낮은 포크 위치를 유지하고 정지 여유를 확보하세요.", true)
	elif retry and speed >= 3.2 and truck.last_input.service_brake >= 0.64:
		_pause("화물 운반 중 속도가 높거나 제동이 급합니다. 일찍 감속해 정지선 앞에서 멈추세요.")
	elif p.x > 43.45:
		_pause("정지선을 넘었습니다. 정지 여유를 확보하세요.")
	elif p.x > 41.0 and stopped and st.lift <= TRAVEL_LIFT and absf(p.z) < 2.6:
		_enter(Step.TIP)


func _curve(st: Contracts.VehicleState, p: Vector3, speed: float, dt: float) -> void:
	if not retry and p.x >= 45.0 and st.lift >= 0.48 and speed >= 1.2 and truck.last_input.steer > 0.22:
		tip_turn_seconds += dt
		if tip_turn_seconds >= TIP_DEMO_TURN_SECONDS:
			truck.start_lateral_rollover(truck.last_input.steer, "tutorial")
		return
	tip_turn_seconds = 0.0
	if retry and p.x >= 45.5 and (st.lift > TRAVEL_LIFT or speed >= CURVE_LIMIT):
		_pause("곡선 진입 전 포크를 낮추고 속도를 4 km/h 미만으로 줄이세요.")
	elif p.z <= -9.3 and p.x > 49.4 and p.x < 54.6 and truck.global_basis.z.dot(Vector3.FORWARD) > 0.75:
		if st.lift <= TRAVEL_LIFT and speed < CURVE_LIMIT:
			_enter(Step.UNLOAD)
		else:
			_pause("곡선에서는 포크를 낮추고 4 km/h 미만으로 주행하세요.", true)
	elif p.x > 55.1 or (p.z < -6.5 and p.x < 48.5):
		_pause("곡선 표시를 따라 왼쪽으로 회전하세요.")


func _parking_position(st: Contracts.VehicleState) -> bool:
	return Course.parking_pose_aligned(st.transform)


func _pause(message: String, demo_completed := false) -> void:
	awaiting = true
	recovery_left = RECOVERY_SECONDS
	if demo_completed:
		retry = true
	truck.set_frozen(true)
	blocker_message = message
	dismissed_message = ""
	_refresh_prompt()


func _action() -> void:
	if step == Step.DONE:
		SceneFlow.to_lobby()
	elif awaiting:
		_restart()
	elif step == Step.START:
		if inspection < 3:
			inspection += 1
			_show_inspection()
			if inspection == 3:
				truck.seated = true
		elif inspection == 3:
			var state := truck.get_state()
			if state.engine_running:
				inspection = 4
				blocker_message = ""
			else:
				dismissed_message = ""
				if easy:
					blocker_message = "W를 눌러 시동을 건 뒤 계기판을 확인하세요."
				else:
					blocker_message = INTERLOCK_HINTS["seat_belt"] if not state.seat_belt else INTERLOCK_HINTS["no_engine"]
	elif step == Step.PARK:
		dismissed_message = ""
		_try_exit(truck.get_state())
	_refresh_prompt()


func _try_exit(st: Contracts.VehicleState) -> void:
	control_hint = ""
	control_hint_left = 0.0
	blocker_message = _exit_blocker(st)
	checking_exit = not blocker_message.is_empty()
	if checking_exit:
		return
	if easy:
		truck.interlock.reset()
		truck.input_router.reset()
		truck.input_router.seat_belt = false
		st.key_state = Contracts.KEY_OFF
		truck.apply_snapshot({"engine_running": false, "seat_belt": false, "parking_brake": true})
	truck.seated = false
	truck.set_frozen(true)
	step = Step.DONE
	goal.hide()


func _exit_blocker(st: Contracts.VehicleState) -> String:
	if not _parking_position(st):
		return "차량이 주차 위치에 맞지 않습니다.\n틀 안에서 앞바퀴를 노란 선에 맞추세요."
	if absf(st.speed_kmh) >= STOPPED:
		return "차량이 아직 움직이고 있습니다. S로 감속하고 멈추면 키를 놓으세요." if easy else "차량이 아직 움직이고 있습니다. S로 완전히 멈추세요."
	if easy:
		return "F로 포크를 바닥까지 내린 뒤 하차하세요." if st.lift > PARK_LIFT else ""
	if not st.parking_brake:
		return "주차 브레이크가 풀려 있습니다. Space로 체결한 뒤 하차하세요."
	if st.direction != Contracts.DIR_NEUTRAL:
		return "방향 레버가 중립이 아닙니다. 2로 중립을 선택하세요."
	if st.lift > PARK_LIFT:
		return "포크가 올라가 있습니다. F를 눌러 최저 위치까지 내리세요."
	if st.engine_running or st.key_state != Contracts.KEY_OFF:
		return "시동 또는 전원이 켜져 있습니다. I로 전원을 끄세요."
	if st.seat_belt:
		return "안전벨트를 착용 중입니다. J로 벨트를 푸세요."
	return ""


func get_hud_data() -> Dictionary:
	var data := saved_progress.duplicate()
	@warning_ignore("integer_division")
	var elapsed := SimClock.tick / Contracts.PHYSICS_HZ
	@warning_ignore("integer_division")
	data["clock_text"] = "%02d:%02d" % [elapsed / 60, elapsed % 60]
	data["order_text"] = TITLES[step]
	data["progress"] = [int(step), Step.DONE]
	if step == Step.PARK:
		data["target_pos"] = Vector3(Course.PARK_CENTER.x, 0, Course.PARK_CENTER.y)
	elif goal.visible:
		data["target_pos"] = goal.global_position
	return data


func get_coach_data() -> Dictionary:
	return {"stage": int(step), "complete": step == Step.DONE, "guided_retry": retry,
		"restarts": coach_restarts, "hint": prompt_raw, "blocker": blocker_shown,
		"available_action": action_button.text if action_button.visible else ""}


func get_minimap_zones() -> Array[Dictionary]:
	return Course.minimap_zones()


func _refresh_prompt() -> void:
	var st := truck.get_state()
	var parked := step == Step.PARK and _parking_position(st)
	var ready_to_unload := step == Step.UNLOAD and not unloaded and is_instance_valid(cargo) and _pallet_in_unload_bay()
	var heading: String = "%d/%d   %s" % [step + 1, Step.DONE, TITLES[step]] if step != Step.DONE else TITLES[step]
	header.text = "쉬움  ·  " + heading if easy else heading
	var message := ""
	var button := ""
	if awaiting:
		message = "%d초 후 이 구간을 자동으로 다시 시작합니다." % ceili(recovery_left)
		button = "다시 시작 [E]"
	elif truck.tipped:
		message = "높이 든 화물 때문에 차체가 곡선 바깥으로 기웁니다." if step == Step.TIP and not retry \
			else "차체가 전도됐습니다."
		message += "\n차체가 멈추면 자동으로 구간을 복구합니다."
	else:
		match step:
			Step.START:
				if inspection < 3:
					message = START_CHECKS[inspection]
					button = "상태 확인 [E]"
				elif easy and not st.engine_running:
					message = "W로 시동하세요. 안전벨트는 자동으로 착용합니다."
				elif not st.seat_belt:
					message = "착석했습니다. 중립과 주차 브레이크를 확인하고 J로 안전벨트를 매세요."
				elif not st.engine_running:
					message = "I로 전원을 켜고 K로 시동하세요. 방향 레버는 중립, 주차 브레이크는 체결 상태입니다."
				elif inspection == 3:
					message = START_CHECKS[3]
					button = "계기판 확인 [E]"
				elif not horn_checked or not lift_checked or st.lift > TRAVEL_LIFT:
					message = "정차 상태에서 H로 경적을 울리고 R로 포크를 올렸다가 F로 주행 높이까지 내리세요."
				elif easy:
					message = "주변을 확인한 뒤 W로 출발하세요. A / D로 조향하고 S로 감속하세요."
				else:
					message = "S를 밟고 1로 전진을 선택한 상태에서 Space로 주차 브레이크를 해제하세요. 주변을 확인하고 W로 출발하세요."
			Step.SPEED:
				if easy:
					message = "W로 직진하세요. 노란 정지선 앞에서 S로 감속하고 멈추면 키를 놓으세요. 멈춘 뒤 S를 누르면 후진합니다."
				else:
					message = "%.0f km/h 미만으로 주행하고 노란 정지선 전에 멈추세요." % STREET_LIMIT if retry else "체험 · 3단에서 제한속도에 가까워지면 정지 여유가 얼마나 줄어드는지 확인하세요."
			Step.CROSSING:
				message = "통로 전에 감속하고 H로 경적을 울리세요. 정지선 앞에서 멈추고 작업자가 지나간 뒤 출발하세요." if retry else "체험 · 정지선까지 계속 전진해 작업자가 횡단할 때의 위험을 확인하세요."
			Step.CRUSH:
				message = "정차 상태에서 H로 작업자에게 알리세요. 작업자가 벗어난 뒤 F로 포크를 내리세요." if retry else "체험 · 포크 아래에 작업자가 있습니다. F로 내리기를 시도하세요."
			Step.PICKUP:
				if easy:
					message = "낮은 포크를 팔레트 구멍에 맞춰 W로 천천히 접근하세요. 정차한 뒤 R로 팔레트를 살짝 들어 올리세요. 너무 높으면 F로 내리세요."
				else:
					message = "1단에서 낮은 포크를 팔레트 포켓에 맞춰 삽입하세요. S로 멈추고 Space로 주차 브레이크를 체결한 뒤, R로 화물이 바닥에서 살짝 뜰 만큼만 들어 올리세요. 너무 높이 들면 F로 내리세요."
			Step.DROP:
				if easy:
					message = "포크를 낮게 유지하고 W로 서행하세요. 정지선 앞에서 일찍 감속해 화물이 떨어지지 않도록 멈추세요."
				else:
					message = "포크를 낮게 유지하세요. 4로 1단을 선택해 서행하고 정지선 전에 멈추세요." if retry else "체험 · 2단으로 직진해 5 km/h까지 가속한 뒤 W를 놓고 S를 깊게 밟으세요."
			Step.TIP:
				message = "포크를 낮게 두고 곡선 전에 4 km/h 미만으로 감속하세요. 왼쪽 곡선을 따라 조향하세요." if retry else "체험 · 정차 중 R로 포크를 절반 이상 올리세요. 곡선에 진입하며 A를 눌러 왼쪽으로 돌아보세요."
			Step.UNLOAD:
				if unloaded:
					message = "후방을 확인하고 S로 후진해 포크를 뺀 뒤 멈추세요." if easy else "하역 위치 확인. 후방을 확인하고 3으로 후진해 포크를 빼낸 뒤 멈추세요."
				else:
					message = "팔레트 중심을 하역 틀 안에 맞추세요. 멈춘 뒤 F로 바닥에 내려놓으세요."
			Step.PARK:
				if parked and absf(st.speed_kmh) < STOPPED:
					message = "F로 포크를 바닥까지 내린 뒤 E로 하차하세요. 주차 브레이크와 시동은 자동으로 정리됩니다." if easy else "주차 위치 확인\n2 중립 → Space 주차 브레이크 → F 포크 내리기 → I 전원 끄기 → J 벨트 풀기 → E 하차"
				else:
					message = "화살표를 따라 주차 틀 안으로 들어가세요. 차량 전체를 틀 안에 두고 앞바퀴를 노란 정지선에 맞춰 멈추세요."
				button = "하차 시도 [E]"
			Step.DONE:
				message = "운행 전 점검, 위험 대응, 주차 및 하차를 모두 마쳤습니다."
				button = "로비로 돌아가기 [E]"
	if easy and not awaiting and not truck.tipped and step in [Step.SPEED, Step.CROSSING, Step.CRUSH, Step.PICKUP, Step.DROP, Step.TIP, Step.UNLOAD, Step.PARK] \
			and not st.engine_running:
		message += "\nW를 눌러 시동을 거세요."
	elif not easy and not awaiting and not truck.tipped and step in [Step.SPEED, Step.CROSSING, Step.CRUSH, Step.PICKUP, Step.DROP, Step.TIP, Step.UNLOAD, Step.PARK] \
			and not st.engine_running and not parked:
		message += "\n시동이 꺼져 있습니다. 중립(2)과 주차 브레이크를 확인한 뒤 K로 다시 시동하세요."
	elif not easy and not awaiting and not truck.tipped and step in [Step.SPEED, Step.CROSSING, Step.PICKUP, Step.DROP, Step.TIP, Step.UNLOAD, Step.PARK] \
			and not st.seat_belt and not parked:
		message += "\n이동하려면 J로 안전벨트를 착용하세요."
	elif not easy and not awaiting and not truck.tipped and step in [Step.SPEED, Step.CROSSING, Step.PICKUP, Step.DROP, Step.TIP, Step.UNLOAD, Step.PARK] \
			and st.parking_brake and not parked and not ready_to_unload:
		if step != Step.TIP or retry or st.lift >= 0.48:
			message += "\n출발할 때 1로 전진을 선택하고 Space로 주차 브레이크를 해제하세요." if not unloaded \
				else "\n후진을 선택한 상태에서 Space로 주차 브레이크를 해제하세요."
	if prompt_raw != message:
		prompt_raw = message
		prompt.text = _highlight_keys(message)
		_set_key_row(_keys_in(message))
	_refresh_blocker()
	action_button.visible = not button.is_empty()
	if action_button.text != button:
		action_button.text = button
