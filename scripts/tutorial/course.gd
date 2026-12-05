extends RefCounted

const AMBER := Color("#ffd069")
const CYAN := Color("#81ddd2")
const WHITE := Color("#f4ead5")
const STEEL := Color("#485b65")
const ASPHALT := Color("#303c44")
const TRAINING_GROUND := Rect2(-12, -35, 78, 52)
const UNLOAD_CENTER := Vector2(52.0, -16.7)
const UNLOAD_SIZE := Vector2(3.4, 2.8)
const UNLOAD_BAY := Rect2(UNLOAD_CENTER - UNLOAD_SIZE * 0.5, UNLOAD_SIZE)
const PARK_CENTER := Vector2(55.5, -23.0)
const PARK_SIZE := Vector2(2.6, 5.4)
const PARK_BAY := Rect2(PARK_CENTER - PARK_SIZE * 0.5, PARK_SIZE)
const PARK_STOP_TOLERANCE := 0.42
const PARK_BODY_HALF_WIDTH := 0.78
const PARK_BODY_BACK := -2.05
const PARK_FORK_FRONT := 1.55


static func build(course: Node3D) -> Node3D:
	var ground_center := TRAINING_GROUND.get_center()
	box(course, Vector3(ground_center.x, -0.25, ground_center.y),
		Vector3(TRAINING_GROUND.size.x, 0.5, TRAINING_GROUND.size.y), ASPHALT, Contracts.LAYER_DRIVE)
	box(course, Vector3(1.8, 0.014, 0), Vector3(4.2, 0.018, 3.5), Color("#526d68"))
	sign_at(course, "시작", Vector3(1.8, 2.6, -3.5))
	for x in range(4, 47, 3):
		stripe(course, Vector3(x, 0.026, 0), Vector3(x + 1.2, 0.026, 0), WHITE, 0.09)
	for side: int in [-1, 1]:
		var z := 2.8 * float(side)
		stripe(course, Vector3(3, 0.026, z), Vector3(46, 0.026, z), WHITE, 0.09)
		box(course, Vector3(12, 1.1, 4.5 * side), Vector3(14, 2.2, 2.4), STEEL, Contracts.LAYER_BUILDING)
		box(course, Vector3(34.25, 1.1, 4.5 * side), Vector3(22.5, 2.2, 2.4), STEEL, Contracts.LAYER_BUILDING)
		var radius := 6.0 + z
		var previous := Vector3(46, 0.026, z)
		for part in range(1, 13):
			var angle := PI * 0.5 * part / 12.0
			var next := Vector3(46 + radius * sin(angle), 0.026, -6 + radius * cos(angle))
			stripe(course, previous, next, WHITE, 0.09)
			previous = next
		stripe(course, previous, Vector3(previous.x, 0.026, -17.8), WHITE, 0.09)
	for x in [14.7, 19.5, 43.5]:
		stripe(course, Vector3(x, 0.035, -2.65), Vector3(x, 0.035, 2.65), AMBER, 0.14)
	for index in range(8):
		box(course, Vector3(22, 0.032, -3.5 + index), Vector3(1.8, 0.014, 0.42), WHITE)
	sign_at(course, "보행자 통로", Vector3(22, 2.7, -3.35))
	var unload := Node3D.new()
	unload.name = "UnloadMarkings"
	course.add_child(unload)
	unload.position = Vector3(UNLOAD_CENTER.x, 0, UNLOAD_CENTER.y)
	box(unload, Vector3(0, 0.013, 0), Vector3(UNLOAD_SIZE.x, 0.02, UNLOAD_SIZE.y), Color("#2c4c4f"))
	_outline_bay(unload, UNLOAD_SIZE, CYAN)
	return _build_parking_bay(course)


static func minimap_zones() -> Array[Dictionary]:
	var track := PackedVector2Array([Vector2(1.8, 0), Vector2(46, 0)])
	for part in range(1, 7):
		var angle := PI * 0.5 * part / 6.0
		track.append(Vector2(46 + 6.0 * sin(angle), -6 + 6.0 * cos(angle)))
	track.append(UNLOAD_CENTER)
	return [
		{"rect": TRAINING_GROUND, "color": ASPHALT},
		{"rect": TRAINING_GROUND, "polyline": track},
		{"rect": UNLOAD_BAY, "color": CYAN},
		{"rect": PARK_BAY, "color": CYAN},
	]


static func _build_parking_bay(course: Node3D) -> Node3D:
	var bay := Node3D.new()
	bay.name = "ParkingBay"
	bay.position = Vector3(PARK_CENTER.x, 0, PARK_CENTER.y)
	course.add_child(bay)
	var half := PARK_SIZE * 0.5
	box(bay, Vector3(0, 0.013, 0), Vector3(PARK_SIZE.x, 0.02, PARK_SIZE.y), Color("#2c4c4f"))
	_outline_bay(bay, PARK_SIZE, CYAN)
	stripe(bay, Vector3(-half.x + 0.10, 0.037, 0), Vector3(half.x - 0.10, 0.037, 0), AMBER, 0.20)

	var arrow_tip := Vector3(0, 0.034, half.y + 0.38)
	stripe(bay, arrow_tip + Vector3(0, 0, 1.5), arrow_tip, CYAN, 0.14)
	for side in [-1, 1]:
		stripe(bay, arrow_tip + Vector3(side * 0.40, 0, 0.52), arrow_tip, CYAN, 0.14)
	var label := sign_at(bay, "P  주차", Vector3(0, 0.054, -half.y + 0.68))
	label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	label.rotation.x = -PI * 0.5
	label.modulate = CYAN
	label.pixel_size = 0.010
	return bay


static func _outline_bay(bay: Node3D, size: Vector2, color: Color) -> void:
	var half := size * 0.5
	var corners := [
		Vector3(-half.x, 0.034, half.y), Vector3(-half.x, 0.034, -half.y),
		Vector3(half.x, 0.034, -half.y), Vector3(half.x, 0.034, half.y),
	]
	for i in corners.size():
		stripe(bay, corners[i], corners[(i + 1) % corners.size()], color, 0.14)


static func parking_pose_aligned(pose: Transform3D) -> bool:
	# 차량 원점은 앞차축 중심이다. 선 정렬과 차체·포크의 안쪽 배치를 함께 검사한다.
	if absf(pose.origin.z - PARK_CENTER.y) > PARK_STOP_TOLERANCE \
			or pose.basis.z.dot(Vector3.FORWARD) <= 0.9:
		return false
	for x in [-PARK_BODY_HALF_WIDTH, PARK_BODY_HALF_WIDTH]:
		for z in [PARK_BODY_BACK, PARK_FORK_FRONT]:
			var corner := pose * Vector3(x, 0.0, z)
			if not PARK_BAY.has_point(Vector2(corner.x, corner.z)):
				return false
	return true


static func box(parent: Node3D, center: Vector3, size: Vector3, color: Color, layer := 0) -> Node3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.9
	mesh.material = mat
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	if layer == 0:
		visual.position = center
		parent.add_child(visual)
		return visual
	var body := StaticBody3D.new()
	body.collision_layer = layer
	body.collision_mask = 0
	body.position = center
	body.add_child(visual)
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	parent.add_child(body)
	return body


static func stripe(parent: Node3D, first: Vector3, last: Vector3, color: Color, width: float) -> void:
	var length := first.distance_to(last)
	var line := box(parent, (first + last) * 0.5, Vector3(width, 0.012, length), color)
	line.rotation.y = atan2(last.x - first.x, last.z - first.z)


static func sign_at(parent: Node3D, caption: String, center: Vector3) -> Label3D:
	var sign := Label3D.new()
	sign.text = caption
	sign.font = preload("res://scripts/ui/ui_kit.gd").ui_font(true)
	sign.font_size = 52
	sign.outline_size = 11
	sign.modulate = AMBER
	sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sign.position = center
	parent.add_child(sign)
	return sign
