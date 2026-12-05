extends SceneTree
## G0 기반 완료 검사(A0-08). autoload·계약·플레이스홀더 API·main.tscn 120틱 진행을 확인한다.
## godot --headless --path game --fixed-fps 60 --script res://tools/test_a0_boot.gd

const AUTOLOADS := ["SimClock", "EventBus", "GameConfig", "NightCycle"]
const PLACEHOLDER := "res://assets/forklift_placeholder/forklift_placeholder.tscn"
const MAIN := "res://scenes/main.tscn"
const MARKERS := ["EyePoint", "ForkTip", "MastHinge", "ForkHook_L", "ForkHook_R",
	"HeadlampMount_L", "HeadlampMount_R", "BeaconMount", "ExhaustOutlet"]
const ACTIONS := ["steer_left", "steer_right", "throttle", "brake", "key_toggle", "key_start",
	"dir_forward", "dir_neutral", "dir_reverse", "gear_1", "gear_2", "gear_3", "parking_brake", "lift_up", "lift_down",
	"tilt_back", "tilt_forward", "shift_left", "shift_right", "horn", "headlamps", "beacon",
	"seat_belt", "phone_dismiss", "camera_toggle", "look_drag", "pause", "replay_toggle_play", "debug_night"]

var failures: PackedStringArray = []


func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok  ", what)
	else:
		failures.append(what)
		printerr("  FAIL ", what)


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	print("[test_a0_boot]")
	for a in AUTOLOADS:
		check(root.has_node(a), "autoload " + a)
	check_project()
	check_contracts()
	check_event_bus()
	check_game_config()
	await check_placeholder()
	await check_main()
	if failures.is_empty():
		print("[test_a0_boot] PASS")
		quit(0)
	else:
		printerr("[test_a0_boot] FAIL %d: %s" % [failures.size(), ", ".join(failures)])
		quit(1)


func check_project() -> void:
	check(ProjectSettings.get_setting("physics/3d/physics_engine") == "Jolt Physics", "physics engine Jolt")
	check(int(ProjectSettings.get_setting("physics/common/physics_ticks_per_second")) == 60, "physics 60 Hz")
	check(ProjectSettings.get_setting("layer_names/3d_physics/layer_10") == "Hazard Sensors", "layer 10 name")
	check(ProjectSettings.get_setting("layer_names/3d_physics/layer_7") == "Drive Surface", "layer 7 name")
	var missing: Array = []
	for a in ACTIONS:
		if not InputMap.has_action(a) or InputMap.action_get_events(a).is_empty():
			missing.append(a)
	check(missing.is_empty(), "input actions (missing: %s)" % [missing])


func check_contracts() -> void:
	var input := Contracts.InputState.new()
	var d := input.to_dict()
	check(d.size() == 16, "InputState.to_dict() has 16 keys (got %d)" % d.size())
	input.steer = 0.5
	input.direction = 1
	input.gear = 1
	input.look = Vector2(1, 2)
	var back := Contracts.InputState.from_dict(input.to_dict())
	check(back.equals(input), "InputState round trip")
	var delta := input.diff(Contracts.InputState.new())
	check(delta.size() == 4 and delta.has("steer") and delta.has("look") and delta["gear"] == 1, "InputState.diff delta keys")
	check(Contracts.InputState.from_dict({}).gear == Contracts.MAX_GEAR, "legacy input defaults to third gear")
	var vs := Contracts.VehicleState.new()
	vs.transform = Transform3D(Basis(Vector3.UP, 0.7), Vector3(1, 2, 3))
	vs.speed_kmh = -4.5
	vs.gear = 1
	vs.load_id = "pallet_03"
	vs.engine_rpm = 1200.0
	vs.looking_back = true
	var vd := vs.to_dict()
	check(vd.has("pos") and vd.has("rot") and (vd["rot"] as Array).size() == 4, "VehicleState pos/rot")
	check(vd.size() == 31, "VehicleState.to_dict() has 31 keys (got %d)" % vd.size())
	var vs2 := Contracts.VehicleState.from_dict(JSON.parse_string(JSON.stringify(vd)))
	check(vs2.transform.origin.is_equal_approx(vs.transform.origin) and vs2.load_id == "pallet_03" and is_equal_approx(vs2.speed_kmh, -4.5), "VehicleState JSON round trip")
	check(vs2.gear == 1, "VehicleState gear round trip")
	vd.erase("looking_back")
	vd.erase("engine_rpm")
	check(vs2.looking_back and not Contracts.VehicleState.from_dict(vd).looking_back, "VehicleState rear view round trip and legacy default")
	check(is_equal_approx(vs2.engine_rpm, vs.engine_rpm) and is_zero_approx(Contracts.VehicleState.from_dict(vd).engine_rpm),
		"VehicleState engine RPM round trip and legacy default")
	check(Contracts.quantize_vec3(Vector3(1.0004, 0, 0)) == Contracts.quantize_vec3(Vector3(1.0, 0, 0)), "quantize 0.4 mm same")
	check(Contracts.quantize_vec3(Vector3(1.002, 0, 0)) != Contracts.quantize_vec3(Vector3(1.0, 0, 0)), "quantize 2 mm differs")
	var q := Quaternion(Vector3.UP, 0.3)
	check(Contracts.quantize_quat(q) == Contracts.quantize_quat(-q), "quantize_quat sign canonical")
	check(Contracts.LAYER_SENSOR == 512 and Contracts.LAYER_DRIVE == 64, "layer bits")
	check(Contracts.ZONE_IDS.size() == 10, "zone ids")


func check_event_bus() -> void:
	var bus := root.get_node("EventBus")
	for s in Contracts.EVENT_SIGNALS:
		check(bus.has_signal(s), "EventBus signal " + s)
	var got: Array = []
	bus.collision.connect(func(e: Dictionary) -> void: got.append(e))
	var sent: Dictionary = bus.emit_event(&"collision", {"other_id": "npc_01", "kind": "npc", "impulse": 1.0, "speed_kmh": 5.0})
	check(got.size() == 1 and got[0].has("tick") and got[0].has("t"), "emit_event fills tick/t")
	check(bus.event_log.size() >= 1 and bus.event_log[-1]["signal"] == "collision" and sent["other_id"] == "npc_01", "event_log records signal")


func check_game_config() -> void:
	var gc := root.get_node("GameConfig")
	gc.set_difficulty("hard")
	check(gc.get_param("hud") == "none" and is_equal_approx(gc.get_param("rule_multiplier"), 1.5), "GameConfig hard params")
	gc.set_difficulty("normal")
	check(gc.get_param("camera") == "first_person", "GameConfig normal params")
	check(gc.get_param("no_such_key", 7) == 7, "GameConfig default")


func check_placeholder() -> void:
	var rig: Node3D = (load(PLACEHOLDER) as PackedScene).instantiate()
	root.add_child(rig)
	await process_frame
	for m in MARKERS:
		check(rig.socket("", m) != null, "placeholder marker " + m)
	rig.pose_controls(0.3, 0.5, 0.0, 1, 1, false, 0.2, 0.1, 0.0, true)
	rig.pose_wheels(1.0, 2.0)
	rig.pose_door(0.5)
	rig.install_side_shift(true)
	rig.pose_lights(true, 1.0, true, 1.5)
	var tip: Node3D = rig.socket("", "ForkTip")
	rig.pose_mechanisms(0.0, 0.0, 0.0)
	var low: float = tip.global_position.y
	rig.pose_mechanisms(1.0, 0.0, 1.0)
	var high: float = tip.global_position.y
	print("    fork tip height: lift0 %.3f m, lift1 %.3f m" % [low, high])
	check(low < 0.2 and low > 0.0, "fork tip near ground at lift 0")
	check(absf(high - low - 1.5) < 0.01, "lift 0->1 raises fork 1.5 m")
	var mount := rig.get_node("MastHinge/OuterMast/InnerMast/Carriage/ForkMount") as Node3D
	check(is_equal_approx(mount.position.x, 0.12), "side shift moves fork mount")
	var rl := rig.get_node("RearWheelL") as Node3D
	check(absf(rl.rotation.y) > 0.3, "rear wheel steers")
	rig.pose_mechanisms(0.0, 1.0, 0.0)
	var mast_top := rig.get_node("MastHinge/OuterMast/Crossbar") as Node3D
	check(mast_top.global_position.z < rig.get_node("MastHinge").global_position.z, "tilt +1 leans mast back (-Z)")
	var beam := rig.get_node("CabFrame/HeadlampMount_L/Beam") as SpotLight3D
	check(beam.light_energy > 0.0 and (-beam.global_transform.basis.z).z > 0.5, "headlamp on and pointing +Z")
	rig.queue_free()
	await process_frame


func check_main() -> void:
	var main: Node = (load(MAIN) as PackedScene).instantiate()
	root.add_child(main)
	current_scene = main
	for n in ["World", "Forklift", "Forklift/Visual", "Npcs", "Directors/HazardDirector", "Directors/Shift", "Directors/Recorder", "CameraRig", "Hud", "Sun", "WorldEnvironment"]:
		check(main.has_node(n), "main has " + n)
	check(main.get_forklift() != null, "group forklift resolves")
	var clock := root.get_node("SimClock")
	var start: int = clock.tick
	var counted := [0]
	clock.ticked.connect(func(_t: int) -> void: counted[0] += 1)
	for i in range(120):
		await physics_frame
	await process_frame
	print("    SimClock.tick = %d (start %d), ticked signals %d" % [clock.tick, start, counted[0]])
	check(clock.tick - start == 120 and start == 0, "main.tscn 120 ticks -> SimClock.tick == 120")
	check(counted[0] == 120, "ticked emitted 120 times")
	main.queue_free()
