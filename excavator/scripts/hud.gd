extends CanvasLayer
## 구형 차량 주변기기 테마 HUD. 규칙은 ui_kit.gd 머리말을 따른다.
## 배치: 왼쪽 위 시계·수치 바 / 오른쪽 위 무전기+내비+전선 / 왼쪽 아래 원형 계기판 / 아래 가운데 조작 키.

signal action_requested(action: String)
signal bucket_requested(id: String)

const BucketAttachment = preload("res://excavator/scripts/bucket_attachment.gd")
const ControlIcons = preload("res://excavator/scripts/control_icons.gd")
const ShiftTelemetry = preload("res://excavator/scripts/shift_telemetry.gd")
const SiteMinimap = preload("res://excavator/scripts/site_minimap.gd")
const EquipmentPlan = preload("res://excavator/scripts/equipment_plan.gd")
const UiKit = preload("res://excavator/scripts/ui_kit.gd")
const W = preload("res://excavator/scripts/device_widgets.gd")
const LIGHT := UiKit.INK
const SUB := UiKit.SUB
const GOLD := UiKit.GOLD
const DARK := UiKit.LCD_DARK
const ICONS := [
	["W A S D","궤도 주행","W 전진 · S 후진\nA 왼쪽 회전 · D 오른쪽 회전","drive"],
	["Q E","상부 선회","Q 왼쪽 · E 오른쪽으로 조종석과 팔을 돌립니다.","slew"],
	["R F","붐 높이","R 올리기 · F 내리기\n차체에 붙은 첫 번째 팔을 들어 올리거나 내립니다.","boom"],
	["T G","암 뻗기","T 뻗기 · G 당기기\n두 번째 팔로 버킷을 멀리 보내거나 가까이 당깁니다.","stick"],
	["Y H","버킷 오므리기·열기","Y 오므리기 · H 열기\n입구가 아래를 향하면 담은 흙이 떨어집니다.","bucket"],
	["B","전면 블레이드","내린 상태로 전진하면 흙을 밀어 평탄화합니다.","blade","toggle_blade"],
	["V","차체 고정·선회 평탄화","차체를 고정합니다. 버킷을 흙에 대고 Q/E로 선회하면 날이 지나간 폭만 평탄화됩니다.","grade","toggle_grade"],
	["X","버킷 지지·등판 보조","호박색은 지지점 탐색 중입니다. 초록색이 되면 W로 차체를 경사 위로 끌어올립니다.","brace","toggle_brace"],
	["1 2 3","팔 자세 전환","1 굴착 자세 · 2 운반 자세\n3 배출 자세","presets"],
	["C","근접 카메라","버킷 근접 시점과 공사장 전체 시점을 전환합니다. 우클릭 드래그로 회전하고 휠로 확대합니다.","camera","close_camera"],
	["F1","조종석 시점","1인칭과 외부 시점을 전환합니다. 우클릭 드래그로 둘러보고, 조종석 제어부는 좌클릭 드래그로 조작합니다.","cab"],
	["⌫","현장 초기화","Backspace를 누르면 현장, 장비 상태와 이번 작업의 진행도가 초기화됩니다.","reset"],
	["ALT","조작 바 살펴보기","Alt를 누른 채 아이콘에 마우스를 올립니다. 토글 항목은 클릭으로도 전환할 수 있습니다.","inspect"]
]
## 경고 램프: [아이콘, 이름, 감시하는 부품...]. 부품이 없으면 연료 램프다.
const LAMPS := [
	["track","궤도","track_left","track_right"],
	["boom","붐","boom"],
	["stick","암","stick"],
	["bucket","버킷","bucket"],
	["fuel","연료"],
]
const ZOOM_STEPS := [1.0,1.7,2.6,3.8]

var font: SystemFont
var bold: SystemFont
var controls: PanelContainer
var bucket_menu: MenuButton
var debug: Label

# 기기와 위젯
var wires: W.Wires
var antenna: W.Antenna
var walkie_wrap: Control
var walkie_head: Control
var walkie_count: Label
var walkie_message: Label
var walkie_cells: W.CellBar
var walkie_slots: W.SlotBars
var message_time := 0.0
var map: SiteMinimap
var surface_status: Label
var zoom_index := 0
var equipment: EquipmentPlan
var clock_seg: W.SegDisplay
var meridiem: Label
var money_seg: W.SegDisplay
var tier_seg: W.SegDisplay
var tier_cells: W.CellBar
var status_icons: Dictionary = {}
var lamps: Array[W.Lamp] = []
var fuel_gauge: W.HalfGauge
var load_gauge: W.HalfGauge

# 툴팁에 쓰는 값
var mission_text := ""
var cash_value := 0
var tier_value := 1
var xp_value := 0
var clock_text := ""
var fuel_liters := 0.0
var fuel_percent := 100.0
var load_text := ""
var dial_text := ""
var part_lines: Array[String] = []
var part_levels: Array[int] = [0,0,0,0,0]
var last_position := Vector3.INF
var shake := 0.0

# 호버와 클릭
var cards: Dictionary = {}
var active_states: Dictionary = {}
var specs: Dictionary = {}
var targets: Dictionary = {}
var tips: Dictionary = {}
var clickable: Dictionary = {}
var key_looks: Dictionary = {}
var card_styles: Array[StyleBoxFlat] = []
var hover_styles: Array[StyleBoxFlat] = []
var inspecting := false
var cab_mode := false
var cab_controls_pinned := false
var orbit_controls_shown := true
var hovered := ""
var pressed_card := ""
var pointer := Vector2.INF
var tooltip: PanelContainer
var tooltip_heading: Label
var tooltip_body: Label
var tooltip_state: Label


func _ready() -> void:
	font = SystemFont.new()
	font.font_names = PackedStringArray(["Malgun Gothic","맑은 고딕","Noto Sans CJK KR","Arial"])
	bold = font.duplicate() as SystemFont
	bold.font_weight = 700
	var screen := Control.new()
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(screen)
	wires = W.Wires.new()
	screen.add_child(wires)
	make_readouts(screen)
	make_devices(screen)
	make_cluster(screen)
	make_key_bar(screen)
	debug = title("",13,SUB)
	screen.add_child(debug)
	debug.position = Vector2(24,126)
	debug.hide()
	make_tooltip(screen)
	wires.walkie = walkie_wrap
	get_window().focus_exited.connect(on_focus_lost)
	get_window().mouse_exited.connect(clear_pointer)
	get_viewport().size_changed.connect(clear_pointer)


# ---------- 왼쪽 위: 세그먼트 시계와 수치 바 ----------

func make_readouts(screen: Control) -> void:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation",10)
	row.position = Vector2(24,20)
	screen.add_child(row)

	var clock_box := UiKit.body("black",9,9,10)
	row.add_child(clock_box)
	var lcd := UiKit.lcd(8,5)
	clock_box.add_child(lcd)
	clock_box.add_child(W.Screws.new().configure(9,9,6))
	var stack := VBoxContainer.new()
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_theme_constant_override("separation",3)
	lcd.add_child(stack)
	var time_row := HBoxContainer.new()
	time_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	time_row.add_theme_constant_override("separation",6)
	stack.add_child(time_row)
	meridiem = title("AM",12,DARK,true,false)
	meridiem.size_flags_vertical = Control.SIZE_SHRINK_END
	time_row.add_child(meridiem)
	clock_seg = W.SegDisplay.new().configure("88:88",Vector2(15,28))
	time_row.add_child(clock_seg)
	var lights := HBoxContainer.new()
	lights.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lights.alignment = BoxContainer.ALIGNMENT_CENTER
	lights.add_theme_constant_override("separation",8)
	stack.add_child(lights)
	for kind: String in ["blade","grade","brace"]:
		var icon := center_icon(kind,DARK,18)
		icon.custom_minimum_size = Vector2(22,16)
		icon.modulate = Color(1,1,1,0.2)
		lights.add_child(icon)
		status_icons[kind] = icon
	register("CLOCK",clock_box,tip_clock)

	var values := UiKit.body("silver",10,9,10)
	values.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(values)
	values.add_child(W.Screws.new().configure(10,9,6))
	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override("separation",10)
	values.add_child(line)
	var money_lcd := UiKit.lcd(8,6)
	line.add_child(money_lcd)
	var money_row := HBoxContainer.new()
	money_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	money_row.add_theme_constant_override("separation",6)
	money_lcd.add_child(money_row)
	money_row.add_child(center_icon("cash",DARK,20))
	money_seg = W.SegDisplay.new().configure("888888888",Vector2(11,20))
	money_row.add_child(money_seg)
	var tier_lcd := UiKit.lcd(8,6)
	line.add_child(tier_lcd)
	var tier_row := HBoxContainer.new()
	tier_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tier_row.add_theme_constant_override("separation",6)
	tier_lcd.add_child(tier_row)
	tier_row.add_child(center_icon("tier",DARK,20))
	tier_seg = W.SegDisplay.new().configure("88",Vector2(11,20))
	tier_row.add_child(tier_seg)
	tier_cells = W.CellBar.new().configure(8,Vector2(6,16))
	tier_row.add_child(tier_cells)
	register("CASH",money_lcd,tip_cash)
	register("TIER",tier_lcd,tip_tier)


# ---------- 오른쪽 위: 무전기, 내비게이션, 전선 ----------

func make_devices(screen: Control) -> void:
	var cluster := HBoxContainer.new()
	cluster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cluster.add_theme_constant_override("separation",16)
	screen.add_child(cluster)
	cluster.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	cluster.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	cluster.offset_right = -26
	cluster.offset_left = -26
	cluster.offset_top = 20
	cluster.offset_bottom = 20

	# 무전기: 미션과 이벤트 알림
	var walkie_col := VBoxContainer.new()
	walkie_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	walkie_col.add_theme_constant_override("separation",-2)
	walkie_col.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	cluster.add_child(walkie_col)
	walkie_wrap = walkie_col
	antenna = W.Antenna.new()
	walkie_col.add_child(antenna)
	var walkie := UiKit.body("black",10,10,12)
	walkie_col.add_child(walkie)
	walkie.add_child(W.Screws.new().configure(10,10,6))
	var wstack := VBoxContainer.new()
	wstack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wstack.add_theme_constant_override("separation",8)
	walkie.add_child(wstack)
	var screen_lcd := UiKit.lcd(7,6)
	screen_lcd.custom_minimum_size = Vector2(104,92)
	wstack.add_child(screen_lcd)
	var lines := VBoxContainer.new()
	lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lines.add_theme_constant_override("separation",5)
	screen_lcd.add_child(lines)
	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_theme_constant_override("separation",4)
	lines.add_child(head)
	walkie_head = head
	head.add_child(center_icon("mission",DARK,18))
	head.add_child(title("토사 운반",14,DARK,true,false))
	walkie_message = title("",13,DARK,true,false)
	walkie_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	walkie_message.custom_minimum_size.x = 88
	walkie_message.visible = false
	lines.add_child(walkie_message)
	walkie_cells = W.CellBar.new().configure(10,Vector2(6,12))
	lines.add_child(walkie_cells)
	walkie_count = title("",13,DARK,true,false)
	lines.add_child(walkie_count)
	screen_lcd.add_child(W.LcdGlass.new())
	walkie_slots = W.SlotBars.new()
	wstack.add_child(walkie_slots)
	register("WALKIE",walkie,tip_walkie)

	# 내비게이션: 크림색 본체, 액정 지도, 아이콘 키
	var nav_col := VBoxContainer.new()
	nav_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nav_col.add_theme_constant_override("separation",-3)
	nav_col.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	cluster.add_child(nav_col)
	var eject_row := HBoxContainer.new()
	eject_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	eject_row.alignment = BoxContainer.ALIGNMENT_END
	nav_col.add_child(eject_row)
	var eject := make_key("EJECT",UiKit.key_box(Color("#d2392f"),Color("#7a1c16"),8),UiKit.key_box(Color("#ea5a4d"),Color("#8a241d"),8),Vector2(54,26))
	eject.add_child(center_icon("eject",Color("#fff0e8"),18))
	eject_row.add_child(eject)
	eject_row.add_child(spacer(26))
	var nav := UiKit.body("cream",11,11,14)
	nav_col.add_child(nav)
	nav.add_child(W.Screws.new().configure(11,11,7))
	var nstack := VBoxContainer.new()
	nstack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nstack.add_theme_constant_override("separation",8)
	nav.add_child(nstack)
	var upper := HBoxContainer.new()
	upper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	upper.add_theme_constant_override("separation",8)
	nstack.add_child(upper)
	var left_keys := VBoxContainer.new()
	left_keys.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_keys.alignment = BoxContainer.ALIGNMENT_CENTER
	left_keys.add_theme_constant_override("separation",10)
	upper.add_child(left_keys)
	for pair: Array in [["ZOOM_IN","+"],["ZOOM_OUT","−"]]:
		var round_key := make_key(pair[0],plastic_key(false),plastic_key(true),Vector2(30,30))
		var sign_label := title(pair[1],20,DARK,true,false)
		sign_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		round_key.add_child(sign_label)
		left_keys.add_child(round_key)
	var frame := PanelContainer.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bezel := StyleBoxFlat.new()
	bezel.bg_color = UiKit.LCD_BEZEL
	bezel.set_corner_radius_all(8)
	bezel.set_content_margin_all(6)
	frame.add_theme_stylebox_override("panel",bezel)
	upper.add_child(frame)
	var view := VBoxContainer.new()
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	view.add_theme_constant_override("separation",3)
	frame.add_child(view)
	var glass_box := Control.new()
	glass_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glass_box.custom_minimum_size = Vector2(206,152)
	glass_box.clip_contents = true
	view.add_child(glass_box)
	map = SiteMinimap.new()
	map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map.map_font = bold
	glass_box.add_child(map)
	map.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var glass := W.LcdGlass.new()
	glass_box.add_child(glass)
	glass.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var ground := UiKit.lcd(6,2)
	view.add_child(ground)
	surface_status = title("",13,DARK,true,false)
	surface_status.clip_text = true
	ground.add_child(surface_status)
	register("MAP",frame,tip_map)
	upper.add_child(W.Grille.new())
	var bottom_keys := HBoxContainer.new()
	bottom_keys.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_keys.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom_keys.add_theme_constant_override("separation",14)
	nstack.add_child(bottom_keys)
	for pair: Array in [["NAV_HERE","locate"],["NAV_ALL","overview"],["NAV_MISSION","mission"]]:
		var nav_key := make_key(pair[0],plastic_key(false),plastic_key(true),Vector2(62,32))
		nav_key.add_child(center_icon(pair[1],DARK,22))
		bottom_keys.add_child(nav_key)
	wires.nav = nav


func spacer(width: float) -> Control:
	var gap := Control.new()
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gap.custom_minimum_size.x = width
	return gap


func plastic_key(lit: bool) -> StyleBoxFlat:
	var key := UiKit.key_box(Color("#e9e2cc") if lit else Color("#cdc5aa"),Color("#7d7659"),9)
	if lit:
		key.border_color = Color("#9a9170")
	return key


func center_icon(kind: String, tint: Color, px: int) -> TextureRect:
	var icon := TextureRect.new()
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(px,px)
	icon.texture = ControlIcons.symbol(kind,tint)
	return icon


## 클릭 가능한 키. Alt 점검 모드에서만 마우스를 받는다.
func make_key(key_id: String, rest: StyleBoxFlat, hover: StyleBoxFlat, min_size: Vector2) -> PanelContainer:
	var key := PanelContainer.new()
	key.mouse_filter = Control.MOUSE_FILTER_IGNORE
	key.custom_minimum_size = min_size
	key.add_theme_stylebox_override("panel",rest)
	key.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	key.gui_input.connect(on_card_input.bind(key_id))
	key_looks[key_id] = [rest,hover]
	clickable[key_id] = key
	register(key_id,key,tip_button.bind(key_id))
	return key


# ---------- 왼쪽 아래: 원형 계기판, 경고등, 반원 게이지 ----------

func make_cluster(screen: Control) -> void:
	var root := Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.custom_minimum_size = Vector2(316,284)
	screen.add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	root.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.offset_left = 16
	root.offset_right = 332
	root.offset_top = -296
	root.offset_bottom = -12
	var dial := W.Dial.new()
	dial.position = Vector2(38,36)
	dial.size = Vector2(240,240)
	root.add_child(dial)
	equipment = EquipmentPlan.new()
	equipment.mouse_filter = Control.MOUSE_FILTER_IGNORE
	equipment.size = Vector2(150,150)
	equipment.position = dial.position+Vector2(45,40)
	root.add_child(equipment)
	register("DIAL",dial,tip_dial)
	var center := dial.position+dial.size*0.5
	for i in LAMPS.size():
		var spec: Array = LAMPS[i]
		var lamp := W.Lamp.new().configure(spec[0])
		var angle := deg_to_rad(-64.0+32.0*i)
		lamp.position = center+Vector2(sin(angle),-cos(angle))*148.0-Vector2(18,18)
		root.add_child(lamp)
		lamps.append(lamp)
		register("LAMP%d" % i,lamp,tip_lamp.bind(i))
	fuel_gauge = W.HalfGauge.new().configure("fuel",0.15)
	fuel_gauge.size = Vector2(116,68)
	fuel_gauge.position = Vector2(0,216)
	root.add_child(fuel_gauge)
	load_gauge = W.HalfGauge.new().configure("bucket",0.0)
	load_gauge.size = Vector2(116,68)
	load_gauge.position = Vector2(200,216)
	root.add_child(load_gauge)
	register("FUEL",fuel_gauge,tip_fuel)
	register("LOAD",load_gauge,tip_load)


# ---------- 아래 가운데: 조작 키와 소모품 슬롯 ----------

func make_key_bar(screen: Control) -> void:
	controls = UiKit.body("gun",10,9,12)
	screen.add_child(controls)
	controls.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	controls.grow_vertical = Control.GROW_DIRECTION_BEGIN
	controls.offset_left = 352
	controls.offset_right = 352
	controls.offset_top = -20
	controls.offset_bottom = -20
	controls.add_child(W.Screws.new().configure(10,9,6))
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation",4)
	controls.add_child(row)
	var kit := UiKit.key_styles()
	for i in 3:
		card_styles.append(kit.rest[i])
		hover_styles.append(kit.hover[i])
	make_bucket_slot(row)
	for spec: Array in ICONS:
		var key_name: String = spec[0]
		if key_name in ["B","C","ALT"]:
			row.add_child(divider())
		var card := PanelContainer.new()
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.custom_minimum_size = Vector2(56,66)
		card.add_theme_stylebox_override("panel",card_styles[0])
		row.add_child(card)
		cards[key_name] = card
		specs[key_name] = spec
		clickable[key_name] = card
		targets[key_name] = card
		if spec.size()>4:
			card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		card.gui_input.connect(on_card_input.bind(key_name))
		var stack := VBoxContainer.new()
		stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stack.add_theme_constant_override("separation",0)
		card.add_child(stack)
		var icon := TextureRect.new()
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.custom_minimum_size = Vector2(48,34)
		icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		icon.texture = ControlIcons.texture(spec[3])
		stack.add_child(icon)
		var key := title(key_name,12,LIGHT,true)
		key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		stack.add_child(key)
	row.add_child(divider())
	for n in 2:
		var slot := PanelContainer.new()
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.custom_minimum_size = Vector2(56,66)
		var well := StyleBoxFlat.new()
		well.bg_color = Color("#1b2022")
		well.border_color = Color("#3e4548")
		well.set_border_width_all(2)
		well.set_corner_radius_all(7)
		slot.add_theme_stylebox_override("panel",well)
		row.add_child(slot)
		register("SLOT%d" % n,slot,tip_slot)


func make_bucket_slot(row: HBoxContainer) -> void:
	bucket_menu = MenuButton.new()
	bucket_menu.focus_mode = Control.FOCUS_ALL
	bucket_menu.custom_minimum_size = Vector2(96,66)
	bucket_menu.icon = ControlIcons.symbol("bucket",GOLD)
	bucket_menu.expand_icon = true
	bucket_menu.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bucket_menu.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	bucket_menu.add_theme_constant_override("icon_max_width",24)
	bucket_menu.add_theme_constant_override("h_separation",0)
	bucket_menu.add_theme_font_override("font",bold)
	bucket_menu.add_theme_font_size_override("font_size",13)
	var kit := UiKit.key_styles()
	bucket_menu.add_theme_stylebox_override("normal",kit.rest[0])
	bucket_menu.add_theme_stylebox_override("hover",kit.hover[0])
	bucket_menu.add_theme_stylebox_override("pressed",kit.hover[1])
	var focus := UiKit.key_box(Color.TRANSPARENT,GOLD)
	focus.draw_center = false
	focus.set_border_width_all(2)
	bucket_menu.add_theme_stylebox_override("focus",focus)
	for color_name: String in ["font_color","font_hover_color","font_pressed_color","font_focus_color"]:
		bucket_menu.add_theme_color_override(color_name,LIGHT)
	row.add_child(bucket_menu)
	row.add_child(divider())
	var choices := bucket_menu.get_popup()
	UiKit.style_popup(choices,font,16)
	for id: String in BucketAttachment.SPECS:
		var spec: Dictionary = BucketAttachment.SPECS[id]
		choices.add_radio_check_item("%s · %d L" % [spec.label,spec.liters])
		choices.set_item_metadata(choices.item_count-1,id)
	choices.index_pressed.connect(func(index: int) -> void: bucket_requested.emit(choices.get_item_metadata(index)))
	register("BUCKET_SLOT",bucket_menu,tip_bucket_slot)
	show_bucket(BucketAttachment.STANDARD,"")


func divider() -> Control:
	var line := ColorRect.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.color = Color(0,0,0,0.45)
	line.custom_minimum_size = Vector2(2,54)
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return line


func make_tooltip(screen: Control) -> void:
	tooltip = UiKit.message(GOLD,14,10)
	screen.add_child(tooltip)
	tooltip.custom_minimum_size.x = 320
	tooltip.hide()
	var details := VBoxContainer.new()
	details.mouse_filter = Control.MOUSE_FILTER_IGNORE
	details.add_theme_constant_override("separation",4)
	tooltip.add_child(details)
	tooltip_heading = title("",17,GOLD,true)
	tooltip_body = title("",15,LIGHT)
	tooltip_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tooltip_state = title("",13,SUB)
	tooltip_state.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details.add_child(tooltip_heading)
	details.add_child(tooltip_body)
	details.add_child(tooltip_state)


func register(key_id: String, node: Control, tip: Callable) -> void:
	targets[key_id] = node
	tips[key_id] = tip


# ---------- 툴팁 내용: 화면에서 줄인 숫자와 설명 ----------

func tip_clock() -> Array:
	return ["현장 시계",clock_text,"아이콘이 켜지면 블레이드·평탄화·버킷 지지 모드가 작동 중입니다."]


func tip_cash() -> Array:
	return ["수입","₩ %s" % group_digits(cash_value),"작업을 마치면 보상이 들어옵니다."]


func tip_tier() -> Array:
	var next := ShiftTelemetry.XP_PER_TIER-xp_value%ShiftTelemetry.XP_PER_TIER
	return ["숙련도 T%d" % tier_value,"%d XP" % xp_value,"칸이 가득 차면 다음 단계입니다. 앞으로 %d XP." % next]


func tip_walkie() -> Array:
	return ["무전기 · 미션","토사를 적치장으로 운반\n%s" % mission_text,"완료 시 ₩ %s" % group_digits(ShiftTelemetry.REWARD_WON)]


func tip_map() -> Array:
	return ["내비게이션","▲ 내 장비   주황 굴착 구역   청록 적치 구역","지반: %s\n+ − 로 확대하고 현위치·전체 키로 시점을 바꿉니다." % surface_status.text]


func tip_dial() -> Array:
	return ["장비 상태도",dial_text,"위쪽 램프가 꺼져 있으면 해당 부품이 정상입니다."]


func tip_lamp(index: int) -> Array:
	var spec: Array = LAMPS[index]
	var level: int = part_levels[index]
	var body := part_lines[index] if index<part_lines.size() else ""
	return ["%s 경고등" % spec[1],body,["꺼짐 · 정상","주의 · 점검이 필요합니다","고장 · 성능이 크게 떨어집니다"][level]]


func tip_fuel() -> Array:
	return ["연료","%.1f L · %d%%" % [fuel_liters,roundi(fuel_percent)],"바늘이 빨간 구간에 닿으면 곧 멈춥니다. 25% 이하 주의, 10% 이하 위험입니다."]


func tip_load() -> Array:
	return ["버킷 적재",load_text,"바늘이 끝까지 가면 버킷이 가득 찬 것입니다."]


func tip_slot() -> Array:
	return ["소모품 슬롯","비어 있음","소모품을 얻으면 여기에 놓고 사용합니다."]


func tip_bucket_slot() -> Array:
	return ["버킷 교체 (F2)",bucket_menu.text.replace("\n"," "),"눌러서 버킷을 고릅니다."]


func tip_button(key_id: String) -> Array:
	match key_id:
		"EJECT":
			return ["탈출 · 리스폰","클릭하면 현장과 장비를 처음 상태로 되돌립니다.","Backspace와 같습니다."]
		"ZOOM_IN":
			return ["지도 확대","한 단계 확대합니다. 내 장비가 가운데에 옵니다.",""]
		"ZOOM_OUT":
			return ["지도 축소","한 단계 축소합니다.",""]
		"NAV_HERE":
			return ["현위치","내 장비를 중심으로 지도를 확대합니다.",""]
		"NAV_ALL":
			return ["전체","현장 전체가 보이도록 지도를 되돌립니다.",""]
		"NAV_MISSION":
			return ["미션","무전기 화면을 켜거나 끕니다.","켜짐" if walkie_wrap.visible else "꺼짐"]
	return ["","",""]


# ---------- 입력, 호버 ----------

func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		pointer = event.position


func clear_pointer() -> void:
	pointer = Vector2.INF


func on_focus_lost() -> void:
	clear_pointer()
	set_inspecting(false)


func _process(delta: float) -> void:
	set_inspecting(get_window().has_focus() and Input.is_key_pressed(KEY_ALT))
	var key := ""
	if get_window().has_focus():
		var location := controls.get_global_mouse_position() if pointer==Vector2.INF else pointer
		for item: String in targets:
			var node: Control = targets[item]
			if not node.is_visible_in_tree():
				continue
			if clickable.has(item) and not inspecting:
				continue
			if node.get_global_rect().has_point(location):
				key = item
				break
	change_hover(key)
	if message_time>0.0:
		message_time -= delta
		if message_time<=0.0:
			walkie_message.visible = false
			walkie_head.visible = true
	if tooltip.visible and targets.has(hovered):
		place_tooltip(targets[hovered].get_global_rect())


func place_tooltip(rect: Rect2) -> void:
	var area := tooltip.get_parent_area_size()
	var x := clampf(rect.get_center().x-tooltip.size.x*0.5,12.0,maxf(12.0,area.x-tooltip.size.x-12.0))
	var y := rect.position.y-tooltip.size.y-12.0
	if y<12.0:
		y = minf(rect.end.y+12.0,maxf(12.0,area.y-tooltip.size.y-12.0))
	tooltip.position = Vector2(x,y)


func set_cab_mode(enabled: bool) -> void:
	cab_mode = enabled
	refresh_control_visibility()


func toggle_control_bar() -> void:
	if cab_mode:
		cab_controls_pinned = not cab_controls_pinned
	else:
		orbit_controls_shown = not orbit_controls_shown
	refresh_control_visibility()


func refresh_control_visibility() -> void:
	controls.visible = inspecting or cab_controls_pinned if cab_mode else orbit_controls_shown


func set_inspecting(value: bool) -> void:
	if inspecting==value:
		return
	inspecting = value
	refresh_control_visibility()
	for node: Control in clickable.values():
		node.mouse_filter = Control.MOUSE_FILTER_STOP if value else Control.MOUSE_FILTER_IGNORE
	set_card("ALT",int(value))
	if not value:
		pressed_card = ""
		change_hover("")


func change_hover(key: String) -> void:
	if key==hovered:
		return
	var previous := hovered
	hovered = key
	if not previous.is_empty():
		paint_target(previous)
	if key.is_empty():
		tooltip.hide()
		return
	paint_target(key)
	refresh_tooltip()
	tooltip.show()


func refresh_tooltip() -> void:
	if specs.has(hovered):
		var spec: Array = specs[hovered]
		tooltip_heading.text = spec[1]
		tooltip_body.text = spec[2]
		tooltip_state.visible = spec.size()>4
		if tooltip_state.visible:
			var value: int = active_states.get(hovered,0)
			var status := ["꺼짐","켜짐","지지점 탐색 중"][value] as String
			tooltip_state.text = "%s  ·  클릭하여 전환" % status
	else:
		var info: Array = (tips[hovered] as Callable).call()
		tooltip_heading.text = info[0]
		tooltip_body.text = info[1]
		tooltip_state.text = info[2]
		tooltip_state.visible = not (info[2] as String).is_empty()
	tooltip.reset_size()


func on_card_input(event: InputEvent, key: String) -> void:
	if not inspecting or not Input.is_key_pressed(KEY_ALT):
		return
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		if event.pressed:
			pressed_card = key
		else:
			var node: Control = targets[key]
			if pressed_card==key and Rect2(Vector2.ZERO,node.size).has_point(event.position):
				activate(key)
			pressed_card = ""


func activate(key: String) -> void:
	if specs.has(key):
		if specs[key].size()>4:
			action_requested.emit(specs[key][4])
		return
	match key:
		"EJECT":
			action_requested.emit("reset")
		"ZOOM_IN":
			set_zoom_index(zoom_index+1)
		"ZOOM_OUT":
			set_zoom_index(zoom_index-1)
		"NAV_HERE":
			set_zoom_index(2)
		"NAV_ALL":
			set_zoom_index(0)
		"NAV_MISSION":
			walkie_wrap.visible = not walkie_wrap.visible
	if hovered==key:
		refresh_tooltip()


func set_zoom_index(index: int) -> void:
	zoom_index = clampi(index,0,ZOOM_STEPS.size()-1)
	map.set_zoom(ZOOM_STEPS[zoom_index])


# ---------- 스타일 도우미 ----------

func title(value: String, size_px: int, color: Color, strong := false, shadow := true) -> Label:
	var node := Label.new()
	node.text = value
	node.add_theme_font_size_override("font_size",size_px)
	node.add_theme_font_override("font",bold if strong else font)
	node.add_theme_color_override("font_color",color)
	if shadow:
		node.add_theme_color_override("font_shadow_color",Color(0.02,0.03,0.02,0.9))
		node.add_theme_constant_override("shadow_offset_x",0)
		node.add_theme_constant_override("shadow_offset_y",1)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return node


func paint_target(key: String) -> void:
	if cards.has(key):
		paint_card(key)
	elif key_looks.has(key):
		var looks: Array = key_looks[key]
		(targets[key] as PanelContainer).add_theme_stylebox_override("panel",looks[1] if hovered==key else looks[0])


func open_bucket_menu() -> void:
	if not bucket_menu.get_popup().visible:
		bucket_menu.show_popup()


func show_bucket(id: String, message: String) -> void:
	bucket_menu.text = "%s ▾" % BucketAttachment.SPECS[id].label
	var choices := bucket_menu.get_popup()
	for index in choices.item_count:
		choices.set_item_checked(index,choices.get_item_metadata(index)==id)
	if not message.is_empty():
		walkie_message.text = message
		walkie_message.visible = true
		walkie_head.visible = false
		message_time = 5.0


func show_surface(soil_label: String) -> void:
	set_text(surface_status,soil_label)


# ---------- 게임 상태 반영 ----------

func update_view(fill: float, capacity: float, deposited: float, target: float, done: bool) -> void:
	var liters := roundi(target*1000) if done else floori(deposited*1000)
	mission_text = "완료 · %d L" % liters if done else "%d / %d L" % [liters,roundi(target*1000)]
	var fraction := 1.0 if done else clampf(deposited/target,0.0,1.0)
	set_text(walkie_count,"완료" if done else "%d%%" % roundi(100.0*fraction))
	walkie_cells.set_fraction(fraction)
	walkie_slots.set_lit(3 if done else int(floor(fraction*3.0+0.0001)))
	load_text = "%d / %d L" % [roundi(fill*1000),roundi(capacity*1000)]
	load_gauge.set_value(fill/maxf(capacity,0.0001))
	if debug.visible:
		debug.text = "%d FPS" % Engine.get_frames_per_second()


func update_status(shift: ShiftTelemetry, position: Vector3, chassis_yaw: float, slew: float, angles: Vector3, blade: bool) -> void:
	cash_value = shift.cash
	money_seg.set_text(str(shift.cash))
	xp_value = shift.xp
	@warning_ignore("integer_division")
	tier_value = 1+shift.xp/ShiftTelemetry.XP_PER_TIER
	tier_seg.set_text(str(tier_value))
	tier_cells.set_fraction(float(shift.xp%ShiftTelemetry.XP_PER_TIER)/ShiftTelemetry.XP_PER_TIER)
	var minute := posmod(ShiftTelemetry.START_MINUTE+floori(shift.elapsed/ShiftTelemetry.SECONDS_PER_MINUTE),1440)
	@warning_ignore("integer_division")
	var hour := minute/60
	var shown_hour := 12 if hour%12==0 else hour%12
	clock_seg.set_text("%02d:%02d" % [shown_hour,minute%60])
	set_text(meridiem,"AM" if hour<12 else "PM")
	clock_text = "%s %02d:%02d" % ["오전" if hour<12 else "오후",shown_hour,minute%60]
	var degrees := roundi(rad_to_deg(wrapf(slew,-PI,PI)))
	var direction := "좌 " if degrees>0 else ("우 " if degrees<0 else "")
	map.update_pose(position,chassis_yaw)
	equipment.update_pose(slew,angles,blade,shift.condition)
	var worst := 0
	part_lines.clear()
	var levels: Array[int] = []
	for spec: Array in LAMPS:
		var level := 0
		var line := ""
		if spec.size()==2:
			var percent := 100.0*shift.fuel/ShiftTelemetry.FUEL_CAPACITY
			level = 2 if percent<=10.0 else (1 if percent<=25.0 else 0)
			line = "%.1f L · %d%%" % [shift.fuel,roundi(percent)]
		else:
			var readings: Array[String] = []
			for part_id: String in spec.slice(2):
				var health: int = shift.condition[part_id]
				level = maxi(level,ShiftTelemetry.severity(health))
				readings.append("%d%%" % health)
			line = "상태 "+" / ".join(readings)
		levels.append(level)
		part_lines.append(line)
		worst = maxi(worst,level)
	part_levels = levels
	for i in lamps.size():
		lamps[i].set_level(levels[i])
	var verdict := "모든 부품 정상" if worst==0 else ("점검이 필요한 부품이 있습니다" if worst==1 else "고장 난 부품이 있습니다")
	dial_text = "상부 %s%d°  ·  %s" % [direction,absi(degrees),verdict]
	fuel_liters = shift.fuel
	fuel_percent = 100.0*shift.fuel/ShiftTelemetry.FUEL_CAPACITY
	fuel_gauge.set_value(shift.fuel/ShiftTelemetry.FUEL_CAPACITY)
	if last_position.is_finite():
		var speed := position.distance_to(last_position)*60.0
		shake = lerpf(shake,clampf(speed/2.5,0.0,1.0),0.12)
	last_position = position
	wires.shake = shake
	antenna.sway = shake


func set_text(label: Label, value: String) -> void:
	if label.text!=value:
		label.text = value


func group_digits(value: int) -> String:
	var digits := str(value)
	var amount := ""
	for i in digits.length():
		if i>0 and (digits.length()-i)%3==0:
			amount += ","
		amount += digits[i]
	return amount


func update_controls(blade: bool, grade: bool, brace: bool, planted: bool, close: bool) -> void:
	set_card("B",int(blade))
	set_card("V",int(grade))
	set_card("X",0 if not brace else (1 if planted else 2))
	set_card("C",int(close))
	status_icons["blade"].modulate = Color(1,1,1,1.0 if blade else 0.2)
	status_icons["grade"].modulate = Color(1,1,1,1.0 if grade else 0.2)
	status_icons["brace"].modulate = Color(1,1,1,1.0 if brace else 0.2)


func set_card(key: String, value: int) -> void:
	if active_states.get(key,-1)==value:
		return
	active_states[key] = value
	paint_card(key)
	if hovered==key:
		refresh_tooltip()


func paint_card(key: String) -> void:
	var card: PanelContainer = cards[key]
	var value: int = active_states.get(key,0)
	card.add_theme_stylebox_override("panel",(hover_styles if hovered==key else card_styles)[value])
