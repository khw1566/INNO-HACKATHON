@tool
extends RefCounted
## T-11 목재 팔레트(1.10 × 1.10 × 0.15 m)와 화물(박스 더미·마대·드럼)을 하나의 RigidBody3D로 생성한다.
## 원점 = 팔레트 바닥 중심. 포크 포켓은 로컬 ±Z 방향으로 뚫려 있고 중심 간격 0.60 m(포크 간격과 일치).

const PropBuilder := preload("res://scripts/map/prop_builder.gd")
const PALLET_SURFACE := preload("res://assets/materials/pallet_surface.tres")
# 셰이더는 정점 색의 알파를 불투명 표면 재질 선택에 사용한다.
const SURFACE_WOOD := 0.25
const SURFACE_CARDBOARD := 0.50
const SURFACE_DRUM := 0.75
const SURFACE_CANVAS := 0.94

const PALLET_SIZE := Vector3(1.10, 0.15, 1.10)
const PALLET_MASS := 25.0
const DECK_T := 0.022
const BOTTOM_T := 0.028
const BLOCK_H := 0.10
const POCKET_H := 0.115  # 바닥에서 상판 충돌면까지 높이
const CENTER_COL_W := 0.24
const OUTER_COL_W := 0.08
const POCKET_W := PALLET_SIZE.x * 0.5 - OUTER_COL_W - CENTER_COL_W * 0.5
const POCKET_CENTER_X := CENTER_COL_W * 0.5 + POCKET_W * 0.5
const FRICTION := 0.8
const COLLISION_MARGIN := 0.001  # 5 cm 상판과 좁은 블록 열의 평평한 적층 접촉면을 보존한다.

## cargo_type → {size(X × 높이 × Z), mass_kg, color}
const CARGO_TYPES := {
	"empty": {"size": Vector3.ZERO, "mass_kg": 0.0, "color": "cardboard"},
	"boxes": {"size": Vector3(1.0, 0.9, 1.0), "mass_kg": 300.0, "color": "cardboard"},
	"sacks": {"size": Vector3(1.0, 0.6, 1.0), "mass_kg": 500.0, "color": "sack"},
	"drums": {"size": Vector3(1.10, 0.9, 1.10), "mass_kg": 800.0, "color": "drum"},
}
const LOADED_TYPES := ["boxes", "sacks", "drums"]
const DRUM_RADIUS := 0.275  # 계획서 Ø0.6 → 팔레트 밖으로 넘치지 않게 Ø0.55로 조정


## 팔레트(+화물) RigidBody3D를 만든다. 호출자가 transform을 정하고 트리에 붙인다.
static func build(cargo_type: String, cargo_id: String) -> RigidBody3D:
	if not CARGO_TYPES.has(cargo_type):
		cargo_type = "empty"
	var spec: Dictionary = CARGO_TYPES[cargo_type]
	var body := RigidBody3D.new()
	body.name = "Cargo_%s" % cargo_id
	body.collision_layer = Contracts.LAYER_CARGO
	body.collision_mask = Contracts.LAYER_WORLD | Contracts.LAYER_FORKLIFT | Contracts.LAYER_FORKS \
		| Contracts.LAYER_CARGO | Contracts.LAYER_DRIVE | Contracts.LAYER_BUILDING
	var pm := PhysicsMaterial.new()
	pm.friction = FRICTION
	body.physics_material_override = pm

	var kit := PropBuilder.kit()
	_pallet_visual(kit)
	_pallet_shapes(body)

	var cargo_size: Vector3 = spec["size"]
	var cargo_mass: float = spec["mass_kg"]
	var com := Vector3(0, PALLET_SIZE.y * 0.5, 0)
	if cargo_mass > 0.0:
		var cargo_center := Vector3(0, PALLET_SIZE.y + cargo_size.y * 0.5, 0)
		_cargo_visual(kit, cargo_type, cargo_size)
		var cs := CollisionShape3D.new()
		cs.name = "CargoShape"
		var bs := BoxShape3D.new()
		bs.size = cargo_size
		bs.margin = COLLISION_MARGIN
		cs.shape = bs
		cs.position = cargo_center
		body.add_child(cs)
		com = (com * PALLET_MASS + cargo_center * cargo_mass) / (PALLET_MASS + cargo_mass)

	kit.to_instance(body, "Visual").material_override = PALLET_SURFACE
	body.mass = PALLET_MASS + cargo_mass
	body.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	body.center_of_mass = com

	_pocket_sensor(body)

	body.set_meta("cargo_id", cargo_id)
	body.set_meta("cargo_type", cargo_type)
	body.set_meta("mass_kg", body.mass)
	body.set_meta("com_offset", com)
	body.set_meta("pocket_top", POCKET_H)
	body.set_meta("pocket_center_x", POCKET_CENTER_X)
	body.set_meta("pocket_half_width", POCKET_W * 0.5)
	body.set_meta("top_height", PALLET_SIZE.y + cargo_size.y)
	body.add_to_group(Contracts.GROUP_CARGO)
	return body


## 배경 소품용 외형. 미션 화물의 바디와 포크 센서는 생성하지 않는다.
static func place_static_visual(parent: Node3D, node_name: String, cargo_type: String, xf: Transform3D) -> void:
	var kit := PropBuilder.kit()
	_pallet_visual(kit)
	_cargo_visual(kit, cargo_type, CARGO_TYPES[cargo_type]["size"])
	var visual := kit.to_instance(parent, node_name)
	visual.transform = xf
	visual.material_override = PALLET_SURFACE


static func _pallet_visual(kit) -> void:
	var wood := Color(PropBuilder.color("wood"), SURFACE_WOOD)
	var wood_d := Color(PropBuilder.color("wood_dark"), SURFACE_WOOD)
	var hz := PALLET_SIZE.z * 0.5
	# 상판 갑판재 5장(X 방향으로 길게, Z로 나열)
	var board_w := 0.16
	for i in range(5):
		var z := lerpf(-hz + board_w * 0.5, hz - board_w * 0.5, float(i) / 4.0)
		kit.box(Vector3(0, PALLET_SIZE.y - DECK_T * 0.5, z), Vector3(PALLET_SIZE.x, DECK_T, board_w), wood)
	# 블록 9개 + 하판 3장(블록 열 아래, Z 방향)
	for col in _column_specs():
		var cx: float = col[0]
		var cw: float = col[1]
		kit.box(Vector3(cx, BOTTOM_T * 0.5, 0), Vector3(cw, BOTTOM_T, PALLET_SIZE.z), wood_d)
		for bz in [-hz + 0.05, 0.0, hz - 0.05]:
			var depth := 0.10 if absf(bz) > 0.01 else 0.15
			kit.box(Vector3(cx, BOTTOM_T + BLOCK_H * 0.5, bz), Vector3(cw, BLOCK_H, depth), wood_d)


## 블록 열 3개의 [중심 x, 폭]. 중앙 블록과 바깥 블록 사이가 포크 포켓이다.
static func _column_specs() -> Array:
	var hx := PALLET_SIZE.x * 0.5
	return [[-hx + OUTER_COL_W * 0.5, OUTER_COL_W], [0.0, CENTER_COL_W], [hx - OUTER_COL_W * 0.5, OUTER_COL_W]]


static func _pallet_shapes(body: RigidBody3D) -> void:
	# 충돌 상판의 하면이 포켓 천장을 이룬다.
	var deck_t := PALLET_SIZE.y - POCKET_H
	var deck := CollisionShape3D.new()
	deck.name = "DeckShape"
	var db := BoxShape3D.new()
	db.size = Vector3(PALLET_SIZE.x, deck_t, PALLET_SIZE.z)
	db.margin = COLLISION_MARGIN
	deck.shape = db
	deck.position = Vector3(0, PALLET_SIZE.y - deck_t * 0.5, 0)
	body.add_child(deck)
	var col_h := POCKET_H
	var i := 0
	for col in _column_specs():
		var cs := CollisionShape3D.new()
		cs.name = "ColumnShape%d" % i
		var bs := BoxShape3D.new()
		bs.size = Vector3(col[1], col_h, PALLET_SIZE.z - 0.02)
		bs.margin = COLLISION_MARGIN
		cs.shape = bs
		cs.position = Vector3(col[0], col_h * 0.5, 0)
		body.add_child(cs)
		i += 1


static func _pocket_sensor(body: RigidBody3D) -> void:
	var area := Area3D.new()
	area.name = "PocketSensor"
	area.collision_layer = Contracts.LAYER_SENSOR
	area.collision_mask = Contracts.LAYER_FORKS
	area.monitoring = true
	area.monitorable = true
	var pocket_h := POCKET_H
	for side in [-1, 1]:
		var cs := CollisionShape3D.new()
		cs.name = "PocketL" if side < 0 else "PocketR"
		var bs := BoxShape3D.new()
		bs.size = Vector3(POCKET_W - 0.02, pocket_h - 0.01, PALLET_SIZE.z)
		cs.shape = bs
		cs.position = Vector3(side * POCKET_CENTER_X, pocket_h * 0.5, 0)
		area.add_child(cs)
	body.add_child(area)


static func _cargo_visual(kit, cargo_type: String, size: Vector3) -> void:
	var y0 := PALLET_SIZE.y
	match cargo_type:
		"boxes":
			# 2 × 2 × 2 상자 더미
			var c := Color(PropBuilder.color("cardboard"), SURFACE_CARDBOARD)
			var c2 := c.darkened(0.08)
			var cell := size / 2.0
			for ix in range(2):
				for iy in range(2):
					for iz in range(2):
						var p := Vector3(-size.x * 0.5 + cell.x * (ix + 0.5), y0 + cell.y * (iy + 0.5), -size.z * 0.5 + cell.z * (iz + 0.5))
						kit.box(p, cell - Vector3(0.02, 0.01, 0.02), c if (ix + iy + iz) % 2 == 0 else c2)
		"sacks":
			var s := Color(PropBuilder.color("sack"), SURFACE_CANVAS)
			for iy in range(3):
				for ix in range(2):
					var p := Vector3(-0.25 + ix * 0.5, y0 + 0.1 + iy * 0.2, 0)
					kit.box(p, Vector3(0.48, 0.19, 0.98), s if (ix + iy) % 2 == 0 else s.darkened(0.07))
		"drums":
			var d := Color(PropBuilder.color("drum"), SURFACE_DRUM)
			for ix in [-1, 1]:
				for iz in [-1, 1]:
					var base := Vector3(ix * DRUM_RADIUS, y0, iz * DRUM_RADIUS)
					kit.cylinder(base, DRUM_RADIUS - 0.01, size.y, d, 12)
					kit.cylinder(base + Vector3(0, size.y * 0.33, 0), DRUM_RADIUS, 0.03, d.darkened(0.2), 12)
					kit.cylinder(base + Vector3(0, size.y * 0.66, 0), DRUM_RADIUS, 0.03, d.darkened(0.2), 12)
