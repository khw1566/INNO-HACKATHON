extends SceneTree
## scenes/forklift_vehicle.tscn 생성기(A2-17). 손으로 고치지 말고 이 스크립트를 다시 돌린다.
## godot --headless --path game --script res://tools/a2_build_vehicle.gd
## VISUAL 경로만 바꾸면 실제 에셋(assets/forklift/forklift.tscn)으로 교체된다(IC5).

const OUT := "res://scenes/forklift_vehicle.tscn"
const VISUAL := "res://assets/forklift_placeholder/forklift_placeholder.tscn"
const P := preload("res://scripts/vehicle/vehicle_params.gd")

## 외부 에셋 collision_proxies.json과 같은 차체 충돌 박스(크기, 중심).
const BODY_SHAPES := [
	["Col_Chassis", Vector3(1.22, 0.58, 1.87), Vector3(0, 0.55, -0.57)],
	["Col_Counterweight", Vector3(1.24, 0.71, 0.60), Vector3(0, 0.73, -1.72)],
	["Col_Cab", Vector3(1.08, 1.23, 1.09), Vector3(0, 1.379, -0.58)],
]

const PARTS := [
	["InputRouter", "res://scripts/input/input_router.gd"],
	["Interlock", "res://scripts/vehicle/interlock.gd"],
	["Hydraulics", "res://scripts/vehicle/hydraulics.gd"],
	["LoadModel", "res://scripts/vehicle/load_model.gd"],
	["TipModel", "res://scripts/vehicle/tip_model.gd"],
	["CockpitPicker", "res://scripts/input/cockpit_picker.gd"],
]


func _initialize() -> void:
	var root := RigidBody3D.new()
	root.name = "ForkliftVehicle"
	root.set_script(load("res://scripts/vehicle/forklift_controller.gd"))
	root.collision_layer = Contracts.LAYER_FORKLIFT
	root.collision_mask = Contracts.LAYER_WORLD | Contracts.LAYER_CARGO | Contracts.LAYER_NPC \
		| Contracts.LAYER_DRIVE | Contracts.LAYER_BUILDING | Contracts.LAYER_FORKLIFT
	root.mass = P.MASS
	root.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	root.center_of_mass = P.CENTER_OF_MASS
	root.can_sleep = false
	root.contact_monitor = true
	root.max_contacts_reported = 8
	for s in BODY_SHAPES:
		var cs := CollisionShape3D.new()
		cs.name = s[0]
		var box := BoxShape3D.new()
		box.size = s[1]
		cs.shape = box
		cs.position = s[2]
		_add(root, root, cs)
	var visual: Node3D = (load(VISUAL) as PackedScene).instantiate()
	visual.name = "Visual"
	_add(root, root, visual)
	var probes := Node3D.new()
	probes.name = "WheelProbes"
	probes.set_script(load("res://scripts/vehicle/wheel_model.gd"))
	_add(root, root, probes)
	for n in P.WHEEL_NAMES:
		var m := Marker3D.new()
		m.name = n
		m.position = P.WHEEL_HUBS[n]
		_add(root, probes, m)
	for p in PARTS:
		var node := Node.new()
		node.name = p[0]
		node.set_script(load(p[1]))
		_add(root, root, node)
	var sounds := Node3D.new()
	sounds.name = "Sounds"
	sounds.set_script(load("res://scripts/vehicle/vehicle_sounds.gd"))
	_add(root, root, sounds)
	var packed := PackedScene.new()
	var err := packed.pack(root)
	if err != OK:
		printerr("pack failed: ", err)
		quit(1)
		return
	err = ResourceSaver.save(packed, OUT)
	print("saved ", OUT, " err=", err)
	root.free()
	quit(0 if err == OK else 1)


func _add(owner_root: Node, parent: Node, child: Node) -> void:
	parent.add_child(child)
	child.owner = owner_root
