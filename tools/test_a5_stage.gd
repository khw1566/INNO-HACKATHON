extends SceneTree
## A5 뷰어용 3D 씬 통합 검사. --capture를 사용하면 실제 렌더링을 캡처한다.

const STAGE := "res://scripts/replay/replay_stage.tscn"
const Common = preload("res://tools/test_a5_common.gd")
const CAPTURE := "res://docs/captures/a5_replay_trail.png"

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var capture := "--capture" in OS.get_cmdline_user_args()
	if capture and DisplayServer.get_name() == "headless":
		printerr("캡처에는 실제 렌더러가 필요합니다.")
		quit(1)
		return
	var io := ReplayIO.new()
	var replay := io.read(Common.RECORD_COPY)
	if replay.is_empty():
		printerr(io.error)
		quit(1)
		return
	var stage := (load(STAGE) as PackedScene).instantiate()
	root.add_child(stage)
	current_scene = stage
	await process_frame
	var player: ReplayPlayer = stage.player
	_check(player.load(Common.RECORD_COPY), "stage loads the recorded file")
	_check(stage.trail.trail_points().size() == player.snapshots.size(), "trail updates on load")
	var snap: Dictionary = player.snapshots[100]
	player.seek(int(snap["tick"]))
	var expected := ReplayProbe.state_from_snapshot(snap["forklift"])
	_check(stage.vehicle.global_position.distance_to(expected.transform.origin) < 0.001, "stage seeks to recorded vehicle position")
	_check(stage.camera_rig.mode == "follow", "A2 camera starts in follow mode")
	stage.set_camera_mode("first_person")
	_check(stage.camera_rig.mode == "first_person", "viewer can select driver camera")
	stage.set_camera_mode("follow")
	for cargo in get_nodes_in_group(Contracts.GROUP_CARGO):
		_check(cargo.freeze and cargo.collision_layer == 0, "replay cargo is frozen with collisions disabled")
	if capture:
		var camera_marker := Marker3D.new()
		stage.add_child(camera_marker)
		var focus: Vector3 = stage.vehicle.global_position
		camera_marker.look_at_from_position(focus + Vector3(4, 6, 7), focus)
		stage.set_camera_mode("fixed", camera_marker)
		await physics_frame
		await RenderingServer.frame_post_draw
		_check(root.get_texture().get_image().save_png(CAPTURE) == OK, "saved " + CAPTURE)

	replay.erase("chain_checksum")
	for recorded in replay["snapshots"]:
		recorded.erase("checksum")
	var first: Dictionary = replay["snapshots"][0]
	var second: Dictionary = replay["snapshots"][1]
	first["npcs"] = [{"id": "a5_stage_npc", "role": "guard", "pos": [25, 0, 16], "yaw": 0, "state": "idle"}]
	first["cargo"] = [{"id": "a5_stage_cargo", "pos": [25, 0.1, 18], "rot": [0, 0, 0, 1]}]
	replay["header"]["cargo_types"]["a5_stage_cargo"] = "empty"
	second["npcs"] = []
	second["cargo"] = []
	_check(player.load_data(replay), "stage accepts in-memory replay")
	var spawner := ReplayProbe.find_npc_spawner(self, stage)
	_check(spawner.call("get_npc", "a5_stage_npc") != null, "snapshot spawns the recorded NPC")
	var cargo := _find_cargo("a5_stage_cargo")
	_check(cargo != null and cargo.visible, "snapshot spawns cargo absent from the default map")
	player.seek(int(second["tick"]))
	_check(spawner.call("get_npc", "a5_stage_npc") == null, "seek despawns NPC absent from the snapshot")
	_check(cargo != null and not cargo.visible, "seek hides cargo absent from the snapshot")
	var governor := stage.get_node("PerfGovernor")
	governor.call("apply_quality", 0)
	var low := root.mesh_lod_threshold
	governor.call("apply_quality", 2)
	_check(root.mesh_lod_threshold < low, "low and high quality apply different mesh thresholds")
	var overlay: CanvasLayer = stage.get_node("PerfOverlay")
	var toggle := InputEventKey.new()
	toggle.physical_keycode = KEY_F9
	toggle.pressed = true
	Input.parse_input_event(toggle)
	await process_frame
	_check(overlay.visible, "F9 displays the overlay")
	overlay.call("set_overlay_visible", false)
	_check(not overlay.visible and not overlay.is_processing(), "hidden overlay stops sampling")
	print("[test_a5_stage] %s" % ("PASS" if _failures == 0 else "FAIL"))
	quit(0 if _failures == 0 else 1)


func _find_cargo(id: String) -> Node3D:
	for node in get_nodes_in_group(Contracts.GROUP_CARGO):
		if ReplayProbe.cargo_id(node) == id:
			return node as Node3D
	return null


func _check(condition: bool, message: String) -> void:
	if condition:
		print("  ok  " + message)
	else:
		_failures += 1
		printerr("  FAIL " + message)
