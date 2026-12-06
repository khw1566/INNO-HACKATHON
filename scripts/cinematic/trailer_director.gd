extends Node
## 발표용 인게임 시네마틱 트레일러.
## 영상 파일 대신 실제 게임 씬(공장 main.tscn, 부두 harbor_exploration.tscn)을 불러 차량 물리, NPC,
## 전도·화물 낙하 판정을 그대로 돌리고, 전용 카메라와 자막만 얹어 연출한다.
## SceneFlow 아래에 붙여 씬이 바뀌어도 살아 있게 한다. 끝나면 finished를 보내고 마지막 장면을 유지한다.

signal finished
## R로 처음(대기 화면)으로 되돌렸을 때.
signal restarted

const Kit := preload("res://scripts/ui/ui_kit.gd")
const Pallets := preload("res://scripts/map/pallet_builder.gd")
const Props := preload("res://scripts/map/prop_builder.gd")
const HarborBoard := preload("res://scripts/map/harbor_map.gd")
const FactoryBoard := preload("res://scripts/map/factory_map.gd")

const BAR_RATIO := 0.085
## 부두 사고 시연(harbor_exploration.gd)과 같은 적재 자세.
const DEMO_LIFT := 0.78
const DEMO_CARGO_HEIGHT := 1.1
const HARBOR_YAW := 220.0
## 부두 시연의 사고 조건(harbor_exploration.gd _update_demo_incident)과 같은 값.
const TURN_SPEED_KMH := 7.0
const BRAKE_SPEED_KMH := 4.5
## 교차로 전도: 순환 도로(z=124) 남쪽 차로를 동쪽으로 달리다 x=130 지선으로 우회전한다(harbor_map.gd 도로).
const TURN_START := Vector3(104.0, 0.05, 127.6)
const TURN_ENTRY_KMH := 10.0
const TURN_CRUISE_KMH := 13.0
const TURN_BEGIN_X := 123.5
const TURN_STEER := -0.8  # 우회전(+1 = 운전자 왼쪽)
const TURN_STEER_RATE := 0.9
const TURN_FALLBACK_S := 0.9
const BYSTANDER_EYE := Vector3(121.5, 1.7, 140.5)

var running := false
## 단독 실행(scenes/trailer_cinematic.tscn): Esc로 로비, 끝나면 로비 또는 --trailer-quit이면 종료.
var standalone := false
## 처음 장면에서 멈춘 채 Space를 기다린다(발표 전 미리 띄워 두기). --trailer-autoplay면 바로 재생.
var standby := true
var paused := false
var _active_runs := 0
var _status: Label
var _flow: Node
var _layer: CanvasLayer
var _fade: ColorRect
var _bars: Array[ColorRect] = []
var _caption: PanelContainer
var _cap_tag: Label
var _cap_title: Label
var _cap_sub: Label
var _title_box: VBoxContainer
var _title_tag: Label
var _title_main: Label
var _title_sub: Label
var _card: PanelContainer
var _card_title: Label
var _card_lines: Label

var _scene: Node
var _truck: ForkliftController
var _cam: Camera3D
var _shot := Callable()  ## func(t: float) -> void, 매 프레임 카메라 배치
var _shot_t := 0.0
var _drive := Callable()  ## func(dt: float) -> void, 매 물리 틱 차량 조작
var _clock := 0.0  ## 배속과 무관한 경과 시간(무비 메이커 녹화에서도 프레임 기준으로 흐른다)
var _steer := 0.0
var _lights := false
var _hold := 0.0
var _turning := false
var _last_tip := {}
var _last_drop := {}
var _prior := {}


func start(flow: Node) -> void:
	_flow = flow
	running = true
	process_mode = Node.PROCESS_MODE_ALWAYS
	_prior = {"difficulty": GameConfig.difficulty, "scenario": GameConfig.scenario_id, "seed": GameConfig.seed}
	EventBus.tip_over.connect(_on_tip)
	EventBus.load_event.connect(_on_load_event)
	if "--trailer-autoplay" in OS.get_cmdline_user_args() or "--trailer-quit" in OS.get_cmdline_user_args():
		standby = false
	_build_overlay()
	_run()


## Space: 대기 중이면 재생, 재생 중이면 일시정지/계속.
func toggle_play() -> void:
	if standby:
		standby = false
		_set_paused(false)
	elif running:
		_set_paused(not paused)


## R: 진행 중인 장면을 끊고 처음 장면(대기 상태)으로 되돌린다.
func restart() -> void:
	running = false
	_set_paused(false)
	Engine.time_scale = 1.0
	var guard := 0
	while _active_runs > 0 and guard < 240:
		guard += 1
		await get_tree().process_frame
	_drive = Callable()
	_shot = Callable()
	if is_instance_valid(_truck):
		_truck.set_input_override(null)
	NightCycle.set_night(0.0, true)
	_lights = false
	_caption.modulate.a = 0.0
	_title_box.modulate.a = 0.0
	_card.modulate.a = 0.0
	_layer.show()
	standby = true
	running = true
	restarted.emit()
	_run()


func _set_paused(value: bool) -> void:
	paused = value
	get_tree().paused = value
	_update_status()


func _update_status() -> void:
	if not is_instance_valid(_status):
		return
	_status.visible = standby or paused
	_status.text = "대기 중  ·  Space 재생   R 처음부터" if standby else "일시정지  ·  Space 계속   R 처음부터"


func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	var key: Key = event.physical_keycode if event.physical_keycode != 0 else event.keycode
	if key == KEY_SPACE:
		get_viewport().set_input_as_handled()
		toggle_play()
	elif key == KEY_R:
		get_viewport().set_input_as_handled()
		restart()


## 시연 키(0)나 Esc로 중간에 끊을 때. 배속·밤낮·설정을 되돌린다.
func stop() -> void:
	running = false
	_cleanup()
	await get_tree().process_frame
	await get_tree().process_frame
	queue_free()


func _cleanup() -> void:
	Engine.time_scale = 1.0
	paused = false
	standby = false
	get_tree().paused = false
	_drive = Callable()
	_shot = Callable()
	if is_instance_valid(_truck):
		_truck.set_input_override(null)
	NightCycle.set_night(0.0, true)
	GameConfig.scenario_id = _prior.get("scenario", "free_drive")
	GameConfig.seed = _prior.get("seed", GameConfig.seed)
	GameConfig.set_difficulty(_prior.get("difficulty", "normal"))
	if is_instance_valid(_layer):
		_layer.hide()


# --- 흐름 ---

func _run() -> void:
	_active_runs += 1
	await _act_factory()
	if running:
		await _act_harbor()
	if running:
		await _end_card()
	_active_runs -= 1
	if running:
		running = false
		Engine.time_scale = 1.0
		_log("finished clock=%.1f" % _clock)
		finished.emit()
		if standalone:
			_finish_standalone()


func _finish_standalone() -> void:
	var end := Time.get_ticks_msec() + 2500
	while Time.get_ticks_msec() < end:
		await get_tree().process_frame
	if "--trailer-quit" in OS.get_cmdline_user_args():
		get_tree().quit()
		return
	var flow := _flow
	await stop()
	flow.to_lobby()


func _unhandled_input(event: InputEvent) -> void:
	if standalone and event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		var flow := _flow
		stop()
		flow.to_lobby()


func _log(text: String) -> void:
	if OS.is_debug_build() or "--trailer-log" in OS.get_cmdline_user_args():
		print("[Trailer] ", text)


func _act_factory() -> void:
	GameConfig.set_difficulty("normal")
	GameConfig.scenario_id = "free_drive"
	_fade.color.a = 1.0
	if not await _load(Callable(_flow, "start_shift")):
		return
	var spawn := FactoryBoard.PLAYER_SPAWN
	var fwd := Props.yaw_xf(Vector3.ZERO, FactoryBoard.PLAYER_SPAWN_YAW).basis.z
	var side := Vector3(fwd.z, 0.0, -fwd.x)  # 진행 방향의 오른쪽(남쪽)

	# 1. 타이틀: 공장 전경 위를 천천히 도는 항공 시점, 지게차가 야드로 출발한다.
	_reset_truck(Props.yaw_xf(spawn, FactoryBoard.PLAYER_SPAWN_YAW))
	_cruise(7.0)
	# 맵 가장자리가 화면에 들어오지 않도록 야드 안쪽을 가파르게 내려다보며 가까이 돈다.
	var center := Vector3(28.0, 0.0, 22.0)
	_set_shot(func(t: float) -> void:
		var focus := center.lerp(_truck.global_position, 0.5)
		var a := deg_to_rad(215.0 + t * 4.0)
		var eye := focus + Vector3(sin(a) * 15.0, 18.0 - t * 0.6, cos(a) * 15.0)
		_look(eye, focus + Vector3(0, 0.8, 0)))
	_show_title("INNO HACKATHON  /  지게차 현장 훈련", "AI피드백 산업안전\n장비 시뮬레이터", "실제 게임 엔진으로 재생 중인 장면입니다")
	if standby:
		# 첫 장면을 정지 화면으로 띄워 두고 Space를 기다린다.
		for i in 3:
			await get_tree().process_frame
		_fade.color.a = 0.0
		_set_paused(true)
		while running and standby:
			await get_tree().process_frame
		if not running:
			return
		_log("play")
	else:
		await _fade_to(0.0, 1.2)
	await _wait(5.6)
	_hide_title()
	if not running:
		return

	# 2. 야드 주행: 차체 옆을 따라가는 낮은 시점.
	await _cut(func() -> void:
		_reset_truck(Props.yaw_xf(spawn, FactoryBoard.PLAYER_SPAWN_YAW))
		_cruise(8.0)
		_set_shot(func(t: float) -> void:
			var xf := _truck.global_transform
			_look(xf * Vector3(-3.6 + t * 0.15, 1.1, 3.2 - t * 0.5), xf * Vector3(0, 1.3, 0.6))))
	_show_caption("공장 하역장 · 주간 시프트", "차량 점검부터 적재·운반·하역까지", "실제 차량 물리로 주행합니다")
	await _wait(5.0)
	_log("yard pos=%s speed=%.1f" % [_truck.global_position, _truck.get_state().speed_kmh])
	if not running:
		return

	# 3. 위험 이벤트: 휴대폰을 보며 통로를 건너는 보행자, 경적과 급제동.
	var cross := spawn + fwd * 15.0
	await _cut(func() -> void:
		_reset_truck(Props.yaw_xf(spawn, FactoryBoard.PLAYER_SPAWN_YAW))
		_spawn_crossing(cross, side)
		_drive = _near_miss_driver.bind(cross, side)
		_set_shot(func(t: float) -> void:
			var xf := _truck.global_transform
			_look(xf * Vector3(0.9, 2.5, -4.2 - t * 0.1), xf * Vector3(0, 0.8, 9.0))))
	_show_caption("위험 이벤트", "보행자 횡단 · 경적과 급제동", "보행자 NPC가 지게차를 인지하고 반응합니다")
	await _wait(3.6)
	var walker := _walker()
	_log("near_miss speed=%.1f walker=%s gap=%.1f" % [_truck.get_state().speed_kmh,
		walker.state if walker else "none", walker.global_position.distance_to(_truck.global_position) if walker else -1.0])
	# 멈춘 지게차와 놀란 보행자를 옆에서 본다.
	_set_shot(func(t: float) -> void:
		var target := cross.lerp(_truck.global_position, 0.45) + Vector3(0, 0.9, 0)
		_look(target + side * 6.5 - fwd * 1.5 + Vector3(0, 1.6 - t * 0.1, 0) + fwd * t * 0.25, target))
	await _wait(3.4)
	if not running:
		return

	# 4. 야간: 전조등과 경광등을 켠 지게차가 카메라 앞을 지나간다.
	await _cut(func() -> void:
		_despawn_trailer_npcs()
		NightCycle.set_night(1.0, true)
		_lights = true
		_reset_truck(Props.yaw_xf(spawn, FactoryBoard.PLAYER_SPAWN_YAW))
		_cruise(8.0)
		var eye := spawn + fwd * 13.0 + side * 3.2 + Vector3(0, 0.9, 0)
		_set_shot(func(_t: float) -> void:
			_look(eye, _truck.global_position + Vector3(0, 1.4, 0))), 0.6)
	_show_caption("야간 작업", "저조도 · 사각지대", "밤낮과 조명이 판정 난이도에 반영됩니다")
	await _wait(5.2)
	_lights = false


func _act_harbor() -> void:
	_hide_caption()
	await _fade_to(1.0, 0.5)
	NightCycle.set_night(0.0, true)
	GameConfig.set_difficulty("easy")
	if not await _load(Callable(_flow, "start_harbor")):
		return
	var spawn := Props.yaw_xf(HarborBoard.SPAWN, HARBOR_YAW)

	# 5. 부두 전경: 높은 곳에서 지게차 쪽으로 내려오는 크레인 숏.
	_reset_truck(spawn, true)
	_drive = _hold_driver
	# 맵 안쪽(북쪽)을 가파르게 내려다보는 높이에서 시작해 맵 끝·바다 바깥이 보이지 않게 한다.
	var start_eye := HarborBoard.SPAWN + Vector3(0.0, 40.0, 10.0)
	var end_eye := spawn * Vector3(9.0, 7.5, -14.0)
	var start_at := HarborBoard.SPAWN + Vector3(0.0, 0.0, -26.0)
	_set_shot(func(t: float) -> void:
		var k := smoothstep(0.0, 6.0, t)
		_look(start_eye.lerp(end_eye, k), start_at.lerp(_truck.global_position + Vector3(0, 1.0, 0), k)))
	_show_caption("부두 하역장", "컨테이너 야드 · 안벽 · 차량 동선", "공장과 다른 두 번째 훈련 맵")
	await _fade_to(0.0, 0.8)
	await _wait(6.2)
	if not running:
		return

	# 6. 교차로 전도: 화물을 높이 든 채 순환 도로를 달리다 감속 없이 남쪽 지선(x=130)으로 우회전.
	#    정지 출발·빈 광장 대신 이미 주행 중인 장면을 길가 목격자 시점으로 본다.
	#    먼저 게임의 무게중심 전도 판정에 맡기고, 끝내 넘어지지 않을 때만 부두 시연과 같은 전도 처리를 쓴다.
	await _cut(func() -> void:
		_reset_truck(Props.yaw_xf(TURN_START, 90.0), true)
		_truck.linear_velocity = _truck.global_basis.z * (TURN_ENTRY_KMH / 3.6)
		_last_tip = {}
		_hold = 0.0
		_turning = false
		_drive = _rollover_driver
		_cam.fov = 44.0
		var aim := [_truck.global_position + Vector3(0, 1.2, 0)]
		_set_shot(func(t: float) -> void:
			# 길가에 선 사람이 눈으로 따라가듯 조금 늦게 지게차를 쫓는다.
			aim[0] = aim[0].lerp(_truck.global_position + Vector3(0, 1.2, 0), clampf(get_process_delta_time() * 3.0, 0.0, 1.0))
			_look(BYSTANDER_EYE + Vector3(0, sin(t * 1.3) * 0.03, 0), aim[0])))
	_show_caption("위험 상황 재현", "교차로 우회전 중 전도", "포크를 높인 채 속도를 줄이지 않고 회전")
	await _wait_until(func() -> bool: return _truck.tipped, 9.0)
	_log("rollover tipped=%s %s" % [_truck.tipped, _last_tip])
	if running and _truck.tipped:
		await _wait(0.25)
		await _slow_motion(0.5, 1.6)
		await _wait(0.8)
		_show_card("사고 기록 · 전도", _tip_lines())
		await _wait(2.4)
	_hide_card()
	if is_instance_valid(_cam):
		_cam.fov = 52.0
	if not running:
		return

	# 7. 급정거 화물 낙하.
	await _cut(func() -> void:
		_reset_truck(spawn, true)
		_truck.linear_velocity = _truck.global_basis.z * (6.0 / 3.6)  # 이미 운반 중인 상태에서 시작
		_last_drop = {}
		_hold = 0.0
		_drive = _brake_driver
		_set_shot(_chase_shot.bind(Vector3(3.4, 1.4, 6.5))))
	_show_caption("사고 시연", "급정거로 화물 낙하", "운반 중 급제동하면 화물이 포크에서 떨어집니다")
	await _wait_until(func() -> bool: return not _truck.load_model.is_attached(), 7.0)
	_log("drop attached=%s %s" % [_truck.load_model.is_attached(), _last_drop])
	if running and not _truck.load_model.is_attached():
		await _slow_motion(0.4, 1.8)
		_show_card("사고 기록 · 화물 낙하", _drop_lines())
		await _wait(2.4)
	_hide_card()


func _end_card() -> void:
	_hide_caption()
	await _cut(func() -> void:
		_drive = _hold_driver
		var focus := HarborBoard.SPAWN + Vector3(0.0, 0.0, -32.0)
		_set_shot(func(t: float) -> void:
			var a := deg_to_rad(40.0 + t * 3.0)
			_look(focus + Vector3(sin(a) * 18.0, 26.0, cos(a) * 18.0), focus)), 0.8)
	_fade.color = Color(0.03, 0.05, 0.04, 0.0)
	_fade_to(0.55, 1.0)
	_show_title("AI피드백 산업안전 장비 시뮬레이터", "사고 순간을 다시 보고\n다음 운행을 연습합니다", "INNO HACKATHON")
	await _wait(4.5)


# --- 씬 준비 ---

func _load(start: Callable) -> bool:
	_drive = Callable()
	_shot = Callable()
	Engine.time_scale = 1.0
	var before := get_tree().current_scene
	start.call()
	# 신호를 기다리지 않고 확인만 한다(R로 처음부터 할 때 멈춘 대기가 남지 않게).
	var guard := 0
	while running and guard < 1200 and (get_tree().current_scene == before or get_tree().current_scene == null):
		guard += 1
		await get_tree().process_frame
	for i in 4:
		await get_tree().physics_frame
	if not running:
		return false
	_scene = get_tree().current_scene
	_truck = _scene.get_node_or_null("Forklift") as ForkliftController
	if _truck == null:
		push_warning("트레일러: Forklift 노드를 찾지 못했습니다.")
		return false
	_quiet_scene()
	_log("scene %s" % _scene.scene_file_path)
	_cam = Camera3D.new()
	_cam.name = "TrailerCamera"
	_cam.fov = 52.0
	_cam.near = 0.08
	_cam.far = 700.0
	_scene.add_child(_cam)
	_cam.make_current()
	return true


## 게임 HUD·메뉴·키 입력을 끈다. 차량·NPC·맵·물리는 그대로 돈다.
func _quiet_scene() -> void:
	_scene.set_process_input(false)
	_scene.set_process_unhandled_input(false)
	# HUD 아래에 따로 붙은 CanvasLayer(안전 코치 버튼 등)까지 모두 숨긴다.
	for ui in _scene.find_children("*", "CanvasLayer", true, false):
		ui.hide()
		ui.process_mode = Node.PROCESS_MODE_DISABLED
	var rig := _scene.get_node_or_null("CameraRig")
	if rig:
		rig.set_process_unhandled_input(false)


func _reset_truck(xf: Transform3D, carry := false) -> void:
	_truck.set_frozen(false)
	_truck.reset_to(xf)
	_steer = 0.0
	if carry:
		for old in _scene.get_children():
			if old.name.begins_with("TrailerCargo"):
				_scene.remove_child(old)
				old.queue_free()
		_truck.apply_snapshot({"lift": DEMO_LIFT, "engine_running": true, "seat_belt": true,
			"parking_brake": false, "direction": Contracts.DIR_FORWARD, "gear": Contracts.MAX_GEAR})
		_truck.set_frozen(false)
		var holder := Node3D.new()
		holder.name = "TrailerCargo"
		_scene.add_child(holder)
		var pallet := Pallets.build("boxes", "trailer_pallet")
		holder.add_child(pallet)
		var pose := _truck.global_transform.translated_local(Vector3(0.0, DEMO_CARGO_HEIGHT, 1.20))
		var mount := _truck.load_model.fork_mount
		_truck.load_model.restore_carried(pallet, mount.global_transform.affine_inverse() * pose)
	_truck.interlock.engine_running = true
	_truck.set_input_override(_make_input(0.0, 0.0, 0.0))


func _spawn_crossing(cross: Vector3, side: Vector3) -> void:
	var spawner := get_tree().get_first_node_in_group(NpcSpawner.GROUP_SPAWNER) as NpcSpawner
	if spawner == null:
		return
	var route := PackedVector3Array([cross - side * 6.5, cross + side * 6.5])
	var npc := spawner.spawn("worker", "", "IDLE", {"route": route, "start_offset": 1.6, "entity_id": "trailer_walker"})
	if npc:
		npc.start_crossing(1.15, 7.0, true)


func _despawn_trailer_npcs() -> void:
	var spawner := get_tree().get_first_node_in_group(NpcSpawner.GROUP_SPAWNER) as NpcSpawner
	if spawner and spawner.get_npc("trailer_walker"):
		spawner.despawn("trailer_walker")


# --- 차량 조작(입력 재정의) ---

func _physics_process(dt: float) -> void:
	if running and _drive.is_valid() and is_instance_valid(_truck):
		_drive.call(dt)


func _make_input(throttle: float, brake: float, steer: float, horn := false) -> Contracts.InputState:
	var s := Contracts.InputState.new()
	s.key_state = Contracts.KEY_ON
	s.direction = Contracts.DIR_FORWARD
	s.gear = Contracts.MAX_GEAR
	s.parking_brake = false
	s.seat_belt = true
	s.throttle = throttle
	s.service_brake = brake
	s.steer = steer
	s.horn = horn
	s.headlamps = _lights
	s.beacon = _lights
	return s


func _speed_input(target_kmh: float, dt: float, steer := 0.0, horn := false) -> Contracts.InputState:
	var v := _truck.get_state().speed_kmh
	var throttle := clampf((target_kmh - v) * 0.3 + 0.3, 0.0, 1.0)
	var brake := clampf((v - target_kmh - 1.0) * 0.3, 0.0, 1.0)
	_steer = move_toward(_steer, steer, 1.8 * dt)
	return _make_input(throttle, brake, _steer, horn)


func _cruise(kmh: float) -> void:
	_drive = func(dt: float) -> void: _truck.set_input_override(_speed_input(kmh, dt))


func _hold_driver(_dt: float) -> void:
	_truck.set_input_override(_make_input(0.0, 1.0, 0.0))


func _near_miss_driver(dt: float, cross: Vector3, side: Vector3) -> void:
	var front := _truck.global_transform * Vector3(0, 0, 1.3)
	var fwd := _truck.global_basis.z
	var ahead := (cross - front).dot(fwd)
	var npc := _walker()
	var in_lane := false
	if npc:
		in_lane = absf((npc.global_position - front).dot(side)) < 2.6
	if ahead < 10.0 and in_lane:
		var brake := ahead < 7.0
		var s := _make_input(0.0, 1.0 if brake else 0.0, 0.0, true)
		_truck.set_input_override(s)
	else:
		_truck.set_input_override(_speed_input(9.0 if ahead > 4.0 else 0.0, dt))


func _walker() -> Pedestrian:
	var spawner := get_tree().get_first_node_in_group(NpcSpawner.GROUP_SPAWNER) as NpcSpawner
	return spawner.get_npc("trailer_walker") if spawner else null


func _rollover_driver(dt: float) -> void:
	if _truck.tipped:
		_truck.set_input_override(_make_input(0.0, 0.0, 0.0))
		return
	var v := _truck.get_state().speed_kmh
	if _truck.global_position.x >= TURN_BEGIN_X:
		_turning = true
	# 운전자가 핸들을 감듯 조향을 서서히 늘린다(즉시 꺾지 않음). 회전 중에도 가속을 풀지 않는다.
	_steer = move_toward(_steer, TURN_STEER if _turning else 0.0, TURN_STEER_RATE * dt)
	var throttle := clampf((TURN_CRUISE_KMH - v) * 0.3 + 0.3, 0.0, 1.0)
	_truck.set_input_override(_make_input(throttle, 0.0, _steer))
	# 무게중심 판정으로 넘어지지 않으면, 7 km/h 이상에서 크게 꺾은 채 버틴 시간 뒤 부두 시연과 같은 전도.
	if v >= TURN_SPEED_KMH and absf(_steer) >= 0.55:
		_hold += dt
		if _hold >= TURN_FALLBACK_S and _truck.load_model.is_attached():
			_truck.start_lateral_rollover(_steer, "trailer_sharp_turn")
	else:
		_hold = 0.0


func _brake_driver(dt: float) -> void:
	var v := _truck.get_state().speed_kmh
	if not _truck.load_model.is_attached() or _hold < 0.0:
		_hold = -1.0
		_truck.set_input_override(_make_input(0.0, 1.0, 0.0))
		return
	if v >= BRAKE_SPEED_KMH + 4.0:
		_hold = -1.0
		_truck.set_input_override(_make_input(0.0, 1.0, 0.0))
		if _truck.load_model.is_attached():
			_last_drop["speed_kmh"] = v
			_truck.load_model.drop_fell("trailer_hard_brake", false, true)
		return
	_truck.set_input_override(_speed_input(11.0, dt))


func _on_tip(e: Dictionary) -> void:
	_last_tip = e


func _on_load_event(e: Dictionary) -> void:
	if str(e.get("kind", e.get("type", ""))) in ["fell", "dropped", "drop"]:
		_last_drop.merge(e)


func _tip_lines() -> String:
	var lines := PackedStringArray()
	if _last_tip.has("speed_kmh"):
		lines.append("선회 속도  %.1f km/h" % float(_last_tip["speed_kmh"]))
	if _last_tip.has("fork_height"):
		lines.append("포크 높이  %.2f m" % float(_last_tip["fork_height"]))
	if _last_tip.has("load_mass") and float(_last_tip["load_mass"]) > 0.0:
		lines.append("적재 하중  %d kg" % roundi(float(_last_tip["load_mass"])))
	lines.append("규칙 판정 → 곡선 구간 감속·포크 하강 안내")
	return "\n".join(lines)


func _drop_lines() -> String:
	var lines := PackedStringArray()
	if _last_drop.has("speed_kmh"):
		lines.append("제동 직전 속도  %.1f km/h" % float(_last_drop["speed_kmh"]))
	lines.append("급제동 · 화물 이탈")
	lines.append("규칙 판정 → 적재 운반 시 완만한 감속 안내")
	return "\n".join(lines)


# --- 카메라 ---

func _process(delta: float) -> void:
	if paused:
		return
	_clock += delta / maxf(Engine.time_scale, 0.01)
	_shot_t += delta
	if _shot.is_valid() and is_instance_valid(_cam) and is_instance_valid(_truck):
		_shot.call(_shot_t)


func _set_shot(shot: Callable) -> void:
	_shot = shot
	_shot_t = 0.0
	if is_instance_valid(_cam) and is_instance_valid(_truck):
		_shot.call(0.0)


func _look(eye: Vector3, target: Vector3) -> void:
	if eye.is_equal_approx(target):
		return
	var up := Vector3.UP if absf((target - eye).normalized().y) < 0.98 else Vector3.FORWARD
	_cam.global_transform = Transform3D(Basis.looking_at(target - eye, up), eye)


## 차체를 따라가되 차체 기울기는 따르지 않는 추적 시점(local = 차량 로컬 오프셋).
func _chase_shot(t: float, local: Vector3) -> void:
	var fwd := _truck.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var right := Vector3.UP.cross(fwd).normalized()
	var p := _truck.global_position
	var eye := p + right * local.x + Vector3.UP * local.y + fwd * local.z
	_look(eye + fwd * t * 0.05, p + Vector3(0, 1.1, 0) + fwd * 1.5)


# --- 연출 도구 ---

func _wait(seconds: float) -> void:
	var end := _clock + seconds
	while running and _clock < end:
		await get_tree().process_frame


func _wait_until(cond: Callable, timeout: float) -> void:
	var end := _clock + timeout
	while running and _clock < end and not cond.call():
		await get_tree().process_frame


func _slow_motion(scale: float, seconds: float) -> void:
	Engine.time_scale = scale
	await _wait(seconds)
	Engine.time_scale = 1.0


## 검은 화면으로 잠깐 덮고 setup을 실행한 뒤 다시 연다.
func _cut(setup: Callable, dark := 0.35) -> void:
	await _fade_to(1.0, dark)
	if not running:
		return
	setup.call()
	await get_tree().physics_frame
	await _fade_to(0.0, dark)


func _fade_to(alpha: float, seconds: float) -> void:
	var from := _fade.color.a
	var t := 0.0
	while running and t < seconds:
		await get_tree().process_frame
		t = minf(t + get_process_delta_time() / maxf(Engine.time_scale, 0.01), seconds)
		_fade.color.a = lerpf(from, alpha, smoothstep(0.0, 1.0, t / seconds))
	if running:
		_fade.color.a = alpha


# --- 화면 구성 ---

func _build_overlay() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 19
	add_child(_layer)
	var root := Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	for top in [true, false]:
		var bar := ColorRect.new()
		bar.color = Color("#070a09")
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(bar)
		bar.anchor_left = 0.0
		bar.anchor_right = 1.0
		bar.anchor_top = 0.0 if top else 1.0 - BAR_RATIO
		bar.anchor_bottom = BAR_RATIO if top else 1.0
		_bars.append(bar)

	_fade = ColorRect.new()
	_fade.color = Color(0.02, 0.03, 0.025, 1.0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_fade)
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# 하단 자막(장면 이름)
	_caption = Kit.body("black", 18, 10)
	root.add_child(_caption)
	_place(_caption, 0.045, 1.0 - BAR_RATIO - 0.03)
	_caption.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var cap := VBoxContainer.new()
	cap.add_theme_constant_override("separation", 3)
	_caption.add_child(cap)
	_cap_tag = Kit.label("", 15, Kit.GOLD, true)
	_cap_title = Kit.label("", 30, Kit.INK, true)
	_cap_sub = Kit.label("", 16, Kit.SUB)
	cap.add_child(_cap_tag)
	cap.add_child(_cap_title)
	cap.add_child(_cap_sub)
	_caption.modulate.a = 0.0

	# 큰 제목(타이틀·엔드 카드)
	_title_box = VBoxContainer.new()
	_title_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_box.add_theme_constant_override("separation", 10)
	root.add_child(_title_box)
	_place(_title_box, 0.07, 0.30)
	var rule := ColorRect.new()
	rule.color = Kit.GOLD
	rule.custom_minimum_size = Vector2(56, 4)
	rule.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_title_box.add_child(rule)
	_title_tag = Kit.label("", 18, Kit.GOLD, true)
	_title_main = Kit.label("", 54, Kit.INK, true)
	_title_sub = Kit.label("", 19, Kit.SUB)
	for l in [_title_tag, _title_main, _title_sub]:
		l.add_theme_constant_override("outline_size", 8)
		l.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.03, 0.75))
	_title_box.add_child(_title_tag)
	_title_box.add_child(_title_main)
	_title_box.add_child(_title_sub)
	_title_box.modulate.a = 0.0

	# 사고 기록 카드(실제 이벤트 값)
	_card = Kit.body("gun", 18, 12)
	root.add_child(_card)
	_place(_card, 1.0, BAR_RATIO + 0.05)
	_card.offset_left = -40
	_card.offset_right = -40
	_card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var card_box := VBoxContainer.new()
	card_box.add_theme_constant_override("separation", 6)
	_card.add_child(card_box)
	_card_title = Kit.label("", 19, Kit.BAD, true)
	_card_lines = Kit.label("", 17, Kit.INK)
	card_box.add_child(_card_title)
	card_box.add_child(_card_lines)
	_card.modulate.a = 0.0

	_status = Kit.label("", 17, Kit.GOLD, true)
	_status.add_theme_constant_override("outline_size", 6)
	_status.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.03, 0.8))
	root.add_child(_status)
	_place(_status, 0.5, BAR_RATIO * 0.5)
	_status.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_status.grow_vertical = Control.GROW_DIRECTION_BOTH
	_status.hide()


## 한 점에 고정한 컨트롤(크기는 내용에 맞춘다).
func _place(c: Control, x: float, y: float) -> void:
	c.anchor_right = x
	c.anchor_left = x
	c.anchor_bottom = y
	c.anchor_top = y


func _show_caption(tag: String, title: String, sub: String) -> void:
	_cap_tag.text = tag
	_cap_title.text = title
	_cap_sub.text = sub
	_tween(_caption, 1.0, 0.45)


func _hide_caption() -> void:
	_tween(_caption, 0.0, 0.3)


func _show_title(tag: String, title: String, sub: String) -> void:
	_title_tag.text = tag
	_title_main.text = title
	_title_sub.text = sub
	_tween(_title_box, 1.0, 0.9)


func _hide_title() -> void:
	_tween(_title_box, 0.0, 0.5)


func _show_card(title: String, lines: String) -> void:
	_card_title.text = title
	_card_lines.text = lines
	_tween(_card, 1.0, 0.35)


func _hide_card() -> void:
	_tween(_card, 0.0, 0.25)


func _tween(node: CanvasItem, alpha: float, seconds: float) -> void:
	var tw := create_tween()
	tw.set_ignore_time_scale(true)
	tw.tween_property(node, "modulate:a", alpha, seconds)
