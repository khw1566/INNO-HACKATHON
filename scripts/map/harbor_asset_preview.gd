extends Node3D
## 부두 에셋의 치수·재질·조합을 확인하는 별도 샘플 씬. 1번은 전체, 2번은 차량.

const Props := preload("res://scripts/map/prop_builder.gd")
const Modules := preload("res://scripts/map/harbor_modules.gd")
const Landmarks := preload("res://scripts/map/harbor_landmarks.gd")
const Vehicles := preload("res://scripts/map/harbor_vehicles.gd")
const Warehouse := preload("res://scripts/map/warehouse_builder.gd")


func _ready() -> void:
	Modules.water(self, Vector3(-36, -0.82, 0), Vector2(44, 150))
	Modules.quay(self, Vector3(23, 0, 0), Vector2(74, 100))
	Landmarks.cargo_ship(self, Vector3(-23, -0.70, -1))
	Landmarks.mooring_line(self, Vector3(-19.3, 3.10, 25), Vector3(-13.4, 0.39, 32.35))
	Landmarks.mooring_line(self, Vector3(-17.7, 3.10, -23), Vector3(-13.4, 0.39, -26.47))
	Landmarks.quay_crane(self, Vector3(-8.5, 0, -23))
	Landmarks.quay_crane(self, Vector3(-8.5, 0, 6))
	Modules.container_row(self, Vector3(3, 0, -19), PackedInt32Array([2, 3, 1, 2, 1]), true)
	Modules.container_row(self, Vector3(3, 0, -35), PackedInt32Array([1, 2, 2, 3, 2]), false, 1)
	Modules.corner_mirror(self, Vector3(2.4, 0, -12.5), 40.0)
	var warehouse := Modules.node_at(self, "WarehouseApron", Vector3(45, 0, -4), -90.0)
	Warehouse.build(warehouse, Rect2(-12, -9, 24, 14), [-6.0, 6.0], -4.0)
	Modules.warehouse_dock(warehouse, Vector3(6, 0, 6.6))
	Modules.gate_canopy(self, Vector3(32, 0, -38))
	Modules.gate_arm(self, Vector3(26.8, 0, -36))
	Modules.gate_arm(self, Vector3(32.4, 0, -36), 4.2, true)
	_place_reused("props/W14-site-office-booth.glb", "GateBooth", Vector3(31.8, 0, -41.5))
	_place_reused("harbor/U06-mini-truck.glb", "ParkedServiceTruck", Vector3(39, 0, -33))
	Modules.aggregate_bays(self, Vector3(-0.5, 0, 20), 3)
	for i in 3:
		var path := "harbor/concrete-rubble.glb" if i == 2 else "harbor/A053-aggregate-gravel-pile.glb"
		_place_reused(path, "Stockpile", Vector3(-5.5 + i * 5, 0, 19.5), 4.2)
	for x in [13.0, 22.0, 31.0]:
		_place_reused("harbor/LX01-path-bollard-light.glb", "PathLamp", Vector3(x, 0, 11.9))
	var road := Props.kit()
	road.flat(Vector2(15, -32), Vector2(29, 10), 0.014, Color("#777c7d"))
	road.flat(Vector2(10, 10), Vector2(36, 11.4), 0.014, Color("#858984"))
	road.to_instance(self, "IndustrialLane", false).layers |= 1 << 11
	Modules.junction_marks(self, Vector2(22, 3))
	_build_vehicle_display()
	_select_camera(2 if "--vehicles" in OS.get_cmdline_user_args() else 1)


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_1:
			_select_camera(1)
		elif event.physical_keycode == KEY_2:
			_select_camera(2)


func _build_vehicle_display() -> void:
	Vehicles.add_visual(self, "terminal_tractor", Vector3(8.0, 0, 36), -25.0)
	Vehicles.add_visual(self, "container_chassis", Vector3(21, 0, 31.7), 90.0)
	Vehicles.add_visual(self, "flatbed_cart", Vector3(19.0, 0, 41), -28.0)
	Vehicles.add_visual(self, "electric_cart", Vector3(29, 0, 39.5), -25.0)
	for x in [8.0, 19.0, 29.0]:
		var guide := Props.kit()
		guide.flat(Vector2(x - 2.5, 43.30), Vector2(x + 2.5, 43.42), 0.015, Props.color("lane_yellow"))
		guide.to_instance(self, "VehicleParkingMark", false)


func _select_camera(view: int) -> void:
	var camera := $Camera as Camera3D
	if view == 2:
		camera.position = Vector3(23, 11.9, 57.5)
		camera.look_at(Vector3(18, 0.6, 35.5))
	else:
		camera.position = Vector3(37, 49, 80)
		camera.look_at(Vector3(5.0, 1.35, 0.5))


func _place_reused(relative: String, label: String, at: Vector3, fit := 0.0) -> void:
	Props.place_glb(self, "res://assets/reuse/" + relative, label, Props.yaw_xf(at), fit)
