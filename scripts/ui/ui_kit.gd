extends RefCounted
## 금속 장비 외장, 황색 액정, 상태별 경고등을 공유한다.
## 원본: Excavator-Simulation/site-prototype/scripts/ui_kit.gd

const Rugged = preload("res://scripts/ui/rugged_surface.gd")

const INK := Color("#f5eee0")
const SUB := Color("#bac2c4")
const GOLD := Rugged.AMBER
const OK := Color("#79dd9b")
const WARN := Color("#ffae3d")
const BAD := Color("#f46150")
const LCD := Color("#11171a")
const LCD_INK := Color("#ffd271")
const LCD_BEZEL := Color("#4d5558")
const SOLID := Color("#1b2125")
const SOLID_EDGE := Color("#858e92")

const PAINT := {
	"cream": Color("#55514a"),
	"silver": Color("#40494d"),
	"gun": Color("#323b40"),
	"black": Color("#292f34"),
}

static var _fonts: Dictionary = {}

const FONT_FILES := {
	"plex_bold": "res://assets/reuse/fonts/IBMPlexSansKR-Bold.ttf",
	"display": "res://assets/reuse/fonts/DoHyeon-Regular.ttf",
}


## 한국어 UI 글꼴. 시스템 맑은 고딕 → 동봉 IBM Plex Sans KR 순서로 대체한다.
static func ui_font(bold := false) -> Font:
	var key := "ui_bold" if bold else "ui"
	if _fonts.has(key):
		return _fonts[key]
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Malgun Gothic", "맑은 고딕", "Noto Sans CJK KR", "Arial"])
	font.font_weight = 700 if bold else 400
	var plex := bundled("plex_bold")
	if plex:
		font.fallbacks = [plex]
	_fonts[key] = font
	return font


## 큰 제목·등급 글자용 글꼴(도현). 없으면 굵은 UI 글꼴.
static func display_font() -> Font:
	var f := bundled("display")
	return f if f else ui_font(true)


static func bundled(id: String) -> Font:
	var path: String = FONT_FILES.get(id, "")
	if path == "" or not ResourceLoader.exists(path):
		return null
	return load(path) as Font


## 라벨 하나. 그림자 없는 인쇄 글자.
static func label(text: String, size_px: int, color: Color, bold := false) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", ui_font(bold))
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", color)
	return l


## 심각도(info|warn|critical) → 램프 색.
static func severity_color(severity: String) -> Color:
	match severity:
		"critical": return BAD
		"warn": return WARN
		_: return SUB


static func severity_text(severity: String) -> String:
	match severity:
		"critical": return "위험"
		"warn": return "주의"
		_: return "참고"


## HUD 기기의 절삭 강철 외장.
static func body(kind: String, pad_x: int, pad_y: int, _radius := 12) -> PanelContainer:
	var node := PanelContainer.new()
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.add_theme_stylebox_override("panel", Rugged.plate(PAINT[kind], pad_x + 4, pad_y + 4))
	return node


static func glass(pad_x: int, pad_y: int, radius := 10) -> PanelContainer:
	return body("gun", pad_x, pad_y, radius)


## 깊게 들어간 계기판 액정.
static func lcd_style(pad_x := 8, pad_y := 5) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = LCD
	style.border_color = LCD_BEZEL
	style.set_border_width_all(2)
	style.set_corner_radius_all(2)
	style.content_margin_left = pad_x
	style.content_margin_right = pad_x
	style.content_margin_top = pad_y
	style.content_margin_bottom = pad_y
	return style


static func lcd(pad_x := 8, pad_y := 5) -> PanelContainer:
	var node := PanelContainer.new()
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.add_theme_stylebox_override("panel", lcd_style(pad_x, pad_y))
	return node


## 불투명 단색 메시지창. 툴팁, 알림, 안내문에 쓴다.
static func message_style(accent := GOLD, pad_x := 16, pad_y := 12) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = SOLID
	style.border_color = accent.lerp(SOLID_EDGE, 0.45)
	style.set_border_width_all(2)
	style.set_corner_radius_all(2)
	style.content_margin_left = pad_x
	style.content_margin_right = pad_x
	style.content_margin_top = pad_y
	style.content_margin_bottom = pad_y
	style.shadow_color = Color(0, 0, 0, 0.4)
	style.shadow_size = 6
	style.shadow_offset = Vector2(0, 3)
	return style


static func message(accent := GOLD, pad_x := 16, pad_y := 12) -> PanelContainer:
	var node := PanelContainer.new()
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.add_theme_stylebox_override("panel", message_style(accent, pad_x, pad_y))
	return node


## 3D 느낌의 플라스틱 키. 아래쪽 두꺼운 테두리가 키의 옆면이다.
static func key_box(face: Color, side: Color, radius := 7) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = face
	style.border_color = side
	style.border_width_bottom = 4
	style.border_width_left = 1
	style.border_width_right = 1
	style.set_corner_radius_all(radius)
	style.content_margin_left = 4
	style.content_margin_right = 4
	style.content_margin_top = 4
	style.content_margin_bottom = 2
	return style


## 검은 플라스틱 키의 상태별 스타일: rest/hover 배열이 [꺼짐, 켜짐, 주의] 순서.
static func key_styles() -> Dictionary:
	var rest: Array[StyleBoxFlat] = []
	var hover: Array[StyleBoxFlat] = []
	var faces := [Color("#3a4042"), Color("#2c6a4d"), Color("#8a6218")]
	var sides := [Color("#14181a"), Color("#123826"), Color("#4a3208")]
	for i in 3:
		rest.append(key_box(faces[i], sides[i]))
		var lit := key_box((faces[i] as Color).lightened(0.2), (sides[i] as Color).lightened(0.35))
		lit.border_color = GOLD if i == 0 else (sides[i] as Color).lightened(0.35)
		lit.set_border_width_all(1)
		lit.border_width_bottom = 4
		hover.append(lit)
	return {"rest": rest, "hover": hover}


## 팝업 메뉴를 단색 메시지창 스타일로 바꾼다.
static func style_popup(popup: PopupMenu, font: Font, size_px := 16) -> void:
	popup.add_theme_font_override("font", font)
	popup.add_theme_font_size_override("font_size", size_px)
	popup.add_theme_color_override("font_color", INK)
	popup.add_theme_color_override("font_hover_color", Color.WHITE)
	var shell := message_style(GOLD, 8, 8)
	popup.add_theme_stylebox_override("panel", shell)
	var hover := StyleBoxFlat.new()
	hover.bg_color = Color("#34423a")
	hover.set_corner_radius_all(4)
	popup.add_theme_stylebox_override("hover", hover)
	popup.add_theme_constant_override("v_separation", 8)
