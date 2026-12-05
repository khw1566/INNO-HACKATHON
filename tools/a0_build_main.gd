extends SceneTree
## 메인 조립 씬 생성기(A0-06). 자리 노드 구조를 바꾸면 이 파일을 고치고 다시 실행한다.
## godot --headless --path game --script res://tools/a0_build_main.gd

const OUT := "res://scenes/main.tscn"
const PLACEHOLDER := "res://assets/forklift_placeholder/forklift_placeholder.tscn"

var scene_root: Node3D


func _initialize() -> void:
	scene_root = Node3D.new()
	scene_root.name = "Main"
	scene_root.set_script(load("res://scripts/main.gd"))
	build()
	var packed := PackedScene.new()
	var err := packed.pack(scene_root)
	if err == OK:
		err = ResourceSaver.save(packed, OUT)
	scene_root.free()
	if err != OK:
		printerr("a0_build_main: save failed %d" % err)
		quit(1)
		return
	print("a0_build_main: wrote ", OUT)
	quit(0)


func build() -> void:
	# World: G0 임시 바닥 60 x 60 m (레이어 1 World Static + 7 Drive Surface). A1 맵이 이 자리를 대체한다.
	var world := add(scene_root, Node3D.new(), "World") as Node3D
	var floor_body := add(world, StaticBody3D.new(), "TempFloor") as StaticBody3D
	floor_body.collision_layer = Contracts.LAYER_WORLD | Contracts.LAYER_DRIVE
	floor_body.collision_mask = 0
	var shape := BoxShape3D.new()
	shape.size = Vector3(60, 0.2, 60)
	var col := add(floor_body, CollisionShape3D.new(), "Collision") as CollisionShape3D
	col.shape = shape
	col.position.y = -0.1
	var plane := PlaneMesh.new()
	plane.size = Vector2(60, 60)
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color("#8d8f88")
	pm.roughness = 0.95
	plane.material = pm
	var floor_mesh := add(floor_body, MeshInstance3D.new(), "Mesh") as MeshInstance3D
	floor_mesh.mesh = plane
	var spawn_root := add(world, Node3D.new(), "Markers") as Node3D
	(add(spawn_root, Marker3D.new(), "PlayerSpawn") as Marker3D).position = Vector3.ZERO

	# Forklift: A2 forklift_vehicle.tscn 자리. G0는 얼린 RigidBody + 플레이스홀더 Visual.
	var body := add(scene_root, RigidBody3D.new(), "Forklift") as RigidBody3D
	body.freeze = true
	body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	body.mass = 2600.0
	body.collision_layer = Contracts.LAYER_FORKLIFT
	body.collision_mask = Contracts.LAYER_WORLD | Contracts.LAYER_CARGO | Contracts.LAYER_NPC | Contracts.LAYER_DRIVE | Contracts.LAYER_BUILDING
	body.add_to_group(Contracts.GROUP_FORKLIFT, true)
	var bshape := BoxShape3D.new()
	bshape.size = Vector3(1.10, 1.20, 2.40)
	var bcol := add(body, CollisionShape3D.new(), "Col_Chassis") as CollisionShape3D
	bcol.shape = bshape
	bcol.position = Vector3(0, 0.80, -0.80)
	var visual := (load(PLACEHOLDER) as PackedScene).instantiate()
	visual.name = "Visual"
	body.add_child(visual)
	visual.owner = scene_root

	add(scene_root, Node3D.new(), "Npcs")
	var directors := add(scene_root, Node.new(), "Directors")
	for n in ["HazardDirector", "Shift", "Recorder"]:
		add(directors, Node.new(), n)

	# CameraRig: A2 camera_rig 자리. G0는 3인칭 고정 카메라.
	var rig := add(scene_root, Node3D.new(), "CameraRig") as Node3D
	var cam := add(rig, Camera3D.new(), "Camera3D") as Camera3D
	cam.transform = Transform3D(Basis(), Vector3(4.5, 3.2, 5.5)).looking_at(Vector3(0, 0.9, -0.6), Vector3.UP)
	cam.current = true
	cam.fov = 60.0
	add(scene_root, CanvasLayer.new(), "Hud")

	# Sun / WorldEnvironment: MX-22 따뜻한 낮 하늘(gyeongju_map.setup_environment). NightCycle이 이름으로 찾는다.
	var sun := add(scene_root, DirectionalLight3D.new(), "Sun") as DirectionalLight3D
	sun.rotation_degrees = Vector3(-52, -35, 0)
	sun.light_color = Color("#fff1dc")
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	var air := ProceduralSkyMaterial.new()
	air.sky_top_color = Color("#72a2ce")
	air.sky_horizon_color = Color("#d3e1df")
	air.ground_horizon_color = Color("#becbc3")
	air.ground_bottom_color = Color("#9aa193")
	air.sun_angle_max = 7.0
	air.sun_curve = 5.5
	var sky := Sky.new()
	sky.sky_material = air
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.60
	env.ambient_light_color = Color("#e5e8d2")
	env.ambient_light_energy = 0.63
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color("#c5d5ce")
	env.fog_sky_affect = 0.28
	env.fog_density = 0.002
	var we := add(scene_root, WorldEnvironment.new(), "WorldEnvironment") as WorldEnvironment
	we.environment = env


func add(parent: Node, child: Node, n: String) -> Node:
	child.name = n
	parent.add_child(child)
	child.owner = scene_root
	return child
