extends RefCounted
## A5 검사 공용: main.tscn 조립(녹화기 부착, 컨트롤러가 없으면 대역 차량), 자동 입력 주입 노드.

const MAIN := "res://scenes/main.tscn"
const MOCK := "res://tools/test_a5_mock_vehicle.gd"
const DIR := "user://a5_test"
const RECORD_COPY := "user://a5_test/record_latest.json"


## 자동 입력을 SimClock 틱마다 차량에 넣는 노드(SimClock 다음, 차량 이전에 실행).
class AutoDriver:
	extends Node
	var vehicle: Node
	var source: Callable  # func(tick:int) -> Contracts.InputState

	func _init() -> void:
		process_physics_priority = -500

	func _physics_process(_d: float) -> void:
		if vehicle and vehicle.has_method("set_input_override") and source.is_valid():
			vehicle.call("set_input_override", source.call(get_node("/root/SimClock").tick))


## main.tscn을 띄울 준비. 반환 {main, recorder, vehicle, mocked}. 트리에 넣는 건 호출자.
static func build_main(with_recorder := true) -> Dictionary:
	var main: Node = (load(MAIN) as PackedScene).instantiate()
	var vehicle: Node = main.get_node("Forklift")
	var mocked := false
	if not vehicle.has_method("get_state"):
		vehicle.set_script(load(MOCK))
		mocked = true
	var rec: ReplayRecorder = null
	if with_recorder:
		var slot := main.get_node("Directors/Recorder")
		if slot is ReplayRecorder:
			rec = slot
		else:
			rec = ReplayRecorder.new()
			rec.name = "ReplayRecorder"
			slot.add_child(rec)
		rec.replay_dir = DIR.path_join("replays")
	return {"main": main, "recorder": rec, "vehicle": vehicle, "mocked": mocked}


static func auto_input(tick: int) -> Contracts.InputState:
	return (load(MOCK) as GDScript).call("auto_input", tick)
