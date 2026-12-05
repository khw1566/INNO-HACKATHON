extends GPUParticles3D

enum Source { SCOOP, POUR, IMPACT }

# Cubic meters moved per puff, ordered by source.
const VOLUME_PER_PUFF := [0.0030, 0.0050, 0.0035]
const QUALITY_DENSITY := [0.0, 0.35, 0.65, 1.0]
const EMIT_FLAGS := EMIT_FLAG_POSITION | EMIT_FLAG_VELOCITY

var density := 0.0
var credits := PackedFloat32Array([0.0, 0.0, 0.0])
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	name = "SoilDust"
	emitting = false
	amount = 256
	lifetime = 1.25
	draw_order = DRAW_ORDER_VIEW_DEPTH
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visibility_aabb = AABB(Vector3(-31, -2, -34), Vector3(62, 11, 64))

	var motion := ParticleProcessMaterial.new()
	motion.gravity = Vector3(0.09, 0.16, 0.035)
	motion.damping_min = 0.08
	motion.damping_max = 0.20
	motion.angle_max = 360.0
	motion.angular_velocity_min = -46.0
	motion.angular_velocity_max = 46.0
	motion.scale_min = 0.65
	motion.scale_max = 1.23
	motion.lifetime_randomness = 0.32
	var expansion := Curve.new()
	expansion.add_point(Vector2(0.0, 0.27))
	expansion.add_point(Vector2(0.44, 0.68))
	expansion.add_point(Vector2(1.0, 1.0))
	var sizes := CurveTexture.new()
	sizes.curve = expansion
	motion.scale_curve = sizes
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.10, 0.48, 1.0])
	fade.colors = PackedColorArray([
		Color(1.0, 0.97, 0.88, 0.0), Color(1.0, 0.97, 0.88, 0.67),
		Color(1.0, 0.98, 0.92, 0.42), Color(1.0, 0.99, 0.95, 0.0),
	])
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	motion.color_ramp = ramp
	process_material = motion

	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.billboard_keep_scale = true
	material.vertex_color_use_as_albedo = true
	material.albedo_color = Color("#ae9073")
	material.albedo_texture = make_mask()
	material.proximity_fade_enabled = true
	material.proximity_fade_distance = 0.18

	var quad := QuadMesh.new()
	quad.size = Vector2(0.91, 0.91)
	quad.material = material
	draw_pass_1 = quad


func set_quality(index: int) -> void:
	density = QUALITY_DENSITY[index]
	visible = density > 0.0
	if not visible:
		clear()


func clear() -> void:
	credits.fill(0.0)
	restart()
	emitting = false


func release(source: Source, at: Vector3, volume: float) -> void:
	if density == 0.0 or volume <= 0.0:
		return
	credits[source] += volume * density / VOLUME_PER_PUFF[source]
	var count := floori(credits[source])
	credits[source] -= count
	for i in range(count):
		var spread := 0.13 if source == Source.POUR else 0.24
		var radial := Vector2.from_angle(rng.randf_range(0.0, TAU))
		var offset := radial * rng.randf_range(0.0, spread)
		var drift := radial * rng.randf_range(0.22, 0.66)
		var rise := rng.randf_range(0.20, 0.52)
		if source == Source.POUR:
			rise = rng.randf_range(-0.56, -0.20)
		var origin := at + Vector3(offset.x, 0.10 if source == Source.POUR else 0.19, offset.y)
		emit_particle(Transform3D(Basis.IDENTITY, origin), Vector3(drift.x, rise, drift.y),
			Color.WHITE, Color.TRANSPARENT, EMIT_FLAGS)


static func make_mask() -> ImageTexture:
	const SIZE := 64
	var noise := FastNoiseLite.new()
	noise.seed = 484
	noise.frequency = 0.073
	var image := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	for y in range(SIZE):
		for x in range(SIZE):
			var uv := Vector2(x + 0.5, y + 0.5) / float(SIZE) * 2.0 - Vector2.ONE
			var wisps := noise.get_noise_2d(x, y)
			var edge := smoothstep(0.0, 1.0, 1.0 - uv.length())
			var alpha := edge * clampf(0.83 + wisps * 0.95, 0.0, 1.0)
			var shade := 0.94 + wisps * 0.10 - uv.y * 0.04
			image.set_pixel(x, y, Color(shade, shade, shade, alpha))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)
