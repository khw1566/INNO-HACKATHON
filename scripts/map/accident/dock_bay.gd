@tool
extends Node3D
## A7 E02 · 화물 트럭 적재함 이탈.
## 이동식 도크 경사로 + 도크 연결판(립) + 카고 트럭 적재함. 지게차가 경사로를 올라 연결판을 건너 적재함에 진입한다.
## 로컬 좌표: 원점 = 트럭 적재함 뒤끝 아래 지면 중앙, +X = 트럭 → 경사로 방향(경사로 아래가 +X), Z = 폭.
##
## 사고 경로 두 가지(설정은 configure):
##  - 연결판 미고정(plate_secured=false): 지게차가 slip_speed_kmh 이상으로 연결판에 오르면 립이 밀려 빠지고
##    연결판이 틈으로 떨어진다. 그보다 느리면 판이 조금 밀리기만 한다(절차 위반만 발생).
##  - 트럭 조기 출발(truck_chocked=false): depart 트리거 뒤 트럭이 앞으로 움직인다. 립이 적재함에서 빠지면 연결판이 떨어지고,
##    적재함 위 지게차는 뒤끝 너머로 바퀴가 빠진다.
## 사고 확정 = 지게차가 경사로·적재함 높이에 있는 동안 바퀴 허브 아래 지지면이 사라진 첫 틱(support_lost).
## 신호등이 빨강(미고정·고임목 없음)일 때 연결판에 오르면 절차 위반(zone_entered e02_dock_plate)이다.
## 이벤트 형식은 scripts/map/accident/README.md 참고.

const PropBuilder := preload("res://scripts/map/prop_builder.gd")

enum Plate { SECURED, LOOSE, FALLING, FALLEN }

const BED_HEIGHT := 1.25
const BED_LENGTH := 10.0
const BED_WIDTH := 2.5
const CAB_LENGTH := 2.4
const TRUCK_GAP := 0.3  # 캡과 적재함 사이
const DECK := 1.28  # 경사로 상판·연결판 윗면 높이
const GAP := 0.9  # 적재함 뒤끝 ~ 경사로 끝 틈
const PLATE_OVERLAP := 0.15  # 립이 적재함에 걸치는 길이
const PLATE_WIDTH := 2.2
const TOP_FLAT := 1.0  # 경사로 위 평탄부
const RAMP_LENGTH := 13.0
const RAMP_EASE := 1.5
const RAMP_SEGMENTS := 26
const RAMP_WIDTH := 2.6
const APPROACH_LENGTH := 6.0
const DEPART_MAX := 3.0  # 트럭이 움직이는 최대 거리(m)
const DEPART_ACCEL := 0.8
const DEPART_SPEED := 1.6
const FALL_TIME := 0.35
const SUPPORT_DROP := 0.75  # 허브 아래 지지면까지 이 이상이면 지지 상실
const ELEVATED_Y := 0.55  # 차량 원점이 이 높이 위면 도크 구조물 위로 본다

@export var target_id := "e02_dock_bay"
@export var truck_id := "e02_cargo_truck"
@export var events_enabled := true

## 시나리오 설정(configure로 바꾼다). 기본값은 안전 상태(신호 초록).
var plate_secured := true
var truck_chocked := true
var slip_speed_kmh := 2.5
var secure_after_s := -1.0  # 0 이상이면 위험 시작 후 이 시간 뒤 작업자가 고정·고임목 설치
var depart_trigger := "plate_entry"  # plate_entry | bed_entry | approach
var depart_delay_s := 2.0

var plate_state := Plate.SECURED
var plate_angle := 0.0
var truck_offset := 0.0
var truck_speed := 0.0
var departing := false
var accident := {}  # 사고 확정 이벤트 페이로드
var violation := {}  # 절차 위반 이벤트 페이로드
var hazard_active := false
var hazard_outcome := ""
var plate_fail_cause := ""

var _tick := 0
var _hazard_start_tick := -1
var _depart_at := -1
var _plate_entered := false
var _bed_entered := false
var _outside_ticks := 0
var _unsupported_ticks := 0
var _shifted := false
var _plate_pivot: Node3D
var _plate_body: AnimatableBody3D
var _truck: Node3D
var _truck_bodies: Array[AnimatableBody3D] = []
var _lamp_mat: StandardMaterial3D
var _signal_label: Label3D


func _ready() -> void:
	set_meta("entity_id", target_id)
	set_meta("event_id", "E02")
	add_to_group("accident_site")
	_build()
	_update_signal()
	var eb := get_node_or_null("/root/EventBus")
	if eb and not Engine.is_editor_hint():
		eb.shift_ended.connect(func(_e: Dictionary) -> void:
			if hazard_active:
				_resolve("ignored" if not violation.is_empty() else "avoided"))


## 시나리오 설정. 키: plate_secured, truck_chocked, slip_speed_kmh, secure_after_s, depart_trigger, depart_delay_s.
func configure(cfg: Dictionary) -> void:
	reset_state()
	plate_secured = bool(cfg.get("plate_secured", true))
	truck_chocked = bool(cfg.get("truck_chocked", true))
	slip_speed_kmh = float(cfg.get("slip_speed_kmh", slip_speed_kmh))
	secure_after_s = float(cfg.get("secure_after_s", -1.0))
	depart_trigger = str(cfg.get("depart_trigger", depart_trigger))
	depart_delay_s = float(cfg.get("depart_delay_s", depart_delay_s))
	plate_state = Plate.SECURED if plate_secured else Plate.LOOSE
	_update_signal()


func signal_green() -> bool:
	return plate_secured and truck_chocked and not departing and plate_state == Plate.SECURED


static func ramp_foot_x() -> float:
	return GAP + TOP_FLAT + RAMP_LENGTH


## 경사로 상면 높이(로컬 x). 경사로 밖이면 -1.
static func ramp_height(x: float) -> float:
	var top_end := GAP + TOP_FLAT
	if x < GAP or x > top_end + RAMP_LENGTH:
		return -1.0
	if x <= top_end:
		return DECK
	var u := top_end + RAMP_LENGTH - x  # 경사로 아래끝에서 거리
	var m := DECK / (RAMP_LENGTH - RAMP_EASE)
	if u < RAMP_EASE:
		return m * u * u / (2.0 * RAMP_EASE)
	if u <= RAMP_LENGTH - RAMP_EASE:
		return m * RAMP_EASE * 0.5 + m * (u - RAMP_EASE)
	var w := RAMP_LENGTH - u
	return DECK - m * w * w / (2.0 * RAMP_EASE)


# ─────────────────────────── 생성 ───────────────────────────

func _build() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_build_ramp()
	_build_plate()
	_build_truck()
	_build_signal()
	_sync_bodies()
	var markers := {"ApproachPoint": Vector3(ramp_foot_x() + 3.0, 0, 0), "PlateCenter": Vector3(GAP * 0.5, DECK, 0),
		"BedPoint": Vector3(-BED_LENGTH * 0.5, BED_HEIGHT, 0)}
	for k: String in markers:
		var m := Marker3D.new()
		m.name = k
		m.position = markers[k]
		add_child(m)


func _build_ramp() -> void:
	var kit := PropBuilder.kit()
	var faces := PackedVector3Array()
	var hw := RAMP_WIDTH * 0.5
	var steel := PropBuilder.color("steel_grey")
	var side := PropBuilder.color("dark")
	var xs: Array[float] = [GAP, GAP + TOP_FLAT]
	for i in range(1, RAMP_SEGMENTS + 1):
		xs.append(GAP + TOP_FLAT + RAMP_LENGTH * float(i) / RAMP_SEGMENTS)
	for i in range(xs.size() - 1):
		var xa: float = xs[i]
		var xb: float = xs[i + 1]
		var ya := ramp_height(xa)
		var yb := maxf(ramp_height(xb), 0.0)
		var a := Vector3(xa, ya, -hw)
		var b := Vector3(xb, yb, -hw)
		var c := Vector3(xb, yb, hw)
		var d := Vector3(xa, ya, hw)
		kit.quad_up(a, b, c, d, steel)
		faces.append_array([a, b, c, a, c, d])
		# 옆면(지면까지)
		for z in [-hw, hw]:
			var p0 := Vector3(xa, ya, z)
			var p1 := Vector3(xb, yb, z)
			var g0 := Vector3(xa, 0, z)
			var g1 := Vector3(xb, 0, z)
			kit._quad(g0, g1, p1, p0, Vector3(0, 0, signf(z)), side)
			faces.append_array([g0, g1, p1, g0, p1, p0])
		# 연석(바퀴가 옆으로 빠지지 않게, 시각 + 충돌)
		for z in [-hw + 0.06, hw - 0.06]:
			var basis := Basis(Vector3.BACK, atan2(yb - ya, xb - xa))
			var center := Vector3((xa + xb) * 0.5, (ya + yb) * 0.5 + 0.06, z)
			kit.box(Vector3.ZERO, Vector3(Vector2(xb - xa, yb - ya).length() + 0.01, 0.12, 0.12),
				PropBuilder.color("lane_yellow"), Transform3D(basis, center))
	# 경사로 끝 면(틈 쪽 수직면)
	var e0 := Vector3(GAP, 0, -hw)
	var e1 := Vector3(GAP, 0, hw)
	var e2 := Vector3(GAP, DECK, hw)
	var e3 := Vector3(GAP, DECK, -hw)
	kit._quad(e0, e1, e2, e3, Vector3.LEFT, side)
	faces.append_array([e0, e1, e2, e0, e2, e3])
	kit.to_instance(self, "RampMesh")
	var body := StaticBody3D.new()
	body.name = "Ramp"
	body.collision_layer = Contracts.LAYER_WORLD | Contracts.LAYER_DRIVE
	body.collision_mask = 0
	body.set_meta("kind", "ground")
	body.set_meta("entity_id", target_id + "_ramp")
	var cs := CollisionShape3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	cs.shape = shape
	body.add_child(cs)
	# 연석 충돌(경사 구간을 몇 토막으로)
	for z in [-hw + 0.06, hw - 0.06]:
		for i in range(xs.size() - 1):
			var xa2: float = xs[i]
			var xb2: float = xs[i + 1]
			var ya2 := ramp_height(xa2)
			var yb2 := maxf(ramp_height(xb2), 0.0)
			var curb := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(Vector2(xb2 - xa2, yb2 - ya2).length() + 0.01, 0.12, 0.12)
			curb.shape = box
			curb.transform = Transform3D(Basis(Vector3.BACK, atan2(yb2 - ya2, xb2 - xa2)),
				Vector3((xa2 + xb2) * 0.5, (ya2 + yb2) * 0.5 + 0.06, z))
			body.add_child(curb)
	add_child(body)


func _build_plate() -> void:
	_plate_pivot = Node3D.new()
	_plate_pivot.name = "PlatePivot"
	_plate_pivot.position = Vector3(GAP, DECK, 0)
	add_child(_plate_pivot)
	_plate_body = AnimatableBody3D.new()
	_plate_body.name = "DockPlate"
	_plate_body.sync_to_physics = true
	_plate_body.top_level = true  # AnimatableBody는 자기 변환이 바뀔 때만 물리에 반영되므로 직접 옮긴다
	_plate_body.collision_layer = Contracts.LAYER_WORLD | Contracts.LAYER_DRIVE
	_plate_body.collision_mask = 0
	_plate_body.set_meta("kind", "ground")
	_plate_body.set_meta("entity_id", target_id + "_plate")
	var length := GAP + PLATE_OVERLAP
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(length, 0.03, PLATE_WIDTH)
	cs.shape = box
	cs.position = Vector3(-length * 0.5, -0.015, 0)
	_plate_body.add_child(cs)
	var kit := PropBuilder.kit()
	kit.box(Vector3(-length * 0.5, -0.015, 0), box.size, PropBuilder.color("steel_grey"))
	for z in [-PLATE_WIDTH * 0.5 + 0.08, PLATE_WIDTH * 0.5 - 0.08]:
		kit.box(Vector3(-length * 0.5, 0.002, z), Vector3(length, 0.006, 0.12), PropBuilder.color("lane_yellow"))
	kit.to_instance(_plate_body, "PlateMesh")
	_plate_pivot.add_child(_plate_body)


func _build_truck() -> void:
	_truck = Node3D.new()
	_truck.name = "Truck"
	add_child(_truck)
	var bed_x0 := -BED_LENGTH
	var cab_x1 := bed_x0 - TRUCK_GAP
	var cab_x0 := cab_x1 - CAB_LENGTH
	var deck := AnimatableBody3D.new()
	deck.name = "TruckDeck"
	deck.sync_to_physics = true
	deck.top_level = true
	deck.collision_layer = Contracts.LAYER_WORLD | Contracts.LAYER_DRIVE  # 바퀴 접지면, 충돌 이벤트 없음
	deck.collision_mask = 0
	deck.set_meta("kind", "ground")
	deck.set_meta("entity_id", truck_id + "_bed")
	var deck_boxes := [
		[Vector3(-BED_LENGTH * 0.5, BED_HEIGHT - 0.12, 0), Vector3(BED_LENGTH, 0.24, BED_WIDTH)],
		[Vector3(bed_x0 * 0.5 - 0.5, 0.75, 0), Vector3(BED_LENGTH + 1.0, 0.5, 1.2)],
	]
	var axles := [cab_x0 + 1.2, -3.6, -2.3]
	for ax in axles:
		deck_boxes.append([Vector3(ax, 0.5, 0), Vector3(1.0, 1.0, 2.3)])
	_add_boxes(deck, deck_boxes)
	_truck.add_child(deck)
	var cab := AnimatableBody3D.new()
	cab.name = "TruckCab"
	cab.sync_to_physics = true
	cab.top_level = true
	cab.collision_layer = Contracts.LAYER_BUILDING
	cab.collision_mask = 0
	cab.set_meta("entity_id", truck_id)
	_add_boxes(cab, [
		[Vector3((cab_x0 + cab_x1) * 0.5, 1.95, 0), Vector3(CAB_LENGTH, 2.1, 2.4)],
		[Vector3(bed_x0 + 0.06, BED_HEIGHT + 0.6, 0), Vector3(0.12, 1.2, BED_WIDTH)],  # 앞 격벽
	])
	_truck.add_child(cab)
	_truck_bodies = [deck, cab]
	var kit := PropBuilder.kit()
	kit.box_mm(Vector3(cab_x0, 0.9, -1.2), Vector3(cab_x1, 3.0, 1.2), PropBuilder.color("truck_cab"))
	kit.box_mm(Vector3(cab_x0 - 0.02, 1.9, -1.0), Vector3(cab_x0 + 0.05, 2.7, 1.0), PropBuilder.color("glass"))
	kit.box_mm(Vector3(bed_x0, BED_HEIGHT - 0.24, -BED_WIDTH * 0.5), Vector3(0.0, BED_HEIGHT, BED_WIDTH * 0.5), PropBuilder.color("wood"))
	kit.box_mm(Vector3(bed_x0, 0.5, -0.6), Vector3(0.5, BED_HEIGHT - 0.24, 0.6), PropBuilder.color("dark"))
	kit.box_mm(Vector3(bed_x0, BED_HEIGHT, -BED_WIDTH * 0.5), Vector3(bed_x0 + 0.12, BED_HEIGHT + 1.2, BED_WIDTH * 0.5), PropBuilder.color("steel_blue"))
	kit.box_mm(Vector3(-0.08, BED_HEIGHT - 0.3, -BED_WIDTH * 0.5), Vector3(0.0, BED_HEIGHT, BED_WIDTH * 0.5), PropBuilder.color("lane_yellow"))
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(90.0))
	for ax in axles:
		for zs in [-1.0, 1.0]:
			kit.cylinder(Vector3.ZERO, 0.5, 0.35, PropBuilder.color("rubber"), 12,
				Transform3D(tilt, Vector3(ax, 0.5, zs * (1.15 if zs > 0 else 0.8))))
	kit.to_instance(_truck, "TruckMesh")
	var chock := PropBuilder.kit()
	for zs in [-1.0, 1.0]:
		chock.box(Vector3(-2.3 + 0.75, 0.15, zs * 1.0), Vector3(0.3, 0.3, 0.3), PropBuilder.color("lane_yellow"))
	var chocks := chock.to_instance(self, "WheelChocks")
	chocks.visible = truck_chocked


func _add_boxes(body: CollisionObject3D, boxes: Array) -> void:
	for i in boxes.size():
		var cs := CollisionShape3D.new()
		cs.name = "Box%d" % i
		var box := BoxShape3D.new()
		box.size = boxes[i][1]
		cs.shape = box
		cs.position = boxes[i][0]
		body.add_child(cs)


func _build_signal() -> void:
	var root := Node3D.new()
	root.name = "DockSignal"
	root.position = Vector3(ramp_foot_x() + 0.6, 0, -RAMP_WIDTH * 0.5 - 0.6)
	add_child(root)
	var kit := PropBuilder.kit()
	kit.box(Vector3(0, 1.1, 0), Vector3(0.1, 2.2, 0.1), PropBuilder.color("dark"))
	kit.box(Vector3(0, 2.35, 0), Vector3(0.36, 0.36, 0.2), PropBuilder.color("dark"))
	kit.to_instance(root, "Post")
	var lamp := MeshInstance3D.new()
	lamp.name = "Lamp"
	var sphere := SphereMesh.new()
	sphere.radius = 0.13
	sphere.height = 0.26
	lamp.mesh = sphere
	_lamp_mat = StandardMaterial3D.new()
	_lamp_mat.emission_enabled = true
	_lamp_mat.emission_energy_multiplier = 2.0
	lamp.material_override = _lamp_mat
	lamp.position = Vector3(0.12, 2.35, 0)
	root.add_child(lamp)
	_signal_label = Label3D.new()
	_signal_label.name = "Text"
	_signal_label.font_size = 56
	_signal_label.pixel_size = 0.004
	_signal_label.outline_size = 10
	_signal_label.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	_signal_label.position = Vector3(0, 2.8, 0)
	root.add_child(_signal_label)


func _update_signal() -> void:
	if _lamp_mat == null:
		return
	var green := signal_green()
	var col := Color("#3cc35a") if green else Color("#e0392f")
	_lamp_mat.albedo_color = col
	_lamp_mat.emission = col
	var text := "진입 가능"
	if departing:
		text = "정지 · 트럭 출발 중"
	elif plate_state in [Plate.FALLING, Plate.FALLEN]:
		text = "정지 · 연결판 이탈"
	elif not plate_secured:
		text = "정지 · 연결판 미고정"
	elif not truck_chocked:
		text = "정지 · 고임목 미설치"
	_signal_label.text = text
	_signal_label.modulate = col
	var chocks := get_node_or_null("WheelChocks") as Node3D
	if chocks:
		chocks.visible = truck_chocked and truck_offset < 0.01


# ─────────────────────────── 시뮬레이션 ───────────────────────────

func _physics_process(dt: float) -> void:
	if Engine.is_editor_hint():
		return
	_tick += 1
	var v := _find_vehicle()
	if v:
		_track_vehicle(v)
	_update_truck(dt)
	_update_plate(dt)
	_sync_bodies()
	if v and accident.is_empty():
		_check_support(v)
	_update_signal()


func _find_vehicle() -> RigidBody3D:
	for n: Node in get_tree().get_nodes_in_group(Contracts.GROUP_FORKLIFT):
		if n is RigidBody3D and n.is_inside_tree():
			return n
	return null


func _local(p: Vector3) -> Vector3:
	return global_transform.affine_inverse() * p


func _in_region(local: Vector3) -> bool:
	return local.x > -BED_LENGTH - 0.5 and local.x < ramp_foot_x() + APPROACH_LENGTH and absf(local.z) < 3.2


func _wheels_on_plate(v: RigidBody3D) -> bool:
	var wheels: Object = v.get("wheels")
	if wheels == null:
		return false
	var contacts: Dictionary = wheels.get("contacts")
	for n in contacts:
		var c: Dictionary = contacts[n]
		if not c.get("grounded", false):
			continue
		var p := _local(c["point"])
		if p.x > -PLATE_OVERLAP and p.x < GAP + 0.02 and absf(p.z) < PLATE_WIDTH * 0.5 + 0.1 and p.y > 1.0:
			return true
	return false


func _track_vehicle(v: RigidBody3D) -> void:
	var local := _local(v.global_position)
	var inside := _in_region(local)
	if inside:
		_outside_ticks = 0
		if not hazard_active and hazard_outcome.is_empty() and not signal_green():
			_start_hazard(v)
	elif hazard_active:
		_outside_ticks += 1
		if _outside_ticks > 30:
			_resolve("ignored" if not violation.is_empty() else "avoided")
	var on_plate := _wheels_on_plate(v)
	var speed := absf(_speed_kmh(v))
	if on_plate and not _plate_entered:
		_plate_entered = true
		if not signal_green() and violation.is_empty():
			violation = _payload(v, "procedure_violation", _red_cause())
			violation["zone_id"] = "e02_dock_plate"
			violation["who"] = "forklift"
			violation["signal_state"] = "red"
			_emit(&"zone_entered", violation)
		if not truck_chocked and depart_trigger == "plate_entry" and _depart_at < 0:
			_depart_at = _tick + int(round(depart_delay_s * Contracts.PHYSICS_HZ))
	if on_plate and plate_state == Plate.LOOSE:
		if speed >= slip_speed_kmh:
			plate_fail_cause = "plate_unsecured"
			_drop_plate()
		elif not _shifted:
			_shifted = true
			_plate_pivot.position.x = GAP + 0.02  # 판이 조금 밀림(립 걸침 0.13 m 남음)
	if local.x < -0.6 and local.y > ELEVATED_Y and not _bed_entered:
		_bed_entered = true
		if not truck_chocked and depart_trigger == "bed_entry" and _depart_at < 0:
			_depart_at = _tick + int(round(depart_delay_s * Contracts.PHYSICS_HZ))
	if hazard_active and secure_after_s >= 0.0 and _tick - _hazard_start_tick >= int(secure_after_s * Contracts.PHYSICS_HZ):
		if not departing and plate_state in [Plate.SECURED, Plate.LOOSE]:
			plate_secured = true
			truck_chocked = true
			plate_state = Plate.SECURED
			_depart_at = -1


func _start_hazard(v: RigidBody3D) -> void:
	hazard_active = true
	_hazard_start_tick = _tick
	if not truck_chocked and depart_trigger == "approach" and _depart_at < 0:
		_depart_at = _tick + int(round(depart_delay_s * Contracts.PHYSICS_HZ))
	var p := global_transform * Vector3(GAP * 0.5, DECK, 0)
	_emit(&"hazard_started", {"id": target_id, "type": "dock_transfer", "event_id": "E02", "target_id": truck_id,
		"pos": [snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001)],
		"cause": _red_cause(),
		"meta": {"plate_secured": plate_secured, "truck_chocked": truck_chocked, "depart_trigger": depart_trigger,
			"secure_after_s": secure_after_s, "slip_speed_kmh": slip_speed_kmh}})


func _resolve(outcome: String) -> void:
	if not hazard_active:
		return
	hazard_active = false
	hazard_outcome = outcome
	_emit(&"hazard_resolved", {"id": target_id, "type": "dock_transfer", "event_id": "E02", "outcome": outcome,
		"target_id": truck_id, "response_time": float(_tick - _hazard_start_tick) / Contracts.PHYSICS_HZ,
		"cause": accident.get("cause", violation.get("cause", ""))})


func _red_cause() -> String:
	if departing or truck_offset > 0.01:
		return "truck_early_departure"
	if not plate_secured or plate_state != Plate.SECURED:
		return "plate_unsecured"
	if not truck_chocked:
		return "truck_unchocked"
	return ""


func _update_truck(dt: float) -> void:
	if _depart_at >= 0 and _tick >= _depart_at and not departing and truck_offset < DEPART_MAX:
		departing = true
	if departing:
		truck_speed = minf(truck_speed + DEPART_ACCEL * dt, DEPART_SPEED)
		truck_offset = minf(truck_offset + truck_speed * dt, DEPART_MAX)
		if truck_offset >= DEPART_MAX:
			departing = false
			truck_speed = 0.0
	_truck.position.x = -truck_offset
	if truck_offset > PLATE_OVERLAP - 0.02 - (_plate_pivot.position.x - GAP) and plate_state in [Plate.SECURED, Plate.LOOSE]:
		plate_fail_cause = "truck_early_departure"
		_drop_plate()


## 움직이는 충돌체(연결판·트럭)를 부모 노드 자세에 맞춘다.
func _sync_bodies() -> void:
	if not is_inside_tree():
		return
	if _plate_body and _plate_pivot:
		_plate_body.global_transform = _plate_pivot.global_transform
	for b in _truck_bodies:
		b.global_transform = _truck.global_transform


func _drop_plate() -> void:
	if plate_state in [Plate.FALLING, Plate.FALLEN]:
		return
	plate_state = Plate.FALLING


func _update_plate(dt: float) -> void:
	if plate_state == Plate.FALLING:
		plate_angle = minf(plate_angle + dt / FALL_TIME * deg_to_rad(90.0), deg_to_rad(88.0))
		if plate_angle >= deg_to_rad(88.0):
			plate_state = Plate.FALLEN
	_plate_pivot.rotation.z = plate_angle


## 사고 확정: 도크 구조물 높이에 있는 지게차의 바퀴 허브 아래 지지면이 사라진 첫 틱.
func _check_support(v: RigidBody3D) -> void:
	var local := _local(v.global_position)
	if not _in_region(local) or local.x > GAP + TOP_FLAT + RAMP_LENGTH * 0.6:
		_unsupported_ticks = 0
		return
	var wheels: Node3D = v.get("wheels") as Node3D
	if wheels == null:
		return
	var space := get_world_3d().direct_space_state
	var ex: Array[RID] = [v.get_rid()]
	var fb: CollisionObject3D = v.get("fork_body") as CollisionObject3D
	if fb:
		ex.append(fb.get_rid())
	var lost := ""
	var down := -v.global_transform.basis.y.normalized()
	for n: String in ["FL", "FR", "RL", "RR"]:
		if not wheels.has_node(n):
			continue
		var hub: Vector3 = (wheels.get_node(n) as Node3D).global_position
		var hub_local := _local(hub)
		if hub_local.y < ELEVATED_Y + 0.2:
			continue  # 지면 근처 바퀴는 검사하지 않는다(경사로 아래쪽)
		var q := PhysicsRayQueryParameters3D.create(hub, hub + down * 2.0, Contracts.LAYER_WORLD | Contracts.LAYER_DRIVE, ex)
		var hit := space.intersect_ray(q)
		var d := 2.0 if hit.is_empty() else hub.distance_to(hit["position"])
		if d > SUPPORT_DROP:
			lost = n
			break
	if lost.is_empty():
		_unsupported_ticks = 0
		return
	_unsupported_ticks += 1
	if _unsupported_ticks < 2:
		return
	var cause := plate_fail_cause
	if cause.is_empty():
		cause = "truck_early_departure" if truck_offset > 0.01 else "edge_drive_off"
	accident = _payload(v, "support_lost", cause)
	accident["kind"] = "truck_bed_fall"
	accident["other_id"] = truck_id
	accident["wheel"] = lost
	accident["location"] = _location(local)
	_emit(&"collision", accident)
	_resolve("collided")


func _location(local: Vector3) -> String:
	if local.x < -PLATE_OVERLAP:
		return "truck_bed"
	if local.x < GAP:
		return "dock_plate"
	return "ramp"


func _speed_kmh(v: RigidBody3D) -> float:
	var st: Object = v.call("get_state") if v.has_method("get_state") else null
	return float(st.get("speed_kmh")) if st else v.linear_velocity.length() * 3.6


func _payload(v: RigidBody3D, result: String, cause: String) -> Dictionary:
	var p := v.global_position
	return {
		"event_id": "E02",
		"target_id": truck_id,
		"site_id": target_id,
		"vehicle_id": str(v.get_meta("entity_id", v.name)),
		"cause": cause,
		"result": result,
		"speed_kmh": snappedf(_speed_kmh(v), 0.01),
		"plate_state": ["secured", "loose", "falling", "fallen"][plate_state],
		"truck_offset_m": snappedf(truck_offset, 0.001),
		"pos": [snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001)],
	}


func _emit(sig: StringName, payload: Dictionary) -> void:
	if not events_enabled:
		return
	var eb := get_node_or_null("/root/EventBus")
	if eb:
		eb.emit_event(sig, payload)


# ─────────────────────────── 초기화·리플레이 ───────────────────────────

func reset_state() -> void:
	plate_state = Plate.SECURED if plate_secured else Plate.LOOSE
	plate_angle = 0.0
	truck_offset = 0.0
	truck_speed = 0.0
	departing = false
	accident = {}
	violation = {}
	hazard_active = false
	hazard_outcome = ""
	plate_fail_cause = ""
	_hazard_start_tick = -1
	_depart_at = -1
	_plate_entered = false
	_bed_entered = false
	_outside_ticks = 0
	_unsupported_ticks = 0
	_shifted = false
	if _plate_pivot:
		_plate_pivot.position = Vector3(GAP, DECK, 0)
		_plate_pivot.rotation = Vector3.ZERO
	if _truck:
		_truck.position = Vector3.ZERO
	_sync_bodies()
	_update_signal()


func get_snapshot() -> Dictionary:
	return {"id": target_id, "plate": int(plate_state), "plate_angle": snappedf(plate_angle, 0.0001),
		"plate_shift": snappedf(_plate_pivot.position.x - GAP, 0.001), "truck_offset": snappedf(truck_offset, 0.001),
		"secured": plate_secured, "chocked": truck_chocked, "departing": departing}


## 리플레이 재생용 상태 적용(이벤트는 내지 않는다).
func apply_snapshot(d: Dictionary) -> void:
	plate_state = int(d.get("plate", plate_state)) as Plate
	plate_angle = float(d.get("plate_angle", plate_angle))
	truck_offset = float(d.get("truck_offset", truck_offset))
	plate_secured = bool(d.get("secured", plate_secured))
	truck_chocked = bool(d.get("chocked", truck_chocked))
	departing = bool(d.get("departing", departing))
	_plate_pivot.position.x = GAP + float(d.get("plate_shift", 0.0))
	_plate_pivot.rotation.z = plate_angle
	_truck.position.x = -truck_offset
	_sync_bodies()
	_update_signal()
