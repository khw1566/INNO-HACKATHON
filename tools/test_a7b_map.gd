extends SceneTree
## A7 B 현장 배치 검사: 공장 맵에 E01·E02 구조물과 E06·E07 구역 마커가 생기고, 표와 위치가 맞는지 확인한다.
## godot --headless --path game --fixed-fps 60 --script res://tools/test_a7b_map.gd

const DockBay := preload("res://scripts/map/accident/dock_bay.gd")

var failures: PackedStringArray = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("  ok  " if ok else "  FAIL ", what)
	if not ok:
		failures.append(what)


func _run() -> void:
	var map: Node3D = load("res://scenes/factory_map.tscn").instantiate()
	map.auto_spawn_cargo = false
	map.build_scenery = false
	root.add_child(map)
	for i in 5:
		await physics_frame
	var sites: Array = map.get_accident_sites()
	var ids: Array = sites.map(func(s: Dictionary) -> String: return str(s["event_id"]))
	_check(ids == ["E01", "E02", "E06", "E07"], "site table lists E01, E02, E06, E07: %s" % [ids])
	var nodes: Array = get_nodes_in_group("accident_site")
	var zone_ids: Array = nodes.map(func(n: Node) -> String: return str(n.get_meta("zone_id", "")))
	for z in ["e01_pipe_bridge", "e02_dock_bay", "e06_powerline", "e07_drum_transfer"]:
		_check(z in zone_ids, "node with zone_id %s in group accident_site" % z)
	var space := map.get_world_3d().direct_space_state
	var e02: Dictionary = sites[1]
	var base := Vector3(e02["pos"][0], 0, e02["pos"][2])
	for lx in [-5.0, 0.5, 1.5, 6.0, 12.0]:
		var p := base + Vector3(lx, 5.0, 0)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p, p + Vector3.DOWN * 10.0, Contracts.LAYER_DRIVE))
		var expect := DockBay.BED_HEIGHT if lx < 0.0 else (DockBay.DECK if lx < DockBay.GAP else DockBay.ramp_height(lx))
		var y: float = hit["position"].y if not hit.is_empty() else -99.0
		_check(absf(y - expect) < 0.05, "E02 drive surface at local x=%.1f: %.3f (expect %.3f)" % [lx, y, expect])
	var foot: Array = e02["ramp_foot"]
	_check(map.zone_at(Vector3(foot[0] + 3.0, 0, foot[2])) in ["yard", ""], "E02 approach area lies in the open yard")
	var e01: Dictionary = sites[0]
	var top := Vector3(e01["pos"][0], 5.0, e01["pos"][2])
	var hit2 := space.intersect_ray(PhysicsRayQueryParameters3D.create(top, top + Vector3.DOWN * 10.0, Contracts.LAYER_BUILDING))
	_check(not hit2.is_empty() and absf(hit2["position"].y - (e01["clearance"] + 0.45)) < 0.05, "E01 beam top above lane centre")
	var low := Vector3(e01["pos"][0], 2.3, e01["pos"][2] - 2.0)
	var hit3 := space.intersect_ray(PhysicsRayQueryParameters3D.create(low, low + Vector3.BACK * 4.0, Contracts.LAYER_BUILDING))
	_check(hit3.is_empty(), "E01 lane is clear below %.2f m" % e01["clearance"])
	if failures.is_empty():
		print("[test_a7b_map] PASS")
		quit(0)
	else:
		printerr("[test_a7b_map] FAIL %d" % failures.size())
		quit(1)
