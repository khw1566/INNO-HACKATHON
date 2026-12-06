extends Node3D
## 작업 차량의 저속 순환로와 견인차 연결을 표현한다. 플레이어가 가까우면 양보한다.

const Vehicles := preload("res://scripts/map/harbor_vehicles.gd")
const Modules := preload("res://scripts/map/harbor_modules.gd")
const Props := preload("res://scripts/map/prop_builder.gd")
const Pallet := preload("res://scripts/map/pallet_builder.gd")
const Forklift := preload("res://assets/forklift/forklift.tscn")
const Excavator := preload("res://excavator/assets/mx22-modules.glb")
const TRAFFIC_LAYER := 1 << 12

class TrafficUnit:
	var body: AnimatableBody3D
	var shape: BoxShape3D
	var query_shape: BoxShape3D
	var center: Vector3
	var tow_point := Vector3.ZERO
	var coupling := Vector3.ZERO
	var wheel_rig: Node3D

class TrafficRoute:
	var path: Curve3D
	var meters := 0.0
	var speed := 0.0
	var units: Array[TrafficUnit] = []

var _routes: Array[TrafficRoute] = []
var _working_arms: Array[Array] = []
var _work_time := 0.0


func populate(truck_loop: Array) -> void:
	var perimeter := _loop(truck_loop, 11.0)
	for i in 2:
		var tractor := _vehicle("terminal_tractor")
		tractor.tow_point = tractor.body.get_node("TerminalTractor/FifthWheel").position
		var trailer := _vehicle("container_chassis")
		trailer.coupling = trailer.body.get_node("ContainerChassis/Kingpin").position
		Modules.container(trailer.body, Vector3(0, 1.43, 0), true, Modules.CONTAINER_PAINT[i], false)
		trailer.shape.size.y = 4.0
		trailer.center.y = 2.0
		(trailer.body.get_node("BodyShape") as CollisionShape3D).position = trailer.center
		trailer.query_shape.size = trailer.shape.size + Vector3(0.75, 0.0, 1.7)
		_route(perimeter, 4.4 + i * 0.2, 64.0 + i * 235.0, [tractor, trailer])

	var tug := _vehicle("terminal_tractor")
	tug.tow_point = tug.body.get_node("TerminalTractor/RearTow").position
	var cart_one := _loaded_cart()
	var cart_two := _loaded_cart()
	_route(_loop([
		Vector2(35, 110), Vector2(110, 110), Vector2(132, 116), Vector2(177, 116),
		Vector2(185, 129), Vector2(174, 136), Vector2(153, 138), Vector2(132, 134),
		Vector2(109, 119), Vector2(38, 119),
	], 5.2), 2.5, 63.0, [tug, cart_one, cart_two])
	var electric := _vehicle("electric_cart")
	_route(_loop([
		Vector2(224, 112), Vector2(241, 112), Vector2(247, 125), Vector2(240, 141),
		Vector2(207, 141), Vector2(204, 135), Vector2(217, 127),
	], 4.1), 3.2, 35.0, [electric])

	_route(_loop([
		Vector2(33, 72), Vector2(188, 72), Vector2(191, 78),
		Vector2(50, 78), Vector2(33, 78),
	], 4.1), 2.0, 77.0, [_forklift(true)])
	_route(_loop([
		Vector2(223, 58), Vector2(244, 58), Vector2(244, 68), Vector2(226, 68),
	], 3.4), 1.8, 18.0, [_forklift(false)])
	_route(_loop([
		Vector2(82, 138), Vector2(91, 138), Vector2(91, 152), Vector2(80, 152),
	], 2.5), 1.6, 6.0, [_forklift(true)])
	_add_excavator(Vector3(42, 0, 156), 0.0, 0.0)
	_add_excavator(Vector3(56, 0, 156), 0.0, 2.25)


func _physics_process(delta: float) -> void:
	var space := get_world_3d().direct_space_state
	for route in _routes:
		var next := route.meters + route.speed * delta
		var poses := _poses(route, next)
		if _is_blocked(route, poses, space):
			continue
		route.meters = next
		_apply_poses(route, poses)
	_work_time += delta
	_pose_excavators()


func replay_distances() -> Array:
	var distances: Array = []
	for route in _routes:
		distances.append(snappedf(route.meters, 0.001))
	return distances


func apply_replay_distances(distances: Array, seconds: float) -> void:
	if distances.size() != _routes.size():
		return
	for i in _routes.size():
		var route := _routes[i]
		route.meters = float(distances[i])
		_apply_poses(route, _poses(route, route.meters))
	_work_time = seconds
	_pose_excavators()


func _apply_poses(route: TrafficRoute, poses: Array[Transform3D]) -> void:
	for i in route.units.size():
		var unit := route.units[i]
		unit.body.transform = poses[i]
		if unit.wheel_rig:
			unit.wheel_rig.call("pose_wheels", 0.0, route.meters)


func _pose_excavators() -> void:
	for rig in _working_arms:
		var motion := _work_time * 0.68 + float(rig[4])
		rig[0].rotation.y = sin(motion) * 0.40
		rig[1].rotation_degrees.x = 30.0 + cos(motion) * 10.0
		rig[2].rotation_degrees.x = -76.0 + sin(motion + 0.5) * 14.0
		rig[3].rotation_degrees.x = 65.0 - sin(motion + 0.5) * 22.0


func _route(path: Curve3D, speed: float, start: float, units: Array[TrafficUnit]) -> void:
	var route := TrafficRoute.new()
	route.path = path
	route.speed = speed
	route.meters = fposmod(start, path.get_baked_length())
	route.units = units
	var poses := _poses(route, route.meters)
	for i in units.size():
		units[i].body.transform = poses[i]
		add_child(units[i].body, true)
	_routes.append(route)


func _poses(route: TrafficRoute, at: float) -> Array[Transform3D]:
	var length := route.path.get_baked_length()
	var previous := _sample(route.path, at - 0.32, length)
	var center := _sample(route.path, at, length)
	var ahead := _sample(route.path, at + 0.32, length)
	var poses: Array[Transform3D] = [Transform3D(Basis.looking_at(ahead - previous, Vector3.UP, true), center)]
	var back := 0.0
	for i in range(1, route.units.size()):
		var tractor := route.units[i - 1]
		var trailer := route.units[i]
		var hitch := poses[i - 1] * tractor.tow_point
		back += absf(tractor.tow_point.z) + trailer.coupling.z
		var rear := _sample(route.path, at - back, length)
		var direction := Vector3(hitch.x - rear.x, 0, hitch.z - rear.z)
		var basis := Basis.looking_at(direction, Vector3.UP, true)
		var origin := hitch - basis * trailer.coupling
		origin.y = 0.0
		poses.append(Transform3D(basis, origin))
	return poses


func _is_blocked(route: TrafficRoute, poses: Array[Transform3D], space: PhysicsDirectSpaceState3D) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	var own_bodies: Array[RID] = []
	for unit in route.units:
		own_bodies.append(unit.body.get_rid())
	query.exclude = own_bodies
	for i in route.units.size():
		var unit := route.units[i]
		query.shape = unit.query_shape
		query.collision_mask = Contracts.LAYER_FORKLIFT
		query.transform = poses[i].translated_local(unit.center)
		if not space.intersect_shape(query, 1).is_empty():
			return true
		query.shape = unit.shape
		query.collision_mask = TRAFFIC_LAYER
		if not space.intersect_shape(query, 1).is_empty():
			return true
	return false


func _vehicle(asset: String) -> TrafficUnit:
	var body := AnimatableBody3D.new()
	body.name = asset.to_pascal_case()
	var art := Vehicles.add_visual(body, asset, Vector3.ZERO)
	var bounds := Props.aabb_of(art)
	return _make_unit(body, bounds.get_center(), bounds.size)


func _make_unit(body: AnimatableBody3D, center: Vector3, size: Vector3) -> TrafficUnit:
	body.collision_layer = Contracts.LAYER_BUILDING | TRAFFIC_LAYER
	body.collision_mask = 0
	body.sync_to_physics = false
	var unit := TrafficUnit.new()
	unit.body = body
	unit.center = center
	unit.shape = BoxShape3D.new()
	unit.shape.size = size
	unit.query_shape = BoxShape3D.new()
	unit.query_shape.size = size + Vector3(0.75, 0.0, 1.7)
	var collider := CollisionShape3D.new()
	collider.name = "BodyShape"
	collider.position = center
	collider.shape = unit.shape
	body.add_child(collider)
	return unit


func _loaded_cart() -> TrafficUnit:
	var unit := _vehicle("flatbed_cart")
	unit.tow_point = unit.body.get_node("FlatbedCart/RearTow").position
	unit.coupling = unit.body.get_node("FlatbedCart/TowEye").position
	Pallet.place_static_visual(unit.body, "CartCargo", "boxes", Transform3D(Basis.IDENTITY, Vector3(0, 0.66, -0.24)))
	return unit


func _forklift(loaded: bool) -> TrafficUnit:
	var body := AnimatableBody3D.new()
	body.name = "WorkForklift"
	var rig := Forklift.instantiate() as Node3D
	body.add_child(rig)
	var unit := _make_unit(body, Vector3(0, 1.17, 0.37), Vector3(1.28, 2.34, 3.80))
	unit.wheel_rig = rig
	rig.call_deferred("pose_mechanisms", 0.14 if loaded else 0.04, 0.0, 0.0)
	if loaded:
		Pallet.place_static_visual(body, "ForkCargo", "boxes", Transform3D(Basis.IDENTITY, Vector3(0, 0.28, 1.26)))
	return unit


func _add_excavator(at: Vector3, heading: float, phase: float) -> void:
	var root := Modules.node_at(self, "MX22", at, heading)
	var library := Excavator.instantiate()
	for part in ["lower", "track_l", "track_r"]:
		_move_part(library, part, root)
	var cab := Modules.node_at(root, "Slew", Vector3.ZERO)
	_move_part(library, "upper", cab)
	var boom := Modules.node_at(cab, "BoomPivot", Vector3(0, 1.070, -0.675))
	_move_part(library, "boom", boom)
	var stick := Modules.node_at(boom, "StickPivot", Vector3(0, 0, -2.20))
	_move_part(library, "stick", stick)
	var bucket := Modules.node_at(stick, "BucketPivot", Vector3(0, 0, -1.50))
	_move_part(library, "bucket", bucket)
	library.free()
	Props.use_vertex_colors(root)
	Props.static_boxes(root, "ChassisCollision", Contracts.LAYER_BUILDING, [
		[Vector3(0, 0.65, 0), Vector3(2.05, 1.30, 2.55)],
	])
	_working_arms.append([cab, boom, stick, bucket, phase])


func _move_part(library: Node, label: String, parent: Node3D) -> void:
	var part := library.get_node(label)
	part.owner = null
	part.reparent(parent, false)


static func _sample(path: Curve3D, at: float, length: float) -> Vector3:
	return path.sample_baked(fposmod(at, length), true)


## 각 교차로를 2차 베지어로 둥글게 만들어 차량이 일정한 호를 그리며 돈다.
static func _loop(corners: Array, radius: float) -> Curve3D:
	var smooth: Array[Vector3] = []
	for i in corners.size():
		var pivot: Vector2 = corners[i]
		var prev: Vector2 = corners[posmod(i - 1, corners.size())]
		var next: Vector2 = corners[(i + 1) % corners.size()]
		var before := pivot.move_toward(prev, minf(radius, pivot.distance_to(prev) * 0.42))
		var after := pivot.move_toward(next, minf(radius, pivot.distance_to(next) * 0.42))
		for step in range(9):
			var t := float(step) / 8.0
			var point := before.lerp(pivot, t).lerp(pivot.lerp(after, t), t)
			smooth.append(Vector3(point.x, 0, point.y))
	var curve := Curve3D.new()
	curve.bake_interval = 0.45
	for point in smooth:
		curve.add_point(point)
	curve.add_point(smooth.front())
	return curve
