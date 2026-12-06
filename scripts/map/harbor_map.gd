extends Node3D
## 평면도 기준 북서 모서리 (0, 0), X 동쪽, Z 남쪽, 1 unit = 1 m.

const Modules := preload("res://scripts/map/harbor_modules.gd")
const Landmarks := preload("res://scripts/map/harbor_landmarks.gd")
const Props := preload("res://scripts/map/prop_builder.gd")
const Warehouse := preload("res://scripts/map/warehouse_builder.gd")
const Truck := preload("res://scripts/map/truck_builder.gd")
const Pallet := preload("res://scripts/map/pallet_builder.gd")
const Traffic := preload("res://scripts/map/harbor_traffic.gd")
const ShiftLayout := preload("res://scripts/map/harbor_shift_layout.gd")
const Kit := preload("res://scripts/ui/ui_kit.gd")

const SIZE := Vector2(280, 160)
const SPAWN := Vector3(151, 0.05, 144)
const ROAD := Color("#686e71")
const WHITE := Color("#eee9dd")
const YELLOW := Color("#e8b548")
const GREEN := Color("#568468")
const TRUCK_LOOP := [
	Vector2(48, 29), Vector2(48, 124), Vector2(205, 124), Vector2(205, 29),
]
const ZONES := [
	["01", "안벽 하역장", Rect2(0, 12, 38, 105), Vector2(30, 101)],
	["02", "컨테이너 야드", Rect2(60, 38, 132, 72), Vector2(108, 108)],
	["03", "창고 상하차장", Rect2(219, 36, 61, 85), Vector2(227, 109)],
	["04", "정문 검문소", Rect2(183, -23, 53, 49), Vector2(215, 19)],
	["05", "골재 작업장", Rect2(7, 135, 86, 24), Vector2(22, 137)],
	["06", "중앙 교차로", Rect2(103, 112, 59, 35), Vector2(146, 135)],
]

var traffic: Node3D
var replay_mode := false
var _mission_truck: Node3D
var _shift_layout: Node3D


func _ready() -> void:
	_ground()
	_quayside()
	_container_yard()
	_warehouse_apron()
	_checkpoint()
	_aggregate_yard()
	_service_yard()
	for zone in ZONES:
		_zone_sign(zone[0], zone[1], zone[3])
	_shift_layout = ShiftLayout.new()
	_shift_layout.name = "ShiftLayout"
	add_child(_shift_layout)
	_shift_layout.build(_mission_truck)
	_build_night_lighting()
	traffic = Traffic.new()
	traffic.name = "Traffic"
	add_child(traffic)
	traffic.populate(TRUCK_LOOP)
	traffic.set_physics_process(not replay_mode)


func zone_at(point: Vector3) -> String:
	for zone in ZONES:
		if zone[2].has_point(Vector2(point.x, point.z)):
			return "%s  %s" % [zone[0], zone[1]]
	return "부두 순환로"


func replay_map_id() -> String:
	return Contracts.HARBOR_MAP_ID


func minimap_title() -> String:
	return "부두 안내도"


func get_slots(zone_id := "", usable_only := true) -> Array[Marker3D]:
	return _shift_layout.get_slots(zone_id, usable_only)


func spawn_cargo(layout_id: String, seed_value: int) -> Array[Dictionary]:
	return _shift_layout.spawn_cargo(layout_id, seed_value)


func get_minimap_zones() -> Array[Dictionary]:
	var zones: Array[Dictionary] = [
		{"zone_id": "yard", "rect": Rect2(Vector2.ZERO, SIZE), "color": Color("#c9c3b4")},
		{"zone_id": "water", "rect": Rect2(-19, 0, 19, SIZE.y), "color": Color("#557998")},
	]
	for zone in ZONES:
		zones.append({"zone_id": "harbor_" + zone[0], "rect": zone[2], "color": Color("#8e9d9f")})
	zones.append_array(_shift_layout.mission_zones())
	return zones


func _ground() -> void:
	Modules.quay(self, Vector3(140, 0, 80), SIZE)
	Modules.water(self, Vector3(-117, -0.9, 86), Vector2(234, 430))
	var terrain := Props.kit()
	terrain.box(Vector3(140, -0.62, -47), Vector3(280, 1.2, 94), Color("#9ca385"))
	terrain.box(Vector3(314, -0.62, 44), Vector3(68, 1.2, 276), Color("#9ca385"))
	terrain.box(Vector3(140, -0.62, 180), Vector3(280, 1.2, 40), Color("#9ca385"))
	terrain.to_instance(self, "OuterTerrain", false)
	var rural := Props.kit()
	for i in 13:
		var x := 12.0 + float(i) * 24.0
		var height := 6.5 + sin(float(i) * 1.36) * 2.5
		rural.box(Vector3(x, height * 0.5, -55.0 - sin(float(i)) * 7.0), Vector3(11.0, height, 10.0), Color("#899395"))
	rural.to_instance(self, "DistantIndustry")
	for i in 16:
		var x := 8.0 + float(i) * 17.0
		if x < 178.0 or x > 225.0:
			_reuse("props/nr01-tree-round.glb", "GateRoadTree", Vector3(x, 0, -13.0 - float(i % 4) * 3), 5.0 + i % 3, 1, i * 26.0)
	var edge := Props.kit()
	var barriers: Array = []
	for section in [
		[Vector3(140, 0.48, 159.6), Vector3(280.0, 0.96, 0.35)],
		[Vector3(279.6, 0.48, 80), Vector3(0.35, 0.96, 160.0)],
		[Vector3(96.0, 0.48, 0.4), Vector3(192.0, 0.96, 0.35)],
		[Vector3(249.0, 0.48, 0.4), Vector3(62.0, 0.96, 0.35)],
		[Vector3(0.45, 0.43, 80), Vector3(0.32, 0.86, 160.0)],
		[Vector3(205, 0.48, -24.0), Vector3(26, 0.96, 0.36)],
		[Vector3(192.2, 0.48, -12), Vector3(0.35, 0.96, 24.0)],
		[Vector3(217.8, 0.48, -12), Vector3(0.35, 0.96, 24.0)],
	]:
		edge.box(section[0], section[1], Color("#a6aaa2"))
		edge.box(section[0] + Vector3(0, section[1].y * 0.48, 0), Vector3(section[1].x, 0.08, section[1].z), Color("#777e7b"))
		barriers.append(section)
	edge.to_instance(self, "PerimeterWalls")
	Props.static_boxes(self, "PerimeterCollision", Modules.BUILDINGS, barriers)
	Props.static_boxes(self, "GateRoadCollision", Modules.GROUND, [[Vector3(205, -0.26, -12), Vector3(26, 0.52, 24)]])
	_roads()


func _roads() -> void:
	var roads := Props.kit()
	var paint := Props.kit()
	for i in TRUCK_LOOP.size():
		var a: Vector2 = TRUCK_LOOP[i]
		var b: Vector2 = TRUCK_LOOP[(i + 1) % TRUCK_LOOP.size()]
		var direction := (b - a).normalized()
		_strip(roads, a - direction * 7, b + direction * 7, 16, 0.016, ROAD)
		var curb := direction.orthogonal() * 7.40
		for offset in [-curb, curb]:
			_strip(paint, a + offset + direction * 8.0, b + offset - direction * 8.0, 0.16, 0.030, WHITE)
		for step in range(11, floori(a.distance_to(b)) - 9, 7):
			var start := a + direction * step
			_strip(paint, start, start + direction * 3.4, 0.15, 0.030, YELLOW)
	roads.flat(Vector2(192, -24), Vector2(218, 27), 0.015, ROAD)
	for line in [
		[Vector2(48, 73), Vector2(205, 73), 10.0],
		[Vector2(117, 46), Vector2(117, 112), 11.0],
		[Vector2(117, 111), Vector2(130, 124), 11.0],
		[Vector2(130, 124), Vector2(130, 157), 12.0],
		[Vector2(205, 57), Vector2(246, 57), 12.0],
		[Vector2(205, 103), Vector2(246, 103), 12.0],
		[Vector2(27, 111), Vector2(51, 111), 9.0],
		[Vector2(205, 124), Vector2(246, 133), 11.0],
	]:
		_strip(roads, line[0], line[1], line[2], 0.017, ROAD.lightened(0.055))
	for x in [195.1, 204.7, 215.1]:
		_strip(paint, Vector2(x, -21), Vector2(x, 15), 0.17, 0.030, WHITE)
	for footpath in [
		[Vector2(217, 15), Vector2(217, 39), Vector2(221, 46), Vector2(221, 110), Vector2(223, 117), Vector2(240, 130)],
		[Vector2(12, 132), Vector2(88, 132), Vector2(99, 140), Vector2(136, 140)],
		[Vector2(34, 18), Vector2(34, 109)],
	]:
		for i in footpath.size() - 1:
			_strip(paint, footpath[i], footpath[i + 1], 1.65, 0.036, GREEN)
	for crossing in [Vector2(48, 74), Vector2(128, 126), Vector2(205, 58), Vector2(205, 102)]:
		for i in range(-6, 7):
			var x: float = crossing.x + i
			paint.flat(Vector2(x - 0.30, crossing.y - 1.02), Vector2(x + 0.30, crossing.y + 1.02), 0.038, WHITE)
	for i in range(-5, 5):
		var x: float = 130.0 + float(i) * 1.2
		_strip(paint, Vector2(x - 1.7, 124.2), Vector2(x + 1.7, 120.5), 0.11, 0.041, YELLOW)
	roads.to_instance(self, "Pavement", false).material_override = Modules.textured_surface(true)
	paint.to_instance(self, "RoadMarkings", false)


func _quayside() -> void:
	Landmarks.cargo_ship(self, Vector3(-10.7, -0.68, 58))
	Landmarks.quay_crane(self, Vector3(6.8, 0, 36))
	Landmarks.quay_crane(self, Vector3(6.8, 0, 79))
	Landmarks.mooring_line(self, Vector3(-7, 3.11, 84), Vector3(0.6, 0.40, 91.85))
	Landmarks.mooring_line(self, Vector3(-5.4, 3.11, 36), Vector3(0.6, 0.40, 32.59))
	Modules.container_row(self, Vector3(23, 0, 32), PackedInt32Array([1, 1, 2]), false)
	Modules.container_row(self, Vector3(22, 0, 86), PackedInt32Array([1, 2, 1]), false, 2)
	_pallets(Vector3(23, 0, 65), 4)
	for z in [21.0, 55.0, 103.0]:
		_reuse("props/A037-street-lamp.glb", "QuayLamp", Vector3(35.5, 0, z))


func _container_yard() -> void:
	for z in [47.0, 61.0, 88.0, 102.0]:
		for x in [66.0, 80.0, 95.0, 128.0, 144.0, 159.0, 175.0]:
			var count := 4 if x < 170.0 else 3
			var stacks := PackedInt32Array()
			for column in count:
				stacks.append(1 + posmod(int(x + z) + column * 5, 3))
			Modules.container_row(self, Vector3(x, 0, z), stacks, z in [47.0, 88.0], int(x + z))
	for at in [Vector3(107, 0, 66), Vector3(124, 0, 79), Vector3(187, 0, 79)]:
		Modules.corner_mirror(self, at, 35)
	for x in [68.0, 89.0, 112.0, 137.0, 154.0]:
		Modules.container_row(self, Vector3(x, 0, 12), PackedInt32Array([1, 1]), false, int(x))


func _warehouse_apron() -> void:
	for z in [51.0, 78.0, 105.0]:
		var bay := Modules.node_at(self, "WarehouseBlock", Vector3(262, 0, z), -90)
		Warehouse.build(bay, Rect2(-12, -12, 24, 23), [-6.0, 6.0], -5.0)
		Modules.warehouse_dock(bay, Vector3(6, 0, 12.59))
		_pallets(Vector3(245, 0, z + 3.0), 3)
		_reuse("props/A037-street-lamp.glb", "ApronLamp", Vector3(220, 0, z))
		_reuse("props/W07-protective-bollard.glb", "DockBollard", Vector3(247, 0, z + 8))
	for z in [41.0, 91.0]:
		var truck := Truck.build("harbor_%d" % int(z), "truck_bay" if z == 91.0 else "harbor_dock")
		truck.position = Vector3(236, 0, z)
		truck.rotation_degrees.y = 90.0
		add_child(truck, true)
		if z == 91.0:
			_mission_truck = truck


func _checkpoint() -> void:
	Modules.gate_canopy(self, Vector3(205, 0, 8))
	Modules.gate_arm(self, Vector3(200, 0, 5.1), 4.2, true)
	Modules.gate_arm(self, Vector3(205.3, 0, 5.1), 4.2, true)
	_reuse("props/W14-site-office-booth.glb", "GateBooth", Vector3(205, 0, 9.9), 2.25)
	_reuse("props/A033-chain-link-fence-kit.glb", "GateFence", Vector3(222, 0, 2))
	_reuse("harbor/U06-mini-truck.glb", "ServiceTruck", Vector3(225, 0, 13), 0.0, 0, 180)
	_reuse("props/A037-street-lamp.glb", "GateLamp", Vector3(216.5, 0, 1.6))


func _aggregate_yard() -> void:
	Modules.aggregate_bays(self, Vector3(51, 0, 150), 3, 14.0, 10.0)
	for i in 3:
		var x := 37.0 + i * 14.0
		_reuse("harbor/A053-aggregate-gravel-pile.glb", "Aggregate", Vector3(x - 2, 0, 149), 7.2, 0, i * 35.0)
		_reuse("harbor/concrete-rubble.glb", "Rubble", Vector3(x + 4, 0, 151), 4.0)
	_pallets(Vector3(77, 0, 145), 3)


func _service_yard() -> void:
	var office := Modules.node_at(self, "ServiceYard", Vector3(256, 0, 149), -90.0)
	Warehouse.build(office, Rect2(-7, -8, 14, 15), [1.0], -2.0)
	_pallets(Vector3(231, 0, 150), 4)
	for x in [95.0, 138.0, 186.0, 225.0]:
		_reuse("props/A037-street-lamp.glb", "SouthLamp", Vector3(x, 0, 136.8))
	for x in [112.0, 117.0, 142.0, 147.0]:
		_reuse("harbor/LX01-path-bollard-light.glb", "WalkwayLight", Vector3(x, 0, 141))


func _build_night_lighting() -> void:
	var warm := Color("#ffdda8")
	var cool := Color("#d9e9ff")
	for child in get_children():
		if child is Node3D and String(child.name).contains("Lamp"):
			NightCycle.add_spot(child, Vector3(1.9, 6.4, 0), -90.0, warm, 6.0, 31.0, 66.0)
		elif child is Node3D and String(child.name).contains("WalkwayLight"):
			NightCycle.add_lamp(child, Vector3(0, 0.68, 0), warm, 0.9, 3.5)
	for at in [Vector3(158, 7, 145), Vector3(120, 7, 74), Vector3(178, 7, 72),
			Vector3(49, 7, 144), Vector3(19, 7, 67), Vector3(238, 6, 88), Vector3(242, 6, 114)]:
		NightCycle.add_spot(self, at, -90.0, cool, 6.0, 31.0, 63.0)


func _pallets(at: Vector3, count: int) -> void:
	var group := Modules.node_at(self, "StockPallets", at)
	var boxes: Array = []
	for i in count:
		var kind: String = Pallet.LOADED_TYPES[i % Pallet.LOADED_TYPES.size()]
		var offset := Vector3(0, 0, i * 1.65)
		Pallet.place_static_visual(group, "Pallet%d" % i, kind, Transform3D(Basis.IDENTITY, offset))
		boxes.append([offset + Vector3.UP * 0.5, Vector3(1.1, 1.0, 1.1)])
	Props.static_boxes(group, "StockCollision", Contracts.LAYER_BUILDING, boxes)


func _zone_sign(number: String, title: String, at: Vector2) -> void:
	var sign := Modules.node_at(self, "ZoneSign", Vector3(at.x, 0, at.y))
	var frame := Props.kit()
	frame.box(Vector3(0, 1.10, 0), Vector3(0.15, 2.2, 0.15), Color("#3d4b51"))
	frame.box(Vector3(0, 2.01, 0), Vector3(3.8, 0.86, 0.13), Color("#264a58"))
	frame.to_instance(sign, "Panel")
	for yaw in [0.0, 180.0]:
		var label := Label3D.new()
		label.text = "%s  %s" % [number, title]
		label.font = Kit.ui_font(true)
		label.font_size = 72
		label.pixel_size = 0.0065
		label.outline_size = 0
		label.modulate = WHITE
		label.position = Vector3(0, 2.01, 0.075 if yaw == 0.0 else -0.075)
		label.rotation_degrees.y = yaw
		sign.add_child(label)
	Props.static_boxes(sign, "SignPost", Modules.BUILDINGS, [[Vector3(0, 1.10, 0), Vector3(0.15, 2.2, 0.15)]])


func _reuse(path: String, label: String, at: Vector3, fit := 0.0, axis := 0, yaw := 0.0) -> Node3D:
	return Props.place_glb(self, "res://assets/reuse/" + path, label, Props.yaw_xf(at, yaw), fit, axis)


func _strip(mesh: Props.Kit, a: Vector2, b: Vector2, width: float, y: float, paint: Color) -> void:
	mesh.strip(Vector3(a.x, y, a.y), Vector3(b.x, y, b.y), width, paint)
