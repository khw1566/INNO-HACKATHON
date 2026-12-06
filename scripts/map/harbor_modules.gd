@tool
extends RefCounted
## 부두의 컨테이너, 토목 모듈, 검문소 소품을 생성한다. Y-up, 1 unit = 1 m.
## 컨테이너 리브와 프레임은 MX-22 site-prototype/scripts/buildings/building_utility.gd의 B21 구조를 참고했다.

const Props := preload("res://scripts/map/prop_builder.gd")
const Marks := preload("res://scripts/map/floor_markings.gd")
const BUILDINGS := 1 << 8
const GROUND := (1 << 0) | (1 << 6)
const STEEL := Color("#52616a")
const DARK := Color("#30383d")
const OFF_WHITE := Color("#f2efe4")
const YELLOW := Color("#e6ad3e")
const CONCRETE := Color("#bdb7a7")
const BINS := Color("#a49b87")
const CONTAINER_WIDTH := 2.438
const CONTAINER_HEIGHT := 2.591
const CONTAINER_SHORT := 6.058
const CONTAINER_LONG := 12.192
const CONTAINER_PAINT := [Color("#b66b55"), Color("#4d6d86"), Color("#77836a"), Color("#b9ab8a")]
const SURFACE := preload("res://assets/map/harbor_surface.gdshader")
const CONCRETE_ALBEDO := preload("res://assets/map/harbor_textures/concrete_albedo.png")
const STEEL_ALBEDO := preload("res://assets/map/harbor_textures/painted_steel_albedo.png")
static var _concrete_material: ShaderMaterial
static var _steel_material: ShaderMaterial


## +Z에 화물 도어를 둔다. 원점은 바닥 중심이며 물리 상자는 외곽 치수와 같다.
static func container(
	parent: Node3D, at: Vector3, long: bool, paint: Color, solid := true, yaw := 0.0
) -> Node3D:
	var length := CONTAINER_LONG if long else CONTAINER_SHORT
	var width := CONTAINER_WIDTH
	var height := CONTAINER_HEIGHT
	var center := Vector3(0, height * 0.5, 0)
	var root := node_at(parent, "Container40" if long else "Container20", at, yaw)
	var kit := Props.kit()
	kit.box(center, Vector3(width - 0.06, height - 0.06, length - 0.06), paint.darkened(0.11))
	var frame := paint.darkened(0.26)
	for x in [-width * 0.5 + 0.052, width * 0.5 - 0.052]:
		for y in [0.08, height - 0.08]:
			kit.box(Vector3(x, y, 0), Vector3(0.104, 0.16, length), frame)
		for end in [-1.0, 1.0]:
			kit.box(Vector3(x, center.y, end * (length * 0.5 - 0.06)), Vector3(0.104, height, 0.12), frame)
			for y in [0.08, height - 0.08]:
				kit.box(Vector3(x, y, end * (length * 0.5 - 0.068)), Vector3(0.104, 0.16, 0.136), STEEL)
	for step in range(1, roundi(length / 0.27)):
		var z := -length * 0.5 + step * 0.27
		if absf(z) < length * 0.5 - 0.20:
			for x in [-width * 0.5 + 0.022, width * 0.5 - 0.022]:
				kit.box(Vector3(x, center.y, z), Vector3(0.044, height - 0.29, 0.075), paint)
	for end in [-1.0, 1.0]:
		var z: float = end * (length * 0.5 - 0.031)
		for y in [0.08, height - 0.08]:
			kit.box(Vector3(0, y, z), Vector3(width - 0.20, 0.16, 0.062), frame)
	for x in [-0.59, 0.59]:
		kit.box(Vector3(x, center.y, length * 0.5 - 0.021), Vector3(1.128, height - 0.34, 0.042), paint)
		for offset in [-0.30, 0.30]:
			var lock_x: float = x + offset
			kit.cylinder(Vector3(lock_x, 0.35, length * 0.5 + 0.012), 0.023, height - 0.70, STEEL, 6)
			kit.box(Vector3(lock_x + 0.073, 0.95, length * 0.5 + 0.012), Vector3(0.15, 0.045, 0.05), STEEL)
	kit.to_instance(root, "PaintedSteel").material_override = textured_surface(false)
	if solid:
		Props.static_boxes(root, "ShellCollision", BUILDINGS, [[center, Vector3(width, height, length)]])
	return root


## 각 세로 열에는 한 개의 충돌 상자만 둔다.
static func container_row(
	parent: Node3D, at: Vector3, tiers: PackedInt32Array, long: bool, color_offset := 0
) -> Node3D:
	var root := node_at(parent, "ContainerRow", at)
	var spacing := CONTAINER_WIDTH + 0.15
	var length := CONTAINER_LONG if long else CONTAINER_SHORT
	var boxes: Array = []
	for column in tiers.size():
		var height := clampi(tiers[column], 0, 3)
		if height == 0:
			continue
		var x := column * spacing
		for tier in height:
			var paint: Color = CONTAINER_PAINT[posmod(column + tier + color_offset, CONTAINER_PAINT.size())]
			container(root, Vector3(x, tier * CONTAINER_HEIGHT, 0), long, paint, false)
		var stack_height := CONTAINER_HEIGHT * height
		boxes.append([Vector3(x, stack_height * 0.5, 0), Vector3(CONTAINER_WIDTH, stack_height, length)])
	if not boxes.is_empty():
		Props.static_boxes(root, "StackCollision", BUILDINGS, boxes)
	return root


## -X 쪽이 물이다. 상판의 Y=0과 collision layer는 기존 맵 도로에 맞춘다.
static func quay(parent: Node3D, at: Vector3, size: Vector2) -> Node3D:
	var root := node_at(parent, "Quay", at)
	var kit := Props.kit()
	var deck := Vector3(size.x, 1.4, size.y)
	var center := Vector3(0, -0.7, 0)
	kit.box(center, deck, CONCRETE)
	kit.box(Vector3(-size.x * 0.5 + 0.20, -0.10, 0), Vector3(0.40, 0.20, size.y), OFF_WHITE)
	var boxes: Array = [[center, deck]]
	for i in range(1, floori(size.y / 6.0) + 1):
		var z := -size.y * 0.5 + i * size.y / float(floori(size.y / 6.0) + 1)
		var waterside := -size.x * 0.5
		kit.box(Vector3(waterside - 0.12, -0.65, z), Vector3(0.28, 0.82, 1.45), DARK)
		kit.cylinder(Vector3(waterside + 0.60, 0, z), 0.18, 0.38, YELLOW)
		kit.cylinder(Vector3(waterside + 0.60, 0.35, z), 0.25, 0.11, YELLOW)
		boxes.append([Vector3(waterside + 0.60, 0.22, z), Vector3(0.50, 0.44, 0.50)])
	var visual := kit.to_instance(root, "DeckAndFenders")
	visual.layers |= Marks.RECEIVER_LAYER
	visual.material_override = textured_surface(true)
	Props.static_boxes(root, "QuayCollision", GROUND, boxes)
	return root


static func water(parent: Node3D, at: Vector3, size: Vector2) -> Node3D:
	var surface := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = size
	var material := ShaderMaterial.new()
	material.shader = preload("res://assets/map/harbor_water.gdshader")
	surface.mesh = plane
	surface.material_override = material
	surface.name = "HarborWater"
	surface.position = at
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(surface)
	return surface


## 진입구는 +Z 방향. 칸마다 측벽을 공유한다.
static func aggregate_bays(parent: Node3D, at: Vector3, count: int, width := 5.0, depth := 6.0) -> Node3D:
	var root := node_at(parent, "AggregateBays", at)
	var kit := Props.kit()
	var boxes: Array = []
	var back_size := Vector3(width * count + 0.28, 1.2, 0.28)
	var back_center := Vector3(0, 0.6, -depth * 0.5)
	kit.box(back_center, back_size, BINS)
	boxes.append([back_center, back_size])
	for i in count + 1:
		var x := (i - count * 0.5) * width
		var center := Vector3(x, 0.6, 0)
		var size := Vector3(0.28, 1.2, depth)
		kit.box(center, size, BINS)
		kit.box(center + Vector3(0, 0.59, 0), Vector3(0.36, 0.10, depth), CONCRETE)
		kit.box(center + Vector3(0, 0, depth * 0.5 - 0.015), Vector3(0.31, 1.16, 0.05), YELLOW)
		boxes.append([center, size])
	kit.to_instance(root, "RetainingWalls").material_override = textured_surface(true)
	Props.static_boxes(root, "BaysCollision", BUILDINGS, boxes)
	return root


static func gate_arm(parent: Node3D, at: Vector3, length := 4.2, raised := false) -> Node3D:
	var root := node_at(parent, "GateBarrier", at)
	var kit := Props.kit()
	kit.box(Vector3(0, 0.47, 0), Vector3(0.42, 0.94, 0.45), YELLOW)
	kit.box(Vector3(0, 0.91, 0), Vector3(0.44, 0.10, 0.47), DARK)
	kit.to_instance(root, "BarrierPost")
	Props.static_boxes(root, "PostCollision", BUILDINGS, [[Vector3(0, 0.47, 0), Vector3(0.42, 0.94, 0.45)]])
	var hinge := node_at(root, "ArmPivot", Vector3(0.15, 0.90, 0))
	var arm := Props.kit()
	var segment_count := maxi(3, ceili(length / 0.42))
	var segment_length := length / segment_count
	for i in segment_count:
		var paint := OFF_WHITE if i % 2 == 0 else Color("#c44736")
		arm.box(Vector3((i + 0.5) * segment_length, 0, 0), Vector3(segment_length, 0.13, 0.09), paint)
	arm.to_instance(hinge, "ReflectiveArm")
	var blocker := AnimatableBody3D.new()
	blocker.name = "ArmCollision"
	blocker.collision_layer = BUILDINGS
	blocker.collision_mask = 0
	var shape := BoxShape3D.new()
	shape.size = Vector3(length, 0.13, 0.09)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position.x = length * 0.5
	blocker.add_child(collision)
	hinge.add_child(blocker)
	hinge.rotation_degrees.z = 84.0 if raised else 0.0
	return root


static func gate_canopy(parent: Node3D, at: Vector3) -> Node3D:
	var root := node_at(parent, "GateCanopy", at)
	var kit := Props.kit()
	var boxes: Array = []
	for x in [-5.50, 0.0, 5.50]:
		var center := Vector3(x, 2.75, 0)
		var size := Vector3(0.40, 5.50, 0.55)
		kit.box(center, size, Color("#ded6c5"))
		boxes.append([center, size])
	kit.box(Vector3(0, 5.62, 0), Vector3(12.0, 0.32, 4.2), STEEL)
	for x in [-2.75, 2.75]:
		kit.box(Vector3(x, 5.16, 1.54), Vector3(0.68, 0.46, 0.17), DARK)
	kit.box(Vector3(-2.75, 5.16, 1.64), Vector3(0.26, 0.19, 0.033), Color("#4dac72"))
	kit.box(Vector3(2.75, 5.16, 1.64), Vector3(0.26, 0.19, 0.033), Color("#c44d3e"))
	kit.to_instance(root, "RoofAndSignals").material_override = textured_surface(false)
	Props.static_boxes(root, "CanopyCollision", BUILDINGS, boxes)
	return root


static func warehouse_dock(parent: Node3D, at: Vector3, width := 8.0) -> Node3D:
	var root := node_at(parent, "WarehouseDock", at)
	var kit := Props.kit()
	var center := Vector3(0, 0.55, 0)
	var size := Vector3(width, 1.10, 3.20)
	kit.box(center, size, CONCRETE)
	for x in [-width * 0.32, width * 0.32]:
		kit.box(Vector3(x, 0.83, 1.63), Vector3(0.32, 0.42, 0.15), DARK)
	kit.box(Vector3(0, 1.082, 1.57), Vector3(width, 0.035, 0.075), YELLOW)
	kit.to_instance(root, "LoadingPlatform").material_override = textured_surface(true)
	Props.static_boxes(root, "DockCollision", GROUND, [[center, size]])
	return root


static func junction_marks(parent: Node3D, center: Vector2) -> void:
	var marks := Marks.new()
	var yellow := Props.color("lane_yellow")
	var white := Props.color("lane_white")
	var green := Props.color("walk_green")
	for x in range(-6, 6):
		var stripe_center := center + Vector2(x + 0.50, 5.2)
		marks.flat(stripe_center - Vector2(0.30, 1.10), stripe_center + Vector2(0.30, 1.10), white)
	marks.strip(center + Vector2(-8, 7.1), center + Vector2(8, 7.1), 1.25, green)
	for x in range(-4, 5):
		marks.strip(center + Vector2(x - 1.8, 1.8), center + Vector2(x + 1.8, -1.8), 0.10, yellow)
	marks.strip(center + Vector2(-6, 1.8), center + Vector2(6, 1.8), 0.12, yellow)
	marks.strip(center + Vector2(-6, -1.8), center + Vector2(6, -1.8), 0.12, yellow)
	marks.attach(parent, "JunctionMarkings", 0.0)


static func node_at(parent: Node3D, label: String, at: Vector3, yaw := 0.0) -> Node3D:
	var node := Node3D.new()
	node.name = label
	node.position = at
	node.rotation_degrees.y = yaw
	parent.add_child(node, true)
	return node


static func textured_surface(concrete: bool) -> ShaderMaterial:
	if concrete:
		if _concrete_material == null:
			_concrete_material = _surface_material(CONCRETE_ALBEDO, 3.8, 0.58, 0.90)
		return _concrete_material
	if _steel_material == null:
		_steel_material = _surface_material(STEEL_ALBEDO, 2.0, 0.38, 0.73)
	return _steel_material


static func _surface_material(texture: Texture2D, tile: float, strength: float, roughness: float) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = SURFACE
	material.set_shader_parameter("detail_albedo", texture)
	material.set_shader_parameter("meters_per_tile", tile)
	material.set_shader_parameter("detail_strength", strength)
	material.set_shader_parameter("surface_roughness", roughness)
	return material


## 실시간 카메라 없이 교차로용 볼록거울의 형상을 구현한다.
static func corner_mirror(parent: Node3D, at: Vector3, yaw := 0.0) -> Node3D:
	var root := node_at(parent, "CornerMirror", at, yaw)
	var kit := Props.kit()
	kit.cylinder(Vector3.ZERO, 0.038, 2.4, STEEL)
	var disk := Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 2.30, 0.05))
	kit.cylinder(Vector3.ZERO, 0.38, 0.055, Color("#b95d35"), 20, disk)
	kit.cylinder(Vector3(0, 0.056, 0), 0.34, 0.029, Color("#819da9"), 20, disk)
	kit.cylinder(Vector3(0, 0.086, 0), 0.24, 0.016, Color("#a6bdc3"), 20, disk)
	kit.to_instance(root, "MirrorAndPole")
	return root
