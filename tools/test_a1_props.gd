extends SceneTree
## A1 상호작용 소품 검사: 초기 화물 배치 안정(랙 0·1단, 하역장), 팔레트 적층 안정, 트럭 적재함 안착,
## 플레이스홀더 포크 2개(간격 0.60 m)의 포켓 진입·PocketSensor 감지·들어 올리기.
## 실행: godot --headless --path game --fixed-fps 60 --script res://tools/test_a1_props.gd

const MAP := "res://scenes/factory_map.tscn"
const PalletBuilder := preload("res://scripts/map/pallet_builder.gd")
const SETTLE_TOL := 0.03

var _fails: Array[String] = []
var _map: Node3D


func _initialize() -> void:
	_map = (load(MAP) as PackedScene).instantiate() as Node3D
	_map.set("build_scenery", false)
	root.add_child(_map)
	await physics_frame
	await _initial_cargo_test()
	await _stack_and_truck_test()
	await _fork_test()
	if _fails.is_empty():
		print("PASS test_a1_props")
		quit(0)
	else:
		for f in _fails:
			printerr("FAIL: ", f)
		quit(1)


func _fail(msg: String) -> void:
	_fails.append(msg)


func _steps(n: int) -> void:
	for i in range(n):
		await physics_frame


func _initial_cargo_test() -> void:
	var placed: Array = _map.spawn_cargo("default", 3)
	await physics_frame
	var bodies := get_nodes_in_group(Contracts.GROUP_CARGO)
	var start := {}
	for b in bodies:
		start[b] = (b as Node3D).global_position
	await _steps(180)
	var worst := 0.0
	for b in bodies:
		var body := b as RigidBody3D
		var d := body.global_position.distance_to(start[b])
		worst = maxf(worst, d)
		if d > SETTLE_TOL:
			_fail("초기 화물 %s 이동 %.3f m" % [body.get_meta("cargo_id"), d])
		if body.global_transform.basis.y.dot(Vector3.UP) < 0.995:
			_fail("초기 화물 %s 기울어짐" % body.get_meta("cargo_id"))
		for k in ["cargo_id", "mass_kg", "com_offset", "pocket_top"]:
			if not body.has_meta(k):
				_fail("화물 메타 %s 없음" % k)
		if body.get_node_or_null("PocketSensor") == null:
			_fail("PocketSensor 없음")
	print("initial cargo: %d placed, worst drift %.4f m" % [placed.size(), worst])


func _stack_and_truck_test() -> void:
	_map.spawn_cargo("empty", 0)
	var cargo_root := _map.get_node("Cargo")
	# 드럼 → 빈 팔레트 → 박스 순으로 놓고, 다음 팔레트를 올리기 전에 각 층을 정착시킨다.
	var base := PalletBuilder.build("drums", "s1")
	base.position = Vector3(30, 0.005, 24)
	cargo_root.add_child(base)
	await _steps(90)
	var mid := PalletBuilder.build("empty", "s2")
	mid.position = base.position + Vector3.UP * (float(base.get_meta("top_height")) + 0.002)
	cargo_root.add_child(mid)
	await _steps(90)
	var top := PalletBuilder.build("boxes", "s3")
	top.position = mid.position + Vector3.UP * (float(mid.get_meta("top_height")) + 0.002)
	cargo_root.add_child(top)
	# 트럭 적재함 8슬롯 전부
	var truck_bodies: Array = []
	var i := 0
	for slot in _map.get_slots("truck_bay"):
		i += 1
		var b := PalletBuilder.build(["boxes", "sacks", "drums", "empty"][i % 4], "t%d" % i)
		b.global_transform = slot.global_transform
		b.position.y += 0.005
		cargo_root.add_child(b)
		truck_bodies.append(b)
	await physics_frame
	var start := {}
	for b in [base, mid, top] + truck_bodies:
		start[b] = b.global_position
	await _steps(240)
	for b in [base, mid, top] + truck_bodies:
		var body := b as RigidBody3D
		var d := body.global_position.distance_to(start[b])
		# 적층물은 추가 접촉면의 침투로 생기는 정착 오차 3 cm를 허용한다.
		var tol := SETTLE_TOL + (0.03 if body in [mid, top] else 0.0)
		if d > tol:
			_fail("%s 이동 %.3f m" % [body.name, d])
		if body.global_transform.basis.y.dot(Vector3.UP) < 0.995:
			_fail("%s 기울어짐" % body.name)
	var bed_y := (_map.get_node("Markers/TruckBed") as Node3D).global_position.y
	for b in truck_bodies:
		if absf(b.global_position.y - bed_y) > 0.03:
			_fail("트럭 화물 %s 높이 %.3f (적재함 %.3f)" % [b.name, b.global_position.y, bed_y])
	print("stack: base %s mid %s top %s  truck bed y=%.3f" % [base.global_position, mid.global_position, top.global_position, bed_y])


## 포크 시험: 0.10 × 0.05 × 1.02 m 포크 2개, 중심 x=±0.30, 높이 0.04~0.09 m.
func _fork_test() -> void:
	_map.spawn_cargo("empty", 0)
	var cargo_root := _map.get_node("Cargo")
	var pallet := PalletBuilder.build("sacks", "f1")
	pallet.position = Vector3(30, 0.005, 26)
	cargo_root.add_child(pallet)
	var forks := AnimatableBody3D.new()
	forks.name = "TestForks"
	forks.collision_layer = Contracts.LAYER_FORKS
	forks.collision_mask = Contracts.LAYER_CARGO
	forks.sync_to_physics = true
	for sx in [-0.30, 0.30]:
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(0.10, 0.05, 1.02)
		cs.shape = bs
		cs.position = Vector3(sx, 0, 0.51)
		forks.add_child(cs)
	# 포크 뿌리가 팔레트 남쪽(+Z) 1.2 m 밖에서 북쪽(−Z)으로 진입: 포크 +Z가 −Z 월드를 향하도록 yaw 180°
	forks.transform = Transform3D(Basis(Vector3.UP, PI), Vector3(30, 0.065, 26 + 0.55 + 1.2))
	root.add_child(forks)
	await _steps(30)
	var p0 := pallet.global_position
	var sensor := pallet.get_node("PocketSensor") as Area3D
	var detected := false
	# 1.0 m 진입(0.5 m/s)
	for i in range(120):
		forks.position.z -= 1.0 / 120.0
		await physics_frame
		if sensor.get_overlapping_bodies().has(forks):
			detected = true
	var push := pallet.global_position.distance_to(p0)
	if not detected:
		_fail("PocketSensor가 포크 진입을 감지하지 못함")
	if push > 0.03:
		_fail("포크 진입 중 팔레트가 밀림 %.3f m (포켓 간섭)" % push)
	# 0.3 m 들어 올리기
	for i in range(90):
		forks.position.y += 0.3 / 90.0
		await physics_frame
	await _steps(30)
	var lift := pallet.global_position.y - p0.y
	if lift < 0.2:
		_fail("포크로 들어 올리지 못함: 팔레트 상승 %.3f m" % lift)
	print("fork: detected=%s push=%.3f lift=%.3f" % [detected, push, lift])
	forks.queue_free()
