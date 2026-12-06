class_name ReplayPlayer
extends Node
## 스냅샷 재생기(A5-20~22). 리플레이 파일을 읽어 스냅샷을 보간하고 지게차·NPC·화물·야간 값을 장면에 직접 적용한다.
## 물리는 쓰지 않는다(재생 시작 시 차량·화물 얼림). 틱은 녹화 시작 = 0 기준. A4 뷰어 UI가 이 API를 쓴다.
## 보간: 위치 선형, 회전 slerp, 비율 선형, 플래그는 앞 스냅샷 값. 조작부 자세는 inputs에서 틱 단위로 복원.

signal tick_changed(tick: int)
signal finished
signal loaded(ok: bool, error: String)
signal data_loaded(replay: Dictionary)

const SPEEDS := [0.25, 0.5, 1.0, 2.0, 4.0]
const LERP_KEYS := ["lift", "tilt", "shift", "speed_kmh", "steer_angle", "wheel_travel", "tip_risk",
	"fork_tip_height", "lateral_accel", "load_mass"]

## false면 장면에 손대지 않고 값만 계산(목록 미리보기·테스트).
@export var apply_to_scene := true
## 뷰어의 재생 대상. 비워 두면 전체 트리에서 재생 그룹을 찾는다.
@export var scene_root: Node

var header: Dictionary = {}
var events: Array = []
var snapshots: Array = []
var inputs: Array = []
var data: Dictionary = {}
var error := ""
var path := ""
var playing := false
var speed := 1.0
var duration_ticks := 0
var current_tick: int:
	get:
		return int(floor(_pos + 0.0001))

var _pos := 0.0
var _input_ticks := PackedInt64Array()
var _input_states: Array[Contracts.InputState] = []
var _engaged := false


## 파일 읽기. 성공 시 0틱 상태를 적용하고 loaded(true, "").
func load(file_path: String) -> bool:
	var io := ReplayIO.new()
	var d := io.read(file_path)
	path = file_path
	if d.is_empty():
		error = io.error
		loaded.emit(false, error)
		return false
	return _start_playback(d)


## 메모리의 리플레이 Dictionary로 시작(합성 데이터·녹화 직후).
func load_data(d: Dictionary) -> bool:
	var io := ReplayIO.new()
	if not io.validate(d):
		error = io.error
		loaded.emit(false, error)
		return false
	return _start_playback(d)


func _start_playback(d: Dictionary) -> bool:
	if (d["snapshots"] as Array).is_empty():
		error = "리플레이에 스냅샷이 없습니다."
		loaded.emit(false, error)
		return false
	data = d
	header = d["header"]
	events = d["events"]
	snapshots = d["snapshots"]
	inputs = d["inputs"]
	duration_ticks = int(snapshots[-1]["tick"])
	_input_ticks.clear()
	_input_states.clear()
	var input_state := Contracts.InputState.new()
	for delta in inputs:
		input_state.apply_dict(delta["in"])
		_input_ticks.append(int(delta["tick"]))
		_input_states.append(input_state.duplicate_state())
	error = ""
	playing = false
	_pos = 0.0
	_engaged = false
	data_loaded.emit(data)
	prepare_scene()
	_apply(0.0)
	loaded.emit(true, "")
	return true


func play() -> void:
	if snapshots.is_empty():
		return
	if current_tick >= duration_ticks:
		_pos = 0.0
	playing = true


func pause() -> void:
	playing = false


func toggle() -> void:
	if playing:
		pause()
	else:
		play()


func seek(tick: int) -> void:
	if snapshots.is_empty():
		return
	_pos = clampf(float(tick), 0.0, float(duration_ticks))
	_apply(_pos)


func set_speed(x: float) -> void:
	speed = clampf(x, 0.05, 16.0)


func _process(delta: float) -> void:
	if not playing or snapshots.is_empty():
		return
	_pos += delta * Contracts.PHYSICS_HZ * speed
	if _pos >= duration_ticks:
		_pos = float(duration_ticks)
		_apply(_pos)
		playing = false
		finished.emit()
		return
	_apply(_pos)


## 재생 중 다른 시스템이 상태를 바꾸지 않도록 차량·화물 얼리고 NPC 처리를 멈춘다.
func prepare_scene() -> void:
	if _engaged or not apply_to_scene or not is_inside_tree():
		return
	_engaged = true
	var tree := get_tree()
	ReplayProbe.set_vehicle_frozen(ReplayProbe.find_vehicle(tree, scene_root), true)
	var spawner := ReplayProbe.find_npc_spawner(tree, scene_root)
	if spawner and spawner.has_method("set_replay_mode"):
		spawner.call("set_replay_mode", true)
	else:
		for n in tree.get_nodes_in_group(Contracts.GROUP_NPC):
			if scene_root == null or scene_root.is_ancestor_of(n):
				n.process_mode = Node.PROCESS_MODE_DISABLED
	for c in tree.get_nodes_in_group(Contracts.GROUP_CARGO):
		if c is RigidBody3D and (scene_root == null or scene_root.is_ancestor_of(c)):
			(c as RigidBody3D).freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
			(c as RigidBody3D).freeze = true


func _apply(pos: float) -> void:
	var snap := interpolated_snapshot(pos)
	if apply_to_scene and is_inside_tree():
		var tree := get_tree()
		var tick := int(floor(pos + 0.0001))
		ReplayProbe.apply_vehicle(ReplayProbe.find_vehicle(tree, scene_root), snap["forklift"], input_at(tick), pos / Contracts.PHYSICS_HZ)
		ReplayProbe.apply_npcs(tree, snap.get("npcs", []), scene_root)
		ReplayProbe.apply_cargo(tree, snap.get("cargo", []), true, scene_root)
		if scene_root and header.get("map_id") == Contracts.HARBOR_MAP_ID:
			var traffic := scene_root.get_node_or_null("HarborMap/Traffic")
			if traffic:
				traffic.apply_replay_distances(snap.get("harbor_traffic", []), pos / Contracts.PHYSICS_HZ)
		var nc := tree.root.get_node_or_null("NightCycle")
		if nc and nc.has_method("set_night"):
			nc.call("set_night", float(snap.get("night_factor", 0.0)), true)
	tick_changed.emit(int(floor(pos + 0.0001)))


## pos(틱, 소수 허용) 시점의 보간 스냅샷.
func interpolated_snapshot(pos: float) -> Dictionary:
	if snapshots.is_empty():
		return {}
	var i := _index_at(pos)
	var a: Dictionary = snapshots[i]
	if i >= snapshots.size() - 1:
		return a
	var b: Dictionary = snapshots[i + 1]
	var ta := float(a["tick"])
	var tb := float(b["tick"])
	var w := clampf((pos - ta) / maxf(tb - ta, 0.0001), 0.0, 1.0)
	if w <= 0.0:
		return a
	var blended := {
		"tick": pos,
		"forklift": _lerp_forklift(a["forklift"], b["forklift"], w),
		"npcs": _lerp_list(a.get("npcs", []), b.get("npcs", []), w, true),
		"cargo": _lerp_list(a.get("cargo", []), b.get("cargo", []), w, false),
		"night_factor": lerpf(float(a.get("night_factor", 0.0)), float(b.get("night_factor", 0.0)), w),
	}
	var traffic_a: Array = a.get("harbor_traffic", [])
	var traffic_b: Array = b.get("harbor_traffic", [])
	if not traffic_a.is_empty() and traffic_a.size() == traffic_b.size():
		var distances: Array = []
		for index in traffic_a.size():
			distances.append(lerpf(float(traffic_a[index]), float(traffic_b[index]), w))
		blended["harbor_traffic"] = distances
	return blended


## 재생 위치의 차량 상태(HUD 표시용).
func state_at(pos: float) -> Contracts.VehicleState:
	var s := interpolated_snapshot(pos)
	return ReplayProbe.state_from_snapshot(s.get("forklift", {}), int(pos))


func input_at(tick: int) -> Contracts.InputState:
	var index := _input_ticks.bsearch(clampi(tick, 0, duration_ticks), false) - 1
	return _input_states[index].duplicate_state() if index >= 0 else Contracts.InputState.new()


func recorded_view() -> Dictionary:
	if snapshots.is_empty():
		return {}
	var index := _index_at(_pos)
	var first: Dictionary = snapshots[index]
	var a: Dictionary = first.get("view", {})
	if a.is_empty():
		return {}
	if index == snapshots.size() - 1:
		return a
	var second: Dictionary = snapshots[index + 1]
	var b: Dictionary = second.get("view", {})
	if a.get("mode") != b.get("mode"):
		return a
	var weight := clampf(inverse_lerp(float(first.tick), float(second.tick), _pos), 0.0, 1.0)
	return {"mode": a.mode, "fov": lerpf(float(a.fov), float(b.fov), weight),
		"pos": _lerp_arr(a.pos, b.pos, weight), "rot": _slerp_arr(a.rot, b.rot, weight)}


## [from_tick, to_tick] 사이 이벤트(signal 필터 선택).
func events_between(from_tick: int, to_tick: int, signal_name := "") -> Array:
	var out: Array = []
	for e in events:
		var t := int(e.get("tick", 0))
		if t >= from_tick and t <= to_tick and (signal_name == "" or e.get("signal") == signal_name):
			out.append(e)
	return out


func _index_at(pos: float) -> int:
	var lo := 0
	var hi := snapshots.size() - 1
	while lo < hi:
		var mid := (lo + hi + 1) >> 1
		if float(snapshots[mid]["tick"]) <= pos + 0.0001:
			lo = mid
		else:
			hi = mid - 1
	return lo


static func _lerp_forklift(a: Dictionary, b: Dictionary, w: float) -> Dictionary:
	var out := a.duplicate()
	out["pos"] = _lerp_arr(a.get("pos", [0, 0, 0]), b.get("pos", [0, 0, 0]), w)
	out["vel"] = _lerp_arr(a.get("vel", [0, 0, 0]), b.get("vel", [0, 0, 0]), w)
	out["ang_vel"] = _lerp_arr(a.get("ang_vel", [0, 0, 0]), b.get("ang_vel", [0, 0, 0]), w)
	out["rot"] = _slerp_arr(a.get("rot", [0, 0, 0, 1]), b.get("rot", [0, 0, 0, 1]), w)
	for k in LERP_KEYS:
		if a.has(k) and b.has(k):
			out[k] = lerpf(float(a[k]), float(b[k]), w)
	return out


static func _lerp_list(a: Array, b: Array, w: float, npc: bool) -> Array:
	var by_id := {}
	for e in b:
		by_id[str(e.get("id", ""))] = e
	var out: Array = []
	for e in a:
		var o: Dictionary = (e as Dictionary).duplicate()
		var other: Variant = by_id.get(str(e.get("id", "")))
		if other is Dictionary:
			o["pos"] = _lerp_arr(e.get("pos", [0, 0, 0]), other.get("pos", [0, 0, 0]), w)
			if npc:
				o["yaw"] = lerp_angle(float(e.get("yaw", 0.0)), float(other.get("yaw", 0.0)), w)
			elif e.has("rot"):
				o["rot"] = _slerp_arr(e["rot"], other.get("rot", e["rot"]), w)
		out.append(o)
	return out


static func _lerp_arr(a: Array, b: Array, w: float) -> Array:
	return [lerpf(float(a[0]), float(b[0]), w), lerpf(float(a[1]), float(b[1]), w), lerpf(float(a[2]), float(b[2]), w)]


static func _slerp_arr(a: Array, b: Array, w: float) -> Array:
	var qa := Quaternion(float(a[0]), float(a[1]), float(a[2]), float(a[3])).normalized()
	var qb := Quaternion(float(b[0]), float(b[1]), float(b[2]), float(b[3])).normalized()
	var q := qa.slerp(qb, w)
	return [q.x, q.y, q.z, q.w]
