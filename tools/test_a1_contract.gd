extends SceneTree
## A1 맵 계약 검사(계획서 A1 6.1). factory_map.tscn 인스턴스 후 마커·그룹·메타·레이어를 확인한다.
## 실행: godot --headless --path game --fixed-fps 60 --script res://tools/test_a1_contract.gd

const MAP := "res://scenes/factory_map.tscn"

var _fails: Array[String] = []


func _initialize() -> void:
	var ps := load(MAP) as PackedScene
	if ps == null:
		printerr("FAIL: cannot load ", MAP)
		quit(1)
		return
	var map := ps.instantiate() as Node3D
	root.add_child(map)
	await process_frame
	_check(map)
	if _fails.is_empty():
		print("PASS test_a1_contract")
		quit(0)
	else:
		for f in _fails:
			printerr("FAIL: ", f)
		quit(1)


func _fail(msg: String) -> void:
	_fails.append(msg)


func _check(map: Node3D) -> void:
	if map.get_node_or_null("Markers/PlayerSpawn") == null:
		_fail("Markers/PlayerSpawn 없음")
	else:
		var sp := map.get_node("Markers/PlayerSpawn") as Node3D
		var fwd := sp.global_transform.basis * Vector3.BACK  # 지게차 +Z
		if fwd.dot(Vector3.RIGHT) < 0.95:
			_fail("PlayerSpawn +Z가 야드 동쪽을 향하지 않음: %s" % fwd)
		for distance in [-2.0, 0.0, 2.0, 12.0]:
			if map.zone_at(sp.position + fwd * distance) != "yard":
				_fail("PlayerSpawn %s m 지점이 일반 주행 구역 밖에 있음" % distance)
	if map.get_node_or_null("Markers/TruckBed") == null:
		_fail("Markers/TruckBed 없음")
	for cam in ["Top", "Dock", "Warehouse", "Gate"]:
		if map.get_node_or_null("Markers/ReplayCams/" + cam) == null:
			_fail("Markers/ReplayCams/%s 없음" % cam)

	# zone
	var ids := {}
	for z in get_nodes_in_group(Contracts.GROUP_ZONE):
		if not (z is Area3D):
			_fail("zone 그룹 노드가 Area3D 아님: %s" % z.name)
			continue
		if not z.has_meta("zone_id"):
			_fail("zone_id 메타 없음: %s" % z.name)
			continue
		ids[String(z.get_meta("zone_id"))] = true
		if (z as Area3D).collision_layer != Contracts.LAYER_TRIGGER:
			_fail("zone %s collision_layer=%d (레이어 8만이어야 함)" % [z.name, (z as Area3D).collision_layer])
	for zid in Contracts.ZONE_IDS:
		if not ids.has(zid):
			_fail("zone_id '%s' 없음" % zid)

	# pallet_slot
	var slots := get_nodes_in_group(Contracts.GROUP_PALLET_SLOT)
	if slots.size() < 20:
		_fail("pallet_slot %d개 (≥20 필요)" % slots.size())
	var seen := {}
	for s in slots:
		for k in ["slot_id", "zone_id", "level"]:
			if not s.has_meta(k):
				_fail("pallet_slot %s 메타 %s 없음" % [s.name, k])
		var sid := String(s.get_meta("slot_id", ""))
		if seen.has(sid):
			_fail("slot_id 중복: %s" % sid)
		seen[sid] = true

	# npc_spawn
	var sources := {}
	var spawns := get_nodes_in_group(Contracts.GROUP_NPC_SPAWN)
	for s in spawns:
		sources[String(s.get_meta("source", ""))] = int(sources.get(String(s.get_meta("source", "")), 0)) + 1
	if spawns.size() < 3:
		_fail("npc_spawn %d개 (≥3 필요)" % spawns.size())
	for src in ["dorm", "guardhouse", "toilet"]:
		if int(sources.get(src, 0)) < 1:
			_fail("npc_spawn source=%s 없음" % src)

	# npc_path
	var paths := get_nodes_in_group(Contracts.GROUP_NPC_PATH)
	if paths.size() < 4:
		_fail("npc_path %d개 (≥4 필요)" % paths.size())
	for p in paths:
		if not (p is Path3D) or not p.has_meta("path_id") or not p.has_meta("crosses_work_zone"):
			_fail("npc_path 형식 오류: %s" % p.name)
		elif (p as Path3D).curve == null or (p as Path3D).curve.point_count < 2:
			_fail("npc_path 점 부족: %s" % p.name)

	# night_light
	var lights := get_nodes_in_group(Contracts.GROUP_NIGHT_LIGHT)
	if lights.is_empty():
		_fail("night_light 없음")
	for l in lights:
		if not (l is Light3D) or not l.has_meta("night_energy"):
			_fail("night_light 형식 오류: %s" % l.name)

	# API
	var placed: Array = map.spawn_cargo("default", 7)
	var again: Array = map.spawn_cargo("default", 7)
	if placed.size() != 8:
		_fail("spawn_cargo default 배치 %d개 (8 기대)" % placed.size())
	if str(placed) != str(again):
		_fail("spawn_cargo 결정성 실패")
	var other: Array = map.spawn_cargo("default", 8)
	if str(other) == str(placed):
		_fail("spawn_cargo 시드가 달라도 같은 배치")
	if map.get_slots("truck_bay").size() != 8:
		_fail("트럭 슬롯 %d개 (8 기대)" % map.get_slots("truck_bay").size())
	if map.get_minimap_zones().is_empty():
		_fail("get_minimap_zones 비어 있음")
	if map.zone_at(Vector3(31, 0, 6)) != "warehouse" or map.zone_at(Vector3(-18, -0.6, 20)) != "road":
		_fail("zone_at 오류")
	print("zones=%d slots=%d spawns=%d paths=%d lights=%d cargo=%s" % [ids.size(), slots.size(), spawns.size(), paths.size(), lights.size(), str(placed.map(func(d): return d["slot_id"]))])
