extends Node3D
## 박스 지게차 플레이스홀더. 외부 ForkliftRig(전체 계획서 5.3)와 같은 메서드 시그니처·마커 이름.
## 물리에 관여하지 않는다(충돌체는 A2 래퍼 소유). 씬은 tools/a0_build_placeholder.gd가 생성한다.
## 루트 = 앞액슬 중심 지면점, +Z = 포크 전방, +X = 운전자 왼쪽.

const STAGE_TRAVEL := 0.75  # InnerMast·Carriage 각각 lift*0.75 → 포크 최고 약 1.5 m
const MAX_SIDE_TRAVEL := 0.12
const MAX_TILT_DEG := 8.0
const MAX_REAR_STEER_DEG := 41.0
const WHEELBASE := 1.55
const REAR_HALF_TRACK := 0.49
const FRONT_RADIUS := 0.38
const REAR_RADIUS := 0.285
const HEADLAMP_ENERGY := 2.0
const BEACON_ENERGY := 1.8

var side_shift_installed := false
var controls := {}  # 마지막 pose_controls 값(디버그·HUD 확인용)


func _ready() -> void:
	install_side_shift(false)
	pose_mechanisms(0.0, 0.0, 0.0)
	pose_controls(0.0, 0.0, 0.0, 0, 0, true, 0.0, 0.0, 0.0)
	pose_lights(false, 0.0, false, 0.0)


## 이름 있는 마커 조회. module_path가 없거나 ""이면 루트 전체에서 찾는다.
func socket(module_path: String, node_name: String) -> Node3D:
	var base: Node = self
	if module_path != "" and has_node(module_path):
		base = get_node(module_path)
	if base.name == node_name:
		return base as Node3D
	return base.find_child(node_name, true, false) as Node3D


func install_side_shift(installed: bool) -> void:
	side_shift_installed = installed
	if not installed:
		($MastHinge/OuterMast/InnerMast/Carriage/ForkMount as Node3D).position.x = 0.0


## 플레이스홀더에는 콕핏 조작부가 없다. 값만 보관.
func pose_controls(steering: float, throttle: float, brake: float, key_state: int,
		direction: int, parking: bool, lift: float, tilt: float, shift: float, horn := false) -> void:
	controls = {"steering": steering, "throttle": throttle, "brake": brake, "key_state": key_state,
		"direction": direction, "parking": parking, "lift": lift, "tilt": tilt, "shift": shift, "horn": horn}


func pose_wheels(steering: float, wheel_travel: float) -> void:
	var command := clampf(steering, -1, 1)
	var center := deg_to_rad(MAX_REAR_STEER_DEG) * absf(command)
	for side in ["L", "R"]:
		var sign_of_side: float = 1.0 if side == "L" else -1.0
		var yaw := 0.0
		if center > 0.0001:
			var radius := WHEELBASE / tan(center)
			yaw = -signf(command) * atan2(WHEELBASE, radius - sign_of_side * signf(command) * REAR_HALF_TRACK)
		(get_node("RearWheel" + side) as Node3D).rotation.y = yaw
		(get_node("FrontWheel%s/WheelSpin" % side) as Node3D).rotation.x = wheel_travel / FRONT_RADIUS
		(get_node("RearWheel%s/WheelSpin" % side) as Node3D).rotation.x = wheel_travel / REAR_RADIUS


func pose_mechanisms(lift: float, tilt: float, shift: float) -> void:
	var travel := clampf(lift, 0, 1) * STAGE_TRAVEL
	var mast := $MastHinge/OuterMast as Node3D
	mast.rotation.x = deg_to_rad(-MAX_TILT_DEG) * clampf(tilt, -1, 1)
	($MastHinge/OuterMast/InnerMast as Node3D).position.y = travel
	($MastHinge/OuterMast/InnerMast/Carriage as Node3D).position.y = 0.041 + travel
	var slide := clampf(shift, -1, 1) * MAX_SIDE_TRAVEL if side_shift_installed else 0.0
	($MastHinge/OuterMast/InnerMast/Carriage/ForkMount as Node3D).position.x = slide


func pose_door(_open_amount: float) -> void:
	pass  # 플레이스홀더 캐빈에는 문이 없다.


func pose_lights(headlamps: bool, brake: float, beacon: bool, time: float) -> void:
	for side in ["L", "R"]:
		(get_node("CabFrame/HeadlampMount_%s/Beam" % side) as SpotLight3D).light_energy = HEADLAMP_ENERGY if headlamps else 0.0
		var tail := get_node("Counterweight/TailLamp" + side) as MeshInstance3D
		var m := tail.get_surface_override_material(0) as StandardMaterial3D
		if m:
			m.emission_energy_multiplier = 0.08 + (0.32 if headlamps else 0.0) + clampf(brake, 0, 1) * 1.6
	var beacon_light := get_node("CabFrame/BeaconMount/Beacon") as OmniLight3D
	beacon_light.light_energy = (BEACON_ENERGY * (0.68 + 0.32 * cos(time * 9.0))) if beacon else 0.0
