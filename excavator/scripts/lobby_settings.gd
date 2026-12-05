extends PanelContainer

signal closed
signal graphics_saved(config: ConfigFile)

const CabViewSettings = preload("res://excavator/scripts/cab_view_settings.gd")
const LodSettings = preload("res://excavator/scripts/lod_settings.gd")
const AUDIO_CREDITS := "res://excavator/assets/audio/credits.txt"
const PARTICLES := ["particles","파티클 효과",["끄기","낮음","중간","높음"],3]
const MINIATURE := ["miniature","미니어처 효과",["끄기","켜기"],1]
const FOG := ["fog","연무 효과",["끄기","켜기"],1]
const GRAPHICS := [
	["shadows","그림자 품질",["끄기","낮음","중간","높음"],3],
	["antialiasing","안티에일리어싱",["끄기","2× MSAA","4× MSAA","8× MSAA"],1],
	["textures","텍스처 품질",["낮음","중간","높음"],2],
	FOG,
	LodSettings.OPTION,
	PARTICLES,
	MINIATURE,
]
const TABS := ["그래픽","오디오","게임플레이","기타","강화학습"]

var choices: Dictionary = {}
var config := ConfigFile.new()
var saved: Dictionary = {}
var tabs: TabContainer
var apply: Button
var feedback: Label
var in_game := false


func _ready() -> void:
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation",14)
	add_child(body)
	var heading := Label.new()
	heading.text = "설정"
	heading.add_theme_font_size_override("font_size",32)
	body.add_child(heading)
	tabs = TabContainer.new()
	tabs.custom_minimum_size = Vector2(555,300)
	tabs.add_theme_stylebox_override("panel",StyleBoxEmpty.new())
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(tabs)
	for tab: String in TABS:
		var pane := MarginContainer.new()
		pane.name = tab
		pane.add_theme_constant_override("margin_top",14)
		tabs.add_child(pane)
		if tab=="그래픽":
			build_options(pane,GRAPHICS)
		elif tab=="오디오":
			var credits := RichTextLabel.new()
			credits.bbcode_enabled = true
			credits.text = "음량은 메인 로비의 설정에서 조절합니다.\n\n" + FileAccess.get_file_as_string(AUDIO_CREDITS)
			credits.meta_clicked.connect(func(link: Variant) -> void: OS.shell_open(str(link)))
			pane.add_child(credits)
		elif tab=="게임플레이":
			build_options(pane,CabViewSettings.OPTIONS)
		else:
			var empty := Label.new()
			empty.text = "등록된 설정이 없습니다."
			empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			empty.modulate.a = 0.76
			pane.add_child(empty)
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation",9)
	body.add_child(footer)
	feedback = Label.new()
	feedback.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	feedback.add_theme_font_size_override("font_size",14)
	footer.add_child(feedback)
	var back := Button.new()
	back.text = "돌아가기"
	back.custom_minimum_size = Vector2(99,38)
	back.pressed.connect(func() -> void: closed.emit())
	footer.add_child(back)
	apply = Button.new()
	apply.text = "저장"
	apply.custom_minimum_size = Vector2(84,38)
	apply.pressed.connect(save_values)
	footer.add_child(apply)
	tabs.tab_changed.connect(func(_tab: int) -> void: show_feedback(false))


func build_options(pane: Control, fields: Array) -> void:
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation",8)
	pane.add_child(rows)
	for field: Array in fields:
		var key: String = field[0]
		var row := HBoxContainer.new()
		row.custom_minimum_size.y = 39
		rows.add_child(row)
		var label := Label.new()
		label.text = field[1]
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		var choice := OptionButton.new()
		choice.custom_minimum_size.x = 184
		choice.tooltip_text = field[1]+" 설정값"
		if key == LodSettings.OPTION[0]:
			choice.tooltip_text = "높을수록 멀리 있는 물체의 세부 형태를 더 오래 유지합니다."
		for option: String in field[2]:
			choice.add_item(option)
		choice.item_selected.connect(func(_index: int) -> void: refresh_dirty())
		row.add_child(choice)
		choices[key] = choice


func open_settings() -> void:
	config = ConfigFile.new()
	var result := config.load(CabViewSettings.PATH)
	saved.clear()
	read_section("graphics",GRAPHICS)
	read_section(CabViewSettings.SECTION,CabViewSettings.OPTIONS)
	tabs.current_tab = 0
	apply.disabled = true
	show_feedback(false)
	if result not in [OK,ERR_FILE_NOT_FOUND]:
		feedback.text = "설정 파일을 읽지 못해 기본값을 표시합니다."
	show()
	tabs.get_tab_bar().grab_focus()


func read_section(section: String, fields: Array) -> void:
	for field: Array in fields:
		var key: String = field[0]
		var index := CabViewSettings.option(config,section,field)
		saved[key] = index
		choices[key].select(index)


func show_feedback(stored: bool) -> void:
	var prefix := "저장했습니다. " if stored else ""
	match tabs.current_tab:
		0:
			feedback.text = prefix+("미니어처 효과와 파티클은 현장에 즉시 적용됩니다." if in_game else "미니어처 효과와 파티클은 로비에 즉시 적용됩니다.")
			feedback.text += " LOD도 즉시 적용됩니다."
		2: feedback.text = prefix+("계속하기를 누르면 1인칭 시점에 적용됩니다." if in_game else "새 게임의 1인칭 시점에 적용됩니다.")
		_: feedback.text = prefix.strip_edges()


func refresh_dirty() -> void:
	apply.disabled = true
	for key: String in choices:
		if choices[key].selected!=saved[key]:
			apply.disabled = false
			break
	show_feedback(false)


func save_values() -> void:
	write_section("graphics",GRAPHICS)
	write_section(CabViewSettings.SECTION,CabViewSettings.OPTIONS)
	if config.save(CabViewSettings.PATH)!=OK:
		feedback.text = "설정값을 저장하지 못했습니다."
		return
	for key: String in choices:
		saved[key] = choices[key].selected
	apply.disabled = true
	graphics_saved.emit(config)
	show_feedback(true)


func write_section(section: String, fields: Array) -> void:
	for field: Array in fields:
		var key: String = field[0]
		config.set_value(section,key,choices[key].selected)
