class_name ForkliftController
extends RigidBody3D
## 지게차 차체 컨트롤러(A2-16). 매 물리 틱: 입력 → 인터록 → 유압 → 포크 충돌체 → 적재 → 바퀴 힘
## → 전도 → VehicleState 갱신 → 시각 리그 pose_* → EventBus. 리그는 물리에 관여하지 않는다.
## 하위 부품(InputRouter·Interlock·Hydraulics·LoadModel·TipModel·WheelProbes·ForkBody·센서·소리)은
## 씬에 없으면 _ready에서 만든다. 다른 트랙은 get_state()·last_input·EventBus만 쓴다(A2 문서 7장).

const P := preload("res://scripts/vehicle/vehicle_params.gd")
const InputRouterScript := preload("res://scripts/input/input_router.gd")
const InterlockScript := preload("res://scripts/vehicle/interlock.gd")
const HydraulicsScript := preload("res://scripts/vehicle/hydraulics.gd")
const LoadModelScript := preload("res://scripts/vehicle/load_model.gd")
const TipModelScript := preload("res://scripts/vehicle/tip_model.gd")
const WheelModelScript := preload("res://scripts/vehicle/wheel_model.gd")
const Markers := preload("res://scripts/vehicle/vehicle_markers.gd")
const Sounds := preload("res://scripts/vehicle/vehicle_sounds.gd")
const CockpitPickerScript := preload("res://scripts/input/cockpit_picker.gd")
const CargoStabilityScript := preload("res://scripts/vehicle/cargo_stability.gd")
const ParkingWatchScript := preload("res://scripts/vehicle/parking_watch.gd")
const MastProbeScript := preload("res://scripts/vehicle/mast_probe.gd")
const ForkWorldProxyScript := preload("res://scripts/vehicle/fork_world_proxy.gd")
const CosmeticsScript := preload("res://scripts/vehicle/forklift_cosmetics.gd")
const CargoSpillScript := preload("res://scripts/vehicle/cargo_spill.gd")
const MAST_TOP_SENSOR_SIZE := Vector3(0.76, 0.12, 0.20)

## 전도 동작과 쓰러진 자세 표시가 끝나면 한 번 발신.
signal tip_locked
signal state_updated(state)
## 마스트 최상단 감지 영역이 시설물(LAYER_WORLD·LAYER_BUILDING)에 닿았다(A7 E01용).
## info = {pos: 접촉 시점 마스트 상단(월드), height: 지면 기준 높이, lift, speed_kmh}.
signal mast_top_contact(other: Node, info: Dictionary)

@export var entity_id := "forklift_player"
@export var visual_scene: PackedScene
## 실제 리그의 최저 포크 위치를 팔레트 포켓에 맞추는 정규화 리프트 보정값.
@export_range(0.0, 0.1) var visual_lift_min := 0.0
## 0이면 변속단의 기존 최고 속도를 사용한다.
@export var speed_ceiling_kmh := 0.0
@export var rollover_view_seconds := P.TIP_VIEW_SECONDS

var state := Contracts.VehicleState.new()
var last_input := Contracts.InputState.new()
var seated := true
## 카메라가 써 넣는 시선 각도(yaw, pitch rad). InputState.look으로 기록된다.
var look_angles := Vector2.ZERO
## 1인칭에서 뒤를 돌아본 상태(R08 후진 확인용).
var looking_back: bool:
	get:
		return state.looking_back
## tip_risk > TIP_WARN(A2-32).
var tip_warning := false
var tipped := false
var tip_lock := false
var frozen := false
var camera_rig: Node = null
var input_filter: Callable

var visual: Node3D
var input_router: InputRouterScript
var interlock: InterlockScript
var hydraulics: HydraulicsScript
var load_model: LoadModelScript
var tip_model: TipModelScript
var wheels: WheelModelScript
var fork_body: AnimatableBody3D
## 포크·운반 화물을 차체 충돌체로 복제해 트럭·벽·랙에 막히게 한다.
var world_proxy = ForkWorldProxyScript.new()
## 차체 쏠림·마스트 출렁임·운반 화물 흔들림 연출(물리 무관).
var cosmetics: Node
var _tip_dust_done := false
var proximity_sensor: Area3D
var fork_sensor: Area3D

var _override: Contracts.InputState = null
var _fork_shapes := []  # 충돌체, 리그 노드, 오프셋, 선택적 충돌 감지 형상
var _fork_mount: Node3D
var _fork_tip: Node3D
var _tines: Array[Node3D] = []
var _assist := 1.0
var _drive_level := 0.0  # 엔진 응답(액셀 → 구동력) 지연 상태
var _tip_timer := 0.0
var _tip_lock_timer := 0.0
var _tip_view_timer := 0.0
var _tip_axis_local := Vector3.ZERO
var _tip_rolling := false
var _tip_demonstration := false
var _last_block_reason := ""
var _collision_cooldown := {}  # instance_id -> 남은 초
var _fork_impact_pending := false
var _prox_timer := 0.0
var _prox_armed := {}  # instance_id -> bool
var _time := 0.0
var _sounds: Node
## A7 신규 사고 이벤트(E03·E04 화물 이탈, E05 하차 후 밀림, 마스트 상단 위치).
var cargo_stability: CargoStabilityScript
var parking_watch: ParkingWatchScript
var mast_probe := MastProbeScript.new()
var mast_top_sensor: Area3D


func _ready() -> void:
	add_to_group(Contracts.GROUP_FORKLIFT)
	set_meta("entity_id", entity_id)
	collision_layer = Contracts.LAYER_FORKLIFT
	collision_mask = Contracts.LAYER_WORLD | Contracts.LAYER_CARGO | Contracts.LAYER_NPC \
		| Contracts.LAYER_DRIVE | Contracts.LAYER_BUILDING | Contracts.LAYER_FORKLIFT
	mass = P.MASS
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = P.CENTER_OF_MASS
	can_sleep = false
	contact_monitor = true
	max_contacts_reported = 8
	process_physics_priority = 0
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)
	visual = get_node_or_null("Visual") as Node3D
	if visual_scene:
		if visual:
			remove_child(visual)
			visual.queue_free()
		visual = visual_scene.instantiate() as Node3D
		visual.name = "Visual"
		add_child(visual)
	if visual == null:
		push_error("ForkliftController: Visual rig missing")
		visual = Node3D.new()
		visual.name = "Visual"
		add_child(visual)
	_ensure_parts()
	_build_fork_body()
	cosmetics = _part("Cosmetics", CosmeticsScript)
	cosmetics.setup(self, visual)
	apply_difficulty()
	if not GameConfig.difficulty_changed.is_connected(_on_difficulty_changed):
		GameConfig.difficulty_changed.connect(_on_difficulty_changed)
	_pose_visual(0.0)
	_setup_accident_parts()


## main이 설정한 스폰을 물리 서버에도 반영한다.
func setup(_main: Node) -> void:
	reset_to(global_transform)


func _on_difficulty_changed(_name: String) -> void:
	apply_difficulty()


func apply_difficulty() -> void:
	_assist = float(GameConfig.get_param("stability_assist", 0.7))
	tip_model.threshold_scale = float(GameConfig.get_param("tip_threshold_scale", 1.0))
	hydraulics.delay = float(GameConfig.get_param("hydraulic_delay", 0.0))
	input_router.apply_difficulty()


func _ensure_parts() -> void:
	input_router = _part("InputRouter", InputRouterScript) as InputRouterScript
	input_router.vehicle = self
	interlock = _part("Interlock", InterlockScript) as InterlockScript
	hydraulics = _part("Hydraulics", HydraulicsScript) as HydraulicsScript
	load_model = _part("LoadModel", LoadModelScript) as LoadModelScript
	tip_model = _part("TipModel", TipModelScript) as TipModelScript
	wheels = get_node_or_null("WheelProbes") as WheelModelScript
	if wheels == null:
		wheels = WheelModelScript.new()
		wheels.name = "WheelProbes"
		add_child(wheels)
	_sounds = get_node_or_null("Sounds")
	if _sounds == null:
		_sounds = Node3D.new()
		_sounds.name = "Sounds"
		_sounds.set_script(Sounds)
		add_child(_sounds)
	if get_node_or_null("CockpitPicker") == null:
		var picker := Node.new()
		picker.name = "CockpitPicker"
		picker.set_script(CockpitPickerScript)
		add_child(picker)
	_fork_mount = Markers.find(visual, "ForkMount")
	if _fork_mount == null:
		_fork_mount = Markers.require(visual, "Carriage")
	_fork_tip = Markers.require(visual, "ForkTip")
	_tines.clear()
	for n in ["ForkTineL", "ForkTineR"]:
		var t := Markers.find(visual, n)
		if t != null:
			_tines.append(t)
	if _tines.size() < 2:
		push_warning("ForkliftController: fork tines not found; pallet pickup disabled")


func _part(node_name: String, script: Script) -> Node:
	var n := get_node_or_null(node_name)
	if n == null:
		n = Node.new()
		n.name = node_name
		n.set_script(script)
		add_child(n)
	return n


## 포크·캐리지·마스트 충돌 프록시(A2-21). top_level AnimatableBody3D를 매 틱 차체에 맞춘다.
func _build_fork_body() -> void:
	fork_body = get_node_or_null("ForkBody") as AnimatableBody3D
	if fork_body == null:
		fork_body = AnimatableBody3D.new()
		fork_body.name = "ForkBody"
		add_child(fork_body)
	fork_body.top_level = true
	fork_body.sync_to_physics = true
	fork_body.collision_layer = Contracts.LAYER_FORKS
	fork_body.collision_mask = Contracts.LAYER_CARGO | Contracts.LAYER_NPC
	fork_body.set_meta("entity_id", entity_id + "_forks")
	add_collision_exception_with(fork_body)
	for c in fork_body.get_children():
		c.queue_free()
	_fork_shapes.clear()
	var specs := []
	var blades: Array[CollisionShape3D] = []
	var impacts := Area3D.new()
	impacts.name = "ImpactSensor"
	impacts.collision_layer = 0
	impacts.collision_mask = Contracts.LAYER_WORLD | Contracts.LAYER_BUILDING | Contracts.LAYER_NPC
	impacts.monitorable = false
	impacts.body_entered.connect(_on_body_entered)
	fork_body.add_child(impacts)
	for i in _tines.size():
		var side := "L" if i == 0 else "R"
		var blade := Markers.find(_tines[i], "Col_Fork_%s" % side)
		var shank := Markers.find(_tines[i], "Col_Fork_%s_Shank" % side)
		if blade and shank:
			specs.append(["Col_Fork" + side, blade, Vector3(0.122, 0.035, 1.02), Vector3.ZERO])
			specs.append(["Col_Shank" + side, shank, Vector3(0.122, 0.644, 0.078), Vector3.ZERO])
		else:
			specs.append(["Col_Fork" + side, _tines[i], Vector3(0.10, 0.05, 1.07), Vector3(0, 0.025, 0.535)])
			specs.append(["Col_Shank" + side, _tines[i], Vector3(0.10, 0.45, 0.05), Vector3(0, 0.225, 0.025)])
	var carriage := Markers.find(visual, "Carriage")
	if carriage:
		var proxy := Markers.find(carriage, "Col_Carriage")
		if proxy:
			specs.append(["Col_Carriage", proxy, Vector3(0.982, 0.384, 0.139), Vector3.ZERO])
		else:
			specs.append(["Col_Carriage", carriage, Vector3(0.90, 0.40, 0.08), Vector3(0, 0.22, 0.13)])
	var mast := Markers.find(visual, "OuterMast")
	if mast:
		var proxy := Markers.find(mast, "Col_Mast")
		if proxy:
			specs.append(["Col_Mast", proxy, Vector3(0.714, 1.89, 0.135), Vector3.ZERO])
		else:
			specs.append(["Col_Mast", mast, Vector3(0.72, 1.90, 0.12), Vector3(0, 1.0, 0.0)])
	for s in specs:
		var cs := CollisionShape3D.new()
		cs.name = s[0]
		var box := BoxShape3D.new()
		box.size = s[2]
		cs.shape = box
		fork_body.add_child(cs)
		var impact_shape: CollisionShape3D = null
		if cs.name in [&"Col_ForkL", &"Col_ForkR"]:
			blades.append(cs)
			impact_shape = CollisionShape3D.new()
			impact_shape.shape = box
			impacts.add_child(impact_shape)
		_fork_shapes.append([cs, s[1], Transform3D(Basis.IDENTITY, s[3]), impact_shape])
	wheels.exclude = [fork_body.get_rid()]
	world_proxy.setup(self, _fork_shapes)
	load_model.setup(self, fork_body, _fork_mount, blades)
	load_model.load_changed.connect(func(_attached: bool) -> void:
		wheels.compute_static_targets(mass, center_of_mass))
	# 센서
	fork_sensor = _sensor("ForkSensor", Contracts.LAYER_CARGO, Vector3(0, 0.4, 0.9), 1.0)
	proximity_sensor = _sensor("ProximitySensor", Contracts.LAYER_NPC, Vector3(0, 1.0, 0.6), P.PROXIMITY_RADIUS)


func _sensor(node_name: String, mask: int, pos: Vector3, radius: float) -> Area3D:
	var a := get_node_or_null(node_name) as Area3D
	if a == null:
		a = Area3D.new()
		a.name = node_name
		var cs := CollisionShape3D.new()
		var sph := SphereShape3D.new()
		sph.radius = radius
		cs.shape = sph
		a.add_child(cs)
		a.position = pos
		add_child(a)
	a.collision_layer = Contracts.LAYER_SENSOR
	a.collision_mask = mask
	a.monitoring = true
	a.monitorable = false
	return a


# --- 공개 API(A2 문서 7장) ---

func get_state() -> Contracts.VehicleState:
	return state


## 운전자 하차(E05). 하차 순간의 주차 브레이크·방향·키 상태가 고정되고 액셀·브레이크·유압은 0이 된다.
## 주차 브레이크 없이 경사에서 내리면 차량이 밀리고 hazard_started(vehicle_rollaway)가 발생한다.
func exit_vehicle() -> void:
	if parking_watch.exited:
		return
	parking_watch.on_exit(last_input)
	seated = false


## 재탑승. 고정 입력을 풀고 키보드 입력(InputRouter)이 하차 순간 주차 상태에서 이어지게 한다.
func enter_vehicle() -> void:
	if not parking_watch.exited:
		return
	input_router.parking_brake = parking_watch.locked_input.parking_brake
	parking_watch.on_enter()
	seated = true


func is_exited() -> bool:
	return parking_watch.exited


## 차량 자세·틸트·리프트가 반영된 마스트 최상단 중심(월드). E01·E06 공통 위치.
func mast_top_global() -> Vector3:
	return mast_probe.top()


## 마스트 최상단 좌·우 모서리(월드).
func mast_top_corners() -> PackedVector3Array:
	return mast_probe.corners()


## E01 mast_top_probe.gd 계약: {point: 상단 중심, half_width, points: 좌·우 상단 모서리}.
func get_mast_top() -> Dictionary:
	var corners := mast_probe.corners()
	var half_width := corners[0].distance_to(corners[1]) * 0.5 if corners.size() == 2 else 0.36
	return {"point": mast_probe.top(), "half_width": half_width, "points": Array(corners)}


## 마스트 상단과 들고 있는 화물 상단 중 높은 점(월드). 출입문·전선 높이 판정용.
func overhead_top_global() -> Vector3:
	var top := mast_probe.top()
	if load_model.is_attached():
		var pallet := load_model.attached
		var load_top := pallet.global_transform * Vector3(0, float(pallet.get_meta("top_height", 0.0)), 0)
		if load_top.y > top.y:
			return load_top
	return top


## 리플레이·판정 기록용 요약.
func mast_top_info() -> Dictionary:
	var top := mast_top_global()
	var overhead := overhead_top_global()
	return {"mast_top": [top.x, top.y, top.z], "mast_top_height": top.y - global_position.y,
		"overhead_top": [overhead.x, overhead.y, overhead.z], "overhead_height": overhead.y - global_position.y,
		"lift": state.lift, "tilt": state.tilt}


## A5 재시뮬레이션 재생: null이면 키보드 입력으로 돌아간다.
func set_input_override(input: Contracts.InputState) -> void:
	_override = input


func set_frozen(value: bool) -> void:
	frozen = value
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = value
	if value:
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO
		if _sounds:
			_sounds.stop_engine()


## A6 시프트 시작: 위치·속도·유압·인터록·적재·전도 상태 초기화.
func reset_to(xf: Transform3D) -> void:
	if load_model.is_attached():
		load_model.release("dropped")
	global_transform = xf
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, xf)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
	hydraulics.reset()
	interlock.reset()
	input_router.reset()
	tip_model.reset()
	tipped = false
	tip_lock = false
	tip_warning = false
	_tip_timer = 0.0
	_tip_lock_timer = 0.0
	_tip_view_timer = 0.0
	_tip_axis_local = Vector3.ZERO
	_tip_rolling = false
	_tip_demonstration = false
	_tip_dust_done = false
	_last_block_reason = ""
	_fork_impact_pending = false
	state = Contracts.VehicleState.new()
	state.gear = input_router.gear
	state.transform = xf
	last_input = Contracts.InputState.new()
	last_input.gear = state.gear
	_drive_level = 0.0
	_sounds.stop_engine()
	cosmetics.reset()
	_pose_visual(0.0)
	_sync_fork_body()
	cargo_stability.reset()
	if parking_watch.exited:
		seated = true
	parking_watch.reset()


## A5 스냅샷 재생: 물리를 멈추고 변환·리그 자세만 적용. d = 리플레이 snapshot의 forklift 객체
## 또는 VehicleState.to_dict() 형식.
func apply_snapshot(d: Dictionary) -> void:
	if not frozen:
		set_frozen(true)
	# Jolt은 kinematic 이동을 다음 물리 틱에 반영한다. 스크럽은 즉시 위치를 갱신한다.
	if freeze_mode != RigidBody3D.FREEZE_MODE_STATIC:
		freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	if d.has("pos") and d.has("rot"):
		var p: Array = d["pos"]
		var r: Array = d["rot"]
		global_transform = Transform3D(Basis(Quaternion(r[0], r[1], r[2], r[3]).normalized()), Vector3(p[0], p[1], p[2]))
	state.transform = global_transform
	state.lift = float(d.get("lift", state.lift))
	state.tilt = float(d.get("tilt", state.tilt))
	state.side_shift = float(d.get("shift", d.get("side_shift", state.side_shift)))
	state.speed_kmh = float(d.get("speed_kmh", state.speed_kmh))
	state.tip_risk = float(d.get("tip_risk", state.tip_risk))
	state.steer_angle = float(d.get("steer_angle", state.steer_angle))
	state.wheel_travel = float(d.get("wheel_travel", state.wheel_travel))
	state.gear = int(d.get("gear", Contracts.MAX_GEAR))
	var flags: Dictionary = d.get("flags", d)
	for k in ["headlamps", "beacon", "horn", "brake_light", "engine_running", "seat_belt", "parking_brake", "looking_back"]:
		if flags.has(k):
			state.set(k, bool(flags[k]))
	if flags.has("engine"):
		state.engine_running = bool(flags["engine"])
	var recorded_direction := Contracts.DIR_NEUTRAL
	if d.get("input") is Dictionary:
		last_input = Contracts.InputState.from_dict(d["input"])
		recorded_direction = last_input.direction
		state.looking_back = bool(flags.get("looking_back", absf(last_input.look.x) > deg_to_rad(100.0)))
	state.direction = int(flags.get("direction", recorded_direction))
	state.interlock_reason = str(flags.get("interlock", flags.get("interlock_reason", "")))
	hydraulics.reset(state.lift, state.tilt, state.side_shift)
	cosmetics.reset()
	_pose_visual(0.0)
	_sync_fork_body()


# --- 물리 틱 ---

func _physics_process(dt: float) -> void:
	_time += dt
	cosmetics.restore()
	if frozen:
		_update_collision_cooldowns(dt)
		return
	# 1. 입력
	var input: Contracts.InputState = _override.duplicate_state() if _override != null else input_router.sample(dt)
	if input_filter.is_valid():
		input_filter.call(input)
	if parking_watch.exited:
		input = parking_watch.locked_input.duplicate_state()
	if _override == null and not parking_watch.exited and InputTelemetry.should_sample("forklift", dt):
		InputTelemetry.capture([input.steer, input.throttle, input.service_brake, input.lift,
			input.tilt, input.side_shift, int(input.horn)])
	last_input = input
	var speed_kmh := _forward_speed() * 3.6
	# 2. 인터록
	var il: Dictionary = interlock.update(input, seated, speed_kmh, tipped)
	_emit_interlock(input, il)
	# 3. 유압
	hydraulics.update(input, dt, il["hydraulics_allowed"], load_model.is_attached())
	# 4. 리그 자세 → 포크 충돌체
	if visual.has_method("pose_mechanisms"):
		visual.pose_mechanisms(_visual_lift(hydraulics.lift), hydraulics.tilt, hydraulics.side_shift)
	_sync_fork_body()
	var fork_height := hydraulics.lift * P.LIFT_STAGE_TRAVEL * 2.0
	# 5. 적재
	if _fork_impact_pending:
		_fork_impact_pending = false
		load_model.drop_fell("impact")
	load_model.update(dt, hydraulics.lift_velocity, hydraulics.tilt, fork_height, _forward_speed())
	if not tipped:
		cargo_stability.update(dt, tip_model.accel_local, fork_height, wheels.grounded_count, wheels.ground_normal)
	_sync_mast_sensor()
	_sync_world_proxy()
	# 6. 바퀴
	var drive := 0.0
	var brake := input.service_brake
	var throttle := input.throttle if brake < 0.05 else 0.0
	var dir: int = il["active_direction"]
	var speed := _forward_speed()
	var top_speed := _gear_speed_kmh(dir, input.gear) / 3.6
	if il["drive_allowed"] and throttle > 0.0:
		var ratio := clampf(speed * dir / top_speed, 0.0, 1.0)
		var taper := 1.0 - ratio * ratio * ratio
		_drive_level = move_toward(_drive_level, throttle, P.ENGINE_SPOOL_RATE * dt)
		# 정격 하중까지 추가 질량에 비례해 저속 구동력을 보정한다.
		var drive_scale := minf(mass, P.MASS + P.RATED_LOAD) / P.MASS
		drive = _drive_level * P.DRIVE_FORCE_MAX * drive_scale * taper * dir
	else:
		_drive_level = 0.0
	var above_gear_speed := speed * dir > top_speed + 0.05
	var engine_brake: bool = interlock.engine_running and dir != 0 and (throttle < 0.05 or above_gear_speed)
	var steer := input.steer * lerpf(1.0, 0.66, smoothstep(3.0, 10.0, absf(speed) * 3.6))
	if not tipped:
		wheels.apply_forces(self, drive, brake, input.parking_brake, engine_brake, steer)
		# 7. 전도
		tip_model.update(self, dt, load_model.load_mass, load_model.load_com_local(), fork_height)
		_update_tip(dt, input.steer, speed_kmh)
		_apply_stability(dt)
	elif _tip_rolling and global_basis.y.dot(Vector3.UP) > cos(deg_to_rad(P.TIP_WHEEL_RELEASE_DEG)):
		wheels.apply_forces(self, 0.0, 0.0, false, false, 0.0)
	else:
		wheels.front_speed = 0.0
	# 8. 상태·리그·이벤트
	_update_state(input, il, steer, dt)
	_pose_visual(dt)
	cosmetics.step(dt, load_model.load_mass, fork_height, tipped)
	_update_collision_cooldowns(dt)
	_update_proximity(dt)
	parking_watch.update(dt)
	_sounds.update(state, tip_warning and str(GameConfig.get_param("tip_warning", "audio")) == "audio", dt)
	state_updated.emit(state)
	if tipped and not tip_lock:
		_advance_rollover(dt)


func _forward_speed() -> float:
	return linear_velocity.dot(global_transform.basis.z.normalized())


func _gear_speed_kmh(direction: int, gear: int) -> float:
	var speeds := P.REVERSE_GEAR_SPEEDS if direction < 0 else P.FORWARD_GEAR_SPEEDS
	var gear_speed: float = speeds[clampi(gear, Contracts.MIN_GEAR, Contracts.MAX_GEAR) - 1]
	return minf(gear_speed, speed_ceiling_kmh) if speed_ceiling_kmh > 0.0 else gear_speed


func _integrate_forces(physics: PhysicsDirectBodyState3D) -> void:
	if speed_ceiling_kmh <= 0.0:
		return
	var velocity := physics.linear_velocity
	var flat := Vector3(velocity.x, 0.0, velocity.z).limit_length(speed_ceiling_kmh / 3.6)
	physics.linear_velocity = Vector3(flat.x, velocity.y, flat.z)


func _apply_stability(_dt: float) -> void:
	if tipped or tip_model.tip_risk >= 1.0:
		return
	var up := global_transform.basis.y.normalized()
	var ref: Vector3 = wheels.ground_normal if wheels.grounded_count >= 3 else Vector3.UP
	var axis := up.cross(ref)
	var s := axis.length()
	var w := angular_velocity
	var yaw_axis := up
	var w_tilt := w - yaw_axis * w.dot(yaw_axis)
	var k := _assist * P.ASSIST_RESTORE
	var torque := Vector3.ZERO
	if s > 0.0001:
		torque += axis.normalized() * asin(clampf(s, 0, 1)) * k
	torque -= w_tilt * P.ASSIST_DAMP * _assist
	if absf(_forward_speed()) < 0.3:
		torque -= yaw_axis * w.dot(yaw_axis) * P.ASSIST_YAW_DAMP
	apply_torque(torque)


func _update_tip(dt: float, steer: float, speed_kmh: float) -> void:
	var risk: float = tip_model.tip_risk
	tip_warning = risk > P.TIP_WARN
	# 전도는 합성 무게중심(차체 + 마스트 상승 + 하중)이 안정 삼각형 밖으로 나가 TIP_HOLD 동안 유지될 때만 일어난다.
	# 포크를 높이 든 채 빠르게 선회한 경우도 같은 물리 판정으로 넘어지고, 원인 표시만 high_fork_turn으로 남긴다.
	if tip_model.is_beyond_edge():
		_tip_timer += dt
		if _tip_timer >= P.TIP_HOLD:
			var high_fork := _fork_tip.global_position.y - global_position.y >= P.TIP_HIGH_FORK_M \
				and absf(speed_kmh) >= P.TIP_HIGH_SPEED_KMH and absf(steer) >= P.TIP_SHARP_STEER
			_tip_over(tip_model.critical_edge, maxf(risk, 1.0), "high_fork_turn" if high_fork else "stability")
	else:
		_tip_timer = 0.0


## 조향의 바깥쪽으로 전도. 튜토리얼의 저속 시연도 같은 물리 동작을 사용한다.
func start_lateral_rollover(steer: float, trigger: String) -> void:
	_tip_over(1 if steer > 0.0 else 2, maxf(1.0, tip_model.tip_risk), trigger)


func _tip_over(edge: int, risk: float, trigger: String) -> void:
	if tipped:
		return
	tipped = true
	tip_warning = false
	tip_model.tip_risk = risk
	_tip_rolling = true
	_tip_demonstration = trigger == "tutorial"
	match edge:
		0:
			_tip_axis_local = Vector3.RIGHT
		1:
			_tip_axis_local = Vector3.BACK  # -X(운전자 오른쪽)
		2:
			_tip_axis_local = Vector3.FORWARD  # +X(운전자 왼쪽)
	var impulse_scale := 0.25 if _tip_demonstration else 1.0
	apply_torque_impulse(global_basis * _tip_axis_local * P.TIP_ROLL_IMPULSE * impulse_scale)
	if is_instance_valid(camera_rig):
		camera_rig.show_rollover(_tip_axis_local.z, _tip_demonstration)
	var carried_mass := load_model.load_mass
	if not _tip_demonstration:
		load_model.drop_fell("tip_over")
	EventBus.emit_event(&"tip_over", {"tip_risk": risk, "cause": "forward" if edge == 0 else "lateral",
		"trigger": trigger, "speed_kmh": _forward_speed() * 3.6, "load_mass": carried_mass,
		"pos": [global_position.x, global_position.y, global_position.z], "roll_side": _tip_axis_local.z,
		"fork_height": _fork_tip.global_position.y - global_position.y})


func _advance_rollover(dt: float) -> void:
	_tip_lock_timer += dt
	var up_alignment := global_basis.y.dot(Vector3.UP)
	var timed_out := _tip_lock_timer >= P.TIP_SETTLE_TIMEOUT
	var on_side := up_alignment <= cos(deg_to_rad(P.TIP_ROLL_RELEASE_DEG))
	if _tip_demonstration and (up_alignment <= cos(deg_to_rad(24.0)) or timed_out):
		load_model.drop_fell("tip_over", true)
	if on_side and not _tip_dust_done:
		_tip_dust_done = true
		_tip_dust()
	if on_side or timed_out:
		_tip_rolling = false
	elif up_alignment > cos(deg_to_rad(P.TIP_WHEEL_RELEASE_DEG)):
		_tip_rolling = true  # 장애물 접촉 후 다시 일어서는 경우 회전을 이어 간다.
	if _tip_rolling:
		var torque_scale := lerpf(0.30, 1.0, smoothstep(0.0, 0.55, _tip_lock_timer)) if _tip_demonstration else 1.0
		apply_torque(global_basis * _tip_axis_local * P.TIP_ROLL_TORQUE * torque_scale)
	var settled := on_side and linear_velocity.length() < 0.35 and angular_velocity.length() < 0.35
	if settled or timed_out:
		_tip_view_timer += dt
	else:
		_tip_view_timer = 0.0
	if _tip_view_timer >= rollover_view_seconds:
		tip_lock = true
		tip_locked.emit()


## 옆으로 넘어져 땅에 닿은 쪽(앞쪽 전도면 포크 쪽)에 먼지를 피운다.
func _tip_dust() -> void:
	var side := Vector3(0.0, 0.3, 1.6)  # 앞쪽 전도
	if _tip_axis_local == Vector3.BACK:
		side = Vector3(-0.75, 0.6, -0.4)
	elif _tip_axis_local == Vector3.FORWARD:
		side = Vector3(0.75, 0.6, -0.4)
	var p := to_global(side)
	p.y = minf(p.y, global_position.y + 0.3)
	CargoSpillScript.DustBurst.spawn(get_parent(), p, 1.6 if not _tip_demonstration else 0.8)


func _emit_interlock(input: Contracts.InputState, il: Dictionary) -> void:
	var why: String = il["reason"]
	var trying := input.throttle > 0.05 or input.key_state == Contracts.KEY_START
	if why == "" or (il["drive_allowed"]):
		_last_block_reason = ""
		return
	if input.key_state == Contracts.KEY_START and il["start_failed"] != "":
		why = "start_" + str(il["start_failed"])
	elif input.key_state == Contracts.KEY_START:
		return  # 시동 성공 틱
	if trying and why != _last_block_reason:
		_last_block_reason = why
		EventBus.emit_event(&"interlock_blocked", {"reason": why})


func _update_state(input: Contracts.InputState, il: Dictionary, steer: float, dt: float) -> void:
	state.tick = SimClock.tick
	state.transform = global_transform
	state.linear_velocity = linear_velocity
	state.angular_velocity = angular_velocity
	state.speed_kmh = _forward_speed() * 3.6
	state.steer_angle = steer * deg_to_rad(P.MAX_STEER_DEG)
	state.wheel_travel += wheels.front_speed * dt
	state.lift = hydraulics.lift
	state.tilt = hydraulics.tilt
	state.side_shift = hydraulics.side_shift
	state.load_attached = load_model.is_attached()
	state.load_id = load_model.load_id
	state.load_mass = load_model.load_mass
	state.tip_risk = tip_model.tip_risk
	state.lateral_accel = tip_model.accel_local.x
	state.engine_running = interlock.engine_running
	state.gear = clampi(input.gear, Contracts.MIN_GEAR, Contracts.MAX_GEAR)
	_update_engine_rpm(input.throttle, int(il["active_direction"]), input.parking_brake, dt)
	state.key_state = input.key_state
	state.direction = il["active_direction"]
	state.parking_brake = input.parking_brake
	state.seated = seated
	state.seat_belt = input.seat_belt
	state.interlock_reason = il["reason"]
	state.headlamps = input.headlamps
	state.beacon = input.beacon
	state.horn = input.horn
	state.brake_light = input.service_brake > 0.05
	state.looking_back = absf(input.look.x) > deg_to_rad(100.0)


func _update_engine_rpm(throttle: float, direction: int, parked: bool, dt: float) -> void:
	if not state.engine_running:
		state.engine_rpm = 0.0
		return
	var demand := clampf(throttle, 0.0, 1.0)
	if direction != 0 and not parked and not tipped:
		var top_speed := _gear_speed_kmh(direction, state.gear)
		var speed_fraction := clampf(state.speed_kmh * direction / top_speed, 0.0, 1.0)
		demand = maxf(demand, speed_fraction * 0.35)
	var target_rpm := lerpf(P.ENGINE_IDLE_RPM, P.ENGINE_MAX_RPM, demand)
	var current_rpm := maxf(state.engine_rpm, P.ENGINE_IDLE_RPM)
	var response := 0.20 if target_rpm > current_rpm else 0.34
	state.engine_rpm = lerpf(current_rpm, target_rpm, 1.0 - exp(-dt / response))


## 물리 틱: 포크 충돌체와 ForkTip 높이에 필요한 마스트 자세만 갱신한다.
## 조작부·바퀴·조명·계기판은 물리에 관여하지 않으므로 렌더 프레임(_process)에서 갱신한다.
func _pose_visual(_dt: float) -> void:
	if visual == null or not visual.has_method("pose_controls"):
		state.fork_tip_height = _fork_tip.global_position.y
		return
	visual.pose_mechanisms(_visual_lift(state.lift), state.tilt, state.side_shift)
	state.fork_tip_height = _fork_tip.global_position.y
	if _dt <= 0.0:
		_pose_cosmetic()


func _process(_delta: float) -> void:
	if not frozen:
		_pose_cosmetic()
		cosmetics.apply(_fork_mount, _cosmetic_loads())


func _cosmetic_loads() -> Array:
	if not load_model.is_attached():
		return []
	var out := [[load_model.attached, load_model._rel, 1.0]]
	if cargo_stability != null and cargo_stability.has_stack_top():
		out.append([cargo_stability._top, load_model._rel * cargo_stability._top_rel, CosmeticsScript.TOP_SCALE])
	return out


func _pose_cosmetic() -> void:
	if visual == null or not visual.has_method("pose_controls"):
		return
	var i := last_input
	visual.pose_controls(i.steer, i.throttle, i.service_brake, i.key_state, i.direction, i.parking_brake,
		i.lift, i.tilt, i.side_shift, i.horn)
	visual.pose_wheels(state.steer_angle / deg_to_rad(P.MAX_STEER_DEG), state.wheel_travel)
	visual.pose_lights(state.headlamps, 1.0 if state.brake_light else 0.0, state.beacon, _time)
	if visual.has_method("pose_instruments"):
		visual.pose_instruments(state)


func _visual_lift(lift: float) -> float:
	return lerpf(visual_lift_min, 1.0, lift)


func _sync_fork_body() -> void:
	if fork_body == null:
		return
	var xf := global_transform
	var inv := xf.affine_inverse()
	fork_body.global_transform = xf
	for e in _fork_shapes:
		var cs: CollisionShape3D = e[0]
		var node: Node3D = e[1]
		cs.transform = inv * node.global_transform * (e[2] as Transform3D)
		var impact_shape: CollisionShape3D = e[3]
		if impact_shape:
			impact_shape.transform = cs.transform


func _sync_world_proxy() -> void:
	var pallet: RigidBody3D = load_model.attached if load_model.is_attached() else null
	var load_xf := Transform3D.IDENTITY
	var top: RigidBody3D = null
	var top_xf := Transform3D.IDENTITY
	if pallet != null:
		load_xf = load_model.fork_mount.global_transform * load_model._rel
		if cargo_stability != null and cargo_stability.has_stack_top():
			top = cargo_stability._top
			top_xf = load_xf * cargo_stability._top_rel
	world_proxy.sync(pallet, load_xf, top, top_xf, not tipped and wheels.grounded_count >= 3)


# --- A7 사고 이벤트 부품 ---

func _setup_accident_parts() -> void:
	cargo_stability = _part("CargoStability", CargoStabilityScript) as CargoStabilityScript
	cargo_stability.setup(self, load_model)
	parking_watch = _part("ParkingWatch", ParkingWatchScript) as ParkingWatchScript
	parking_watch.setup(self)
	mast_probe.setup(visual)
	mast_top_sensor = fork_body.get_node_or_null("MastTopSensor") as Area3D
	if mast_top_sensor == null:
		mast_top_sensor = Area3D.new()
		mast_top_sensor.name = "MastTopSensor"
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = MAST_TOP_SENSOR_SIZE
		cs.shape = box
		mast_top_sensor.add_child(cs)
		fork_body.add_child(mast_top_sensor)
	mast_top_sensor.collision_layer = 0
	mast_top_sensor.collision_mask = Contracts.LAYER_WORLD | Contracts.LAYER_BUILDING
	mast_top_sensor.monitorable = false
	if not mast_top_sensor.body_entered.is_connected(_on_mast_top_entered):
		mast_top_sensor.body_entered.connect(_on_mast_top_entered)
	_sync_mast_sensor()


## 감지 상자 윗면 = 마스트 최상단. 차체 RID와 같은 위치의 fork_body 아래에서 로컬 변환으로 둔다.
func _sync_mast_sensor() -> void:
	if mast_top_sensor == null or not mast_probe.is_ready():
		return
	var c := mast_probe.corners()
	var top := (c[0] + c[1]) * 0.5
	var mast_basis := (mast_probe._inner as Node3D).global_basis.orthonormalized()
	var center := top - mast_basis.y * MAST_TOP_SENSOR_SIZE.y * 0.5
	mast_top_sensor.transform = global_transform.affine_inverse() * Transform3D(mast_basis, center)


func _on_mast_top_entered(other: Node) -> void:
	if other == self or other == fork_body:
		return
	var top := mast_top_global()
	mast_top_contact.emit(other, {"other_id": _entity_id(other), "pos": [top.x, top.y, top.z],
		"height": top.y - global_position.y, "lift": state.lift, "speed_kmh": state.speed_kmh})


# --- 충돌·근접(A2-33~34) ---

func _on_body_entered(other: Node) -> void:
	if other == null or other == fork_body:
		return
	var obj := other as CollisionObject3D
	if obj == null:
		return
	if load_model.is_attached() and other == load_model.attached:
		return
	var layer := obj.collision_layer
	var kind := "rack"
	if other.is_in_group(Contracts.GROUP_NPC) or (layer & Contracts.LAYER_NPC):
		kind = "npc"
	elif other.is_in_group(Contracts.GROUP_FORKLIFT):
		kind = "vehicle"
	elif layer & Contracts.LAYER_CARGO:
		kind = "cargo"
	elif layer & Contracts.LAYER_BUILDING:
		kind = "building"
	elif layer & Contracts.LAYER_DRIVE:
		return  # 바닥(전도 시 차체가 닿는 것 포함)은 충돌로 보지 않는다
	var id := other.get_instance_id()
	if _collision_cooldown.get(id, 0.0) > 0.0:
		return
	var other_v := Vector3.ZERO
	var other_m := 1.0e6
	if other is RigidBody3D:
		other_v = (other as RigidBody3D).linear_velocity
		other_m = (other as RigidBody3D).mass
	elif other is CharacterBody3D:
		other_v = (other as CharacterBody3D).velocity
		other_m = 80.0
	var rel := (linear_velocity - other_v).length()
	var reduced := mass * other_m / (mass + other_m)
	var impulse := rel * reduced
	if kind != "npc" and impulse < P.COLLISION_MIN_IMPULSE:
		return
	_collision_cooldown[id] = P.COLLISION_COOLDOWN
	EventBus.emit_event(&"collision", {"other_id": _entity_id(other), "kind": kind, "impulse": impulse,
		"speed_kmh": state.speed_kmh})
	if load_model.is_attached() and kind in ["rack", "building", "vehicle"] and impulse > P.FALL_IMPACT:
		_fork_impact_pending = true


func _update_collision_cooldowns(dt: float) -> void:
	for k in _collision_cooldown.keys():
		_collision_cooldown[k] -= dt
		if _collision_cooldown[k] <= 0.0:
			_collision_cooldown.erase(k)


static func _entity_id(n: Node) -> String:
	for key in ["entity_id", "npc_id", "cargo_id", "id"]:
		if n.has_meta(key):
			return str(n.get_meta(key))
	return str(n.name)


func _update_proximity(dt: float) -> void:
	_prox_timer += dt
	if _prox_timer < P.PROXIMITY_PERIOD:
		return
	_prox_timer = 0.0
	var seen := {}
	var inv := global_transform.affine_inverse()
	for b in proximity_sensor.get_overlapping_bodies():
		if b == self:
			continue
		var id := b.get_instance_id()
		seen[id] = true
		var d := footprint_distance(inv * (b as Node3D).global_position)
		var armed: bool = _prox_armed.get(id, true)
		if armed and d <= P.PROXIMITY_ALERT:
			_prox_armed[id] = false
			EventBus.emit_event(&"proximity_alert", {"other_id": _entity_id(b), "kind": "npc", "distance": d,
				"speed_kmh": state.speed_kmh, "horn": state.horn})
		elif not armed and d > P.PROXIMITY_REARM:
			_prox_armed[id] = true
	for id in _prox_armed.keys():
		if not seen.has(id):
			_prox_armed.erase(id)


## 로컬 점에서 차체 평면 외곽(포크 포함)까지 수평 거리.
static func footprint_distance(local: Vector3) -> float:
	var dx := maxf(maxf(P.FOOTPRINT_MIN.x - local.x, 0.0), local.x - P.FOOTPRINT_MAX.x)
	var dz := maxf(maxf(P.FOOTPRINT_MIN.y - local.z, 0.0), local.z - P.FOOTPRINT_MAX.y)
	return sqrt(dx * dx + dz * dz)
