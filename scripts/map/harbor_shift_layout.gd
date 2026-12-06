extends Node3D
## 부두 시프트의 운반 슬롯, 보행 경로, 구역 판정 및 리플레이 카메라를 준비한다.

const Props := preload("res://scripts/map/prop_builder.gd")
const Pallet := preload("res://scripts/map/pallet_builder.gd")
const TRANSFER := Rect2(143, 143, 21, 10)
const WAREHOUSE := Rect2(227, 106, 17, 12)
const TRUCK := Rect2(233, 84, 6, 14)
const PATHS := {
	"p_dock_patrol": [Vector2(33, 53), Vector2(33, 92), Vector2(30, 92), Vector2(30, 53), Vector2(33, 53)],
	"p_dorm_warehouse": [Vector2(221, 78), Vector2(221, 106), Vector2(221, 113)],
	"p_gate_guard": [Vector2(217, 6), Vector2(217, 27), Vector2(218, 39)],
	"p_dorm_toilet": [Vector2(101, 140), Vector2(128, 140), Vector2(137, 140)],
	"p_guard_warehouse": [Vector2(220, 106), Vector2(222, 109), Vector2(228, 109)],
}

var _slots: Array[Marker3D] = []
var _cargo: Node3D


func build(truck: Node3D) -> void:
	var markers := Node3D.new()
	markers.name = "Markers"
	add_child(markers)
	var start := Marker3D.new()
	start.name = "PlayerSpawn"
	start.transform = Props.yaw_xf(Vector3(152, 0.05, 154), 180.0)
	markers.add_child(start)
	var cameras := Node3D.new()
	cameras.name = "ReplayCams"
	markers.add_child(cameras)
	_camera(cameras, "Top", Vector3(140, 230, 225), Vector3(137, 0, 72))
	_camera(cameras, "Dock", Vector3(39, 16, 106), Vector3(12, 2, 71))
	_camera(cameras, "Warehouse", Vector3(217, 14, 110), Vector3(249, 2, 92))
	_camera(cameras, "Gate", Vector3(223, 10, 22), Vector3(202, 1, 5))
	if truck:
		var bed := Marker3D.new()
		bed.name = "TruckBed"
		bed.position = truck.transform * (truck.get_meta("bed_center") as Vector3)
		markers.add_child(bed)
		for slot: Marker3D in truck.get_node("Slots").get_children():
			_slots.append(slot)
	for i in 3:
		_floor_slot(markers, "harbor_transfer_%d" % i, "loading_dock", Vector3(153 + i * 2.35, 0, 147), 180.0)
		_floor_slot(markers, "harbor_warehouse_%d" % i, "warehouse", Vector3(236 + i * 2.45, 0, 115), 180.0)
	var pickup := Marker3D.new()
	pickup.name = "Spawn_guardhouse"
	pickup.position = Vector3(216, 0, 10)
	pickup.set_meta("source", "guardhouse")
	pickup.add_to_group(Contracts.GROUP_NPC_SPAWN)
	markers.add_child(pickup)
	for id: String in PATHS:
		var path := Path3D.new()
		path.name = id
		path.curve = Curve3D.new()
		for p: Vector2 in PATHS[id]:
			path.curve.add_point(Vector3(p.x, 0, p.y))
		path.set_meta("path_id", id)
		path.set_meta("crosses_work_zone", id in ["p_guard_warehouse", "p_dorm_toilet"])
		path.add_to_group(Contracts.GROUP_NPC_PATH)
		add_child(path)
	for zone in mission_zones():
		_add_zone(zone["zone_id"], zone["rect"])
	_mark_storage_bays()
	_cargo = Node3D.new()
	_cargo.name = "MissionCargo"
	add_child(_cargo)


func mission_zones() -> Array[Dictionary]:
	return [
		{"zone_id": "loading_dock", "rect": TRANSFER, "color": Color("#e3b23c")},
		{"zone_id": "warehouse", "rect": WAREHOUSE, "color": Color("#7d8b8f")},
		{"zone_id": "truck_bay", "rect": TRUCK, "color": Color("#a9b4bb")},
	]


func get_slots(zone_id := "", usable_only := true) -> Array[Marker3D]:
	var result: Array[Marker3D] = []
	for slot in _slots:
		if not zone_id.is_empty() and slot.get_meta("zone_id") != zone_id:
			continue
		if not usable_only or slot.get_meta("usable", true):
			result.append(slot)
	return result


func spawn_cargo(layout_id: String, seed_value: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for existing in _cargo.get_children():
		_cargo.remove_child(existing)
		existing.queue_free()
	for slot in _slots:
		if slot.has_meta("occupied_by"):
			slot.remove_meta("occupied_by")
	if layout_id == "empty":
		return result
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([layout_id, seed_value])
	for zone in ["loading_dock", "warehouse"]:
		var slots := get_slots(zone)
		for i in 2:
			var slot := slots[i]
			var id := "hc%02d" % (result.size() + 1)
			var kind: String = Pallet.LOADED_TYPES[rng.randi_range(0, Pallet.LOADED_TYPES.size() - 1)]
			var body := Pallet.build(kind, id)
			body.transform = _cargo.global_transform.affine_inverse() * slot.global_transform
			body.position.y += 0.005
			slot.set_meta("occupied_by", id)
			_cargo.add_child(body)
			result.append({"cargo_id": id, "slot_id": slot.get_meta("slot_id"), "cargo_type": kind, "mass_kg": body.mass})
	return result


func _floor_slot(parent: Node3D, id: String, zone_id: String, at: Vector3, yaw: float) -> void:
	var slot := Marker3D.new()
	slot.name = id
	slot.transform = Props.yaw_xf(at, yaw)
	slot.set_meta("slot_id", id)
	slot.set_meta("zone_id", zone_id)
	slot.set_meta("kind", "floor")
	slot.set_meta("level", 0)
	slot.set_meta("usable", true)
	slot.add_to_group(Contracts.GROUP_PALLET_SLOT)
	parent.add_child(slot)
	_slots.append(slot)


func _add_zone(id: String, rect: Rect2) -> void:
	var area := Area3D.new()
	area.name = "Zone_" + id
	area.collision_layer = Contracts.LAYER_TRIGGER
	area.collision_mask = Contracts.LAYER_FORKLIFT | Contracts.LAYER_NPC
	area.monitorable = false
	area.position = Vector3(rect.get_center().x, 2.0, rect.get_center().y)
	area.set_meta("zone_id", id)
	area.add_to_group(Contracts.GROUP_ZONE)
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(rect.size.x, 6.0, rect.size.y)
	collider.shape = shape
	area.add_child(collider)
	area.body_entered.connect(_zone_event.bind(&"zone_entered", id))
	area.body_exited.connect(_zone_event.bind(&"zone_exited", id))
	add_child(area)


func _mark_storage_bays() -> void:
	var marks := Props.kit()
	var paint := Props.color("lane_yellow")
	for slot in _slots:
		if slot.get_meta("kind") != "floor":
			continue
		var at := slot.position
		at.y = 0.043
		var a := at + Vector3(-0.89, 0, -0.94)
		var b := at + Vector3(0.89, 0, -0.94)
		var c := at + Vector3(0.89, 0, 0.94)
		var d := at + Vector3(-0.89, 0, 0.94)
		marks.strip(a, b, 0.10, paint)
		marks.strip(b, c, 0.10, paint)
		marks.strip(c, d, 0.10, paint)
		marks.strip(d, a, 0.10, paint)
	marks.to_instance(self, "CargoBayMarkings", false)


func _zone_event(body: Node3D, event: StringName, id: String) -> void:
	var who := "forklift" if body.is_in_group(Contracts.GROUP_FORKLIFT) else str(body.get_meta("npc_id", ""))
	if not who.is_empty():
		EventBus.emit_event(event, {"zone_id": id, "who": who})


func _camera(parent: Node3D, label: String, at: Vector3, target: Vector3) -> void:
	var marker := Marker3D.new()
	marker.name = label
	marker.transform = Transform3D(Basis.looking_at(target - at), at)
	parent.add_child(marker)
