extends SkeletonModifier3D
## 보행자 뼈대에 걷기 클립 위로 덧입히는 절차적 자세(Meshy 휴머노이드: Hips·Spine02·LeftUpLeg…).
## 각 효과의 세기(0..1)는 npc_visual이 물리 틱마다 정한다. 회전은 모두 "모델 공간" 축(위·앞·왼쪽)으로
## 계산해 뼈 로컬 축 방향에 의존하지 않는다. Skeleton3D가 매 프레임 수정 전 자세로 되돌리므로 누적되지 않는다.
##  relax   멈춰 섰을 때 팔을 내림
##  crouch  쪼그려 앉아 바닥 작업(엉덩이를 낮추고 무릎·허리를 굽힘)
##  startle 깜짝 놀람(상체 젖힘, 팔을 가슴 앞으로 움츠림, 무릎 살짝 굽힘)
##  wave    비켜서며 손 들어 신호(오른팔을 들고 흔듦)
##  look    고개를 look_target 쪽으로
##  fall    넘어짐(0..1 진행) + 관성으로 늦게 따라오는 팔다리(래그돌 근사)

var relax := 0.0  # 멈춰 선 걷기 프레임의 벌어진 팔을 몸 옆으로 내림
var crouch := 0.0
var startle := 0.0
var wave := 0.0
var look := 0.0
var look_target := Vector3.ZERO
var fall := 0.0
var fall_time := 0.0  # 넘어짐 시작 후 경과(s)
var fall_seed := 0.0  # 사람마다 팔다리 모양이 조금씩 다르게
var time := 0.0

var _ok := false
var _b := {}  # 이름 → 뼈 번호
var _up := Vector3.UP
var _fwd := Vector3.BACK
var _left := Vector3.RIGHT
var _thigh := 40.0
var _shin := 40.0
var _hips_rest := Vector3.ZERO

const BONES := ["Hips", "Spine02", "Spine01", "Spine", "neck", "Head", "LeftArm", "LeftForeArm", "RightArm",
	"RightForeArm", "LeftUpLeg", "LeftLeg", "LeftFoot", "RightUpLeg", "RightLeg", "RightFoot"]


func _ready() -> void:
	_bind()


func _bind() -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	for n in BONES:
		var i := sk.find_bone(n)
		if i < 0:
			_ok = false
			return
		_b[n] = i
	var g := func(n: String) -> Vector3: return sk.get_bone_global_rest(_b[n]).origin
	_up = (g.call("Head") - g.call("Hips")).normalized()
	_left = (g.call("LeftUpLeg") - g.call("RightUpLeg"))
	_left = (_left - _up * _left.dot(_up)).normalized()
	_fwd = _left.cross(_up).normalized()
	var hf := sk.find_bone("headfront")
	if hf >= 0:
		var d: Vector3 = sk.get_bone_global_rest(hf).origin - g.call("Head")
		if d.dot(_fwd) < 0.0:
			_fwd = -_fwd
			_left = -_left
	_thigh = g.call("LeftUpLeg").distance_to(g.call("LeftLeg"))
	_shin = g.call("LeftLeg").distance_to(g.call("LeftFoot"))
	_hips_rest = sk.get_bone_pose_position(_b["Hips"])
	_ok = true


func _process_modification_with_delta(_delta: float) -> void:
	if not _ok:
		_bind()
		if not _ok:
			return
	var sk := get_skeleton()
	if relax > 0.001:
		for side in ["Left", "Right"]:
			var out := 1.0 if side == "Left" else -1.0
			_rot(sk, side + "Arm", _fwd, deg_to_rad(-38.0) * out * relax)
			_rot(sk, side + "ForeArm", _left, deg_to_rad(-12.0) * relax)
	if crouch > 0.001:
		_crouch(sk, crouch)
	if startle > 0.001:
		_startle(sk, startle)
	if wave > 0.001:
		_wave(sk, wave)
	if look > 0.001:
		_look(sk, look)
	if fall > 0.001:
		_fall(sk, fall)


## 모델 공간 축 axis로 angle만큼 뼈를 돌린다(자식은 따라 움직인다).
func _rot(sk: Skeleton3D, bone: String, axis: Vector3, angle: float) -> void:
	if absf(angle) < 0.0001:
		return
	var i: int = _b[bone]
	var g := sk.get_bone_global_pose(i)
	var parent := sk.get_bone_parent(i)
	var pb := sk.get_bone_global_pose(parent).basis if parent >= 0 else Basis.IDENTITY
	var nb := Basis(axis, angle) * g.basis.orthonormalized()
	sk.set_bone_pose_rotation(i, (pb.orthonormalized().inverse() * nb).get_rotation_quaternion())


## 뼈를 휴지 자세 쪽으로 w만큼 되돌린다(정지한 걷기 프레임의 다리를 곧게 편 뒤 굽히려고).
func _toward_rest(sk: Skeleton3D, bone: String, w: float) -> void:
	var i: int = _b[bone]
	var cur := sk.get_bone_pose_rotation(i)
	var rest := sk.get_bone_rest(i).basis.get_rotation_quaternion()
	sk.set_bone_pose_rotation(i, cur.slerp(rest, w))


func _crouch(sk: Skeleton3D, c: float) -> void:
	for n in ["Spine02", "Spine01", "Spine", "LeftUpLeg", "LeftLeg", "LeftFoot", "RightUpLeg", "RightLeg", "RightFoot"]:
		_toward_rest(sk, n, c)
	var a := deg_to_rad(105.0) * c  # 허벅지를 앞으로(무릎이 가슴 쪽)
	var b := deg_to_rad(125.0) * c  # 무릎 굽힘(정강이를 뒤로)
	# 발이 바닥에 남도록 엉덩이를 낮춘다.
	var stand := _thigh + _shin
	var height := _thigh * cos(a) + _shin * cos(a - b)
	var drop := stand - height
	var hips_parent := sk.get_bone_parent(_b["Hips"])
	var up_local := _up if hips_parent < 0 else sk.get_bone_global_pose(hips_parent).basis.inverse() * _up
	sk.set_bone_pose_position(_b["Hips"], _hips_rest - up_local.normalized() * drop + _fwd * (-0.12 * stand * c))
	for side in ["Left", "Right"]:
		var splay := deg_to_rad(14.0) * c * (1.0 if side == "Left" else -1.0)
		_rot(sk, side + "UpLeg", _fwd, -splay)
		_rot(sk, side + "UpLeg", _left, -a)
		_rot(sk, side + "Leg", _left, b)
		_rot(sk, side + "Foot", _left, -(b - a))
	_rot(sk, "Spine02", _left, deg_to_rad(30.0) * c)
	_rot(sk, "Spine", _left, deg_to_rad(12.0) * c)
	_rot(sk, "Head", _left, deg_to_rad(18.0) * c)
	for side in ["Left", "Right"]:
		_rot(sk, side + "Arm", _left, deg_to_rad(-55.0) * c)
		_rot(sk, side + "ForeArm", _left, deg_to_rad(-35.0) * c)


func _startle(sk: Skeleton3D, s: float) -> void:
	_rot(sk, "Spine02", _left, deg_to_rad(-14.0) * s)
	_rot(sk, "Head", _left, deg_to_rad(-12.0) * s)
	for side in ["Left", "Right"]:
		var out := 1.0 if side == "Left" else -1.0
		_rot(sk, side + "Arm", _left, deg_to_rad(-65.0) * s)
		_rot(sk, side + "Arm", _fwd, deg_to_rad(-20.0) * s * out)
		_rot(sk, side + "ForeArm", _left, deg_to_rad(-95.0) * s)
		_rot(sk, side + "Leg", _left, deg_to_rad(18.0) * s)
		_rot(sk, side + "UpLeg", _left, deg_to_rad(-10.0) * s)


func _wave(sk: Skeleton3D, w: float) -> void:
	_rot(sk, "RightArm", _fwd, deg_to_rad(-25.0) * w)
	_rot(sk, "RightArm", _left, deg_to_rad(-150.0) * w)
	_rot(sk, "RightForeArm", _fwd, deg_to_rad(-25.0 + 22.0 * sin(time * 9.0)) * w)
	_rot(sk, "Spine", _fwd, deg_to_rad(4.0) * w)


func _look(sk: Skeleton3D, w: float) -> void:
	var to := sk.global_transform.affine_inverse() * look_target
	var head := sk.get_bone_global_pose(_b["Head"]).origin
	var d := to - head
	d -= _up * d.dot(_up)
	if d.length() < 0.001:
		return
	var yaw := clampf(_fwd.signed_angle_to(d.normalized(), _up), deg_to_rad(-75.0), deg_to_rad(75.0)) * w
	_rot(sk, "neck", _up, yaw * 0.4)
	_rot(sk, "Head", _up, yaw * 0.6)


## 넘어짐: 몸 전체 회전은 npc_visual이 맡고, 여기서는 관성으로 늦게 따라오다 땅에서 출렁이며
## 자리 잡는 팔다리·머리를 만든다(감쇠 진동 곡선).
func _fall(sk: Skeleton3D, f: float) -> void:
	var t := fall_time
	var settle := 1.0 - exp(-t / 0.35) * cos(t * 11.0)
	var whip := exp(-t / 0.25) * sin(t * 14.0)
	var r := fall_seed
	for side in ["Left", "Right"]:
		var out := 1.0 if side == "Left" else -1.0
		var vary := 1.0 + 0.25 * sin(r * 3.1 + out)
		_rot(sk, side + "Arm", _fwd, deg_to_rad(-70.0) * out * settle * vary * f)
		_rot(sk, side + "Arm", _left, deg_to_rad(-35.0 + 25.0 * whip) * vary)
		_rot(sk, side + "ForeArm", _left, deg_to_rad(-30.0 * settle + 20.0 * whip))
		_rot(sk, side + "UpLeg", _fwd, deg_to_rad(-12.0) * out * settle)
	var bent := "Left" if fmod(r, 2.0) < 1.0 else "Right"
	_rot(sk, bent + "UpLeg", _left, deg_to_rad(-40.0) * settle)
	_rot(sk, bent + "Leg", _left, deg_to_rad(70.0) * settle)
	_rot(sk, "Spine02", _left, deg_to_rad(-10.0) * settle + deg_to_rad(12.0) * whip)
	_rot(sk, "Head", _left, deg_to_rad(-20.0) * whip + deg_to_rad(8.0) * settle)
	_rot(sk, "Head", _up, deg_to_rad(25.0) * settle * sin(r * 5.0))
