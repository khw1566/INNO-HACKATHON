extends SceneTree
## A7 C파트 환경 이벤트 표시 캡처(렌더링 필요, --headless 금지). 결과: docs/captures/a7c_<name>.png
## godot --path game --script res://tools/test_a7c_capture.gd

const Visuals := preload("res://scripts/environment/env_visuals.gd")


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	current_scene = main
	for i in 30:
		await process_frame
	var forklift := get_first_node_in_group(Contracts.GROUP_FORKLIFT) as Node3D
	var director: Node = load("res://scripts/environment/environment_director.gd").new()
	main.add_child(director)
	director.start_event({"id": "cap_e06", "event_id": "E06"})
	director.start_event({"id": "cap_e07", "event_id": "E07"})
	var cam := Camera3D.new()
	cam.fov = 60.0
	main.add_child(cam)
	cam.current = true
	if forklift and forklift.has_method("reset_to"):
		forklift.reset_to(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(27.5, 0, 20)))
		if forklift.has_method("set_frozen"):
			forklift.set_frozen(true)
	var rig := forklift.get_node_or_null("Visual") if forklift else null
	if rig and rig.has_method("pose_mechanisms"):
		rig.pose_mechanisms(0.9, 0.0, 0.0)
	cam.global_transform = Transform3D(Basis(), Vector3(21, 4.0, 28)).looking_at(Vector3(30, 2.0, 18.5), Vector3.UP)
	await shot("power_line")
	Visuals.flash(director, Vector3(30.0, 3.0, 20.0), true)
	await shot("arc_flash", 3)
	cam.global_transform = Transform3D(Basis(), Vector3(39, 4.0, 27)).looking_at(Vector3(45.5, 0.5, 34.5), Vector3.UP)
	await shot("drum_vapor")
	Visuals.flash(director, Vector3(47.0, 0.6, 34.5), false)
	await shot("ignition", 3)
	director.stop_all("capture")
	director.start_event({"id": "cap_e08", "event_id": "E08", "params": {"worsen_s": 1.0, "hold_s": 60.0}})
	for i in 90:
		await physics_frame
	cam.global_transform = Transform3D(Basis(), Vector3(23.5, 2.6, 20)).looking_at(Vector3(27.5, 1.0, 20), Vector3.UP)
	await shot("fog_2m")
	quit(0)


func shot(n: String, frames := 10) -> void:
	for i in frames:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var path := ProjectSettings.globalize_path("res://docs/captures/a7c_%s.png" % n)
	img.save_png(path)
	print("captured ", path)
