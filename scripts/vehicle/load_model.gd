class_name ForkliftLoadModel
extends Node
## 팔레트 부착·분리·낙하(A2-22~24). 부착은 재부모화 없이 팔레트를 kinematic으로 얼리고
## 포크 마운트 기준 상대 변환으로 매 틱 옮긴다. 포켓 판정은 포크 블레이드를 팔레트 로컬로 옮겨
## 기하로 계산한다(맵 팔레트의 PocketSensor가 없어도 동작). 이벤트는 EventBus.load_event.

const P := preload("res://scripts/vehicle/vehicle_params.gd")
const SEARCH_RADIUS := 3.2
const BLADE_SAMPLES := 9
const BLADE_LENGTH := 1.02
const BLADE_THICK := 0.05

signal load_changed(attached: bool)

var body: RigidBody3D
var fork_body: CollisionObject3D
var fork_mount: Node3D  # 시각 리그 ForkMount(사이드시프트 포함)
var tines: Array[Node3D] = []  # ForkTineL, ForkTineR

var attached: RigidBody3D = null
var load_id := ""
var load_mass := 0.0
var _rel := Transform3D.IDENTITY
var _prev_speed := 0.0
var last_insert := [0.0, 0.0]  # 디버그: 포크별 삽입 깊이
var last_top_gap := 0.0  # 디버그: 포크 상면 − 포켓 상단


func setup(vehicle: RigidBody3D, forks: CollisionObject3D, mount: Node3D, tine_nodes: Array[Node3D]) -> void:
	body = vehicle
	fork_body = forks
	fork_mount = mount
	tines = tine_nodes


func is_attached() -> bool:
	return attached != null and is_instance_valid(attached)


## 부착된 하중의 무게중심(차량 로컬).
func load_com_local() -> Vector3:
	if not is_attached():
		return Vector3.ZERO
	var off: Vector3 = attached.get_meta("com_offset", attached.center_of_mass)
	return body.global_transform.affine_inverse() * (attached.global_transform * off)


## 매 틱(ForkBody·리그 자세 갱신 후). lift_velocity: 유압 승강 속도(1/s). speed_ms: 차량 종속도.
func update(dt: float, lift_velocity: float, tilt: float, fork_height: float, speed_ms: float) -> void:
	var decel := (_prev_speed - speed_ms) * signf(_prev_speed) / dt if dt > 0.0 else 0.0
	_prev_speed = speed_ms
	if is_attached():
		attached.global_transform = fork_mount.global_transform * _rel
		if lift_velocity < -0.001 and _support_below():
			release("dropped")
			return
		if tilt < P.FALL_TILT and fork_height > P.FALL_HEIGHT and decel > P.FALL_DECEL:
			drop_fell("hard_brake_tilted")
		return
	if lift_velocity > 0.001:
		var cand := _find_pickable()
		if cand != null:
			_attach(cand)


func _find_pickable() -> RigidBody3D:
	var best: RigidBody3D = null
	var origin := fork_mount.global_position
	for n in get_tree().get_nodes_in_group(Contracts.GROUP_CARGO):
		var rb := n as RigidBody3D
		if rb == null or rb == body or not rb.is_inside_tree():
			continue
		if rb.global_position.distance_to(origin) > SEARCH_RADIUS:
			continue
		if _pocket_check(rb):
			best = rb
			break
	return best


## 두 포크가 포켓에 MIN_INSERT 이상 들어가 있고, 포크 상면이 포켓 상단에 닿았는지.
func _pocket_check(pallet: RigidBody3D) -> bool:
	var inv := pallet.global_transform.affine_inverse()
	var pocket_top: float = float(pallet.get_meta("pocket_top", P.POCKET_TOP_DEFAULT))
	var min_gap := INF
	for i in tines.size():
		var tine := tines[i]
		var inside := 0
		var top_min := INF
		for s in BLADE_SAMPLES:
			var z := BLADE_LENGTH * (float(s) + 0.5) / BLADE_SAMPLES + 0.0
			var top_world := tine.global_transform * Vector3(0, BLADE_THICK, z)
			var p := inv * top_world
			if absf(p.z) > P.PALLET_HALF_DEPTH:
				continue
			if absf(absf(p.x) - P.POCKET_CENTER_X) > P.POCKET_HALF_W:
				continue
			if p.y < -0.05 or p.y > pocket_top + 0.06:
				continue
			inside += 1
			top_min = minf(top_min, p.y)
		var depth := BLADE_LENGTH * float(inside) / BLADE_SAMPLES
		if i < 2:
			last_insert[i] = depth
		if depth < P.MIN_INSERT:
			return false
		min_gap = minf(min_gap, top_min - pocket_top)
	last_top_gap = min_gap
	return tines.size() >= 2 and min_gap >= -P.ATTACH_TOL


func _attach(pallet: RigidBody3D) -> void:
	attached = pallet
	load_id = str(pallet.get_meta("cargo_id", pallet.name))
	load_mass = float(pallet.get_meta("mass_kg", pallet.mass))
	pallet.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	pallet.freeze = true
	pallet.add_collision_exception_with(body)
	body.add_collision_exception_with(pallet)
	if fork_body:
		pallet.add_collision_exception_with(fork_body)
	_rel = fork_mount.global_transform.affine_inverse() * pallet.global_transform
	_apply_mass()
	EventBus.emit_event(&"load_event", _payload("picked"))
	load_changed.emit(true)


## 하중을 놓는다(지지면에 내려놓음). kind: dropped. 슬롯 근처면 delivered도 발행.
func release(kind := "dropped", impulse := Vector3.ZERO) -> void:
	if not is_attached():
		attached = null
		return
	var pallet := attached
	var payload := _payload(kind)
	attached = null
	pallet.freeze = false
	pallet.remove_collision_exception_with(body)
	body.remove_collision_exception_with(pallet)
	if fork_body:
		pallet.remove_collision_exception_with(fork_body)
	pallet.linear_velocity = body.linear_velocity
	if impulse != Vector3.ZERO:
		pallet.apply_central_impulse(impulse)
	load_id = ""
	load_mass = 0.0
	_apply_mass()
	EventBus.emit_event(&"load_event", payload)
	if kind == "dropped":
		var slot := _nearest_slot(pallet.global_position)
		if slot != null:
			var d := payload.duplicate()
			d["kind"] = "delivered"
			d["slot_id"] = str(slot.get_meta("slot_id", slot.name))
			d["zone_id"] = str(slot.get_meta("zone_id", ""))
			d["level"] = int(slot.get_meta("level", 0))
			EventBus.emit_event(&"load_event", d)
	load_changed.emit(false)


## 낙하(A2-24): 분리 + 약간의 초기 속도.
func drop_fell(cause: String) -> void:
	if not is_attached():
		return
	var fwd := body.global_transform.basis.z
	var m := attached.mass
	var payload_cause := cause
	var pallet := attached
	release("fell", fwd * m * 1.2 + Vector3.UP * m * 0.5)
	# release가 kind=fell 페이로드를 이미 냈다. 원인을 추가로 남기기 위해 메타 기록.
	pallet.set_meta("fell_cause", payload_cause)


func _apply_mass() -> void:
	body.mass = P.MASS + load_mass


func _payload(kind: String) -> Dictionary:
	var pos := attached.global_position if is_attached() else Vector3.ZERO
	return {"kind": kind, "load_id": load_id, "zone_id": "", "mass_kg": load_mass,
		"pos": [pos.x, pos.y, pos.z]}


func _support_below() -> bool:
	var space := body.get_world_3d().direct_space_state
	var ex: Array[RID] = [attached.get_rid(), body.get_rid()]
	if fork_body:
		ex.append(fork_body.get_rid())
	var xf := attached.global_transform
	var down := -xf.basis.y.normalized()
	for off in [Vector3.ZERO, Vector3(0.45, 0, 0.45), Vector3(-0.45, 0, 0.45), Vector3(0.45, 0, -0.45), Vector3(-0.45, 0, -0.45)]:
		var from: Vector3 = xf * (off + Vector3(0, 0.05, 0))
		var to: Vector3 = from + down * (0.05 + P.DETACH_GAP)
		var q := PhysicsRayQueryParameters3D.create(from, to,
			Contracts.LAYER_WORLD | Contracts.LAYER_CARGO | Contracts.LAYER_DRIVE, ex)
		if not space.intersect_ray(q).is_empty():
			return true
	return false


func _nearest_slot(pos: Vector3) -> Node3D:
	var best: Node3D = null
	var best_d := P.SLOT_SNAP
	for n in get_tree().get_nodes_in_group(Contracts.GROUP_PALLET_SLOT):
		var m := n as Node3D
		if m == null:
			continue
		var d := Vector2(m.global_position.x - pos.x, m.global_position.z - pos.z).length()
		if d <= best_d and absf(m.global_position.y - pos.y) < 0.5:
			best = m
			best_d = d
	return best
