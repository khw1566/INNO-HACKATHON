extends SceneTree
## A2 주행 검사(A2 문서 8장). 평면에서 자동 입력: 정지 안정 → 시동 → 전진 → 제동 → 후진 → 최대 조향 원.
## 최고 속도·정지 거리·회전 반경이 목표 ±20%인지 확인한다.
## godot --headless --path game --fixed-fps 60 --script res://tools/test_a2_drive.gd

const Common := preload("res://tools/test_a2_common.gd")
const P := preload("res://scripts/vehicle/vehicle_params.gd")
const DT := 1.0 / 60.0
const PEDAL_RATE := 3.0  # 플레이어 입력 램프와 같은 속도로 페달을 밟는다

var c: Common


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	print("[test_a2_drive]")
	root.get_node("GameConfig").set_difficulty("normal")
	c = Common.new(self)
	var real_rig := "--real-rig" in OS.get_cmdline_user_args()
	c.setup_world(Transform3D.IDENTITY, real_rig)
	await settle()
	await interlock_blocks()
	await c.start_engine(1)
	c.check(c.state().engine_running, "시동 성공")
	await accelerate_and_brake()
	await reverse()
	await turn_circle()
	c.finish("test_a2_drive")


func settle() -> void:
	await c.ticks(60)
	var ys: Array[float] = []
	for i in 30:
		await c.ticks(1)
		ys.append(c.vehicle.global_position.y)
	var span: float = ys.max() - ys.min()
	print("    정지 높이 %.4f m, 마지막 0.5초 흔들림 %.4f m" % [ys[-1], span])
	c.check(span < 0.003, "평지 정지 시 진동 1초 내 수렴")
	c.check(absf(ys[-1] - P.RIDE_OFFSET) < 0.03, "정지 높이 ≈ RIDE_OFFSET")
	var tilt := c.vehicle.global_transform.basis.y.angle_to(Vector3.UP)
	c.check(rad_to_deg(tilt) < 1.0, "정지 자세 수평(%.2f°)" % rad_to_deg(tilt))


func interlock_blocks() -> void:
	var got: Array = []
	root.get_node("EventBus").interlock_blocked.connect(func(e: Dictionary) -> void: got.append(e["reason"]))
	c.input.throttle = 1.0
	await c.ticks(30)
	c.check(absf(c.state().speed_kmh) < 0.2, "시동 전 액셀: 움직이지 않음")
	c.check(got.has("no_engine"), "interlock_blocked(no_engine) 발행 %s" % [got])
	c.input.throttle = 0.0
	await c.ticks(2)


func ramp_to(field: String, target: float) -> void:
	while not is_equal_approx(float(c.input.get(field)), target):
		c.input.set(field, move_toward(float(c.input.get(field)), target, PEDAL_RATE * DT))
		await c.ticks(1)


func accelerate_and_brake() -> void:
	var t := 0.0
	var t10 := -1.0
	var vmax := 0.0
	c.input.throttle = 0.0
	while t < 7.0:
		c.input.throttle = move_toward(c.input.throttle, 1.0, PEDAL_RATE * DT)
		await c.ticks(1)
		t += DT
		var v := c.state().speed_kmh
		vmax = maxf(vmax, v)
		if t10 < 0.0 and v >= 10.0:
			t10 = t
	print("    0→10 km/h %.2f s, 최고 속도 %.2f km/h" % [t10, vmax])
	c.check(t10 > 0.0 and t10 < 6.0, "0→10 km/h 6초 이내(목표 약 4초)")
	c.check(absf(vmax - P.MAX_SPEED_FWD_KMH) <= P.MAX_SPEED_FWD_KMH * 0.2, "전진 최고 속도 %.0f km/h ±20%%" % P.MAX_SPEED_FWD_KMH)
	# 10 km/h에서 제동
	while c.state().speed_kmh > 10.0:
		c.input.throttle = 0.0
		await c.ticks(1)
	c.input.throttle = 0.0
	var start := c.vehicle.global_position
	c.input.service_brake = 0.0
	var steps := 0
	while c.state().speed_kmh > 0.05 and steps < 600:
		c.input.service_brake = move_toward(c.input.service_brake, 1.0, PEDAL_RATE * DT)
		await c.ticks(1)
		steps += 1
	var dist := Vector2(c.vehicle.global_position.x - start.x, c.vehicle.global_position.z - start.z).length()
	print("    10→0 km/h 제동 거리 %.2f m (%.2f s)" % [dist, steps * DT])
	c.check(absf(dist - 2.0) <= 0.4, "제동 거리 2 m ±20%")
	await c.ticks(30)
	c.input.service_brake = 0.0


func reverse() -> void:
	var got: Array = []
	var cb := func(e: Dictionary) -> void: got.append(e["reason"])
	root.get_node("EventBus").interlock_blocked.connect(cb)
	c.input.direction = -1
	var vmin := 0.0
	for i in 300:
		c.input.throttle = move_toward(c.input.throttle, 1.0, PEDAL_RATE * DT)
		await c.ticks(1)
		vmin = minf(vmin, c.state().speed_kmh)
	print("    후진 최고 속도 %.2f km/h" % vmin)
	c.check(absf(-vmin - P.MAX_SPEED_REV_KMH) <= P.MAX_SPEED_REV_KMH * 0.2,
		"후진 최고 속도 %.1f km/h ±20%%" % P.MAX_SPEED_REV_KMH)
	# 후진 중 전진 선택은 정지까지 보류
	c.input.direction = 1
	await c.ticks(10)
	c.check(c.state().interlock_reason == "direction_change_moving", "후진 중 F 선택 보류(%s)" % c.state().interlock_reason)
	c.check(got.has("direction_change_moving"), "interlock_blocked(direction_change_moving) 발행")
	root.get_node("EventBus").interlock_blocked.disconnect(cb)
	c.input.throttle = 0.0
	c.input.service_brake = 1.0
	for i in 240:
		await c.ticks(1)
		if absf(c.state().speed_kmh) < 0.05:
			break
	c.input.service_brake = 0.0
	await c.ticks(5)
	c.check(c.state().direction == 1, "정지 후 전진으로 전환")


func turn_circle() -> void:
	# 저속(약 3 km/h) 최대 조향으로 한 바퀴. 바깥쪽 앞바퀴 궤적 반경을 잰다.
	c.input.steer = 1.0
	var pts: Array[Vector2] = []
	var yaw_total := 0.0
	var prev_fwd := c.vehicle.global_transform.basis.z
	var steps := 0
	while yaw_total < TAU and steps < 60 * 40:
		var v := c.state().speed_kmh
		c.input.throttle = clampf((3.0 - v) * 0.6, 0.0, 1.0)
		await c.ticks(1)
		steps += 1
		var fwd := c.vehicle.global_transform.basis.z
		var dyaw := Vector2(prev_fwd.x, prev_fwd.z).angle_to(Vector2(fwd.x, fwd.z))
		prev_fwd = fwd
		if steps > 120:
			yaw_total += absf(dyaw)
			var outer := c.vehicle.global_transform * P.WHEEL_HUBS["FR"]
			pts.append(Vector2(outer.x, outer.z))
	var center := Vector2.ZERO
	for p in pts:
		center += p
	center /= maxf(pts.size(), 1)
	var r := 0.0
	for p in pts:
		r += p.distance_to(center)
	r /= maxf(pts.size(), 1)
	var yaw_rate := c.vehicle.angular_velocity.y
	print("    최대 조향 바깥 앞바퀴 반경 %.2f m (샘플 %d, 요 속도 %.2f rad/s)" % [r, pts.size(), yaw_rate])
	c.check(yaw_total >= TAU, "최대 조향 원 1바퀴 완주")
	c.check(absf(r - 2.2) <= 0.44, "회전 반경 2.2 m ±20%")
	c.check(yaw_rate > 0.0, "steer=+1은 왼쪽(+Y 회전) 선회")
	c.input.steer = 0.0
	c.input.throttle = 0.0
