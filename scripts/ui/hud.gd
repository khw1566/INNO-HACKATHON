extends CanvasLayer
## 인게임 HUD(main.tscn의 Hud 자리, A4 문서 4장). 산업 장비 계기판 테마(ui_kit.gd 규칙).
## 데이터는 계약만 읽는다: 그룹 forklift 차량의 get_state()(VehicleState), EventBus, Directors/Shift.get_hud_data().
## 난이도 3상태 표시는 VISIBILITY 표(문서 4.2)로 관리하고, GameConfig hud·hazard_alerts로 덮어쓴다.

const UiKit = preload("res://scripts/ui/ui_kit.gd")
const W = preload("res://scripts/ui/device_widgets.gd")
const HW = preload("res://scripts/ui/hud_widgets.gd")
const ControlIcons = preload("res://scripts/ui/control_icons.gd")
const FactoryMinimap = preload("res://scripts/ui/factory_minimap.gd")
const PauseMenu = preload("res://scripts/ui/pause_menu.gd")
const MockData = preload("res://scripts/ui/mock_data.gd")
const SafetyCoach = preload("res://scripts/ui/safety_coach.gd")

const DISPLAY_INK := UiKit.LCD_INK
const UPDATE_HZ := 30.0
const CALL_COVER_S := 10.0
const KEYBAR_IDLE_HIDE_S := 5.0
const ALERT_HOLD_S := 2.0
const SPEED_LIMIT_WAREHOUSE := 10.0
const START_FAILURE_TEXT := {
	"start_not_seated": "운전석에 앉으세요",
	"start_neutral": "시동 전 중립으로 바꾸세요",
	"start_parking_brake": "시동 전 주차 브레이크를 거세요",
}

## 문서 4.2 표. 값: true 표시 / false 숨김 / "peek" Tab 누르는 동안 / "idle" 5초 무입력 시 숨김.
const VISIBILITY := {
	"easy": {"shift_panel": true, "mission_card": true, "minimap": true, "minimap_npcs": true, "equipment": true,
		"tip_emphasis": true, "cluster": true, "key_bar": true, "vignette": true, "violation_alerts": true},
	"normal": {"shift_panel": true, "mission_card": true, "minimap": true, "minimap_npcs": false, "equipment": true,
		"tip_emphasis": false, "cluster": true, "key_bar": "idle", "vignette": false, "violation_alerts": true},
	"hard": {"shift_panel": false, "mission_card": "peek", "minimap": false, "minimap_npcs": false, "equipment": false,
		"tip_emphasis": false, "cluster": false, "key_bar": false, "vignette": false, "violation_alerts": false},
}

## 조작 바: [키 라벨, 이름, 설명, 그림]. 난이도 controls 값에 따라 목록이 다르다.
const KEYS_SIMPLE := [
	["W S", "전진·후진", "W 가속 · S 브레이크\n쉬움 난이도는 시동·벨트·주차가 자동입니다.", "drive"],
	["A D", "조향", "A 왼쪽 · D 오른쪽\n뒷바퀴로 조향하므로 차체 뒤가 바깥으로 돕니다.", "steer"],
	["4 5 6", "기어 1–3단", "4 정밀 작업 · 5 저속 이동 · 6 일반 주행", "gear"],
	["R F", "포크 올리기·내리기", "R 올리기 · F 내리기\n이동할 때는 포크를 바닥 가까이 내립니다.", "lift"],
	["H", "경적", "사람 근처를 지나거나 후진하기 전에 울립니다.", "horn"],
	["F1", "시점 전환", "F1 3인칭과 운전석 시점 전환\n운전석에서 휠 위로 확대, 아래로 광각, 휠 클릭으로 초기화", "camera"],
]
const KEYS_STANDARD := [
	["W S", "가속·브레이크", "W 가속 · S 브레이크", "drive"],
	["A D", "조향", "A 왼쪽 · D 오른쪽 (뒷바퀴 조향)", "steer"],
	["1 2 3", "전진·중립·후진", "1 전진 · 2 중립 · 3 후진", "direction"],
	["4 5 6", "기어 1–3단", "4 정밀 작업 · 5 저속 이동 · 6 일반 주행", "gear"],
	["Space", "주차 브레이크", "정차하면 걸고, 출발 전에 풉니다.", "parking"],
	["R F", "포크 승강", "R 올리기 · F 내리기", "lift"],
	["T G", "마스트 기울이기", "T 뒤로 · G 앞으로\n화물을 들고 이동할 때는 뒤로 기울입니다.", "tilt"],
	["H", "경적", "사람 근처·후진 전에 울립니다.", "horn"],
	["L B", "전조등·경광등", "L 전조등 · B 경광등\n야간에는 출발 전에 켭니다.", "lights"],
	["J", "안전벨트", "출발 전에 맵니다.", "belt"],
	["I K", "시동", "I 키 켜기/끄기 · K 시동 걸기", "key"],
	["P", "전화 무시", "운전 중 전화가 오면 P로 무시합니다.", "phone"],
	["F1", "시점 전환", "F1 3인칭과 운전석 시점 전환\n운전석에서 휠 위로 확대, 아래로 광각, 휠 클릭으로 초기화", "camera"],
]

var main: Node
var vehicle: Node
var shift: Node
var map_node: Node
var profile := "normal"
var vis: Dictionary = {}
var pause_menu: CanvasLayer
var tutorial_mode := false

# 화면 요소(이름 → Control). 검사 스크립트가 elements로 가시성을 확인한다.
var elements: Dictionary = {}
var screen: Control
var clock_seg: W.SegDisplay
var cash_seg: W.SegDisplay
var tier_seg: W.SegDisplay
var tier_cells: W.CellBar
var mission_caption: Label
var minimap_caption: Label
var mission_timer: HBoxContainer
var order_label: Label
var step_label: Label  # 메인필드 미션 단계(단계 n/4 · 제목)
var step_hint_label: Label  # 단계별 조작 안내
var progress_seg: W.SegDisplay
var progress_cells: W.CellBar
var time_seg: W.SegDisplay
var minimap: FactoryMinimap
var side_view: HW.ForkliftSide
var fork_seg: W.SegDisplay
var tilt_gauge: W.HalfGauge
var tilt_label: Label
var load_seg: W.SegDisplay
var tip_meter: HW.TipMeter
var speed_seg: W.SegDisplay
var speedometer: HW.Speedometer
var dir_lamps: HW.DirLamps
var gear_label: Label
var lamps: Dictionary = {}
var interlock_label: Label
var interlock_lcd: PanelContainer
var key_bar: HBoxContainer
var key_cards: Array[Control] = []
var vignette: HW.HazardVignette
var band: PanelContainer
var band_label: Label
var phone_box: Control
var phone_caller: Label
var phone_status: Label
var call_cover: Control
var call_timer_label: Label

# 상태
var last_state: Contracts.VehicleState
var since_update := 0.0
var idle_time := 0.0
var mission_peek := false  # 테스트용 강제 Tab
var band_time := 0.0
var band_countdown := 0.0
var band_countdown_text := ""
var phone_state := ""  # "", "ring", "answered"
var phone_id := ""
var phone_ring_time := 0.0
var call_time := 0.0
var alert_time := 0.0
var alert_target: Variant = null
var interlock_flash := 0.0
var hud_data: Dictionary = {}
var keys_mode := ""


func _ready() -> void:
	layer = 5
	screen = Control.new()
	screen.name = "Screen"
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.theme = Theme.new()
	screen.theme.default_font = UiKit.ui_font()
	screen.theme.set_stylebox("panel", "TooltipPanel", UiKit.message_style(UiKit.GOLD, 13, 9))
	screen.theme.set_color("font_color", "TooltipLabel", UiKit.INK)
	screen.theme.set_font_size("font_size", "TooltipLabel", 16)
	add_child(screen)
	vignette = HW.HazardVignette.new()
	vignette.name = "Vignette"
	screen.add_child(vignette)
	elements["vignette"] = vignette
	make_shift_panel()
	make_minimap()
	make_equipment()
	make_cluster()
	make_key_bar()
	make_band()
	make_phone()
	make_call_cover()
	pause_menu = PauseMenu.new()
	pause_menu.name = "PauseMenu"
	add_child(pause_menu)
	connect_bus()
	if not GameConfig.difficulty_changed.is_connected(_on_difficulty_changed):
		GameConfig.difficulty_changed.connect(_on_difficulty_changed)
	apply_difficulty(GameConfig.difficulty)


## main.gd가 호출(덕 타이핑). 차량·미션·맵을 계약 경로로 찾는다.
func setup(main_node: Node, practice := false) -> void:
	main = main_node
	tutorial_mode = practice
	const Settings := preload("res://scripts/ui/lobby_settings.gd")
	Settings.load_and_apply(get_viewport(), main)
	set_vehicle(get_tree().get_first_node_in_group(Contracts.GROUP_FORKLIFT))
	shift = main if practice else _find_with_method(main.get_node_or_null("Directors/Shift"), "get_hud_data")
	if shift and shift.has_method("request_end") and shift.get("enabled"):
		pause_menu.end_shift_requested = shift.request_end
	pause_menu.tutorial_mode = practice
	map_node = main if practice else _find_with_method(main.get_node_or_null("World"), "get_minimap_zones")
	mission_caption.text = "튜토리얼" if practice else "운반 주문"
	minimap_caption.text = "연습 코스" if practice else "공장 안내도"
	if not practice and map_node and map_node.has_method("minimap_title"):
		minimap_caption.text = map_node.minimap_title()
	mission_timer.visible = not practice
	_help(order_label, "현재 연습 구간입니다." if practice else "현재 운반 주문입니다. 출발 구역과 적재할 목적지를 표시합니다.")
	_help(progress_seg, "완료한 구간 수와 전체 구간 수입니다." if practice else "완료한 운반 건수와 전체 주문 수입니다.")
	_help(progress_cells, progress_seg.tooltip_text)
	refresh_map()
	apply_difficulty(GameConfig.difficulty)
	if shift and vehicle and not has_node("SafetyCoach"):
		var coach := SafetyCoach.new()
		coach.name = "SafetyCoach"
		coach.setup(shift, vehicle, practice, KEYS_SIMPLE if profile == "easy" else KEYS_STANDARD)
		add_child(coach)


func set_vehicle(v: Node) -> void:
	vehicle = v if v != null and v.has_method("get_state") else null


func set_shift(s: Node) -> void:
	shift = s


func set_map(m: Node) -> void:
	map_node = m
	refresh_map()


func refresh_map() -> void:
	var zones: Array = []
	if map_node and map_node.has_method("get_minimap_zones"):
		zones = map_node.get_minimap_zones()
	if zones.is_empty():
		zones = MockData.minimap_zones()
	minimap.set_zones(zones)


static func _find_with_method(slot: Node, method: String) -> Node:
	if slot == null:
		return null
	if slot.has_method(method):
		return slot
	for c in slot.get_children():
		if c.has_method(method):
			return c
	return null


# ---------- 난이도 ----------

func _on_difficulty_changed(name: String) -> void:
	apply_difficulty(name)


## 난이도 이름(easy|normal|hard)으로 표시 상태를 정한다. GameConfig hud=none이면 hard 표, hazard_alerts로 비네트.
func apply_difficulty(name: String) -> void:
	profile = name if VISIBILITY.has(name) else "normal"
	vis = (VISIBILITY[profile] as Dictionary).duplicate()
	if GameConfig.get_param("hud", "full") == "none":
		vis = (VISIBILITY["hard"] as Dictionary).duplicate()
	var alerts: String = str(GameConfig.get_param("hazard_alerts", ""))
	if alerts != "":
		vis["vignette"] = alerts == "visual_audio"
	if tutorial_mode:
		vis["key_bar"] = true
	var mode := str(GameConfig.get_param("controls", "standard"))
	build_key_cards(KEYS_SIMPLE if mode == "simple" else KEYS_STANDARD, mode)
	minimap.show_npcs = vis["minimap_npcs"]
	tip_meter.emphasis = vis["tip_emphasis"]
	idle_time = 0.0
	refresh_visibility()


func refresh_visibility() -> void:
	for key in ["shift_panel", "mission_card", "minimap", "equipment", "cluster", "key_bar"]:
		var rule: Variant = vis.get(key, false)
		var on := false
		if rule is bool:
			on = rule
		elif rule == "peek":
			on = mission_peek or Input.is_physical_key_pressed(KEY_TAB)
		elif rule == "idle":
			on = idle_time < KEYBAR_IDLE_HIDE_S
		(elements[key] as Control).visible = on
	if not vis.get("vignette", false):
		vignette.set_alert(0.0, 0.0, false)


## 검사용: 표 기준 현재 표시 여부.
func is_element_visible(key: String) -> bool:
	if key in ["minimap_npcs", "tip_emphasis", "violation_alerts"]:
		return bool(vis.get(key, false))
	if key == "vignette":
		return bool(vis.get("vignette", false))
	return (elements[key] as Control).visible


# ---------- 갱신 ----------

func _process(delta: float) -> void:
	var bar: Control = elements["key_bar"]
	if bar.visible and bar.get_global_rect().has_point(screen.get_global_mouse_position()):
		idle_time = 0.0
	else:
		idle_time += delta
	since_update += delta
	if since_update >= 1.0 / UPDATE_HZ:
		since_update = 0.0
		if vehicle and is_instance_valid(vehicle):
			var st: Variant = vehicle.get_state()
			if st is Contracts.VehicleState:
				update_from_state(st)
		update_hud_data()
		update_npcs()
	refresh_visibility()
	update_band(delta)
	update_phone(delta)
	update_alert(delta)
	if interlock_flash > 0.0:
		interlock_flash = maxf(0.0, interlock_flash - delta)
		interlock_lcd.modulate = Color(1.0, 0.75, 0.6) if fmod(interlock_flash, 0.4) < 0.2 else Color.WHITE
	elif interlock_lcd.modulate != Color.WHITE:
		interlock_lcd.modulate = Color.WHITE


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion or (event is InputEventKey and event.pressed) \
			or (event is InputEventMouseButton and event.pressed) or event is InputEventJoypadButton:
		idle_time = 0.0


func _unhandled_input(event: InputEvent) -> void:
	if event.is_echo():
		return
	if event.is_action_pressed("pause") and not pause_menu.visible:
		get_viewport().set_input_as_handled()
		pause_menu.open()
	elif event.is_action_pressed("phone_dismiss") and phone_state == "ring":
		dismiss_phone()


## VehicleState 하나로 계기 전부를 갱신한다(테스트에서 직접 호출 가능).
func update_from_state(st: Contracts.VehicleState) -> void:
	if profile == "hard" and last_state != null and gear_label.text != "%d단" % st.gear:
		show_message("기어 %d단" % st.gear, UiKit.GOLD, 1.8)
	gear_label.text = "%d단" % st.gear
	last_state = st
	# 포크 높이: ForkTip 마커 월드 Y(fork_tip_height)를 차량 지면점 기준 높이로.
	var fork_h := fork_height_above_ground(st)
	side_view.set_pose(fork_h, st.tilt, st.load_attached)
	fork_seg.set_text("%.2f" % clampf(fork_h, 0.0, 9.99))
	tilt_gauge.set_value((st.tilt + 1.0) * 0.5)
	tilt_label.text = "%+.0f°" % (st.tilt * 6.0)
	load_seg.set_text(str(int(round(st.load_mass))) if st.load_attached else "0")
	tip_meter.set_value(st.tip_risk)
	speed_seg.set_text("%.1f" % absf(st.speed_kmh))
	speedometer.set_speed(st.speed_kmh)
	dir_lamps.set_direction(st.direction)
	set_lamp("parking", 1 if st.parking_brake else 0)
	set_lamp("belt", 0 if st.seat_belt else (2 if st.engine_running else 1))
	set_lamp("engine", 1 if st.engine_running else 0)
	set_lamp("headlamp", 1 if st.headlamps else 0)
	set_lamp("beacon", 1 if st.beacon else 0)
	set_lamp("tip", 2 if st.tip_risk >= 0.7 else (1 if st.tip_risk >= 0.5 else 0))
	interlock_label.text = HW.drive_status(st)
	interlock_label.add_theme_color_override("font_color", HW.drive_color(st))
	minimap.set_forklift(st.transform)


static func fork_height_above_ground(st: Contracts.VehicleState) -> float:
	return st.fork_tip_height - st.transform.origin.y


func set_lamp(id: String, level: int) -> void:
	if lamps.has(id):
		(lamps[id] as W.Lamp).set_level(level)


func update_hud_data() -> void:
	if shift and is_instance_valid(shift) and shift.has_method("get_hud_data"):
		hud_data = shift.get_hud_data()
	elif hud_data.is_empty() or hud_data.get("_mock", false):
		hud_data = MockData.hud_data(SimClock.t)
		hud_data["_mock"] = true
	apply_hud_data(hud_data)


func apply_hud_data(d: Dictionary) -> void:
	cash_seg.set_text(str(int(d.get("cash", 0))))
	tier_seg.set_text(str(int(d.get("tier", 1))))
	tier_cells.set_fraction(fmod(float(d.get("xp", 0)), 100.0) / 100.0)
	var clock := str(d.get("clock_text", ""))
	clock_seg.set_text(clock.replace(" ", ""))
	order_label.text = str(d.get("order_text", "주문 없음"))
	var step_text := str(d.get("step_text", ""))
	var step_hint := str(d.get("step_hint", ""))
	step_label.text = step_text
	step_label.visible = not step_text.is_empty()
	step_hint_label.text = step_hint
	step_hint_label.visible = not step_hint.is_empty()
	var prog: Variant = d.get("progress", [0, 0])
	var done := 0
	var total := 0
	if prog is Array and prog.size() >= 2:
		done = int(prog[0])
		total = int(prog[1])
	progress_seg.set_text("%d-%d" % [done, total])
	progress_cells.set_fraction(float(done) / maxf(1.0, float(total)))
	var left := maxf(0.0, float(d.get("time_left_s", 0.0)))
	time_seg.set_text("%d:%02d" % [int(left) / 60, int(left) % 60])
	var tp: Variant = d.get("target_pos", null)
	if tp is Array and tp.size() >= 3:
		minimap.set_target(Vector2(float(tp[0]), float(tp[2])))
	elif tp is Vector3:
		minimap.set_target(Vector2(tp.x, tp.z))
	else:
		minimap.set_target(Vector2.INF)


func update_npcs() -> void:
	if not minimap.show_npcs:
		return
	var pts := PackedVector2Array()
	for n in get_tree().get_nodes_in_group(Contracts.GROUP_NPC):
		if n is Node3D:
			pts.append(Vector2(n.global_position.x, n.global_position.z))
	minimap.set_npcs(pts)


# ---------- EventBus ----------

func connect_bus() -> void:
	var links := {
		&"interlock_blocked": _on_interlock_blocked, &"hazard_started": _on_hazard_started,
		&"hazard_resolved": _on_hazard_resolved, &"violation": _on_violation, &"phone_event": _on_phone_event,
		&"load_event": _on_load_event, &"shift_started": _on_shift_started, &"shift_ended": _on_shift_ended,
		&"tip_over": _on_tip_over, &"proximity_alert": _on_proximity_alert,
	}
	for sig: StringName in links:
		if not EventBus.is_connected(sig, links[sig]):
			EventBus.connect(sig, links[sig])


func _exit_tree() -> void:
	for sig: StringName in Contracts.EVENT_SIGNALS:
		for conn in EventBus.get_signal_connection_list(sig):
			if conn["callable"].get_object() == self:
				EventBus.disconnect(sig, conn["callable"])


func _on_interlock_blocked(e: Dictionary) -> void:
	interlock_flash = 1.6
	if profile == "easy":
		var reason := str(e.get("reason", "구동이 차단되었습니다"))
		show_message(START_FAILURE_TEXT.get(reason, HW.INTERLOCK_TEXT.get(reason, reason)), UiKit.WARN, 2.5)


func _on_hazard_started(e: Dictionary) -> void:
	var meta: Dictionary = e.get("meta", {}) if e.get("meta") is Dictionary else {}
	match str(e.get("type", "")):
		"tip_risk_bait":
			var msg := str(meta.get("message", "급한 지시! 서둘러 옮기세요"))
			var cd := float(meta.get("countdown_s", meta.get("duration_s", 0.0)))
			show_message(msg, UiKit.GOLD, maxf(cd, 4.0), cd)
		"night_start":
			show_message(str(meta.get("message", "야간 작업 전 조명을 점검하세요")), UiKit.GOLD, 5.0)
		"phone":
			pass  # phone_event(ring)로 처리
		_:
			if meta.has("message"):
				show_message(str(meta["message"]), UiKit.WARN, 3.5)
	if meta.has("alert_target") or e.has("pos"):
		raise_alert(meta.get("alert_target", e.get("pos")))


func _on_hazard_resolved(e: Dictionary) -> void:
	if str(e.get("type", "")) == "tip_risk_bait" and band_countdown > 0.0:
		band_time = minf(band_time, 0.8)
	if phone_state != "" and str(e.get("id", "")) == phone_id and phone_id != "":
		close_phone()


func _on_violation(e: Dictionary) -> void:
	if not vis.get("violation_alerts", false):
		return
	var sev := str(e.get("severity", "warn"))
	show_message("[%s] %s" % [UiKit.severity_text(sev), str(e.get("title", e.get("rule_id", "위반")))], UiKit.severity_color(sev), 3.5)


func _on_load_event(e: Dictionary) -> void:
	if profile == "hard":
		return
	match str(e.get("kind", "")):
		"credited": show_message("%s 완료 · %d/%d" % ["상차" if e.get("zone_id") == "truck_bay" else "운반",
			int(e.get("loads_delivered", 0)), int(e.get("loads_total", 0))], UiKit.OK, 2.5)
		"fell": show_message("화물이 떨어졌습니다", UiKit.BAD, 3.0)


func _on_shift_started(e: Dictionary) -> void:
	show_message("시프트 시작 · 안전 운행하세요", UiKit.OK, 3.0)


func _on_shift_ended(_e: Dictionary) -> void:
	close_phone()
	show_message("시프트 종료", UiKit.GOLD, 3.0)


func _on_tip_over(_e: Dictionary) -> void:
	show_message("지게차가 전도되었습니다", UiKit.BAD, 5.0)


func _on_proximity_alert(e: Dictionary) -> void:
	if str(e.get("kind", "")) == "npc":
		raise_alert(e.get("other_id", null))


# ---------- 메시지 띠 ----------

## 가운데 위 메시지. countdown_s > 0이면 남은 초를 함께 표시한다.
func show_message(text: String, accent: Color, duration: float, countdown_s := 0.0) -> void:
	band_label.text = text
	band_countdown_text = text
	band_label.add_theme_color_override("font_color", accent.lightened(0.35))
	(band.get_theme_stylebox("panel") as StyleBoxFlat).border_color = accent
	band_time = duration
	band_countdown = countdown_s
	band.visible = true
	band.modulate.a = 1.0


func update_band(delta: float) -> void:
	if band_time <= 0.0:
		band.visible = false
		return
	band_time -= delta
	if band_countdown > 0.0:
		band_countdown = maxf(0.0, band_countdown - delta)
		band_label.text = "%s  ·  %d초" % [band_countdown_text, int(ceil(band_countdown))]
	band.modulate.a = clampf(band_time / 0.4, 0.0, 1.0)


# ---------- 위험 비네트 ----------

func raise_alert(target: Variant) -> void:
	if not vis.get("vignette", false):
		return
	alert_target = target
	alert_time = ALERT_HOLD_S


func update_alert(delta: float) -> void:
	if alert_time <= 0.0:
		return
	alert_time -= delta
	if not vis.get("vignette", false):
		alert_time = 0.0
		return
	var strength := clampf(alert_time / ALERT_HOLD_S + 0.3, 0.0, 1.0) if alert_time > 0.0 else 0.0
	var pos: Variant = resolve_target(alert_target)
	if pos is Vector3 and last_state:
		vignette.set_alert(strength, bearing_to(last_state.transform, pos), true)
	else:
		vignette.set_alert(strength, 0.0, false)


## 차량 기준 대상 방향(0 = 정면 +Z, + = 운전자 오른쪽 -X).
static func bearing_to(xform: Transform3D, world: Vector3) -> float:
	var local := xform.affine_inverse() * world
	return atan2(-local.x, local.z)


func resolve_target(target: Variant) -> Variant:
	if target is Vector3:
		return target
	if target is Array and target.size() >= 3:
		return Vector3(float(target[0]), float(target[1]), float(target[2]))
	if target is String or target is StringName:
		for n in get_tree().get_nodes_in_group(Contracts.GROUP_NPC):
			if n is Node3D and (String(n.name) == String(target) or str(n.get_meta("entity_id", "")) == String(target)):
				return n.global_position
	return null


# ---------- 휴대폰 ----------

func _on_phone_event(e: Dictionary) -> void:
	var st := str(e.get("state", ""))
	if st == "ring":
		if phone_state == "answered":
			return
		phone_state = "ring"
		phone_id = str(e.get("id", ""))
		var meta: Dictionary = e.get("meta", {}) if e.get("meta") is Dictionary else {}
		phone_caller.text = str(e.get("caller", meta.get("caller", "알 수 없는 번호")))
		phone_status.text = "전화 수신 중"
		phone_ring_time = 0.0
		phone_box.position.y = -286.0
		phone_box.visible = true
		phone_box.create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT).tween_property(phone_box, "position:y", -330.0, 0.15)
	elif st in ["dismissed", "ignored"]:
		if phone_state == "ring":
			close_phone()
	elif st == "answered" and phone_state == "ring":
		start_call()


## "받기" 버튼. 운전 방해 연출: 10초 동안 화면 오른쪽 1/3을 통화 화면이 가린다.
func answer_phone() -> void:
	if phone_state != "ring":
		return
	start_call()
	EventBus.emit_event(&"phone_event", {"state": "answered", "id": phone_id})


func start_call() -> void:
	phone_state = "answered"
	phone_box.visible = false
	call_time = CALL_COVER_S
	call_cover.visible = true


## "무시" 버튼 또는 P.
func dismiss_phone() -> void:
	if phone_state != "ring":
		return
	close_phone()
	EventBus.emit_event(&"phone_event", {"state": "dismissed", "id": phone_id})


func close_phone() -> void:
	phone_state = ""
	phone_box.visible = false
	call_cover.visible = false
	call_time = 0.0


func update_phone(delta: float) -> void:
	if phone_state == "ring":
		phone_ring_time += delta
		var buzz := fmod(phone_ring_time, 1.2) < 0.7
		phone_box.position.x = phone_base_x + (sin(phone_ring_time * 60.0) * 3.0 if buzz else 0.0)
		phone_box.rotation = sin(phone_ring_time * 55.0) * 0.02 if buzz else 0.0
	elif phone_state == "answered":
		call_time -= delta
		call_timer_label.text = "통화 중 00:%02d" % int(CALL_COVER_S - call_time)
		if call_time <= 0.0:
			close_phone()


# ---------- 조립: 왼쪽 위 시프트 패널 + 미션 카드 ----------

func make_shift_panel() -> void:
	var col := VBoxContainer.new()
	col.name = "TopLeft"
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 10)
	col.position = Vector2(24, 20)
	screen.add_child(col)

	var panel := UiKit.body("black", 9, 9, 10)
	panel.name = "ShiftPanel"
	col.add_child(panel)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	panel.add_child(row)
	clock_seg = W.SegDisplay.new().configure("88:88", Vector2(19, 33))
	row.add_child(lcd_cell("clock", clock_seg, "시작한 뒤 흐른 시간입니다.\n표시는 분:초 형식입니다."))
	cash_seg = W.SegDisplay.new().configure("8888888", Vector2(11, 20))
	var cash_cell := lcd_cell("cash", cash_seg, "보유금(원). 안전하게 운반할수록 많이 받습니다.")
	cash_cell.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(cash_cell)
	var tier_box := HBoxContainer.new()
	tier_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tier_box.add_theme_constant_override("separation", 5)
	tier_box.add_child(UiKit.label("T", 15, DISPLAY_INK, true))
	tier_seg = W.SegDisplay.new().configure("8", Vector2(11, 20))
	tier_box.add_child(tier_seg)
	tier_cells = W.CellBar.new().configure(8, Vector2(5, 16))
	tier_box.add_child(tier_cells)
	var tier_cell := lcd_cell("tier", tier_box, "숙련도 등급과 다음 등급까지의 경험치.")
	tier_cell.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(tier_cell)
	elements["shift_panel"] = panel

	var card := UiKit.body("silver", 10, 9, 10)
	card.name = "MissionCard"
	screen.add_child(card)
	card.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	card.offset_left = -24
	card.offset_right = -24
	card.offset_top = 20
	var lcd := UiKit.lcd(9, 6)
	lcd.custom_minimum_size = Vector2(318, 0)
	card.add_child(lcd)
	var stack := VBoxContainer.new()
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_theme_constant_override("separation", 8)
	lcd.add_child(stack)
	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_theme_constant_override("separation", 6)
	stack.add_child(head)
	head.add_child(icon_rect("mission", DISPLAY_INK, 18))
	mission_caption = UiKit.label("운반 주문", 15, DISPLAY_INK, true)
	head.add_child(mission_caption)
	order_label = UiKit.label("", 18, UiKit.INK, true)
	order_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stack.add_child(order_label)
	step_label = UiKit.label("", 16, UiKit.WARN, true)
	step_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	step_label.visible = false
	stack.add_child(step_label)
	_help(step_label, "지금 해야 할 단계입니다. 1 화물로 이동 → 2 포크 넣고 들기 → 3 목적지로 운반 → 4 내려놓기.")
	step_hint_label = UiKit.label("", 14, UiKit.INK)
	step_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	step_hint_label.visible = false
	stack.add_child(step_hint_label)
	_help(order_label, "현재 운반 주문입니다. 출발 구역과 적재할 목적지를 표시합니다.")
	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override("separation", 8)
	stack.add_child(line)
	progress_seg = W.SegDisplay.new().configure("8-8", Vector2(10, 18))
	line.add_child(progress_seg)
	_help(progress_seg, "완료한 운반 건수와 전체 주문 수입니다.")
	progress_cells = W.CellBar.new().configure(10, Vector2(7, 12))
	progress_cells.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(progress_cells)
	_help(progress_cells, progress_seg.tooltip_text)
	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(spacer)
	mission_timer = HBoxContainer.new()
	line.add_child(mission_timer)
	mission_timer.add_child(icon_rect("clock", DISPLAY_INK, 18))
	time_seg = W.SegDisplay.new().configure("8:88", Vector2(10, 18))
	mission_timer.add_child(time_seg)
	_help(mission_timer, "시프트가 끝날 때까지 남은 시간입니다.")
	card.add_child(LcdGlassOver.new())
	elements["mission_card"] = card


func lcd_cell(icon: String, content: Control, tip: String) -> PanelContainer:
	var lcd := UiKit.lcd(8, 6)
	_help(lcd, tip)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	lcd.add_child(row)
	row.add_child(icon_rect(icon, DISPLAY_INK, 20))
	content.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(content)
	return lcd


static func _help(control: Control, text: String) -> void:
	control.mouse_filter = Control.MOUSE_FILTER_PASS
	control.tooltip_text = text


func icon_rect(kind: String, tint: Color, px: int) -> TextureRect:
	var t := TextureRect.new()
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.texture = ControlIcons.symbol(kind, tint)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.custom_minimum_size = Vector2(px, px)
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return t


## 액정 유리 장식을 카드 전체에 덮을 때 쓰는 빈 컨트롤(현재는 없음, 자리만).
class LcdGlassOver extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE


# ---------- 오른쪽 아래: 미니맵 ----------

func make_minimap() -> void:
	var box := UiKit.body("gun", 10, 10, 12)
	box.name = "Minimap"
	screen.add_child(box)
	box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	box.offset_left = -24
	box.offset_right = -24
	box.offset_top = -22
	box.offset_bottom = -22
	var stack := VBoxContainer.new()
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_theme_constant_override("separation", 5)
	box.add_child(stack)
	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(icon_rect("map", UiKit.INK, 16))
	minimap_caption = UiKit.label("공장 안내도", 15, UiKit.INK, true)
	head.add_child(minimap_caption)
	stack.add_child(head)
	var bezel := PanelContainer.new()
	bezel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bezel.add_theme_stylebox_override("panel", UiKit.lcd_style(0, 0))
	stack.add_child(bezel)
	minimap = FactoryMinimap.new()
	minimap.custom_minimum_size = Vector2(260, 166)
	bezel.add_child(minimap)
	_help(minimap, "하늘색 화살표는 내 지게차와 진행 방향입니다.\n깜박이는 원은 현재 목적지 위치입니다.")
	bezel.add_child(W.LcdGlass.new())
	elements["minimap"] = box


# ---------- 오른쪽 가운데: 장비 상태 ----------

func make_equipment() -> void:
	var box := UiKit.body("silver", 10, 10, 12)
	box.name = "Equipment"
	screen.add_child(box)
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.offset_left = -24
	box.offset_right = -24
	box.offset_top = -40
	box.offset_bottom = 150
	var lcd := UiKit.lcd(8, 6)
	box.add_child(lcd)
	var stack := VBoxContainer.new()
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_theme_constant_override("separation", 4)
	lcd.add_child(stack)
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_theme_constant_override("separation", 6)
	stack.add_child(top)
	side_view = HW.ForkliftSide.new()
	side_view.custom_minimum_size = Vector2(150, 96)
	top.add_child(side_view)
	_help(side_view, "포크 높이와 마스트 기울기를 측면에서 보여줍니다.\n화물을 들고 있으면 포크 위에 상자가 표시됩니다.")
	var readings := VBoxContainer.new()
	readings.mouse_filter = Control.MOUSE_FILTER_IGNORE
	readings.add_theme_constant_override("separation", 2)
	top.add_child(readings)
	fork_seg = W.SegDisplay.new().configure("8.88", Vector2(11, 20))
	readings.add_child(reading("fork", fork_seg, "m", "지면에서 포크 끝까지의 높이입니다.\n이동할 때는 포크를 바닥 가까이 내리세요."))
	load_seg = W.SegDisplay.new().configure("8888", Vector2(9, 16))
	readings.add_child(reading("weight", load_seg, "kg", "지금 포크에 실린 화물의 무게입니다."))
	speed_seg = W.SegDisplay.new().configure("88.8", Vector2(9, 16))
	readings.add_child(reading("speed", speed_seg, "km/h", "현재 이동 속도입니다. 후진할 때도 속력의 크기를 표시합니다."))
	var mid := HBoxContainer.new()
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mid.add_theme_constant_override("separation", 6)
	stack.add_child(mid)
	tilt_gauge = W.HalfGauge.new().configure("tilt", 0.0)
	tilt_gauge.custom_minimum_size = Vector2(78, 46)
	_help(tilt_gauge, "마스트의 기울기입니다.\nT 뒤로 기울이기 · G 앞으로 기울이기")
	mid.add_child(tilt_gauge)
	tilt_label = UiKit.label("+0°", 15, DISPLAY_INK, true)
	tilt_label.size_flags_vertical = Control.SIZE_SHRINK_END
	mid.add_child(tilt_label)
	_help(tilt_label, tilt_gauge.tooltip_text)
	var tip_col := VBoxContainer.new()
	tip_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tip_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tip_col.alignment = BoxContainer.ALIGNMENT_END
	mid.add_child(tip_col)
	var tip_head := HBoxContainer.new()
	tip_head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tip_head.add_child(icon_rect("tip", DISPLAY_INK, 16))
	tip_head.add_child(UiKit.label("전도 위험", 12, DISPLAY_INK, true))
	tip_col.add_child(tip_head)
	tip_meter = HW.TipMeter.new()
	tip_meter.custom_minimum_size = Vector2(130, 14)
	tip_col.add_child(tip_meter)
	_help(tip_col, "막대가 차오를수록 전도 위험이 큽니다.\n회전 전에 감속하고 포크를 낮추세요.")
	box.add_child(W.LcdGlass.new())
	elements["equipment"] = box


func reading(icon: String, seg: Control, unit: String, tip: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	_help(row, tip)
	row.add_theme_constant_override("separation", 4)
	row.add_child(icon_rect(icon, DISPLAY_INK, 16))
	seg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(seg)
	var u := UiKit.label(unit, 11, DISPLAY_INK, true)
	u.size_flags_vertical = Control.SIZE_SHRINK_END
	row.add_child(u)
	return row


# ---------- 왼쪽 아래: 계기판 클러스터 ----------

func make_cluster() -> void:
	var box := UiKit.body("black", 12, 10, 16)
	box.name = "Cluster"
	screen.add_child(box)
	box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	box.offset_left = 24
	box.offset_bottom = -22
	box.offset_top = -22
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)
	speedometer = HW.Speedometer.new()
	speedometer.custom_minimum_size = Vector2(158, 158)
	speedometer.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	speedometer.limit_kmh = SPEED_LIMIT_WAREHOUSE
	row.add_child(speedometer)
	_help(speedometer, "현재 속도입니다.\n색이 바뀌는 눈금은 제한속도 기준입니다.")
	var right := VBoxContainer.new()
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right.add_theme_constant_override("separation", 6)
	right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(right)
	dir_lamps = HW.DirLamps.new()
	_help(dir_lamps, "선택된 주행 방향입니다.\n1 전진(F) · 2 중립(N) · 3 후진(R)")
	right.add_child(dir_lamps)
	var transmission := HBoxContainer.new()
	transmission.mouse_filter = Control.MOUSE_FILTER_IGNORE
	transmission.add_theme_constant_override("separation", 8)
	right.add_child(transmission)
	gear_label = UiKit.label("3단", 16, DISPLAY_INK, true)
	gear_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	transmission.add_child(gear_label)
	_help(gear_label, "현재 선택한 기어입니다.\n4로 1단 · 5로 2단 · 6으로 3단을 선택합니다.")
	var grid := GridContainer.new()
	grid.columns = 3
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	transmission.add_child(grid)
	for spec in [["parking", "parking", "주차 브레이크가 체결되면 켜집니다.\nSpace로 체결하거나 풉니다."],
			["belt", "belt", "안전벨트를 매지 않았으면 켜집니다.\nJ로 벨트를 맵니다."],
			["engine", "engine", "엔진이 켜져 있으면 점등합니다.\nI로 전원을 켜고 K로 시동합니다."],
			["headlamp", "headlamp", "전조등이 켜져 있으면 점등합니다.\nL로 전조등을 켜고 끕니다."],
			["beacon", "beacon", "경광등이 켜져 있으면 점등합니다.\nB로 경광등을 켜고 끕니다."],
			["tip", "tip", "전도 위험이 높아지면 켜집니다.\n감속하고 포크를 내리세요."]]:
		var lamp: W.Lamp = W.Lamp.new().configure(spec[1])
		_help(lamp, spec[2])
		grid.add_child(lamp)
		lamps[spec[0]] = lamp
	interlock_lcd = UiKit.lcd(8, 5)
	interlock_lcd.custom_minimum_size = Vector2(196, 0)
	right.add_child(interlock_lcd)
	interlock_label = UiKit.label("시동을 거세요 (K)", 15, DISPLAY_INK, true)
	interlock_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	interlock_label.custom_minimum_size = Vector2(180, 0)
	interlock_lcd.add_child(interlock_label)
	_help(interlock_lcd, "운전 가능 여부를 표시합니다.\n구동이 차단되면 계기판에 원인이 표시됩니다.")
	elements["cluster"] = box


# ---------- 아래 가운데: 조작 아이콘 바 ----------

func make_key_bar() -> void:
	var holder := UiKit.body("gun", 10, 8, 12)
	holder.name = "KeyBar"
	screen.add_child(holder)
	holder.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	holder.grow_horizontal = Control.GROW_DIRECTION_BOTH
	holder.grow_vertical = Control.GROW_DIRECTION_BEGIN
	holder.offset_bottom = -18
	holder.offset_top = -18
	holder.offset_left = 40
	holder.offset_right = 40
	key_bar = HBoxContainer.new()
	key_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	key_bar.add_theme_constant_override("separation", 6)
	holder.add_child(key_bar)
	elements["key_bar"] = holder


func build_key_cards(list: Array, mode: String) -> void:
	if mode == keys_mode and not key_cards.is_empty():
		return
	keys_mode = mode
	for c in key_cards:
		c.queue_free()
	key_cards.clear()
	var styles := UiKit.key_styles()
	for spec: Array in list:
		var card := PanelContainer.new()
		card.mouse_filter = Control.MOUSE_FILTER_PASS
		card.tooltip_text = "%s\n%s" % [spec[1], spec[2]]
		card.add_theme_stylebox_override("panel", styles["rest"][0])
		var stack := VBoxContainer.new()
		stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stack.add_theme_constant_override("separation", 0)
		card.add_child(stack)
		var pic := TextureRect.new()
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pic.texture = ControlIcons.texture(spec[3])
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.custom_minimum_size = Vector2(40, 32)
		stack.add_child(pic)
		var key := UiKit.label(spec[0], 12, UiKit.INK, true)
		key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		stack.add_child(key)
		key_bar.add_child(card)
		key_cards.append(card)


# ---------- 가운데 위: 메시지 띠 ----------

func make_band() -> void:
	band = PanelContainer.new()
	band.name = "MessageBand"
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := UiKit.message_style(UiKit.GOLD, 22, 10)
	style.set_border_width_all(3)
	band.add_theme_stylebox_override("panel", style)
	screen.add_child(band)
	band.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	band.grow_horizontal = Control.GROW_DIRECTION_BOTH
	band.offset_top = 22
	band_label = UiKit.label("", 22, UiKit.INK, true)
	band_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	band.add_child(band_label)
	band.visible = false
	elements["message_band"] = band


# ---------- 오른쪽 아래: 휴대폰 ----------

var phone_base_x := 0.0


func make_phone() -> void:
	var anchor := Control.new()
	anchor.name = "PhoneAnchor"
	anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(anchor)
	anchor.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	var body := UiKit.body("black", 12, 14, 22)
	body.name = "Phone"
	body.custom_minimum_size = Vector2(200, 300)
	anchor.add_child(body)
	body.position = Vector2(-228, -330)
	phone_base_x = body.position.x
	body.pivot_offset = Vector2(100, 150)
	var stack := VBoxContainer.new()
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_theme_constant_override("separation", 10)
	body.add_child(stack)
	var screen_lcd := UiKit.lcd(10, 10)
	screen_lcd.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(screen_lcd)
	var inner := VBoxContainer.new()
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.alignment = BoxContainer.ALIGNMENT_CENTER
	inner.add_theme_constant_override("separation", 8)
	screen_lcd.add_child(inner)
	var ph := icon_rect("phone", DISPLAY_INK, 40)
	ph.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	inner.add_child(ph)
	phone_status = UiKit.label("전화 수신 중", 14, DISPLAY_INK, true)
	phone_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	inner.add_child(phone_status)
	phone_caller = UiKit.label("", 22, DISPLAY_INK, true)
	phone_caller.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	inner.add_child(phone_caller)
	screen_lcd.add_child(W.LcdGlass.new())
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	stack.add_child(buttons)
	var answer := phone_button("받기", UiKit.OK, answer_phone)
	answer.tooltip_text = "전화를 받습니다. 통화 중에는 화면 오른쪽 일부가 가려집니다."
	buttons.add_child(answer)
	var ignore := phone_button("무시 P", UiKit.BAD, dismiss_phone)
	ignore.tooltip_text = "전화를 받지 않고 닫습니다. P 키로도 무시할 수 있습니다."
	buttons.add_child(ignore)
	body.visible = false
	phone_box = body
	elements["phone"] = body


func phone_button(caption: String, color: Color, action: Callable) -> Button:
	var b := Button.new()
	b.text = caption
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, 40)
	b.add_theme_font_override("font", UiKit.ui_font(true))
	b.add_theme_font_size_override("font_size", 16)
	b.add_theme_color_override("font_color", UiKit.INK)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_stylebox_override("normal", UiKit.key_box(color.darkened(0.45), color.darkened(0.75)))
	b.add_theme_stylebox_override("hover", UiKit.key_box(color.darkened(0.3), color.darkened(0.6)))
	b.add_theme_stylebox_override("pressed", UiKit.key_box(color.darkened(0.55), color.darkened(0.8)))
	b.pressed.connect(action)
	return b


## 통화 중 화면 오른쪽 1/3을 가리는 연출.
func make_call_cover() -> void:
	call_cover = PanelContainer.new()
	call_cover.name = "CallCover"
	call_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#1a201e")
	style.border_color = Color("#0b0d0e")
	style.border_width_left = 6
	call_cover.add_theme_stylebox_override("panel", style)
	screen.add_child(call_cover)
	call_cover.anchor_left = 2.0 / 3.0
	call_cover.anchor_right = 1.0
	call_cover.anchor_top = 0.0
	call_cover.anchor_bottom = 1.0
	var inner := VBoxContainer.new()
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.alignment = BoxContainer.ALIGNMENT_CENTER
	inner.add_theme_constant_override("separation", 14)
	call_cover.add_child(inner)
	var ph := icon_rect("phone", UiKit.OK, 72)
	ph.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	inner.add_child(ph)
	call_timer_label = UiKit.label("통화 중", 26, UiKit.INK, true)
	call_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	inner.add_child(call_timer_label)
	var warn := UiKit.label("운전 중 통화는 시야를 가립니다", 16, UiKit.WARN, true)
	warn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	inner.add_child(warn)
	call_cover.visible = false
	elements["call_cover"] = call_cover
