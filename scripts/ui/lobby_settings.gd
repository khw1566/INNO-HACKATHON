extends PanelContainer
## 원본: Excavator-Simulation/site-prototype/scripts/lobby_settings.gd
## 설정 패널(로비·일시정지 공용). 탭 = 그래픽·오디오·조작·기타. 값은 user://settings.cfg에 저장.
## 기타 탭에서 AI 피드백 연결을 확인할 수 있다.

signal closed
signal graphics_saved(config: ConfigFile)

const CabViewSettings = preload("res://scripts/ui/cab_view_settings.gd")
const LodSettings = preload("res://scripts/ui/lod_settings.gd")
const Style = preload("res://scripts/ui/menu_style.gd")
const Kit = preload("res://scripts/ui/ui_kit.gd")
const Rugged = preload("res://scripts/ui/rugged_surface.gd")
const FeedbackClient = preload("res://scripts/feedback/feedback_client.gd")
const GRAPHICS := [
	["shadows", "그림자 품질", ["끄기", "낮음", "중간", "높음"], 3],
	# FXAA는 화면 후처리라 Intel UHD에서 2× MSAA보다 GPU 약 3 ms 싸다(docs/perf.md 프레임 분해).
	["antialiasing", "안티에일리어싱", ["끄기", "FXAA", "2× MSAA", "4× MSAA", "8× MSAA"], 1],
	["textures", "텍스처 품질", ["낮음", "중간", "높음"], 2],
	["fog", "연무 효과", ["끄기", "켜기"], 1],
	LodSettings.OPTION,
]
const VOLUME := ["0%", "25%", "50%", "75%", "100%"]
const AUDIO := [
	["master", "마스터 음량", VOLUME, 3],
	["effects", "효과음", VOLUME, 3],
	["alarm", "경보음", VOLUME, 4],
]
const CONTROLS := [
	["mouse_sensitivity", "마우스 감도", ["50%", "70%", "100%", "130%"], 2],
	["joy_deadzone", "조이스틱 데드존", ["5%", "10%", "15%", "20%"], 1],
]
const SECTIONS := {"graphics": GRAPHICS, "audio": AUDIO, "controls": CONTROLS}
const TABS := ["그래픽", "오디오", "조작", "기타"]
const KEY_GUIDE := "W/S 가속·브레이크  A/D 조향  1/2/3 전진·중립·후진  Space 주차 브레이크\n4/5/6 기어 1/2/3단 (1단 정밀 작업)\nR/F 포크  T/G 틸트  H 경적  L/B 전조등·경광등  J 벨트  I/K 시동  P 전화 무시  F1 시점  Esc 일시정지\n운전석 시야각  휠 위로 확대  휠 아래로 광각  휠 클릭으로 초기화"

var choices: Dictionary = {}
var slider_readouts: Dictionary = {}
var config := ConfigFile.new()
var saved: Dictionary = {}
var tabs: TabContainer
var apply: Button
var feedback: Label
var ai_status: Label
var testing_gemini := false
var http: HTTPRequest
var in_game := false


func _ready() -> void:
	add_theme_stylebox_override("panel", Rugged.plate(Color("#30383d"), 35, 29))
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 15)
	add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	var title := Kit.label("환경 설정", 41, Kit.INK, true)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(title)
	if in_game:
		header.add_child(Kit.label("일시정지", 17, Kit.GOLD, true))
	body.add_child(Rugged.HazardStripe.new())
	tabs = TabContainer.new()
	tabs.custom_minimum_size = Vector2(634, 340)
	tabs.add_theme_stylebox_override("panel", Style.surface(Color("#171d21"), 18, 8, true))
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(tabs)
	for tab: String in TABS:
		var pane := MarginContainer.new()
		pane.name = tab
		pane.add_theme_constant_override("margin_top", 14)
		tabs.add_child(pane)
		match tab:
			"그래픽": build_options(pane, GRAPHICS)
			"오디오": build_options(pane, AUDIO, true)
			"조작":
				var rows := build_options(pane, CONTROLS, true)
				var guide := Label.new()
				guide.text = KEY_GUIDE
				guide.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				guide.add_theme_font_size_override("font_size", 14)
				guide.modulate.a = 0.85
				rows.add_child(guide)
			"기타": build_misc(pane)
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 9)
	body.add_child(footer)
	feedback = Label.new()
	feedback.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	feedback.add_theme_font_size_override("font_size", 14)
	footer.add_child(feedback)
	var back := Button.new()
	back.text = "돌아가기"
	back.custom_minimum_size = Vector2(99, 38)
	back.pressed.connect(func() -> void: closed.emit())
	footer.add_child(back)
	apply = Button.new()
	apply.text = "저장하기"
	apply.custom_minimum_size = Vector2(96, 38)
	Style.primary(apply)
	apply.pressed.connect(save_values)
	footer.add_child(apply)
	tabs.tab_changed.connect(func(_tab: int) -> void: show_feedback(false))
	http = HTTPRequest.new()
	http.timeout = 8.0
	http.max_redirects = 0
	http.body_size_limit = 16384
	add_child(http)
	http.request_completed.connect(_on_health)


func build_options(pane: Control, fields: Array, use_sliders := false) -> VBoxContainer:
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 8)
	pane.add_child(rows)
	for field: Array in fields:
		var key: String = field[0]
		if use_sliders:
			add_slider(rows, field)
			continue
		var row := HBoxContainer.new()
		row.custom_minimum_size.y = 42
		rows.add_child(row)
		var label := Label.new()
		label.text = field[1]
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		var choice := OptionButton.new()
		choice.custom_minimum_size.x = 184
		choice.tooltip_text = field[1] + " 설정값"
		if key == LodSettings.OPTION[0]:
			choice.tooltip_text = "높을수록 멀리 있는 물체의 세부 형태를 더 오래 유지합니다."
		for option: String in field[2]:
			choice.add_item(option)
		choice.item_selected.connect(func(_index: int) -> void: refresh_dirty())
		row.add_child(choice)
		choices[key] = choice
	return rows


func add_slider(rows: VBoxContainer, field: Array) -> void:
	var key: String = field[0]
	var values: Array = field[2]
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = 60
	rows.add_child(row)
	var label := Kit.label(field[1], 18, Kit.INK, true)
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(label)
	var slider := HSlider.new()
	slider.max_value = values.size() - 1
	slider.step = 1
	slider.tick_count = values.size()
	slider.ticks_on_borders = true
	slider.custom_minimum_size = Vector2(246, 34)
	slider.size_flags_vertical = SIZE_SHRINK_CENTER
	slider.tooltip_text = field[1]
	row.add_child(slider)
	var value := Kit.label("", 19, Kit.GOLD, true)
	value.custom_minimum_size.x = 76
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value)
	choices[key] = slider
	slider_readouts[key] = value
	slider.value_changed.connect(func(index: float) -> void:
		value.text = values[int(index)]
		refresh_dirty()
	)


func choice_index(key: String) -> int:
	var choice: Control = choices[key]
	if choice is HSlider:
		return int(choice.value)
	return (choice as OptionButton).selected


func build_misc(pane: Control) -> void:
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 10)
	pane.add_child(rows)
	var lang := Label.new()
	lang.text = "언어: 한국어 (고정)"
	rows.add_child(lang)
	var ai_row := HBoxContainer.new()
	ai_row.add_theme_constant_override("separation", 9)
	rows.add_child(ai_row)
	var addr := Label.new()
	addr.text = "AI 피드백 · Gemini 3.5 Flash-Lite"
	addr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ai_row.add_child(addr)
	var test := Button.new()
	test.text = "연결 시험하기"
	test.custom_minimum_size = Vector2(130, 36)
	test.pressed.connect(test_feedback_connection)
	ai_row.add_child(test)
	ai_status = Label.new()
	ai_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ai_status.add_theme_font_size_override("font_size", 14)
	ai_status.text = "훈련 종료 시 자동으로 연결합니다. 연결할 수 없으면 오프라인 피드백을 표시합니다."
	rows.add_child(ai_status)


func test_feedback_connection() -> void:
	ai_status.text = "연결 확인 중…"
	http.cancel_request()
	var key := FeedbackClient.api_key()
	testing_gemini = not key.is_empty()
	var url := FeedbackClient.BRIDGE + "/health"
	var headers := PackedStringArray()
	if testing_gemini:
		url = FeedbackClient.model_url()
		headers = FeedbackClient.auth_headers(key)
	if http.request(url, headers) != OK:
		ai_status.text = "요청을 보내지 못했습니다. 오프라인 피드백을 사용합니다."


func _on_health(result: int, code: int, _headers: PackedStringArray, data: PackedByteArray) -> void:
	if testing_gemini:
		if result == HTTPRequest.RESULT_SUCCESS and code == 200:
			ai_status.text = "Gemini 연결됨"
		else:
			ai_status.text = "Gemini에 연결할 수 없습니다. API 키와 인터넷 연결을 확인해 주세요."
		return
	var parsed: Variant
	if result == HTTPRequest.RESULT_SUCCESS and code == 200:
		parsed = JSON.parse_string(data.get_string_from_utf8())
	var has_key: bool = parsed is Dictionary and parsed.get("has_key", false) == true
	ai_status.text = "로컬 피드백 브리지 연결됨" if has_key else "Gemini API 키가 없어 오프라인 피드백을 사용합니다."


func open_settings() -> void:
	config = ConfigFile.new()
	var result := config.load(CabViewSettings.PATH)
	saved.clear()
	for section: String in SECTIONS:
		read_section(section, SECTIONS[section])
	tabs.current_tab = 0
	apply.disabled = true
	show_feedback(false)
	if result not in [OK, ERR_FILE_NOT_FOUND]:
		feedback.text = "설정 파일을 읽지 못해 기본값을 표시합니다."
	show()
	tabs.get_tab_bar().grab_focus()


func read_section(section: String, fields: Array) -> void:
	for field: Array in fields:
		var key: String = field[0]
		var index := CabViewSettings.option(config, section, field)
		saved[key] = index
		var choice: Control = choices[key]
		if choice is HSlider:
			choice.set_value_no_signal(index)
			slider_readouts[key].text = field[2][index]
		else:
			(choice as OptionButton).select(index)


func show_feedback(stored: bool) -> void:
	var prefix := "저장했습니다. " if stored else ""
	match tabs.current_tab:
		0: feedback.text = prefix + "그림자·안티에일리어싱·LOD는 바로 적용됩니다."
		1: feedback.text = prefix + "음량은 바로 적용됩니다."
		_: feedback.text = prefix.strip_edges()


func refresh_dirty() -> void:
	apply.disabled = true
	for key: String in choices:
		if choice_index(key) != saved[key]:
			apply.disabled = false
			break
	show_feedback(false)


func save_values() -> void:
	for section: String in SECTIONS:
		for field: Array in SECTIONS[section]:
			config.set_value(section, field[0], choice_index(field[0]))
	if config.save(CabViewSettings.PATH) != OK:
		feedback.text = "설정값을 저장하지 못했습니다."
		return
	for key: String in choices:
		saved[key] = choice_index(key)
	apply.disabled = true
	apply_config(config, get_viewport(), get_tree().current_scene)
	graphics_saved.emit(config)
	show_feedback(true)


## 저장된 설정을 화면·오디오에 적용한다(로비·메인 시작 시에도 호출).
static func apply_config(cfg: ConfigFile, viewport: Viewport, scene: Node = null) -> void:
	if viewport:
		var aa: int = CabViewSettings.option(cfg, "graphics", GRAPHICS[1])
		viewport.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X, Viewport.MSAA_8X][aa]
		viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if aa == 1 else Viewport.SCREEN_SPACE_AA_DISABLED
		LodSettings.apply_viewport(viewport, LodSettings.level(cfg))
		var shadows: int = CabViewSettings.option(cfg, "graphics", GRAPHICS[0])
		RenderingServer.directional_shadow_atlas_set_size([1024, 1024, 2048, 3072][shadows], true)
		var texture_quality := CabViewSettings.option(cfg, "graphics", GRAPHICS[2])
		viewport.texture_mipmap_bias = [1.2, 0.6, 0.0][texture_quality]
		if scene:
			var fog := CabViewSettings.option(cfg, "graphics", GRAPHICS[3])
			for world: WorldEnvironment in scene.find_children("*", "WorldEnvironment", true, false):
				if world.environment:
					world.environment.fog_enabled = fog == 1
			for sun: DirectionalLight3D in scene.find_children("*", "DirectionalLight3D", true, false):
				sun.shadow_enabled = shadows > 0
			for governor in scene.get_tree().get_nodes_in_group(ReplayRecorder.GROUP_PERF):
				governor.apply_quality(LodSettings.level(cfg))
	CabViewSettings.mouse_sensitivity = CabViewSettings.MOUSE_SENSITIVITY[CabViewSettings.option(cfg, "controls", CONTROLS[0])]
	CabViewSettings.joystick_deadzone = CabViewSettings.JOYSTICK_DEADZONE[CabViewSettings.option(cfg, "controls", CONTROLS[1])]
	for index in AUDIO.size():
		var names := [&"Master", &"Effects", &"Alarm"]
		var bus := AudioServer.get_bus_index(names[index])
		if bus < 0:
			AudioServer.add_bus()
			bus = AudioServer.bus_count - 1
			AudioServer.set_bus_name(bus, names[index])
		var volume := CabViewSettings.option(cfg, "audio", AUDIO[index])
		AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(0.0001, volume / 4.0)))
		AudioServer.set_bus_mute(bus, volume == 0)


static func load_and_apply(viewport: Viewport, scene: Node = null) -> void:
	var cfg := ConfigFile.new()
	cfg.load(CabViewSettings.PATH)
	apply_config(cfg, viewport, scene)
