extends Node3D
## 원본: Excavator-Simulation/site-prototype/scripts/night/night_lamp_field.gd
## Street lamps / utility poles from data/night/street_lights.json (tools/night/plan_street_lights.py).
## One MultiMesh per GLB mesh group (cheap), heights from a ray onto the terrain collision,
## emissive lamp glass follows NightCycle, and only POOL real OmniLights are moved to the lamps
## nearest the camera (no per-lamp light nodes, no shadows).

const DATA := "res://data/night/street_lights.json"
const MODELS := {
	"A037": "res://assets/props/l2/A037-street-lamp.glb",
	"A037B": "res://assets/props/l2/A037B-lamp-utility-pole.glb",
	"A038": "res://assets/props/l2/A038-utility-pole.glb",
}
## Lamp head offset in the item's local frame (arm points to local +X).
const HEAD := {"A037": Vector3(1.55, 6.45, 0.0), "A037B": Vector3(1.45, 7.35, 0.0)}
const POOL := 6
const LIGHT_COLOR := Color("#ffd9a0")
const LIGHT_ENERGY := 5.0
const LIGHT_RANGE := 16.0
const ACTIVE_DISTANCE := 120.0
const VIEW_END := 450.0

var _heads: PackedVector3Array = PackedVector3Array()
var _pool: Array[OmniLight3D] = []
var _glass: Array[StandardMaterial3D] = []
var _timer := 0.0


func build(cycle: Node) -> void:
	name = "StreetLights"
	# INNO: 거리 조명 데이터가 없는 맵(공장 맵)에서는 조용히 건너뛴다.
	if not FileAccess.file_exists(DATA):
		return
	await get_tree().physics_frame
	await get_tree().physics_frame
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	if typeof(data) != TYPE_DICTIONARY:
		push_warning("NightLampField: cannot read %s" % DATA)
		return
	var space := get_world_3d().direct_space_state
	var transforms := {}
	for it in data["items"]:
		var query := PhysicsRayQueryParameters3D.create(Vector3(it["x"], 600.0, it["z"]), Vector3(it["x"], 12.0, it["z"]), 1)
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue
		var basis := Basis(Vector3.UP, deg_to_rad(float(it["yaw_deg"])))
		var t := Transform3D(basis, hit.position)
		var kind: String = it["kind"]
		if not transforms.has(kind):
			transforms[kind] = []
		transforms[kind].append(t)
		if HEAD.has(kind):
			_heads.append(t * HEAD[kind])
	for kind in transforms:
		_add_multimesh(kind, transforms[kind])
	for i in range(POOL):
		var l := OmniLight3D.new()
		l.name = "PoolLight%d" % i
		l.light_color = LIGHT_COLOR
		l.light_energy = 0.0
		l.omni_range = LIGHT_RANGE
		l.omni_attenuation = 1.5
		l.shadow_enabled = false
		l.visible = false
		add_child(l)
		_pool.append(l)
	cycle.night_changed.connect(_on_night)
	_on_night(smoothstep(0.0, 1.0, cycle.night_factor))
	print("NightLampField: %d items, %d lamp heads" % [data["items"].size(), _heads.size()])


func _add_multimesh(kind: String, list: Array) -> void:
	var packed := load(MODELS[kind]) as PackedScene
	if packed == null:
		push_warning("NightLampField: missing %s" % MODELS[kind])
		return
	var scene := packed.instantiate()
	for n in scene.find_children("*", "MeshInstance3D", true, false):
		var src := n as MeshInstance3D
		var mesh := src.mesh.duplicate() as Mesh
		for s in range(mesh.get_surface_count()):
			var m := mesh.surface_get_material(s) as StandardMaterial3D
			if m and m.emission_enabled:
				var own := m.duplicate() as StandardMaterial3D
				own.set_meta("night_emission", maxf(m.emission_energy_multiplier, 1.0))
				own.emission_energy_multiplier = 0.0
				mesh.surface_set_material(s, own)
				_glass.append(own)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = list.size()
		for i in range(list.size()):
			mm.set_instance_transform(i, list[i])
		var inst := MultiMeshInstance3D.new()
		inst.name = "%s_%s" % [kind, src.name]
		inst.multimesh = mm
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		inst.visibility_range_end = VIEW_END
		add_child(inst)
	scene.free()


func _on_night(f: float) -> void:
	for m in _glass:
		m.emission_energy_multiplier = float(m.get_meta("night_emission")) * f
	if f < 0.01:
		for l in _pool:
			l.visible = false


func _process(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0 or _pool.is_empty():
		return
	_timer = 0.25
	var cycle := get_node_or_null("/root/NightCycle")
	var f := smoothstep(0.0, 1.0, cycle.night_factor) if cycle else 0.0
	var cam := get_viewport().get_camera_3d()
	if f < 0.01 or cam == null:
		return
	var origin := cam.global_position
	var near: Array = []
	for h in _heads:
		var d := h.distance_squared_to(origin)
		if d < ACTIVE_DISTANCE * ACTIVE_DISTANCE:
			near.append([d, h])
	near.sort_custom(func(a, b): return a[0] < b[0])
	for i in range(_pool.size()):
		var l := _pool[i]
		if i < near.size():
			l.position = near[i][1] - Vector3(0, 0.3, 0)
			l.light_energy = LIGHT_ENERGY * f
			l.visible = true
		else:
			l.visible = false
