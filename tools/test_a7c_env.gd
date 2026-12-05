extends SceneTree
## A7 C파트 환경 사고 이벤트 검사(E06 고압선 아크, E07 정전기 착화, E08 저시정).
## godot --headless --path game --fixed-fps 60 --script res://tools/test_a7c_env.gd
## 1) 판정 모델: 이벤트마다 정상 대응 · 절차 위반만 · 사고 확정 경로를 합성 스냅샷으로 비교한다.
## 2) 실시간 디렉터 + 녹화기: 실시간 기록과 저장 리플레이 재평가의 틱·대상·원인·결과가 일치하는지 대조한다.

const Model := preload("res://scripts/environment/env_hazard_model.gd")

var _failures: PackedStringArray = []
var _live_done := false


class MockForklift extends Node3D:
	var reported := Contracts.VehicleState.new()
	var velocity := Vector3.ZERO
	var fork_h := 0.1
	var stop_z := INF

	func _init() -> void:
		process_physics_priority = 0

	func _physics_process(dt: float) -> void:
		if position.z >= stop_z:
			velocity = Vector3.ZERO
		position += velocity * dt

	func get_state() -> Contracts.VehicleState:
		reported.transform = global_transform
		reported.linear_velocity = velocity
		reported.speed_kmh = velocity.length() * 3.6
		reported.fork_tip_height = global_position.y + fork_h
		reported.engine_running = true
		reported.parking_brake = velocity.is_zero_approx()
		return reported


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_power_line()
	_test_static()
	_test_visibility()
	_live_done = false
	await _test_live_replay()
	_check(_live_done, "실시간 검사가 끝까지 실행됨")
	for failure in _failures:
		printerr("FAIL A7C: ", failure)
	print("A7C ", "PASS" if _failures.is_empty() else "FAIL (%d)" % _failures.size())
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if ok:
		print("  ok  ", what)
	else:
		_failures.append(what)
		printerr("  FAIL ", what)


## 합성 forklift 스냅샷(ReplayProbe.forklift_snapshot 형식).
static func _fk(pos: Vector3, speed_kmh: float, fork_h := 0.1, load := false, brake := false) -> Dictionary:
	return {"pos": [pos.x, pos.y, pos.z], "rot": [0, 0, 0, 1], "speed_kmh": speed_kmh,
		"fork_tip_height": pos.y + fork_h, "lift": fork_h / 1.55,
		"flags": {"parking_brake": brake, "load_attached": load, "headlamps": false}}


## 시작점에서 끝점까지 speed_kmh로 이동하며 6틱마다 스냅샷을 넣는다. hold_s 동안 정지 구간을 앞에 둘 수 있다.
static func _drive(m: EnvHazardModel, tick: int, from: Vector3, to: Vector3, speed_kmh: float, fork_h := 0.1,
		load := false) -> int:
	var step := speed_kmh / 3.6 * 6.0 / 60.0
	var dir := (to - from).normalized()
	var length := from.distance_to(to)
	var travelled := 0.0
	while travelled <= length and not m.done:
		m.step(tick, _fk(from + dir * travelled, speed_kmh, fork_h, load))
		travelled += step
		tick += 6
	return tick


static func _park(m: EnvHazardModel, tick: int, at: Vector3, seconds: float, brake := true) -> int:
	for i in ceili(seconds * 10.0):
		if m.done:
			break
		m.step(tick, _fk(at, 0.0, 0.1, false, brake))
		tick += 6
	return tick


static func _checks(m: EnvHazardModel) -> Array:
	var ids: Array = []
	for r in m.records:
		ids.append(r["check_id"])
	return ids


func _test_power_line() -> void:
	print("E06 고압선 근접 아크")
	var a := Model.create({"id": "e06_low", "event_id": "E06"}, 0)
	_drive(a, 0, Vector3(22, 0, 20), Vector3(38, 0, 20), 6.0, 0.1)
	_check(a.done and a.outcome == "avoided" and _checks(a).is_empty(), "마스트를 내리고 통과하면 회피(%s %s)" % [a.outcome, _checks(a)])
	var b := Model.create({"id": "e06_mid", "event_id": "E06"}, 0)
	_drive(b, 0, Vector3(22, 0, 20), Vector3(38, 0, 20), 6.0, 0.6)
	_check(b.done and b.outcome == "ignored" and _checks(b) == ["power_line_approach"],
		"포크 중간 높이 통과는 접근 위반만(%s %s)" % [b.outcome, _checks(b)])
	var c := Model.create({"id": "e06_high", "event_id": "E06"}, 0)
	_drive(c, 0, Vector3(22, 0, 20), Vector3(38, 0, 20), 6.0, 1.4)
	_check(c.done and c.outcome == "collided" and "power_line_arc" in _checks(c), "포크 최대 높이 통과는 아크 사고(%s %s)" % [c.outcome, _checks(c)])
	if c.records.size() > 0:
		var arc: Dictionary = c.records[-1]
		_check(arc["judgment_type"] == "active" and arc["target_id"] == "hv_line_01" and arc["cause"] == "mast_clearance"
			and arc["incident"]["outcome"] == "power_line_arc" and int(arc["env_tick"]) > 0,
			"아크 기록에 판정 유형·대상·원인·결과·틱이 있다")
	var dead := Model.create({"id": "e06_dead", "event_id": "E06", "params": {"energized": false}}, 0)
	_drive(dead, 0, Vector3(22, 0, 20), Vector3(38, 0, 20), 6.0, 1.4)
	_check(dead.outcome == "ignored" and not "power_line_arc" in _checks(dead), "단전 상태에서는 아크 없이 접근 위반만")
	var mast_top := Model.top_points(_fk(Vector3(0, 0, 0), 0.0, 0.0))[0]["pos"] as Vector3
	_check(is_equal_approx(mast_top.y, Model.MAST_STATIC_TOP_M), "포크 최저 시 마스트 최상단 %.2f m" % mast_top.y)
	var given := _fk(Vector3.ZERO, 0.0)
	given["mast_top"] = [0.0, 3.5, 0.0]
	_check(is_equal_approx((Model.top_points(given)[0]["pos"] as Vector3).y, 3.5), "차량이 준 mast_top을 우선 사용")


func _test_static() -> void:
	print("E07 정전기 방전 유증기 착화")
	var a := Model.create({"id": "e07_ground", "event_id": "E07"}, 0)
	var tick := _park(a, 0, Vector3(42, 0, 34.5), 2.5)
	_check(a.charge() == 0.0 and "grounding_done" in _checks(a), "접지 지점 정지 2초 후 대전량 0")
	_drive(a, tick, Vector3(42, 0, 34.5), Vector3(55, 0, 34.5), 5.0)
	_check(a.done and a.outcome == "avoided" and _checks(a) == ["grounding_done"], "접지 후 진입은 회피(%s %s)" % [a.outcome, _checks(a)])
	var b := Model.create({"id": "e07_brief", "event_id": "E07", "params": {"start_charge": 10.0}}, 0)
	tick = _drive(b, 0, Vector3(42.5, 0, 34.5), Vector3(44.5, 0, 34.5), 4.0)
	_drive(b, tick, Vector3(44.5, 0, 34.5), Vector3(39, 0, 34.5), 4.0)
	_check(b.done and b.outcome == "ignored" and _checks(b) == ["ungrounded_vapor_entry"],
		"미접지 진입 후 즉시 이탈은 절차 위반만(%s %s)" % [b.outcome, _checks(b)])
	var c := Model.create({"id": "e07_fire", "event_id": "E07"}, 0)
	_drive(c, 0, Vector3(37, 0, 34.5), Vector3(53, 0, 34.5), 5.0)
	_check(c.done and c.outcome == "collided" and _checks(c) == ["ungrounded_vapor_entry", "vapor_ignition"],
		"미접지 차량이 유증기 안을 지나면 착화(%s %s)" % [c.outcome, _checks(c)])
	if c.records.size() == 2:
		var fire: Dictionary = c.records[1]
		_check(fire["cause"] == "static_discharge" and fire["target_id"] == "drum_vapor_01" and fire["severity"] == "critical",
			"착화 기록의 원인·대상·심각도")


func _test_visibility() -> void:
	print("E08 해무·분진 가시거리 제한")
	var probe := Model.create({"id": "e08_probe", "event_id": "E08"}, 0)
	var limit_s := 18.0 * log(60.0 / 3.0) / log(60.0 / 2.0)
	_check(absf(probe.visibility_at(limit_s) - 3.0) < 0.01, "가시거리 곡선이 %.2f초에 3 m" % limit_s)
	# 안전 경로: 3 m 도달 직후 정지.
	var a := Model.create({"id": "e08_stop", "event_id": "E08"}, 0)
	var tick := 0
	var pos := Vector3(10, 0, 10)
	while tick < 80 * 60 and not a.done:
		var limited := not _checks(a).is_empty()
		var speed := 0.0 if limited else 8.0
		a.step(tick, _fk(pos, speed))
		pos.z += speed / 3.6 * 0.1
		tick += 6
	var limit_record: Dictionary = a.records[0] if not a.records.is_empty() else {}
	_check(_checks(a) == ["visibility_limited", "low_visibility_stop", "visibility_restored"] and a.outcome == "stopped",
		"악화 후 정지하면 안전 정지 기록(%s %s)" % [a.outcome, _checks(a)])
	_check(not limit_record.is_empty() and not bool(limit_record["scored"]) and limit_record["judgment_type"] == "record"
		and absi(int(limit_record["env_tick"]) - roundi(limit_s * 60.0)) <= 6,
		"가시거리 3 m 도달은 감점 없는 기록, 틱 %s" % limit_record.get("env_tick", "-"))
	# 위반 경로: 계속 주행.
	var b := Model.create({"id": "e08_drive", "event_id": "E08"}, 0)
	tick = 0
	pos = Vector3(10, 0, 10)
	while tick < 80 * 60 and not b.done:
		b.step(tick, _fk(pos, 8.0))
		pos.z += 8.0 / 3.6 * 0.1
		tick += 6
	var driving: Array = b.records.filter(func(r: Dictionary) -> bool: return r["check_id"] == "low_visibility_driving")
	_check(b.outcome == "ignored" and driving.size() == 1, "제한 구간 계속 주행은 위반 1건(%s %s)" % [b.outcome, _checks(b)])
	if driving.size() == 1:
		var since := float(int(driving[0]["env_tick"]) - int(b.records[0]["env_tick"])) / 60.0
		_check(bool(driving[0]["scored"]) and since >= 3.0 and since < 3.2, "위반은 3 m 도달 %.1f초 뒤 확정" % since)
	# 구역 밖에 있으면 기상 기록만 남고 대응 판정은 없다.
	var c := Model.create({"id": "e08_out", "event_id": "E08", "params": {"zone_center": [0, 0, 0], "zone_radius": 5.0}}, 0)
	tick = 0
	while tick < 80 * 60 and not c.done:
		c.step(tick, _fk(Vector3(30, 0, 30), 8.0))
		tick += 6
	_check(c.outcome == "avoided" and _checks(c) == ["visibility_limited", "visibility_restored"], "제한 구역 밖은 기록만(%s)" % [_checks(c)])


func _test_live_replay() -> void:
	print("실시간 기록 ↔ 리플레이 재평가")
	var world := Node3D.new()
	world.name = "A7CWorld"
	root.add_child(world)
	current_scene = world
	var fk := MockForklift.new()
	fk.add_to_group(Contracts.GROUP_FORKLIFT)
	fk.position = Vector3(30.5, 0, 0)
	fk.velocity = Vector3(0, 0, 8.0 / 3.6)
	fk.fork_h = 1.4
	fk.stop_z = 40.0
	# 전선(기본: x=30, z 13~26.5)을 따라 북쪽에서 남쪽으로 지나며 마스트를 최대로 올린 상태
	world.add_child(fk)
	var recorder := ReplayRecorder.new()
	recorder.auto_shift = false
	recorder.replay_dir = "user://a7c_test"
	world.add_child(recorder)
	# 디렉터는 autoload(EventBus·SimClock)를 쓰므로 --script 컴파일 뒤 실행 시점에 불러온다.
	var director: Node = load("res://scripts/environment/environment_director.gd").new()
	director.show_visuals = false
	world.add_child(director)
	_test_sites(world, director)
	for i in 3:
		await physics_frame
	recorder.begin({"scenario_id": "a7c_env"})
	for i in 5:
		await physics_frame
	director.start_event({"id": "live_e06", "event_id": "E06",
		"params": {"lines": [[[25.0, 3.2, 14.0], [36.0, 3.2, 14.0]]]}})
	director.start_event({"id": "live_e07", "event_id": "E07",
		"params": {"vapor_center": [30.5, 0.0, 30.0], "vapor_radius": 2.0}})
	director.start_event({"id": "live_e08", "event_id": "E08", "params": {"worsen_s": 4.0, "hold_s": 30.0}})
	for i in 900:
		await physics_frame
	director.stop_all("test_end")
	await physics_frame
	var replay := recorder.document()
	recorder.abort()
	var replay_copy: Dictionary = JSON.parse_string(JSON.stringify(replay))  # 파일 왕복과 같은 타입 손실 재현
	var live_events: Array = replay["events"].filter(func(e: Dictionary) -> bool:
		return e.get("source", "") == "env" and e.get("signal", "") in ["violation", "proximity_alert"])
	var result := Model.evaluate_replay(replay_copy)
	var replayed: Array = result["records"]
	var live_keys := live_events.map(_record_key)
	var replay_keys := replayed.map(_record_key)
	print("  live:   ", live_keys)
	print("  replay: ", replay_keys)
	_check(not live_keys.is_empty() and live_keys == replay_keys, "실시간 기록과 재평가 기록 일치(%d건)" % live_keys.size())
	var checks := live_events.map(func(e: Dictionary) -> String: return e["check_id"])
	_check("power_line_arc" in checks and "vapor_ignition" in checks and "visibility_limited" in checks
		and "low_visibility_driving" in checks, "세 이벤트 모두 실시간 발동")
	var live_res: Array = director.resolved.map(func(p: Dictionary) -> String: return "%s:%s" % [p["id"], p["outcome"]])
	var replay_res: Array = result["resolutions"].map(func(p: Dictionary) -> String: return "%s:%s" % [p["hazard_id"], p["outcome"]])
	live_res.sort()
	replay_res.sort()
	_check(live_res == replay_res, "해소 결과 일치 %s" % [live_res])
	var resolved_events: Array = replay["events"].filter(func(e: Dictionary) -> bool:
		return e.get("source", "") == "env" and e.get("signal", "") == "hazard_resolved")
	var by_id := {}
	for e: Dictionary in resolved_events:
		by_id[e["id"]] = int(e["tick"])
	var tick_ok := true
	for r: Dictionary in result["resolutions"]:
		tick_ok = tick_ok and by_id.get(r["hazard_id"], -1) == int(r["env_tick"])
	_check(tick_ok and by_id.size() == 3, "해소 틱 일치")
	world.queue_free()
	_live_done = true


## B 담당 사고 현장 마커 형식(그룹 accident_site, 메타 event_id·zone_id·line·pickup_point·drop_point)을 읽는지.
func _test_sites(world: Node3D, director: Node) -> void:
	var line := Marker3D.new()
	line.set_meta("event_id", "E06")
	line.set_meta("zone_id", "e06_powerline")
	line.set_meta("line", [[40.0, 4.6, 38.5], [68.0, 4.6, 38.5]])
	var drums := Marker3D.new()
	drums.set_meta("event_id", "E07")
	drums.set_meta("zone_id", "e07_drum_transfer")
	drums.set_meta("pickup_point", [47.5, 0.0, 15.5])
	drums.set_meta("drop_point", [47.5, 0.0, 24.0])
	for m in [line, drums]:
		m.add_to_group("accident_site")
		world.add_child(m)
	var e06: Dictionary = director.site_params(self, "E06")
	var e07: Dictionary = director.site_params(self, "E07")
	_check(e06.get("target_id") == "e06_powerline" and e06["lines"][0][0] == [40.0, 3.2, 38.5],
		"맵 현장 마커에서 전선 경로를 읽는다(높이는 리그 도달 높이 3.2 m)")
	_check(e07.get("target_id") == "e07_drum_transfer" and e07["vapor_center"] == [47.5, 0.0, 15.5]
		and e07["ground_post"] == [50.0, 0.0, 24.0], "맵 현장 마커에서 드럼 구역·접지 지점을 정한다")
	line.free()
	drums.free()


static func _record_key(r: Dictionary) -> String:
	return "%s|%s|%d|%s|%s|%s" % [r["event_id"], r["check_id"], int(r.get("env_tick", r.get("tick", -1))),
		r["target_id"], r["cause"], r["outcome"]]
