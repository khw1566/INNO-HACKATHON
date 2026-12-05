class_name NpcSpawner
extends Node3D
## 보행자 스포너(A3 3.4). 맵의 npc_spawn·npc_path 그룹을 찾아 배경 인원(3~5명)을 시드 기반으로 배치하고,
## 위험 디렉터가 부르는 spawn/despawn API와 리플레이용 snapshot/apply_snapshot을 제공한다.
## main.tscn의 Npcs 자리에 두면 main.gd가 setup(main)을 부른다. 그룹 "npc_spawner"로 찾는다.

signal npc_spawned(npc: Pedestrian)
signal npc_despawned(entity_id: String)

const PEDESTRIAN_SCENE := "res://scenes/npc/pedestrian.tscn"
const GROUP_SPAWNER := "npc_spawner"
const BACKGROUND_MIN := 3
const BACKGROUND_MAX := 5
## 배경 루틴 후보(A3-20). 위에서부터 우선. path_id가 맵에 없으면 건너뛴다.
const BACKGROUND_PLAN := [
	{"role": "guard", "path_id": "p_dock_patrol", "mode": "loop", "tag": "patrol"},
	{"role": "worker", "path_id": "p_dorm_warehouse", "mode": "pingpong", "tag": "commute"},
	{"role": "guard", "path_id": "p_gate_guard", "mode": "pingpong", "tag": "gate"},
	{"role": "worker", "path_id": "p_dorm_toilet", "mode": "pingpong", "tag": "toilet"},
	{"role": "visitor", "path_id": "p_guard_warehouse", "mode": "pingpong", "tag": "visit"},
]

@export var spawn_background := true
@export var seed_override := -1

var rng := RandomNumberGenerator.new()
var _scene: PackedScene
var _npcs: Dictionary = {}  # entity_id -> Pedestrian
var _order: Array[String] = []
var _counter := 0
var _seed := 0
## 역할별 GLB를 씬 준비 때 미리 읽어 둔다. 위험 이벤트가 처음 보는 역할을 등장시킬 때
## 2~3 MB GLB를 물리 틱 안에서 디스크로 읽으며 140 ms 정지가 나던 문제(F1-3) 방지.
var _model_cache: Array[Resource] = []


func _ready() -> void:
	add_to_group(GROUP_SPAWNER)
	_scene = load(PEDESTRIAN_SCENE) as PackedScene
	for role in ["worker", "guard", "visitor"]:
		var path := "res://assets/npc/%s/npc_%s_walk.glb" % [role, role]
		if ResourceLoader.exists(path):
			_model_cache.append(load(path))


func setup(_main: Node = null) -> void:
	reset(seed_override if seed_override >= 0 else GameConfig.seed)
	if spawn_background:
		spawn_background_population()


## 모두 지우고 시드 재설정.
func reset(seed_value: int) -> void:
	for id in _order.duplicate():
		despawn(id)
	_counter = 0
	_seed = seed_value
	rng.seed = seed_value


func spawn_background_population() -> Array[Pedestrian]:
	var out: Array[Pedestrian] = []
	var avail: Array = []
	for plan in BACKGROUND_PLAN:
		if find_path(plan["path_id"]) != null:
			avail.append(plan)
	if avail.is_empty():
		return out
	var want := rng.randi_range(BACKGROUND_MIN, BACKGROUND_MAX)
	var i := 0
	while out.size() < want and i < want * 2:
		var plan: Dictionary = avail[i % avail.size()]
		i += 1
		var path := find_path(plan["path_id"])
		var pts := path_points(path)
		var length := _polyline_length(pts)
		var opts := {"start_offset": rng.randf_range(0.0, length), "prefix": "bg_" + String(plan["tag"]),
			"loop": plan["mode"] == "loop", "pingpong": plan["mode"] == "pingpong"}
		var npc := spawn(plan["role"], plan["path_id"], "IDLE" if rng.randf() < 0.4 else "WALK", opts)
		if npc:
			npc.set_meta("background", true)
			out.append(npc)
	return out


## role: worker|guard|visitor. path_id가 ""이면 options.route(PackedVector3Array) 또는 options.position 사용.
## options: route, position, yaw, distracted, start_offset, loop, pingpong, despawn_at_end, entity_id, prefix.
func spawn(role: String, path_id: String, start_state := "WALK", options := {}) -> Pedestrian:
	var pts := PackedVector3Array()
	if options.has("route"):
		pts = options["route"]
	elif path_id != "":
		var path := find_path(path_id)
		if path == null:
			push_warning("NpcSpawner: 경로 '%s'를 찾을 수 없습니다." % path_id)
			return null
		pts = path_points(path)
	_counter += 1
	var prefix := String(options.get("prefix", role))
	var id := String(options.get("entity_id", "npc_%s_%02d" % [prefix, _counter]))
	if _npcs.has(id):
		despawn(id)
	var npc := _scene.instantiate() as Pedestrian
	npc.configure(id, role, hash([_seed, _counter, id]))
	npc.loop_route = bool(options.get("loop", false))
	npc.pingpong = bool(options.get("pingpong", false))
	npc.despawn_at_end = bool(options.get("despawn_at_end", false))
	npc.distracted = bool(options.get("distracted", false))
	add_child(npc)
	if pts.size() > 0:
		npc.set_route(pts, float(options.get("start_offset", 0.0)))
	else:
		var p: Vector3 = options.get("position", Vector3.ZERO)
		npc.global_position = p
		npc.rotation.y = float(options.get("yaw", 0.0))
	_npcs[id] = npc
	_order.append(id)
	npc.route_finished.connect(_on_route_finished)
	match start_state:
		"WALK", "DISTRACTED":
			npc.start_walking(npc.distracted or start_state == "DISTRACTED")
		"IDLE":
			npc.set_state(Pedestrian.IDLE)
		_:
			npc.set_state(start_state)
	npc_spawned.emit(npc)
	return npc


func despawn(entity_id: String) -> void:
	if not _npcs.has(entity_id):
		return
	var npc: Pedestrian = _npcs[entity_id]
	_npcs.erase(entity_id)
	_order.erase(entity_id)
	if is_instance_valid(npc):
		npc.remove_from_group(Contracts.GROUP_NPC)
		npc.queue_free()
	npc_despawned.emit(entity_id)


func get_npc(entity_id: String) -> Pedestrian:
	return _npcs.get(entity_id) as Pedestrian


func get_npcs() -> Array[Pedestrian]:
	var out: Array[Pedestrian] = []
	for id in _order:
		out.append(_npcs[id])
	return out


## [{id, role, pos, yaw, state, distracted}] 스폰 순서대로.
func snapshot() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in _order:
		out.append((_npcs[id] as Pedestrian).snapshot())
	return out


## 리플레이 재생: 없는 NPC는 만들고, 목록에 없는 NPC는 지운다. 로직은 멈추고 변환만 적용.
func apply_snapshot(arr: Array) -> void:
	var seen := {}
	for d in arr:
		var id := String(d.get("id", ""))
		if id == "":
			continue
		seen[id] = true
		var npc := get_npc(id)
		if npc == null:
			npc = _scene.instantiate() as Pedestrian
			npc.configure(id, String(d.get("role", "worker")), 0)
			npc.replay_driven = true
			add_child(npc)
			_npcs[id] = npc
			_order.append(id)
		npc.apply_snapshot(d)
	for id in _order.duplicate():
		if not seen.has(id):
			despawn(id)


func find_path(path_id: String) -> Path3D:
	if not is_inside_tree():
		return null
	for n in get_tree().get_nodes_in_group(Contracts.GROUP_NPC_PATH):
		if n is Path3D and String(n.get_meta("path_id", n.name)) == path_id:
			return n
	return null


func find_spawn(source: String) -> Marker3D:
	if not is_inside_tree():
		return null
	for n in get_tree().get_nodes_in_group(Contracts.GROUP_NPC_SPAWN):
		if n is Node3D and String(n.get_meta("source", "")) == source:
			return n
	return null


## Path3D → 월드 좌표 점 목록. 핸들이 없으면 제어점, 있으면 베이크 점.
static func path_points(path: Path3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	if path == null or path.curve == null:
		return out
	var c := path.curve
	var curved := false
	for i in range(c.point_count):
		if c.get_point_in(i).length() > 0.001 or c.get_point_out(i).length() > 0.001:
			curved = true
	var xf := path.global_transform
	if curved:
		for p in c.get_baked_points():
			out.append(xf * p)
	else:
		for i in range(c.point_count):
			out.append(xf * c.get_point_position(i))
	return out


static func _polyline_length(pts: PackedVector3Array) -> float:
	var acc := 0.0
	for i in range(1, pts.size()):
		acc += pts[i].distance_to(pts[i - 1])
	return acc


func _on_route_finished(npc: Pedestrian) -> void:
	if npc.despawn_at_end:
		despawn.call_deferred(npc.entity_id)
