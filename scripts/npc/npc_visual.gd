extends Node3D
## 보행자 외형(A3 3.3). 1순위: Meshy로 만든 역할별 리깅 GLB(assets/npc/<role>/npc_<role>_walk.glb, 걷기 클립 포함).
## 없으면 2순위 대체 외형(캡슐 몸통 + 구 머리 + 안전모 + 조끼 띠). 스켈레톤 애니메이션이 없으면 상하 바운스·좌우 흔들림.
## 작업자 조끼 반사띠·경비원 완장은 night_emissive(야간에만 약하게 발광).

const MODEL_DIR := "res://assets/npc/%s/npc_%s_walk.glb"
const ROLE_FALLBACK := {"worker": "worker", "guard": "guard", "visitor": "visitor"}
const WALK_CLIP_SPEED := 1.25  # Meshy 걷기 클립 기준 보행 속도(m/s) 추정치
const BOB_HEIGHT := 0.04
const BOB_HZ := 2.0
const SWAY_DEG := 3.0
const FALL_S := 0.6
const CROUCH_DROP := 0.55
const STARTLE_HOP_S := 0.22
const STARTLE_HOP_M := 0.07
const WAVE_S := 2.5  # 비켜설 때 손 드는 시간
const PoseModifier := preload("res://scripts/npc/npc_pose_modifier.gd")
## 대체 외형 색(역할별).
const COLORS := {
	"worker": {"shirt": Color("#7d8794"), "vest": Color("#ff7a1a"), "pants": Color("#2b3346"), "hat": Color("#ffd21f")},
	"guard": {"shirt": Color("#1f2a4d"), "vest": Color("#1f2a4d"), "pants": Color("#1a2240"), "hat": Color("#1a2240")},
	"visitor": {"shirt": Color("#f2f2ee"), "vest": Color("#f2f2ee"), "pants": Color("#c8b48f"), "hat": Color(0, 0, 0, 0)},
}
const SKIN := Color("#e0b48f")
const BAND_COLOR := Color("#e8ff6a")

var role := "worker"
var has_skeleton_anim := false
var phone: Node3D
var _pivot: Node3D
var _model: Node3D
var _anim: AnimationPlayer
var _walk_clip := ""
var _phase := 0.0
var _fall_t := -1.0
var _fall_axis := Vector3.RIGHT
var _crouch := false
var _state := "IDLE"
var _state_t := 0.0
var _prev_pos := Vector3.ZERO
var _mod: Node  # npc_pose_modifier.gd(뼈대 있는 모델만)
var _knock_dir := Vector3.FORWARD
var _knock_dist := 0.0
var _fall_s := FALL_S


func setup(npc_role: String) -> void:
	role = npc_role if ROLE_FALLBACK.has(npc_role) else "worker"
	for c in get_children():
		c.queue_free()
	_pivot = Node3D.new()
	_pivot.name = "Pivot"
	add_child(_pivot)
	var path := MODEL_DIR % [role, role]
	if ResourceLoader.exists(path):
		var ps := load(path) as PackedScene
		if ps:
			_model = ps.instantiate() as Node3D
			_model.name = "Model"
			_pivot.add_child(_model)
			_anim = _model.find_child("AnimationPlayer", true, false) as AnimationPlayer
			if _anim:
				var names := _anim.get_animation_list()
				for n in names:
					if String(n).to_lower().contains("walk"):
						_walk_clip = n
				if _walk_clip == "" and names.size() > 0:
					_walk_clip = names[0]
				if _walk_clip != "":
					var a := _anim.get_animation(_walk_clip)
					if a:
						a.loop_mode = Animation.LOOP_LINEAR
					has_skeleton_anim = true
					_anim.play(_walk_clip)
					_anim.pause()
			var sk := _model.find_children("*", "Skeleton3D", true, false)
			if not sk.is_empty():
				_mod = PoseModifier.new()
				_mod.name = "PoseOverlay"
				_mod.set("fall_seed", float(abs(hash(str(get_parent().name) if get_parent() else role)) % 1000) / 100.0)
				(sk[0] as Skeleton3D).add_child(_mod)
	if _model == null:
		_model = _build_fallback()
		_pivot.add_child(_model)
	_add_reflective_band()
	phone = _build_phone()
	_pivot.add_child(phone)
	phone.visible = false


func set_pose(state: String, distracted: bool) -> void:
	if state != _state:
		_state_t = 0.0
	_state = state
	if phone:
		phone.visible = distracted and state in ["DISTRACTED", "CROSSING", "IDLE"]
	var crouch := state == "WORK"
	if crouch != _crouch:
		_crouch = crouch
		if _model and _mod == null:
			# 뼈대가 없는 대체 외형: 세로로 눌러 키를 약 1/2로(발은 지면에 유지).
			_model.scale = Vector3(1.05, 1.0 - CROUCH_DROP / 1.2, 1.05) if crouch else Vector3.ONE
	if state == "HIT" and _fall_t < 0.0:
		fall(Vector3.FORWARD)


## 매 물리 틱(결정적 dt). speed = 현재 보행 속도(m/s).
func animate(dt: float, state: String, speed: float) -> void:
	_state_t += dt
	var moved := 0.0
	if is_inside_tree():
		if _prev_pos != Vector3.ZERO:
			moved = global_position.distance_to(_prev_pos) / maxf(dt, 0.0001)
		_prev_pos = global_position
	if _mod:
		_mod.time += dt
	if _fall_t >= 0.0:
		_animate_fall(dt)
		return
	_update_overlays(dt, state)
	# 깜짝 놀라 펄쩍: 처음 0.22초 동안 살짝 뛰어오른다.
	var hop := sin(PI * _state_t / STARTLE_HOP_S) * STARTLE_HOP_M if state == "STARTLED" and _state_t < STARTLE_HOP_S else 0.0
	if has_skeleton_anim and _anim:
		_pivot.position.y = hop
		var backing := state == "STARTLED" and moved > 0.1
		if speed > 0.05 or backing:
			# 놀라서 물러날 때는 걷기 클립을 거꾸로 재생해 뒷걸음질로 보이게 한다.
			_anim.speed_scale = (-moved if backing else speed) / WALK_CLIP_SPEED
			if not _anim.is_playing():
				_anim.play(_walk_clip)
		else:
			if _anim.is_playing():
				_anim.pause()
		return
	if speed > 0.05:
		_phase += dt * BOB_HZ * TAU * (speed / 1.3)
		_pivot.position.y = absf(sin(_phase)) * BOB_HEIGHT + hop
		_pivot.rotation.z = sin(_phase * 0.5) * deg_to_rad(SWAY_DEG)
	else:
		_pivot.position.y = lerpf(_pivot.position.y, 0.0, 0.2) + hop
		_pivot.rotation.z = lerpf(_pivot.rotation.z, 0.0, 0.2)


## 덧입히는 자세 세기를 상태에 맞춰 부드럽게 바꾼다.
func _update_overlays(dt: float, state: String) -> void:
	if _mod == null:
		return
	var crouch_t := 1.0 if state == "WORK" else 0.0
	var startle_t := 1.0 if state == "STARTLED" else 0.0
	var wave_t := 1.0 if state == "YIELD" and _state_t < WAVE_S else 0.0
	var look_t := 1.0 if state in ["YIELD", "STARTLED"] else 0.0
	var relax_t := 1.0 if not (_anim and _anim.is_playing()) else 0.0
	_mod.relax = move_toward(_mod.relax, relax_t, dt * 4.0)
	_mod.crouch = move_toward(_mod.crouch, crouch_t, dt * 2.2)
	_mod.startle = move_toward(_mod.startle, startle_t, dt * (9.0 if startle_t > _mod.startle else 2.5))
	_mod.wave = move_toward(_mod.wave, wave_t, dt * 3.5)
	_mod.look = move_toward(_mod.look, look_t, dt * 3.0)
	if _mod.look > 0.0:
		var fk := get_tree().get_first_node_in_group(Contracts.GROUP_FORKLIFT) as Node3D if is_inside_tree() else null
		if fk:
			_mod.look_target = fk.global_position + Vector3.UP * 1.2


## 넘어짐: 밀린 방향으로 넘어지며 미끄러지고(속도에 비례), 땅에 닿아 한 번 튀었다 가라앉는다.
func _animate_fall(dt: float) -> void:
	_fall_t += dt
	var f := clampf(_fall_t / _fall_s, 0.0, 1.0)
	var ang := f * f * deg_to_rad(88.0)
	var lift := 0.05 * f
	if _fall_t > _fall_s:
		var t := _fall_t - _fall_s
		var bounce := exp(-t / 0.12) * sin(t * 26.0)
		ang = deg_to_rad(88.0) - deg_to_rad(7.0) * bounce
		lift = 0.05 + 0.03 * absf(bounce)
	var slide := _knock_dist * (1.0 - pow(1.0 - minf(_fall_t / (_fall_s * 1.6), 1.0), 3.0))
	_pivot.transform = Transform3D(Basis(_fall_axis, ang), _knock_dir * slide + Vector3(0, lift, 0))
	if _anim and _anim.is_playing():
		_anim.pause()
	if _mod:
		_mod.relax = 0.0
		_mod.crouch = 0.0
		_mod.startle = 0.0
		_mod.wave = 0.0
		_mod.look = 0.0
		_mod.fall = f
		_mod.fall_time = _fall_t


## 넘어짐 연출. push = 밀린 방향(월드), speed = 부딪힌 속도(m/s).
func fall(push: Vector3, speed := 2.0) -> void:
	if _fall_t >= 0.0:
		return
	var local := global_transform.basis.inverse() * push if is_inside_tree() else push
	local.y = 0.0
	if local.length() < 0.01:
		local = Vector3.FORWARD
	local = local.normalized()
	_fall_axis = Vector3.UP.cross(local).normalized()
	_knock_dir = local
	_knock_dist = clampf(speed * 0.28, 0.15, 1.3)
	_fall_s = clampf(FALL_S - speed * 0.04, 0.38, FALL_S)  # 세게 부딪힐수록 빨리 넘어진다
	_fall_t = 0.0
	_model.scale = Vector3.ONE
	if phone:
		phone.visible = false


func _mat(c: Color, emissive := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.8
	if emissive:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = 0.6
	return m


func _mesh(mesh: Mesh, c: Color, pos: Vector3, parent: Node3D, node_name: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = _mat(c)
	mi.position = pos
	parent.add_child(mi)
	return mi


func _build_fallback() -> Node3D:
	var root := Node3D.new()
	root.name = "Fallback"
	var col: Dictionary = COLORS[role]
	var legs := CapsuleMesh.new()
	legs.radius = 0.13
	legs.height = 0.85
	_mesh(legs, col["pants"], Vector3(0, 0.43, 0), root, "Legs")
	var torso := CapsuleMesh.new()
	torso.radius = 0.2
	torso.height = 0.7
	_mesh(torso, col["vest"] if role == "worker" else col["shirt"], Vector3(0, 1.15, 0), root, "Torso")
	var head := SphereMesh.new()
	head.radius = 0.12
	head.height = 0.24
	_mesh(head, SKIN, Vector3(0, 1.6, 0.0), root, "Head")
	var hat_col: Color = col["hat"]
	if hat_col.a > 0.0:
		var hat := SphereMesh.new()
		hat.radius = 0.14
		hat.height = 0.14
		hat.is_hemisphere = true
		_mesh(hat, hat_col, Vector3(0, 1.66, 0), root, "Hat")
	for side in [-1.0, 1.0]:
		var arm := CapsuleMesh.new()
		arm.radius = 0.055
		arm.height = 0.62
		var a := _mesh(arm, col["shirt"], Vector3(0.25 * side, 1.12, 0), root, "Arm_%s" % ("L" if side > 0 else "R"))
		a.rotation.z = deg_to_rad(8.0) * side
	return root


## 작업자: 가슴 높이 반사띠 고리, 경비원: 왼팔 완장. 방문자는 없음(보호구 미착용).
func _add_reflective_band() -> void:
	if role == "visitor":
		return
	var band := MeshInstance3D.new()
	band.name = "ReflectiveBand"
	var tm := TorusMesh.new()
	if role == "worker":
		tm.inner_radius = 0.19
		tm.outer_radius = 0.215
		band.position = Vector3(0, 1.08, 0)
	else:
		tm.inner_radius = 0.05
		tm.outer_radius = 0.065
		band.position = Vector3(0.24, 1.22, 0)
	band.mesh = tm
	band.material_override = _mat(BAND_COLOR, true)
	band.transparency = 0.0
	_pivot.add_child(band)
	_attach_to_bone(band, "Spine01" if role == "worker" else "LeftArm")
	band.visible = role == "worker" or role == "guard"
	var nc := get_node_or_null("/root/NightCycle")
	if nc and nc.has_method("mark_emissive"):
		# mark_emissive는 surface override만 본다 → material_override 대신 surface에 둔다.
		band.set_surface_override_material(0, band.material_override)
		band.material_override = null
		nc.call("mark_emissive", band, 0.8)


## 뼈대가 있으면 노드를 해당 뼈에 붙여 쪼그려 앉기·넘어짐 자세를 따라가게 한다(놓인 자리는 그대로).
func _attach_to_bone(node: Node3D, bone: String) -> void:
	var found := _model.find_children("*", "Skeleton3D", true, false) if _model else []
	if found.is_empty():
		return
	var sk := found[0] as Skeleton3D
	var bi := sk.find_bone(bone)
	if bi < 0:
		return
	# 피벗 기준 스켈레톤 변환(트리 밖이어도 계산되게 부모를 따라 곱한다).
	var skel_in_pivot := Transform3D.IDENTITY
	var n: Node = sk
	while n != null and n != _pivot:
		if n is Node3D:
			skel_in_pivot = (n as Node3D).transform * skel_in_pivot
		n = n.get_parent()
	var bone_in_pivot := skel_in_pivot * sk.get_bone_global_rest(bi)
	var att := BoneAttachment3D.new()
	att.name = "Attach_" + node.name
	att.bone_name = bone
	sk.add_child(att)
	var keep := node.transform
	node.get_parent().remove_child(node)
	att.add_child(node)
	node.transform = bone_in_pivot.affine_inverse() * keep


func _build_phone() -> Node3D:
	var p := Node3D.new()
	p.name = "PhoneProp"
	var body := BoxMesh.new()
	body.size = Vector3(0.075, 0.15, 0.01)
	var mi := _mesh(body, Color("#111418"), Vector3.ZERO, p, "Body")
	var screen := BoxMesh.new()
	screen.size = Vector3(0.065, 0.13, 0.002)
	var sc := _mesh(screen, Color("#7fd3ff"), Vector3(0, 0, 0.006), p, "Screen")
	var sm := sc.material_override as StandardMaterial3D
	sm.emission_enabled = true
	sm.emission = Color("#7fd3ff")
	sm.emission_energy_multiplier = 1.2
	mi.rotation.x = 0.0
	p.position = Vector3(0.12, 1.22, 0.3)
	p.rotation.x = deg_to_rad(-55.0)
	return p
