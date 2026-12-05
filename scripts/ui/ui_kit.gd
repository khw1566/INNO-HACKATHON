extends RefCounted
## 원본: Excavator-Simulation/site-prototype/scripts/ui_kit.gd
## 게임 안 UI의 테마 규칙.
## 테마: 구형 자동차 계기판, 내비게이션, 무전기 같은 주변기기를 흉내 낸 "싸구려 보급형 세트".
## - 몸체는 플라스틱에 금속 느낌 페인트를 입힌 질감(body). 상위 기종은 이 팔레트와 PAINT만 바꿔 고급화한다.
## - 숫자는 7세그먼트·게이지·램프로 추상화하고 자세한 값은 툴팁으로 알린다.
## - 모든 기기는 같은 규칙을 쓴다: 몸체 2px 검은 테두리, 모서리 둥근 플라스틱, 구석 나사, 액정은 연두색 면 + 어두운 글자.

# 인쇄 글자 (어두운 플라스틱 위)
const INK := Color("#f1ecd9")
const SUB := Color("#bfbba8")
# 램프 색
const GOLD := Color("#f2b84b")
const OK := Color("#6fd08c")
const WARN := Color("#f2a93b")
const BAD := Color("#e8553f")
# 액정
const LCD := Color("#a9c09a")
const LCD_DARK := Color("#1c2a1a")
const LCD_BEZEL := Color("#1f2324")
# 단색 메시지창(툴팁 등)
const SOLID := Color("#1d2321")
const SOLID_EDGE := Color("#aab0a8")

## 페인트 종류별 [위쪽 색, 아래쪽 색]
const PAINT := {
	"cream": [Color("#e4dcc4"), Color("#b3aa8e")],
	"silver": [Color("#cdd2cc"), Color("#7b837e")],
	"gun": [Color("#5d6466"), Color("#2c3234")],
	"black": [Color("#41474a"), Color("#16191a")],
}

const PAINT_SHADER := """
shader_type canvas_item;
uniform vec4 top : source_color = vec4(0.8, 0.8, 0.8, 1.0);
uniform vec4 bottom : source_color = vec4(0.4, 0.4, 0.4, 1.0);
uniform vec4 edge : source_color = vec4(0.07, 0.08, 0.08, 1.0);
uniform float height = 100.0;
varying vec2 local;

void vertex() {
	local = VERTEX;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	float t = clamp(local.y / max(height, 1.0), 0.0, 1.0);
	vec3 base = mix(top.rgb, bottom.rgb, t);
	// 금속 도료의 띠 반사
	base += smoothstep(0.30, 0.0, abs(t - 0.2)) * 0.10;
	// 위쪽 모서리 하이라이트와 아래쪽 그늘
	base += smoothstep(4.0, 0.0, local.y) * 0.16;
	base *= 1.0 - smoothstep(height - 7.0, height, local.y) * 0.22;
	// 금속 입자
	float f = hash(floor(local * 0.8));
	base += (f - 0.5) * 0.045;
	base += step(0.988, f) * 0.14;
	float rim = 1.0 - COLOR.r;
	base = mix(base, edge.rgb, rim);
	COLOR = vec4(base, COLOR.a);
}
"""

static var _shader: Shader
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


static func paint_shader() -> Shader:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = PAINT_SHADER
	return _shader


static func paint_style(pad_x: int, pad_y: int, radius: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color.WHITE
	style.border_color = Color.BLACK
	style.set_border_width_all(2)
	style.set_corner_radius_all(radius)
	style.content_margin_left = pad_x
	style.content_margin_right = pad_x
	style.content_margin_top = pad_y
	style.content_margin_bottom = pad_y
	return style


## 플라스틱 몸체. kind는 PAINT의 키. 자식은 이 재질을 물려받지 않는다.
static func body(kind: String, pad_x: int, pad_y: int, radius := 12) -> PanelContainer:
	var node := PanelContainer.new()
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = paint_shader()
	var colors: Array = PAINT[kind]
	mat.set_shader_parameter("top", colors[0])
	mat.set_shader_parameter("bottom", colors[1])
	node.material = mat
	node.add_theme_stylebox_override("panel", paint_style(pad_x, pad_y, radius))
	node.resized.connect(func() -> void: mat.set_shader_parameter("height", maxf(node.size.y, 1.0)))
	return node


## 다른 UI(경주 오버레이 등)가 쓰는 짧은 이름.
static func glass(pad_x: int, pad_y: int, radius := 10) -> PanelContainer:
	return body("gun", pad_x, pad_y, radius)


## 액정 면. 어두운 베젤 안에 연두색 화면.
static func lcd_style(pad_x := 8, pad_y := 5) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = LCD
	style.border_color = LCD_BEZEL
	style.set_border_width_all(3)
	style.set_corner_radius_all(4)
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
	style.border_color = SOLID_EDGE
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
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
