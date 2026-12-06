extends SceneTree
## --headless --fixed-fps 60 --script res://tools/test_cargo_spill.gd
## 높은 곳에서 떨어진 팔레트가 땅에 부딪히면 화물이 낱개로 쏟아지는지.

const TestDrive := preload("res://tools/test_a2_common.gd")
const Pallets := preload("res://scripts/map/pallet_builder.gd")
const CargoSpill := preload("res://scripts/vehicle/cargo_spill.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var test := TestDrive.new(self)
	test.setup_world(Transform3D(Basis.IDENTITY, Vector3(0, 0, -20)), true)
	var expect := {"boxes": 8, "sacks": 6, "drums": 4}
	var x := -3.0
	for cargo_type in expect:
		var pallet := Pallets.build(cargo_type, "drop_" + cargo_type)
		pallet.position = Vector3(x, 1.6, 0)
		pallet.rotation = Vector3(0.25, 0.0, 0.1)
		test.world.add_child(pallet)
		x += 3.0
		await physics_frame
		CargoSpill.arm(pallet, "test_drop")
	await test.ticks(150)
	for cargo_type in expect:
		var pieces := test.world.get_tree().get_nodes_in_group(CargoSpill.GROUP).filter(
			func(n: Node) -> bool: return str(n.get_meta("spill_of", "")) == "drop_" + cargo_type)
		var pallet := test.world.get_node("Cargo_drop_" + cargo_type) as RigidBody3D
		test.check(pallet.has_meta("spilled") and pieces.size() == expect[cargo_type],
			"%s spills into %d pieces (%d)" % [cargo_type, expect[cargo_type], pieces.size()])
		test.check(is_equal_approx(pallet.mass, Pallets.PALLET_MASS), "%s pallet keeps only its own mass" % cargo_type)
		var above := pieces.all(func(n: Node) -> bool: return (n as Node3D).global_position.y > -0.2)
		test.check(above, "%s pieces rest on the floor" % cargo_type)
	var calm := Pallets.build("boxes", "calm")
	calm.position = Vector3(0, 0.02, 4)
	test.world.add_child(calm)
	await physics_frame
	CargoSpill.arm(calm, "test_calm")
	await test.ticks(120)
	test.check(not calm.has_meta("spilled"), "pallet resting level does not spill")
	test.finish("test_cargo_spill")
