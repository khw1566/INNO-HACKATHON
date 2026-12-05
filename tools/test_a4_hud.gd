extends SceneTree
## A4 HUD 검사: HUD 인스턴스 → 가짜 VehicleState 주입 → 난이도 3종 가시성 표(A4 문서 4.2) 일치,
## 계기 값(포크 높이는 ForkTip 기준), 휴대폰 받기/무시 이벤트, 위반 알림·비네트 분기를 확인한다.
## godot --headless --path game --fixed-fps 60 --script res://tools/test_a4_hud.gd

## 문서 4.2 표 그대로(peek/idle은 기본 상태에서의 기대값으로 풀어 씀).
const EXPECT := {
	"easy": {"shift_panel": true, "mission_card": true, "minimap": true, "minimap_npcs": true, "equipment": true,
		"tip_emphasis": true, "cluster": true, "key_bar": true, "vignette": true, "violation_alerts": true},
	"normal": {"shift_panel": true, "mission_card": true, "minimap": true, "minimap_npcs": false, "equipment": true,
		"tip_emphasis": false, "cluster": true, "key_bar": true, "vignette": false, "violation_alerts": true},
	"hard": {"shift_panel": false, "mission_card": false, "minimap": false, "minimap_npcs": false, "equipment": false,
		"tip_emphasis": false, "cluster": false, "key_bar": false, "vignette": false, "violation_alerts": false},
}

var failures: PackedStringArray = []


func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok  ", what)
	else:
		failures.append(what)
		printerr("  FAIL ", what)


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	print("[test_a4_hud]")
	var gc := root.get_node("GameConfig")
	var MockVehicle := load("res://scripts/ui/mock_vehicle.gd") as Script
	var HudScript := load("res://scripts/ui/hud.gd") as Script
	var vehicle: Node3D = MockVehicle.new()
	root.add_child(vehicle)
	var hud: CanvasLayer = HudScript.new()
	root.add_child(hud)
	await process_frame
	hud.set_vehicle(vehicle)
	check(hud.vehicle == vehicle, "hud finds vehicle via get_state")

	for diff in ["easy", "normal", "hard"]:
		gc.set_difficulty(diff)
		await process_frame
		var bad: Array = []
		for key in EXPECT[diff]:
			if hud.is_element_visible(key) != EXPECT[diff][key]:
				bad.append("%s=%s" % [key, hud.is_element_visible(key)])
		check(bad.is_empty(), "visibility table %s %s" % [diff, bad])
	# hard: Tab 누르는 동안 미션 카드
	gc.set_difficulty("hard")
	hud.mission_peek = true
	await process_frame
	check(hud.is_element_visible("mission_card") and not hud.is_element_visible("shift_panel"), "hard: mission card on Tab peek only")
	hud.mission_peek = false
	# normal: 5초 무입력 시 조작 바 숨김
	gc.set_difficulty("normal")
	hud.idle_time = 6.0
	hud.refresh_visibility()
	check(not hud.is_element_visible("key_bar"), "normal: key bar hides after 5 s idle")
	hud.idle_time = 0.0
	hud.refresh_visibility()
	check(hud.is_element_visible("key_bar"), "normal: key bar returns on input")
	gc.set_difficulty("easy")
	check(hud.key_cards.size() == 6, "easy: simple control bar has 6 items (got %d)" % hud.key_cards.size())
	gc.set_difficulty("normal")
	check(hud.key_cards.size() > 5, "normal: standard control bar has more items")

	# 가짜 상태 주입: 포크 높이는 ForkTip 마커에서
	vehicle.animate = false
	var st: Contracts.VehicleState = vehicle.get_state()
	st.lift = 1.0
	st.tilt = 0.5
	vehicle.position = Vector3(0, 2.0, 0)  # 경사로 위: 지면점 기준 높이가 유지돼야 함
	st.transform = vehicle.global_transform
	vehicle.pose_rig()
	var expected_h: float = st.fork_tip_height - 2.0
	print("    ForkTip world y %.3f, above ground %.3f" % [st.fork_tip_height, expected_h])
	check(vehicle.fork_tip != null, "mock vehicle reads ForkTip marker")
	check(expected_h > 1.0, "lift 1.0 raises ForkTip above 1 m")
	st.speed_kmh = -4.2
	st.tip_risk = 0.83
	st.direction = -1
	st.interlock_reason = "주차 브레이크를 해제하세요"
	st.load_attached = true
	st.load_mass = 750.0
	hud.update_from_state(st)
	check(hud.fork_seg.text == "%.2f" % expected_h, "fork seg shows ForkTip height above ground (%s)" % hud.fork_seg.text)
	check(hud.speed_seg.text == "4.2", "speed seg abs value")
	check(hud.load_seg.text == "750", "load seg kg")
	check(is_equal_approx(hud.tip_meter.value, 0.83), "tip meter value")
	check(hud.interlock_label.text == "주차 브레이크를 해제하세요", "interlock reason on LCD")
	check(hud.dir_lamps.direction == -1, "selector lamp R")
	check((hud.lamps["tip"] as Control).level == 2, "tip lamp red at 0.83")

	# 미션 데이터(A6 없으면 목업)
	hud.update_hud_data()
	check(hud.order_label.text != "", "mission card has order text")

	# 휴대폰: ring → 받기 → answered 이벤트 + 통화 화면
	var bus := root.get_node("EventBus")
	var got: Array = []
	bus.phone_event.connect(func(e: Dictionary) -> void: got.append(e))
	bus.emit_event(&"phone_event", {"state": "ring", "id": "e2", "caller": "팀장님"})
	check(hud.phone_box.visible and hud.phone_caller.text == "팀장님", "phone overlay shows caller")
	hud.answer_phone()
	check(got.size() == 2 and got[1]["state"] == "answered" and got[1]["id"] == "e2", "answer emits phone_event answered")
	check(hud.call_cover.visible and not hud.phone_box.visible, "call cover shown while answered")
	check(is_equal_approx(hud.call_cover.anchor_left, 2.0 / 3.0), "call cover covers right third")
	hud.close_phone()
	bus.emit_event(&"phone_event", {"state": "ring", "id": "e5"})
	hud.dismiss_phone()
	check(got[-1]["state"] == "dismissed" and not hud.phone_box.visible, "dismiss emits phone_event dismissed")
	var before := got.size()
	bus.emit_event(&"phone_event", {"state": "ring", "id": "e6"})
	bus.emit_event(&"phone_event", {"state": "ignored", "id": "e6"})
	check(not hud.phone_box.visible and got.size() == before + 2, "ignored closes overlay without extra emit")

	# 위반 알림: normal 표시, hard 숨김
	gc.set_difficulty("normal")
	hud.band.visible = false
	bus.emit_event(&"violation", {"rule_id": "R02", "severity": "warn", "title": "보행자 근접"})
	check(hud.band.visible and hud.band_label.text.contains("보행자 근접"), "normal: violation shows message band")
	gc.set_difficulty("hard")
	hud.band.visible = false
	hud.band_time = 0.0
	bus.emit_event(&"violation", {"rule_id": "R02", "severity": "warn", "title": "보행자 근접"})
	check(not hud.band.visible, "hard: violation not shown")
	# 시간 압박 메시지 + 카운트다운
	bus.emit_event(&"hazard_started", {"id": "e4", "type": "tip_risk_bait", "meta": {"message": "트럭 출발 임박!", "countdown_s": 20}})
	check(hud.band.visible and hud.band_countdown > 19.0, "tip_risk_bait message with countdown")
	# 비네트: easy만, 방향 계산
	gc.set_difficulty("easy")
	st.transform = Transform3D.IDENTITY
	hud.update_from_state(st)
	bus.emit_event(&"hazard_started", {"id": "e1", "type": "pedestrian_cross", "meta": {"alert_target": [3.0, 0.0, 0.0]}})
	await process_frame
	check(hud.vignette.strength > 0.0 and hud.vignette.has_bearing, "easy: vignette raised with bearing")
	check(absf(hud.bearing_to(Transform3D.IDENTITY, Vector3(0, 0, 5))) < 0.01, "bearing 0 straight ahead (+Z)")
	gc.set_difficulty("normal")
	await process_frame
	check(hud.vignette.strength == 0.0, "normal: vignette off")

	hud.queue_free()
	vehicle.queue_free()
	await process_frame
	if failures.is_empty():
		print("[test_a4_hud] PASS")
		quit(0)
	else:
		printerr("[test_a4_hud] FAIL %d: %s" % [failures.size(), ", ".join(failures)])
		quit(1)
