extends Node3D
## 운전석, 추적, 자유, 고정 시점. 차량 전방은 로컬 +Z다.

const MARKERS := preload("res://scripts/vehicle/vehicle_markers.gd")
const CabSettings := preload("res://scripts/ui/cab_view_settings.gd")
const LOOK_SPEED := 0.004
const FOLLOW_HEIGHT := 1.35
const ROLLOVER_FOLLOW_HEIGHT := 1.0
const DEFAULT_DISTANCE := 6.0
const DEFAULT_PITCH := 0.30
const FREE_SPEED := 8.0
const CAB_FOV_MIN := 35.0
const CAB_FOV_MAX := 100.0
const CAB_FOV_STEP := 5.0

var mode := "follow"
var _vehicle: Node3D
var _target: Node3D
var _eye: Node3D
var _look := Vector2.ZERO  # 운전자 기준 yaw, pitch
var _orbit := Vector2(0.0, DEFAULT_PITCH)
var _free_look := Vector2.ZERO
var _distance := DEFAULT_DISTANCE
var _arm_length := -1.0
var _follow_reference_yaw := NAN
var _pre_rollover_mode := ""
var _pre_rollover_orbit := Vector2.ZERO
var _pre_rollover_yaw := NAN
var _rollover_preview := false
var _default_fov: float
var _cab_fov: float
var _probe := SphereShape3D.new()
var _blend_from := Transform3D.IDENTITY
var _blend_from_fov := 0.0
var _blend_left := 0.0
var _blend_total := 0.0

@onready var camera: Camera3D = $Camera3D


func _ready() -> void:
	_probe.radius = 0.20
	_default_fov = camera.fov
	_cab_fov = _default_fov
	camera.make_current()
	camera.near = 0.06


func setup(main: Node, watch_difficulty := true) -> void:
	_vehicle = main.get_node_or_null("Forklift") as Node3D
	if _vehicle is ForkliftController:
		_vehicle.camera_rig = self
	if watch_difficulty:
		GameConfig.difficulty_changed.connect(_apply_difficulty)
	_apply_difficulty(GameConfig.difficulty)


func set_mode(value: String, arg: Node3D = null) -> void:
	var previous := mode
	_blend_left = 0.0
	match value:
		"first_person":
			_target = arg if arg else _vehicle
			var visual := _target.get_node_or_null("Visual") if _target else null
			_eye = MARKERS.require(visual, "EyePoint") if visual is Node3D else null
			if previous != value:
				_look = Vector2.ZERO
		"follow", "third_person":
			value = "follow"
			_target = arg if arg else _vehicle
			_arm_length = -1.0
		"fixed":
			_target = arg
		"free":
			var angles := camera.global_basis.get_euler()
			_free_look = Vector2(angles.y, angles.x)
			_target = null
		_:
			return
	mode = value
	camera.fov = _cab_fov if mode == "first_person" else _default_fov
	_publish_view()
	_update_view(0.0)


## 현재 화면에서 새 시점으로 seconds 동안 부드럽게 옮겨 간다. 이동 중에도 목표 시점은 차량을 따라간다.
func blend_to_mode(value: String, seconds := 1.2, arg: Node3D = null) -> void:
	var from := camera.global_transform
	var from_fov := camera.fov
	set_mode(value, arg)
	if seconds <= 0.0 or mode == "free":
		return
	_blend_from = from
	_blend_from_fov = from_fov
	_blend_total = seconds
	_blend_left = seconds
	_update_view(0.0)


func _apply_difficulty(_name: String) -> void:
	set_mode(str(GameConfig.get_param("camera", "first_person")))


func show_rollover(side: float, demonstration := false) -> void:
	_pre_rollover_mode = mode
	_pre_rollover_orbit = _orbit
	_pre_rollover_yaw = _follow_reference_yaw
	_rollover_preview = demonstration
	var side_sign := -1.0 if side < 0.0 else 1.0
	if demonstration:
		var forward := _vehicle.global_basis.z
		_follow_reference_yaw = atan2(forward.x, forward.z)
		_orbit = Vector2(deg_to_rad(72.0) * side_sign, 0.58)
	else:
		_orbit = Vector2(deg_to_rad(65.0) * side_sign, DEFAULT_PITCH)
	set_mode("follow")


func restore_rollover_view() -> void:
	if _pre_rollover_mode.is_empty():
		return
	_rollover_preview = false
	_orbit = _pre_rollover_orbit
	_follow_reference_yaw = _pre_rollover_yaw
	# 점검용 고정 시점은 튜토리얼이 구간을 다시 배치할 때 직접 복원한다.
	set_mode("follow" if _pre_rollover_mode == "fixed" else _pre_rollover_mode)
	_pre_rollover_mode = ""


func set_follow_reference(yaw: float) -> void:
	var changed := not (is_nan(yaw) and is_nan(_follow_reference_yaw)) and yaw != _follow_reference_yaw
	_follow_reference_yaw = yaw
	if changed:
		_arm_length = -1.0
	refresh_target()


func set_follow_orbit(yaw: float, pitch: float) -> void:
	_orbit = Vector2(wrapf(yaw, -PI, PI), clampf(pitch, 0.08, 1.40))
	_arm_length = -1.0
	refresh_target()


func refresh_target() -> void:
	_update_view(0.0)


func _unhandled_input(event: InputEvent) -> void:
	if _rollover_preview:
		return
	if event.is_action_pressed("camera_toggle") and is_instance_valid(_vehicle) and _target == _vehicle \
			and bool(GameConfig.get_param("allow_camera_toggle", true)) and mode in ["follow", "first_person"]:
		if _vehicle is ForkliftController and _vehicle.tipped:
			return
		set_mode("follow" if mode == "first_person" else "first_person")
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_RIGHT) != 0:
		var delta: Vector2 = event.relative * LOOK_SPEED * CabSettings.mouse_sensitivity
		match mode:
			"first_person":
				_look.x = clampf(_look.x - delta.x, deg_to_rad(-150), deg_to_rad(150))
				_look.y = clampf(_look.y - delta.y, deg_to_rad(-60), deg_to_rad(40))
				_publish_view()
			"follow":
				_orbit.x = wrapf(_orbit.x - delta.x, -PI, PI)
				_orbit.y = clampf(_orbit.y + delta.y, 0.08, 1.40)
			"free":
				_free_look.x -= delta.x
				_free_look.y = clampf(_free_look.y - delta.y, -1.55, 1.55)
			_:
				return
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_MIDDLE and mode == "first_person":
			_cab_fov = _default_fov
			camera.fov = _cab_fov
			get_viewport().set_input_as_handled()
		elif event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var step := -1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0
			match mode:
				"first_person":
					_cab_fov = clampf(_cab_fov + step * CAB_FOV_STEP, CAB_FOV_MIN, CAB_FOV_MAX)
					camera.fov = _cab_fov
				"follow":
					_distance = clampf(_distance + step * 0.6, 3.0, 12.0)
				_:
					return
			get_viewport().set_input_as_handled()


func _publish_view() -> void:
	if not is_instance_valid(_vehicle) or not _vehicle is ForkliftController:
		return
	var in_cab := mode == "first_person" and _target == _vehicle
	_vehicle.look_angles = _look if in_cab else Vector2.ZERO
	_vehicle.get_node("CockpitPicker").set_cockpit_enabled(in_cab)
	if _vehicle.visual.has_method("set_cockpit_detail_visible"):
		_vehicle.visual.set_cockpit_detail_visible(in_cab)


func _physics_process(dt: float) -> void:
	if mode == "follow" and is_instance_valid(_target):
		var offset := _follow_offset()
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = _probe
		query.transform.origin = _follow_pivot()
		query.motion = offset * _distance
		query.collision_mask = Contracts.LAYER_WORLD | Contracts.LAYER_BUILDING
		var safe := get_world_3d().direct_space_state.cast_motion(query)[0] * _distance
		_arm_length = safe if _arm_length < 0.0 else minf(safe, _arm_length + 12.0 * dt)
	_update_view(dt)


func _update_view(dt: float) -> void:
	if mode == "free":
		camera.global_basis = Basis.from_euler(Vector3(_free_look.y, _free_look.x, 0.0))
		var move := Input.get_vector("steer_left", "steer_right", "throttle", "brake")
		camera.global_position += camera.global_basis * Vector3(move.x, 0.0, move.y) * FREE_SPEED * dt
		return
	if not is_instance_valid(_target):
		return
	match mode:
		"first_person":
			var origin: Vector3 = _eye.global_position if is_instance_valid(_eye) else _target.to_global(MARKERS.FALLBACK["EyePoint"])
			var rest_pitch: float = _eye.rotation.x if is_instance_valid(_eye) else 0.0
			var basis := _target.global_basis.orthonormalized() * Basis.from_euler(Vector3(rest_pitch + _look.y, PI + _look.x, 0.0))
			camera.global_transform = Transform3D(basis, origin)
		"follow":
			var offset := _follow_offset()
			var length := _distance if _arm_length < 0.0 else maxf(0.01, _arm_length)
			camera.global_transform = Transform3D(Basis.looking_at(-offset), _follow_pivot() + offset * length)
		"fixed":
			camera.global_transform = _target.global_transform
	if _blend_left > 0.0:
		_blend_left = maxf(0.0, _blend_left - dt)
		var w := smoothstep(0.0, 1.0, 1.0 - _blend_left / _blend_total)
		var goal := camera.global_transform
		camera.global_transform = Transform3D(
			_blend_from.basis.orthonormalized().slerp(goal.basis.orthonormalized(), w),
			_blend_from.origin.lerp(goal.origin, w))
		var goal_fov := _cab_fov if mode == "first_person" else _default_fov
		camera.fov = lerpf(_blend_from_fov, goal_fov, w)


func _follow_pivot() -> Vector3:
	var height := ROLLOVER_FOLLOW_HEIGHT if _rollover_preview else FOLLOW_HEIGHT
	return _target.global_position + Vector3.UP * height


func _follow_offset() -> Vector3:
	var f := _target.global_basis.z
	var fixed_heading := not is_nan(_follow_reference_yaw)
	var yaw := _follow_reference_yaw if fixed_heading else atan2(f.x, f.z)
	var pitch := maxf(_orbit.y, 0.55) if fixed_heading else _orbit.y
	return Basis(Vector3.UP, yaw + _orbit.x) * Vector3(0.0, sin(pitch), -cos(pitch))
