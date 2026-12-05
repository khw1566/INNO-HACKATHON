extends SceneTree
## 박스 지게차 플레이스홀더 씬 생성기(A0-05). 형상을 바꾸면 이 파일을 고치고 다시 실행한다.
## godot --headless --path game --script res://tools/a0_build_placeholder.gd

const OUT := "res://assets/forklift_placeholder/forklift_placeholder.tscn"
const SCRIPT := "res://assets/forklift_placeholder/forklift_placeholder.gd"
const BODY := Color("#e0b13a")
const CAB := Color("#e4dcc4")
const MAST := Color("#3a3f42")
const TYRE := Color("#1d1f20")
const FORK := Color("#2b2e30")

var scene_root: Node3D
var mats := {}


func _initialize() -> void:
	scene_root = Node3D.new()
	scene_root.name = "ForkliftPlaceholder"
	scene_root.set_script(load(SCRIPT))
	build()
	var packed := PackedScene.new()
	var err := packed.pack(scene_root)
	if err == OK:
		err = ResourceSaver.save(packed, OUT)
	scene_root.free()
	if err != OK:
		printerr("a0_build_placeholder: save failed %d" % err)
		quit(1)
		return
	print("a0_build_placeholder: wrote ", OUT)
	quit(0)


func build() -> void:
	box(scene_root, "Chassis", Vector3(1.10, 0.70, 2.00), Vector3(0, 0.55, -0.75), BODY)
	var cw := box(scene_root, "Counterweight", Vector3(1.10, 0.60, 0.45), Vector3(0, 0.70, -1.75), BODY)
	for side in ["L", "R"]:
		var sx := 1.0 if side == "L" else -1.0
		var lamp := box(cw, "TailLamp" + side, Vector3(0.12, 0.08, 0.02), Vector3(0.42 * sx, 0.18, -0.235), Color("#b01515"))
		var lm := StandardMaterial3D.new()
		lm.albedo_color = Color("#b01515")
		lm.emission_enabled = true
		lm.emission = Color("#ff2a1a")
		lm.emission_energy_multiplier = 0.08
		lm.resource_local_to_scene = true
		lamp.set_surface_override_material(0, lm)
	marker(scene_root, "ExhaustOutlet", Vector3(-0.40, 1.05, -1.90))

	# 캐빈: 4기둥 + 지붕. 바닥 (0, 0.90, -0.70), 1.00 x 1.20 x 1.10.
	var cab := node(scene_root, "CabFrame", Vector3(0, 0.90, -0.70))
	for px in [-0.47, 0.47]:
		for pz in [-0.52, 0.52]:
			box(cab, "Pillar_%s%s" % ["L" if px > 0 else "R", "F" if pz > 0 else "B"], Vector3(0.06, 1.20, 0.06), Vector3(px, 0.60, pz), CAB)
	box(cab, "Roof", Vector3(1.00, 0.05, 1.10), Vector3(0, 1.20, 0), CAB)
	box(cab, "Seat", Vector3(0.50, 0.45, 0.45), Vector3(0, 0.22, -0.20), Color("#2f3336"))
	for side in ["L", "R"]:
		var sx := 1.0 if side == "L" else -1.0
		var mount := marker(cab, "HeadlampMount_" + side, Vector3(0.42 * sx, 1.12, 0.56))
		box(mount, "Lens", Vector3(0.10, 0.08, 0.04), Vector3.ZERO, Color("#f2efe0"))
		var beam := SpotLight3D.new()
		beam.name = "Beam"
		beam.rotation.y = PI  # SpotLight은 -Z를 비춘다 → +Z(전방)
		beam.rotation.x = deg_to_rad(10)
		beam.light_color = Color(1, 0.87, 0.63)
		beam.spot_range = 9.0
		beam.spot_angle = 35.0
		beam.light_energy = 0.0
		add(mount, beam)
	var bmount := marker(cab, "BeaconMount", Vector3(0, 1.27, -0.35))
	cyl(bmount, "BeaconLens", 0.06, 0.08, Vector3(0, 0.04, 0), Color("#ff9a1f"), false)
	var bl := OmniLight3D.new()
	bl.name = "Beacon"
	bl.position = Vector3(0, 0.12, 0)
	bl.light_color = Color(1, 0.55, 0.12)
	bl.omni_range = 4.0
	bl.light_energy = 0.0
	add(bmount, bl)
	# 1인칭 눈 위치(전방 +Z). 카메라는 Y 180° 회전해서 붙인다.
	marker(scene_root, "EyePoint", Vector3(0, 1.95, -0.85))

	# 바퀴: 피벗(조향) → WheelSpin(굴림, X축) → 원기둥 메시(X축으로 눕힘).
	for side in ["L", "R"]:
		var sx := 1.0 if side == "L" else -1.0
		var fw := node(scene_root, "FrontWheel" + side, Vector3(0.66 * sx, 0.38, 0))
		var fspin := node(fw, "WheelSpin", Vector3.ZERO)
		cyl(fspin, "Tyre", 0.38, 0.25, Vector3.ZERO, TYRE, true)
		box(fspin, "Mark", Vector3(0.26, 0.10, 0.04), Vector3(0, 0.30, 0), BODY)
		var rw := node(scene_root, "RearWheel" + side, Vector3(0.49 * sx, 0.29, -1.55))
		var rspin := node(rw, "WheelSpin", Vector3.ZERO)
		cyl(rspin, "Tyre", 0.285, 0.20, Vector3.ZERO, TYRE, true)
		box(rspin, "Mark", Vector3(0.21, 0.08, 0.04), Vector3(0, 0.22, 0), BODY)

	# 마스트: MastHinge(틸트 기준점) → OuterMast → InnerMast → Carriage → ForkMount → 포크.
	var hinge := marker(scene_root, "MastHinge", Vector3(0, 0.35, 0.30))
	var outer := node(hinge, "OuterMast", Vector3.ZERO)
	for sx in [1.0, -1.0]:
		box(outer, "Rail" + ("L" if sx > 0 else "R"), Vector3(0.08, 2.00, 0.10), Vector3(0.35 * sx, 1.00, 0), MAST)
	box(outer, "Crossbar", Vector3(0.78, 0.08, 0.08), Vector3(0, 1.96, 0), MAST)
	var inner := node(outer, "InnerMast", Vector3.ZERO)
	for sx in [1.0, -1.0]:
		box(inner, "Rail" + ("L" if sx > 0 else "R"), Vector3(0.07, 1.90, 0.08), Vector3(0.28 * sx, 0.97, 0.07), MAST)
	box(inner, "Crossbar", Vector3(0.62, 0.07, 0.07), Vector3(0, 1.88, 0.07), MAST)
	# Carriage 원점 = 포크 수평부 아랫면 기준.
	var carriage := node(inner, "Carriage", Vector3(0, 0.041, 0))
	var mount_node := node(carriage, "ForkMount", Vector3.ZERO)
	# OuterMast 하단을 지면으로: 힌지(0.35) 아래로 0.35 내린다. lift 0 블레이드 하단 0.041 m(팔레트 포켓 0.04~0.09 m).
	outer.position = Vector3(0, -0.35, 0)
	box(carriage, "Plate", Vector3(0.90, 0.45, 0.08), Vector3(0, 0.225, 0.13), MAST)
	for side in ["L", "R"]:
		var sx := 1.0 if side == "L" else -1.0
		marker(carriage, "ForkHook_" + side, Vector3(0.30 * sx, 0.40, 0.17))
		var tine := node(mount_node, "ForkTine" + side, Vector3(0.30 * sx, 0, 0.17))
		box(tine, "Shank", Vector3(0.10, 0.45, 0.05), Vector3(0, 0.225, 0.025), FORK)
		box(tine, "Blade", Vector3(0.10, 0.05, 1.02), Vector3(0, 0.025, 0.51), FORK)
		if side == "L":
			marker(tine, "ForkTip", Vector3(0, 0.025, 1.02))


func material(c: Color) -> StandardMaterial3D:
	if not mats.has(c):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = 0.75
		mats[c] = m
	return mats[c]


func add(parent: Node, child: Node) -> Node:
	parent.add_child(child)
	child.owner = scene_root
	return child


func node(parent: Node, n: String, pos: Vector3) -> Node3D:
	var x := Node3D.new()
	x.name = n
	x.position = pos
	add(parent, x)
	return x


func marker(parent: Node, n: String, pos: Vector3) -> Marker3D:
	var x := Marker3D.new()
	x.name = n
	x.position = pos
	add(parent, x)
	return x


func box(parent: Node, n: String, size: Vector3, pos: Vector3, c: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material(c)
	var mi := MeshInstance3D.new()
	mi.name = n
	mi.mesh = mesh
	mi.position = pos
	add(parent, mi)
	return mi


func cyl(parent: Node, n: String, radius: float, height: float, pos: Vector3, c: Color, lie_on_x: bool) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 20
	mesh.material = material(c)
	var mi := MeshInstance3D.new()
	mi.name = n
	mi.mesh = mesh
	mi.position = pos
	if lie_on_x:
		mi.rotation.z = PI / 2.0
	add(parent, mi)
	return mi
