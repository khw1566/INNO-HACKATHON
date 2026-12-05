extends "res://tools/test_a1_vehicle_route.gd"
## 로비에서 데모를 시작해 실차로 화물 1개를 적재하고 결과·저장·리플레이를 확인한다.
## -- --drums로 800 kg 드럼 화물 적재도 같은 흐름으로 검사한다.

const Progress := preload("res://scripts/mission/shift_progress.gd")
const TEST_DIR := "user://a6_test/shifts"


func _run() -> void:
	var test_drums := "--drums" in OS.get_cmdline_user_args()
	var cargo_id := "c01" if test_drums else "c03"
	var cargo_type := "drums" if test_drums else "boxes"
	var test_dir := TEST_DIR.path_join(cargo_type)
	var progress_path := test_dir.path_join("progress.save")
	var flow := root.get_node("SceneFlow")
	var config := root.get_node("GameConfig")
	var bus := root.get_node("EventBus")
	config.scenario_id = "demo_short"
	config.set_difficulty("normal")
	flow.start_shift()
	await scene_changed
	var main := current_scene
	var shift := main.get_node("Directors/Shift")
	var recorder := main.get_node("Directors/Recorder") as ReplayRecorder
	var hud := main.get_node("Hud")
	_vehicle = main.get_node("Forklift")
	_map = main.get_node("World/FactoryMap")
	recorder.replay_dir = test_dir
	shift.progress_path = progress_path
	await _steps(2)
	_check(shift.running and recorder.recording and not get_nodes_in_group(Contracts.GROUP_NPC).is_empty(),
		"기본 시프트 경로에 NPC와 녹화가 연결됨")
	_check(shift.get_hud_data()["progress"] == [0, 2], "데모 운반 주문 2개")
	# A1의 검증된 적재 접근 자세로 시프트에 배정된 화물을 옮긴다.
	var pallet: RigidBody3D
	for candidate: RigidBody3D in get_nodes_in_group(Contracts.GROUP_CARGO):
		if candidate.get_meta("cargo_id") == cargo_id and candidate.get_meta("cargo_type") == cargo_type:
			pallet = candidate
			break
	var slot: Marker3D
	for marker: Marker3D in _map.get_slots("truck_bay"):
		if marker.get_meta("slot_id") == "truck_n2":
			slot = marker
			break
	if pallet == null or slot == null:
		printerr("검사용 팔레트나 트럭 슬롯이 없습니다.")
		quit(1)
		return
	var origin := Vector3(slot.global_position.x, 0.0, 24.0)
	pallet.global_transform = Transform3D(Basis.IDENTITY, origin + Vector3.UP * 0.005)
	pallet.linear_velocity = Vector3.ZERO
	pallet.angular_velocity = Vector3.ZERO
	_vehicle.reset_to(Transform3D(Basis.IDENTITY, origin - Vector3.BACK * 4.0))
	_input.seat_belt = true
	_input.parking_brake = true
	_vehicle.set_input_override(_input)
	await _steps(60)
	_input.key_state = Contracts.KEY_START
	await _steps(2)
	_input.key_state = Contracts.KEY_ON
	_input.parking_brake = false
	_input.direction = 1
	var approached := await _drive_to(origin - Vector3.BACK * 1.4, Vector3.BACK, 0.35)
	_input.lift = 1.0
	for tick in 300:
		await physics_frame
		var state: Contracts.VehicleState = _vehicle.get_state()
		if not state.load_attached:
			continue
		if test_drums:
			# 무거운 화물은 마스트를 뒤로 기울이고 리프트를 끝까지 올려 적재함 턱을 넘긴다.
			_input.tilt = 0.55
		if state.lift >= 0.999 or (not test_drums and pallet.position.y > slot.global_position.y + 0.09):
			break
	_input.lift = 0.0
	_input.tilt = 0.0
	var raised: bool = _vehicle.get_state().load_attached
	_check(approached and raised, "배정 화물을 실제 포크로 들어 올림")
	if not raised:
		quit(1)
		return
	var target := slot.global_position - (pallet.global_position - _vehicle.global_position)
	# 드럼은 제동 중 더 멀리 움직이므로 슬롯 앞에서 감속한다.
	if test_drums:
		target -= Vector3.BACK * 0.20
	await _drive_to(target, Vector3.BACK, 0.28 if test_drums else 0.5)
	_input.lift = -1.0
	await _steps(85)
	_input.lift = 0.0
	var slot_error := pallet.global_position - slot.global_position
	var delivered: bool = not _vehicle.get_state().load_attached and absf(slot_error.y) < 0.03 \
		and Vector2(slot_error.x, slot_error.z).length() < 0.20 and shift.get_hud_data()["progress"] == [1, 2]
	_check(delivered, "%s 실제 트럭 적재가 주문 1건으로 집계됨 (슬롯 오차 %s)" % [cargo_type, slot_error])
	if not delivered:
		quit(1)
		return
	bus.emit_event(&"load_event", {"kind": "delivered", "load_id": cargo_id, "slot_id": "truck_n2", "zone_id": "truck_bay"})
	_check(shift.get_hud_data()["progress"] == [1, 2], "같은 화물은 중복 집계하지 않음")
	_check(recorder.events.any(func(event: Dictionary) -> bool:
		return event["signal"] == "hazard_started" and event.get("type") == "pedestrian_cross"),
		"실제 데모 보행자 이벤트가 녹화됨")

	# 전화 UI 응답으로 판정 지점을 만든 뒤, 일시정지 메뉴를 통해 결과 화면으로 이동한다.
	bus.emit_event(&"phone_event", {"id": "a6_check", "state": "ring", "meta": {"caller": "검사"}})
	hud.answer_phone()
	await _steps(8)
	_check(recorder.events.any(func(event: Dictionary) -> bool:
		return event["signal"] == "violation" and event.get("rule_id") == "R05"), "전화 응답이 실시간 위반 알림을 생성함")
	hud.pause_menu.open()
	hud.pause_menu.confirm("finish")
	hud.pause_menu.leave()
	await scene_changed
	_check(current_scene.scene_file_path == flow.RESULTS and not flow.sample_review, "실제 시프트 결과 화면")
	var replay_path: String = flow.last_replay_path
	var replay := ReplayIO.new().read(replay_path)
	var report: Dictionary = flow.last_report
	var saved_progress := Progress.load_data(progress_path)
	var base := replay_path.trim_suffix(".json")
	_check(not replay.is_empty() and FileAccess.file_exists(base + ".report.json")
		and FileAccess.file_exists(base + ".feedback.json"), "체크섬 리플레이·보고서·피드백 저장")
	_check(int(report["metrics"]["loads_delivered"]) == 1 and saved_progress["cash"] > 0
		and saved_progress["xp"] >= 10 and saved_progress["cash"] == flow.last_reward["cash"], "보상 저장 및 읽기")
	_check(flow.last_feedback.get("offline", false), "오프라인 피드백 표시")
	var index := report["violations"].find_custom(func(item: Dictionary) -> bool: return item["rule_id"] == "R05") as int
	_check(index >= 0, "결과 보고서에 R05 포함")
	if index >= 0:
		current_scene.violation_list.select(index)
		current_scene.open_violation()
		await scene_changed
		var target_tick := maxi(0, int(report["violations"][index]["tick"]) - 5 * Contracts.PHYSICS_HZ)
		_check(current_scene.scene_file_path == flow.REPLAY and current_scene.available
			and current_scene.player.current_tick == target_tick, "실제 녹화에서 위반 5초 전으로 이동")
	print("[test_a6_shift] ", "PASS" if _failures.is_empty() else "FAIL")
	quit(0 if _failures.is_empty() else 1)
