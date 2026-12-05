extends SceneTree
## godot --headless --path game --fixed-fps 60 --script res://tools/test_a4_results.gd

var failures: PackedStringArray = []


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var flow := root.get_node("SceneFlow")
	var config := root.get_node("GameConfig")
	var clock := root.get_node("SimClock")
	flow.to_lobby()
	var lobby := await scene_at(flow.LOBBY)
	if lobby == null:
		finish()
		return
	lobby.show_start()
	lobby.scenario.select(1)
	lobby.cards.get_buttons()[2].button_pressed = true
	lobby.start_shift()
	var main := await scene_at(flow.MAIN)
	if main == null:
		finish()
		return
	check(config.scenario_id == "night_shift_01" and config.difficulty == "hard", "lobby passes selected scenario and difficulty")
	check(config.seed == int(HazardScenarioLoader.load_all()["night_shift_01"]["seed"]), "shift uses the scenario seed")
	check(root.get_node("NightCycle").night_factor > 0.99, "night shift starts with night lighting")
	var hud := main.get_node("Hud")
	check(hud.vehicle == main.get_node("Forklift"), "HUD reads the shift vehicle")
	hud.pause_menu.open()
	check(paused and clock.paused, "pause stops scene and simulation clock")
	hud.pause_menu.resume()
	check(not paused and not clock.paused, "resume restarts scene and simulation clock")
	flow.to_lobby()
	lobby = await scene_at(flow.LOBBY)
	if lobby == null:
		finish()
		return
	lobby.show_library()
	flow.open_sample_results()
	var results := await scene_at(flow.RESULTS)
	if results == null:
		finish()
		return
	var expected: int = flow.last_report.get("violations", []).size()
	check(expected > 0 and results.violation_list.item_count == expected, "report violations appear in the list")
	check(results.timeline.markers.size() == expected, "timeline includes every report violation")
	flow.update_feedback({"pending": true})
	check(results.feedback_text.text == "분석 중…", "pending feedback is visible")
	flow.update_feedback({"ok": true, "summary": "피드백 예제", "improvements": []})
	check(results.feedback_text.text.contains("피드백 예제"), "late feedback updates results")
	results.violation_list.select(0)
	var target_tick := maxi(0, int(results.violations[0].tick) - 5 * Contracts.PHYSICS_HZ)
	results.open_violation()
	var replay := await scene_at(flow.REPLAY)
	if replay == null:
		finish()
		return
	check(replay.available and replay.player.current_tick == target_tick, "viewer starts five seconds before the selected violation")
	var recorded := ReplayProbe.state_from_snapshot(replay.player.interpolated_snapshot(target_tick)["forklift"])
	check(replay.vehicle.is_visible_in_tree()
		and replay.vehicle.global_position.is_equal_approx(recorded.transform.origin),
		"vehicle first appears at the selected recorded pose")
	check(replay.play_button.is_visible_in_tree(), "replay controls are visible on entry")
	check(replay.trail.trail_points().size() > 2, "viewer builds the recorded vehicle trail")
	replay.skip(5)
	check(replay.player.current_tick == target_tick + 5 * Contracts.PHYSICS_HZ and replay.warning.visible, "skip updates player and violation card")
	replay.set_camera_mode(1)
	check(replay.rig.mode == "fixed", "overhead camera tracks the vehicle")
	replay.set_camera_mode(3)
	check(replay.rig.mode == "free", "free camera delegates to the camera rig")
	replay.toggle_play()
	for _i in range(10):
		await process_frame
	check(replay.player.current_tick > target_tick + 5 * Contracts.PHYSICS_HZ, "play advances recorded ticks")
	flow.back_from_replay()
	if await scene_at(flow.RESULTS) != null:
		await verify_saved_recording(flow)
	finish()


func verify_saved_recording(flow: Node) -> void:
	var mock := load("res://scripts/ui/mock_data.gd") as Script
	var report: Dictionary = mock.report()
	var suffix := str(Time.get_ticks_usec())
	var directory := "user://replays"
	var file := directory.path_join("a4_test_%s.json" % suffix)
	var sidecar := file.trim_suffix(".json") + ".report.json"
	if ReplayIO.new().write(file, mock.replay(report)) != OK:
		check(false, "write recording fixture")
		return
	var stream := FileAccess.open(sidecar, FileAccess.WRITE)
	if stream:
		stream.store_string(JSON.stringify(report))
		stream.close()
	flow.to_lobby()
	var lobby := await scene_at(flow.LOBBY)
	if lobby:
		lobby.show_library()
		var found := false
		for i in lobby.list.item_count:
			if lobby.list.get_item_metadata(i) == file:
				check(lobby.list.get_item_text(i).contains("%d점" % report.score), "recording list displays the sidecar score")
				lobby.list.select(i)
				found = true
				break
		check(found, "saved recording is listed")
		if found:
			lobby.open_selected()
			var replay := await scene_at(flow.REPLAY)
			if replay:
				check(replay.available and replay.player.path == file, "opens a saved recording from the lobby")
				flow.back_from_replay()
				await scene_at(flow.LOBBY)
		flow.open_replay(file + ".missing", -1, "lobby")
		var unavailable := await scene_at(flow.REPLAY)
		if unavailable:
			check(not unavailable.available and not unavailable.vehicle.is_visible_in_tree(),
				"a missing recording does not display the uninitialized vehicle")
			check(not unavailable.status.text.is_empty() and unavailable.rig.mode == "fixed",
				"a missing recording shows an error and the factory overview")
			flow.back_from_replay()
			await scene_at(flow.LOBBY)
	DirAccess.remove_absolute(file)
	if FileAccess.file_exists(sidecar):
		DirAccess.remove_absolute(sidecar)


func scene_at(path: String) -> Node:
	for _i in range(20):
		await process_frame
		if current_scene and current_scene.scene_file_path == path:
			return current_scene
	check(false, "scene loaded: " + path)
	return null


func check(ok: bool, description: String) -> void:
	if ok:
		print("  ok  ", description)
	else:
		printerr("  FAIL  ", description)
		failures.append(description)


func finish() -> void:
	print("[test_a4_results] ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
