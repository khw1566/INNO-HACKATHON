@tool
extends RefCounted
## 25t 윙바디 트럭 박스 블록아웃. 로컬: 원점 = 차량 중심 지면, 길이 X(캡이 −X 쪽), 날개 개방 측면 = −Z(부지 쪽).
## 적재함 바닥(상면 1.25 m)은 레이어 1 정적 면. 바닥 위 pallet_slot 8개(2열 × 4), Markers용 TruckBed 위치 제공.

const PropBuilder := preload("res://scripts/map/prop_builder.gd")

const BED_HEIGHT := 1.25
const BED_LENGTH := 10.0
const BED_WIDTH := 2.5
const CAB_LENGTH := 2.5
const CAB_HEIGHT := 3.0
const CAB_WIDTH := 2.4
const GAP := 0.2
const BOX_HEIGHT := 2.6  # 적재함 내부 높이(앞 격벽·뒷문틀)
const WHEEL_R := 0.5
const SLOT_ROWS_Z := [-0.6, 0.6]  # −Z(가까운 열), +Z(먼 열)
const SLOT_COUNT_X := 4
const SLOT_PITCH_X := 2.5

const TOTAL_LENGTH := CAB_LENGTH + GAP + BED_LENGTH


static func bed_x_range() -> Vector2:
	var x0 := -TOTAL_LENGTH * 0.5 + CAB_LENGTH + GAP
	return Vector2(x0, x0 + BED_LENGTH)


## 트럭 노드. 하위 Slots/에 pallet_slot 마커, 메타 bed_center(로컬)를 남긴다.
static func build(slot_prefix: String, zone_id: String) -> Node3D:
	var root := Node3D.new()
	root.name = "Truck25t"
	var kit := PropBuilder.kit()
	var cab_col := PropBuilder.color("truck_cab")
	var dark := PropBuilder.color("dark")
	var rubber := PropBuilder.color("rubber")
	var wing_col := PropBuilder.color("truck_wing")
	var boxes: Array = []
	var cab_x0 := -TOTAL_LENGTH * 0.5
	var bed := bed_x_range()
	var bed_cx := (bed.x + bed.y) * 0.5
	var hw := BED_WIDTH * 0.5

	# 섀시·범퍼
	kit.box_mm(Vector3(cab_x0 + 0.3, 0.55, -0.55), Vector3(bed.y, 0.85, 0.55), dark)
	kit.box_mm(Vector3(cab_x0 - 0.1, 0.35, -1.15), Vector3(cab_x0 + 0.15, 0.75, 1.15), dark)
	# 캡
	var cab_bottom := 0.9
	kit.box_mm(Vector3(cab_x0, cab_bottom, -CAB_WIDTH * 0.5), Vector3(cab_x0 + CAB_LENGTH, CAB_HEIGHT, CAB_WIDTH * 0.5), cab_col)
	kit.box_mm(Vector3(cab_x0 - 0.02, 1.9, -1.0), Vector3(cab_x0 + 0.02, 2.75, 1.0), PropBuilder.color("glass"))
	for side in [-1, 1]:
		kit.box_mm(Vector3(cab_x0 + 0.35, 1.9, side * CAB_WIDTH * 0.5 - 0.02), Vector3(cab_x0 + 1.3, 2.7, side * CAB_WIDTH * 0.5 + 0.02), PropBuilder.color("glass"))
	kit.box_mm(Vector3(cab_x0 - 0.04, 1.0, -1.1), Vector3(cab_x0 + 0.02, 1.5, 1.1), PropBuilder.color("steel_grey"))
	boxes.append([Vector3(cab_x0 + CAB_LENGTH * 0.5, (cab_bottom + CAB_HEIGHT) * 0.5 + 0.0, 0), Vector3(CAB_LENGTH, CAB_HEIGHT - cab_bottom, CAB_WIDTH)])

	# 적재함 바닥
	kit.box_mm(Vector3(bed.x, BED_HEIGHT - 0.15, -hw), Vector3(bed.y, BED_HEIGHT, hw), PropBuilder.color("wood"))
	kit.box_mm(Vector3(bed.x, BED_HEIGHT - 0.3, -hw), Vector3(bed.y, BED_HEIGHT - 0.15, hw), dark)
	boxes.append([Vector3(bed_cx, BED_HEIGHT - 0.15, 0), Vector3(BED_LENGTH, 0.3, BED_WIDTH)])
	# 섀시 하부 블록(충돌: 지게차가 적재함 밑으로 파고들지 않게)
	boxes.append([Vector3(bed_cx, 0.75, 0), Vector3(BED_LENGTH, 0.6, 1.4)])
	# 앞 격벽, 뒷문틀, 지붕 용마루
	var top := BED_HEIGHT + BOX_HEIGHT
	kit.box_mm(Vector3(bed.x, BED_HEIGHT, -hw), Vector3(bed.x + 0.12, top, hw), wing_col)
	boxes.append([Vector3(bed.x + 0.06, (BED_HEIGHT + top) * 0.5, 0), Vector3(0.12, BOX_HEIGHT, BED_WIDTH)])
	for side in [-1, 1]:
		kit.box_mm(Vector3(bed.y - 0.12, BED_HEIGHT, side * hw - (0.12 if side > 0 else 0.0)), Vector3(bed.y, top, side * hw + (0.12 if side < 0 else 0.0)), dark)
		boxes.append([Vector3(bed.y - 0.06, (BED_HEIGHT + top) * 0.5, side * (hw - 0.06)), Vector3(0.12, BOX_HEIGHT, 0.12)])
	kit.box_mm(Vector3(bed.y - 0.12, top - 0.15, -hw), Vector3(bed.y, top, hw), dark)
	kit.box_mm(Vector3(bed.x, top - 0.1, -0.1), Vector3(bed.y, top + 0.05, 0.1), dark)
	# 날개(양쪽 모두 위로 개방, 용마루 힌지에서 약 70° 들어 올림)
	for side in [-1, 1]:
		var open_ang := deg_to_rad(70.0)
		var panel := Vector3(BED_LENGTH - 0.2, 0.06, BED_WIDTH * 0.5 + BOX_HEIGHT)
		# 힌지에서 바깥·위쪽으로 뻗는 판: 로컬 −Z(side=-1) 또는 +Z(side=1)
		var dir := Vector3(0, sin(open_ang), side * cos(open_ang))
		var center := Vector3(bed_cx, top, 0) + dir * panel.z * 0.5
		var b := Basis(Vector3.RIGHT, -side * open_ang) if side > 0 else Basis(Vector3.RIGHT, open_ang)
		kit.box(Vector3.ZERO, panel, wing_col, Transform3D(b, center))
	# 측면 낮은 문짝(접힌 상태)
	for side in [-1, 1]:
		kit.box_mm(Vector3(bed.x + 0.15, BED_HEIGHT - 0.55, side * hw - 0.03), Vector3(bed.y - 0.15, BED_HEIGHT - 0.05, side * hw + 0.03), PropBuilder.color("steel_grey"))

	# 바퀴
	var axles := [cab_x0 + 1.25, bed.y - 3.6, bed.y - 2.4, bed.y - 1.2]
	for ax in axles:
		for side in [-1, 1]:
			kit.wheel(Vector3(ax, WHEEL_R, side * 1.0), WHEEL_R, 0.36, rubber, 12)
			kit.wheel(Vector3(ax, WHEEL_R, side * 1.0), WHEEL_R * 0.55, 0.38, PropBuilder.color("steel_grey"), 8)
		boxes.append([Vector3(ax, WHEEL_R, 0), Vector3(WHEEL_R * 2.0, WHEEL_R * 2.0, 2.4)])

	kit.to_instance(root, "Visual")
	PropBuilder.static_boxes(root, "Collision", Contracts.LAYER_WORLD, boxes)

	var slots := Node3D.new()
	slots.name = "Slots"
	root.add_child(slots)
	var n := 0
	for ri in range(SLOT_ROWS_Z.size()):
		for i in range(SLOT_COUNT_X):
			n += 1
			var m := Marker3D.new()
			var sid := "%s_%s%d" % [slot_prefix, "n" if ri == 0 else "f", i + 1]
			m.name = sid
			var x := bed_cx + (i - (SLOT_COUNT_X - 1) * 0.5) * SLOT_PITCH_X
			# 슬롯 +Z = 접근 방향 → 날개가 열린 −Z 쪽을 바라보도록 yaw 180°
			m.transform = Transform3D(Basis(Vector3.UP, PI), Vector3(x, BED_HEIGHT, SLOT_ROWS_Z[ri]))
			m.set_meta("slot_id", sid)
			m.set_meta("zone_id", zone_id)
			m.set_meta("level", 0)
			m.set_meta("usable", true)
			m.set_meta("kind", "truck")
			m.add_to_group(Contracts.GROUP_PALLET_SLOT)
			slots.add_child(m)
	root.set_meta("bed_center", Vector3(bed_cx, BED_HEIGHT, 0))
	return root
