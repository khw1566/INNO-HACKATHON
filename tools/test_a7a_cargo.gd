extends SceneTree
## A7 에이전트 A · E04 경사로 전진 하강 화물 이탈, E03 다단 화물 상단 이탈.
## godot --headless --path game --fixed-fps 60 --script res://tools/test_a7a_cargo.gd

const TestDrive := preload("res://tools/test_a2_common.gd")
const Pallets := preload("res://scripts/map/pallet_builder.gd")
const StackedLoad := preload("res://scripts/vehicle/stacked_load.gd")

const SLOPE_DEG := 5.5

var events: Array[Dictionary] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var bus := root.get_node("EventBus")
	bus.load_event.connect(func(e: Dictionary) -> void: events.append(e))
	var test := TestDrive.new(self)
	print("E04 · 경사로 전진 하강")
	await _e04(test, "forward_no_tilt", false, 0.0)
	await _e04(test, "forward_back_tilt", false, 1.0)
	await _e04(test, "reverse_descent", true, 0.0)
	print("E03 · 다단 화물 상단")
	await _e03(test, "raised_hard_brake", 0.9, 1.0)
	await _e03(test, "low_hard_brake", 0.0, 1.0)
	test.finish("test_a7a_cargo")


## 진행 방향 +Z로 내려가는 경사면(레이어 1+7).
func _slope(world: Node3D) -> void:
	var body := StaticBody3D.new()
	body.name = "Slope"
	body.collision_layer = Contracts.LAYER_WORLD | Contracts.LAYER_DRIVE
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(60, 0.2, 200)
	cs.shape = box
	body.add_child(cs)
	var b := Basis(Vector3.RIGHT, deg_to_rad(SLOPE_DEG))
	body.transform = Transform3D(b, -b.y * 0.1)
	world.add_child(body)


func _attach_pallet(test: RefCounted, pallet: RigidBody3D) -> void:
	var truck: RigidBody3D = test.vehicle
	pallet.global_transform = Transform3D(truck.global_basis, truck.to_global(Vector3(0.0, 0.25, 1.0)))
	truck.load_model._attach(pallet)


func _fells(load_id := "") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e in events:
		if e.get("kind") == "fell" and (load_id.is_empty() or e.get("load_id") == load_id):
			out.append(e)
	return out


func _warnings(event_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e in events:
		if e.get("kind") == "slip_warning" and e.get("event_id") == event_id:
			out.append(e)
	return out


func _e04(test: RefCounted, label: String, facing_uphill: bool, tilt: float) -> void:
	events.clear()
	var b := Basis(Vector3.RIGHT, deg_to_rad(SLOPE_DEG))
	if facing_uphill:
		b = b * Basis(Vector3.UP, PI)
	test.setup_world(Transform3D(b, Vector3(0, 0.02, 0)), true, false)
	_slope(test.world)
	var truck: RigidBody3D = test.vehicle
	truck.hydraulics.reset(0.14, tilt)
	test.input.parking_brake = true
	await test.ticks(5)
	var pallet := Pallets.build("drums", "e04_" + label)
	test.world.add_child(pallet)
	_attach_pallet(test, pallet)
	await test.ticks(60)
	await test.start_engine(-1 if facing_uphill else 1)
	# 액셀 없이 경사로 굴러 내려간 뒤(엔진 브레이크) 끝까지 제동.
	await test.ticks(150)
	var speed_before: float = test.state().speed_kmh
	var max_ratio := 0.0
	test.input.service_brake = 1.0
	for i in 150:
		await physics_frame
		max_ratio = maxf(max_ratio, truck.cargo_stability.e04_ratio)
	var fells := _fells(pallet.get_meta("cargo_id"))
	print("  %s: speed %.2f km/h, max ratio %.2f, slope %.1f°, fell %d, warnings %d" % [label, speed_before,
		max_ratio, truck.cargo_stability.slope_deg, fells.size(), _warnings("E04").size()])
	match label:
		"forward_no_tilt":
			test.check(speed_before > 1.0, "E04 forward descent is moving before braking")
			test.check(fells.size() == 1 and fells[0].get("event_id") == "E04"
				and fells[0].get("cause") == "ramp_forward_descent", "E04 pallet slides off on forward descent braking")
			if fells.size() == 1:
				var e := fells[0]
				test.check(e.get("target_id") == pallet.get_meta("cargo_id") and e.has("slope_deg")
					and int(e.get("tick", -1)) >= 0, "E04 event carries tick, target, cause and slope")
				test.check(bool(e.get("warned")) and int(e.get("warn_tick", -1)) <= int(e["tick"]),
					"E04 pre-warning recorded before the fall")
			test.check(not truck.load_model.is_attached(), "E04 load detached")
		"forward_back_tilt":
			test.check(speed_before > 1.0, "E04 back-tilt run descends forward")
			test.check(fells.is_empty() and truck.load_model.is_attached(), "E04 full back tilt keeps the load on forward descent")
		"reverse_descent":
			test.check(speed_before < -1.0, "E04 reverse run descends backward")
			test.check(fells.is_empty() and truck.load_model.is_attached() and truck.cargo_stability.e04_ratio == 0.0,
				"E04 reverse descent never evaluates a slide")
	test.check(not truck.tipped, "E04 %s stays upright" % label)
	test.world.queue_free()
	await process_frame


func _e03(test: RefCounted, label: String, lift_target: float, brake: float) -> void:
	events.clear()
	test.setup_world(Transform3D.IDENTITY, true)
	var truck: RigidBody3D = test.vehicle
	truck.hydraulics.reset(0.14)
	await test.ticks(5)
	var xf := Transform3D(truck.global_basis, truck.to_global(Vector3(0.0, 0.25, 1.0)))
	var pallet := StackedLoad.spawn(test.world, "e03_" + label, xf)
	var top: RigidBody3D = pallet.get_meta("stack_top_body")
	truck.load_model._attach(pallet)
	await test.ticks(2)
	test.check(truck.cargo_stability.has_stack_top() and top.freeze, "E03 %s stack top bound to the carried pallet" % label)
	test.check(is_equal_approx(truck.mass, 2600.0 + 325.0 + StackedLoad.TOP_MASS), "E03 vehicle mass includes the stack top")
	await test.start_engine()
	if lift_target > 0.14:
		test.input.lift = 1.0
		for i in 400:
			if truck.hydraulics.lift >= lift_target:
				break
			await physics_frame
		test.input.lift = 0.0
	await test.ticks(30)
	test.input.gear = 3
	test.input.throttle = 0.7
	for i in 600:
		if test.state().speed_kmh >= 6.0:
			break
		await physics_frame
	var speed_before: float = test.state().speed_kmh
	test.input.throttle = 0.0
	test.input.service_brake = brake
	var max_ratio := 0.0
	for i in 150:
		await physics_frame
		max_ratio = maxf(max_ratio, truck.cargo_stability.e03_ratio)
	await test.ticks(90)
	var top_id := str(top.get_meta("cargo_id"))
	var fells := _fells()
	print("  %s: lift %.2f, speed %.2f km/h, max ratio %.2f, fell %d, warnings %d" % [label, truck.hydraulics.lift,
		speed_before, max_ratio, fells.size(), _warnings("E03").size()])
	test.check(speed_before >= 5.5, "E03 %s reaches 6 km/h before braking" % label)
	if label == "raised_hard_brake":
		test.check(fells.size() == 1 and fells[0].get("load_id") == top_id and fells[0].get("event_id") == "E03",
			"E03 only the stack top falls (one fell event)")
		if fells.size() == 1:
			var e := fells[0]
			test.check(bool(e.get("partial")) and e.get("parent_load_id") == pallet.get_meta("cargo_id")
				and str(e.get("cause", "")).begins_with("stack_top_"), "E03 event carries parent load and cause")
			test.check(bool(e.get("warned")), "E03 pre-warning recorded before the fall")
		test.check(truck.load_model.is_attached() and truck.load_model.attached == pallet, "E03 pallet stays on the forks")
		test.check(not top.freeze and top.global_position.y < pallet.global_position.y + 1.0,
			"E03 stack top left the stack: top y %.2f, pallet y %.2f" % [top.global_position.y, pallet.global_position.y])
		test.check(is_equal_approx(truck.mass, 2600.0 + 325.0), "E03 vehicle mass drops by the stack top")
	else:
		test.check(fells.is_empty() and truck.cargo_stability.has_stack_top(), "E03 low fork braking keeps the stack top")
	test.check(_fells(str(pallet.get_meta("cargo_id"))).is_empty(), "E03 %s does not trigger E04/pallet fall" % label)
	test.check(not truck.tipped, "E03 %s stays upright" % label)
	test.world.queue_free()
	await process_frame
