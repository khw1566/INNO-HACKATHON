class_name ReplayRecorder
extends Node
## 녹화기(A5-10~14, Main/Directors/Recorder). 매 물리 틱 입력 델타, 6틱(10 Hz)마다 스냅샷,
## EventBus 시그널 전부를 메모리에 모으고 finish()에서 한 번만 파일로 쓴다.
## 체크섬은 프레임 비용(A5-14, 0.3 ms)을 지키려고 document()/finish()에서 한꺼번에 계산한다.
## 차량이 그 틱을 계산한 뒤 읽도록 process_physics_priority를 크게 둔다(입력과 상태가 같은 틱 번호).
## 틱 번호는 begin() 시점을 0으로 한 상대값이며, 절대 SimClock 틱은 header.start_tick.

signal recording_started(header: Dictionary)
signal saved(path: String)
signal snapshot_taken(snapshot: Dictionary)

const SNAPSHOT_EVERY := Contracts.PHYSICS_HZ / Contracts.SNAPSHOT_HZ  # 6
const ROLLOVER_SNAPSHOT_EVERY := 2  # 30 Hz, 급선회와 전도 초기 자세
const ROLLOVER_DETAIL_TICKS := Contracts.PHYSICS_HZ
const GROUP_PERF := "perf_governor"

## shift_started → begin, shift_ended → finish 를 자동으로.
@export var auto_shift := true
## 파일을 쓸 폴더(테스트에서 바꿈).
@export var replay_dir := ReplayIO.REPLAY_DIR

static var last_path := ""

var recording := false
var header: Dictionary = {}
var inputs: Array = []
var snapshots: Array = []
var events: Array = []
var chain_checksum := ReplayChecksum.EMPTY_CHAIN
var start_tick := 0
var last_error := ""
## 마지막 녹화 프레임 처리 시간(µs). A5-14 확인용.
var last_frame_usec := 0
var max_frame_usec := 0

var _main: Node
var _vehicle: Node
var _camera_rig: Node3D
var _prev_input: Contracts.InputState
var _last_tick := -1
var _rollover_tick := -1
var _connected := false


func _init() -> void:
	process_physics_priority = 1000


func setup(main: Node) -> void:
	_main = main
	_camera_rig = main.get_node_or_null("CameraRig") as Node3D
	_connect_bus()


func _ready() -> void:
	_connect_bus()


func _connect_bus() -> void:
	if _connected or not is_inside_tree():
		return
	var bus := get_node_or_null("/root/EventBus")
	if bus == null:
		return
	_connected = true
	for s in Contracts.EVENT_SIGNALS:
		bus.connect(s, _on_event.bind(String(s)))
	bus.connect(&"shift_started", _on_shift_started)
	bus.connect(&"shift_ended", _on_shift_ended)


## 녹화 시작. extra는 헤더에 덮어쓴다(scenario_id 등).
func begin(extra: Dictionary = {}) -> void:
	_vehicle = ReplayProbe.find_vehicle(get_tree())
	start_tick = ReplayProbe.sim_tick()
	header = _default_header()
	header.merge(ReplayIO.json_safe(extra), true)
	header["start_tick"] = start_tick
	inputs = []
	snapshots = []
	events = []
	chain_checksum = ReplayChecksum.EMPTY_CHAIN
	_prev_input = null
	_rollover_tick = -1
	max_frame_usec = 0
	last_frame_usec = 0
	last_error = ""
	recording = true
	_last_tick = start_tick
	_sample(start_tick)
	recording_started.emit(header)


func abort() -> void:
	recording = false
	inputs = []
	snapshots = []
	events = []


## 녹화 종료 → 파일 쓰기. 반환: 파일 경로(실패 시 "", last_error).
func finish() -> String:
	if not recording:
		return ""
	var rel := _last_tick - start_tick
	if rel > int(snapshots[-1]["tick"]):
		snapshots.append(_capture(rel))
	recording = false
	var path := ReplayIO.make_path(str(header.get("scenario_id", "free")), str(header.get("difficulty", "normal")), replay_dir)
	var io := ReplayIO.new()
	if io.write(path, document()) != OK:
		last_error = io.error
		push_warning("Recorder: " + io.error)
		return ""
	ReplayIO.prune(replay_dir, ReplayIO.MAX_KEEP)
	last_path = path
	var flow := get_node_or_null("/root/SceneFlow")
	if flow and "last_replay_path" in flow:
		flow.set("last_replay_path", path)
	saved.emit(path)
	return path


## 현재까지의 리플레이 Dictionary(파일과 같은 형식).
func document() -> Dictionary:
	_seal()
	var h := header.duplicate(true)
	var cargo_types: Dictionary = {}
	for cargo: Node in get_tree().get_nodes_in_group(Contracts.GROUP_CARGO):
		if cargo.has_meta("cargo_type"):
			cargo_types[ReplayProbe.cargo_id(cargo)] = str(cargo.get_meta("cargo_type"))
	h["cargo_types"] = cargo_types
	var last_tick: int = int(snapshots[-1]["tick"]) if not snapshots.is_empty() else 0
	h["duration_ticks"] = last_tick
	h["ended_at"] = Time.get_datetime_string_from_system(true) + "Z"
	return {"schema": Contracts.REPLAY_SCHEMA, "header": h, "inputs": inputs, "snapshots": snapshots,
		"events": events, "chain_checksum": chain_checksum}


func _physics_process(_delta: float) -> void:
	if not recording:
		return
	var tick := ReplayProbe.sim_tick()
	if tick == _last_tick:
		return  # SimClock 일시정지
	_last_tick = tick
	var t0 := Time.get_ticks_usec()
	_sample(tick)
	last_frame_usec = Time.get_ticks_usec() - t0
	max_frame_usec = maxi(max_frame_usec, last_frame_usec)


func _sample(abs_tick: int) -> void:
	var rel := abs_tick - start_tick
	if _vehicle == null or not is_instance_valid(_vehicle):
		_vehicle = ReplayProbe.find_vehicle(get_tree())
	var input := ReplayProbe.vehicle_input(_vehicle)
	if input:
		var delta := _input_delta(input, _prev_input)
		if not delta.is_empty():
			inputs.append({"tick": rel, "in": delta})
			_prev_input = input.duplicate_state()
	if rel % SNAPSHOT_EVERY == 0 or rel == _rollover_tick or _needs_rollover_sample(rel, input):
		var snap := _capture(rel)
		snapshots.append(snap)
		snapshot_taken.emit(snap)


func _capture(tick: int) -> Dictionary:
	var snap := build_snapshot(get_tree(), _vehicle, tick, false)
	if is_instance_valid(_camera_rig):
		var camera := _camera_rig.get_node_or_null("Camera3D") as Camera3D
		if camera and camera.current and "mode" in _camera_rig:
			var pose: Dictionary = ReplayIO.json_safe(camera.global_transform)
			pose["mode"] = str(_camera_rig.mode)
			pose["fov"] = camera.fov
			snap["view"] = pose
	if header.get("map_id") == Contracts.HARBOR_MAP_ID and is_instance_valid(_main):
		var traffic := _main.get_node_or_null("World/HarborMap/Traffic")
		if traffic:
			snap["harbor_traffic"] = traffic.replay_distances()
	return snap


func _needs_rollover_sample(tick: int, input: Contracts.InputState) -> bool:
	if tick % ROLLOVER_SNAPSHOT_EVERY != 0:
		return false
	if _rollover_tick >= 0:
		return tick <= _rollover_tick + ROLLOVER_DETAIL_TICKS
	if input == null or absf(input.steer) < 0.15:
		return false
	var motion := ReplayProbe.vehicle_state(_vehicle)
	return absf(motion.speed_kmh) >= VehicleParams.TIP_HIGH_SPEED_KMH \
		and motion.fork_tip_height - motion.transform.origin.y >= VehicleParams.TIP_HIGH_FORK_M


## InputState.diff와 같은 결과, 바뀐 게 없으면 할당 없이 빈 Dictionary.
static func _input_delta(cur: Contracts.InputState, prev: Contracts.InputState) -> Dictionary:
	if prev == null:
		return cur.to_dict()
	var out := {}
	for f in Contracts.InputState.FIELDS:
		var v: Variant = cur.get(f)
		if v != prev.get(f):
			out[f] = [v.x, v.y] if v is Vector2 else v
	return out


## 현재 장면 상태 스냅샷(체크섬 포함). 재시뮬레이션 검증도 같은 함수를 쓴다.
static func build_snapshot(tree: SceneTree, vehicle: Node, rel_tick: int, with_checksum := true) -> Dictionary:
	var vs := ReplayProbe.vehicle_state(vehicle)
	var snap := {
		"tick": rel_tick,
		"forklift": ReplayProbe.forklift_snapshot(vs),
		"npcs": ReplayProbe.npc_snapshot(tree),
		"cargo": ReplayProbe.cargo_snapshot(tree, vs),
		"night_factor": snappedf(ReplayProbe.night_factor(tree), 0.001),
	}
	# A7: 차량 자세가 반영된 마스트 최상단(E01·E06 공통). 환경 판정 모델이 이 값을 그대로 쓴다.
	if vehicle != null and vehicle.has_method("mast_top_info"):
		var top: Array = vehicle.call("mast_top_info")["mast_top"]
		snap["forklift"]["mast_top"] = [snappedf(top[0], 0.001), snappedf(top[1], 0.001), snappedf(top[2], 0.001)]
	if with_checksum:
		snap["checksum"] = ReplayChecksum.compute(snap)
	return snap


## 체크섬이 없는 스냅샷에 채우고 chain_checksum을 다시 계산.
func _seal() -> void:
	var acc := ReplayChecksum.EMPTY_CHAIN
	for s in snapshots:
		if not s.has("checksum"):
			s["checksum"] = ReplayChecksum.compute(s)
		acc = ReplayChecksum.chain(acc, s["checksum"])
	chain_checksum = acc


func _on_event(e: Dictionary, signal_name: String) -> void:
	if not recording:
		return
	var d: Dictionary = ReplayIO.json_safe(e)
	var abs_tick := int(d.get("tick", ReplayProbe.sim_tick()))
	d["tick"] = abs_tick - start_tick
	d["t"] = snappedf(float(d["tick"]) / Contracts.PHYSICS_HZ, 0.001)
	d["signal"] = signal_name
	if signal_name == "tip_over":
		_rollover_tick = int(d["tick"])
	events.append(d)


func _on_shift_started(e: Dictionary) -> void:
	if not auto_shift:
		return
	if recording:
		abort()
	var extra := {}
	for k in ["scenario_id", "difficulty", "seed"]:
		if e.has(k):
			extra[k] = e[k]
	begin(extra)
	_on_event(e, "shift_started")  # begin 전에 들어온 시작 이벤트도 남긴다


func _on_shift_ended(_e: Dictionary) -> void:
	if auto_shift and recording:
		# shift_ended 이벤트 자체가 events에 들어간 뒤 저장되도록 한 프레임 미룬다.
		finish.call_deferred()


func _default_header() -> Dictionary:
	var gc := get_node_or_null("/root/GameConfig")
	var perf := physics_profile()
	var gov := get_tree().get_first_node_in_group(GROUP_PERF)
	if gov and gov.has_method("physics_profile"):
		perf = gov.call("physics_profile")
	return {
		"build": str(ProjectSettings.get_setting("application/config/version", "dev")),
		"engine": Engine.get_version_info().string,
		"map_id": Contracts.MAP_ID,
		"scenario_id": str(gc.get("scenario_id")) if gc else "free_drive",
		"difficulty": str(gc.get("difficulty")) if gc else "normal",
		"seed": int(gc.get("seed")) if gc else 0,
		"physics_hz": Contracts.PHYSICS_HZ,
		"snapshot_hz": Contracts.SNAPSHOT_HZ,
		"started_at": Time.get_datetime_string_from_system(true) + "Z",
		"perf_profile": perf,
	}


static func physics_profile() -> Dictionary:
	return {
		"physics_hz": Engine.physics_ticks_per_second,
		"physics_engine": str(ProjectSettings.get_setting("physics/3d/physics_engine", "")),
		"jolt_penetration_slop": ProjectSettings.get_setting("physics/jolt_physics_3d/simulation/penetration_slop", 0.02),
	}
