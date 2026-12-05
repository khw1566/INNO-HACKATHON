extends Node3D
## A4 목업 차량(A2 컨트롤러가 없을 때 HUD 시험용). 그룹 forklift, get_state() -> VehicleState를 제공한다.
## 값은 사인파로 바뀌고, fork_tip_height는 시각 리그(플레이스홀더 또는 실제 에셋)의 ForkTip 마커 월드 Y를 읽는다.

const PLACEHOLDER := "res://assets/forklift_placeholder/forklift_placeholder.tscn"

var state := Contracts.VehicleState.new()
var rig: Node3D
var fork_tip: Node3D
var t := 0.0
var animate := true


func _ready() -> void:
	add_to_group(Contracts.GROUP_FORKLIFT)
	if ResourceLoader.exists(PLACEHOLDER):
		rig = (load(PLACEHOLDER) as PackedScene).instantiate()
		rig.name = "Visual"
		add_child(rig)
		if rig.has_method("socket"):
			fork_tip = rig.socket("", "ForkTip")
	state.engine_running = true
	state.key_state = Contracts.KEY_ON
	state.direction = Contracts.DIR_FORWARD
	state.parking_brake = false
	state.seated = true


func _physics_process(delta: float) -> void:
	if not animate:
		return
	t += delta
	var s := state
	s.tick = SimClock.tick
	s.speed_kmh = 7.0 + 6.0 * sin(t * 0.5)
	s.lift = 0.5 + 0.5 * sin(t * 0.35)
	s.tilt = sin(t * 0.6)
	s.load_attached = fmod(t, 20.0) > 6.0
	s.load_id = "pallet_03" if s.load_attached else ""
	s.load_mass = 620.0 if s.load_attached else 0.0
	s.tip_risk = clampf(0.45 + 0.5 * sin(t * 0.8), 0.0, 1.0)
	s.direction = Contracts.DIR_FORWARD if sin(t * 0.2) > -0.6 else Contracts.DIR_REVERSE
	s.seat_belt = fmod(t, 30.0) > 4.0
	s.headlamps = fmod(t, 16.0) > 8.0
	s.beacon = true
	s.interlock_reason = "" if s.seat_belt else "안전벨트를 매세요"
	rotate_y(delta * 0.15)
	position = Vector3(sin(t * 0.1) * 12.0, 0.0, cos(t * 0.1) * 8.0)
	s.transform = global_transform
	pose_rig()


## 리그 자세를 맞추고 ForkTip 마커로 포크 높이를 잰다(하드코딩 금지).
func pose_rig() -> void:
	if rig and rig.has_method("pose_mechanisms"):
		rig.pose_mechanisms(state.lift, state.tilt, state.side_shift)
	if fork_tip:
		state.fork_tip_height = fork_tip.global_position.y
	else:
		state.fork_tip_height = global_position.y


func get_state() -> Contracts.VehicleState:
	return state
