@tool
extends RefCounted
## 25t 윙바디 트럭. 원점은 차량 중심 지면이며, 캡은 −X, 하역 접근 방향은 −Z다.
## 적재함 바닥(상면 1.25 m)은 레이어 1 정적 면. 바닥 위 pallet_slot 8개(2열 × 4), Markers용 TruckBed 위치 제공.

const PropBuilder := preload("res://scripts/map/prop_builder.gd")
const TruckVisual := preload("res://assets/props/wingbody_truck.glb")
const TRUCK_COATING := preload("res://assets/materials/truck_coating.tres")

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
	var visual := TruckVisual.instantiate() as Node3D
	visual.name = "Visual"
	for part: MeshInstance3D in visual.find_children("*", "MeshInstance3D", true, false):
		part.material_override = TRUCK_COATING
	root.add_child(visual)

	var cab_x0 := -TOTAL_LENGTH * 0.5
	var bed := bed_x_range()
	var bed_cx := (bed.x + bed.y) * 0.5
	var cab_bottom := 0.9
	var box_center_y := BED_HEIGHT + BOX_HEIGHT * 0.5
	# 캡, 적재함 바닥, 하부 섀시, 앞 격벽, 닫힌 뒷문.
	var boxes: Array = [
		[Vector3(cab_x0 + CAB_LENGTH * 0.5, (cab_bottom + CAB_HEIGHT) * 0.5, 0),
			Vector3(CAB_LENGTH, CAB_HEIGHT - cab_bottom, CAB_WIDTH)],
		[Vector3(bed_cx, BED_HEIGHT - 0.15, 0), Vector3(BED_LENGTH, 0.3, BED_WIDTH)],
		[Vector3(bed_cx, 0.75, 0), Vector3(BED_LENGTH, 0.6, 1.4)],
		[Vector3(bed.x + 0.06, box_center_y, 0), Vector3(0.12, BOX_HEIGHT, BED_WIDTH)],
		[Vector3(bed.y - 0.06, box_center_y, 0), Vector3(0.12, BOX_HEIGHT, BED_WIDTH)],
	]

	# 바퀴
	var axles := [cab_x0 + 1.25, bed.y - 3.6, bed.y - 2.4, bed.y - 1.2]
	for ax in axles:
		boxes.append([Vector3(ax, WHEEL_R, 0), Vector3(WHEEL_R * 2.0, WHEEL_R * 2.0, 2.4)])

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
