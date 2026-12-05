extends Node
## 씬 전환 일원화(autoload "SceneFlow" 예정, A0 문서 4.1). 로비 → 메인 → 결과 → 리플레이 → 로비.
## 결과 데이터 보관: last_replay_path, last_report, last_feedback (+ last_reward, replay_start_tick).
## autoload가 아직 없으면 SceneFlow.get_flow(tree)로 임시 인스턴스를 얻는다.

signal scene_changing(path: String)

const LOBBY := "res://scenes/lobby.tscn"
const MAIN := "res://scenes/main.tscn"
const RESULTS := "res://scenes/results.tscn"
const REPLAY := "res://scenes/replay_viewer.tscn"
const REPLAY_DIR := "user://replays"

var last_replay_path: String = ""
var last_report: Dictionary = {}
var last_feedback: Dictionary = {}
## A6 보상 결과(cash, xp, tier 등). 결과 화면 "보상 받기"에 표시.
var last_reward: Dictionary = {}
## 리플레이 뷰어를 열 때 처음 이동할 틱(-1 = 처음부터).
var replay_start_tick: int = -1
## 리플레이 뷰어의 "돌아가기"가 갈 곳(results 또는 lobby).
var replay_return: String = "lobby"
## 마지막 전환 요청 경로(헤드리스 검사용). dry_run이면 실제로 씬을 바꾸지 않는다.
var last_request: String = ""
var dry_run: bool = false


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
	last_replay_path = ""
	last_report = {}
	last_feedback = {}
	last_reward = {}
	replay_start_tick = -1
	_change(MAIN)


## A6 Shift.end()가 호출. 결과 화면으로 넘어간다.
func end_shift(replay_path: String, report: Dictionary, feedback: Dictionary = {}, reward: Dictionary = {}) -> void:
	last_replay_path = replay_path
	last_report = report
	last_feedback = feedback
	last_reward = reward
	open_results()


func open_results() -> void:
	_change(RESULTS)


## path가 비면 last_replay_path. start_tick >= 0이면 그 틱부터.
func open_replay(path: String = "", start_tick: int = -1, return_to: String = "results") -> void:
	if path != "":
		last_replay_path = path
	replay_start_tick = start_tick
	replay_return = return_to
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


## 리플레이 파일의 header만. 앞부분 64 KiB에서 "header" 객체를 잘라 읽고, 실패하면 전체를 파싱한다.
static func read_replay_header(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var head := f.get_buffer(mini(65536, f.get_length())).get_string_from_utf8()
	var at := head.find("\"header\"")
	if at >= 0:
		var start := head.find("{", at)
		var depth := 0
		for i in range(start, head.length()):
			var ch := head[i]
			if ch == "{":
				depth += 1
			elif ch == "}":
				depth -= 1
				if depth == 0:
					var parsed: Variant = JSON.parse_string(head.substr(start, i - start + 1))
					if parsed is Dictionary:
						return parsed
					break
	f.seek(0)
	var all: Variant = JSON.parse_string(f.get_as_text())
	if all is Dictionary and all.get("schema", "") == Contracts.REPLAY_SCHEMA and all.get("header") is Dictionary:
		return all["header"]
	return {}
