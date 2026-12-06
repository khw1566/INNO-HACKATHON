extends CanvasLayer
## 시연 실행에서만 트레일러와 직접 조작 구간을 연결한다.

const Kit := preload("res://scripts/ui/ui_kit.gd")
const TRAILER := "../output/trailer/INNO_Trailer.ogv"
const TrailerDirector := preload("res://scripts/cinematic/trailer_director.gd")

enum Cut { TRAILER, IGNITION, FACTORY, HARBOR, LOBBY }

var _cut := Cut.TRAILER
var _flow: Node
var _pending := false
var _prior_difficulty: String
var _prior_scenario: String
var _prior_seed: int
var _trailer_screen: ColorRect
var _video: VideoStreamPlayer
var _panel: PanelContainer
var _title: Label
var _controls: Label
## 인게임 시네마틱 트레일러(기본). --video-trailer로 실행하면 예전 영상 파일을 재생한다.
var _director: Node


func start(flow: Node) -> void:
	_flow = flow
	_prior_difficulty = GameConfig.difficulty
	_prior_scenario = GameConfig.scenario_id
	_prior_seed = GameConfig.seed
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().scene_changed.connect(_on_scene_changed)
	_make_trailer_screen()
	_make_prompt()
	if "--video-trailer" not in OS.get_cmdline_user_args():
		_start_cinematic()
		return
	var path := ProjectSettings.globalize_path("res://").path_join(TRAILER).simplify_path()
	if not FileAccess.file_exists(path):
		_show_trailer_gate("트레일러 파일을 찾을 수 없습니다")
		return
	var trailer := VideoStreamTheora.new()
	trailer.file = path
	_video.stream = trailer
	_show_prompt("", "[0] 시동 시연으로 이동")
	_video.play()


## 실제 게임 씬을 카메라 연출로 재생한다. 씬 전환 뒤에도 살아 있도록 SceneFlow 아래에 둔다.
func _start_cinematic() -> void:
	_trailer_screen.hide()
	_director = TrailerDirector.new()
	_director.name = "TrailerDirector"
	_flow.add_child(_director)
	_director.finished.connect(_show_trailer_gate.bind("트레일러 재생 완료"))
	_director.restarted.connect(_show_cinematic_prompt)
	_show_cinematic_prompt()
	_director.start(_flow)


## 트레일러 중 안내: 처음 장면에서 멈춰 대기하다 Space로 재생, R로 처음 장면 대기로 되돌린다.
func _show_cinematic_prompt() -> void:
	_show_prompt("", "[Space] 재생·일시정지   [R] 처음부터   [0] 시동 시연")
	_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 24)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN


func _stop_cinematic() -> void:
	if is_instance_valid(_director):
		_director.stop()
	_director = null


func _make_trailer_screen() -> void:
	_trailer_screen = ColorRect.new()
	_trailer_screen.color = Color("#101512")
	add_child(_trailer_screen)
	_trailer_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var frame := AspectRatioContainer.new()
	frame.ratio = 16.0 / 9.0
	_trailer_screen.add_child(frame)
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_video = VideoStreamPlayer.new()
	_video.expand = true
	frame.add_child(_video)
	_video.finished.connect(_show_trailer_gate.bind("트레일러 재생 완료"))


func _make_prompt() -> void:
	_panel = Kit.body("black", 16, 8)
	add_child(_panel)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 24)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var lines := VBoxContainer.new()
	lines.add_theme_constant_override("separation", 5)
	_panel.add_child(lines)
	_title = Kit.label("", 23, Kit.GOLD, true)
	_controls = Kit.label("", 17, Kit.INK)
	lines.add_child(_title)
	lines.add_child(_controls)


func _show_prompt(title: String, controls: String) -> void:
	_title.text = title
	_title.visible = not title.is_empty()
	_controls.text = controls


func _show_trailer_gate(title: String) -> void:
	_show_prompt(title, "[0] 시동 시연으로 이동" if not is_instance_valid(_director) else "[0] 시동 시연으로 이동   [R] 트레일러 처음부터")
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH


func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	var key: Key = event.physical_keycode if event.physical_keycode != 0 else event.keycode
	if key == KEY_ESCAPE and _cut == Cut.TRAILER:
		get_viewport().set_input_as_handled()
		_leave()
	elif key in [KEY_0, KEY_KP_0]:
		get_viewport().set_input_as_handled()
		if not _pending:
			_advance()
	elif key in [KEY_9, KEY_KP_9] and _cut == Cut.HARBOR and not _pending:
		get_viewport().set_input_as_handled()
		get_tree().current_scene.reset_demo()


func _advance() -> void:
	match _cut:
		Cut.TRAILER:
			_cut = Cut.IGNITION
			_pending = true
			_stop_cinematic()
			_video.stop()
			_trailer_screen.hide()
			_panel.hide()
			GameConfig.set_difficulty("normal")
			GameConfig.scenario_id = "free_drive"
			_flow.start_shift()
		Cut.IGNITION:
			_cut = Cut.FACTORY
			var factory := get_tree().current_scene
			var pause_menu: CanvasLayer = factory.get_node("Hud").pause_menu
			if pause_menu.visible:
				pause_menu.resume()
			_prepare_factory(factory)
		Cut.FACTORY:
			_cut = Cut.HARBOR
			_pending = true
			GameConfig.set_difficulty("easy")
			_flow.start_harbor()
		Cut.HARBOR:
			_leave()


func _on_scene_changed() -> void:
	var scene := get_tree().current_scene
	if _cut == Cut.TRAILER:
		return
	if _cut in [Cut.IGNITION, Cut.FACTORY] and scene.scene_file_path == _flow.MAIN:
		_prepare_factory(scene)
	elif _cut == Cut.HARBOR and scene.scene_file_path == _flow.HARBOR:
		_use_game_hud(scene.prepare_demo_load())
	else:
		_restore_config()
		queue_free()
		return
	_pending = false


func _prepare_factory(scene: Node) -> void:
	var hud := scene.get_node("Hud")
	hud.pause_menu.end_shift_requested = Callable()
	_use_game_hud(hud)
	var rig := scene.get_node("CameraRig")
	if _cut == Cut.IGNITION:
		rig.set_mode("first_person")
		return
	var truck := scene.get_node("Forklift") as ForkliftController
	if truck.tipped or truck.is_exited():
		truck.reset_to(scene.get_node("World/FactoryMap/Markers/PlayerSpawn").global_transform)
		rig.restore_rollover_view()
	truck.input_router.key_state = Contracts.KEY_ON
	truck.input_router.seat_belt = true
	truck.input_router.parking_brake = false
	truck.input_router.direction = Contracts.DIR_FORWARD
	truck.interlock.engine_running = true
	rig.set_mode("follow")


func _use_game_hud(hud: CanvasLayer) -> void:
	hud.set_shift(self)
	hud.mission_caption.text = "발표 시연"
	hud.mission_timer.hide()
	hud.vis["shift_panel"] = false
	hud.update_hud_data()
	hud.refresh_visibility()


func get_hud_data() -> Dictionary:
	var data := {"progress": [_cut - 1, 3]}
	match _cut:
		Cut.IGNITION:
			data["order_text"] = "지게차 시동"
			data["step_text"] = "중립(2) · 주차 브레이크 체결 확인"
			data["step_hint"] = "J 안전벨트 → I 전원 → K 시동\n0  공장 자유주행"
		Cut.FACTORY:
			data["order_text"] = "공장 자유주행"
			data["step_text"] = "W/S 가속·제동 · A/D 조향 · F1 시점"
			data["step_hint"] = "0  부두 사고 시연"
		Cut.HARBOR:
			data["order_text"] = "부두 사고 시연 · 쉬움 / 3단"
			data["step_text"] = "W로 약 10 km/h까지 가속"
			data["step_hint"] = "전도  W를 누른 채 A 또는 D\n낙하  W를 떼고 S\n9  차량·화물 초기화  ·  0  로비로"
	return data


func _leave() -> void:
	_stop_cinematic()
	_cut = Cut.LOBBY
	_pending = true
	_restore_config()
	_flow.to_lobby()
	queue_free()


func _restore_config() -> void:
	GameConfig.scenario_id = _prior_scenario
	GameConfig.seed = _prior_seed
	GameConfig.set_difficulty(_prior_difficulty)
