extends RefCounted
## 다단 화물(E03): A1 박스 팔레트(2단 상자 더미) 위에 별도 RigidBody3D 상단 박스를 한 단 더 얹는다.
## 바닥에 있을 때는 두 바디가 물리로 쌓여 있고, 지게차가 팔레트를 들면 cargo_stability.gd가 상단 박스를
## 팔레트에 결속했다가 겉보기 중력이 마찰 한계를 넘으면 상단 박스만 분리한다.
## 팔레트 메타: stack_top_body(상단 바디), stack_top_mass, stack_top_seat_y(팔레트 로컬 상단 박스 중심 높이).
## mass_kg·top_height에는 상단 박스가 포함된다.

const Pallets := preload("res://scripts/map/pallet_builder.gd")
const PropBuilder := preload("res://scripts/map/prop_builder.gd")

const TOP_SIZE := Vector3(0.80, 0.40, 0.80)
const TOP_MASS := 60.0
const TOP_FRICTION := 0.5


## 팔레트와 상단 박스를 만들어 parent에 붙인다. xf = 팔레트 바닥 중심. 반환 = 팔레트.
static func spawn(parent: Node, cargo_id: String, xf: Transform3D, top_size := TOP_SIZE, top_mass := TOP_MASS) -> RigidBody3D:
	var pallet := Pallets.build("boxes", cargo_id)
	pallet.transform = xf
	parent.add_child(pallet)
	var base_top := float(pallet.get_meta("top_height", 1.05))
	var seat_y := base_top + top_size.y * 0.5
	var top := build_top(cargo_id + "_top", top_size, top_mass)
	top.set_meta("stack_top_of", cargo_id)
	top.transform = xf * Transform3D(Basis.IDENTITY, Vector3(0, seat_y + 0.002, 0))
	parent.add_child(top)
	pallet.set_meta("stack_top_body", top)
	pallet.set_meta("stack_top_mass", top_mass)
	pallet.set_meta("stack_top_seat_y", seat_y)
	pallet.set_meta("mass_kg", float(pallet.get_meta("mass_kg", pallet.mass)) + top_mass)
	pallet.set_meta("top_height", base_top + top_size.y)
	pallet.set_meta("stacked", true)
	return pallet


## 상단 박스 바디(원점 = 박스 중심). 미션 화물 그룹(cargo)에는 넣지 않는다(포크 픽업 대상 아님).
static func build_top(cargo_id: String, size: Vector3, mass_kg: float) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.name = "StackTop_%s" % cargo_id
	body.collision_layer = Contracts.LAYER_CARGO
	body.collision_mask = Contracts.LAYER_WORLD | Contracts.LAYER_FORKLIFT | Contracts.LAYER_FORKS \
		| Contracts.LAYER_CARGO | Contracts.LAYER_DRIVE | Contracts.LAYER_BUILDING
	body.mass = mass_kg
	var pm := PhysicsMaterial.new()
	pm.friction = TOP_FRICTION
	body.physics_material_override = pm
	var cs := CollisionShape3D.new()
	cs.name = "TopShape"
	var bs := BoxShape3D.new()
	bs.size = size
	bs.margin = 0.001
	cs.shape = bs
	body.add_child(cs)
	var kit := PropBuilder.kit()
	var c := Color(PropBuilder.color("cardboard"), Pallets.SURFACE_CARDBOARD).darkened(0.12)
	kit.box(Vector3.ZERO, size - Vector3(0.01, 0.01, 0.01), c)
	# 테이프 띠
	kit.box(Vector3(0, size.y * 0.5 - 0.002, 0), Vector3(0.08, 0.006, size.z), c.darkened(0.25))
	kit.to_instance(body, "Visual").material_override = Pallets.PALLET_SURFACE
	body.set_meta("cargo_id", cargo_id)
	body.set_meta("cargo_type", "stack_top")
	body.set_meta("mass_kg", mass_kg)
	return body
