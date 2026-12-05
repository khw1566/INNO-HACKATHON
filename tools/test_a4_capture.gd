extends SceneTree
## godot --path game --resolution 1440x810 --script res://tools/test_a4_capture.gd


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var flow := root.get_node("SceneFlow")
	var config := root.get_node("GameConfig")
	var night := root.get_node("NightCycle")
	var resolution := "%dx%d" % [root.size.x, root.size.y]
	var base := "res://docs/captures" if resolution == "1440x810" else "user://a4-captures/" + resolution
	DirAccess.make_dir_recursive_absolute(base)
	flow.to_lobby()
	await scene_changed
	await capture(base, "a4_lobby")
	night.set_night(0.0, true)
	change_scene_to_file("res://scenes/test/test_a4_hud.tscn")
	await scene_changed
	for difficulty in ["easy", "normal", "hard"]:
		config.set_difficulty(difficulty)
		var hud := current_scene.get_node("Hud")
		hud.mission_peek = difficulty == "hard"
		await capture(base, "a4_hud_" + difficulty)
	flow.open_sample_results()
	await scene_changed
	await capture(base, "a4_results")
	flow.open_replay("", 96 * Contracts.PHYSICS_HZ)
	await scene_changed
	await capture(base, "a4_replay")
	quit()


func capture(base: String, name: String) -> void:
	for _i in range(5):
		await RenderingServer.frame_post_draw
	var path := base.path_join(name + ".png")
	var result := root.get_texture().get_image().save_png(path)
	print("capture ", ProjectSettings.globalize_path(path), " ", error_string(result))
