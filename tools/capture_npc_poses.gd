extends SceneTree
## NPC 덧입힘 자세 확인용 캡처(렌더링 필요, --headless 금지). 결과: docs/captures/npc_poses.png
## godot --path game --script res://tools/capture_npc_poses.gd

const Visual := preload("res://scripts/npc/npc_visual.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.75, 0.8, 0.85)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.6, 0.6, 0.6)
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.9, 0.6, 0)
	world.add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(30, 30)
	ground.mesh = pm
	world.add_child(ground)
	var fk := Node3D.new()
	fk.add_to_group(Contracts.GROUP_FORKLIFT)
	fk.position = Vector3(0, 0, 6)
	world.add_child(fk)
	var states := ["IDLE", "WORK", "STARTLED", "YIELD", "HIT"]
	var npcs := []
	for i in states.size():
		var holder := Node3D.new()
		holder.name = "npc_%d" % i
		holder.position = Vector3(-4.0 + i * 2.0, 0, 0)
		world.add_child(holder)
		var v := Node3D.new()
		v.set_script(Visual)
		holder.add_child(v)
		v.setup("worker")
		v.set_pose(states[i], false)
		if states[i] == "HIT":
			v.fall(Vector3(1, 0, 0), 3.0)
		npcs.append([v, states[i]])
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.global_transform = Transform3D(Basis(), Vector3(0, 1.5, 5.2)).looking_at(Vector3(0, 0.7, 0), Vector3.UP)
	cam.current = true
	for t in 60:
		for e in npcs:
			e[0].animate(1.0 / 60.0, e[1], 0.0)
		await physics_frame
	await _shot("npc_poses")
	cam.global_transform = Transform3D(Basis(), Vector3(7.5, 1.6, 2.0)).looking_at(Vector3(0, 0.6, 0), Vector3.UP)
	await _shot("npc_poses_side")
	quit(0)


func _shot(n: String) -> void:
	for i in range(8):
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var path := ProjectSettings.globalize_path("res://docs/captures/%s.png" % n)
	img.save_png(path)
	print("captured ", path)
