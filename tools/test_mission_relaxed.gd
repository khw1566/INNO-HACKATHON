extends SceneTree
## 메인필드 미션 세분화·완화 판정 검사. 데모 시프트에서 화물을 순간 이동시켜 판정만 본다(주행은 test_a6_shift).
## godot --headless --path game --fixed-fps 60 --script res://tools/test_mission_relaxed.gd

var _failures: Array[String] = []
var _credited: Array[Dictionary] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	print("[%s] %s" % ["OK" if ok else "FAIL", label])
	if not ok:
		_failures.append(label)


func _steps(n: int) -> void:
	for i in n:
		await physics_frame


func _place(cargo: RigidBody3D, pos: Vector3) -> void:
	cargo.freeze = false
	cargo.global_transform = Transform3D(Basis.IDENTITY, pos)
	cargo.linear_velocity = Vector3.ZERO
	cargo.angular_velocity = Vector3.ZERO


func _run() -> void:
	var flow := root.get_node("SceneFlow")
	var config := root.get_node("GameConfig")
	root.get_node("EventBus").load_event.connect(func(e: Dictionary) -> void:
		if e.get("kind") == "credited":
			_credited.append(e))
	config.scenario_id = "demo_short"
	config.set_difficulty("normal")
	flow.start_shift()
	await scene_changed
	var main := current_scene
	var shift := main.get_node("Directors/Shift")
	var map := main.get_node("World/FactoryMap")
	(main.get_node("Directors/Recorder") as ReplayRecorder).replay_dir = "user://mission_relaxed_test"
	shift.progress_path = "user://mission_relaxed_test/progress.save"
	await _steps(15)
	var hud: Dictionary = shift.get_hud_data()
	print("order_text=", hud["order_text"], " | step=", hud["step_text"], " | hint=", hud["step_hint"])
	_check(hud["progress"] == [0, 2], "데모 주문 2개")
	_check(str(hud["step_text"]).begins_with("단계 1/4"), "첫 단계는 '표시된 화물로 이동'")
	_check(not str(hud["target_id"]).is_empty() and hud["target_pos"] is Vector3, "운반 대상 화물이 하나로 지정됨")
	var markers := shift.get_node_or_null("MissionMarkers")
	_check(markers != null and markers._cargo_label.visible and markers._cargo == shift._find_cargo(hud["target_id"]),
		"지정 화물 위에 월드 표시")

	var slots: Array = map.get_slots("truck_bay")
	var slot: Marker3D = slots[1]
	var bed_y := slot.global_position.y
	var warehouse: Array[RigidBody3D] = []
	var dock: Array[RigidBody3D] = []
	for node: Node in get_nodes_in_group(Contracts.GROUP_CARGO):
		var body := node as RigidBody3D
		if body == null or not shift._cargo_source.has(str(body.get_meta("cargo_id", ""))):
			continue
		match shift._cargo_source[str(body.get_meta("cargo_id"))]:
			"warehouse": warehouse.append(body)
			"loading_dock": dock.append(body)
	_check(warehouse.size() >= 2 and dock.size() >= 1, "창고·하역장 화물 배치")

	# 1) 슬롯에서 0.9 m 벗어난 적재함 위 → 인정
	_place(warehouse[0], slot.global_position + Vector3(0.9, 0.02, 0.35))
	await _steps(40)
	_check(shift.get_hud_data()["progress"] == [1, 2] and _credited.size() == 1, "슬롯에서 벗어나도 적재함 위면 상차 인정")
	_check(str(shift.get_hud_data()["step_text"]).begins_with("★"), "상차 직후 완료 안내")

	# 2) 트럭 옆 지면 → 불인정
	_place(warehouse[1], Vector3(slot.global_position.x, 0.02, slot.global_position.z - 3.2))
	await _steps(40)
	_check(shift.get_hud_data()["progress"] == [1, 2], "트럭 옆 지면에 둔 화물은 불인정")
	print("ground cargo y=", warehouse[1].global_position.y, " bed_y=", bed_y)

	# 3) 하역장 화물도 남은 주문을 막지 않으면 대체 인정 → 주문 완료
	_place(dock[0], slots[2].global_position + Vector3(-0.5, 0.02, -0.3))
	await _steps(40)
	_check(_credited.size() == 2, "다른 구역 화물 대체 인정")
	await _steps(5)
	_check(not is_instance_valid(shift) or not shift.running, "주문 완료 시 시프트 종료(결과 화면 전환)")
	print("PASS test_mission_relaxed" if _failures.is_empty() else "FAIL test_mission_relaxed")
	quit(0 if _failures.is_empty() else 1)
