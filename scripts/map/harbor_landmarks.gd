@tool
extends RefCounted
## 부두 원경용 화물선과 부두 크레인을 조립한다. 크레인 가동부는 별도 노드다.

const Props := preload("res://scripts/map/prop_builder.gd")
const Modules := preload("res://scripts/map/harbor_modules.gd")
const HULL_BLUE := Color("#365773")
const HULL_RED := Color("#98584c")
const DECK := Color("#7f8177")
const CRANE_BLUE := Color("#436d8b")
const CRANE_YELLOW := Color("#d6a347")
const DARK := Color("#34404a")
const CAB := Color("#e9e2ce")
const GLASS := Color("#4b6470")


## +Z 선수가 있는 연안 화물선. 갑판 컨테이너는 야드 모델과 같은 에셋이다.
static func cargo_ship(parent: Node3D, at: Vector3, yaw := 0.0) -> Node3D:
	var root := Modules.node_at(parent, "CargoShip", at, yaw)
	var hull := Props.kit()
	var stations := PackedVector2Array([
		Vector2(-30, 3.8), Vector2(-26, 6.5), Vector2(-16, 7.5),
		Vector2(17, 7.5), Vector2(25, 5.2), Vector2(32, 0.42),
	])
	_hull_band(hull, stations, -2.0, 0.2, 0.72, 0.95, HULL_RED)
	_hull_band(hull, stations, 0.2, 3.4, 0.95, 1.0, HULL_BLUE)
	for i in stations.size() - 1:
		var a := stations[i]
		var b := stations[i + 1]
		hull.quad_up(
			Vector3(-a.y, 3.4, a.x), Vector3(a.y, 3.4, a.x),
			Vector3(b.y, 3.4, b.x), Vector3(-b.y, 3.4, b.x), DECK
		)
		for side in [-1.0, 1.0]:
			_beam(hull, Vector3(a.y * side, 3.40, a.x), Vector3(b.y * side, 3.40, b.x), 0.16, CAB)
	for side in [-1.0, 1.0]:
		hull.cylinder(Vector3(side * 5.3, 3.4, -22.0), 0.20, 0.49, DARK)
		hull.cylinder(Vector3(side * 3.7, 3.4, 26.0), 0.20, 0.49, DARK)
	hull.box(Vector3(0, 5.2, -20.0), Vector3(9.8, 3.6, 7.2), CAB)
	hull.box(Vector3(0, 7.5, -19.2), Vector3(10.6, 1.5, 5.2), CAB)
	hull.box(Vector3(0, 7.73, -16.584), Vector3(9.15, 0.63, 0.07), GLASS)
	for x in [-3.0, -1.0, 1.0, 3.0]:
		hull.box(Vector3(x, 7.73, -16.533), Vector3(0.075, 0.64, 0.045), CAB)
	for x in [-5.31, 5.31]:
		hull.box(Vector3(x, 7.73, -18.85), Vector3(0.06, 0.58, 3.30), GLASS)
	hull.box(Vector3(1.8, 8.99, -22.25), Vector3(1.7, 2.8, 2.0), HULL_RED)
	hull.box(Vector3(1.8, 10.47, -22.25), Vector3(1.70, 0.28, 2.0), DARK)
	hull.cylinder(Vector3(-2.2, 8.25, -18.8), 0.095, 3.1, DARK, 8)
	hull.box(Vector3(-2.2, 11.0, -18.8), Vector3(1.95, 0.10, 0.16), DARK)
	hull.to_instance(root, "HullDeckAndBridge").material_override = Modules.textured_surface(false)
	for column in 4:
		for row in 4:
			var x := (column - 1.5) * 2.57
			var z := -9.0 + row * 6.32
			var paint: Color = Modules.CONTAINER_PAINT[(column + row) % Modules.CONTAINER_PAINT.size()]
			Modules.container(root, Vector3(x, 3.41, z), false, paint, false)
			if column in [1, 2] and row < 3:
				Modules.container(root, Vector3(x, 3.41 + Modules.CONTAINER_HEIGHT, z), false, paint.lightened(0.10), false)
	return root


## -X가 바다 방향. Swivel, BoomPivot, Hook을 장면의 애니메이션 대상으로 쓸 수 있다.
static func quay_crane(parent: Node3D, at: Vector3, yaw := 0.0) -> Node3D:
	var root := Modules.node_at(parent, "QuayCrane", at, yaw)
	var steel := Props.kit()
	for x in [-2.45, 2.45]:
		for z in [-2.55, 2.55]:
			steel.box(Vector3(x, 0.27, z), Vector3(1.62, 0.54, 1.32), CRANE_YELLOW)
			steel.wheel(Vector3(x, 0.29, z - 0.34), 0.29, 0.54, DARK)
			steel.wheel(Vector3(x, 0.29, z + 0.34), 0.29, 0.54, DARK)
			_beam(steel, Vector3(x, 0.52, z), Vector3(x * 0.47, 7.4, z * 0.30), 0.49, CRANE_BLUE)
		_beam(steel, Vector3(x, 1.1, -2.52), Vector3(x * 0.49, 7.2, 0.85), 0.20, CRANE_BLUE)
		_beam(steel, Vector3(x, 1.1, 2.52), Vector3(x * 0.49, 7.2, -0.85), 0.20, CRANE_BLUE)
	steel.box(Vector3(0, 7.6, 0), Vector3(3.0, 0.60, 2.32), CRANE_BLUE)
	steel.cylinder(Vector3(0, 7.9, 0), 0.86, 0.40, DARK, 14)
	steel.to_instance(root, "CraneBase").material_override = Modules.textured_surface(false)
	var bases: Array = []
	for x in [-2.45, 2.45]:
		for z in [-2.55, 2.55]:
			bases.append([Vector3(x, 0.27, z), Vector3(1.62, 0.54, 1.32)])
	Props.static_boxes(root, "CraneFootCollision", Modules.BUILDINGS, bases)

	var swivel := Modules.node_at(root, "Swivel", Vector3(0, 8.2, 0))
	var upper := Props.kit()
	upper.box(Vector3(0.7, 0.48, 0), Vector3(4.4, 0.95, 2.8), CRANE_BLUE)
	upper.box(Vector3(1.54, 1.45, 0), Vector3(2.1, 1.65, 1.92), CRANE_YELLOW)
	upper.box(Vector3(0.475, 1.72, 0), Vector3(0.09, 0.78, 1.62), GLASS)
	upper.box(Vector3(1.54, 1.72, 0.975), Vector3(1.54, 0.77, 0.07), GLASS)
	upper.to_instance(swivel, "MachineryAndCab").material_override = Modules.textured_surface(false)

	var boom := Modules.node_at(swivel, "BoomPivot", Vector3(-0.5, 0.68, 0))
	var lattice := Props.kit()
	var tip := Vector3(-10.8, 8.9, 0)
	for side in [-1.0, 1.0]:
		var base := Vector3(0, 0, side * 0.49)
		var far := tip + Vector3(0, 0, side * 0.22)
		_beam(lattice, base, far, 0.37, CRANE_BLUE)
		var lower_base := base + Vector3(0, -0.65, 0)
		var lower_far := far + Vector3(0, -0.31, 0)
		_beam(lattice, lower_base, lower_far, 0.22, CRANE_BLUE)
		for section in 7:
			var t0 := float(section) / 7.0
			var t1 := float(section + 1) / 7.0
			_beam(lattice, lower_base.lerp(lower_far, t0), base.lerp(far, t1), 0.12, CRANE_BLUE)
	_beam(lattice, Vector3(0, 0, -0.49), Vector3(0, 0, 0.49), 0.22, CRANE_BLUE)
	lattice.box(tip, Vector3(0.45, 0.38, 0.67), CRANE_YELLOW)
	lattice.to_instance(boom, "LatticeBoom").material_override = Modules.textured_surface(false)
	var hook := Modules.node_at(boom, "Hook", tip)
	var rig := Props.kit()
	_beam(rig, Vector3.ZERO, Vector3(0, -5.6, 0), 0.034, DARK)
	rig.box(Vector3(0, -5.7, 0), Vector3(0.37, 0.30, 0.30), DARK)
	rig.box(Vector3(0, -5.95, 0), Vector3(1.65, 0.22, 5.75), CRANE_YELLOW)
	for z in [-2.65, 2.65]:
		rig.box(Vector3(0, -6.05, z), Vector3(2.17, 0.18, 0.35), CRANE_YELLOW)
	rig.to_instance(hook, "CableAndSpreader")
	return root


## 양쪽 계선 지점을 이은 짧은 로프 한 줄. 가운데를 낮춰 장력을 표현한다.
static func mooring_line(parent: Node3D, from: Vector3, to: Vector3, sag := 0.48) -> void:
	var kit := Props.kit()
	var previous := from
	for i in range(1, 9):
		var t := float(i) / 8.0
		var point := from.lerp(to, t) - Vector3.UP * sin(t * PI) * sag
		_beam(kit, previous, point, 0.075, Color("#ad9070"))
		previous = point
	kit.to_instance(parent, "MooringLine")


static func _hull_band(
	kit: Props.Kit, stations: PackedVector2Array,
	bottom: float, top: float, lower_width: float, upper_width: float, paint: Color
) -> void:
	var ring: Array[Vector2] = []
	for station in stations:
		ring.append(Vector2(station.y, station.x))
	for i in range(stations.size() - 1, -1, -1):
		ring.append(Vector2(-stations[i].y, stations[i].x))
	for i in ring.size():
		var a := ring[i]
		var b := ring[(i + 1) % ring.size()]
		var p := Vector3(a.x * lower_width, bottom, a.y)
		var q := Vector3(b.x * lower_width, bottom, b.y)
		var r := Vector3(b.x * upper_width, top, b.y)
		var s := Vector3(a.x * upper_width, top, a.y)
		var normal := (r - p).cross(q - p).normalized()
		kit._quad(p, q, r, s, normal, paint)


static func _beam(kit: Props.Kit, a: Vector3, b: Vector3, thickness: float, paint: Color) -> void:
	var d := b - a
	var up := Vector3.RIGHT if absf(d.normalized().dot(Vector3.UP)) > 0.98 else Vector3.UP
	var basis := Basis.looking_at(d, up)
	kit.box(Vector3.ZERO, Vector3(thickness, thickness, d.length()), paint, Transform3D(basis, (a + b) * 0.5))
