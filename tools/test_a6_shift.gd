extends "res://tools/test_a1_vehicle_route.gd"
## 로비에서 데모를 시작해 실차로 화물 1개를 적재하고 결과·저장·리플레이를 확인한다.
## -- --drums로 800 kg 드럼 화물 적재, -- --tip으로 전도와 결과 화면을 검사한다.

const Progress := preload("res://scripts/mission/shift_progress.gd")
const TEST_DIR := "user://a6_test/shifts"


func _run() -> void:
	var test_drums := "--drums" in OS.get_cmdline_user_args()
	var cargo_id := "c01" if test_drums else "c03"
	var cargo_type := "drums" if test_drums else "boxes"
	var test_rollover := "--tip" in OS.get_cmdline_user_args()
	var test_dir := TEST_DIR.path_join("rollover" if test_rollover else cargo_type)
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
	if test_rollover:
		await _check_rollover(main, shift, recorder, flow)
		print("[test_a6_shift --tip] ", "PASS" if _failures.is_empty() else "FAIL")
		quit(0 if _failures.is_empty() else 1)
		return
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
		return event["signal"] == "violation" and event.get("rule_id") == "R05" \
			and event.get("check_id") == "phone_answered" and event.get("judgment_type") == "active"),
		"전화 응답이 실시간 능동판정으로 녹화됨")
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
		var saved_report := ReplayIO.read_report(replay_path)
		_check(saved_report["violations"][index].get("judgment_type") == "active" \
			and current_scene.violation_list.get_item_text(index).contains("[능동]"),
			"저장된 보고서에 판정 유형을 기록하고 결과 화면에 표시함")
		current_scene.violation_list.select(index)
		current_scene.open_violation()
		await scene_changed
		var target_tick := maxi(0, int(report["violations"][index]["tick"]) - 5 * Contracts.PHYSICS_HZ)
		_check(current_scene.scene_file_path == flow.REPLAY and current_scene.available
			and current_scene.player.current_tick == target_tick, "실제 녹화에서 위반 5초 전으로 이동")
	print("[test_a6_shift] ", "PASS" if _failures.is_empty() else "FAIL")
	quit(0 if _failures.is_empty() else 1)


func _check_rollover(main: Node, shift: Node, recorder: ReplayRecorder, flow: Node) -> void:
	var rig := main.get_node("CameraRig")
	_check(rig.mode == "first_person", "전도 전 기본 운전석 시점")
	_vehicle.reset_to(Transform3D(Basis.IDENTITY, Vector3(24.0, 0.0, 22.0)))
	await _steps(50)
	_vehicle.hydraulics.reset(1.0)
	_vehicle.set_input_override(_input)
	await _steps(2)
	var pallet := PALLET.build("drums", "rollover_drums")
	main.add_child(pallet)
	pallet.global_position = _vehicle.to_global(Vector3(0.0, 1.55, 1.1))
	_vehicle.load_model._attach(pallet)
	await _steps(10)
	var entry_heading := _vehicle.global_basis.z
	_vehicle.linear_velocity = entry_heading * (17.8 / 3.6)
	for i in 48:
		_input.steer = move_toward(_input.steer, 1.0, 1.4 / Contracts.PHYSICS_HZ)
		await physics_frame
		if _vehicle.tipped:
			break
	_check(_vehicle.tipped and rig.mode == "follow", "고속 급회전 전도 시 외부 카메라 전환")
	_check(entry_heading.angle_to(_vehicle.global_basis.z) > deg_to_rad(5.0), "전도 직전에 실제 선회 발생")
	shift.request_end()
	var live_poses := {}
	for i in 60:
		if not is_instance_valid(_vehicle):
			break
		var state: Contracts.VehicleState = _vehicle.get_state()
		live_poses[state.tick - recorder.start_tick] = state.transform
		await physics_frame
	_check(current_scene == main and shift.running and recorder.recording and not _vehicle.tip_lock,
		"전도 직후에도 시프트와 녹화가 유지됨")
	if current_scene != main:
		return
	for tick in 480:
		if current_scene != main and current_scene != null:
			break
		await physics_frame
	_check(current_scene != null and current_scene.scene_file_path == flow.RESULTS,
		"전도 확인 시간이 끝난 뒤 결과 화면으로 전환")
	var replay := ReplayIO.new().read(flow.last_replay_path)
	if replay.is_empty():
		_check(false, "전도 리플레이 저장")
		return
	var events: Array = replay["events"]
	var tip_index := events.find_custom(func(event: Dictionary) -> bool: return event["signal"] == "tip_over")
	var end: Dictionary = events.back()
	_check(tip_index >= 0 and end["signal"] == "shift_ended" and end.get("reason") == "tip_over"
		and int(end["tick"]) - int(events[tip_index]["tick"]) >= 2 * Contracts.PHYSICS_HZ,
		"리플레이에 전도 발생부터 종료까지 2초 이상 기록")
	var last: Dictionary = replay["snapshots"].back()
	var q: Array = last["forklift"]["rot"]
	var up := Quaternion(q[0], q[1], q[2], q[3]).normalized() * Vector3.UP
	_check(absf(up.dot(Vector3.UP)) < 0.20, "리플레이 마지막 스냅샷에 옆으로 쓰러진 자세 저장 (%s)" % up)
	if tip_index >= 0:
		var tip: Dictionary = events[tip_index]
		var report := ReplayIO.read_report(flow.last_replay_path)
		_check(report.get("violations", []).any(func(item: Dictionary) -> bool:
			return item.get("rule_id") == "R03" and item.get("check_id") == "tip_over" \
				and item.get("judgment_type") == "active" and item.get("incident") == {
					"tick": tip["tick"], "target_id": "forklift", "cause": tip["trigger"], "outcome": "tip_over"}),
			"전도 기록에 발생 틱과 대상, 원인, 결과가 포함됨")
		await _check_rollover_playback(flow, replay, int(events[tip_index]["tick"]), live_poses)


func _check_rollover_playback(flow: Node, replay: Dictionary, tip_tick: int, live_poses: Dictionary) -> void:
	flow.open_replay("", maxi(0, tip_tick - 30))
	await scene_changed
	var viewer := current_scene
	_check(viewer.scene_file_path == flow.REPLAY and viewer.available, "결과 화면에서 전도 리플레이 열기")
	var camera: Camera3D = viewer.rig.camera
	var reference := camera.global_basis.z
	var matching := 0
	var exact_onset := false
	for frame: Dictionary in replay["snapshots"]:
		var tick := int(frame["tick"])
		exact_onset = exact_onset or tick == tip_tick
		if not live_poses.has(tick):
			continue
		viewer.player.seek(tick)
		await physics_frame
		var actual: Transform3D = viewer.vehicle.global_transform
		var expected: Transform3D = live_poses[tick]
		if actual.origin.distance_to(expected.origin) <= 0.001 and actual.basis.z.angle_to(expected.basis.z) < 0.001 \
				and actual.basis.y.angle_to(expected.basis.y) < 0.001:
			matching += 1
	_check(exact_onset and matching >= 28, "전도 시작 틱과 30 Hz 전도 자세가 실제 주행과 일치 (%d개)" % matching)
	_check(camera.global_basis.z.angle_to(reference) < 0.001, "전도 후에도 카메라가 선회 전 방향 유지")
	viewer.player.seek(tip_tick - 1)
	_check(viewer.player.input_at(tip_tick - 1).steer > 0.5 and viewer.vehicle.get_state().steer_angle > 0.25,
		"전도 직전 조향 입력과 바퀴 각도를 재현")
	var recorded_cargo := viewer.get_node("Stage/RecordedCargo")
	_check(get_nodes_in_group(Contracts.GROUP_CARGO).any(func(cargo: Node) -> bool:
		return cargo.get_meta("cargo_id", "") == "rollover_drums" and cargo.get_meta("cargo_type", "") == "drums" \
			and cargo.visible and cargo.get_parent() == recorded_cargo), "녹화 당시 적재 화물 표시")
