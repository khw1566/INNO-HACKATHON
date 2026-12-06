class_name ForkliftLoadModel
extends Node
## 팔레트 부착·분리·낙하(A2-22~24). 부착은 재부모화 없이 팔레트를 kinematic으로 얼리고
## 포크 마운트 기준 상대 변환으로 매 틱 옮긴다. 포켓 판정은 포크 블레이드를 팔레트 로컬로 옮겨
## 기하로 계산한다(맵 팔레트의 PocketSensor가 없어도 동작). 이벤트는 EventBus.load_event.

const P := preload("res://scripts/vehicle/vehicle_params.gd")
const SEARCH_RADIUS := 3.2
const BLADE_SAMPLES := 9
const SPILL_FALL_HEIGHT := 1.0  # m, 팔레트가 이 높이 이상에서 떨어지면 쏟아짐 감시
const CargoSpill := preload("res://scripts/vehicle/cargo_spill.gd")

signal load_changed(attached: bool)

var body: RigidBody3D
var fork_body: CollisionObject3D
var fork_mount: Node3D  # 시각 리그 ForkMount(사이드시프트 포함)
var blades: Array[CollisionShape3D] = []

var attached: RigidBody3D = null
var load_id := ""
var load_mass := 0.0
var _rel := Transform3D.IDENTITY
var _prev_speed := 0.0
var _released_on_support: Array[RigidBody3D] = []
var last_insert := [0.0, 0.0]  # 디버그: 포크별 삽입 깊이
var last_top_gap := 0.0  # 디버그: 포크 상면 − 포켓 상단
## 다음 release() 한 번의 load_event에 덧붙일 필드(A7: event_id·target_id·사전 경고 등).
var event_extra := {}


func setup(vehicle: RigidBody3D, forks: CollisionObject3D, mount: Node3D, blade_shapes: Array[CollisionShape3D]) -> void:
	body = vehicle
	fork_body = forks
	fork_mount = mount
	blades = blade_shapes


func is_attached() -> bool:
	return attached != null and is_instance_valid(attached)


## 내려놓은 팔레트와 포크가 아직 겹치면 충돌 예외가 유지된다.
func is_withdrawing_from(pallet: RigidBody3D) -> bool:
	return _released_on_support.has(pallet)


## 부착된 하중의 무게중심(차량 로컬).
func load_com_local() -> Vector3:
	if not is_attached():
		return Vector3.ZERO
	var off: Vector3 = attached.get_meta("com_offset", attached.center_of_mass)
	return body.global_transform.affine_inverse() * (attached.global_transform * off)


## 매 틱(ForkBody·리그 자세 갱신 후). lift_velocity: 유압 승강 속도(1/s). speed_ms: 차량 종속도.
func update(dt: float, lift_velocity: float, tilt: float, fork_height: float, speed_ms: float) -> void:
	_restore_cleared_forks()
	var decel := (_prev_speed - speed_ms) * signf(_prev_speed) / dt if dt > 0.0 else 0.0
	_prev_speed = speed_ms
	if is_attached():
		attached.global_transform = fork_mount.global_transform * _rel
		body.center_of_mass = (P.CENTER_OF_MASS * P.MASS + load_com_local() * load_mass) / body.mass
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
	var pocket_center := float(pallet.get_meta("pocket_center_x", P.POCKET_CENTER_X))
	var pocket_half_width := float(pallet.get_meta("pocket_half_width", P.POCKET_HALF_W))
	var min_gap := INF
	for i in blades.size():
		var blade := blades[i]
		var size := (blade.shape as BoxShape3D).size
		var blade_in_pallet := inv * body.global_transform * blade.transform
		var inside := 0
		var top_min := INF
		for s in BLADE_SAMPLES:
			var z := size.z * ((float(s) + 0.5) / BLADE_SAMPLES - 0.5)
			var p := blade_in_pallet * Vector3(0.0, size.y * 0.5, z)
			if absf(p.z) > P.PALLET_HALF_DEPTH:
				continue
			if absf(absf(p.x) - pocket_center) > pocket_half_width:
				continue
			if p.y < -0.05 or p.y > pocket_top + 0.06:
				continue
			inside += 1
			top_min = minf(top_min, p.y)
		var depth := size.z * float(inside) / BLADE_SAMPLES
		if i < 2:
			last_insert[i] = depth
		if depth < P.MIN_INSERT:
			return false
		min_gap = minf(min_gap, top_min - pocket_top)
	last_top_gap = min_gap
	return blades.size() == 2 and min_gap >= -P.ATTACH_TOL


## 체크포인트의 포크 기준 화물 위치를 복원한다.
func restore_carried(pallet: RigidBody3D, offset: Transform3D) -> void:
	pallet.global_transform = fork_mount.global_transform * offset
	_attach(pallet)


func _attach(pallet: RigidBody3D) -> void:
	_released_on_support.erase(pallet)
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
func release(kind := "dropped", impulse := Vector3.ZERO, cause := "", wait_for_fork_clearance := false) -> void:
	if not is_attached():
		attached = null
		return
	var pallet := attached
	var payload := _payload(kind)
	if not cause.is_empty():
		payload["cause"] = cause
	payload.merge(event_extra, true)
	event_extra = {}
	attached = null
	pallet.freeze = false
	if kind == "dropped" or wait_for_fork_clearance:
		# 포크(차체 충돌 프록시 포함)가 포켓에서 빠질 때까지 차체·포크와의 충돌 예외를 유지한다.
		_released_on_support.append(pallet)
	else:
		pallet.remove_collision_exception_with(body)
		body.remove_collision_exception_with(pallet)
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
func drop_fell(cause: String, inherit_rotation := false, wait_for_fork_clearance := false) -> void:
	if not is_attached():
		return
	var pallet := attached
	var separation_velocity := body.global_basis.z * 1.2 + Vector3.UP * 0.5
	if inherit_rotation:
		var offset := pallet.global_position - body.to_global(body.center_of_mass)
		separation_velocity = body.angular_velocity.cross(offset)
	var height := pallet.global_position.y - body.global_position.y
	release("fell", separation_velocity * pallet.mass, cause, wait_for_fork_clearance)
	pallet.set_meta("fell_cause", cause)
	# 전도·높은 곳에서 떨어진 화물은 땅에 부딪히거나 크게 기울 때 쏟아진다(튜토리얼 시연 제외).
	if not inherit_rotation and not cause.begins_with("tutorial") and (cause == "tip_over" or height >= SPILL_FALL_HEIGHT):
		CargoSpill.arm(pallet, cause)


## 하중을 놓은 직후 서스펜션이 펴져도 포크가 팔레트를 다시 들어올리지 않게 한다.
func _restore_cleared_forks() -> void:
	for i in range(_released_on_support.size() - 1, -1, -1):
		var pallet := _released_on_support[i]
		if not is_instance_valid(pallet) or not pallet.is_inside_tree():
			_released_on_support.remove_at(i)
			continue
		var footprint := AABB(Vector3(-0.55, -0.10, -0.55), Vector3(1.10, 2.2, 1.10))
		var overlaps := false
		var xf := pallet.global_transform.affine_inverse() * body.global_transform
		for blade in blades:
			var half_size := (blade.shape as BoxShape3D).size * 0.5
			var box := AABB(-half_size, half_size * 2.0)
			if footprint.intersects(xf * blade.transform * box):
				overlaps = true
				break
		if not overlaps:
			pallet.remove_collision_exception_with(fork_body)
			pallet.remove_collision_exception_with(body)
			body.remove_collision_exception_with(pallet)
			_released_on_support.remove_at(i)


func _apply_mass() -> void:
	body.mass = P.MASS + load_mass
	body.center_of_mass = (P.CENTER_OF_MASS * P.MASS + load_com_local() * load_mass) / body.mass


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
