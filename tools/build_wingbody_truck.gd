extends SceneTree
## Regenerate the truck GLB with Godot --headless --path game --script res://tools/build_wingbody_truck.gd.

const PropBuilder := preload("res://scripts/map/prop_builder.gd")
const OUTPUT := "res://assets/props/wingbody_truck.glb"
const BODY_LENGTH := 12.7
const BED_START := 2.7
const BED_HEIGHT := 1.25
const ROOF := 3.85
const HALF_WIDTH := 1.25

var paint := Color("#9ab0a1").srgb_to_linear()
var trim := Color("#738d83").srgb_to_linear()
var glass := Color("#527a79").srgb_to_linear()
var glass_glint := Color("#6b9090").srgb_to_linear()
var black := Color("#303b3a").srgb_to_linear()
var rubber := Color("#282b29").srgb_to_linear()
var tread := Color("#383b36").srgb_to_linear()
var steel := Color("#697674").srgb_to_linear()
var alloy := Color("#c4c6ba").srgb_to_linear()
var ivory := Color("#dedcd0").srgb_to_linear()
var panel := Color("#eeece1").srgb_to_linear()
var interior := Color("#bcb7a7").srgb_to_linear()
var timber := Color("#a37d55").srgb_to_linear()
var seam := Color("#7d6248").srgb_to_linear()
var cream := Color("#fff3cd").srgb_to_linear()
var amber := Color("#db9544").srgb_to_linear()
var red := Color("#a7493f").srgb_to_linear()


func _initialize() -> void:
	var model := Node3D.new()
	model.name = "WingBodyTruck"
	var body := PropBuilder.kit()
	_chassis(body)
	_cab(body)
	_cargo(body)
	_mesh(body, model, "TruckBody").position.x = -BODY_LENGTH * 0.5
	for side in [-1, 1]:
		_wing(model, side)
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var error := document.append_from_scene(model, state)
	if error == OK:
		error = document.write_to_filesystem(state, ProjectSettings.globalize_path(OUTPUT))
	model.free()
	if error != OK:
		printerr("Truck GLB export failed: ", error_string(error))
	else:
		print("Exported ", OUTPUT)
	quit(error)


func _mesh(kit: PropBuilder.Kit, parent: Node3D, part_name: String) -> MeshInstance3D:
	var instance := kit.to_instance(parent, part_name)
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.72
	instance.mesh.surface_set_material(0, material)
	return instance


func _chassis(kit: PropBuilder.Kit) -> void:
	for side in [-1, 1]:
		kit.box(Vector3(6.3, 0.77, side * 0.41), Vector3(12.40, 0.32, 0.19), black)
		kit.box(Vector3(5.23, 0.52, side * 0.65), Vector3(2.05, 0.42, 0.57), steel)
		for x in [4.45, 5.99]:
			kit.box(Vector3(x, 0.53, side * 0.66), Vector3(0.11, 0.45, 0.61), black)
		kit.box(Vector3(5.96, 0.43, side * 1.10), Vector3(3.75, 0.15, 0.075), alloy)
		kit.box(Vector3(5.96, 0.67, side * 1.10), Vector3(3.75, 0.085, 0.075), steel)
		for x in [4.24, 7.69]:
			kit.box(Vector3(x, 0.57, side * 1.10), Vector3(0.065, 0.37, 0.08), steel)
		kit.box(Vector3(10.30, 1.01, side * 1.04), Vector3(3.45, 0.13, 0.41), black)
		kit.box(Vector3(12.12, 0.64, side * 1.01), Vector3(0.08, 0.53, 0.44), rubber)
	for x in [1.25, 9.10, 10.30, 11.50]:
		kit.box(Vector3(x, 0.50, 0), Vector3(0.17, 0.17, 1.86), steel)
		for side in [-1, 1]:
			_tire(kit, x, side)


func _tire(kit: PropBuilder.Kit, x: float, side: int) -> void:
	var xf := Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(x, 0.5, 0))
	kit.cylinder(Vector3(0, side * 1.0 - 0.17, 0), 0.476, 0.34, rubber, 24, xf)
	kit.cylinder(Vector3(0, side * 1.0 - 0.115, 0), 0.5, 0.23, tread, 24, xf)
	for segment in 24:
		var theta := TAU * (float(segment) + 0.5) / 24.0
		var radial := Vector3(cos(theta), sin(theta), 0)
		var patch := Transform3D(Basis(Vector3.BACK, theta - PI * 0.5),
			Vector3(x, 0.5, side) + radial * 0.483)
		kit.box(Vector3.ZERO, Vector3(0.062, 0.025, 0.23), rubber, patch)
	var rim_depth := side * 1.177
	kit.cylinder(Vector3(0, rim_depth - 0.022, 0), 0.298, 0.044, steel, 20, xf)
	kit.cylinder(Vector3(0, side * 1.205 - 0.015, 0), 0.211, 0.03, alloy, 20, xf)
	kit.cylinder(Vector3(0, side * 1.228 - 0.018, 0), 0.091, 0.036, steel, 16, xf)
	for bolt in 8:
		var theta := TAU * float(bolt) / 8.0
		kit.cylinder(Vector3(cos(theta) * 0.151, side * 1.229 - 0.011, sin(theta) * 0.151),
			0.019, 0.022, black, 6, xf)


func _cab(kit: PropBuilder.Kit) -> void:
	var silhouette := PackedVector2Array([
		Vector2(0.03, 0.58), Vector2(0.03, 2.39), Vector2(0.17, 2.81), Vector2(0.34, 2.96),
		Vector2(0.49, 3.0), Vector2(2.19, 3.0), Vector2(2.42, 2.88), Vector2(2.5, 2.73),
		Vector2(2.5, 0.67), Vector2(1.83, 0.67), Vector2(1.76, 0.91), Vector2(1.57, 1.08),
		Vector2(1.25, 1.15), Vector2(0.93, 1.08), Vector2(0.74, 0.91), Vector2(0.66, 0.63),
	])
	_profile(kit, silhouette, 1.20, 0.115, Vector2(1.23, 1.87), paint)
	kit.box(Vector3(0.15, 0.71, 0), Vector3(0.30, 0.31, 2.21), black)
	kit.box(Vector3(0.035, 0.80, 0), Vector3(0.09, 0.13, 2.11), steel)
	kit.box(Vector3(0.027, 1.42, 0), Vector3(0.055, 0.62, 1.67), black)
	for y in [1.20, 1.33, 1.46, 1.59]:
		kit.box(Vector3(0.002, y, 0), Vector3(0.010, 0.037, 1.57), steel)
	kit.box(Vector3(-0.017, 0.75, 0), Vector3(0.012, 0.11, 0.40), alloy)
	kit.box(Vector3(-0.006, 1.62, 0), Vector3(0.016, 0.15, 0.15), alloy)

	# The windshield follows the cab's flat lower lip and sloped upper face.
	_quad(kit, Vector3(0.018, 2.10, -0.96), Vector3(0.018, 2.10, 0.96),
		Vector3(0.018, 2.38, 0.96), Vector3(0.018, 2.38, -0.96), Vector3.LEFT, glass)
	_quad(kit, Vector3(0.018, 2.38, -0.96), Vector3(0.018, 2.38, 0.96),
		Vector3(0.137, 2.75, 0.86), Vector3(0.137, 2.75, -0.86), Vector3.LEFT, glass)
	_quad(kit, Vector3(0.114, 2.70, -0.82), Vector3(0.114, 2.70, 0.82),
		Vector3(0.074, 2.56, 0.41), Vector3(0.074, 2.56, -0.86), Vector3.LEFT, glass_glint)
	for side in [-1, 1]:
		var z: float = side * 1.205
		_side_polygon(kit, PackedVector2Array([
			Vector2(0.34, 2.69), Vector2(1.37, 2.69), Vector2(1.55, 2.54),
			Vector2(1.55, 2.08), Vector2(1.32, 1.98), Vector2(0.23, 1.98), Vector2(0.20, 2.35),
		]), z, black)
		_side_polygon(kit, PackedVector2Array([
			Vector2(0.37, 2.65), Vector2(1.35, 2.65), Vector2(1.51, 2.52),
			Vector2(1.51, 2.11), Vector2(1.31, 2.02), Vector2(0.27, 2.02), Vector2(0.24, 2.34),
		]), side * 1.212, glass)
		_side_polygon(kit, PackedVector2Array([
			Vector2(0.38, 2.61), Vector2(1.34, 2.61), Vector2(1.44, 2.52),
			Vector2(0.65, 2.49), Vector2(0.29, 2.26), Vector2(0.29, 2.36),
		]), side * 1.216, glass_glint)
		_fittings(kit, side)
	for z in [-0.55, -0.27, 0.27, 0.55]:
		kit.box(Vector3(1.26, 3.004, z), Vector3(1.38, 0.008, 0.032), trim)


func _fittings(kit: PropBuilder.Kit, side: int) -> void:
	kit.box(Vector3(1.65, 1.76, side * 1.205), Vector3(0.27, 0.062, 0.04), black)
	kit.box(Vector3(1.86, 2.01, side * 1.202), Vector3(0.016, 1.08, 0.014), trim)
	for y in [0.73, 0.86]:
		kit.box(Vector3(2.16, y, side * 1.205), Vector3(0.38, 0.076, 0.06), steel)
	kit.box(Vector3(0.29, 2.40, side * 1.24), Vector3(0.085, 0.053, 0.26), black)
	kit.box(Vector3(0.29, 2.39, side * 1.367), Vector3(0.14, 0.31, 0.125), black)
	kit.box(Vector3(0.365, 2.39, side * 1.367), Vector3(0.016, 0.255, 0.091), alloy)
	kit.box(Vector3(0.035, 1.01, side * 0.97), Vector3(0.075, 0.22, 0.37), black)
	kit.box(Vector3(-0.005, 1.038, side * 0.97), Vector3(0.030, 0.105, 0.28), cream)
	kit.box(Vector3(-0.003, 0.958, side * 0.97), Vector3(0.027, 0.047, 0.28), amber)
	kit.box(Vector3(0.36, 0.98, side * 1.17), Vector3(0.14, 0.07, 0.058), amber)


func _cargo(kit: PropBuilder.Kit) -> void:
	var mid := (BED_START + BODY_LENGTH) * 0.5
	kit.box(Vector3(mid, 1.036, 0), Vector3(10, 0.17, 2.5), steel)
	for board in 12:
		var width := 2.5 / 12.0
		var z := (float(board) + 0.5) * width - HALF_WIDTH
		kit.box(Vector3(mid, 1.184, z), Vector3(10, 0.132, width - 0.003),
			timber.lerp(seam, [0.0, 0.10, 0.055, 0.18][board % 4]))
	kit.box(Vector3(BED_START + 0.067, 2.55, 0), Vector3(0.134, 2.60, 2.50), ivory)
	kit.box(Vector3(BED_START + 0.145, 2.54, 0), Vector3(0.025, 2.35, 2.27), interior)
	# 지붕 용마루는 앞 격벽과 뒤 상부 프레임 사이에만 둔다(끝면이 겹치면 Z파이팅).
	kit.box(Vector3((BED_START + 0.134 + BODY_LENGTH - 0.114) * 0.5, ROOF - 0.06, 0),
		Vector3(BODY_LENGTH - 0.114 - BED_START - 0.134, 0.13, 0.14), steel)
	for side in [-1, 1]:
		kit.box(Vector3(mid, 1.095, side * 1.243), Vector3(9.94, 0.082, 0.025), alloy)
		for x in [3.18, 6.70, 9.10, 12.26]:
			kit.box(Vector3(x, 1.048, side * 1.259), Vector3(0.18, 0.073, 0.028), black)
			kit.box(Vector3(x, 1.048, side * 1.278), Vector3(0.124, 0.04, 0.014), amber)
		kit.box(Vector3(BODY_LENGTH - 0.076, 2.55, side * 1.19), Vector3(0.152, 2.60, 0.12), steel)
		kit.box(Vector3(BODY_LENGTH - 0.055, 2.53, side * 0.598), Vector3(0.105, 2.40, 1.16), ivory)
		kit.box(Vector3(BODY_LENGTH - 0.004, 2.55, side * 0.597), Vector3(0.019, 2.22, 0.97), panel)
		kit.box(Vector3(BODY_LENGTH + 0.017, 2.56, side * 0.22), Vector3(0.046, 2.14, 0.032), steel)
		kit.box(Vector3(BODY_LENGTH + 0.032, 1.53, side * 0.32), Vector3(0.048, 0.038, 0.22), black)
		for y in [1.58, 2.50, 3.40]:
			kit.box(Vector3(BODY_LENGTH + 0.015, y, side * 1.12), Vector3(0.049, 0.077, 0.147), steel)
		kit.box(Vector3(BODY_LENGTH + 0.012, 1.005, side * 0.97), Vector3(0.08, 0.13, 0.39), black)
		kit.box(Vector3(BODY_LENGTH + 0.059, 1.005, side * 0.93), Vector3(0.025, 0.076, 0.20), red)
		kit.box(Vector3(BODY_LENGTH + 0.059, 1.005, side * 1.093), Vector3(0.025, 0.076, 0.090), amber)
		var wing_rotation := Basis(Vector3.RIGHT, -side * deg_to_rad(70.0))
		var attach := Vector3(0, ROOF, 0) + wing_rotation * Vector3(0, -1.45, side * HALF_WIDTH)
		for x in [BED_START + 0.24, BODY_LENGTH - 0.24]:
			_strut(kit, Vector3(x, ROOF - 0.29, side * 1.12), Vector3(x, attach.y, attach.z), steel)
	kit.box(Vector3(BODY_LENGTH - 0.057, 3.789, 0), Vector3(0.114, 0.122, 2.47), steel)
	kit.box(Vector3(BODY_LENGTH - 0.063, 0.48, 0), Vector3(0.137, 0.20, 2.43), steel)
	kit.box(Vector3(BODY_LENGTH + 0.010, 0.49, 0), Vector3(0.025, 0.084, 1.96), alloy)
	kit.box(Vector3(BODY_LENGTH + 0.012, 0.77, 0), Vector3(0.027, 0.115, 0.43), panel)


func _wing(parent: Node3D, side: int) -> void:
	var kit := PropBuilder.kit()
	# Each L-shaped shell keeps its own pivot at the center roof hinge.
	kit.box(Vector3(0, -0.037, side * 0.66), Vector3(9.82, 0.074, 1.18), ivory)
	kit.box(Vector3(0, -1.30, side * 1.213), Vector3(9.82, 2.60, 0.074), panel)
	for y in [-0.135, -2.49]:
		kit.box(Vector3(0, y, side * 1.261), Vector3(9.80, 0.115, 0.035), ivory)
	for x in [-4.86, -2.45, 0.0, 2.45, 4.86]:
		kit.box(Vector3(x, -1.30, side * 1.168), Vector3(0.084, 2.42, 0.04), interior)
		kit.box(Vector3(x, -0.09, side * 0.64), Vector3(0.085, 0.04, 1.14), interior)
	for x in [-4.89, 4.89]:
		kit.box(Vector3(x, -1.30, side * 1.25), Vector3(0.065, 2.56, 0.05), alloy)
	var mesh := _mesh(kit, parent, "WingNorth" if side < 0 else "WingSouth")
	mesh.position = Vector3((BED_START + BODY_LENGTH) * 0.5 - BODY_LENGTH * 0.5, ROOF, 0)
	mesh.rotation.x = -side * deg_to_rad(70.0)


func _strut(kit: PropBuilder.Kit, a: Vector3, b: Vector3, color: Color) -> void:
	var direction := (b - a).normalized()
	var mount := Basis(Vector3.RIGHT, direction, Vector3.RIGHT.cross(direction))
	var piston := a.lerp(b, 0.58)
	kit.cylinder(Vector3.ZERO, 0.042, a.distance_to(piston), color, 8, Transform3D(mount, a))
	kit.cylinder(Vector3.ZERO, 0.025, piston.distance_to(b), alloy, 8, Transform3D(mount, piston))


func _profile(kit: PropBuilder.Kit, points: PackedVector2Array, half_width: float,
		bevel: float, center: Vector2, color: Color) -> void:
	var inset := PackedVector2Array()
	for p in points:
		inset.append(p.move_toward(center, bevel))
	var ccw := not Geometry2D.is_polygon_clockwise(points)
	for side in [-1, 1]:
		_side_polygon(kit, inset, side * half_width, color)
	for i in points.size():
		var j := (i + 1) % points.size()
		var a := points[i]
		var b := points[j]
		var outer := Vector3(b.y - a.y, a.x - b.x, 0).normalized()
		if not ccw:
			outer = -outer
		var left_a := Vector3(a.x, a.y, -half_width + bevel)
		var left_b := Vector3(b.x, b.y, -half_width + bevel)
		var right_a := Vector3(a.x, a.y, half_width - bevel)
		var right_b := Vector3(b.x, b.y, half_width - bevel)
		_quad(kit, left_a, left_b, right_b, right_a, outer, color)
		_quad(kit, left_a, left_b, Vector3(inset[j].x, inset[j].y, -half_width),
			Vector3(inset[i].x, inset[i].y, -half_width), outer + Vector3.FORWARD, color)
		_quad(kit, right_a, right_b, Vector3(inset[j].x, inset[j].y, half_width),
			Vector3(inset[i].x, inset[i].y, half_width), outer + Vector3.BACK, color)


func _side_polygon(kit: PropBuilder.Kit, points: PackedVector2Array, z: float, color: Color) -> void:
	var indices := Geometry2D.triangulate_polygon(points)
	for i in range(0, indices.size(), 3):
		var pts := PackedVector3Array()
		for j in 3:
			var p := points[indices[i + j]]
			pts.append(Vector3(p.x, p.y, z))
		var normal := Vector3.BACK if z > 0.0 else Vector3.FORWARD
		if (pts[2] - pts[0]).cross(pts[1] - pts[0]).dot(normal) < 0:
			var second := pts[1]
			pts[1] = pts[2]
			pts[2] = second
		for p in pts:
			kit.st.set_color(color)
			kit.st.set_normal(normal)
			kit.st.add_vertex(p)


func _quad(kit: PropBuilder.Kit, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		facing: Vector3, color: Color) -> void:
	var normal := (c - a).cross(b - a).normalized()
	if normal.dot(facing) < 0:
		kit._quad(a, d, c, b, -normal, color)
	else:
		kit._quad(a, b, c, d, normal, color)
