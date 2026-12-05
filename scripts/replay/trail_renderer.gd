class_name ReplayTrailRenderer
extends MeshInstance3D
## 리플레이 궤적 시각화(A5-24). 지게차 위치를 ImmediateMesh 선으로(속도별 색: 0~5 초록, 5~10 호박, 10+ km/h 빨강),
## 위반 지점(events signal=violation, pos)에 빨간 기둥, 위험 이벤트 시작(hazard_started, pos)에 노란 기둥.

const LIFT := 0.06  # 바닥 위로 띄우는 높이(m)
const COLOR_SLOW := Color("#3fbf5f")
const COLOR_MID := Color("#f2a93b")
const COLOR_FAST := Color("#e5484d")
const COLOR_VIOLATION := Color("#e5484d")
const COLOR_HAZARD := Color("#f5d90a")
const PILLAR_HEIGHT := 2.4
const PILLAR_RADIUS := 0.09

var _points := PackedVector3Array()
var _speeds := PackedFloat32Array()
var _pillars: Node3D


func _ready() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.no_depth_test = false
	material_override = m


## 리플레이 Dictionary(또는 ReplayPlayer.data)로 그린다.
func build(replay: Dictionary) -> void:
	_points.clear()
	_speeds.clear()
	for s in replay.get("snapshots", []):
		var f: Dictionary = s.get("forklift", {})
		var p: Array = f.get("pos", [0, 0, 0])
		_points.append(Vector3(float(p[0]), float(p[1]) + LIFT, float(p[2])))
		_speeds.append(absf(float(f.get("speed_kmh", 0.0))))
	_draw_lines()
	_draw_pillars(replay.get("events", []))


func trail_points() -> PackedVector3Array:
	return _points


static func speed_color(kmh: float) -> Color:
	if kmh < 5.0:
		return COLOR_SLOW
	if kmh < 10.0:
		return COLOR_MID
	return COLOR_FAST


func _draw_lines() -> void:
	var im := ImmediateMesh.new()
	if _points.size() >= 2:
		im.surface_begin(Mesh.PRIMITIVE_LINES)
		for i in range(1, _points.size()):
			var c := speed_color(maxf(_speeds[i - 1], _speeds[i]))
			im.surface_set_color(c)
			im.surface_add_vertex(_points[i - 1])
			im.surface_set_color(c)
			im.surface_add_vertex(_points[i])
		im.surface_end()
	mesh = im


func _draw_pillars(events: Array) -> void:
	if _pillars:
		_pillars.queue_free()
	_pillars = Node3D.new()
	_pillars.name = "Pillars"
	add_child(_pillars)
	for e in events:
		var sig := str(e.get("signal", ""))
		var color: Color
		if sig == "violation":
			color = COLOR_VIOLATION
		elif sig == "hazard_started":
			color = COLOR_HAZARD
		else:
			continue
		var p: Variant = e.get("pos")
		if not (p is Array) or (p as Array).size() < 3:
			continue
		_pillars.add_child(_pillar(Vector3(float(p[0]), float(p[1]), float(p[2])), color, sig))


func _pillar(at: Vector3, color: Color, kind: String) -> MeshInstance3D:
	var cyl := CylinderMesh.new()
	cyl.top_radius = PILLAR_RADIUS
	cyl.bottom_radius = PILLAR_RADIUS
	cyl.height = PILLAR_HEIGHT
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(color, 0.85)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cyl.material = m
	var mi := MeshInstance3D.new()
	mi.name = "Pillar_" + kind
	mi.mesh = cyl
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = at + Vector3(0, PILLAR_HEIGHT * 0.5, 0)
	return mi


func pillar_count() -> int:
	return _pillars.get_child_count() if _pillars else 0
