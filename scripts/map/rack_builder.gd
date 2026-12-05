@tool
extends RefCounted
## 3단 팔레트 랙 한 열을 생성한다. 로컬: 원점 = 열 중심 바닥, 길이 방향 X(베이 나열), 앞면(접근 쪽) +Z.
## 최상단 2.40 m는 포크 최고 높이(약 1.5 m)를 넘으므로 보관 전용(usable=false).

const PropBuilder := preload("res://scripts/map/prop_builder.gd")
const PalletBuilder := preload("res://scripts/map/pallet_builder.gd")
const RACK_SURFACE := preload("res://assets/materials/rack_surface.tres")

const BAY_WIDTH := 3.1
const DEPTH := 1.1
const LEVELS := [0.0, 1.10, 2.40]
const USABLE_LEVELS := [0, 1]
const HEIGHT := 3.4
const POST := 0.09
const BEAM_H := 0.11
const DECK_T := 0.03


## bays개 베이짜리 랙 열. slot_prefix로 slot_id를 만든다. 반환 노드 아래 Slots/에 pallet_slot 마커.
static func build(bays: int, slot_prefix: String, zone_id: String, decor_seed := 0, legacy := false) -> Node3D:
	var root := Node3D.new()
	root.name = "Rack_%s" % slot_prefix
	var bay_width := 2.7 if legacy else BAY_WIDTH
	var levels := [0.0, 1.20, 2.40] if legacy else LEVELS
	var length := bays * bay_width
	var kit := PropBuilder.kit()
	var post_col := PropBuilder.color("steel_blue")
	var beam_col := PropBuilder.color("steel_orange")
	var deck_col := PropBuilder.color("steel_grey")
	var boxes: Array = []
	var hz := DEPTH * 0.5

	# 프레임(기둥 2개 + 가새)
	for i in range(bays + 1):
		var x := -length * 0.5 + i * bay_width
		for z in [hz - POST * 0.5, -hz + POST * 0.5]:
			kit.box(Vector3(x, HEIGHT * 0.5, z), Vector3(POST, HEIGHT, POST), post_col)
			boxes.append([Vector3(x, HEIGHT * 0.5, z), Vector3(POST, HEIGHT, POST)])
		# 측면 가새(시각 전용)
		for y in [0.3, 1.5, 2.7]:
			kit.box(Vector3(x, y, 0), Vector3(POST * 0.5, 0.05, DEPTH - POST), post_col.darkened(0.15))
		# 바닥 받침판
		kit.box(Vector3(x, 0.01, 0), Vector3(0.16, 0.02, DEPTH + 0.06), post_col.darkened(0.3))

	# 단(빔 + 데크). 데크 상면 = 단 높이
	for li in range(1, levels.size()):
		var y: float = levels[li]
		for z in [hz - 0.05, -hz + 0.05]:
			kit.box(Vector3(0, y - BEAM_H * 0.5, z), Vector3(length, BEAM_H, 0.10), beam_col)
		kit.box(Vector3(0, y - DECK_T * 0.5, 0), Vector3(length - POST, DECK_T, DEPTH - 0.2), deck_col)
		boxes.append([Vector3(0, y - DECK_T * 0.5, 0), Vector3(length, DECK_T, DEPTH)])

	# 슬롯 마커
	var slots := Node3D.new()
	slots.name = "Slots"
	root.add_child(slots)
	var rng := RandomNumberGenerator.new()
	rng.seed = decor_seed
	for b in range(bays):
		var bx := -length * 0.5 + (b + 0.5) * bay_width
		for li in range(levels.size()):
			for si in range(2):
				var m := Marker3D.new()
				var sid := "%s_b%d_l%d_%s" % [slot_prefix, b + 1, li, "a" if si == 0 else "b"]
				m.name = sid
				m.position = Vector3(bx + (float(si) - 0.5) * bay_width * 0.5, levels[li], 0)
				m.set_meta("slot_id", sid)
				m.set_meta("zone_id", zone_id)
				m.set_meta("level", li)
				m.set_meta("usable", li in USABLE_LEVELS)
				m.set_meta("kind", "rack")
				m.add_to_group(Contracts.GROUP_PALLET_SLOT)
				slots.add_child(m)
				if not legacy and li in USABLE_LEVELS:
					var guide := m.position + Vector3(0, 0.005, hz + 0.065 if li == 0 else hz - 0.04)
					kit.box(guide, Vector3(0.09, 0.006, 0.10), PropBuilder.color("lane_yellow"))
				# 최상단 보관 전용 단에는 장식 화물(시각 전용)
				if li == 2 and rng.randf() < 0.7:
					_decor_load(kit, m.position, rng)
					m.set_meta("decor", true)

	kit.to_instance(root, "Visual").material_override = RACK_SURFACE
	var body := PropBuilder.static_boxes(root, "Collision", Contracts.LAYER_WORLD, boxes)
	body.set_meta("kind", "rack")
	root.set_meta("length", length)
	return root


static func _decor_load(kit, base: Vector3, rng: RandomNumberGenerator) -> void:
	var wood := Color(PropBuilder.color("wood_dark"), PalletBuilder.SURFACE_WOOD)
	kit.box(base + Vector3(0, 0.075, 0), Vector3(1.1, 0.15, 1.0), wood)
	var h := rng.randf_range(0.5, 0.85)
	var paper := rng.randf() < 0.6
	var col := Color(PropBuilder.color("cardboard"), PalletBuilder.SURFACE_CARDBOARD) if paper \
		else Color(PropBuilder.color("sack"), PalletBuilder.SURFACE_CANVAS)
	kit.box(base + Vector3(0, 0.15 + h * 0.5, 0), Vector3(1.0, h, 0.95), col.darkened(rng.randf_range(0.0, 0.12)))
