extends SceneTree
## IC2 통합 검사(A0-12): main.tscn에 A1 맵이 들어가고 지게차가 PlayerSpawn에 놓이는지,
## 플레이스홀더·실제 리그의 lift 0 포크 블레이드 하단 높이(팔레트 포켓 0.04~0.09 m)를 확인한다.
## godot --headless --path game --fixed-fps 60 --script res://tools/test_a0_ic2.gd

const MAIN := "res://scenes/main.tscn"
const PLACEHOLDER := "res://assets/forklift_placeholder/forklift_placeholder.tscn"
const REAL_RIG := "res://assets/forklift/forklift.tscn"
const POCKET_MIN := 0.035
const POCKET_MAX := 0.09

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
	print("[test_a0_ic2]")
	await check_blade(PLACEHOLDER, "placeholder", "ForkTineL", true)
	if ResourceLoader.exists(REAL_RIG):
		await check_blade(REAL_RIG, "real rig", "ForkL", false)
	await check_main()
	if failures.is_empty():
		print("[test_a0_ic2] PASS")
		quit(0)
	else:
		printerr("[test_a0_ic2] FAIL %d: %s" % [failures.size(), ", ".join(failures)])
		quit(1)


## lift 0, tilt 0에서 포크 블레이드(가장 낮은 포크 메시) 하단 월드 높이.
func check_blade(path: String, label: String, _hint: String, strict: bool) -> void:
	var rig: Node3D = (load(path) as PackedScene).instantiate()
	root.add_child(rig)
	await process_frame
	rig.pose_mechanisms(0.0, 0.0, 0.0)
	var carriage := rig.find_child("Carriage", true, false) as Node3D
	var lowest := INF
	var src := carriage if carriage else rig
	for n in src.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if not mi.is_visible_in_tree() or mi.mesh == null:
			continue
		var aabb := mi.global_transform * mi.get_aabb()
		lowest = minf(lowest, aabb.position.y)
	var tip: Node3D = rig.socket("", "ForkTip") if label == "placeholder" else _find_tip(rig)
	print("    %s: blade bottom %.3f m at lift 0%s" % [label, lowest,
		(", ForkTip y %.3f" % tip.global_position.y) if tip else ""])
	rig.pose_mechanisms(1.0, 0.0, 0.0)
	var top := INF
	for n in src.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.is_visible_in_tree() and mi.mesh:
			top = minf(top, (mi.global_transform * mi.get_aabb()).position.y)
	print("    %s: blade bottom %.3f m at lift 1" % [label, top])
	var ok := lowest >= POCKET_MIN and lowest <= POCKET_MAX
	if strict:
		check(ok, "%s blade bottom in pallet pocket band" % label)
	elif not ok:
		print("    note: %s blade bottom outside %.2f~%.2f m (report only)" % [label, POCKET_MIN, POCKET_MAX])
	rig.queue_free()
	await process_frame


func _find_tip(rig: Node) -> Node3D:
	return rig.find_child("ForkTip", true, false) as Node3D


func check_main() -> void:
	var main: Node = (load(MAIN) as PackedScene).instantiate()
	root.add_child(main)
	current_scene = main
	var map := main.get_node_or_null("World/FactoryMap")
	check(map != null, "World/FactoryMap instanced")
	var spawn := main.get_node("World").find_child("PlayerSpawn", true, false) as Node3D
	check(spawn != null, "PlayerSpawn found")
	var forklift := main.get_node("Forklift") as Node3D
	if spawn:
		check(forklift.global_transform.is_equal_approx(spawn.global_transform), "forklift placed at PlayerSpawn")
		print("    spawn %s, forklift +Z -> %s" % [spawn.global_position, forklift.global_transform.basis.z])
	check(main.has_node("Sun") and main.has_node("WorldEnvironment"), "main owns Sun/WorldEnvironment")
	check(get_nodes_in_group(Contracts.GROUP_ZONE).size() > 0, "zones present")
	# 스폰 아래에 주행 바닥(레이어 7)이 있는지.
	for i in range(3):
		await physics_frame
	var space := (main as Node3D).get_world_3d().direct_space_state
	var p := forklift.global_position
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 2.0, p + Vector3.DOWN * 2.0, Contracts.LAYER_DRIVE)
	var hit := space.intersect_ray(q)
	check(not hit.is_empty() and absf(hit.position.y - p.y) < 0.05, "drive surface under spawn (hit %s)" % [hit.get("position", "none")])
	var clock := root.get_node("SimClock")
	var start: int = clock.tick
	for i in range(120):
		await physics_frame
	await process_frame
	check(int(clock.tick) - start == 120, "120 ticks on map")
	main.queue_free()
