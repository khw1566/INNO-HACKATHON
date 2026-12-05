extends SceneTree
## A2 인터록 표 검사(A2-02). evaluate() 순수 함수를 조합 표로 확인한다.
## godot --headless --path game --fixed-fps 60 --script res://tools/test_a2_interlock.gd

const Interlock := preload("res://scripts/vehicle/interlock.gd")

const OFF := 0
const ON := 1
const START := 2
const R := -1
const N := 0
const F := 1

# [이름, key, dir, park, belt, seated, speed, was_running, prev_dir, tipped,
#  기대 running, 기대 drive, 기대 hyd, 기대 reason, 기대 active_dir]
const CASES := [
	["시동 정상", START, N, true, true, true, 0.0, false, N, false, true, false, true, "neutral", N],
	["시동: 셀렉터 F", START, F, true, true, true, 0.0, false, N, false, false, false, false, "no_engine", F],
	["시동: 주차 해제", START, N, false, true, true, 0.0, false, N, false, false, false, false, "no_engine", N],
	["시동: 미착석", START, N, true, true, false, 0.0, false, N, false, false, false, false, "not_seated", N],
	["키 ON만으로는 시동 안 됨", ON, N, true, true, true, 0.0, false, N, false, false, false, false, "no_engine", N],
	["키 OFF는 엔진 정지", OFF, N, true, true, true, 0.0, true, N, false, false, false, false, "no_engine", N],
	["시동 유지(키 ON)", ON, N, true, true, true, 0.0, true, N, false, true, false, true, "neutral", N],
	["구동 정상 전진", ON, F, false, true, true, 0.0, true, N, false, true, true, true, "", F],
	["구동 정상 후진", ON, R, false, true, true, 0.0, true, N, false, true, true, true, "", R],
	["구동: 벨트 미착용", ON, F, false, false, true, 0.0, true, N, false, true, false, true, "seat_belt", F],
	["구동: 주차 체결", ON, F, true, true, true, 0.0, true, N, false, true, false, true, "parking_brake", F],
	["구동: 중립", ON, N, false, true, true, 0.0, true, N, false, true, false, true, "neutral", N],
	["구동: 엔진 꺼짐", ON, F, false, true, true, 0.0, false, N, false, false, false, false, "no_engine", F],
	["구동: 미착석", ON, F, false, true, false, 0.0, true, N, false, true, false, false, "not_seated", F],
	["주행 중 F→R 보류", ON, R, false, true, true, 5.0, true, F, false, true, false, true, "direction_change_moving", F],
	["주행 중 R→F 보류", ON, F, false, true, true, -3.0, true, R, false, true, false, true, "direction_change_moving", R],
	["정지 후 F→R 허용", ON, R, false, true, true, 0.3, true, F, false, true, true, true, "", R],
	["주행 중 같은 방향 유지", ON, F, false, true, true, 8.0, true, F, false, true, true, true, "", F],
	["주행 중 중립 즉시", ON, N, false, true, true, 8.0, true, F, false, true, false, true, "neutral", N],
	["중립 관성 전진 중 R 보류", ON, R, false, true, true, 4.0, true, N, false, true, false, true, "direction_change_moving", N],
	["중립 관성 전진 중 F 허용", ON, F, false, true, true, 4.0, true, N, false, true, true, true, "", F],
	["시동 중 START 재입력 무해", START, F, false, true, true, 2.0, true, F, false, true, true, true, "", F],
	["전도 후 구동·유압 차단", ON, F, false, true, true, 0.0, true, F, true, true, false, false, "tipped_over", F],
	["벨트 미착용 + 주차: 벨트 우선", ON, F, true, false, true, 0.0, true, N, false, true, false, true, "seat_belt", F],
]

var failures: PackedStringArray = []


func _initialize() -> void:
	print("[test_a2_interlock] %d cases" % CASES.size())
	for c in CASES:
		var r: Dictionary = Interlock.evaluate(c[1], c[2], c[3], c[4], c[5], c[6], c[7], c[8], c[9])
		var ok: bool = r["engine_running"] == c[10] and r["drive_allowed"] == c[11] \
			and r["hydraulics_allowed"] == c[12] and r["reason"] == c[13] and r["active_direction"] == c[14]
		if ok:
			print("  ok  ", c[0])
		else:
			failures.append(c[0])
			printerr("  FAIL %s -> %s" % [c[0], r])
	# 시동 실패 사유
	var sf: Dictionary = Interlock.evaluate(START, F, true, true, true, 0.0, false, N)
	_check(sf["start_failed"] == "neutral", "시동 실패 사유 neutral")
	sf = Interlock.evaluate(START, N, false, true, true, 0.0, false, N)
	_check(sf["start_failed"] == "parking_brake", "시동 실패 사유 parking_brake")
	# 노드 상태 유지: START → ON 후에도 엔진 유지
	var node: Node = Interlock.new()
	var inp := Contracts.InputState.new()
	inp.key_state = START
	inp.parking_brake = true
	node.update(inp, true, 0.0)
	inp.key_state = ON
	node.update(inp, true, 0.0)
	_check(node.engine_running, "노드: START 후 ON에서 엔진 유지")
	node.free()
	if failures.is_empty():
		print("[test_a2_interlock] PASS")
		quit(0)
	else:
		printerr("[test_a2_interlock] FAIL %d: %s" % [failures.size(), ", ".join(failures)])
		quit(1)


func _check(ok: bool, what: String) -> void:
	if ok:
		print("  ok  ", what)
	else:
		failures.append(what)
		printerr("  FAIL ", what)
