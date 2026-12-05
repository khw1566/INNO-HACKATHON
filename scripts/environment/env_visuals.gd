extends RefCounted
## A7 C파트 환경 이벤트의 표시 전용 노드(전선·전주, 드럼·누출·유증기·접지봉, 아크·착화 효과, 해무).
## 판정에는 관여하지 않는다. 판정은 EnvHazardModel이 스냅샷으로만 한다.

const POLE_COLOR := Color("#6b6255")
const CABLE_COLOR := Color("#1d1f21")
const DRUM_COLORS := [Color("#2d5d8a"), Color("#a8382c"), Color("#3f7a46")]
const VAPOR_COLOR := Color(0.72, 0.86, 0.55, 0.16)
const POST_COLOR := Color("#e8b829")
## 시각 안개 상한. 판정은 모델의 실제 가시거리(최저 2 m)로 하고, 화면은 가까운 차체와 주변 10 m 남짓이 읽히는 선까지만 흐린다.
const MAX_VISUAL_DENSITY := 0.07
## 화면 안개가 목표 밀도를 따라가는 시간 상수(초)와 이벤트 종료 후 걷히는 시간(초).
const FOG_SMOOTH_S := 1.5
const FOG_RELEASE_S := 3.0
const FOG_COLORS := {"sea_fog": Color("#c3cbd0"), "dust": Color("#b79f78")}


static func power_line(params: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "PowerLine_" + str(params.get("target_id", "line"))
	for line: Array in params.get("lines", []):
		var a := EnvHazardModel._vec(line[0])
		var b := EnvHazardModel._vec(line[1])
		for p: Vector3 in [a, b]:
			var pole := _cylinder(0.14, p.y + 0.6, POLE_COLOR)
			pole.position = Vector3(p.x, (p.y + 0.6) * 0.5, p.z)
			root.add_child(pole)
			var arm := _box(Vector3(1.2, 0.1, 0.1), POLE_COLOR)
			arm.position = Vector3(p.x, p.y + 0.05, p.z)
			root.add_child(arm)
		var cable := _cylinder(0.025, a.distance_to(b), CABLE_COLOR)
		root.add_child(cable)
		cable.position = (a + b) * 0.5
		var axis := (b - a).normalized()
		cable.basis = Basis(_perpendicular(axis), axis, _perpendicular(axis).cross(axis)).orthonormalized()
		var sign := _box(Vector3(0.6, 0.45, 0.04), Color("#f2c230"))
		sign.position = Vector3(a.x, 1.6, a.z + 0.18)
		root.add_child(sign)
	return root


static func drum_zone(params: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "DrumVapor_" + str(params.get("target_id", "drums"))
	var center := EnvHazardModel._vec(params.get("vapor_center", []))
	var offsets := [Vector2(0, 0), Vector2(0.65, 0), Vector2(0.32, 0.56), Vector2(-0.65, 0.2), Vector2(1.3, 0.3)]
	for i in offsets.size():
		var drum := _cylinder(0.29, 0.88, DRUM_COLORS[i % DRUM_COLORS.size()])
		drum.position = center + Vector3(offsets[i].x, 0.44, offsets[i].y)
		root.add_child(drum)
	var tipped := _cylinder(0.29, 0.88, DRUM_COLORS[1])
	tipped.position = center + Vector3(-0.4, 0.29, -0.9)
	tipped.rotation = Vector3(0, 0.6, PI * 0.5)
	root.add_child(tipped)
	var puddle := _cylinder(1.4, 0.01, Color(0.12, 0.13, 0.1, 0.85))
	puddle.position = center + Vector3(-0.6, 0.006, -1.4)
	root.add_child(puddle)
	var radius := float(params.get("vapor_radius", 3.5))
	var cloud := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	cloud.mesh = sphere
	cloud.scale = Vector3(1, 0.32, 1)
	cloud.position = center + Vector3(0, 0.2, 0)
	cloud.material_override = _material(VAPOR_COLOR, true)
	cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cloud.name = "VaporCloud"
	root.add_child(cloud)
	var post_pos := EnvHazardModel._vec(params.get("ground_post", []))
	var post := _cylinder(0.05, 1.2, POST_COLOR)
	post.position = post_pos + Vector3(0, 0.6, 0)
	root.add_child(post)
	var pad := _cylinder(float(params.get("ground_radius", 1.6)), 0.012, Color(0.95, 0.75, 0.1, 0.35))
	pad.position = post_pos + Vector3(0, 0.008, 0)
	root.add_child(pad)
	return root


## 아크 방전(파랑) 또는 착화(주황) 효과. 1.6초 뒤 스스로 사라진다.
static func flash(parent: Node, pos: Vector3, arc: bool) -> void:
	var root := Node3D.new()
	root.name = "ArcFlash" if arc else "Ignition"
	parent.add_child(root)
	root.global_position = pos
	var light := OmniLight3D.new()
	light.light_color = Color("#9fd4ff") if arc else Color("#ff8a2a")
	light.light_energy = 12.0
	light.omni_range = 9.0 if arc else 14.0
	root.add_child(light)
	var ball := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.25 if arc else 0.8
	sphere.height = sphere.radius * 2.0
	ball.mesh = sphere
	var mat := _material(Color(light.light_color, 0.8), true)
	mat.emission_enabled = true
	mat.emission = light.light_color
	mat.emission_energy_multiplier = 6.0
	ball.material_override = mat
	root.add_child(ball)
	var tween := root.create_tween()
	tween.set_parallel(true)
	tween.tween_property(light, "light_energy", 0.0, 1.6).set_trans(Tween.TRANS_EXPO)
	tween.tween_property(ball, "scale", Vector3.ONE * (1.6 if arc else 4.0), 1.6)
	tween.chain().tween_callback(root.queue_free)


## 해무·분진. WorldEnvironment 안개를 가시거리에 맞추고 원래 값을 돌려준다.
## 화면은 가시거리 진행도(로그 척도)에 따라 서서히 짙어지고, 실시간으로 부드럽게 따라가 갑자기 바뀌지 않는다.
class Fog:
	extends RefCounted
	var _env: Environment
	var _tree: SceneTree
	var _saved: Dictionary = {}
	var _base_density := 0.0
	var _density := 0.0
	var _last_ms := 0

	func attach(tree: SceneTree) -> bool:
		var scene := tree.current_scene if tree.current_scene else tree.root
		var world := scene.find_child("WorldEnvironment", true, false) as WorldEnvironment
		if world == null:
			for node in scene.find_children("*", "WorldEnvironment", true, false):
				world = node
				break
		if world == null or world.environment == null:
			return false
		_env = world.environment
		_tree = tree
		_saved = {"enabled": _env.fog_enabled, "density": _env.fog_density, "color": _env.fog_light_color,
			"sky": _env.fog_sky_affect}
		_base_density = _env.fog_density if _env.fog_enabled else 0.0
		_density = _base_density
		_last_ms = Time.get_ticks_msec()
		return true

	## start_m(시작 가시거리)에서 low_m(최저)까지의 로그 진행도를 화면 밀도 0~MAX로 옮긴다.
	func apply(visibility_m: float, kind: String, start_m := 60.0, low_m := 2.0) -> void:
		if _env == null:
			return
		var span := log(maxf(start_m, low_m + 0.01) / maxf(low_m, 0.1))
		var progress := clampf(log(maxf(start_m, 0.1) / maxf(visibility_m, 0.1)) / span, 0.0, 1.0)
		progress = smoothstep(0.0, 1.0, progress)
		var target := lerpf(_base_density, maxf(_base_density, MAX_VISUAL_DENSITY), progress)
		var now := Time.get_ticks_msec()
		var dt := clampf(float(now - _last_ms) / 1000.0, 0.0, 0.25)
		_last_ms = now
		_density = lerpf(_density, target, 1.0 - exp(-dt / FOG_SMOOTH_S))
		_env.fog_enabled = true
		_env.fog_density = _density
		var color: Color = FOG_COLORS.get(kind, FOG_COLORS["sea_fog"])
		var share := clampf(_density / MAX_VISUAL_DENSITY, 0.0, 1.0)
		_env.fog_light_color = (_saved["color"] as Color).lerp(color, share) if _saved["enabled"] else color
		_env.fog_sky_affect = lerpf(float(_saved["sky"]) if _saved["enabled"] else 0.0, 0.85, share)

	## 원래 안개로 서서히 되돌린다.
	func release() -> void:
		if _env == null:
			return
		var env := _env
		var saved := _saved
		_env = null
		if _tree == null or not is_instance_valid(_tree.root):
			_restore(env, saved)
			return
		var tween := _tree.create_tween()
		tween.set_parallel(true)
		tween.tween_property(env, "fog_density", float(saved["density"]) if saved["enabled"] else 0.0, FOG_RELEASE_S)
		tween.tween_property(env, "fog_sky_affect", float(saved["sky"]) if saved["enabled"] else 0.0, FOG_RELEASE_S)
		tween.chain().tween_callback(_restore.bind(env, saved))

	static func _restore(env: Environment, saved: Dictionary) -> void:
		env.fog_enabled = saved["enabled"]
		env.fog_density = saved["density"]
		env.fog_light_color = saved["color"]
		env.fog_sky_affect = saved["sky"]


static func _cylinder(radius: float, height: float, color: Color) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = maxf(height, 0.001)
	cyl.radial_segments = 12
	mesh.mesh = cyl
	mesh.material_override = _material(color, color.a < 1.0)
	return mesh


static func _box(size: Vector3, color: Color) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.material_override = _material(color, false)
	return mesh


static func _material(color: Color, transparent: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.8
	if transparent:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


static func _perpendicular(axis: Vector3) -> Vector3:
	var other := Vector3.UP if absf(axis.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
	return axis.cross(other).normalized()
