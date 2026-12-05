extends SceneTree
## A1 맵 캡처(렌더링 필요, --headless 금지). 결과: docs/captures/a1_<name>.png
## godot --path game --script res://tools/test_a1_capture.gd

const MAP := "res://scenes/factory_map.tscn"
const PlaceholderScene := "res://assets/forklift_placeholder/forklift_placeholder.tscn"

var _cam: Camera3D


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var scene := Node3D.new()
	scene.name = "A1CaptureScene"
	root.add_child(scene)
	current_scene = scene
	_add_environment(scene)
	var map := (load(MAP) as PackedScene).instantiate() as Node3D
	scene.add_child(map)
	# 크기 비교용 플레이스홀더 지게차(PlayerSpawn)
	if ResourceLoader.exists(PlaceholderScene):
		var fl := (load(PlaceholderScene) as PackedScene).instantiate() as Node3D
		scene.add_child(fl)
		fl.global_transform = (map.get_node("Markers/PlayerSpawn") as Node3D).global_transform
	_cam = Camera3D.new()
	_cam.fov = 55.0
	_cam.far = 600.0
	scene.add_child(_cam)
	_cam.make_current()
	for i in range(20):
		await process_frame
	await _shot("top_day", Vector3(32, 70, 52), Vector3(32, 0, 21), 50.0)
	await _shot("yard_day", Vector3(10, 9, 40), Vector3(34, 0, 14))
	await _shot("gate_ramp", Vector3(-24, 5, 33), Vector3(-2, 0, 21))
	await _shot("warehouse_inside", Vector3(31, 4.5, 11.3), Vector3(22, 0.5, 2.5))
	await _shot("truck_side", Vector3(27, 4.5, 24), Vector3(31, 1.2, 33.5))
	await _shot("dock_day", Vector3(46, 8, 34), Vector3(59, 0, 19))
	var nc := root.get_node_or_null("NightCycle")
	if nc:
		nc.set_night(1.0, true)
		for i in range(40):
			await process_frame
		await _shot("yard_night", Vector3(10, 9, 40), Vector3(34, 0, 14))
		await _shot("top_night", Vector3(32, 70, 52), Vector3(32, 0, 21), 50.0)
	quit(0)


func _shot(n: String, pos: Vector3, target: Vector3, fov := 55.0) -> void:
	_cam.fov = fov
	_cam.global_transform = Transform3D(Basis(), pos).looking_at(target, Vector3.UP)
	for i in range(12):
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var path := ProjectSettings.globalize_path("res://docs/captures/a1_%s.png" % n)
	img.save_png(path)
	print("captured ", path)


## main.tscn과 같은 MX-22 낮 하늘(A0 a0_build_main.gd 값).
func _add_environment(parent: Node) -> void:
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-52, -35, 0)
	sun.light_color = Color("#fff1dc")
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 140.0
	parent.add_child(sun)
	var air := ProceduralSkyMaterial.new()
	air.sky_top_color = Color("#72a2ce")
	air.sky_horizon_color = Color("#d3e1df")
	air.ground_horizon_color = Color("#becbc3")
	air.ground_bottom_color = Color("#9aa193")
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
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	parent.add_child(we)
