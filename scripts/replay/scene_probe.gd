class_name ReplayProbe
extends RefCounted
## 장면 ↔ 스냅샷 변환(녹화기·재생기·재시뮬레이션 공용). 다른 트랙 노드는 그룹과 덕 타이핑으로만 다룬다.
## 차량: get_state()/last_input/apply_snapshot()/set_frozen() (A2) — 없으면 RigidBody 변환 + Visual(ForkliftRig) 대체.
## NPC: 그룹 npc_spawner의 snapshot()/apply_snapshot() (A3) — 없으면 그룹 npc 노드 변환.
## 화물: 그룹 cargo, id는 메타 cargo_id(A1 pallet_builder).

const GROUP_NPC_SPAWNER := "npc_spawner"


## autoload SimClock.tick (스크립트 컴파일 시점에 autoload 이름이 없을 수 있어 노드로 조회).
static func sim_tick() -> int:
	var tree := Engine.get_main_loop() as SceneTree
	var clock := tree.root.get_node_or_null("SimClock") if tree else null
	return int(clock.get("tick")) if clock else 0


static func find_vehicle(tree: SceneTree, scene_root: Node = null) -> Node:
	return _first_in_group(tree, Contracts.GROUP_FORKLIFT, scene_root)


## 포크 끝 마커(5.3 ForkTip). 높이는 항상 이 마커에서 읽는다.
static func fork_tip(vehicle: Node) -> Node3D:
	if vehicle == null:
		return null
	var visual := vehicle.get_node_or_null("Visual")
	return VehicleMarkers.find(visual if visual else vehicle, "ForkTip")


static func vehicle_state(vehicle: Node) -> Contracts.VehicleState:
	if vehicle == null:
		return Contracts.VehicleState.new()
	if vehicle.has_method("get_state"):
		var s: Variant = vehicle.call("get_state")
		if s is Contracts.VehicleState:
			return s
		if s is Dictionary:
			return Contracts.VehicleState.from_dict(s)
	# 대체: 컨트롤러가 없는 플레이스홀더(G0 main.tscn).
	var st := Contracts.VehicleState.new()
	st.tick = sim_tick()
	if vehicle is Node3D:
		st.transform = (vehicle as Node3D).global_transform
	if vehicle is RigidBody3D:
		st.linear_velocity = (vehicle as RigidBody3D).linear_velocity
		st.angular_velocity = (vehicle as RigidBody3D).angular_velocity
		var fwd := st.transform.basis.z
		st.speed_kmh = st.linear_velocity.dot(fwd) * 3.6
	var tip := fork_tip(vehicle)
	if tip:
		st.fork_tip_height = tip.global_position.y
	return st


static func vehicle_input(vehicle: Node) -> Contracts.InputState:
	if vehicle == null:
		return null
	var v: Variant = vehicle.get("last_input")
	return v if v is Contracts.InputState else null


## VehicleState → 스냅샷 forklift 객체(전체 계획서 5.5 + fork_tip_height·lateral_accel).
static func forklift_snapshot(s: Contracts.VehicleState) -> Dictionary:
	var o := s.transform.origin
	var q := s.transform.basis.get_rotation_quaternion().normalized()
	return {
		"pos": _r3(o, 0.001), "rot": [snappedf(q.x, 0.0001), snappedf(q.y, 0.0001), snappedf(q.z, 0.0001), snappedf(q.w, 0.0001)],
		"vel": _r3(s.linear_velocity, 0.001), "ang_vel": _r3(s.angular_velocity, 0.001),
		"lift": snappedf(s.lift, 0.001), "tilt": snappedf(s.tilt, 0.001), "shift": snappedf(s.side_shift, 0.001),
		"speed_kmh": snappedf(s.speed_kmh, 0.01), "steer_angle": snappedf(s.steer_angle, 0.0001),
		"wheel_travel": snappedf(s.wheel_travel, 0.001), "tip_risk": snappedf(s.tip_risk, 0.001),
		"fork_tip_height": snappedf(s.fork_tip_height, 0.001), "lateral_accel": snappedf(s.lateral_accel, 0.01),
		"load_mass": snappedf(s.load_mass, 0.1),
		"gear": s.gear,
		"flags": {"engine": s.engine_running, "key_state": s.key_state, "direction": s.direction,
			"parking_brake": s.parking_brake, "seated": s.seated, "seat_belt": s.seat_belt,
			"headlamps": s.headlamps, "beacon": s.beacon, "horn": s.horn, "brake_light": s.brake_light,
			"looking_back": s.looking_back,
			"load_attached": s.load_attached, "load_id": s.load_id, "interlock": s.interlock_reason},
	}


## 스냅샷 forklift 객체 → VehicleState(재생·판정 공용).
static func state_from_snapshot(f: Dictionary, tick := 0) -> Contracts.VehicleState:
	var s := Contracts.VehicleState.new()
	s.tick = tick
	var p: Array = f.get("pos", [0, 0, 0])
	var r: Array = f.get("rot", [0, 0, 0, 1])
	s.transform = Transform3D(Basis(Quaternion(float(r[0]), float(r[1]), float(r[2]), float(r[3])).normalized()),
		Vector3(float(p[0]), float(p[1]), float(p[2])))
	s.linear_velocity = _v3(f.get("vel", [0, 0, 0]))
	s.angular_velocity = _v3(f.get("ang_vel", [0, 0, 0]))
	s.lift = float(f.get("lift", 0.0))
	s.tilt = float(f.get("tilt", 0.0))
	s.side_shift = float(f.get("shift", 0.0))
	s.speed_kmh = float(f.get("speed_kmh", 0.0))
	s.steer_angle = float(f.get("steer_angle", 0.0))
	s.wheel_travel = float(f.get("wheel_travel", 0.0))
	s.tip_risk = float(f.get("tip_risk", 0.0))
	s.fork_tip_height = float(f.get("fork_tip_height", 0.0))
	s.lateral_accel = float(f.get("lateral_accel", 0.0))
	s.load_mass = float(f.get("load_mass", 0.0))
	s.gear = int(f.get("gear", Contracts.MAX_GEAR))
	var fl: Dictionary = f.get("flags", {})
	s.engine_running = bool(fl.get("engine", false))
	s.key_state = int(fl.get("key_state", 0))
	s.direction = int(fl.get("direction", 0))
	s.parking_brake = bool(fl.get("parking_brake", true))
	s.seated = bool(fl.get("seated", false))
	s.seat_belt = bool(fl.get("seat_belt", false))
	s.headlamps = bool(fl.get("headlamps", false))
	s.beacon = bool(fl.get("beacon", false))
	s.horn = bool(fl.get("horn", false))
	s.brake_light = bool(fl.get("brake_light", false))
	s.looking_back = bool(fl.get("looking_back", false))
	s.load_attached = bool(fl.get("load_attached", false))
	s.load_id = str(fl.get("load_id", ""))
	s.interlock_reason = str(fl.get("interlock", ""))
	return s


## 재생 적용. A2 apply_snapshot이 있으면 위임, 없으면 변환 + 리그 자세를 직접.
static func apply_vehicle(vehicle: Node, f: Dictionary, input: Contracts.InputState, time := 0.0) -> void:
	if vehicle == null:
		return
	var visual := vehicle.get_node_or_null("Visual")
	if vehicle.has_method("apply_snapshot"):
		var d := f.duplicate()
		if input:
			d["input"] = input.to_dict()
		vehicle.call("apply_snapshot", d)
		_apply_visual_input(visual, input, f, time)
		return
	var s := state_from_snapshot(f)
	if vehicle is RigidBody3D:
		# 얼린 kinematic 차체는 Jolt가 다음 스텝에 목표로 "이동"시켜 한 스텝 늦게 보고한다. 재생은 static으로 순간 이동.
		var rb := vehicle as RigidBody3D
		if rb.freeze_mode != RigidBody3D.FREEZE_MODE_STATIC or not rb.freeze:
			rb.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
			rb.freeze = true
	if vehicle is Node3D:
		(vehicle as Node3D).global_transform = s.transform
	if visual == null:
		return
	if visual.has_method("pose_mechanisms"):
		visual.call("pose_mechanisms", s.lift, s.tilt, s.side_shift)
	var steer := input.steer if input else 0.0
	if visual.has_method("pose_wheels"):
		visual.call("pose_wheels", steer, s.wheel_travel)
	_apply_visual_input(visual, input, f, time)


static func _apply_visual_input(visual: Node, input: Contracts.InputState, snapshot: Dictionary, time: float) -> void:
	if visual == null:
		return
	if visual.has_method("pose_lights"):
		var flags: Dictionary = snapshot.get("flags", {})
		visual.call("pose_lights", bool(flags.get("headlamps", false)), float(bool(flags.get("brake_light", false))),
			bool(flags.get("beacon", false)), time)
	if input and visual.has_method("pose_controls"):
		visual.call("pose_controls", input.steer, input.throttle, input.service_brake, input.key_state,
			input.direction, input.parking_brake, input.lift, input.tilt, input.side_shift, input.horn)


static func set_vehicle_frozen(vehicle: Node, frozen: bool) -> void:
	if vehicle == null:
		return
	if vehicle.has_method("set_frozen"):
		vehicle.call("set_frozen", frozen)
	elif vehicle is RigidBody3D:
		(vehicle as RigidBody3D).freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
		(vehicle as RigidBody3D).freeze = frozen


static func find_npc_spawner(tree: SceneTree, scene_root: Node = null) -> Node:
	return _first_in_group(tree, GROUP_NPC_SPAWNER, scene_root)


static func _first_in_group(tree: SceneTree, group: StringName, scene_root: Node) -> Node:
	if tree == null:
		return null
	if scene_root == null:
		return tree.get_first_node_in_group(group)
	for node in tree.get_nodes_in_group(group):
		if node == scene_root or scene_root.is_ancestor_of(node):
			return node
	return null


## NPC 스냅샷 배열. 스포너 API가 있으면 그대로, 없으면 그룹 npc 노드에서.
static func npc_snapshot(tree: SceneTree) -> Array:
	var spawner := find_npc_spawner(tree)
	if spawner and spawner.has_method("snapshot"):
		var a: Variant = spawner.call("snapshot")
		if a is Array:
			return ReplayIO.json_safe(a)
	var out: Array = []
	for n in tree.get_nodes_in_group(Contracts.GROUP_NPC):
		if not (n is Node3D) or not (n as Node3D).is_inside_tree():
			continue
		var n3 := n as Node3D
		var st: Variant = n.get("state")
		out.append({"id": str(n.get_meta("npc_id", n.name)), "pos": _r3(n3.global_position, 0.001),
			"yaw": snappedf(n3.global_rotation.y, 0.0001), "state": str(st) if st != null else ""})
	return out


static func apply_npcs(tree: SceneTree, npcs: Array, scene_root: Node = null) -> void:
	var spawner := find_npc_spawner(tree, scene_root)
	if spawner and spawner.has_method("apply_snapshot"):
		spawner.call("apply_snapshot", npcs)
		return
	var by_id := {}
	for n in tree.get_nodes_in_group(Contracts.GROUP_NPC):
		if scene_root == null or scene_root.is_ancestor_of(n):
			by_id[str(n.get_meta("npc_id", n.name))] = n
	for e in npcs:
		var n: Node3D = by_id.get(str(e.get("id", ""))) as Node3D
		if n == null:
			continue
		n.global_position = _v3(e.get("pos", [0, 0, 0]))
		n.global_rotation.y = float(e.get("yaw", 0.0))


static func cargo_id(n: Node) -> String:
	return str(n.get_meta("cargo_id", n.name))


static func cargo_snapshot(tree: SceneTree, s: Contracts.VehicleState) -> Array:
	var out: Array = []
	for n in tree.get_nodes_in_group(Contracts.GROUP_CARGO):
		if not (n is Node3D) or not (n as Node3D).is_inside_tree():
			continue
		var t := (n as Node3D).global_transform
		var q := t.basis.get_rotation_quaternion().normalized()
		var id := cargo_id(n)
		var attached := bool(n.get_meta("attached", false)) or (s != null and s.load_attached and s.load_id == id)
		out.append({"id": id, "pos": _r3(t.origin, 0.001),
			"rot": [snappedf(q.x, 0.0001), snappedf(q.y, 0.0001), snappedf(q.z, 0.0001), snappedf(q.w, 0.0001)],
			"attached": attached})
	return out


static func apply_cargo(tree: SceneTree, cargo: Array, frozen := true, scene_root: Node = null) -> void:
	var by_id := {}
	var visible_ids := {}
	if scene_root:
		for entry in cargo:
			visible_ids[str(entry.get("id", ""))] = true
	for n in tree.get_nodes_in_group(Contracts.GROUP_CARGO):
		if scene_root == null or scene_root.is_ancestor_of(n):
			var id := cargo_id(n)
			by_id[id] = n
			if scene_root and n is Node3D:
				(n as Node3D).visible = visible_ids.has(id)
	for e in cargo:
		var n: Node3D = by_id.get(str(e.get("id", ""))) as Node3D
		if n == null:
			continue
		if n is RigidBody3D and frozen:
			(n as RigidBody3D).freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
			(n as RigidBody3D).freeze = true
		var r: Array = e.get("rot", [0, 0, 0, 1])
		n.global_transform = Transform3D(Basis(Quaternion(float(r[0]), float(r[1]), float(r[2]), float(r[3])).normalized()),
			_v3(e.get("pos", [0, 0, 0])))


static func night_factor(tree: SceneTree) -> float:
	var nc := tree.root.get_node_or_null("NightCycle") if tree else null
	return float(nc.get("night_factor")) if nc else 0.0


static func _r3(v: Vector3, step: float) -> Array:
	return [snappedf(v.x, step), snappedf(v.y, step), snappedf(v.z, step)]


static func _v3(a: Variant) -> Vector3:
	if a is Vector3:
		return a
	var arr: Array = a
	return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
