@tool
extends Node3D
## A7 E01 · 마스트 상단 충돌 및 시설물 파손.
## 기둥 두 개 위에 걸친 배관 브리지(높이 제한 구조물). 로컬 X = 경간, 로컬 Z = 통과 방향, 원점 = 경간 중앙 지면.
## 매 물리 틱 마스트·적재물 최상단 점(MastTopProbe)이 보 하단 체적에 들어오면
##  1) 접촉(contact): 보가 버티며 차량의 보 쪽 속도 성분을 없앤다. collision 이벤트 1건.
##  2) 파손(damaged): 접촉 순간 속도 ≥ damage_speed_kmh 이거나, 접촉 상태에서 계속 밀거나 들어 올리면
##     배관이 꺾여 떨어지고 파편이 생긴다. collision 이벤트 1건. 이후 구조물은 막지 않는다.
## 이벤트 형식은 scripts/map/accident/README.md 참고. 판정 연결은 통합 담당이 한다.

const PropBuilder := preload("res://scripts/map/prop_builder.gd")
const MastTopProbe := preload("res://scripts/map/accident/mast_top_probe.gd")

enum State { CLEAR, CONTACT, DAMAGED }

@export var target_id := "e01_pipe_bridge"
@export var clearance := 2.40  # 보 하단 높이(m)
@export var span := 8.0  # 기둥 안쪽 경간(m)
@export var beam_depth := 0.45  # 보 단면 높이(m)
@export var thickness := 0.40  # 통과 방향 두께(m)
@export var damage_speed_kmh := 3.0  # 접촉 순간 보 쪽 속도가 이 이상이면 파손
@export var push_damage_s := 1.0  # 접촉 상태에서 이 시간 이상 밀면 파손
@export var lift_damage_s := 0.4  # 접촉 상태에서 이 시간 이상 들어 올리면 파손
## false면 이벤트를 내지 않는다(리플레이 재생 중 등).
@export var events_enabled := true

var state := State.CLEAR
var contact_count := 0
var last_contact := {}  # 마지막 접촉 이벤트 페이로드
var damage_info := {}  # 파손 이벤트 페이로드

var _probes := {}  # instance_id -> MastTopProbe
var _prev_local := {}  # instance_id -> PackedVector3Array(직전 틱 로컬 점)
var _push_time := 0.0
var _lift_time := 0.0
var _clear_ticks := 0
var _approach := 0  # -1: -Z쪽에서, +1: +Z쪽에서, 0: 아래에서
var _pipes: Node3D
var _beam_body: StaticBody3D
var _debris: Array[RigidBody3D] = []


func _ready() -> void:
	set_meta("entity_id", target_id)
	set_meta("event_id", "E01")
	add_to_group("accident_site")
	_build()


func _build() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	var half := span * 0.5
	var top := clearance + beam_depth
	var steel := PropBuilder.color("steel_grey")
	var frame := PropBuilder.kit()
	# 기둥(H형 대신 각관), 보, 경고 띠
	for sx in [-1.0, 1.0]:
		frame.box(Vector3(sx * (half + 0.15), top * 0.5, 0), Vector3(0.3, top, 0.3), steel)
		frame.box(Vector3(sx * (half + 0.15), 0.6, 0), Vector3(0.34, 1.2, 0.34), PropBuilder.color("lane_yellow"))
	frame.box(Vector3(0, top - 0.06, 0), Vector3(span + 0.6, 0.12, thickness), steel)
	frame.to_instance(self, "Frame")
	PropBuilder.static_boxes(self, "PostCollision", Contracts.LAYER_BUILDING, [
		[Vector3(-(half + 0.15), top * 0.5, 0), Vector3(0.3, top, 0.3)],
		[Vector3(half + 0.15, top * 0.5, 0), Vector3(0.3, top, 0.3)]])
	# 배관 묶음(파손 시 꺾이는 부분). 피벗 = +X 기둥 쪽 끝.
	_pipes = Node3D.new()
	_pipes.name = "Pipes"
	_pipes.position = Vector3(half, 0, 0)
	add_child(_pipes)
	var pk := PropBuilder.kit()
	var lie := Basis(Vector3.BACK, deg_to_rad(90.0))  # 원기둥 Y축 → -X
	var pipe_y := clearance + 0.13
	for i in 3:
		var z := (float(i) - 1.0) * 0.13
		var col := PropBuilder.color("steel_orange") if i == 1 else PropBuilder.color("steel_blue")
		pk.cylinder(Vector3.ZERO, 0.055, span, col, 10, Transform3D(lie, Vector3(0, pipe_y, z)))
	# 하단 경고 띠(노랑·검정 교대)
	var n := int(span / 0.4)
	for i in n:
		var c := PropBuilder.color("lane_yellow") if i % 2 == 0 else PropBuilder.color("dark")
		pk.box(Vector3(-span + 0.2 + i * 0.4, clearance + 0.02, 0), Vector3(0.4, 0.04, thickness), c)
	pk.to_instance(_pipes, "PipeMesh")
	_beam_body = PropBuilder.static_boxes(self, "BeamCollision", Contracts.LAYER_BUILDING, [
		[Vector3(0, clearance + beam_depth * 0.5, 0), Vector3(span, beam_depth, thickness)]])
	for side in [-1.0, 1.0]:
		var sign_label := Label3D.new()
		sign_label.name = "ClearanceSign%s" % ("N" if side < 0 else "S")
		sign_label.text = "높이제한 %.1f m" % clearance
		sign_label.font_size = 64
		sign_label.pixel_size = 0.004
		sign_label.modulate = Color("#c8463b")
		sign_label.outline_size = 12
		sign_label.position = Vector3(0, top + 0.25, side * (thickness * 0.5 + 0.02))
		sign_label.rotation.y = 0.0 if side > 0 else PI
		add_child(sign_label)


# ─────────────────────────── 판정 ───────────────────────────

func _physics_process(dt: float) -> void:
	if Engine.is_editor_hint() or state == State.DAMAGED:
		return
	var touching := false
	for v: Node in get_tree().get_nodes_in_group(Contracts.GROUP_FORKLIFT):
		var body := v as RigidBody3D
		if body == null or not body.is_inside_tree():
			continue
		if _check_vehicle(body, dt):
			touching = true
			break
	if not touching and state == State.CONTACT:
		_clear_ticks += 1
		if _clear_ticks > 15:
			state = State.CLEAR
			_push_time = 0.0
			_lift_time = 0.0


func _probe(v: RigidBody3D) -> MastTopProbe:
	var id := v.get_instance_id()
	if not _probes.has(id):
		_probes[id] = MastTopProbe.new(v)
	return _probes[id]


## 차량 하나를 검사한다. 보 체적 안에 탐지점이 있으면 true.
func _check_vehicle(v: RigidBody3D, dt: float) -> bool:
	var id := v.get_instance_id()
	var inv := global_transform.affine_inverse()
	var world_pts := _probe(v).points()
	var local := PackedVector3Array()
	for p in world_pts:
		local.append(inv * p)
	var prev: PackedVector3Array = _prev_local.get(id, local)
	_prev_local[id] = local
	var half := span * 0.5
	var hz := thickness * 0.5 + 0.02
	var inside := -1
	var best_depth := -INF
	for i in local.size():
		var p := local[i]
		if absf(p.x) > half or p.y < clearance or p.y > clearance + beam_depth:
			continue
		# 직전 점과 이번 점 사이를 지나쳤는지(얇은 보 관통 방지)
		var q := prev[i] if i < prev.size() else p
		var crossed := signf(q.z) != signf(p.z) and absf(q.z) <= hz + 0.2
		if absf(p.z) <= hz or crossed:
			var depth := p.y - clearance
			if depth > best_depth:
				best_depth = depth
				inside = i
	if inside < 0:
		return false
	_clear_ticks = 0
	var p_local := local[inside]
	var q_local := prev[inside] if inside < prev.size() else p_local
	var contact_world: Vector3 = world_pts[inside]
	var vel := v.linear_velocity + v.angular_velocity.cross(contact_world - v.global_position)
	var axis := global_transform.basis.z.normalized()
	if state == State.CLEAR:
		# 접근 방향: 직전 점이 보 하단보다 아래였고 수평으로는 이미 안쪽이면 아래(들어 올림)에서 온 것이다.
		if q_local.y < clearance and absf(q_local.z) <= hz:
			_approach = 0
		else:
			_approach = -1 if q_local.z < 0.0 or (is_equal_approx(q_local.z, 0.0) and vel.dot(axis) > 0.0) else 1
		var into := _into_speed(vel, axis, (p_local.y - q_local.y) / maxf(dt, 1e-4))
		state = State.CONTACT
		_push_time = 0.0
		_lift_time = 0.0
		contact_count += 1
		var payload := _payload(v, contact_world, into, "contact")
		last_contact = payload
		_emit(payload)
		if into * 3.6 >= damage_speed_kmh:
			_break(v, contact_world, into)
			return true
	else:
		var into2 := _into_speed(vel, axis, (p_local.y - q_local.y) / maxf(dt, 1e-4))
		var pushing := into2 > 0.02 or _throttle(v) > 0.05
		if _approach == 0:
			if p_local.y - q_local.y > 0.0005:
				_lift_time += dt
			if _lift_time >= lift_damage_s:
				_break(v, contact_world, into2)
				return true
		elif pushing:
			_push_time += dt
			if _push_time >= push_damage_s:
				_break(v, contact_world, into2)
				return true
	_block(v, axis)
	return true


## 보 쪽으로 들어가는 속도(m/s, 양수 = 들어감). 아래에서 접근하면 최상단 점의 상승 속도.
func _into_speed(vel: Vector3, axis: Vector3, rise_speed: float) -> float:
	if _approach == 0:
		return maxf(rise_speed, 0.0)
	return vel.dot(axis) * float(-_approach)


## 보가 버티는 동안 차량의 보 쪽 속도 성분을 없앤다.
func _block(v: RigidBody3D, axis: Vector3) -> void:
	if _approach == 0:
		return
	var dir := axis * float(-_approach)
	var vn := v.linear_velocity.dot(dir)
	if vn > 0.0:
		v.apply_central_impulse(-dir * vn * v.mass)


func _throttle(v: RigidBody3D) -> float:
	var input: Object = v.get("last_input")
	return float(input.get("throttle")) if input else 0.0


func _cause(v: RigidBody3D, top_world: Vector3) -> String:
	var probe := _probe(v)
	var load_top := -INF
	for p in probe.load_points():
		load_top = maxf(load_top, p.y)
	if load_top > -INF and load_top >= top_world.y - 0.01:
		return "load_too_high"
	if _approach == 0:
		return "lift_under_structure"
	return "mast_raised"


func _payload(v: RigidBody3D, contact_world: Vector3, into: float, result: String) -> Dictionary:
	var st: Object = v.call("get_state") if v.has_method("get_state") else null
	return {
		"event_id": "E01",
		"kind": "overhead_structure" if result == "contact" else "facility_damage",
		"other_id": target_id,
		"target_id": target_id,
		"vehicle_id": str(v.get_meta("entity_id", v.name)),
		"cause": _cause(v, contact_world),
		"result": result,
		"impulse": snappedf(absf(into) * v.mass, 0.1),
		"speed_kmh": snappedf(absf(into) * 3.6, 0.01),
		"approach": ["below", "north", "south"][0 if _approach == 0 else (1 if _approach < 0 else 2)],
		"clearance_m": clearance,
		"top_m": snappedf(contact_world.y, 0.001),
		"lift": snappedf(float(st.get("lift")), 0.001) if st else 0.0,
		"pos": [snappedf(contact_world.x, 0.001), snappedf(contact_world.y, 0.001), snappedf(contact_world.z, 0.001)],
	}


func _emit(payload: Dictionary) -> void:
	if not events_enabled:
		return
	var eb := get_node_or_null("/root/EventBus")
	if eb:
		eb.emit_event(&"collision", payload)


func _break(v: RigidBody3D, contact_world: Vector3, into: float) -> void:
	state = State.DAMAGED
	damage_info = _payload(v, contact_world, into, "damaged")
	_emit(damage_info)
	# 파손 후에는 차량이 계속 들이받으면 보가 밀려난다(일부 속도만 흡수).
	var axis := global_transform.basis.z.normalized() * float(-_approach)
	if _approach != 0:
		var vn := v.linear_velocity.dot(axis)
		if vn > 0.0:
			v.apply_central_impulse(-axis * vn * v.mass * 0.6)
	_show_damage(contact_world)


## 파손 표시: 배관이 +X 기둥 쪽을 축으로 꺾여 처지고, 보 충돌을 끄고, 파편을 떨어뜨린다.
func _show_damage(contact_world: Vector3) -> void:
	if _pipes:
		_pipes.rotation = Vector3(0, 0, deg_to_rad(-14.0))
		_pipes.position.y = -0.05
	if _beam_body:
		for cs in _beam_body.get_children():
			if cs is CollisionShape3D:
				(cs as CollisionShape3D).set_deferred("disabled", true)
	var local := global_transform.affine_inverse() * contact_world
	for i in 3:
		var rb := RigidBody3D.new()
		rb.name = "Debris%d" % i
		# 파편은 바닥에만 닿는다(지게차·화물과 충돌 이벤트를 만들지 않는다).
		rb.collision_layer = 0
		rb.collision_mask = Contracts.LAYER_WORLD | Contracts.LAYER_DRIVE
		rb.mass = 6.0
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.5 - i * 0.1, 0.1, 0.1)
		cs.shape = box
		rb.add_child(cs)
		var mi := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = box.size
		mi.mesh = mesh
		mi.material_override = PropBuilder.material()
		rb.add_child(mi)
		rb.position = Vector3(clampf(local.x + (i - 1) * 0.35, -span * 0.5, span * 0.5), clearance - 0.05, (i - 1) * 0.1)
		rb.set_meta("entity_id", "%s_debris_%d" % [target_id, i])
		add_child(rb)
		_debris.append(rb)


# ─────────────────────────── 리플레이·초기화 ───────────────────────────

func is_damaged() -> bool:
	return state == State.DAMAGED


## 시프트 재시작용 원상 복구.
func reset_state() -> void:
	state = State.CLEAR
	contact_count = 0
	last_contact = {}
	damage_info = {}
	_push_time = 0.0
	_lift_time = 0.0
	_prev_local.clear()
	for d in _debris:
		if is_instance_valid(d):
			d.queue_free()
	_debris.clear()
	if _pipes:
		_pipes.rotation = Vector3.ZERO
		_pipes.position.y = 0.0
	if _beam_body:
		for cs in _beam_body.get_children():
			if cs is CollisionShape3D:
				(cs as CollisionShape3D).set_deferred("disabled", false)


func get_snapshot() -> Dictionary:
	return {"id": target_id, "state": int(state), "contacts": contact_count}


## 리플레이 스냅숏 적용. 파손 상태면 파손 표시를 즉시 만든다(파편은 위치 재현하지 않음).
func apply_snapshot(d: Dictionary) -> void:
	var s := int(d.get("state", 0))
	if s == State.DAMAGED and state != State.DAMAGED:
		state = State.DAMAGED
		_show_damage(global_transform * Vector3(0, clearance, 0))
	elif s != State.DAMAGED and state == State.DAMAGED:
		reset_state()
	state = s as State
	contact_count = int(d.get("contacts", contact_count))
