extends SceneTree
## 실제 메인 씬에서 기록을 다시 돌려 일치율을 출력한다.
## godot --headless --path game --fixed-fps 60 --script res://tools/test_a5_resim.gd -- <리플레이 경로> [--correct]

const Verifier = preload("res://scripts/replay/resim_verifier.gd")
const MAIN_SCENE := "res://scenes/main.tscn"
const TARGET_RATE := 0.95


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		printerr("사용법: -- <리플레이 경로> [--correct]")
		quit(1)
		return
	var io := ReplayIO.new()
	var replay := io.read(args[0])
	if replay.is_empty():
		printerr(io.error)
		quit(1)
		return
	var header: Dictionary = replay["header"]
	var config := root.get_node("GameConfig")
	config.set("seed", int(header["seed"]))
	config.set("scenario_id", str(header["scenario_id"]))
	config.call("set_difficulty", str(header["difficulty"]))
	var main := (load(MAIN_SCENE) as PackedScene).instantiate()
	var verifier := Verifier.new()
	verifier.correct_motion = "--correct" in args
	main.add_child(verifier)
	root.add_child(main)
	current_scene = main
	set_auto_accept_quit(false)
	verifier.completed.connect(_report)
	if not verifier.start(replay):
		printerr(verifier.error)
		quit(1)


func _report(result: Dictionary) -> void:
	print("[test_a5_resim] %d/%d (%.2f%%), corrections=%d" % [
		result["matched"], result["checked"], 100.0 * result["match_rate"], result["correction_count"],
	])
	for mismatch in (result["mismatches"] as Array).slice(0, 3):
		print("  tick %d: %s" % [mismatch["tick"], JSON.stringify(mismatch["field_diffs"])])
	quit(0 if result["match_rate"] >= TARGET_RATE else 1)
