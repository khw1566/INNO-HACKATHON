extends Node
## 콕핏 클릭 조작(A2-25). 레이어 6(Cab Control Targets) Area3D를 리그 조작부 피벗(없으면 기본 좌표)에
## 붙이고, 마우스 왼쪽 클릭/드래그를 InputRouter 조작으로 바꾼다. 키보드 입력과 같은 InputState로 합산된다.
## 키: 짧게 클릭 = OFF↔ON, 0.4초 이상 누름 = START. 레버(리프트·틸트): 위아래 드래그. 나머지는 클릭 토글.

const HOLD_START := 0.4
const DRAG_PIXELS := 80.0
const RAY_LENGTH := 4.0
const TARGET_RADIUS := 0.07

## 조작부 이름 → [리그 노드 후보 이름들, 기본 로컬 좌표(차량 기준)]
const TARGETS := {
	"key": [["Ignition", "KeySwitch", "Key", "IgnitionKey"], Vector3(-0.30, 1.30, -0.40)],
	"direction": [["DirectionLever", "Direction"], Vector3(0.28, 1.38, -0.42)],
	"parking": [["ParkingLever", "ParkingBrake"], Vector3(0.30, 1.05, -0.70)],
	"seat_belt": [["BeltLatch", "SeatBelt", "Belt"], Vector3(-0.32, 1.25, -0.95)],
	"lift": [["LiftLever"], Vector3(-0.30, 1.20, -0.55)],
	"tilt": [["TiltLever"], Vector3(-0.22, 1.20, -0.55)],
	"headlamps": [["HeadlampSwitch", "LightSwitch"], Vector3(0.15, 1.45, -0.38)],
	"beacon": [["BeaconSwitch"], Vector3(0.22, 1.45, -0.38)],
}
const PIVOTS := {"key": "KeyPivot", "direction": "SelectorPivot", "parking": "LeverPivot",
	"lift": "LeverPivot", "tilt": "LeverPivot"}

var vehicle: RigidBody3D
var router: Node
var enabled := false
var _areas := {}  # name -> Area3D
var _active := ""
var _press_time := 0.0
var _press_pos := Vector2.ZERO
var _holding := false


func _ready() -> void:
	vehicle = get_parent() as RigidBody3D
	call_deferred("_build_targets")


func set_cockpit_enabled(value: bool) -> void:
	enabled = value
	if not enabled and _holding:
		if _active == "key":
			router.cockpit_hold_start(false)
		elif _active in ["lift", "tilt"]:
			router.cockpit_levers[_active] = 0.0
		_active = ""
		_holding = false


func _build_targets() -> void:
	if vehicle == null:
		return
	router = vehicle.get_node_or_null("InputRouter")
	var visual := vehicle.get_node_or_null("Visual")
	for key in TARGETS:
		var spec: Array = TARGETS[key]
		var parent: Node3D = vehicle
		var pos: Vector3 = spec[1]
		if visual:
			for cand in spec[0]:
				var n := visual.find_child(cand, true, false) as Node3D
				if n:
					var pivot := n.find_child(PIVOTS[key], true, false) as Node3D if PIVOTS.has(key) else null
					parent = pivot if pivot else n
					pos = Vector3.ZERO
					break
		var a := Area3D.new()
		a.name = "CabTarget_" + key
		a.collision_layer = Contracts.LAYER_CAB
		a.collision_mask = 0
		a.monitoring = false
		a.monitorable = true
		a.input_ray_pickable = false
		a.set_meta("cab_control", key)
		var cs := CollisionShape3D.new()
		var s := SphereShape3D.new()
		s.radius = TARGET_RADIUS
		cs.shape = s
		a.add_child(cs)
		a.position = pos
		parent.add_child(a)
		_areas[key] = a


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and _holding:
		var was_enabled := enabled
		set_cockpit_enabled(false)
		enabled = was_enabled


func _unhandled_input(event: InputEvent) -> void:
	if not enabled or router == null:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			var hit := _pick(event.position)
			if hit != "":
				_active = hit
				_press_time = 0.0
				_press_pos = event.position
				_holding = true
				get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	if not _holding:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_release()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _active in ["lift", "tilt"]:
		var v := clampf(-(event.position.y - _press_pos.y) / DRAG_PIXELS, -1.0, 1.0)
		router.cockpit_levers[_active] = v
		get_viewport().set_input_as_handled()


func _process(dt: float) -> void:
	if _holding and _active == "key":
		_press_time += dt
		router.cockpit_hold_start(_press_time >= HOLD_START)


func _release() -> void:
	match _active:
		"key":
			router.cockpit_hold_start(false)
			if _press_time < HOLD_START:
				router.cockpit_toggle_key()
		"direction":
			# N → F → N → R → N 순환
			var d: int = router.direction
			var last: int = router.get_meta("cockpit_last_dir", -1)
			if d == 0:
				var nd := 1 if last < 0 else -1
				router.cockpit_set_direction(nd)
				router.set_meta("cockpit_last_dir", nd)
			else:
				router.cockpit_set_direction(0)
		"parking":
			router.cockpit_toggle_parking()
		"seat_belt":
			router.cockpit_toggle_belt()
		"headlamps":
			router.cockpit_toggle_headlamps()
		"beacon":
			router.cockpit_toggle_beacon()
		"lift", "tilt":
			router.cockpit_levers[_active] = 0.0
	_active = ""
	_holding = false


## 화면 좌표에서 조작부 이름. 없으면 "".
func _pick(screen: Vector2) -> String:
	var cam := get_viewport().get_camera_3d()
	if cam == null or vehicle == null:
		return ""
	var from := cam.project_ray_origin(screen)
	var to := from + cam.project_ray_normal(screen) * RAY_LENGTH
	var q := PhysicsRayQueryParameters3D.create(from, to, Contracts.LAYER_CAB)
	q.collide_with_areas = true
	q.collide_with_bodies = false
	var hit := vehicle.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return ""
	var c: Object = hit["collider"]
	return str(c.get_meta("cab_control", "")) if c and c.has_meta("cab_control") else ""
