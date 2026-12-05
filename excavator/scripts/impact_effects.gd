extends Node3D

const Art = preload("res://excavator/scripts/art.gd")
const Surface = preload("res://excavator/scripts/impact_surface.gd")
const Textures = preload("res://excavator/scripts/impact_textures.gd")
const SoilDust = preload("res://excavator/scripts/soil_dust.gd")

enum Burst { CHIPS, BRICK_CHIPS, DUST, BRICK_DUST, SPARKS }
const QUALITY := [0.0,0.38,0.68,1.0]
const MAX_MARKS := 96
const BURSTS_PER_KIND := 8

class Mark:
	var decal: Decal
	var key: String
	var power: float

var density := 1.0
var clock := 0.0
var last_hit: Dictionary = {}
var marks: Array[Mark] = []
var effects: Array[Dictionary] = []
var masonry: ImageTexture
var sheet: Array[ImageTexture]


func _ready() -> void:
	name = "ImpactEffects"
	masonry = Textures.masonry()
	sheet = Textures.steel()
	var dust_mask := SoilDust.make_mask()
	effects = [
		chips(Color("#b8ad99")),
		chips(Color("#a3694a")),
		dust(Color("#bcb1a0"),dust_mask),
		dust(Color("#b99073"),dust_mask),
		sparks(),
	]


func _physics_process(delta: float) -> void:
	clock += delta


func set_quality(index: int) -> void:
	density = QUALITY[index]
	if density==0.0:
		stop_bursts()


func hit(body: CollisionObject3D, at: Vector3, normal: Vector3, strength: float) -> void:
	if not is_instance_valid(body) or not body.has_meta(Surface.KEY) or strength<0.42 or normal.length_squared()<0.1:
		return
	var key: String = body.get_meta(Surface.KEY)
	var kind: int = body.get_meta(Surface.MATERIAL)
	var local_point := body.to_local(at)
	var previous: Array = last_hit.get(key,[])
	if not previous.is_empty() and clock-float(previous[0])<0.46 and local_point.distance_squared_to(previous[1])<0.16:
		return
	last_hit[key] = [clock,local_point]
	normal = normal.normalized()
	var power := clampf(inverse_lerp(0.40,1.55,strength),0.0,1.0)
	if density>0.0:
		if kind==Surface.Kind.STEEL:
			burst(Burst.SPARKS,at,normal,power)
		else:
			burst(Burst.BRICK_CHIPS if kind==Surface.Kind.BRICK else Burst.CHIPS,at,normal,power)
			burst(Burst.BRICK_DUST if kind==Surface.Kind.BRICK else Burst.DUST,at,normal,power)
	if strength>=0.63:
		var pose := body.global_transform.affine_inverse()*Transform3D(surface_basis(normal),at)
		for mark: Mark in marks:
			if (mark.key==key and mark.decal.basis.y.dot(pose.basis.y)>0.80
					and mark.decal.position.distance_squared_to(pose.origin)<0.048):
				if power>mark.power:
					mark.power = power
					style_mark(mark,kind)
				return
		attach_mark(body,key,pose,power)


func surface_basis(normal: Vector3) -> Basis:
	var reference := Vector3.UP if absf(normal.y)<0.90 else Vector3.FORWARD
	var tangent := normal.cross(reference).normalized()
	return Basis(tangent,normal,tangent.cross(normal))


func attach_mark(body: CollisionObject3D, key: String, pose: Transform3D, power: float) -> void:
	if marks.size()>=MAX_MARKS:
		marks[0].decal.hide()
		marks[0].decal.queue_free()
		marks.pop_front()
	var mark := Mark.new()
	mark.key = key
	mark.power = power
	var decal := Decal.new()
	mark.decal = decal
	decal.transform = pose
	decal.cull_mask = Surface.RENDER_LAYER
	decal.normal_fade = 0.58
	decal.upper_fade = 0.10
	decal.lower_fade = 0.10
	decal.distance_fade_enabled = true
	decal.distance_fade_begin = 30.0
	decal.distance_fade_length = 15.0
	var kind: int = body.get_meta(Surface.MATERIAL)
	decal.texture_albedo = sheet[0] if kind==Surface.Kind.STEEL else masonry
	if kind==Surface.Kind.STEEL:
		decal.texture_normal = sheet[1]
	elif kind==Surface.Kind.BRICK:
		decal.modulate = Color("#c89675")
	body.add_child(decal)
	style_mark(mark,kind)
	marks.append(mark)


func style_mark(mark: Mark, kind: int) -> void:
	var scale := lerpf(0.25,0.56,mark.power)
	var projection := 0.24 if kind==Surface.Kind.STEEL else 0.14
	if mark.decal.get_parent() is RigidBody3D:
		projection = 0.075
	mark.decal.size = Vector3(scale,projection,scale*(0.70 if kind==Surface.Kind.STEEL else 0.92))
	mark.decal.albedo_mix = lerpf(0.62,0.91,mark.power)


func burst(kind: Burst, at: Vector3, normal: Vector3, power: float) -> void:
	var spec := effects[kind]
	var pool: Array = spec.pool
	var emitter: GPUParticles3D
	for candidate: GPUParticles3D in pool:
		if not candidate.visible:
			emitter = candidate
			break
	if emitter==null:
		if pool.size()<BURSTS_PER_KIND:
			emitter = make_emitter(spec)
			pool.append(emitter)
		else:
			emitter = pool.pop_front()
			pool.append(emitter)
	emitter.amount_ratio = density*lerpf(0.48,1.0,power)
	var direction := (normal+Vector3.UP*0.27).normalized()
	emitter.global_transform = Transform3D(surface_basis(direction),at+normal*0.035)
	emitter.show()
	emitter.restart()


func make_emitter(spec: Dictionary) -> GPUParticles3D:
	var emitter := GPUParticles3D.new()
	emitter.emitting = false
	emitter.one_shot = true
	emitter.explosiveness = 1.0
	emitter.amount = spec.count
	emitter.lifetime = spec.life
	emitter.process_material = spec.motion
	emitter.draw_pass_1 = spec.mesh
	emitter.draw_order = GPUParticles3D.DRAW_ORDER_VIEW_DEPTH
	emitter.transform_align = spec.align
	emitter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	emitter.visibility_aabb = AABB(Vector3(-3,-4,-3),Vector3(6,8,6))
	emitter.finished.connect(emitter.hide)
	add_child(emitter)
	return emitter


func motion(speed_min: float, speed_max: float, spread: float, gravity: float) -> ParticleProcessMaterial:
	var material := ParticleProcessMaterial.new()
	material.direction = Vector3.UP
	material.spread = spread
	material.initial_velocity_min = speed_min
	material.initial_velocity_max = speed_max
	material.gravity = Vector3(0.0,gravity,0.0)
	material.scale_min = 0.45
	material.scale_max = 1.35
	material.lifetime_randomness = 0.42
	return material


func chips(color: Color) -> Dictionary:
	var process := motion(1.6,4.6,63.0,-9.8)
	process.angle_max = 360.0
	process.angular_velocity_min = -280.0
	process.angular_velocity_max = 280.0
	var mesh := PrismMesh.new()
	mesh.size = Vector3(0.061,0.041,0.042)
	mesh.left_to_right = 0.32
	mesh.material = Art.material(color)
	return {"pool":[], "mesh":mesh, "motion":process, "count":21, "life":0.68, "align":0}


func dust(color: Color, mask: Texture2D) -> Dictionary:
	var process := motion(0.45,1.22,71.0,0.32)
	process.damping_min = 0.33
	process.damping_max = 0.60
	process.angle_max = 360.0
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0,0.09,0.30,1.0])
	ramp.colors = PackedColorArray([Color(1,1,1,0),Color(1,1,1,0.62),Color(1,1,1,0.37),Color(1,1,1,0)])
	var fade := GradientTexture1D.new()
	fade.gradient = ramp
	process.color_ramp = fade
	var expansion := CurveTexture.new()
	expansion.curve = Curve.new()
	expansion.curve.add_point(Vector2(0.0,0.28))
	expansion.curve.add_point(Vector2(0.48,0.70))
	expansion.curve.add_point(Vector2(1.0,1.0))
	process.scale_curve = expansion
	var material := Art.material(color)
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_texture = mask
	material.vertex_color_use_as_albedo = true
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.billboard_keep_scale = true
	material.proximity_fade_enabled = true
	material.proximity_fade_distance = 0.15
	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.85,0.85)
	mesh.material = material
	return {"pool":[], "mesh":mesh, "motion":process, "count":13, "life":0.93, "align":0}


func sparks() -> Dictionary:
	var process := motion(3.4,8.0,65.0,-8.6)
	process.damping_min = 0.85
	process.damping_max = 1.75
	var material := Art.material(Color("#ffad49"),0.65)
	material.emission_enabled = true
	material.emission = Color("#ff833d")
	material.emission_energy_multiplier = 3.0
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.011,0.10,0.010)
	mesh.material = material
	return {"pool":[], "mesh":mesh, "motion":process, "count":22, "life":0.36,
		"align":GPUParticles3D.TRANSFORM_ALIGN_Y_TO_VELOCITY}


func stop_bursts() -> void:
	for spec: Dictionary in effects:
		for emitter: GPUParticles3D in spec.pool:
			emitter.restart()
			emitter.emitting = false
			emitter.hide()


func clear() -> void:
	for mark: Mark in marks:
		mark.decal.hide()
		mark.decal.queue_free()
	marks.clear()
	last_hit.clear()
	stop_bursts()


func snapshot() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for mark: Mark in marks:
		result.append({"key":mark.key,"pose":mark.decal.transform,"power":mark.power})
	return result


func valid_snapshot(state: Variant) -> bool:
	if not state is Array or state.size()>MAX_MARKS:
		return false
	for record: Variant in state:
		if (not record is Dictionary or not record.get("key") is String
				or not record.get("pose") is Transform3D or not record.get("power") is float):
			return false
		var pose: Transform3D = record.pose
		var power: float = record.power
		if (not pose.is_finite() or not pose.basis.is_equal_approx(pose.basis.orthonormalized())
				or not is_finite(power) or power<0.0 or power>1.0):
			return false
	return true


func restore_marks(state: Array, surfaces: Dictionary) -> void:
	clear()
	for record: Dictionary in state:
		var body := surfaces.get(record.key) as CollisionObject3D
		if is_instance_valid(body):
			attach_mark(body,record.key,record.pose,record.power)
