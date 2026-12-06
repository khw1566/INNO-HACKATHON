class_name Pedestrian
extends CharacterBody3D
## 보행자 NPC(A3 3.1~3.2). 경로(폴리라인)를 따라 걷고, 지게차를 인지하면 양보·놀람, 충돌 시 넘어진다.
## 이동은 결정적 운동학(경로 샘플링)이라 지게차에 밀리지 않는다. 지게차 정보는 그룹 "forklift"의 get_state()만 읽는다.

signal state_changed(npc: Pedestrian, from_state: String, to_state: String)
signal route_finished(npc: Pedestrian)
signal hit(npc: Pedestrian, info: Dictionary)

const IDLE := "IDLE"
const WALK := "WALK"
const DISTRACTED := "DISTRACTED"
const YIELD := "YIELD"
const STARTLED := "STARTLED"
const CROSSING := "CROSSING"
const HIT := "HIT"
const WORK := "WORK"  # 추가 상태: 쪼그려 앉아 작업(통로 막힘). 이동 없음, 경적에 일어나 비켜섬.
const STATES := [IDLE, WALK, DISTRACTED, YIELD, STARTLED, CROSSING, HIT, WORK]

const DT := 1.0 / 60.0
const FAR_DISTANCE := 30.0
const FAR_TICKS := 4
const WALK_SPEED := 1.3
const DISTRACTED_SPEED := 0.9
const TURN_RATE := 4.0  # rad/s
const AWARE_RADIUS := 8.0
const AWARE_FORGET := 10.0
const FOV_HALF_DEG := 70.0
const HORN_RADIUS := 10.0
const REVERSE_ALARM_RADIUS := 10.0
const DISTRACTED_NOTICE_PER_S := 0.3
const YIELD_DIST := 4.0
const YIELD_RELEASE_DIST := 4.5
const YIELD_RELEASE_STOPPED_S := 2.0
const STARTLE_DIST := 1.5
const STARTLE_FREEZE_S := 0.5
const STARTLE_BACK_M := 1.0
const STARTLE_BACK_S := 0.7
const HIT_MIN_SPEED := 0.15  # m/s, 지게차가 이보다 느리면 접촉해도 충돌로 보지 않는다
const IDLE_RANGE := Vector2(2.0, 6.0)
const COLLISION_REPORT_DELAY_TICKS := 2
## 지게차 근사 외곽 박스(차량 로컬, 루트 = 앞액슬 지면점, +Z = 포크 전방).
const HULL_X := 0.62
const HULL_Z_MIN := -2.05
const HULL_Z_MAX := 1.25
const BODY_RADIUS := 0.3

var entity_id := ""
var role := "worker"
var state := IDLE
var prev_move_state := WALK
var state_time := 0.0
var aware := false
var distracted := false
var speed := WALK_SPEED
var speed_override := -1.0
var loop_route := false
var pingpong := false
var despawn_at_end := false
var ignore_awareness_until_m := -1.0  # CROSSING: 이 경로 거리까지는 인지 무시(경적 제외)
var replay_driven := false
var rng := RandomNumberGenerator.new()

var _route: PackedVector3Array = PackedVector3Array()
var _cum: PackedFloat32Array = PackedFloat32Array()
var _offset := 0.0
var _dir := 1
var _idle_s := 3.0
var _yaw := 0.0
var _stopped_s := 0.0
var _back_from := Vector3.ZERO
var _back_to := Vector3.ZERO
var _hit_info := {}
var _collision_seen_tick := -100000
var _pending_report_tick := -1
var _route_end_state := IDLE
var _bubble_s := 0.0
var _far_ticks := 0
var _step_dt := DT

@onready var visual: Node3D = get_node_or_null("Visual")
@onready var bubble: Label3D = get_node_or_null("Bubble")


func _ready() -> void:
	add_to_group(Contracts.GROUP_NPC)
	collision_layer = Contracts.LAYER_NPC
	collision_mask = Contracts.LAYER_WORLD | Contracts.LAYER_FORKLIFT | Contracts.LAYER_FORKS | Contracts.LAYER_BUILDING
	if entity_id == "":
		entity_id = String(name)
	set_meta("entity_id", entity_id)
	set_meta("npc_id", entity_id)
	set_meta("role", role)
	_yaw = rotation.y
	if visual and visual.has_method("setup"):
		visual.call("setup", role)
	if not EventBus.collision.is_connected(_on_collision):
		EventBus.collision.connect(_on_collision)
	_show_bubble("", 0.0)


## spawner가 _ready 전에 부른다.
func configure(id: String, npc_role: String, seed_value: int) -> void:
	entity_id = id
	role = npc_role
	name = id
	rng.seed = seed_value


## 월드 좌표 폴리라인을 경로로 설정. start_offset은 경로 거리(m).
func set_route(points: PackedVector3Array, start_offset := 0.0) -> void:
	_route = points
	_cum = PackedFloat32Array()
	var acc := 0.0
	for i in range(points.size()):
		if i > 0:
			acc += points[i].distance_to(points[i - 1])
		_cum.append(acc)
	_offset = clampf(start_offset, 0.0, route_length())
	_dir = 1
	if points.size() > 0:
		global_position = sample_route(_offset)
		var ahead := sample_route(minf(_offset + 0.5, route_length()))
		if ahead.distance_to(global_position) > 0.01:
			_yaw = _yaw_toward(ahead)
			rotation.y = _yaw


func route_length() -> float:
	return _cum[_cum.size() - 1] if _cum.size() > 0 else 0.0


func route_offset() -> float:
	return _offset


func route_points() -> PackedVector3Array:
	return _route


func sample_route(s: float) -> Vector3:
	if _route.is_empty():
		return global_position
	if _route.size() == 1 or s <= 0.0:
		return _route[0]
	for i in range(1, _route.size()):
		if s <= _cum[i]:
			var seg := _cum[i] - _cum[i - 1]
			var f := 0.0 if seg <= 0.0001 else (s - _cum[i - 1]) / seg
			return _route[i - 1].lerp(_route[i], f)
	return _route[_route.size() - 1]


## 점 p에 가장 가까운 경로 거리.
func project_on_route(p: Vector3) -> float:
	var best := 0.0
	var best_d := INF
	for i in range(1, _route.size()):
		var a := _route[i - 1]
		var b := _route[i]
		var ab := b - a
		ab.y = 0.0
		var len2 := ab.length_squared()
		var f := 0.0 if len2 < 0.0001 else clampf((Vector3(p.x - a.x, 0, p.z - a.z)).dot(ab) / len2, 0.0, 1.0)
		var q := a.lerp(b, f)
		var d := Vector2(q.x - p.x, q.z - p.z).length()
		if d < best_d:
			best_d = d
			best = _cum[i - 1] + f * (_cum[i] - _cum[i - 1])
	return best


func set_state(new_state: String) -> void:
	if new_state == state:
		return
	var old := state
	if old in [WALK, DISTRACTED, CROSSING]:
		prev_move_state = old
	state = new_state
	state_time = 0.0
	_stopped_s = 0.0
	match new_state:
		IDLE:
			_idle_s = rng.randf_range(IDLE_RANGE.x, IDLE_RANGE.y)
		STARTLED:
			_show_bubble("앗!", 1.5)
		YIELD:
			_show_bubble("!", 1.2)
		HIT:
			_show_bubble("", 0.0)
	if visual and visual.has_method("set_pose"):
		visual.call("set_pose", new_state, distracted)
	state_changed.emit(self, old, new_state)


func start_walking(walk_distracted := false) -> void:
	distracted = walk_distracted
	set_state(DISTRACTED if distracted else WALK)
	if visual and visual.has_method("set_pose"):
		visual.call("set_pose", state, distracted)


func start_crossing(cross_speed: float, ignore_until_m: float, with_phone: bool) -> void:
	distracted = with_phone
	speed_override = cross_speed
	ignore_awareness_until_m = ignore_until_m
	set_state(CROSSING)
	if visual and visual.has_method("set_pose"):
		visual.call("set_pose", state, distracted)


func is_hit() -> bool:
	return state == HIT


func current_speed() -> float:
	if speed_override > 0.0:
		return speed_override
	return DISTRACTED_SPEED if state == DISTRACTED else WALK_SPEED


func _physics_process(_delta: float) -> void:
	if replay_driven or SimClock.paused:
		return
	if _pending_report_tick >= 0 and SimClock.tick >= _pending_report_tick:
		_report_collision()
	if state == HIT:
		state_time += DT
		if visual:
			visual.call("animate", DT, state, 0.0)
		return
	var fk := forklift_info()
	_far_ticks += 1
	if not fk.is_empty() and float(fk["dist"]) > FAR_DISTANCE and _far_ticks < FAR_TICKS:
		return
	_step_dt = DT * _far_ticks
	_far_ticks = 0
	_tick_bubble()
	state_time += _step_dt
	if not fk.is_empty():
		_check_hit(fk)
		if state == HIT:
			return
		_update_awareness(fk)
	match state:
		IDLE:
			if state_time >= _idle_s and not _route.is_empty():
				if _offset >= route_length() - 0.01 and not (loop_route or pingpong):
					pass
				else:
					start_walking(distracted)
		WALK, DISTRACTED, CROSSING:
			_react_while_moving(fk)
			if state in [WALK, DISTRACTED, CROSSING]:
				_advance(current_speed())
		YIELD:
			_tick_yield(fk)
		STARTLED:
			_tick_startled(fk)
		WORK:
			if not fk.is_empty() and bool(fk["horn"]) and float(fk["dist"]) <= HORN_RADIUS and state_time > 0.5:
				_show_bubble("지나가세요", 1.5)
	if visual and visual.has_method("animate"):
		var camera := get_viewport().get_camera_3d()
		var on_screen := camera == null or camera.is_position_in_frustum(global_position + Vector3.UP * 0.9)
		var animation_speed := current_speed() if on_screen and state in [WALK, DISTRACTED, CROSSING] else 0.0
		visual.call("animate", _step_dt, state, animation_speed)


func _advance(v: float) -> void:
	if _route.size() < 2:
		return
	var len := route_length()
	_offset += v * _step_dt * float(_dir)
	if _offset >= len or _offset <= 0.0:
		if loop_route and _route[0].distance_to(_route[_route.size() - 1]) < 0.05:
			_offset = fposmod(_offset, len)
		elif pingpong:
			_offset = clampf(_offset, 0.0, len)
			_dir = -_dir
			set_state(IDLE)
		else:
			_offset = clampf(_offset, 0.0, len)
			_place(sample_route(_offset))
			route_finished.emit(self)
			if state != HIT:
				speed_override = -1.0
				set_state(IDLE)
			return
	var p := sample_route(_offset)
	var ahead := sample_route(clampf(_offset + 0.4 * float(_dir), 0.0, len))
	_place(p)
	if ahead.distance_to(p) > 0.01:
		_turn_toward(ahead)


func _place(p: Vector3) -> void:
	global_position = p


func _turn_toward(target: Vector3) -> void:
	var want := _yaw_toward(target)
	var d := wrapf(want - _yaw, -PI, PI)
	_yaw += clampf(d, -TURN_RATE * _step_dt, TURN_RATE * _step_dt)
	rotation.y = _yaw


func _yaw_toward(target: Vector3) -> float:
	var d := target - global_position
	return atan2(d.x, d.z)


## 지게차 상태 요약: pos(루트), fwd, vel, speed(m/s), horn, reverse, dist(외곽 박스까지), tip_risk, headlamps, beacon.
func forklift_info() -> Dictionary:
	var fk := get_tree().get_first_node_in_group(Contracts.GROUP_FORKLIFT) if is_inside_tree() else null
	return Pedestrian.describe_forklift(fk, global_position)


static func describe_forklift(fk: Node, from: Vector3) -> Dictionary:
	if fk == null or not (fk is Node3D):
		return {}
	var xf: Transform3D = (fk as Node3D).global_transform
	var vel := Vector3.ZERO
	var horn := false
	var dir := 0
	var speed_kmh := 0.0
	var tip := 0.0
	var lamps := false
	var beacon := false
	if fk.has_method("get_state"):
		var st: Variant = fk.call("get_state")
		if st != null:
			xf = st.transform
			vel = st.linear_velocity
			horn = st.horn
			dir = st.direction
			speed_kmh = st.speed_kmh
			tip = st.tip_risk
			lamps = st.headlamps
			beacon = st.beacon
	elif fk is RigidBody3D:
		vel = (fk as RigidBody3D).linear_velocity
	var local := xf.affine_inverse() * from
	var dx := maxf(absf(local.x) - HULL_X, 0.0)
	var dz := maxf(maxf(HULL_Z_MIN - local.z, local.z - HULL_Z_MAX), 0.0)
	var hull_dist := Vector2(dx, dz).length()
	var fwd := xf.basis.z.normalized()
	var reversing := dir < 0 or speed_kmh < -0.5
	return {"node": fk, "pos": xf.origin, "xf": xf, "fwd": fwd, "vel": vel, "speed": Vector2(vel.x, vel.z).length(),
		"speed_kmh": speed_kmh, "horn": horn, "reverse": reversing, "dist": hull_dist, "local": local,
		"tip_risk": tip, "headlamps": lamps, "beacon": beacon}


func _update_awareness(fk: Dictionary) -> void:
	var dist: float = fk["dist"]
	if aware and dist > AWARE_FORGET:
		aware = false
	if aware or dist > REVERSE_ALARM_RADIUS:
		return
	var horn_heard: bool = bool(fk["horn"]) and dist <= HORN_RADIUS
	var alarm_heard: bool = bool(fk["reverse"]) and float(fk["speed"]) > 0.1 and dist <= REVERSE_ALARM_RADIUS
	var to_fk: Vector3 = fk["pos"] - global_position
	to_fk.y = 0.0
	var facing := Vector3(sin(_yaw), 0.0, cos(_yaw))
	var in_fov := dist <= AWARE_RADIUS and (
		to_fk.length() < 0.01 or rad_to_deg(facing.angle_to(to_fk.normalized())) <= FOV_HALF_DEG)
	if state == CROSSING and _offset < ignore_awareness_until_m:
		in_fov = false
		alarm_heard = false
	if distracted and state in [DISTRACTED, CROSSING]:
		# 휴대폰을 보는 중: 시야로만, 초당 30% 확률.
		if in_fov and rng.randf() < 1.0 - pow(1.0 - DISTRACTED_NOTICE_PER_S, _step_dt):
			aware = true
		return
	if in_fov or horn_heard or alarm_heard:
		aware = true


func _approaching(fk: Dictionary) -> bool:
	var to_me: Vector3 = global_position - fk["pos"]
	to_me.y = 0.0
	var v: Vector3 = fk["vel"]
	v.y = 0.0
	return float(fk["speed"]) > 0.3 and v.dot(to_me.normalized()) > 0.2


func _react_while_moving(fk: Dictionary) -> void:
	if fk.is_empty():
		return
	var dist: float = fk["dist"]
	var horn_near: bool = bool(fk["horn"]) and dist <= HORN_RADIUS
	if distracted and state in [DISTRACTED, CROSSING] and (horn_near or dist <= STARTLE_DIST):
		aware = true
		_begin_startle(fk)
		return
	if aware and dist <= YIELD_DIST and _approaching(fk):
		if state == CROSSING and _offset < ignore_awareness_until_m and not horn_near:
			return
		set_state(YIELD)


func _tick_yield(fk: Dictionary) -> void:
	if fk.is_empty():
		_resume()
		return
	_turn_toward(fk["pos"])
	var dist: float = fk["dist"]
	if float(fk["speed"]) < 0.15:
		_stopped_s += _step_dt
	else:
		_stopped_s = 0.0
	if dist <= STARTLE_DIST * 0.7 and _approaching(fk):
		_begin_startle(fk)
		return
	if dist > YIELD_RELEASE_DIST or _stopped_s >= YIELD_RELEASE_STOPPED_S:
		if _stopped_s >= YIELD_RELEASE_STOPPED_S:
			_show_bubble("지나갈게요", 1.5)
		_resume()


func _resume() -> void:
	if prev_move_state == CROSSING:
		ignore_awareness_until_m = -1.0
	var next := prev_move_state if prev_move_state in [WALK, DISTRACTED, CROSSING] else WALK
	# 놀란 뒤에는 휴대폰을 내려놓는다.
	if next == DISTRACTED and aware:
		distracted = false
		next = WALK
	set_state(next)
	if visual and visual.has_method("set_pose"):
		visual.call("set_pose", state, distracted)


func _begin_startle(fk: Dictionary) -> void:
	set_state(STARTLED)
	distracted = false
	var away: Vector3 = global_position - fk["pos"]
	away.y = 0.0
	away = away.normalized() if away.length() > 0.01 else -Vector3(sin(_yaw), 0, cos(_yaw))
	_back_from = global_position
	_back_to = global_position + away * STARTLE_BACK_M


func _tick_startled(fk: Dictionary) -> void:
	if not fk.is_empty():
		_turn_toward(fk["pos"])
	if state_time <= STARTLE_FREEZE_S:
		return
	var f := clampf((state_time - STARTLE_FREEZE_S) / STARTLE_BACK_S, 0.0, 1.0)
	_place(_back_from.lerp(_back_to, f))
	if f >= 1.0:
		# 물러난 자리에서 경로로 다시 붙는다.
		if not _route.is_empty():
			_offset = project_on_route(global_position)
		set_state(YIELD)


func _check_hit(fk: Dictionary) -> void:
	if float(fk["dist"]) > BODY_RADIUS:
		return
	if float(fk["speed"]) < HIT_MIN_SPEED:
		return
	take_hit({"speed_kmh": absf(float(fk["speed_kmh"])) if float(fk["speed_kmh"]) != 0.0 else float(fk["speed"]) * 3.6,
		"source": "npc_contact"})


## 충돌 반응(넘어짐). EventBus.collision 수신 또는 접촉 검사에서 호출.
func take_hit(info: Dictionary = {}) -> void:
	if state == HIT:
		return
	_hit_info = info.duplicate()
	_hit_info["entity_id"] = entity_id
	_hit_info["tick"] = SimClock.tick
	set_state(HIT)
	if visual and visual.has_method("fall"):
		var fk := forklift_info()
		var push := Vector3.FORWARD
		if not fk.is_empty():
			push = global_position - fk["pos"]
		var hit_speed := float(info.get("speed_kmh", 7.0)) / 3.6
		visual.call("fall", push, hit_speed)
	hit.emit(self, _hit_info)
	# 차량(A2)이 같은 충돌을 보고하지 않으면 2틱 뒤 대신 보고한다(중복 방지).
	if SimClock.tick - _collision_seen_tick > COLLISION_REPORT_DELAY_TICKS * 2:
		_pending_report_tick = SimClock.tick + COLLISION_REPORT_DELAY_TICKS


func _report_collision() -> void:
	_pending_report_tick = -1
	if SimClock.tick - _collision_seen_tick <= COLLISION_REPORT_DELAY_TICKS * 2:
		return
	EventBus.emit_event(&"collision", {"other_id": entity_id, "kind": "npc", "impulse": 0.0,
		"speed_kmh": float(_hit_info.get("speed_kmh", 0.0)), "reporter": "npc",
		"pos": [global_position.x, global_position.y, global_position.z]})


func _on_collision(e: Dictionary) -> void:
	if String(e.get("other_id", "")) != entity_id:
		return
	if String(e.get("reporter", "")) == "npc":
		return
	_collision_seen_tick = int(e.get("tick", SimClock.tick))
	_pending_report_tick = -1
	take_hit({"speed_kmh": float(e.get("speed_kmh", 0.0)), "source": "vehicle"})


func _show_bubble(text: String, seconds: float) -> void:
	if bubble == null:
		return
	bubble.text = text
	bubble.visible = text != ""
	_bubble_s = seconds


func _tick_bubble() -> void:
	if _bubble_s > 0.0:
		_bubble_s -= _step_dt
		if _bubble_s <= 0.0 and bubble:
			bubble.visible = false
	if bubble and state == DISTRACTED and not bubble.visible:
		bubble.text = "..."
		bubble.visible = true
		_bubble_s = 0.0


## 리플레이·스냅샷용(A5). state는 소문자.
func snapshot() -> Dictionary:
	var p := global_position
	return {"id": entity_id, "role": role, "pos": [p.x, p.y, p.z], "yaw": _yaw, "state": state.to_lower(),
		"distracted": distracted}


func apply_snapshot(d: Dictionary) -> void:
	replay_driven = true
	var p: Array = d.get("pos", [global_position.x, global_position.y, global_position.z])
	global_position = Vector3(float(p[0]), float(p[1]), float(p[2]))
	_yaw = float(d.get("yaw", _yaw))
	rotation.y = _yaw
	var st := String(d.get("state", "idle")).to_upper()
	distracted = bool(d.get("distracted", false))
	if st != state and st in STATES:
		var old := state
		state = st
		if visual and visual.has_method("set_pose"):
			visual.call("set_pose", st, distracted)
		if st == HIT and visual and visual.has_method("fall"):
			visual.call("fall", Vector3.FORWARD)
		state_changed.emit(self, old, st)
	if visual and visual.has_method("animate"):
		visual.call("animate", DT, state, WALK_SPEED if state in [WALK, DISTRACTED, CROSSING] else 0.0)
