extends Node3D
## 로비에서 들어가는 별도 부두 자유 주행. 기존 지게차와 카메라를 사용한다.

const Board := preload("res://scripts/map/harbor_map.gd")
const Props := preload("res://scripts/map/prop_builder.gd")
const Pallets := preload("res://scripts/map/pallet_builder.gd")
const Kit := preload("res://scripts/ui/ui_kit.gd")
const Style := preload("res://scripts/ui/menu_style.gd")
const DEMO_LIFT := 0.78
const DEMO_MIN_LIFT := 0.50
const DEMO_CARGO_HEIGHT := 1.1
const DEMO_BRAKE_SPEED := 4.5
const DEMO_TURN_SPEED := 7.0
const DEMO_TURN_HOLD := 0.28

@onready var _world: Node3D = $World
@onready var _forklift: ForkliftController = $Forklift
@onready var _camera: Node3D = $CameraRig
@onready var _overview: Camera3D = $Overview
@onready var _interface: CanvasLayer = $Interface

var _zone_label: Label
var _speed_label: Label
var _overview_button: Button
var _overview_labels: Control
var _map_tags: Array[Control] = []
var _display_time := 0.0
var _demo_hud: CanvasLayer
var _demo_cargo: Node3D
var _demo_turn_time := 0.0


func _ready() -> void:
	SimClock.reset()
	EventBus.clear_log()
	_build_interface()
	_overview.position = Vector3(140, 200, 221)
	_overview.look_at(Vector3(130, 0, 71))
	_camera.setup(self, false)
	_reset_vehicle()
	if "--harbor-overview" in OS.get_cmdline_user_args():
		_toggle_overview()


func _physics_process(delta: float) -> void:
	if _forklift.position.y < -1.5:
		_reset_vehicle()
	elif _demo_hud:
		_update_demo_incident(delta)
	_display_time += delta
	if _display_time >= 0.14:
		_display_time = 0.0
		_update_readout()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		if _demo_hud:
			return
		_leave()
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_M:
				_toggle_overview()
			KEY_BACKSPACE:
				_reset_vehicle()
			KEY_F1:
				if _overview.current:
					_toggle_overview()
				if not _forklift.tipped:
					_camera.set_mode("follow" if _camera.mode == "first_person" else "first_person")
			_:
				return
	else:
		return
	get_viewport().set_input_as_handled()


func _reset_vehicle() -> void:
	if _overview.current:
		_toggle_overview()
	_forklift.set_frozen(false)
	_forklift.input_router.controls = "simple"
	_forklift.input_router.auto_level_tilt = true
	_forklift.reset_to(Props.yaw_xf(Board.SPAWN, 220.0))
	_forklift.input_router.gear = Contracts.MAX_GEAR
	if _demo_hud:
		_reset_demo_load()
	_camera.restore_rollover_view()
	_camera.set_mode("follow")
	if _demo_hud:
		_camera.set_follow_orbit(deg_to_rad(63.0), deg_to_rad(22.0))
	_update_readout()


func prepare_demo_load() -> CanvasLayer:
	_interface.hide()
	_demo_hud = load("res://scripts/ui/hud.gd").new()
	_demo_hud.name = "Hud"
	add_child(_demo_hud)
	_demo_hud.setup(self)
	_demo_hud.speedometer.limit_kmh = _forklift.speed_ceiling_kmh
	_demo_hud.pause_menu.restart_requested = reset_demo
	reset_demo()
	return _demo_hud


func reset_demo() -> void:
	if _demo_hud.pause_menu.visible:
		_demo_hud.pause_menu.resume()
	_reset_vehicle()
	_demo_hud.show_message("사고 시연 초기화 · 쉬움 · 3단 전진", Kit.OK, 2.2)


func _reset_demo_load() -> void:
	_demo_turn_time = 0.0
	if is_instance_valid(_demo_cargo):
		remove_child(_demo_cargo)
		_demo_cargo.queue_free()
	_demo_cargo = Node3D.new()
	_demo_cargo.name = "DemoCargo"
	add_child(_demo_cargo)
	_forklift.apply_snapshot({
		"lift": DEMO_LIFT, "engine_running": true, "seat_belt": true,
		"parking_brake": false, "direction": Contracts.DIR_FORWARD, "gear": Contracts.MAX_GEAR,
	})
	_forklift.set_frozen(false)
	_forklift.input_router.key_state = Contracts.KEY_ON
	_forklift.input_router.direction = Contracts.DIR_FORWARD
	_forklift.input_router.parking_brake = false
	_forklift.interlock.engine_running = true
	var pallet := Pallets.build("boxes", "live_demo_pallet")
	_demo_cargo.add_child(pallet)
	var load_pose := _forklift.global_transform.translated_local(Vector3(0.0, DEMO_CARGO_HEIGHT, 1.20))
	var fork_mount := _forklift.load_model.fork_mount
	_forklift.load_model.restore_carried(pallet, fork_mount.global_transform.affine_inverse() * load_pose)


## 튜토리얼과 같은 사고 동작을 조작으로 시작한다. 일반 탐방에서는 판정을 추가하지 않는다.
func _update_demo_incident(delta: float) -> void:
	var state := _forklift.get_state()
	if _forklift.tipped or not _forklift.load_model.is_attached() or state.lift < DEMO_MIN_LIFT:
		_demo_turn_time = 0.0
		return
	var input := _forklift.last_input
	if state.speed_kmh >= DEMO_BRAKE_SPEED and input.service_brake >= 0.64:
		# 겹친 포크를 벗어날 때까지 충돌 예외를 유지해 화물이 포크에 걸리지 않게 한다.
		_forklift.load_model.drop_fell("live_demo_hard_brake", false, true)
		_demo_turn_time = 0.0
		return
	if state.speed_kmh >= DEMO_TURN_SPEED and absf(input.steer) >= 0.55:
		_demo_turn_time += delta
		if _demo_turn_time >= DEMO_TURN_HOLD:
			_forklift.start_lateral_rollover(input.steer, "live_demo_sharp_turn")
	else:
		_demo_turn_time = 0.0


func _toggle_overview() -> void:
	if _overview.current:
		_camera.camera.make_current()
		_forklift.set_frozen(false)
	else:
		_overview.make_current()
		_forklift.set_frozen(true)
	_overview_labels.visible = _overview.current
	if _overview_labels.visible:
		_position_map_tags.call_deferred()
	_overview_button.text = "주행 시점  M" if _overview.current else "전체 보기  M"


func _leave() -> void:
	SceneFlow.to_lobby()


func _update_readout() -> void:
	_zone_label.text = _world.zone_at(_forklift.position)
	_speed_label.text = "%02d km/h" % roundi(absf(_forklift.get_state().speed_kmh))


func _build_interface() -> void:
	var ui := Control.new()
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.theme = Style.lobby_theme()
	_interface.add_child(ui)
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overview_labels = Control.new()
	_overview_labels.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(_overview_labels)
	_overview_labels.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for zone in Board.ZONES:
		_map_tag("%s  %s" % [zone[0], zone[1]], Kit.INK)
	_map_tag("●  내 지게차", Kit.GOLD)
	_overview_labels.hide()
	ui.resized.connect(_position_map_tags)

	var panel := Kit.body("gun", 14, 8)
	ui.add_child(panel)
	panel.position = Vector2(26, 24)
	var readout := VBoxContainer.new()
	readout.add_theme_constant_override("separation", 3)
	panel.add_child(readout)
	readout.add_child(Kit.label("부두 하역장", 23, Kit.INK, true))
	_zone_label = Kit.label("", 16, Kit.GOLD, true)
	readout.add_child(_zone_label)
	_speed_label = Kit.label("", 16, Kit.SUB, true)
	readout.add_child(_speed_label)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 7)
	ui.add_child(buttons)
	buttons.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 26)
	buttons.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_overview_button = _button(buttons, "전체 보기  M", _toggle_overview)
	_button(buttons, "로비  Esc", _leave)

	var help := Kit.body("gun", 14, 5)
	ui.add_child(help)
	help.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 26)
	help.grow_vertical = Control.GROW_DIRECTION_BEGIN
	help.add_child(Kit.label("W/S 가속·제동/후진   A/D 조향   F1 시점   우클릭 드래그 둘러보기   백스페이스 복귀", 15, Kit.INK))


func _map_tag(caption: String, color: Color) -> void:
	var panel := Kit.body("black", 7, 3)
	_overview_labels.add_child(panel)
	panel.add_child(Kit.label(caption, 13, color, true))
	_map_tags.append(panel)


func _position_map_tags() -> void:
	if not _overview_labels.visible:
		return
	for i in _map_tags.size():
		var at := _forklift.position + Vector3(0, 0, 3.5)
		if i < Board.ZONES.size():
			var area: Rect2 = Board.ZONES[i][2]
			var point := area.get_center()
			at = Vector3(point.x, 2, point.y)
		var tag := _map_tags[i]
		tag.position = _overview.unproject_position(at) - tag.get_combined_minimum_size() * 0.5


func _button(parent: Control, caption: String, action: Callable) -> Button:
	var button := Style.menu_action(caption)
	button.custom_minimum_size = Vector2(144, 42)
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	parent.add_child(button)
	return button
