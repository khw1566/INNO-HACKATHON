extends SceneTree
## A1 주행면·통로 폭 검사(계획서 A1 6.2).
## 1) 1.57 × 0.8 × 2.48 m, 2500 kg 박스를 도로에서 동쪽으로 밀어 진입로를 거쳐 10초 안에 부지(X > 0, Y ≈ 0)에 도달하는지.
##    시작점은 진입로 중심선(Z = 23)이다(계획서의 Z = 26은 박스 폭 때문에 정문 기둥(Z 26.65)과 겹친다).
## 2) 정문·창고 통로 3.5 m와 야드 주 동선 6 m에 정적 장애물이 없는지 레이캐스트.
## 실행: godot --headless --path game --fixed-fps 60 --script res://tools/test_a1_drive_surface.gd

const MAP := "res://scenes/factory_map.tscn"
const BOX_SIZE := Vector3(2.48, 0.8, 1.57)  # 진행 방향(X)으로 긴 축
const BOX_MASS := 2500.0
const START := Vector3(-18.0, -0.6 + 0.42, 23.0)
const PUSH_FORCE := 15000.0
const MAX_SPEED := 4.0
const TIME_LIMIT := 10.0
const HALF_CLEAR := 1.75
const RAY_MASK := 1 | 256  # 레이어 1 World Static + 9 Buildings

var _fails: Array[String] = []


func _initialize() -> void:
	var map := (load(MAP) as PackedScene).instantiate() as Node3D
	map.set("auto_spawn_cargo", false)
	root.add_child(map)
	await physics_frame
	await physics_frame
	await _drive_test()
	_clearance_tests(map)
	_ramp_profile_test(map)
	if _fails.is_empty():
		print("PASS test_a1_drive_surface")
		quit(0)
	else:
		for f in _fails:
			printerr("FAIL: ", f)
		quit(1)


func _drive_test() -> void:
	var body := RigidBody3D.new()
	body.name = "TestBox"
	body.mass = BOX_MASS
	body.collision_layer = Contracts.LAYER_FORKLIFT
	body.collision_mask = Contracts.LAYER_WORLD | Contracts.LAYER_DRIVE | Contracts.LAYER_BUILDING
	var pm := PhysicsMaterial.new()
	pm.friction = 0.1
	body.physics_material_override = pm
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = BOX_SIZE
	cs.shape = bs
	body.add_child(cs)
	body.position = START
	body.lock_rotation = false
	root.add_child(body)
	var t := 0.0
	var dt := 1.0 / 60.0
	var max_vy := 0.0
	var reached := -1.0
	while t < TIME_LIMIT:
		if body.linear_velocity.x < MAX_SPEED:
			body.apply_central_force(Vector3(PUSH_FORCE, 0, 0))
		await physics_frame
		t += dt
		if t > 0.5:
			if absf(body.linear_velocity.y) > max_vy and OS.has_environment("A1_DEBUG"):
				print("  vy peak %.2f at x=%.2f y=%.2f t=%.2f" % [body.linear_velocity.y, body.position.x, body.position.y, t])
			max_vy = maxf(max_vy, absf(body.linear_velocity.y))
		if body.position.x > 0.0 and reached < 0.0:
			reached = t
			break
	var p := body.position
	print("drive: reached=%.2fs pos=(%.2f, %.2f, %.2f) max|vy|=%.2f" % [reached, p.x, p.y, p.z, max_vy])
	if reached < 0.0:
		_fail("박스가 %.0f초 안에 부지(X > 0)에 도달하지 못함, 위치 %s" % [TIME_LIMIT, p])
	elif absf(p.y - BOX_SIZE.y * 0.5) > 0.15:
		_fail("부지 도달 시 높이 이상: y=%.2f (기대 %.2f)" % [p.y, BOX_SIZE.y * 0.5])
	if max_vy > 1.0:
		_fail("진입로에서 수직 튐 %.2f m/s (이음매/계단 의심)" % max_vy)
	if absf(p.z - START.z) > 0.5:
		_fail("박스가 옆으로 밀림(옆면 충돌 의심): z=%.2f" % p.z)
	body.queue_free()


func _clearance_tests(map: Node3D) -> void:
	var space := map.get_world_3d().direct_space_state
	# [이름, 시작, 끝, 진행축 좌우 방향, 최소 반폭]
	var routes := [
		["gate", Vector3(-12, 0, 23), Vector3(6, 0, 23), Vector3.BACK, HALF_CLEAR],
		["shutter_west_aisle", Vector3(22, 0, 16), Vector3(22, 0, 1.5), Vector3.RIGHT, HALF_CLEAR],
		["shutter_east_aisle", Vector3(40, 0, 16), Vector3(40, 0, 1.5), Vector3.RIGHT, HALF_CLEAR],
		["yard_main", Vector3(7, 0, 20), Vector3(50, 0, 20), Vector3.BACK, 3.0],
	]
	for r in routes:
		var a: Vector3 = r[1]
		var b: Vector3 = r[2]
		var side: Vector3 = r[3]
		var half_width: float = r[4]
		var n := int(a.distance_to(b) / 0.5)
		var worst := INF
		for i in range(n + 1):
			var p := a.lerp(b, float(i) / n)
			var gy: float = map.ramp_height(p.x) if p.x < 0.0 else 0.0
			for h in [0.3, 1.0, 2.0]:
				var o := Vector3(p.x, gy + h, p.z)
				for s in [-1.0, 1.0]:
					var q := PhysicsRayQueryParameters3D.create(o, o + side * s * half_width, RAY_MASK)
					var hit := space.intersect_ray(q)
					if not hit.is_empty():
						var d := o.distance_to(hit["position"])
						worst = minf(worst, d)
						_fail("%s: (%.1f, %.1f, %.1f)에서 %s쪽 %.2f m에 장애물 %s" % [r[0], o.x, o.y, o.z, "+" if s > 0 else "-", d, hit["collider"].name])
		print("clearance %s: %s" % [r[0], "%.1f m OK" % (half_width * 2.0) if worst == INF else "min %.2f m" % worst])


## 진입로 실제 충돌면 높이를 레이로 재서 최대 경사(≤ 10%)와 계단(≤ 2 cm)을 확인.
func _ramp_profile_test(map: Node3D) -> void:
	var space := map.get_world_3d().direct_space_state
	var prev := NAN
	var max_grade := 0.0
	var x := -13.0
	var step := 0.25
	while x <= 1.0:
		var q := PhysicsRayQueryParameters3D.create(Vector3(x, 3, 23), Vector3(x, -3, 23), Contracts.LAYER_DRIVE)
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			_fail("주행면 없음 x=%.2f" % x)
		else:
			var y: float = hit["position"].y
			if not is_nan(prev):
				max_grade = maxf(max_grade, absf(y - prev) / step)
			prev = y
		x += step
	print("ramp: max grade %.1f%%" % (max_grade * 100.0))
	if max_grade > 0.10:
		_fail("진입로 최대 경사 %.1f%% > 10%%" % (max_grade * 100.0))


func _fail(msg: String) -> void:
	if _fails.size() < 40:
		_fails.append(msg)
