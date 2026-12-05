extends Node
## 원본: Excavator-Simulation/site-prototype/scripts/night/night_cycle.gd
## Global night state (autoload "NightCycle").
##
## Contract for other systems (signs, windows, street lamps):
##   * Shader global `night_factor` (float 0=day .. 1=night) and `sign_glow` (alias, same value).
##     Use `global uniform float night_factor;` / `sign_glow` in any gdshader.
##   * Signal `night_changed(factor)` and property `night_factor`.
##   * Group "night_light": Light3D nodes whose `night_energy` meta is the full-night energy.
##     They are scaled by night_factor and limited to MAX_REAL_LIGHTS nearest the camera.
##   * Group "night_emissive": MeshInstance3D whose StandardMaterial3D emission follows night_factor.
##   * Helpers: add_lamp(), add_spot(), mark_emissive().
## Debug: F11 toggles day/night (eased). No other scene/script needs editing.

signal night_changed(factor: float)

const NIGHT_RIG := preload("res://scripts/night/night_rig.gd")
const AFTERNOON_SKY := preload("res://assets/map/afternoon_sky.gdshader")
const TOGGLE_KEY := KEY_F11
const MAX_REAL_LIGHTS := 8
const FADE_SECONDS := 2.5
const SHADER_GLOBALS := ["night_factor", "sign_glow"]

const NIGHT_SUN_COLOR := Color("#8fa6d6")
const NIGHT_SUN_ENERGY := 0.12
const NIGHT_SKY_TOP := Color("#050a1c")
const NIGHT_SKY_HORIZON := Color("#1c2640")
const NIGHT_GROUND := Color("#0a0f1a")
const NIGHT_AMBIENT := Color("#4a5f9a")
const NIGHT_AMBIENT_ENERGY := 0.22
const NIGHT_FOG := Color("#141c30")

static var _globals_added := false
var night_factor := 0.0
var target := 0.0

var _sun: DirectionalLight3D
var _env: Environment
var _day := {}
var _scene: Node
var _rescan_at := []
var _budget_timer := 0.0
var _emissive_base := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().scene_changed.connect(_sync_scene_lighting)
	# global_shader_parameter_get_list() is editor-only; track registration ourselves.
	if not _globals_added:
		_globals_added = true
		for g in SHADER_GLOBALS:
			RenderingServer.global_shader_parameter_add(g, RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0)


func set_night(value: float, instant := false) -> void:
	target = clampf(value, 0.0, 1.0)
	if instant:
		night_factor = target
		_bind_current_scene()
		_apply()


func toggle() -> void:
	set_night(0.0 if target > 0.5 else 1.0)
	_rescan_at = [0.0, 2.0, 8.0]


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and key.physical_keycode == TOGGLE_KEY:
		toggle()


func _bind_current_scene() -> bool:
	var scene := get_tree().current_scene
	if scene == _scene:
		return false
	_scene = scene
	_sun = null
	_env = null
	_day.clear()
	_rescan_at = [0.5, 3.0, 10.0]
	return true


func _sync_scene_lighting() -> void:
	if _bind_current_scene():
		# 씬 변경 전에 이미 목표값에 도달했어도 새 환경에는 다시 적용한다.
		_apply()
		_update_light_budget()
		_budget_timer = 0.25


func _process(delta: float) -> void:
	_sync_scene_lighting()
	if not _rescan_at.is_empty():
		for i in range(_rescan_at.size()):
			_rescan_at[i] -= delta
		if _rescan_at[0] <= 0.0:
			_rescan_at.pop_front()
			if _scene:
				NIGHT_RIG.rig_scene(self, _scene)
	if not is_equal_approx(night_factor, target):
		night_factor = move_toward(night_factor, target, delta / FADE_SECONDS)
		_apply()
	_budget_timer -= delta
	if _budget_timer <= 0.0:
		_budget_timer = 0.25
		_update_light_budget()


func _apply() -> void:
	var f := smoothstep(0.0, 1.0, night_factor)
	for g in SHADER_GLOBALS:
		RenderingServer.global_shader_parameter_set(g, f)
	_apply_sky(f)
	for node in get_tree().get_nodes_in_group("night_emissive"):
		_apply_emissive(node as MeshInstance3D, f)
	night_changed.emit(f)


func _apply_sky(f: float) -> void:
	if not is_instance_valid(_sun) and _scene:
		_sun = _scene.find_child("Sun", true, false) as DirectionalLight3D
		_day.erase("sun")
	if is_instance_valid(_sun):
		if not _day.has("sun"):
			_day["sun"] = [_sun.light_color, _sun.light_energy]
		var s: Array = _day["sun"]
		_sun.light_color = (s[0] as Color).lerp(NIGHT_SUN_COLOR, f)
		_sun.light_energy = lerpf(s[1], NIGHT_SUN_ENERGY, f)
	var we: WorldEnvironment = null
	if _scene:
		we = _scene.find_child("WorldEnvironment", true, false) as WorldEnvironment
	if we == null or we.environment == null:
		return
	var env := we.environment
	if env != _env:
		_env = env
		_day.erase("env")
	if not _day.has("env"):
		var sky_mat: ProceduralSkyMaterial = env.sky.sky_material as ProceduralSkyMaterial if env.sky else null
		_day["env"] = {
			"amb_c": env.ambient_light_color, "amb_e": env.ambient_light_energy,
			"fog": env.fog_light_color,
			"top": sky_mat.sky_top_color if sky_mat else Color.BLACK,
			"hor": sky_mat.sky_horizon_color if sky_mat else Color.BLACK,
			"gh": sky_mat.ground_horizon_color if sky_mat else Color.BLACK,
			"gb": sky_mat.ground_bottom_color if sky_mat else Color.BLACK,
		}
	var d: Dictionary = _day["env"]
	env.ambient_light_color = (d["amb_c"] as Color).lerp(NIGHT_AMBIENT, f)
	env.ambient_light_energy = lerpf(d["amb_e"], NIGHT_AMBIENT_ENERGY, f)
	env.fog_light_color = (d["fog"] as Color).lerp(NIGHT_FOG, f)
	var cloud_sky: ShaderMaterial = env.sky.sky_material as ShaderMaterial if env.sky else null
	if cloud_sky and cloud_sky.shader == AFTERNOON_SKY \
			and not is_equal_approx(float(cloud_sky.get_shader_parameter("night_blend")), f):
		cloud_sky.set_shader_parameter("night_blend", f)
	var sm: ProceduralSkyMaterial = env.sky.sky_material as ProceduralSkyMaterial if env.sky else null
	if sm:
		sm.sky_top_color = (d["top"] as Color).lerp(NIGHT_SKY_TOP, f)
		sm.sky_horizon_color = (d["hor"] as Color).lerp(NIGHT_SKY_HORIZON, f)
		sm.ground_horizon_color = (d["gh"] as Color).lerp(NIGHT_SKY_HORIZON, f)
		sm.ground_bottom_color = (d["gb"] as Color).lerp(NIGHT_GROUND, f)


func _apply_emissive(mesh: MeshInstance3D, f: float) -> void:
	if not is_instance_valid(mesh):
		return
	for i in range(mesh.get_surface_override_material_count()):
		var m := mesh.get_surface_override_material(i) as StandardMaterial3D
		if m and m.has_meta("night_emission"):
			m.emission_energy_multiplier = float(m.get_meta("night_emission")) * f


func _update_light_budget() -> void:
	var lights := get_tree().get_nodes_in_group("night_light")
	var f := smoothstep(0.0, 1.0, night_factor)
	var cam := get_viewport().get_camera_3d()
	if f < 0.01 or cam == null:
		for l in lights:
			(l as Light3D).visible = false
		return
	var origin := cam.global_position
	var pool: Array = []
	for l in lights:
		var light := l as Light3D
		if is_instance_valid(light):
			pool.append([light.global_position.distance_squared_to(origin), light])
	pool.sort_custom(func(a, b): return a[0] < b[0])
	for i in range(pool.size()):
		var light: Light3D = pool[i][1]
		var on := i < MAX_REAL_LIGHTS
		light.visible = on
		if on:
			light.light_energy = float(light.get_meta("night_energy", 1.0)) * f


## Full-night energy `energy`; fades with night_factor; no shadows (budget).
func add_lamp(parent: Node3D, local_pos: Vector3, color: Color, energy: float, light_range: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.name = "NightLamp"
	l.position = local_pos
	l.light_color = color
	l.light_energy = 0.0
	l.omni_range = light_range
	l.omni_attenuation = 1.6
	l.shadow_enabled = false
	l.visible = false
	l.set_meta("night_energy", energy)
	l.add_to_group("night_light")
	parent.add_child(l)
	return l


func add_spot(parent: Node3D, local_pos: Vector3, pitch_deg: float, color: Color, energy: float, light_range: float, angle_deg := 38.0, yaw_deg := 0.0) -> SpotLight3D:
	var l := SpotLight3D.new()
	l.name = "NightSpot"
	l.position = local_pos
	l.rotation_degrees = Vector3(pitch_deg, yaw_deg, 0.0)  # looks along -Z, pitch<0 aims down
	l.light_color = color
	l.light_energy = 0.0
	l.spot_range = light_range
	l.spot_angle = angle_deg
	l.spot_attenuation = 1.2
	l.shadow_enabled = false
	l.visible = false
	l.set_meta("night_energy", energy)
	l.add_to_group("night_light")
	parent.add_child(l)
	return l


## Make every emissive surface under `root` follow night_factor (0 by day, authored value at night).
func mark_emissive(root: Node, scale := 1.0) -> int:
	var count := 0
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mesh := n as MeshInstance3D
		if mesh.mesh == null:
			continue
		var touched := false
		for i in range(mesh.mesh.get_surface_count()):
			var src := mesh.get_active_material(i) as StandardMaterial3D
			if src and src.emission_enabled:
				var m := src.duplicate() as StandardMaterial3D
				m.set_meta("night_emission", maxf(src.emission_energy_multiplier, 1.0) * scale)
				m.emission_energy_multiplier = 0.0
				mesh.set_surface_override_material(i, m)
				touched = true
		if touched:
			mesh.add_to_group("night_emissive")
			count += 1
			_apply_emissive(mesh, smoothstep(0.0, 1.0, night_factor))
	return count
