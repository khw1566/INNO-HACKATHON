extends SceneTree
## 브리지 없이 피드백을 요청하고 위반별 조언이 보고서 틱을 유지하는지 확인한다.

const Client := preload("res://scripts/feedback/feedback_client.gd")
const EngineRules := preload("res://scripts/rules/rule_engine.gd")
const Fixture := preload("res://tools/make_sample_replay.gd")


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var report := EngineRules.evaluate(Fixture.make())
	var client := Client.new()
	root.add_child(client)
	client.completed.connect(verify.bind(report), CONNECT_ONE_SHOT)
	client.ask(report, [])


func verify(feedback: Dictionary, report: Dictionary) -> void:
	var ok: bool = feedback.get("ok", false) and feedback.get("offline", false)
	var improvements: Array = feedback.get("improvements", [])
	ok = ok and not improvements.is_empty() and improvements.size() <= 5 and feedback.get("summary", "") != ""
	for item: Dictionary in improvements:
		ok = ok and report["violations"].any(func(v: Dictionary) -> bool:
			return v["rule_id"] == item["rule_id"] and int(v["tick"]) == item["tick"])
	print("[test_a6_feedback_offline] ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
