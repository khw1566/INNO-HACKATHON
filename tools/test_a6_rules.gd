extends SceneTree
## 합성 리플레이를 저장하고 다시 읽어 R01~R10의 판정 분류와 병합을 검사한다.

const EngineRules := preload("res://scripts/rules/rule_engine.gd")
const Fixture := preload("res://tools/make_sample_replay.gd")
const EXPECTED := "res://data/samples/replay_sample.expected.json"


func _initialize() -> void:
	var io := ReplayIO.new()
	if io.write(Fixture.OUT, Fixture.make()) != OK:
		printerr(io.error)
		quit(1)
		return
	var replay := io.read(Fixture.OUT)
	if replay.is_empty():
		printerr(io.error)
		quit(1)
		return
	var report := EngineRules.evaluate(replay)
	var unmatched: Array = report["violations"].duplicate()
	var expected: Array = JSON.parse_string(FileAccess.get_file_as_string(EXPECTED))
	var errors := 0
	for item: Array in expected:
		var index := unmatched.find_custom(func(v: Dictionary) -> bool:
			return v["rule_id"] == item[0] and absf(v["t"] - item[1]) <= 2.0 and v["severity"] == item[2] \
				and v.get("check_id") == item[3] and v.get("judgment_type") == item[4])
		if index < 0:
			printerr("누락: ", item)
			errors += 1
		else:
			unmatched.remove_at(index)
	if not unmatched.is_empty():
		printerr("추가 위반: ", unmatched)
		errors += 1
	if "write-report-sample" in OS.get_cmdline_user_args() and errors == 0:
		if io.write("res://data/samples/report_sample.json", report) != OK:
			printerr(io.error)
			errors += 1
	print("[test_a6_rules] %d건 검증, %d점 %s" % [expected.size(), report["score"], report["grade"]])
	quit(0 if errors == 0 else 1)
