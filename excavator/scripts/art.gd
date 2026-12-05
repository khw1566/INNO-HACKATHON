extends RefCounted

const LIGHT_PROPS := 2
const HEAVY_PROPS := 16
const CEL_SOLID := preload("res://excavator/shaders/cel_solid.gdshader")
const CEL_SOLID_DOUBLE_SIDED := preload("res://excavator/shaders/cel_solid_double_sided.gdshader")
const CEL_GROUND := preload("res://excavator/shaders/cel_ground.gdshader")

static func material(color: Color, roughness := 0.84, metallic := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	return m


static func cel_material(color: Color, roughness := 0.84, metallic := 0.0,
		double_sided := false) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = CEL_SOLID_DOUBLE_SIDED if double_sided else CEL_SOLID
	m.set_shader_parameter("base_color", color)
	m.set_shader_parameter("surface_roughness", roughness)
	m.set_shader_parameter("surface_metallic", metallic)
	return m


static func cel_from_material(source: StandardMaterial3D) -> ShaderMaterial:
	if source.uv1_world_triplanar:
		var m := ShaderMaterial.new()
		m.shader = CEL_GROUND
		m.set_shader_parameter("texture_scale", source.uv1_scale.x)
		m.set_shader_parameter("ground_albedo", source.albedo_texture)
		return m
	return cel_material(source.albedo_color, source.roughness, source.metallic,
		source.cull_mode == BaseMaterial3D.CULL_DISABLED)


static func textured(colors: Array[Color], frequency: float, scale: float, seed: int) -> StandardMaterial3D:
	var m := material(Color.WHITE, 0.94)
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * scale
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = frequency
	noise.fractal_octaves = 5
	noise.fractal_gain = 0.67
	noise.seed = seed
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray(colors)
	ramp.offsets = PackedFloat32Array([0.0, 0.49, 1.0])
	var texture := NoiseTexture2D.new()
	texture.width = 384
	texture.height = 384
	texture.seamless = true
	texture.generate_mipmaps = true
	texture.color_ramp = ramp
	texture.noise = noise
	m.albedo_texture = texture
	return m


static func mesh(parent: Node3D, shape: Mesh, mat: Material, pos := Vector3.ZERO,
		rotation_y := 0.0) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = shape
	node.material_override = mat
	node.position = pos
	node.rotation.y = rotation_y
	parent.add_child(node)
	return node


static func box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material,
		yaw := 0.0) -> MeshInstance3D:
	var geometry := BoxMesh.new()
	geometry.size = size
	return mesh(parent, geometry, mat, pos, yaw)


static func solid(parent: Node3D, pos: Vector3, size: Vector3, yaw := 0.0, collision_layer := 1) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = collision_layer
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collider.shape = shape
	body.add_child(collider)
	body.position = pos
	body.rotation.y = yaw
	parent.add_child(body)
	return body


static func cylinder(parent: Node3D, pos: Vector3, radius: float, height: float,
		mat: Material, top := -1.0, sides := 18) -> MeshInstance3D:
	var shape := CylinderMesh.new()
	shape.bottom_radius = radius
	shape.top_radius = radius if top < 0.0 else top
	shape.height = height
	shape.radial_segments = sides
	shape.rings = 0
	return mesh(parent, shape, mat, pos)


static func tube(parent: Node3D, pos: Vector3, radius: float, length: float, mat: Material) -> void:
	var rings := SurfaceTool.new()
	rings.begin(Mesh.PRIMITIVE_TRIANGLES)
	var inner := radius - 0.055
	for i in range(24):
		var a := float(i) * TAU / 24.0
		var b := float(i+1) * TAU / 24.0
		for rr in [radius, inner]:
			var pts := PackedVector3Array([
				Vector3(cos(a)*rr,sin(a)*rr,-length/2), Vector3(cos(b)*rr,sin(b)*rr,-length/2),
				Vector3(cos(b)*rr,sin(b)*rr,length/2), Vector3(cos(a)*rr,sin(a)*rr,length/2)])
			quad(rings, pts, rr == inner)
		for z in [-length/2, length/2]:
			var pts := PackedVector3Array([
				Vector3(cos(a)*inner,sin(a)*inner,z), Vector3(cos(b)*inner,sin(b)*inner,z),
				Vector3(cos(b)*radius,sin(b)*radius,z),Vector3(cos(a)*radius,sin(a)*radius,z)])
			quad(rings, pts, z < 0)
	rings.generate_normals()
	var instance := mesh(parent, rings.commit(), mat, pos)
	instance.rotation.y = PI / 2.0


static func quad(s: SurfaceTool, pts: PackedVector3Array, flip := false) -> void:
	for i in ([0, 2, 1, 0, 3, 2] if flip else [0, 1, 2, 0, 2, 3]):
		s.add_vertex(pts[i])


static func sphere(radius: float, divisions := 12, rings := 5) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = radius
	s.height = radius*2.0
	s.radial_segments = divisions
	s.rings = rings
	return s


static func instances(parent: Node3D, geometry: Mesh, mat: Material,
		poses: Array[Transform3D], colors: PackedColorArray = PackedColorArray()) -> MultiMeshInstance3D:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = not colors.is_empty()
	if batch.use_colors and mat is StandardMaterial3D:
		mat.vertex_color_use_as_albedo = true
		mat.vertex_color_is_srgb = true
	batch.mesh = geometry
	batch.instance_count = poses.size()
	for i in range(poses.size()):
		batch.set_instance_transform(i, poses[i])
		if batch.use_colors:
			batch.set_instance_color(i, colors[i])
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch
	node.material_override = mat
	parent.add_child(node)
	return node


static func beam(parent: Node3D, a: Vector3, b: Vector3, width: float, mat: Material) -> void:
	var piece := box(parent, (a+b)*0.5, Vector3(width,width,a.distance_to(b)), mat)
	var direction := (b-a).normalized()
	piece.basis = Basis.looking_at(direction, Vector3.FORWARD if absf(direction.y)>0.97 else Vector3.UP)
