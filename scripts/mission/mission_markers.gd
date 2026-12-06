extends Node3D
## 메인필드 운반 주문의 월드 표시. 집을 화물(노랑 ▼·빛기둥)과 내려놓을 곳(청록 ▼·바닥 패드)을 보여 준다.
## shift.gd가 매 물리 틱 show_targets()로 대상을 넘긴다. 물리·충돌과 무관한 시각 노드만 만든다.

const UiKit := preload("res://scripts/ui/ui_kit.gd")
const CARGO_COLOR := Color("#ffd23f")
const DEST_COLOR := Color("#4fe3d2")
const CARGO_LABEL_Y := 3.9  # 화물 바닥 기준
const DEST_LABEL_Y := 2.8
const BEAM_HEIGHT := 2.0
const BOB_M := 0.12
const BOB_HZ := 1.2

var _cargo_label: Label3D
var _cargo_beam: MeshInstance3D
var _dest_label: Label3D
var _dest_beam: MeshInstance3D
var _dest_pad: MeshInstance3D
var _cargo: Node3D
var _dest := Vector3.INF
var _time := 0.0


func _ready() -> void:
	_cargo_label = _label("▼ 운반 대상", CARGO_COLOR)
	_cargo_beam = _beam(CARGO_COLOR)
	_dest_label = _label("▼ 여기에 내려놓기", DEST_COLOR)
	_dest_beam = _beam(DEST_COLOR)
	_dest_pad = MeshInstance3D.new()
	var pad := BoxMesh.new()
	pad.size = Vector3(1.4, 0.02, 1.4)
	_dest_pad.mesh = pad
	_dest_pad.material_override = _material(DEST_COLOR, 0.35)
	_dest_pad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_dest_pad)
	show_targets(null, null)


## cargo: 집을 화물(없으면 null). dest: 내려놓을 위치 Vector3(없으면 null).
func show_targets(cargo: Node3D, dest: Variant) -> void:
	_cargo = cargo if is_instance_valid(cargo) else null
	_dest = dest if dest is Vector3 else Vector3.INF
	if not is_node_ready():
		return
	var has_cargo := _cargo != null
	var has_dest := _dest != Vector3.INF
	_cargo_label.visible = has_cargo
	_cargo_beam.visible = has_cargo
	_dest_label.visible = has_dest
	_dest_beam.visible = has_dest
	_dest_pad.visible = has_dest
	_place()


func _process(delta: float) -> void:
	_time += delta
	_place()


func _place() -> void:
	var bob := sin(_time * TAU * BOB_HZ) * BOB_M
	if _cargo != null and is_instance_valid(_cargo):
		var p := _cargo.global_position
		_cargo_label.global_position = p + Vector3.UP * (CARGO_LABEL_Y + bob)
		_cargo_beam.global_position = p + Vector3.UP * (1.6 + BEAM_HEIGHT * 0.5)
	if _dest != Vector3.INF:
		_dest_label.global_position = _dest + Vector3.UP * (DEST_LABEL_Y + bob)
		_dest_beam.global_position = _dest + Vector3.UP * (0.4 + BEAM_HEIGHT * 0.5)
		_dest_pad.global_position = _dest + Vector3.UP * 0.02


func _label(text: String, color: Color) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font = UiKit.ui_font(true)
	label.font_size = 64
	label.outline_size = 14
	label.outline_modulate = Color(0, 0, 0, 0.85)
	label.modulate = color
	label.pixel_size = 0.006
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(label)
	return label


func _beam(color: Color) -> MeshInstance3D:
	var beam := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.04
	mesh.bottom_radius = 0.04
	mesh.height = BEAM_HEIGHT
	mesh.radial_segments = 8
	mesh.rings = 1
	beam.mesh = mesh
	beam.material_override = _material(color, 0.45)
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(beam)
	return beam


func _material(color: Color, alpha: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(color, alpha)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m
