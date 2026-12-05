extends SceneTree
## A7 E01 마스트 상단 충돌 및 시설물 파손 재현 검사.
## godot --headless --path game --fixed-fps 60 --script res://tools/test_a7b_e01.gd
## 경로: 포크 내림 통과(무사) / 포크 올림 저속 접촉(접촉만, 차량 정지) / 포크 올림 주행 충돌(파손) /
##       구조물 아래에서 포크 상승(접촉 후 파손) / 마스트 최상단 탐지점 높이.

const Common := preload("res://tools/test_a7b_common.gd")
const Overhead := preload("res://scripts/map/accident/overhead_structure.gd")
const Probe := preload("res://scripts/map/accident/mast_top_probe.gd")

var t: Common
var beam: Node3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	t = Common.new(self)
	await _case_probe()
	await _case_low_forks()
	await _case_slow_contact()
	await _case_fast_damage()
	await _case_lift_under()
	t.finish("test_a7b_e01")


## 차량은 -Z에서 +Z로 달려 z=0의 보(경간 X, 하단 2.4 m)를 지난다.
func _setup(start_z := -7.0) -> void:
	t.setup_world(Transform3D(Basis.IDENTITY, Vector3(0, 0, start_z)), true)
	beam = Overhead.new()
	beam.name = "PipeBridge"
	beam.span = 7.0
	t.world.add_child(beam)
	t.capture_events()
	await t.ticks(40)
	await t.start_engine()


func _set_lift(lift: float) -> void:
	t.vehicle.hydraulics.reset(lift)
	await t.ticks(10)


func _z() -> float:
	return t.vehicle.global_position.z


func _drive_to(z_target: float, kmh: float, max_ticks := 900) -> bool:
	for i in max_ticks:
		if _z() >= z_target:
			return true
		t.hold_speed(kmh)
		await physics_frame
	return false


func _case_probe() -> void:
	print("-- mast top probe")
	await _setup()
	var probe := Probe.new(t.vehicle)
	var tops := []
	for lift in [0.0, 0.5, 1.0]:
		await _set_lift(lift)
		tops.append(probe.top_height())
	t.check(absf(tops[0] - 2.13) < 0.08, "probe: folded mast top %.3f m (sheet 2.15 m)" % tops[0])
	t.check(tops[1] > tops[0] + 0.2 and tops[2] > tops[1] + 0.2, "probe: top rises with lift %.3f → %.3f → %.3f" % tops)
	await t.teardown()


func _case_low_forks() -> void:
	print("-- forks lowered, 6 km/h under the bridge")
	await _setup()
	await _set_lift(0.05)
	var ok := await _drive_to(3.0, 6.0)
	t.check(ok, "low: passes under the bridge (z=%.2f)" % _z())
	t.check(t.find("collision", "event_id", "E01").is_empty() and not beam.is_damaged(), "low: no E01 events")
	await t.teardown()


func _case_slow_contact() -> void:
	print("-- forks raised (lift 0.7), creeping at 1.5 km/h into the bridge")
	await _setup(-4.0)
	await _set_lift(0.7)
	# 운전자는 닿는 순간 감속·정지한다.
	for i in 1500:
		if beam.contact_count > 0 or _z() >= 3.0:
			break
		t.hold_speed(1.5)
		await physics_frame
	for i in 60:
		t.hold_speed(0.0)
		await physics_frame
	var contacts := t.find("collision", "kind", "overhead_structure")
	t.check(contacts.size() == 1, "slow: one contact event (%d)" % contacts.size())
	if contacts.size() == 1:
		var c := contacts[0]
		t.check(c["result"] == "contact" and c["cause"] == "mast_raised" and c["target_id"] == "e01_pipe_bridge",
			"slow: result/cause/target = %s/%s/%s at %.2f km/h, top %.3f m" % [c["result"], c["cause"], c["target_id"], c["speed_kmh"], c["top_m"]])
	t.check(not beam.is_damaged() and t.find("collision", "kind", "facility_damage").is_empty(), "slow: no damage")
	t.check(_z() < -0.3, "slow: bridge stops the forklift before passing (front axle z=%.2f)" % _z())
	await t.teardown()


func _case_fast_damage() -> void:
	print("-- forks raised (lift 0.7), 6 km/h into the bridge")
	await _setup()
	await _set_lift(0.7)
	await _drive_to(3.0, 6.0, 600)
	await t.ticks(30)
	var contacts := t.find("collision", "kind", "overhead_structure")
	var damage := t.find("collision", "kind", "facility_damage")
	t.check(contacts.size() == 1 and damage.size() == 1, "fast: one contact and one damage event (%d, %d)" % [contacts.size(), damage.size()])
	t.check(beam.is_damaged(), "fast: structure is damaged")
	if damage.size() == 1:
		var d := damage[0]
		t.check(d["result"] == "damaged" and float(d["speed_kmh"]) >= 3.0 and int(d["tick"]) == int(contacts[0]["tick"]),
			"fast: damaged at contact tick %d, %.2f km/h, impulse %.0f" % [int(d["tick"]), d["speed_kmh"], d["impulse"]])
	t.check(not t.vehicle.tipped, "fast: forklift not tipped by the impact")
	await t.teardown()


func _case_lift_under() -> void:
	print("-- parked under the bridge, raising forks into it")
	await _setup(-0.6)
	await _set_lift(0.0)
	for i in 30:
		t.hold_speed(0.0)
		await physics_frame
	t.input.lift = 1.0
	for i in 600:
		t.hold_speed(0.0)
		if beam.is_damaged():
			break
		await physics_frame
	t.input.lift = 0.0
	var contacts := t.find("collision", "kind", "overhead_structure")
	var damage := t.find("collision", "kind", "facility_damage")
	t.check(contacts.size() == 1 and contacts[0]["approach"] == "below", "lift: contact from below (%d)" % contacts.size())
	t.check(damage.size() == 1 and damage[0]["cause"] == "lift_under_structure", "lift: damage after continued lifting")
	if contacts.size() == 1 and damage.size() == 1:
		var dt := float(int(damage[0]["tick"]) - int(contacts[0]["tick"])) / 60.0
		t.check(dt >= 0.35 and dt < 1.0, "lift: damage %.2f s after first contact" % dt)
	await t.teardown()
