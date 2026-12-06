class_name Contracts
extends RefCounted
## 트랙 간 공유 계약(전체 계획서 5장). 상수·데이터 클래스만 둔다. 구현 로직 금지.
## 변경은 A0 승인 + 전체 계획서 5장 갱신으로만. 필드 추가만 허용, 이름 변경·삭제 금지.

const REPLAY_SCHEMA := "inno-forklift-replay-v1"
const REPORT_SCHEMA := "inno-forklift-report-v1"
const PHYSICS_HZ := 60
const SNAPSHOT_HZ := 10
const LEGACY_MAP_ID := "factory_v1"
const MAP_ID := "factory_v2"
const HARBOR_MAP_ID := "harbor_v1"

# 물리 레이어 비트(전체 계획서 2.1). 레이어 번호 n → 1 << (n - 1).
const LAYER_WORLD := 1 << 0
const LAYER_FORKLIFT := 1 << 1
const LAYER_FORKS := 1 << 2
const LAYER_CARGO := 1 << 3
const LAYER_NPC := 1 << 4
const LAYER_CAB := 1 << 5
const LAYER_DRIVE := 1 << 6
const LAYER_TRIGGER := 1 << 7
const LAYER_BUILDING := 1 << 8
const LAYER_SENSOR := 1 << 9

# 맵 그룹(전체 계획서 5.9).
const GROUP_ZONE := "zone"
const GROUP_PALLET_SLOT := "pallet_slot"
const GROUP_NPC_SPAWN := "npc_spawn"
const GROUP_NPC_PATH := "npc_path"
const GROUP_NIGHT_LIGHT := "night_light"
const GROUP_CARGO := "cargo"
const GROUP_NPC := "npc"
const GROUP_FORKLIFT := "forklift"

const ZONE_IDS := ["road", "ramp", "guardhouse", "dorm", "warehouse", "loading_dock", "truck_bay", "toilet", "pedestrian_walk", "yard"]

# EventBus 시그널 이름(전체 계획서 5.4).
const EVENT_SIGNALS := [
	&"hazard_started", &"hazard_resolved", &"proximity_alert", &"collision", &"tip_over",
	&"load_event", &"interlock_blocked", &"violation", &"zone_entered", &"zone_exited",
	&"shift_started", &"shift_ended", &"phone_event",
]

const KEY_OFF := 0
const KEY_ON := 1
const KEY_START := 2
const DIR_REVERSE := -1
const DIR_NEUTRAL := 0
const DIR_FORWARD := 1
const MIN_GEAR := 1
const MAX_GEAR := 3
const START_GEAR := 2

# 체크섬 양자화 단위(A5 checksum.gd와 공유).
const QUANT_POS := 0.001  # m
const QUANT_QUAT := 0.0001  # 쿼터니언 성분
const QUANT_RATIO := 0.001  # lift, tilt, tip_risk 등 비율
const QUANT_ANGLE_DEG := 0.1  # 각도(도)


## 입력 → 컨트롤러. 매 물리 틱 1개(전체 계획서 5.1).
class InputState:
	extends RefCounted
	const FIELDS := ["steer", "throttle", "service_brake", "key_state", "direction", "parking_brake",
		"lift", "tilt", "side_shift", "horn", "headlamps", "beacon", "seat_belt", "phone_dismiss", "look", "gear"]

	var steer: float = 0.0  # -1..1, +1 = 운전자 왼쪽 선회
	var throttle: float = 0.0  # 0..1
	var service_brake: float = 0.0  # 0..1
	var key_state: int = 0  # 0=OFF, 1=ON, 2=START
	var direction: int = 0  # -1=R, 0=N, 1=F
	var parking_brake: bool = false
	var lift: float = 0.0  # -1..1, +상승
	var tilt: float = 0.0  # -1..1, +후경
	var side_shift: float = 0.0  # -1..1
	var horn: bool = false
	var headlamps: bool = false
	var beacon: bool = false
	var seat_belt: bool = false
	var phone_dismiss: bool = false
	var look: Vector2 = Vector2.ZERO
	var gear: int = MAX_GEAR  # 기어 데이터가 없는 기존 입력·리플레이는 일반 주행단

	func to_dict() -> Dictionary:
		var d := {}
		for f in FIELDS:
			d[f] = get(f)
		d["look"] = [look.x, look.y]
		return d

	static func from_dict(d: Dictionary) -> InputState:
		var s := InputState.new()
		s.apply_dict(d)
		return s

	## 있는 키만 덮어쓴다(델타 인코딩 재생용).
	func apply_dict(d: Dictionary) -> void:
		for f in FIELDS:
			if not d.has(f):
				continue
			if f == "look":
				var v: Variant = d[f]
				look = Vector2(float(v[0]), float(v[1])) if v is Array else v
			elif f in ["key_state", "direction"]:
				set(f, int(d[f]))
			elif f == "gear":
				gear = clampi(int(d[f]), MIN_GEAR, MAX_GEAR)
			elif f in ["steer", "throttle", "service_brake", "lift", "tilt", "side_shift"]:
				set(f, float(d[f]))
			else:
				set(f, bool(d[f]))

	func equals(other: InputState) -> bool:
		return other != null and diff(other).is_empty()

	## other 대비 바뀐 필드만(리플레이 inputs 델타). other == null이면 전체.
	func diff(other: InputState) -> Dictionary:
		var mine := to_dict()
		if other == null:
			return mine
		var theirs := other.to_dict()
		var out := {}
		for f in FIELDS:
			if mine[f] != theirs[f]:
				out[f] = mine[f]
		return out

	func duplicate_state() -> InputState:
		return InputState.from_dict(to_dict())


## 컨트롤러 → HUD·리그·녹화·규칙. 읽기 전용 스냅샷(전체 계획서 5.2).
class VehicleState:
	extends RefCounted
	var tick: int = 0
	var transform: Transform3D = Transform3D.IDENTITY  # 앞액슬 중심 지면점
	var linear_velocity: Vector3 = Vector3.ZERO  # m/s
	var angular_velocity: Vector3 = Vector3.ZERO  # rad/s
	var speed_kmh: float = 0.0  # 후진 음수
	var steer_angle: float = 0.0  # rad
	var wheel_travel: float = 0.0  # m
	var lift: float = 0.0  # 0..1
	var tilt: float = 0.0  # -1..1
	var side_shift: float = 0.0  # -1..1
	var fork_tip_height: float = 0.0  # m, ForkTip 월드 Y
	var load_attached: bool = false
	var load_id: String = ""
	var load_mass: float = 0.0  # kg
	var tip_risk: float = 0.0  # 0..1, 1 이상 전도
	var lateral_accel: float = 0.0  # m/s²
	var engine_running: bool = false
	var engine_rpm: float = 0.0  # 시동이 꺼지면 0
	var key_state: int = 0
	var direction: int = 0
	var parking_brake: bool = true
	var seated: bool = false
	var seat_belt: bool = false
	var interlock_reason: String = ""  # 빈 문자열 = 정상
	var headlamps: bool = false
	var beacon: bool = false
	var horn: bool = false
	var brake_light: bool = false
	var looking_back: bool = false
	var gear: int = MAX_GEAR

	const SCALAR_FIELDS := ["tick", "speed_kmh", "steer_angle", "wheel_travel", "lift", "tilt", "side_shift",
		"fork_tip_height", "load_attached", "load_id", "load_mass", "tip_risk", "lateral_accel",
		"engine_running", "engine_rpm", "key_state", "direction", "parking_brake", "seated", "seat_belt",
		"interlock_reason", "headlamps", "beacon", "horn", "brake_light", "looking_back", "gear"]

	## 벡터는 배열, transform은 pos + rot(쿼터니언 x,y,z,w).
	func to_dict() -> Dictionary:
		var d := {}
		for f in SCALAR_FIELDS:
			d[f] = get(f)
		var q := transform.basis.get_rotation_quaternion()
		d["pos"] = [transform.origin.x, transform.origin.y, transform.origin.z]
		d["rot"] = [q.x, q.y, q.z, q.w]
		d["linear_velocity"] = [linear_velocity.x, linear_velocity.y, linear_velocity.z]
		d["angular_velocity"] = [angular_velocity.x, angular_velocity.y, angular_velocity.z]
		return d

	static func from_dict(d: Dictionary) -> VehicleState:
		var s := VehicleState.new()
		for f in SCALAR_FIELDS:
			if d.has(f):
				var cur: Variant = s.get(f)
				match typeof(cur):
					TYPE_INT: s.set(f, int(d[f]))
					TYPE_FLOAT: s.set(f, float(d[f]))
					TYPE_BOOL: s.set(f, bool(d[f]))
					_: s.set(f, str(d[f]))
		if d.has("pos") and d.has("rot"):
			var p: Array = d["pos"]
			var r: Array = d["rot"]
			s.transform = Transform3D(Basis(Quaternion(r[0], r[1], r[2], r[3]).normalized()), Vector3(p[0], p[1], p[2]))
		if d.has("linear_velocity"):
			s.linear_velocity = _vec(d["linear_velocity"])
		if d.has("angular_velocity"):
			s.angular_velocity = _vec(d["angular_velocity"])
		return s

	static func _vec(a: Array) -> Vector3:
		return Vector3(float(a[0]), float(a[1]), float(a[2]))


## 위치 양자화: step 단위 정수 배열(기본 1 mm). 체크섬 직렬화용.
static func quantize_vec3(v: Vector3, step := QUANT_POS) -> Array:
	return [roundi(v.x / step), roundi(v.y / step), roundi(v.z / step)]


## 쿼터니언 양자화: 정규화 + w >= 0 정규형, 성분 0.0001 단위 정수 배열.
static func quantize_quat(q: Quaternion) -> Array:
	var n := q.normalized()
	if n.w < 0.0:
		n = -n
	return [roundi(n.x / QUANT_QUAT), roundi(n.y / QUANT_QUAT), roundi(n.z / QUANT_QUAT), roundi(n.w / QUANT_QUAT)]


## 비율 양자화(0.001 단위 정수).
static func quantize_ratio(x: float) -> int:
	return roundi(x / QUANT_RATIO)


## 각도(라디안) → 0.1° 단위 정수.
static func quantize_angle(rad: float) -> int:
	return roundi(rad_to_deg(rad) / QUANT_ANGLE_DEG)
