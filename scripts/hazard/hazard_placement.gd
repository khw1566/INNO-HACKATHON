class_name HazardPlacement
extends RefCounted


static func crossing(path: Path3D, vehicle: Dictionary, lead: float) -> Dictionary:
	var pts := NpcSpawner.path_points(path)
	var length := NpcSpawner._polyline_length(pts)
	if length < 0.5:
		return {}
	var forward := travel_direction(vehicle)
	var origin: Vector3 = vehicle.get("pos", pts[0])
	var aim := origin + forward * lead
	var best := INF
	var offset := 0.0
	var center := 0.0
	for i in range(1, pts.size()):
		var a := pts[i - 1]
		var segment := pts[i] - a
		var span := segment.length()
		if span < 0.001:
			continue
		var flat := Vector2(segment.x, segment.z)
		var fraction := clampf(Vector2(aim.x - a.x, aim.z - a.z).dot(flat) / maxf(flat.length_squared(), 0.001), 0.0, 1.0)
		var origin_2 := Vector2(origin.x, origin.z)
		var forward_2 := Vector2(forward.x, forward.z)
		var crossing_point: Variant = Geometry2D.segment_intersects_segment(
			origin_2 + forward_2 * 2.0, origin_2 + forward_2 * (lead + 12.0),
			Vector2(a.x, a.z), Vector2(pts[i].x, pts[i].z))
		if crossing_point is Vector2:
			fraction = clampf((crossing_point - Vector2(a.x, a.z)).dot(flat) / maxf(flat.length_squared(), 0.001), 0.0, 1.0)
		var point := a.lerp(pts[i], fraction)
		var score := Vector2(point.x - aim.x, point.z - aim.z).length()
		if crossing_point is Vector2:
			score *= 0.35
		if score < best:
			best = score
			center = offset + span * fraction
		offset += span
	center = clampf(center, minf(1.0, length * 0.5), length - minf(1.0, length * 0.5))
	var from := maxf(0.0, center - 3.0)
	var to := minf(length, center + 2.5)
	var route := PackedVector3Array([_sample(pts, from)])
	offset = 0.0
	for i in range(1, pts.size()):
		offset += pts[i].distance_to(pts[i - 1])
		if offset > from and offset < to:
			route.append(pts[i])
	route.append(_sample(pts, to))
	return {"route": route, "cross_point": _sample(pts, center), "cross_offset": center - from}


static func travel_direction(vehicle: Dictionary) -> Vector3:
	var direction: Vector3 = vehicle.get("vel", Vector3.ZERO)
	direction.y = 0.0
	if direction.length_squared() < 0.25:
		direction = vehicle.get("fwd", Vector3.BACK)
		direction.y = 0.0
		if vehicle.get("reverse", false):
			direction *= -1.0
	return direction.normalized() if not direction.is_zero_approx() else Vector3.BACK


static func intruder(spawner: NpcSpawner, params: Dictionary, target: Vector3) -> PackedVector3Array:
	var source := spawner.find_spawn(params["spawn_source"])
	var path := spawner.find_path(params.get("path_id", "p_guard_warehouse"))
	var points := NpcSpawner.path_points(path)
	if source != null:
		if points.is_empty() or points[0].distance_to(source.global_position) > 0.1:
			points.insert(0, source.global_position)
	if points.is_empty():
		return points
	var end := points[-1]
	# 창고 셔터와 같이 경로 끝에서 목표 구역으로 이어지는 진입 방향을 유지한다.
	var inside := end.move_toward(target, 5.0)
	if points.size() > 1 and absf(target.z - end.z) > 3.0:
		inside.x = end.x
		inside.z = move_toward(end.z, target.z, 5.0)
	inside.y = end.y
	if not inside.is_equal_approx(end):
		points.append(inside)
		points.append(end)
		points.append(points[maxi(0, points.size() - 4)])
	return points


static func marker(tree: SceneTree, group: StringName, key: String, value: String) -> Node3D:
	for node in tree.get_nodes_in_group(group):
		if node is Node3D and str(node.get_meta(key, "")) == value:
			return node
	return null


static func zone_point(zone: Node3D, vehicle_position: Vector3) -> Vector3:
	if zone == null:
		return vehicle_position + Vector3(0.0, 0.0, 6.0)
	for child in zone.get_children():
		if child is CollisionShape3D and child.shape is BoxShape3D:
			var center: Vector3 = child.global_position
			center.y = zone.global_position.y
			return center
	return zone.global_position


static func _sample(points: PackedVector3Array, offset: float) -> Vector3:
	for i in range(1, points.size()):
		var length := points[i - 1].distance_to(points[i])
		if length > 0.0 and offset <= length:
			return points[i - 1].lerp(points[i], offset / length)
		offset -= length
	return points[-1]
