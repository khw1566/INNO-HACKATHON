extends SceneTree
## A7 E02 화물 트럭 적재함 이탈 재현 검사.
## godot --headless --path game --fixed-fps 60 --script res://tools/test_a7b_e02.gd
## 경로: 안전(초록 신호) 진입 / 연결판 미고정 고속 진입(사고) / 미고정 저속 진입(절차 위반만) /
##       트럭 조기 출발(사고) / 신호 대기 후 진입(회피).

const Common := preload("res://tools/test_a7b_common.gd")
const DockBay := preload("res://scripts/map/accident/dock_bay.gd")

var t: Common
var dock: Node3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	t = Common.new(self)
	await _case_safe()
	await _case_plate_fast()
	await _case_plate_slow()
	await _case_truck_departure()
	await _case_wait_for_green()
	t.finish("test_a7b_e02")


## 경사로 아래 앞에서 트럭 쪽(-X)을 보고 선다.
func _setup(cfg: Dictionary) -> void:
	var start := Vector3(DockBay.ramp_foot_x() + 3.5, 0.0, 0.0)
	t.setup_world(Transform3D(Basis(Vector3.UP, -PI / 2.0), start), true)
	dock = DockBay.new()
	dock.name = "DockBay"
	t.world.add_child(dock)
	dock.configure(cfg)
	t.capture_events()
	await t.ticks(40)
	await t.start_engine()


func _x() -> float:
	return t.vehicle.global_position.x


## 목표 x(차량 원점)까지 목표 속도로 간다. 사고가 나면 멈춘다. 반환: 도달 여부.
func _drive_to(x_target: float, kmh: float, max_ticks := 2400, stop_on_accident := true) -> bool:
	for i in max_ticks:
		if _x() <= x_target:
			return true
		if stop_on_accident and not dock.accident.is_empty():
			return false
		t.hold_speed(kmh)
		await physics_frame
	return false


func _stop(max_ticks := 240) -> void:
	for i in max_ticks:
		t.hold_speed(0.0)
		if absf(t.state().speed_kmh) < 0.1:
			break
		await physics_frame


func _case_safe() -> void:
	print("-- safe: green signal, normal speed")
	await _setup({})
	var ok := await _drive_to(-3.0, 5.0)
	t.check(ok, "safe: reaches truck bed (x=%.2f, y=%.2f)" % [_x(), t.vehicle.global_position.y])
	await _stop()
	await t.ticks(60)
	t.check(t.vehicle.global_position.y > 1.0, "safe: stays on bed at y=%.2f" % t.vehicle.global_position.y)
	t.check(dock.accident.is_empty() and t.find("hazard_started").is_empty() and t.find("zone_entered", "event_id", "E02").is_empty(),
		"safe: no hazard, violation or accident events (%d events)" % t.events.size())
	t.check(not t.vehicle.tipped, "safe: forklift not tipped")
	await t.teardown()


func _case_plate_fast() -> void:
	print("-- plate unsecured, crossing at 5 km/h")
	await _setup({"plate_secured": false})
	await _drive_to(-3.0, 5.0)
	await t.ticks(90)
	var hs := t.find("hazard_started", "event_id", "E02")
	t.check(hs.size() == 1 and hs[0].get("cause") == "plate_unsecured", "plate: hazard_started once with cause plate_unsecured")
	t.check(t.find("zone_entered", "zone_id", "e02_dock_plate").size() == 1, "plate: unsafe plate entry recorded once")
	var acc := t.find("collision", "kind", "truck_bed_fall")
	t.check(acc.size() == 1, "plate: one truck_bed_fall accident (%d)" % acc.size())
	if acc.size() == 1:
		var a := acc[0]
		t.check(a["cause"] == "plate_unsecured" and a["result"] == "support_lost" and a["target_id"] == "e02_cargo_truck",
			"plate: cause/result/target = %s/%s/%s, wheel %s at %s" % [a["cause"], a["result"], a["target_id"], a.get("wheel"), a.get("location")])
		t.check(int(a.get("tick", -1)) >= int(t.find("zone_entered", "zone_id", "e02_dock_plate")[0].get("tick", 0)),
			"plate: accident tick %d after plate entry" % int(a.get("tick", -1)))
	var hr := t.find("hazard_resolved", "event_id", "E02")
	t.check(hr.size() == 1 and hr[0]["outcome"] == "collided", "plate: hazard_resolved collided")
	t.check(t.vehicle.global_position.y < 1.1, "plate: forklift dropped into the gap (y=%.2f)" % t.vehicle.global_position.y)
	await t.teardown()


func _case_plate_slow() -> void:
	print("-- plate unsecured, crawling at 1.5 km/h (violation only)")
	await _setup({"plate_secured": false, "slip_speed_kmh": 2.5})
	# 경사로는 정상 속도로 오르고, 연결판 앞에서 감속한다.
	await _drive_to(DockBay.GAP + 2.8, 4.0)
	var ok := await _drive_to(-3.0, 1.5)
	t.check(ok, "slow: reaches truck bed (x=%.2f)" % _x())
	await _stop()
	await t.ticks(30)
	t.check(dock.accident.is_empty() and t.find("collision", "kind", "truck_bed_fall").is_empty(), "slow: no accident")
	t.check(t.find("zone_entered", "zone_id", "e02_dock_plate").size() == 1, "slow: unsafe plate entry recorded")
	t.bus().emit_event(&"shift_ended", {"reason": "test"})
	await t.ticks(2)
	var hr := t.find("hazard_resolved", "event_id", "E02")
	t.check(hr.size() == 1 and hr[0]["outcome"] == "ignored", "slow: hazard_resolved ignored (violation only)")
	await t.teardown()


func _case_truck_departure() -> void:
	print("-- truck not chocked, departs 1 s after the forklift is on the bed")
	await _setup({"truck_chocked": false, "depart_trigger": "bed_entry", "depart_delay_s": 1.0})
	await _drive_to(-2.2, 4.0)
	for i in 600:
		t.hold_speed(0.0)
		if not dock.accident.is_empty():
			break
		await physics_frame
	await t.ticks(60)
	var acc := t.find("collision", "kind", "truck_bed_fall")
	t.check(acc.size() == 1, "truck: one truck_bed_fall accident (%d), truck moved %.2f m" % [acc.size(), dock.truck_offset])
	if acc.size() == 1:
		t.check(acc[0]["cause"] == "truck_early_departure", "truck: cause %s, wheel %s at %s" % [acc[0]["cause"], acc[0].get("wheel"), acc[0].get("location")])
	t.check(t.find("hazard_started", "event_id", "E02").size() == 1, "truck: hazard_started recorded")
	var hr := t.find("hazard_resolved", "event_id", "E02")
	t.check(hr.size() == 1 and hr[0]["outcome"] == "collided", "truck: hazard_resolved collided")
	await t.teardown()


func _case_wait_for_green() -> void:
	print("-- plate unsecured, driver waits at ramp foot until worker secures it")
	await _setup({"plate_secured": false, "secure_after_s": 3.0})
	await _drive_to(DockBay.ramp_foot_x() + 1.0, 3.0)
	for i in 600:
		t.hold_speed(0.0)
		if dock.signal_green():
			break
		await physics_frame
	t.check(dock.signal_green(), "wait: signal turns green after the worker secures the plate")
	t.input.service_brake = 0.0
	var ok := await _drive_to(-3.0, 5.0)
	t.check(ok and dock.accident.is_empty(), "wait: crosses to bed without accident")
	t.check(t.find("zone_entered", "zone_id", "e02_dock_plate").is_empty(), "wait: no unsafe plate entry")
	t.bus().emit_event(&"shift_ended", {"reason": "test"})
	await t.ticks(2)
	var hr := t.find("hazard_resolved", "event_id", "E02")
	t.check(hr.size() == 1 and hr[0]["outcome"] == "avoided", "wait: hazard_resolved avoided")
	await t.teardown()
