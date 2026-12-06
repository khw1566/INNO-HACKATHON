extends Node3D

const Style = preload("res://scripts/ui/menu_style.gd")
const Kit = preload("res://scripts/ui/ui_kit.gd")
const Review = preload("res://scripts/ui/results.gd")
const Lobby = preload("res://scripts/ui/lobby.gd")
const Mock = preload("res://scripts/ui/mock_data.gd")
const Timeline = preload("res://scripts/ui/review_timeline.gd")
const Settings = preload("res://scripts/ui/lobby_settings.gd")
const ReplayStage = preload("res://scripts/replay/replay_stage.gd")
const Analysis = preload("res://scripts/replay/driving_analysis.gd")
const VehicleMarkersScript = preload("res://scripts/vehicle/vehicle_markers.gd")
const HZ := Contracts.PHYSICS_HZ
const PLAYER_CAMERA := 4
const ROLLOVER_LEAD_TICKS := 3 * HZ
const ROLLOVER_TAIL_TICKS := 7 * HZ

@onready var stage: ReplayStage = $Stage
@onready var player: ReplayPlayer = stage.player
@onready var rig: Node3D = stage.camera_rig
@onready var vehicle: Node3D = stage.vehicle
@onready var trail: ReplayTrailRenderer = stage.trail

var title: Label
var status: Label
var readings: Label
var view_readout: Label
var warning: Label
var play_button: Button
var time_label: Label
var slider: HSlider
var transport: HBoxContainer
var timeline: Timeline
var input_bars: Array[ProgressBar] = []
var camera_choice: OptionButton
var fixed_camera: OptionButton
var markers: Array[Node3D] = []
var violations: Array[Dictionary] = []
var feedback: Dictionary = {}
var camera_mode := 0
var available := false
var proximity: MeshInstance3D
var overhead := Marker3D.new()
var _rollover_tick := -1
var _rollover_camera_yaw := 0.0
var _has_recorded_camera := false
var _cab_eye: Node3D


func _ready() -> void:
	Settings.load_and_apply(get_viewport(), self)
	for marker in stage.replay_cameras.get_children():
		markers.append(marker as Node3D)
	add_child(overhead)
	update_overhead()
	build_proximity_ring()
	build_ui()
	player.tick_changed.connect(update_view)
	player.finished.connect(refresh_play_button)
	var path: String = SceneFlow.last_replay_path
	var report: Dictionary = SceneFlow.last_report
	if not path.is_empty() and SceneFlow.replay_return in ["lobby", "history"]:
		report = ReplayIO.read_report(path)
	if SceneFlow.sample_review:
		available = player.load_data(Mock.replay(report))
	else:
		available = player.load(path)
	if not available:
		status.text = player.error if not player.error.is_empty() else "리플레이를 열 수 없습니다."
		transport.hide()
		slider.editable = false
		set_camera_mode(2)
		return
	markers.clear()
	for marker in stage.replay_cameras.get_children():
		markers.append(marker as Node3D)

	feedback = SceneFlow.last_feedback if SceneFlow.replay_return == "results" else {}
	if feedback.is_empty() and not path.is_empty():
		var sidecar := path.trim_suffix(".json") + ".feedback.json"
		if FileAccess.file_exists(sidecar):
			var recorded: Variant = JSON.parse_string(FileAccess.get_file_as_string(sidecar))
			if recorded is Dictionary:
				feedback = recorded
	if feedback.is_empty() and not report.is_empty():
		feedback = Mock.feedback(report)
	var prefix := "예시 리플레이" if SceneFlow.sample_review else "리플레이"
	title.text = "%s  /  %s" % [prefix, Lobby.scenario_name(str(player.header.get("scenario_id", "")))]
	status.text = Lobby.difficulty_name(str(player.header.get("difficulty", "")))
	slider.max_value = maxi(1, player.duration_ticks)
	build_markers(report)
	_setup_rollover_view()
	_has_recorded_camera = player.snapshots.any(func(sample: Dictionary) -> bool: return sample.has("view"))
	_cab_eye = VehicleMarkersScript.find(vehicle.get_node_or_null("Visual"), "EyePoint")
	var has_look := player.inputs.any(func(row: Dictionary) -> bool:
		var look: Array = row["in"].get("look", [])
		return look.size() >= 2 and (float(look[0]) != 0.0 or float(look[1]) != 0.0))
	if _has_recorded_camera or has_look:
		camera_choice.add_item("플레이어 시점" if _has_recorded_camera else "운전석 각도 재현")
	player.seek(maxi(0, SceneFlow.replay_start_tick))
	var from_history := SceneFlow.replay_return == "history"
	set_camera_mode(PLAYER_CAMERA if from_history and camera_choice.item_count > PLAYER_CAMERA else 0)
	if from_history:
		player.play()
		refresh_play_button()


func build_ui() -> void:
	var screen := Control.new()
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.theme = Style.lobby_theme()
	$CanvasLayer.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 14)
	screen.add_child(header)
	header.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	header.offset_left = 34
	header.offset_right = -34
	header.offset_top = 24
	Review.button(header, "돌아가기", SceneFlow.back_from_replay)
	var banner := Review.section(header, "기록")
	title = Kit.label("리플레이", 24, Kit.INK, true)
	banner.add_child(title)
	status = Kit.label("", 16, Kit.SUB)
	banner.add_child(status)
	var angles := VBoxContainer.new()
	header.add_child(angles)
	camera_choice = OptionButton.new()
	for label in ["따라가기", "위쪽", "고정 카메라", "자유 시점"]:
		camera_choice.add_item(label)
	camera_choice.tooltip_text = "자유 시점: WASD 이동, 마우스 오른쪽 버튼을 누른 채 시야 이동"
	camera_choice.item_selected.connect(set_camera_mode)
	angles.add_child(camera_choice)
	fixed_camera = OptionButton.new()
	for marker in markers:
		var names := {"Top": "공장 전경", "Dock": "하역장", "Warehouse": "창고", "Gate": "정문"}
		fixed_camera.add_item(names.get(str(marker.name), str(marker.name)))
	angles.add_child(fixed_camera)
	fixed_camera.item_selected.connect(func(_index: int) -> void: set_camera_mode(2))
	fixed_camera.hide()

	var readout := PanelContainer.new()
	readout.add_theme_stylebox_override("panel", Style.surface(Color("#253128"), 18, 15, true))
	screen.add_child(readout)
	readout.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	readout.offset_left = -354
	readout.offset_right = -34
	readout.offset_top = 159
	var gauges := VBoxContainer.new()
	gauges.add_theme_constant_override("separation", 7)
	readout.add_child(gauges)
	gauges.add_child(Kit.label("기록된 장비 상태", 18, Kit.GOLD, true))
	readings = Kit.label("속도   —\n포크 높이   —\n전도 위험   —", 18, Kit.INK)
	gauges.add_child(readings)
	view_readout = Kit.label("", 15, Kit.SUB)
	gauges.add_child(view_readout)
	view_readout.hide()
	for label in ["조향", "가속", "브레이크", "승강 레버"]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 7)
		var name_label := Kit.label(label, 15, Kit.SUB)
		name_label.custom_minimum_size.x = 77
		row.add_child(name_label)
		var meter := ProgressBar.new()
		meter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		meter.show_percentage = false
		meter.custom_minimum_size.y = 9
		meter.max_value = 1.0
		meter.step = 0.01
		meter.add_theme_stylebox_override("background", Style.surface(Color("#1a211c"), 0, 0))
		meter.add_theme_stylebox_override("fill", Style.surface(Kit.GOLD, 0, 0))
		row.add_child(meter)
		gauges.add_child(row)
		input_bars.append(meter)
	warning = Kit.label("", 17, Kit.WARN)
	warning.custom_minimum_size.x = 280
	warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gauges.add_child(warning)
	warning.hide()

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Style.surface(Color("#202922"), 18, 10, true))
	screen.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	panel.offset_left = 34
	panel.offset_right = -34
	panel.offset_top = -166
	panel.offset_bottom = -24
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	panel.add_child(box)
	time_label = Kit.label("00:00 / 00:00", 20, Kit.INK, true)
	box.add_child(time_label)
	timeline = Timeline.new()
	timeline.custom_minimum_size.y = 14
	box.add_child(timeline)
	slider = HSlider.new()
	slider.custom_minimum_size.y = 22
	slider.focus_mode = Control.FOCUS_NONE
	slider.value_changed.connect(func(value: float) -> void: player.seek(roundi(value)))
	box.add_child(slider)
	transport = HBoxContainer.new()
	transport.add_theme_constant_override("separation", 10)
	box.add_child(transport)
	play_button = Review.button(transport, "재생", toggle_play)
	play_button.custom_minimum_size.x = 100
	Review.button(transport, "처음으로", func() -> void: player.seek(0))
	Review.button(transport, "−5초", skip.bind(-5))
	Review.button(transport, "+5초", skip.bind(5))
	var speed := OptionButton.new()
	for multiplier in ReplayPlayer.SPEEDS:
		speed.add_item("%s×" % multiplier)
	speed.select(2)
	speed.item_selected.connect(func(index: int) -> void: player.set_speed(ReplayPlayer.SPEEDS[index]))
	transport.add_child(speed)
	var overlay := CheckButton.new()
	overlay.text = "주행 궤적 · 위험 지점"
	overlay.button_pressed = true
	overlay.toggled.connect(func(on: bool) -> void:
		trail.visible = on
		update_view(player.current_tick)
	)
	transport.add_child(overlay)
	var verified: Dictionary = SceneFlow.replay_verification
	if int(verified.get("checked", 0)) > 0:
		var mismatches: Array = verified.get("mismatches", [])
		var color := Kit.OK if mismatches.is_empty() else Kit.WARN
		var caption := "● 체크섬 일치" if mismatches.is_empty() else "● 체크섬 불일치"
		var lamp := Kit.label(caption, 15, color, true)
		lamp.mouse_filter = Control.MOUSE_FILTER_PASS
		if mismatches.is_empty():
			lamp.tooltip_text = "검사한 스냅샷 %d개" % int(verified.checked)
		else:
			lamp.tooltip_text = "불일치 %d건 · 첫 불일치 틱 %d" % [mismatches.size(), int(mismatches[0].tick)]
		var gap := Control.new()
		gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		transport.add_child(gap)
		transport.add_child(lamp)


func build_markers(report: Dictionary) -> void:
	var entries: Array[Dictionary] = []
	for item: Dictionary in report.get("violations", []):
		violations.append(item)
	for event: Dictionary in player.events:
		match str(event.get("signal", "")):
			"violation":
				if report.get("violations", []).is_empty():
					violations.append(event)
			"hazard_started", "hazard_resolved":
				entries.append({"tick": event.get("tick", 0),
					"color": Kit.GOLD if event.signal == "hazard_started" else Kit.OK})
			"tip_over":
				entries.append({"tick": event.get("tick", 0), "color": Kit.BAD})
	entries.append_array(violations)
	timeline.set_markers(entries, player.duration_ticks)


func update_view(tick: int) -> void:
	slider.set_value_no_signal(tick)
	time_label.text = "%s / %s" % [Review.time_text(float(tick) / HZ), Review.time_text(float(player.duration_ticks) / HZ)]
	var state := player.state_at(tick)
	readings.text = "속도   %.1f km/h\n포크 높이   %.2f m\n전도 위험   %.0f%%" % [
		absf(state.speed_kmh), maxf(0.0, state.fork_tip_height - state.transform.origin.y), state.tip_risk * 100.0]
	var input := player.input_at(tick)
	var recorded := player.recorded_view() if _has_recorded_camera else {}
	view_readout.visible = not recorded.is_empty() or camera_mode == PLAYER_CAMERA or input.look != Vector2.ZERO
	if recorded.get("mode") == "first_person" or (recorded.is_empty() and input.look != Vector2.ZERO):
		view_readout.text = "운전석 좌우 %+.0f° · 상하 %+.0f°" % [rad_to_deg(input.look.x), rad_to_deg(input.look.y)]
	elif not recorded.is_empty():
		view_readout.text = "플레이어 시점  %s" % {"follow": "추적", "fixed": "고정", "free": "자유"}.get(recorded.mode, recorded.mode)
	else:
		view_readout.text = "원본 카메라 미기록"
	var values := [absf(input.steer), input.throttle, input.service_brake, absf(input.lift)]
	for i in input_bars.size():
		input_bars[i].value = values[i]
	input_bars[0].tooltip_text = "%+.0f%%" % (input.steer * 100.0)
	input_bars[3].tooltip_text = "%+.0f%%" % (input.lift * 100.0)
	update_violation_card(tick)
	proximity.hide()
	update_overhead()
	_refresh_replay_camera(tick)
	if trail.visible:
		update_proximity(player.interpolated_snapshot(tick).get("npcs", []))


func update_violation_card(tick: int) -> void:
	var closest: Dictionary = {}
	var distance := 4 * HZ + 1
	for item in violations:
		var candidate := absi(int(item.get("tick", 0)) - tick)
		if candidate < distance:
			closest = item
			distance = candidate
	warning.visible = not closest.is_empty()
	if closest.is_empty():
		return
	var rule := str(closest.get("rule_id", ""))
	var advice := Mock.advice_for(rule)
	for item: Dictionary in feedback.get("improvements", []):
		if item.get("rule_id", "") == rule and int(item.get("tick", -1)) == int(closest.get("tick", 0)):
			advice = str(item.get("advice", advice))
			break
	var severity := str(closest.get("severity", "info"))
	warning.add_theme_color_override("font_color", Kit.severity_color(severity))
	warning.text = "%s\n%s\n%s" % [closest.get("title", "위반"), Analysis.review_detail(closest), advice]


func toggle_play() -> void:
	if available:
		player.toggle()
		refresh_play_button()


func refresh_play_button() -> void:
	play_button.text = "일시정지" if player.playing else "재생"


func skip(seconds: int) -> void:
	if available:
		player.seek(player.current_tick + seconds * HZ)


func set_camera_mode(mode: int) -> void:
	camera_mode = mode
	camera_choice.select(camera_mode)
	rig.set_physics_process(camera_mode != PLAYER_CAMERA)
	rig.set_process_unhandled_input(camera_mode != PLAYER_CAMERA)
	fixed_camera.visible = camera_mode == 2 and not markers.is_empty()
	match camera_mode:
		0:
			rig.set_mode("follow", vehicle)
		1:
			rig.set_mode("fixed", overhead)
		2:
			if not markers.is_empty():
				rig.set_mode("fixed", markers[maxi(0, fixed_camera.selected)])
		3:
			rig.set_mode("free")
		PLAYER_CAMERA:
			rig.set_mode("follow", vehicle)
	_refresh_replay_camera(player.current_tick)


func _setup_rollover_view() -> void:
	var tips := player.events_between(0, player.duration_ticks, "tip_over")
	if tips.is_empty():
		return
	_rollover_tick = int(tips[0]["tick"])
	var forward := player.state_at(maxi(0, _rollover_tick - HZ)).transform.basis.z
	var side := float(tips[0].get("roll_side", player.input_at(_rollover_tick).steer))
	_rollover_camera_yaw = atan2(forward.x, forward.z) + deg_to_rad(-65.0 if side < 0.0 else 65.0)


func _refresh_replay_camera(tick: int) -> void:
	if camera_mode == 0:
		var show_rollover := _rollover_tick >= 0 and tick >= _rollover_tick - ROLLOVER_LEAD_TICKS \
			and tick <= _rollover_tick + ROLLOVER_TAIL_TICKS
		rig.set_follow_reference(_rollover_camera_yaw if show_rollover else NAN)
	elif camera_mode == 1:
		rig.refresh_target()
	elif camera_mode == PLAYER_CAMERA:
		var camera := rig.get_node("Camera3D") as Camera3D
		var view := player.recorded_view()
		if not view.is_empty():
			var p: Array = view.pos
			var q: Array = view.rot
			camera.global_transform = Transform3D(Basis(Quaternion(q[0], q[1], q[2], q[3]).normalized()),
				Vector3(p[0], p[1], p[2]))
			camera.fov = float(view.fov)
		elif not _has_recorded_camera:
			var look := player.input_at(tick).look
			var origin := _cab_eye.global_position if is_instance_valid(_cab_eye) else vehicle.to_global(VehicleMarkersScript.FALLBACK["EyePoint"])
			var pitch := _cab_eye.rotation.x if is_instance_valid(_cab_eye) else 0.0
			var basis := vehicle.global_basis.orthonormalized() * Basis.from_euler(Vector3(pitch + look.y, PI + look.x, 0.0))
			camera.global_transform = Transform3D(basis, origin)
		else:
			rig.set_mode("follow", vehicle)


func update_overhead() -> void:
	var target := vehicle.global_position
	overhead.global_transform = Transform3D(Basis(Vector3.RIGHT, -PI / 2), target + Vector3.UP * 24.0)


func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_SPACE: toggle_play()
		KEY_LEFT: skip(-5)
		KEY_RIGHT: skip(5)
		KEY_ESCAPE: SceneFlow.back_from_replay()
		_: return
	get_viewport().set_input_as_handled()


func build_proximity_ring() -> void:
	proximity = MeshInstance3D.new()
	var ring := ImmediateMesh.new()
	var color := StandardMaterial3D.new()
	color.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	color.albedo_color = Kit.WARN
	ring.surface_begin(Mesh.PRIMITIVE_LINE_STRIP, color)
	for i in range(33):
		var angle := TAU * i / 32.0
		ring.surface_add_vertex(Vector3(cos(angle), 0.0, sin(angle)) * 0.85)
	ring.surface_end()
	proximity.mesh = ring
	add_child(proximity)
	proximity.hide()


func update_proximity(npcs: Array) -> void:
	var best := 9.0
	for npc: Dictionary in npcs:
		var pos: Array = npc.get("pos", [])
		if pos.size() < 3:
			continue
		var point := Vector3(pos[0], pos[1], pos[2])
		var distance := point.distance_squared_to(vehicle.global_position)
		if distance < best:
			best = distance
			proximity.global_position = point + Vector3.UP * 0.09
			proximity.show()
