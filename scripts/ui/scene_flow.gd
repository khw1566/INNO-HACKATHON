extends Node
## 씬 전환 일원화. 로비 → 메인 → 결과 → 리플레이 → 로비.
## 결과 데이터 보관: last_replay_path, last_report, last_feedback (+ last_reward, replay_start_tick).
## autoload가 아직 없으면 SceneFlow.get_flow(tree)로 임시 인스턴스를 얻는다.

signal scene_changing(path: String)
signal feedback_changed

const Mock = preload("res://scripts/ui/mock_data.gd")
const FeedbackClient = preload("res://scripts/feedback/feedback_client.gd")
const ExcavatorSave = preload("res://excavator/scripts/site_save.gd")
const UiSound = preload("res://scripts/ui/ui_sound.gd")
const MISSION_CLEAR := "res://assets/audio/mission_clear.ogg"
const MISSION_OVER := "res://assets/audio/mission_over.ogg"

const LOBBY := "res://scenes/lobby.tscn"
const MAIN := "res://scenes/main.tscn"
const TUTORIAL := "res://scenes/forklift_tutorial.tscn"
const HARBOR := "res://scenes/harbor_exploration.tscn"
const EXCAVATOR := "res://excavator/scenes/site.tscn"
const RESULTS := "res://scenes/results.tscn"
const REPLAY := "res://scenes/replay_viewer.tscn"
const REPLAY_DIR := "user://replays"

var last_replay_path: String = ""
var last_report: Dictionary = {}
var last_feedback: Dictionary = {}
var sample_review := false
## A6 보상 결과(cash, xp, tier 등). 결과 화면 "보상 받기"에 표시.
var last_reward: Dictionary = {}
## 리플레이 뷰어를 열 때 처음 이동할 틱(-1 = 처음부터).
var replay_start_tick: int = -1
## 리플레이 뷰어의 "돌아가기"가 갈 곳(results 또는 lobby).
var replay_return: String = "lobby"
var replay_verification: Dictionary = {}
var tutorial_difficulty := "normal"
## 마지막 전환 요청 경로(헤드리스 검사용). dry_run이면 실제로 씬을 바꾸지 않는다.
var last_request: String = ""
var dry_run: bool = false


func _ready() -> void:
	if "--live-demo" in OS.get_cmdline_user_args():
		_start_live_demo.call_deferred()


func _start_live_demo() -> void:
	var demo: Node = load("res://scripts/ui/live_demo.gd").new()
	demo.name = "LiveDemo"
	add_child(demo)
	demo.start(self)


## autoload "SceneFlow"가 있으면 그것, 없으면 루트에 임시로 붙인다.
static func get_flow(tree: SceneTree) -> Node:
	var existing := tree.root.get_node_or_null("SceneFlow")
	if existing:
		return existing
	var flow: Node = load("res://scripts/ui/scene_flow.gd").new()
	flow.name = "SceneFlow"
	tree.root.add_child.call_deferred(flow)
	return flow


## 로비 시작 패널에서 GameConfig.difficulty·scenario_id를 정한 뒤 호출.
func start_shift() -> void:
	sample_review = false
	last_replay_path = ""
	last_report = {}
	last_feedback = {}
	last_reward = {}
	replay_start_tick = -1
	if not dry_run:
		var config := get_tree().root.get_node("GameConfig")
		var scenario: Dictionary = HazardScenarioLoader.load_all().get(config.scenario_id, {})
		config.seed = int(scenario.get("seed", config.seed))
		get_tree().root.get_node("NightCycle").set_night(1.0 if scenario.get("night", false) else 0.0, true)
	_change(MAIN)


func start_tutorial(difficulty := "normal") -> void:
	tutorial_difficulty = difficulty
	_change(TUTORIAL)


func start_harbor() -> void:
	if not dry_run:
		NightCycle.set_night(0.0, true)
	_change(HARBOR)


func start_excavator(snapshot: Dictionary = {}) -> void:
	if not dry_run:
		var tree := get_tree()
		if not snapshot.is_empty():
			tree.set_meta(ExcavatorSave.SCENE_META, snapshot)
		elif tree.has_meta(ExcavatorSave.SCENE_META):
			tree.remove_meta(ExcavatorSave.SCENE_META)
		get_node("/root/NightCycle").set_night(0.0, true)
	_change(EXCAVATOR)


## A6 Shift.end()가 호출. 결과 화면으로 넘어간다.
func end_shift(replay_path: String, report: Dictionary, feedback: Dictionary = {}, reward: Dictionary = {}) -> void:
	sample_review = false
	last_replay_path = replay_path
	last_report = report
	last_feedback = feedback
	last_reward = reward
	match report.get("end_reason", ""):
		"complete":
			UiSound.play_clip(self, load(MISSION_CLEAR), -3.0)
		"time", "tip_over":
			UiSound.play_clip(self, load(MISSION_OVER), -3.0)
	open_results()


func open_results() -> void:
	_change(RESULTS)


func open_sample_results() -> void:
	sample_review = true
	last_replay_path = ""
	last_report = Mock.load_report_sample()
	last_feedback = {}
	last_reward = {}
	open_results()


func update_feedback(feedback: Dictionary) -> void:
	last_feedback = feedback
	feedback_changed.emit()


func request_feedback(path: String, report: Dictionary, recent_grades: Array) -> void:
	if is_same(last_report, report):
		var pending := last_feedback.duplicate()
		pending["pending"] = true
		update_feedback(pending)
	var client := FeedbackClient.new()
	add_child(client)
	client.completed.connect(_save_feedback.bind(path, report), CONNECT_ONE_SHOT)
	client.ask(report, recent_grades)


func _save_feedback(feedback: Dictionary, path: String, report: Dictionary) -> void:
	if not feedback.get("offline", false) and not path.is_empty() and FileAccess.file_exists(path):
		var io := ReplayIO.new()
		if io.write(path.trim_suffix(".json") + ".feedback.json", feedback) != OK:
			push_warning("훈련 피드백을 저장하지 못했습니다.")
	if is_same(last_report, report):
		update_feedback(feedback)
		if last_request == RESULTS and feedback.get("ok", false) and not feedback.get("offline", false):
			UiSound.play_advice(self)


## path가 비면 last_replay_path. start_tick >= 0이면 그 틱부터.
func open_replay(path: String = "", start_tick: int = -1, return_to: String = "results", verification: Dictionary = {}) -> void:
	if path != "":
		last_replay_path = path
		if return_to in ["lobby", "history"]:
			sample_review = false
	replay_start_tick = start_tick
	replay_return = return_to
	replay_verification = verification
	_change(REPLAY)


func to_lobby() -> void:
	_change(LOBBY)


func back_from_replay() -> void:
	if replay_return == "results" and not last_report.is_empty():
		open_results()
	else:
		to_lobby()


func _change(path: String) -> void:
	last_request = path
	scene_changing.emit(path)
	if dry_run:
		return
	var tree := get_tree()
	if tree == null:
		return
	tree.paused = false
	var clock := tree.root.get_node_or_null("SimClock")
	if clock:
		clock.paused = false
	if not ResourceLoader.exists(path):
		push_warning("SceneFlow: scene missing %s" % path)
		return
	tree.change_scene_to_file.call_deferred(path)


## 리플레이 목록(A4-22): user://replays/*.json 헤더 + 같은 이름 .report.json 점수. 최신순.
static func list_replays(dir_path: String = REPLAY_DIR) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	for file in dir.get_files():
		if not file.ends_with(".json") or file.ends_with(".report.json") or file.ends_with(".feedback.json"):
			continue
		var path := dir_path.path_join(file)
		var header := read_replay_header(path)
		if header.is_empty():
			continue
		var entry := {"path": path, "file": file, "header": header,
			"started_at": str(header.get("started_at", "")), "scenario_id": str(header.get("scenario_id", "")),
			"difficulty": str(header.get("difficulty", "")), "score": -1, "grade": ""}
		var report_path := path.trim_suffix(".json") + ".report.json"
		if FileAccess.file_exists(report_path):
			var rep: Variant = JSON.parse_string(FileAccess.get_file_as_string(report_path))
			if rep is Dictionary:
				entry["score"] = int(rep.get("score", -1))
				entry["grade"] = str(rep.get("grade", ""))
		out.append(entry)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["started_at"] > b["started_at"] if a["started_at"] != b["started_at"] else a["file"] > b["file"])
	return out


## 현재 포맷은 헤더 두 줄만 읽는다. 초기 단일 줄 포맷은 A5 검사를 거쳐 불러온다.
static func read_replay_header(path: String) -> Dictionary:
	var io := ReplayIO.new()
	var header := io.read_header(path)
	if not header.is_empty():
		return header
	return io.read(path).get("header", {})
