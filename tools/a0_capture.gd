extends SceneTree
## main.tscn 화면 캡처(렌더링 필요, --headless 금지). 결과: docs/captures/a0_<name>.png
## godot --path game --script res://tools/a0_capture.gd

func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	current_scene = main
	var rig := main.get_node("Forklift/Visual")
	for i in range(30):
		await process_frame
	rig.pose_mechanisms(0.45, 0.4, 0.0)
	rig.pose_wheels(0.6, 0.3)
	rig.pose_lights(true, 0.0, true, 0.0)
	await shot("main_placeholder")
	var cam := main.get_node("CameraRig/Camera3D") as Camera3D
	cam.global_transform = Transform3D(Basis(), Vector3(-3.6, 1.6, 3.4)).looking_at(Vector3(0, 0.9, 0.2), Vector3.UP)
	await shot("placeholder_front")
	quit(0)


func shot(n: String) -> void:
	for i in range(10):
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var path := ProjectSettings.globalize_path("res://docs/captures/a0_%s.png" % n)
	img.save_png(path)
	print("captured ", path)
