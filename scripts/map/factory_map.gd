@tool
extends Node3D
## 중소기업 소규모 공장 맵(scenes/factory_map.tscn) 빌더. 원점 = 부지 북서쪽 모서리 지면, +X 동쪽, +Z 남쪽.
## 맵 계약(전체 계획서 5.9): Markers/PlayerSpawn, 그룹 zone·pallet_slot·npc_spawn·npc_path·night_light, Markers/TruckBed, Markers/ReplayCams/*.
## 생성 노드는 씬에 저장하지 않는다(owner 미지정). 다른 트랙은 그룹과 아래 공개 함수만 사용한다.

const PropBuilder := preload("res://scripts/map/prop_builder.gd")
const PalletBuilder := preload("res://scripts/map/pallet_builder.gd")
const RackBuilder := preload("res://scripts/map/rack_builder.gd")
const WarehouseBuilder := preload("res://scripts/map/warehouse_builder.gd")
const TruckBuilder := preload("res://scripts/map/truck_builder.gd")

const REUSE := "res://assets/reuse/props/"
const ROAD_Y := -0.60
const SITE_SIZE := Vector2(70.0, 44.0)
const BACKGROUND_BAND := 15.0
const FENCE_X_WEST := -3.0  # 서쪽 펜스·정문 선(진입로 끝)
const GATE_Z := Vector2(19.5, 26.5)
const RAMP_X := Vector2(-11.0, -3.0)
const RAMP_Z := Vector2(19.0, 27.0)
const ROAD_X := Vector2(-23.0, -14.0)
const RAMP_SEGMENTS := 12
const RAMP_EASE := 1.5
const ROAD_SHOULDER_X := -11.0  # 도로 높이 면이 진입로 시작점까지 이어진다
const PLAYER_SPAWN := Vector3(24.0, 0.0, 16.0)
const SHUTTERS_X := [22.0, 40.0]
const SIDE_DOOR_Z := 6.0
const ZONE_HEIGHT := 6.0
const WALK_WIDTH := 1.2
const VISIBILITY_FAR := 80.0
const SCENERY_CELL := 24.0

## 구역 표(계획서 A1 3장). rect = (중심 X, 중심 Z, 크기 X, 크기 Z). 그리는 순서 = 미니맵 순서.
const ZONES := [
	{"zone_id": "yard", "rect": [35.0, 22.0, 70.0, 44.0], "y": 0.0, "color": "#c9c3b4"},
	{"zone_id": "road", "rect": [-18.5, 20.0, 9.0, 44.0], "y": ROAD_Y, "color": "#55585a"},
	{"zone_id": "ramp", "rect": [-7.0, 23.0, 8.0, 8.0], "y": -0.3, "color": "#8a8d8f"},
	{"zone_id": "guardhouse", "rect": [2.5, 15.0, 4.0, 3.0], "y": 0.0, "color": "#e8dfc8"},
	{"zone_id": "dorm", "rect": [6.0, 5.0, 10.5, 9.0], "y": 0.0, "color": "#e8dfc8"},
	{"zone_id": "warehouse", "rect": [31.0, 6.0, 33.0, 12.0], "y": 0.0, "color": "#7d8b8f"},
	{"zone_id": "loading_dock", "rect": [59.0, 20.0, 13.0, 17.0], "y": 0.0, "color": "#e3b23c"},
	{"zone_id": "truck_bay", "rect": [30.0, 33.5, 16.0, 6.0], "y": 0.0, "color": "#a9b4bb"},
	{"zone_id": "toilet", "rect": [59.0, 33.5, 9.0, 6.0], "y": 0.0, "color": "#e8dfc8"},
]

## 보행 경로(npc_path). 점은 XZ.
const PATHS := [
	{"path_id": "p_dorm_toilet", "crosses_work_zone": true, "points": [[6.0, 10.2], [6.0, 28.0], [54.0, 30.0], [56.0, 30.2]]},
	{"path_id": "p_guard_warehouse", "crosses_work_zone": true, "points": [[3.5, 17.2], [8.0, 16.0], [20.0, 14.0], [22.0, 12.6]]},
	{"path_id": "p_dorm_warehouse", "crosses_work_zone": false, "points": [[11.6, 6.0], [14.1, 6.0]]},
	{"path_id": "p_dock_patrol", "crosses_work_zone": true, "points": [[51.7, 10.7], [66.3, 10.7], [66.3, 29.3], [51.7, 29.3], [51.7, 10.7]]},
	{"path_id": "p_gate_guard", "crosses_work_zone": false, "points": [[-3.0, 23.0], [2.5, 17.2]]},
]

## 인물 등장 지점. yaw: 바라보는 방향(마커 −Z 기준, 0 = 북쪽).
const NPC_SPAWNS := [
	{"source": "dorm", "pos": [6.0, 10.2], "yaw": 180.0},
	{"source": "guardhouse", "pos": [2.5, 17.2], "yaw": 180.0},
	{"source": "toilet", "pos": [56.0, 30.2], "yaw": 0.0},
]

## 랙 열: 창고 안 4열, 통로(셔터 정면) 폭 3.6 m. x = 열 중심, face = 접근 방향(+1 = 동쪽, −1 = 서쪽).
const RACK_ROWS := [
	{"id": "wh_r1", "x": 19.65, "face": 1},
	{"id": "wh_r2", "x": 24.35, "face": -1},
	{"id": "wh_r3", "x": 37.65, "face": 1},
	{"id": "wh_r4", "x": 42.35, "face": -1},
]
const RACK_BAYS := 3
const RACK_Z_CENTER := 5.2

const DOCK_SLOTS := [[55.0, 16.0], [59.0, 16.0], [63.0, 16.0], [55.0, 23.0], [59.0, 23.0], [63.0, 23.0]]
const TRUCK_CENTER := Vector3(30.0, 0.0, 33.5)

## 야간 판정용으로 일부러 조명을 두지 않는 어두운 구역(XZ Rect2: x, z, w, d).
const DARK_AREAS := [[6.0, 30.0, 14.0, 12.0], [40.0, 38.0, 12.0, 6.0]]

@export var auto_spawn_cargo := true
@export var cargo_layout := "default"
@export var cargo_seed := 1
## 재사용 GLB 소품·배경을 만들지 여부(헤드리스 물리 검사 속도용으로 끌 수 있음).
@export var build_scenery := true
@export_tool_button("다시 생성") var rebuild_action := rebuild

var _built := false
var _cargo_root: Node3D
var _zone_bodies: Dictionary = {}  # zone_id → Array[Area3D]


func _ready() -> void:
	rebuild()


## 모든 생성 노드를 지우고 다시 만든다.
func rebuild() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_zone_bodies.clear()
	_build_ground()
	_build_markings()
	_build_buildings()
	WarehouseBuilder.build(self, _zone_rect("warehouse"), SHUTTERS_X, SIDE_DOOR_Z)
	_build_racks()
	_build_truck()
	_build_dock()
	_build_fence()
	_build_markers()
	_build_zones()
	_build_paths()
	_build_lights()
	if build_scenery:
		_build_scenery()
	_cargo_root = Node3D.new()
	_cargo_root.name = "Cargo"
	add_child(_cargo_root)
	_built = true
	if auto_spawn_cargo:
		spawn_cargo(cargo_layout, cargo_seed)
	if not Engine.is_editor_hint():
		var nc := get_node_or_null("/root/NightCycle")
		if nc and nc.has_method("mark_emissive"):
			nc.mark_emissive(self)


# ─────────────────────────── 공개 API ───────────────────────────

## 초기 화물 배치. 같은 layout_id·rng_seed → 같은 배치. 반환: [{cargo_id, slot_id, cargo_type, mass_kg}]
## layout: "default"(창고 랙 0·1단 6개 + 하역장 2개), "dock_only"(하역장 4개), "empty"(없음).
func spawn_cargo(layout_id: String, rng_seed: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _cargo_root == null:
		return out
	for c in _cargo_root.get_children():
		_cargo_root.remove_child(c)
		c.queue_free()
	for s in _all_slots():
		if s.has_meta("occupied_by"):
			s.remove_meta("occupied_by")
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s:%d" % [layout_id, rng_seed])
	var plan: Array = []  # [[zone_id, count]]
	match layout_id:
		"empty":
			plan = []
		"dock_only":
			plan = [["loading_dock", 4]]
		_:
			plan = [["warehouse", 6], ["loading_dock", 2]]
	var n := 0
	for step in plan:
		var cands := get_slots(step[0])
		cands = cands.filter(func(m: Marker3D) -> bool: return not m.has_meta("decor"))
		_shuffle(cands, rng)
		for i in range(mini(int(step[1]), cands.size())):
			n += 1
			var slot: Marker3D = cands[i]
			var cid := "c%02d" % n
			var ctype: String = PalletBuilder.LOADED_TYPES[rng.randi_range(0, PalletBuilder.LOADED_TYPES.size() - 1)]
			var body := PalletBuilder.build(ctype, cid)
			body.transform = _map_xf(slot)
			body.position.y += 0.005
			_cargo_root.add_child(body)
			slot.set_meta("occupied_by", cid)
			out.append({"cargo_id": cid, "slot_id": String(slot.get_meta("slot_id")), "cargo_type": ctype, "mass_kg": float(body.mass)})
	return out


## pallet_slot 마커 목록(slot_id 정렬). zone_id가 비면 전체. usable_only면 포크로 쓸 수 있는 슬롯만(랙 최상단 제외).
func get_slots(zone_id := "", usable_only := true) -> Array[Marker3D]:
	var out: Array[Marker3D] = []
	for m in _all_slots():
		if zone_id != "" and String(m.get_meta("zone_id", "")) != zone_id:
			continue
		if usable_only and not bool(m.get_meta("usable", true)):
			continue
		out.append(m)
	return out


## 미니맵용 구역 사각형. rect는 XZ 평면(Rect2.position = 북서 모서리).
func get_minimap_zones() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for z in ZONES:
		out.append({"zone_id": z["zone_id"], "rect": _zone_rect(z["zone_id"]), "color": Color(z["color"])})
	for p in PATHS:
		var pts: PackedVector2Array = []
		for q in p["points"]:
			pts.append(Vector2(q[0], q[1]))
		out.append({"zone_id": "pedestrian_walk", "rect": _bounds(pts).grow(WALK_WIDTH * 0.5), "color": PropBuilder.color("walk_green"), "polyline": pts, "path_id": p["path_id"]})
	return out


## 맵 좌표 위치가 속한 가장 구체적인 구역 id(작은 사각형 우선, 보행 통로 우선). 밖이면 "".
func zone_at(pos: Vector3) -> String:
	var p := Vector2(pos.x, pos.z)
	for path in PATHS:
		var pts: Array = path["points"]
		for i in range(pts.size() - 1):
			var a := Vector2(pts[i][0], pts[i][1])
			var b := Vector2(pts[i + 1][0], pts[i + 1][1])
			if Geometry2D.get_closest_point_to_segment(p, a, b).distance_to(p) <= WALK_WIDTH * 0.5:
				return "pedestrian_walk"
	var best := ""
	var best_area := INF
	for z in ZONES:
		var r := _zone_rect(z["zone_id"])
		if r.has_point(p) and r.get_area() < best_area:
			best = z["zone_id"]
			best_area = r.get_area()
	return best


## 야간에 일부러 어둡게 둔 구역(XZ).
func get_dark_areas() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for r in DARK_AREAS:
		out.append(Rect2(r[0], r[1], r[2], r[3]))
	return out


# ─────────────────────────── 지면 ───────────────────────────

func _build_ground() -> void:
	var kit := PropBuilder.kit()
	var faces := PackedVector3Array()
	var concrete := PropBuilder.color("concrete")
	var asphalt := PropBuilder.color("asphalt")
	var grass := PropBuilder.color("grass")
	var wall := PropBuilder.color("concrete_dark")
	var b := BACKGROUND_BAND
	var W := SITE_SIZE.x
	var D := SITE_SIZE.y
	var west := ROAD_X.x - b
	# 부지(펜스 안) 콘크리트. 진입로 Z 구간에서 잘라 이웃 면과 모서리를 공유한다(T자 이음매의 유령 충돌 방지).
	for zr in [Vector2(0, RAMP_Z.x), RAMP_Z, Vector2(RAMP_Z.y, D)]:
		_gq(kit, faces, Vector2(0, zr.x), Vector2(W, zr.y), 0.0, concrete)
	# 정문 앞 포장(진입로 끝 ~ 부지)
	_gq(kit, faces, Vector2(RAMP_X.y, RAMP_Z.x), Vector2(0, RAMP_Z.y), 0.0, concrete)
	# 서쪽 녹지 둔덕(진입로 양옆, 높이 0)
	_gq(kit, faces, Vector2(ROAD_SHOULDER_X, -b), Vector2(0, RAMP_Z.x), 0.0, grass)
	_gq(kit, faces, Vector2(ROAD_SHOULDER_X, RAMP_Z.y), Vector2(0, D + b), 0.0, grass)
	# 북·동·남 배경 녹지
	_gq(kit, faces, Vector2(0, -b), Vector2(W + b, 0), 0.0, grass)
	_gq(kit, faces, Vector2(W, 0), Vector2(W + b, D + b), 0.0, grass)
	_gq(kit, faces, Vector2(0, D), Vector2(W, D + b), 0.0, grass)
	# 도로(아스팔트)와 갓길(도로 높이)
	for zr in [Vector2(-b, RAMP_Z.x), RAMP_Z, Vector2(RAMP_Z.y, D + b)]:
		_gq(kit, faces, Vector2(ROAD_X.x, zr.x), Vector2(ROAD_X.y, zr.y), ROAD_Y, asphalt)
		_gq(kit, faces, Vector2(ROAD_X.y, zr.x), Vector2(ROAD_SHOULDER_X, zr.y), ROAD_Y, PropBuilder.color("concrete_dark"))
	_gq(kit, faces, Vector2(west, -b), Vector2(ROAD_X.x, D + b), ROAD_Y, grass)
	# 진입로 경사면(도로 높이 → 부지 높이, X 방향으로 상승). 양 끝 1.5 m는 완화 곡선, 하나의 연속 면.
	for i in range(RAMP_SEGMENTS):
		var xa := lerpf(RAMP_X.x, RAMP_X.y, float(i) / RAMP_SEGMENTS)
		var xb := lerpf(RAMP_X.x, RAMP_X.y, float(i + 1) / RAMP_SEGMENTS)
		var ya := ramp_height(xa)
		var yb := ramp_height(xb)
		_gquad(kit, faces, Vector3(xa, ya, RAMP_Z.x), Vector3(xb, yb, RAMP_Z.x), Vector3(xb, yb, RAMP_Z.y), Vector3(xa, ya, RAMP_Z.y), PropBuilder.color("concrete_dark"))
		# 옆면(경사 가장자리 → 둔덕 높이 0)
		_wall_poly(kit, faces, Vector3(xa, ya, RAMP_Z.x), Vector3(xb, yb, RAMP_Z.x), wall, Vector3.BACK)
		_wall_poly(kit, faces, Vector3(xa, ya, RAMP_Z.y), Vector3(xb, yb, RAMP_Z.y), wall, Vector3.FORWARD)
		# 양옆 연석(시각)
		for z in [RAMP_Z.x + 0.15, RAMP_Z.y - 0.15]:
			var a := Vector3(xa, ya, z)
			var c := Vector3(xb, yb, z)
			var basis := Basis(Vector3.BACK, atan2(c.y - a.y, c.x - a.x))
			kit.box(Vector3.ZERO, Vector3(a.distance_to(c) + 0.02, 0.15, 0.3), PropBuilder.color("curb"), Transform3D(basis, (a + c) * 0.5 + Vector3(0, 0.075, 0)))
	# 옹벽(둔덕 서쪽 면)
	_wall(kit, faces, Vector3(ROAD_SHOULDER_X, ROAD_Y, -b), Vector3(ROAD_SHOULDER_X, ROAD_Y, RAMP_Z.x), 0.0, wall, Vector3.LEFT)
	_wall(kit, faces, Vector3(ROAD_SHOULDER_X, ROAD_Y, RAMP_Z.y), Vector3(ROAD_SHOULDER_X, ROAD_Y, D + b), 0.0, wall, Vector3.LEFT)
	kit.to_instance(self, "GroundVisual", false)

	var body := StaticBody3D.new()
	body.name = "Ground"
	body.collision_layer = Contracts.LAYER_WORLD | Contracts.LAYER_DRIVE
	body.collision_mask = 0
	body.set_meta("kind", "ground")
	var cs := CollisionShape3D.new()
	cs.name = "Surface"
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	cs.shape = shape
	body.add_child(cs)
	add_child(body)


## 수평 사각형(시각 + 충돌 면).
func _gq(kit, faces: PackedVector3Array, a: Vector2, b: Vector2, y: float, col: Color) -> void:
	var p0 := Vector3(minf(a.x, b.x), y, minf(a.y, b.y))
	var p1 := Vector3(maxf(a.x, b.x), y, minf(a.y, b.y))
	var p2 := Vector3(maxf(a.x, b.x), y, maxf(a.y, b.y))
	var p3 := Vector3(minf(a.x, b.x), y, maxf(a.y, b.y))
	_gquad(kit, faces, p0, p1, p2, p3, col)


func _gquad(kit, faces: PackedVector3Array, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, col: Color) -> void:
	kit.quad_up(p0, p1, p2, p3, col)
	faces.append_array(PackedVector3Array([p0, p1, p2, p0, p2, p3]))


## 세로 벽면(바닥 선 a-b에서 높이 top_y까지).
func _wall(kit, faces: PackedVector3Array, a: Vector3, b: Vector3, top_y: float, col: Color, outward: Vector3) -> void:
	var at := Vector3(a.x, top_y, a.z)
	var bt := Vector3(b.x, top_y, b.z)
	_face(kit, a, b, bt, at, col, outward)
	faces.append_array(PackedVector3Array([a, b, bt, a, bt, at]))


## 진입로 옆면 한 칸: 경사 가장자리 a-b에서 둔덕 높이(0)까지.
func _wall_poly(kit, faces: PackedVector3Array, a: Vector3, b: Vector3, col: Color, outward: Vector3) -> void:
	var at := Vector3(a.x, 0.0, a.z)
	var bt := Vector3(b.x, 0.0, b.z)
	if a.y > -0.001 and b.y > -0.001:
		return
	_face(kit, a, b, bt, at, col, outward)
	faces.append_array(PackedVector3Array([a, b, bt, a, bt, at]))


## 진입로 높이(맵 X 좌표). 도로(−0.60) → 부지(0), 양 끝 RAMP_EASE m 포물선 완화, 가운데 직선(약 9.2%).
static func ramp_height(x: float) -> float:
	var length := RAMP_X.y - RAMP_X.x
	var u := clampf(x - RAMP_X.x, 0.0, length)
	var rise := -ROAD_Y
	var m := rise / (length - RAMP_EASE)
	if u < RAMP_EASE:
		return ROAD_Y + m * u * u / (2.0 * RAMP_EASE)
	if u > length - RAMP_EASE:
		var v := length - u
		return -m * v * v / (2.0 * RAMP_EASE)
	return ROAD_Y + m * RAMP_EASE * 0.5 + m * (u - RAMP_EASE)


func _face(kit, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, outward: Vector3) -> void:
	var n := (b - a).cross(c - a)
	if n.length() < 0.0001:
		n = (c - a).cross(d - a)
	# Godot 앞면 = 시계 방향 → cross가 관찰자 반대쪽이어야 앞면
	if n.dot(outward) > 0.0:
		kit._quad(a, d, c, b, outward.normalized(), col)
	else:
		kit._quad(a, b, c, d, outward.normalized(), col)


# ─────────────────────────── 바닥 표시 ───────────────────────────

func _build_markings() -> void:
	var kit := PropBuilder.kit()
	var y := 0.01
	var yellow := PropBuilder.color("lane_yellow")
	var white := PropBuilder.color("lane_white")
	var b := BACKGROUND_BAND
	# 도로 중앙 황색 복선, 가장자리 백선
	var cx := (ROAD_X.x + ROAD_X.y) * 0.5
	kit.flat(Vector2(cx - 0.2, -b), Vector2(cx - 0.08, SITE_SIZE.y + b), ROAD_Y + y, yellow)
	kit.flat(Vector2(cx + 0.08, -b), Vector2(cx + 0.2, SITE_SIZE.y + b), ROAD_Y + y, yellow)
	kit.flat(Vector2(ROAD_X.x + 0.3, -b), Vector2(ROAD_X.x + 0.45, SITE_SIZE.y + b), ROAD_Y + y, white)
	kit.flat(Vector2(ROAD_X.y - 0.45, -b), Vector2(ROAD_X.y - 0.3, SITE_SIZE.y + b), ROAD_Y + y, white)
	# 하역장: 점선 경계 + 빗금 띠
	var dock := _zone_rect("loading_dock")
	_dashed_rect(kit, dock, 0.15, 1.0, 0.6, y, yellow)
	_hatch_band(kit, dock, 0.7, y, yellow)
	for s in DOCK_SLOTS:
		_outline(kit, Rect2(s[0] - 0.75, s[1] - 0.75, 1.5, 1.5), 0.08, y + 0.001, white)
	# 트럭 정차 구역 백색 테두리
	_outline(kit, _zone_rect("truck_bay"), 0.15, y, white)
	# 보행자 통로(녹색)
	for p in PATHS:
		var pts: Array = p["points"]
		for i in range(pts.size() - 1):
			var a := Vector3(pts[i][0], y + 0.002, pts[i][1])
			var c := Vector3(pts[i + 1][0], y + 0.002, pts[i + 1][1])
			kit.strip(a, c, WALK_WIDTH, PropBuilder.color("walk_green"))
			# 통로 가장자리 흰 줄
			var d := (c - a).normalized()
			var side := Vector3(-d.z, 0, d.x) * (WALK_WIDTH * 0.5 + 0.05)
			kit.strip(a + side + Vector3(0, 0.001, 0), c + side + Vector3(0, 0.001, 0), 0.08, white)
			kit.strip(a - side + Vector3(0, 0.001, 0), c - side + Vector3(0, 0.001, 0), 0.08, white)
	# 야드 주 동선 중앙 점선(창고 앞 동서 동선)
	var x := 2.0
	while x < 50.0:
		kit.flat(Vector2(x, 19.9), Vector2(x + 1.5, 20.1), y, yellow)
		x += 3.0
	kit.to_instance(self, "Markings", false)


func _outline(kit, r: Rect2, w: float, y: float, col: Color) -> void:
	kit.flat(r.position, Vector2(r.end.x, r.position.y + w), y, col)
	kit.flat(Vector2(r.position.x, r.end.y - w), r.end, y, col)
	kit.flat(r.position, Vector2(r.position.x + w, r.end.y), y, col)
	kit.flat(Vector2(r.end.x - w, r.position.y), r.end, y, col)


func _dashed_rect(kit, r: Rect2, w: float, dash: float, gap: float, y: float, col: Color) -> void:
	var edges := [
		[r.position, Vector2(r.end.x, r.position.y)], [Vector2(r.end.x, r.position.y), r.end],
		[r.end, Vector2(r.position.x, r.end.y)], [Vector2(r.position.x, r.end.y), r.position],
	]
	for e in edges:
		var a: Vector2 = e[0]
		var b: Vector2 = e[1]
		var len := a.distance_to(b)
		var d := (b - a) / len
		var t := 0.0
		while t < len:
			var t1 := minf(t + dash, len)
			var p0 := a + d * t
			var p1 := a + d * t1
			kit.strip(Vector3(p0.x, y, p0.y), Vector3(p1.x, y, p1.y), w, col)
			t += dash + gap


## 사각형 안쪽 테두리 띠에 45° 빗금.
func _hatch_band(kit, r: Rect2, band: float, y: float, col: Color) -> void:
	var inner := r.grow(-0.25)
	var pitch := 0.9
	var sw := 0.25
	# 북·남 띠
	for edge_z in [inner.position.y, inner.end.y - band]:
		var x := inner.position.x
		while x + band + sw < inner.end.x:
			kit.quad_up(Vector3(x, y, edge_z + band), Vector3(x + sw, y, edge_z + band), Vector3(x + sw + band, y, edge_z), Vector3(x + band, y, edge_z), col)
			x += pitch
	# 서·동 띠
	for edge_x in [inner.position.x, inner.end.x - band]:
		var z := inner.position.y + band
		while z + band + sw < inner.end.y - band:
			kit.quad_up(Vector3(edge_x, y, z), Vector3(edge_x + band, y, z + band), Vector3(edge_x + band, y, z + band + sw), Vector3(edge_x, y, z + sw), col)
			z += pitch


# ─────────────────────────── 건물 ───────────────────────────

func _build_buildings() -> void:
	var root := Node3D.new()
	root.name = "Buildings"
	add_child(root)
	var kit := PropBuilder.kit()
	var boxes: Array = []
	var cream := PropBuilder.color("cream")
	var trim := PropBuilder.color("cream_dark")
	var glass := PropBuilder.color("glass")
	var dark := PropBuilder.color("dark")

	# 직원 기숙사: 2층 크림 건물(남쪽 문 x=6, 동쪽 문 z=6)
	var dorm := _zone_rect("dorm")
	var dh := 6.4
	kit.box_mm(Vector3(dorm.position.x, 0, dorm.position.y), Vector3(dorm.end.x, dh, dorm.end.y), cream)
	kit.box_mm(Vector3(dorm.position.x - 0.1, dh, dorm.position.y - 0.1), Vector3(dorm.end.x + 0.1, dh + 0.5, dorm.end.y + 0.1), trim)
	kit.box_mm(Vector3(dorm.position.x - 0.05, 3.1, dorm.position.y - 0.05), Vector3(dorm.end.x + 0.05, 3.3, dorm.end.y + 0.05), trim)
	boxes.append([Vector3(dorm.get_center().x, (dh + 0.5) * 0.5, dorm.get_center().y), Vector3(dorm.size.x, dh + 0.5, dorm.size.y)])
	# 문(남쪽·동쪽), 차양
	kit.box_mm(Vector3(5.3, 0, dorm.end.y - 0.02), Vector3(6.7, 2.2, dorm.end.y + 0.04), PropBuilder.color("roof_dark"))
	kit.box_mm(Vector3(4.8, 2.5, dorm.end.y), Vector3(7.2, 2.62, dorm.end.y + 1.2), dark)
	kit.box_mm(Vector3(dorm.end.x - 0.02, 0, 5.4), Vector3(dorm.end.x + 0.04, 2.2, 6.6), PropBuilder.color("roof_dark"))
	# 북쪽·동쪽 창(시각). 남쪽 창은 야간 발광 GLB(LX02)로 배치
	for fy in [1.2, 4.3]:
		for wx in [2.5, 9.5]:
			kit.box_mm(Vector3(wx - 0.6, fy, dorm.position.y - 0.04), Vector3(wx + 0.6, fy + 1.1, dorm.position.y + 0.02), glass)
		for wz in [2.5, 8.5]:
			kit.box_mm(Vector3(dorm.end.x - 0.02, fy, wz - 0.5), Vector3(dorm.end.x + 0.04, fy + 1.1, wz + 0.5), glass)

	# 경비소: 기단 + W14 부스
	var gh := _zone_rect("guardhouse")
	kit.box_mm(Vector3(gh.position.x, 0, gh.position.y), Vector3(gh.end.x, 0.15, gh.end.y), trim)
	boxes.append([Vector3(gh.get_center().x, 1.5, gh.get_center().y), Vector3(3.8, 3.0, 2.9)])

	# 화장실 건물(북쪽 문 x=56) + 간이 화장실
	var trect := Rect2(55.0, 31.2, 4.5, 3.2)
	kit.box_mm(Vector3(trect.position.x, 0, trect.position.y), Vector3(trect.end.x, 2.8, trect.end.y), cream)
	kit.box_mm(Vector3(trect.position.x - 0.15, 2.8, trect.position.y - 0.15), Vector3(trect.end.x + 0.15, 3.0, trect.end.y + 0.15), trim)
	kit.box_mm(Vector3(55.5, 0, trect.position.y - 0.04), Vector3(56.5, 2.1, trect.position.y + 0.02), PropBuilder.color("steel_blue"))
	kit.box_mm(Vector3(57.4, 0, trect.position.y - 0.04), Vector3(58.4, 2.1, trect.position.y + 0.02), PropBuilder.color("warn_red"))
	kit.box_mm(Vector3(57.0, 2.2, trect.position.y - 0.04), Vector3(58.8, 2.6, trect.position.y + 0.02), glass)
	boxes.append([Vector3(trect.get_center().x, 1.5, trect.get_center().y), Vector3(trect.size.x, 3.0, trect.size.y)])

	kit.to_instance(root, "Shells")
	PropBuilder.static_boxes(root, "Collision", Contracts.LAYER_BUILDING, boxes)

	PropBuilder.place_glb(root, REUSE + "W14-site-office-booth.glb", "GuardBooth", PropBuilder.yaw_xf(Vector3(gh.get_center().x, 0.15, gh.get_center().y), 180.0), 3.7, 0, Vector3(3.7, 2.8, 2.9), cream)
	PropBuilder.place_glb(root, REUSE + "A032-portable-toilet-cabinet.glb", "PortableToilet", PropBuilder.yaw_xf(Vector3(61.3, 0, 32.6), 0.0), 0.0, 0, Vector3(1.15, 2.3, 1.2), PropBuilder.color("steel_blue"))
	PropBuilder.static_boxes(root, "PortableToiletCollision", Contracts.LAYER_BUILDING, [[Vector3(61.3, 1.15, 32.6), Vector3(1.2, 2.3, 1.3)]])
	# 기숙사 남쪽 발광 창(2층 × 2)
	for fy in [1.0, 4.1]:
		for wx in [2.6, 9.4]:
			PropBuilder.place_glb(root, REUSE + "LX02-lit-window-module.glb", "DormWindow", PropBuilder.yaw_xf(Vector3(wx, fy, dorm.end.y + 0.06), 0.0), 2.0, 0, Vector3(2.0, 1.2, 0.1), glass)
	# 기숙사 실외기
	for z in [2.0, 3.2]:
		PropBuilder.place_glb(root, REUSE + "A057-ac-outdoor-unit.glb", "AcUnit", PropBuilder.yaw_xf(Vector3(dorm.end.x + 0.3, 0, z), 90.0))


# ─────────────────────────── 랙·트럭·하역장 ───────────────────────────

func _build_racks() -> void:
	var root := Node3D.new()
	root.name = "Racks"
	add_child(root)
	var i := 0
	var bollards: Array[Transform3D] = []
	var bollard_boxes: Array = []
	for row in RACK_ROWS:
		var rack := RackBuilder.build(RACK_BAYS, row["id"], "warehouse", 17 + i)
		# 랙 로컬 X(길이) → 월드 Z, 로컬 +Z(앞면) → 월드 ±X
		var yaw := 90.0 if int(row["face"]) > 0 else -90.0
		rack.transform = PropBuilder.yaw_xf(Vector3(row["x"], 0, RACK_Z_CENTER), yaw)
		root.add_child(rack)
		# 통로 쪽 끝(남쪽) 보호 볼라드
		var end_z := RACK_Z_CENTER + float(rack.get_meta("length")) * 0.5 + 0.45
		bollards.append(PropBuilder.yaw_xf(Vector3(row["x"], 0, end_z), 0.0))
		bollard_boxes.append([Vector3(row["x"], 0.45, end_z), Vector3(0.56, 0.9, 0.2)])
		i += 1
	_multimesh_glb(root, REUSE + "W07-protective-bollard.glb", "Bollards", bollards)
	PropBuilder.static_boxes(root, "BollardCollision", Contracts.LAYER_WORLD, bollard_boxes)


func _build_truck() -> void:
	var truck := TruckBuilder.build("truck", "truck_bay")
	truck.transform = Transform3D(Basis.IDENTITY, TRUCK_CENTER)
	add_child(truck)


func _build_dock() -> void:
	var root := Node3D.new()
	root.name = "Dock"
	add_child(root)
	var slots := Node3D.new()
	slots.name = "Slots"
	root.add_child(slots)
	var i := 0
	for s in DOCK_SLOTS:
		i += 1
		var m := Marker3D.new()
		var sid := "dock_%d" % i
		m.name = sid
		# 슬롯 +Z = 접근 방향(서쪽, 야드 쪽)
		m.transform = PropBuilder.yaw_xf(Vector3(s[0], 0, s[1]), -90.0)
		m.set_meta("slot_id", sid)
		m.set_meta("zone_id", "loading_dock")
		m.set_meta("level", 0)
		m.set_meta("usable", true)
		m.set_meta("kind", "floor")
		m.add_to_group(Contracts.GROUP_PALLET_SLOT)
		slots.add_child(m)
	if not build_scenery:
		return
	var dock := _zone_rect("loading_dock")
	var cones: Array[Transform3D] = []
	for c in [dock.position, Vector2(dock.end.x, dock.position.y), dock.end, Vector2(dock.position.x, dock.end.y)]:
		cones.append(PropBuilder.yaw_xf(Vector3(c.x, 0, c.y), 0.0))
	_multimesh_glb(root, REUSE + "traffic-cone.glb", "Cones", cones)
	for z in [13.0, 27.0]:
		PropBuilder.place_glb(root, REUSE + "A021-plastic-road-barrier.glb", "Barrier", PropBuilder.yaw_xf(Vector3(dock.end.x + 1.2, 0, z), 90.0))


# ─────────────────────────── 펜스 ───────────────────────────

func _build_fence() -> void:
	var root := Node3D.new()
	root.name = "Fence"
	add_child(root)
	var W := SITE_SIZE.x
	var D := SITE_SIZE.y
	var xw := FENCE_X_WEST
	# 펜스 선분(정문 구간 제외)
	var runs := [
		[Vector3(xw, 0, 0), Vector3(W, 0, 0)],
		[Vector3(W, 0, 0), Vector3(W, 0, D)],
		[Vector3(W, 0, D), Vector3(xw, 0, D)],
		[Vector3(xw, 0, D), Vector3(xw, 0, GATE_Z.y)],
		[Vector3(xw, 0, GATE_Z.x), Vector3(xw, 0, 0)],
	]
	var panel := 2.48
	var xfs: Array[Transform3D] = []
	var boxes: Array = []
	for r in runs:
		var a: Vector3 = r[0]
		var b: Vector3 = r[1]
		var len := a.distance_to(b)
		var n := maxi(1, int(round(len / panel)))
		var d := (b - a) / len
		var basis := Basis(Vector3.UP, atan2(-d.z, d.x))  # 패널 길이(로컬 X)를 선분 방향으로
		var sx := (len / n) / panel
		for i in range(n):
			var p := a + d * (len / n) * (i + 0.5)
			xfs.append(Transform3D(basis.scaled_local(Vector3(sx, 1, 1)), p))
		var mid := (a + b) * 0.5
		var size := Vector3(absf(b.x - a.x) + 0.1, 2.0, absf(b.z - a.z) + 0.1)
		boxes.append([mid + Vector3(0, 1.0, 0), size])
	if build_scenery:
		var panels := _multimesh_glb(root, REUSE + "A033-chain-link-fence-kit.glb", "Panels", xfs)
		var wire := panels.get_node_or_null("Wire") as MultiMeshInstance3D
		if wire:
			wire.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	PropBuilder.static_boxes(root, "Collision", Contracts.LAYER_WORLD, boxes)
	# 정문(폭 7 m, 개방)
	if build_scenery:
		var gate := PropBuilder.place_glb(root, REUSE + "A034-site-gate-frame.glb", "Gate", PropBuilder.yaw_xf(Vector3(xw, 0, (GATE_Z.x + GATE_Z.y) * 0.5), 90.0), 0.0)
		var sz := PropBuilder.aabb_of(gate).size
		if sz.x > 0.01:
			gate.scale = Vector3((GATE_Z.y - GATE_Z.x) / sz.x, 1.25, 1.0)
	PropBuilder.static_boxes(root, "GatePosts", Contracts.LAYER_WORLD, [
		[Vector3(xw, 1.2, GATE_Z.x - 0.15), Vector3(0.3, 2.4, 0.3)],
		[Vector3(xw, 1.2, GATE_Z.y + 0.15), Vector3(0.3, 2.4, 0.3)],
	])


# ─────────────────────────── 마커·구역·경로 ───────────────────────────

func _build_markers() -> void:
	var markers := Node3D.new()
	markers.name = "Markers"
	add_child(markers)
	var spawn := Marker3D.new()
	spawn.name = "PlayerSpawn"
	# 지게차 로컬 +Z(포크 전방)가 월드 −Z(북쪽, 창고)를 향하도록 yaw 180°
	spawn.transform = PropBuilder.yaw_xf(PLAYER_SPAWN, 180.0)
	markers.add_child(spawn)
	var bed := Marker3D.new()
	bed.name = "TruckBed"
	var truck := get_node_or_null("Truck25t")
	var bc: Vector3 = truck.get_meta("bed_center") if truck else Vector3(0, 1.25, 0)
	bed.transform = Transform3D(Basis(Vector3.UP, PI), TRUCK_CENTER + bc)
	markers.add_child(bed)
	var cams := Node3D.new()
	cams.name = "ReplayCams"
	markers.add_child(cams)
	var cam_defs := {
		"Top": [Vector3(32, 55, 34), Vector3(32, 0, 20)],
		"Dock": [Vector3(46, 9, 40), Vector3(58, 0, 20)],
		"Warehouse": [Vector3(31, 5.5, 11.2), Vector3(31, 0.5, 2)],
		"Gate": [Vector3(-14, 7, 34), Vector3(4, 0, 18)],
	}
	for k in cam_defs:
		var m := Marker3D.new()
		m.name = k
		var pos: Vector3 = cam_defs[k][0]
		var target: Vector3 = cam_defs[k][1]
		m.transform = Transform3D(Basis.looking_at(target - pos, Vector3.UP if absf((target - pos).normalized().y) < 0.99 else Vector3.FORWARD), pos)
		cams.add_child(m)
	var spawns := Node3D.new()
	spawns.name = "NpcSpawns"
	markers.add_child(spawns)
	for s in NPC_SPAWNS:
		var m := Marker3D.new()
		m.name = "Spawn_%s" % s["source"]
		m.transform = PropBuilder.yaw_xf(Vector3(s["pos"][0], 0, s["pos"][1]), s["yaw"])
		m.set_meta("source", s["source"])
		m.add_to_group(Contracts.GROUP_NPC_SPAWN)
		spawns.add_child(m)


func _build_zones() -> void:
	var root := Node3D.new()
	root.name = "Zones"
	add_child(root)
	for z in ZONES:
		var r := _zone_rect(z["zone_id"])
		var area := _zone_area(z["zone_id"], "Zone_%s" % z["zone_id"])
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(r.size.x, ZONE_HEIGHT, r.size.y)
		cs.shape = bs
		cs.position = Vector3(r.get_center().x, float(z["y"]) - 1.0 + ZONE_HEIGHT * 0.5, r.get_center().y)
		area.add_child(cs)
		root.add_child(area)
	for p in PATHS:
		var area := _zone_area("pedestrian_walk", "Zone_walk_%s" % p["path_id"])
		area.set_meta("path_id", p["path_id"])
		var pts: Array = p["points"]
		for i in range(pts.size() - 1):
			var a := Vector3(pts[i][0], 0, pts[i][1])
			var b := Vector3(pts[i + 1][0], 0, pts[i + 1][1])
			var cs := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = Vector3(WALK_WIDTH, ZONE_HEIGHT, a.distance_to(b) + WALK_WIDTH * 0.5)
			cs.shape = bs
			var mid := (a + b) * 0.5 + Vector3(0, ZONE_HEIGHT * 0.5 - 1.0, 0)
			cs.transform = Transform3D(Basis(Vector3.UP, atan2(b.x - a.x, b.z - a.z)), mid)
			area.add_child(cs)
		root.add_child(area)


func _zone_area(zone_id: String, node_name: String) -> Area3D:
	var area := Area3D.new()
	area.name = node_name
	area.collision_layer = Contracts.LAYER_TRIGGER
	area.collision_mask = Contracts.LAYER_FORKLIFT | Contracts.LAYER_NPC
	area.monitorable = false
	area.set_meta("zone_id", zone_id)
	area.add_to_group(Contracts.GROUP_ZONE)
	if not Engine.is_editor_hint():
		area.body_entered.connect(_on_zone_body.bind(true, zone_id))
		area.body_exited.connect(_on_zone_body.bind(false, zone_id))
	if not _zone_bodies.has(zone_id):
		_zone_bodies[zone_id] = []
	_zone_bodies[zone_id].append(area)
	return area


func _on_zone_body(body: Node3D, entered: bool, zone_id: String) -> void:
	var who := _who(body)
	if who == "":
		return
	var eb := get_node_or_null("/root/EventBus")
	if eb and eb.has_method("emit_event"):
		eb.emit_event(&"zone_entered" if entered else &"zone_exited", {"zone_id": zone_id, "who": who})


func _who(body: Node) -> String:
	for n in [body, body.get_parent()]:
		if n == null:
			continue
		if n.is_in_group(Contracts.GROUP_FORKLIFT):
			return "forklift"
		if n.is_in_group(Contracts.GROUP_NPC):
			return String(n.get_meta("npc_id", n.name))
	return ""


func _build_paths() -> void:
	var root := Node3D.new()
	root.name = "Paths"
	add_child(root)
	for p in PATHS:
		var path := Path3D.new()
		path.name = p["path_id"]
		var curve := Curve3D.new()
		for q in p["points"]:
			curve.add_point(Vector3(q[0], 0.0, q[1]))
		path.curve = curve
		path.set_meta("path_id", p["path_id"])
		path.set_meta("crosses_work_zone", p["crosses_work_zone"])
		path.add_to_group(Contracts.GROUP_NPC_PATH)
		root.add_child(path)


# ─────────────────────────── 조명 ───────────────────────────

## 야간 조명(NightCycle 계약: 그룹 night_light, 메타 night_energy). 낮에는 NightCycle이 꺼 둔다.
func _build_lights() -> void:
	var root := Node3D.new()
	root.name = "Lights"
	add_child(root)
	var warm := Color("#ffd9a0")
	var cool := Color("#e8f0ff")
	# 가로등(부지 둘레). 어두운 구역(DARK_AREAS)은 일부러 피한다.
	var lamps := [[-2.0, 18.0, 0.0], [-2.0, 28.0, 0.0], [12.8, 11.5, 0.0], [48.0, 13.0, 180.0], [68.5, 12.0, 180.0], [68.5, 28.0, 180.0], [40.5, 31.0, 0.0]]
	for l in lamps:
		var xf := PropBuilder.yaw_xf(Vector3(l[0], 0, l[1]), l[2])
		if build_scenery:
			PropBuilder.place_glb(root, REUSE + "A037-street-lamp.glb", "StreetLamp", xf, 0.0, 0, Vector3(0.2, 6.7, 0.2), PropBuilder.color("steel_grey"))
		# 램프 헤드: GLB 기준 +X 1.9 m, 높이 6.5 m
		var head := xf * Vector3(1.9, 6.4, 0)
		_night_spot(root, head, Vector3(head.x, 0, head.z), warm, 3.0, 16.0, 55.0)
		PropBuilder.static_boxes(root, "LampPole", Contracts.LAYER_WORLD, [[xf * Vector3(0, 3.0, 0), Vector3(0.25, 6.0, 0.25)]])
	# 창고 셔터 위 작업등
	for sx in SHUTTERS_X:
		var p := Vector3(sx, WarehouseBuilder.SHUTTER_H + 0.9, 12.15)
		if build_scenery:
			PropBuilder.place_glb(root, REUSE + "LX03-garage-wall-worklight.glb", "Worklight", PropBuilder.yaw_xf(p, 0.0))
		_night_spot(root, p + Vector3(0, 0, 0.3), Vector3(sx, 0, 18.0), cool, 2.5, 14.0, 60.0)
	# 창고 내부 천장등 4개(야간) + 주간 보조광 2개(그룹 밖, 항상 켜짐)
	for x in [20.0, 27.0, 35.0, 42.0]:
		_night_omni(root, Vector3(x, 6.2, 6.0), cool, 1.6, 12.0)
	for x in [23.0, 39.0]:
		var fill := OmniLight3D.new()
		fill.name = "WarehouseDayFill"
		fill.position = Vector3(x, 5.5, 6.0)
		fill.light_color = Color("#fff4e0")
		fill.light_energy = 0.8
		fill.omni_range = 16.0
		fill.shadow_enabled = false
		root.add_child(fill)
	# 경비소·기숙사 문·화장실 문 등
	_night_omni(root, Vector3(2.5, 2.8, 17.0), warm, 1.0, 6.0)
	_night_omni(root, Vector3(6.0, 2.4, 10.5), warm, 1.0, 6.0)
	_night_omni(root, Vector3(56.5, 2.4, 30.6), warm, 0.9, 6.0)


func _night_spot(parent: Node, pos: Vector3, target: Vector3, col: Color, energy: float, light_range: float, angle_deg: float) -> SpotLight3D:
	var l := SpotLight3D.new()
	l.name = "NightSpot"
	var dir := target - pos
	l.transform = Transform3D(Basis.looking_at(dir, Vector3.FORWARD if absf(dir.normalized().y) > 0.99 else Vector3.UP), pos)
	l.light_color = col
	l.light_energy = 0.0
	l.spot_range = light_range
	l.spot_angle = angle_deg
	l.spot_attenuation = 1.2
	l.shadow_enabled = false
	l.visible = false
	l.set_meta("night_energy", energy)
	l.add_to_group(Contracts.GROUP_NIGHT_LIGHT)
	parent.add_child(l)
	return l


func _night_omni(parent: Node, pos: Vector3, col: Color, energy: float, light_range: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.name = "NightLamp"
	l.position = pos
	l.light_color = col
	l.light_energy = 0.0
	l.omni_range = light_range
	l.omni_attenuation = 1.6
	l.shadow_enabled = false
	l.visible = false
	l.set_meta("night_energy", energy)
	l.add_to_group(Contracts.GROUP_NIGHT_LIGHT)
	parent.add_child(l)
	return l


# ─────────────────────────── 배경·재사용 소품 ───────────────────────────

func _build_scenery() -> void:
	var root := Node3D.new()
	root.name = "Scenery"
	add_child(root)
	# 전신주(도로 서쪽)
	for z in [-8.0, 12.0, 32.0, 52.0]:
		var pole := PropBuilder.place_glb(root, REUSE + "A038-utility-pole.glb", "UtilityPole", PropBuilder.yaw_xf(Vector3(ROAD_X.x - 1.5, ROAD_Y, z), 90.0))
		_far(pole)
	# 배경 적재물(부지 북동 구석, 하역장 북쪽)
	PropBuilder.place_glb(root, REUSE + "A026-precast-concrete-slabs.glb", "Slabs", PropBuilder.yaw_xf(Vector3(52.0, 0, 3.0), 0.0))
	PropBuilder.place_glb(root, REUSE + "A026-precast-concrete-slabs.glb", "Slabs2", PropBuilder.yaw_xf(Vector3(54.2, 0, 3.0), 0.0))
	PropBuilder.place_glb(root, REUSE + "A031-rebar-bundle.glb", "Rebar", PropBuilder.yaw_xf(Vector3(60.0, 0, 3.0), 0.0))
	PropBuilder.place_glb(root, REUSE + "A031-rebar-bundle.glb", "Rebar2", PropBuilder.yaw_xf(Vector3(60.0, 0.26, 3.1), 4.0))
	PropBuilder.static_boxes(root, "StockCollision", Contracts.LAYER_WORLD, [
		[Vector3(53.1, 0.27, 3.0), Vector3(3.8, 0.54, 1.25)],
		[Vector3(60.0, 0.26, 3.0), Vector3(3.3, 0.52, 0.75)],
	])
	# 도로변 콘크리트 방호벽(진입로 양옆)
	for z in [RAMP_Z.x - 1.5, RAMP_Z.y + 1.5]:
		PropBuilder.place_glb(root, REUSE + "A022-concrete-jersey-barrier.glb", "Jersey", PropBuilder.yaw_xf(Vector3(ROAD_SHOULDER_X - 0.6, ROAD_Y, z), 90.0))
	# 보행 통로 시선 유도봉(야드 횡단 구간)
	var posts: Array[Transform3D] = []
	for x in [12.0, 18.0, 24.0, 42.0, 48.0]:
		var zc := lerpf(28.0, 30.0, (x - 6.0) / 48.0)
		posts.append(PropBuilder.yaw_xf(Vector3(x, 0, zc - WALK_WIDTH * 0.5 - 0.3), 0.0))
	var delineators := _multimesh_glb(root, REUSE + "A069-slim-delineator-post.glb", "Delineators", posts)
	for mesh: MultiMeshInstance3D in delineators.get_children():
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# 나무(배경 띠)
	var trees_round: Array[Transform3D] = []
	var trees_pine: Array[Transform3D] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for i in range(14):
		var x := -1.0 + i * 5.3 + rng.randf_range(-1.0, 1.0)
		var z := -5.0 - rng.randf_range(0.0, 6.0)
		var s := rng.randf_range(0.8, 1.15)
		var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s), Vector3(x, 0, z))
		(trees_pine if i % 3 == 0 else trees_round).append(xf)
	for i in range(8):
		var z := -2.0 + i * 6.2 + rng.randf_range(-1.0, 1.0)
		var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.8, 1.1)), Vector3(SITE_SIZE.x + 5.0 + rng.randf_range(0, 6), 0, z))
		(trees_pine if i % 2 == 0 else trees_round).append(xf)
	for i in range(10):
		var x := 2.0 + i * 7.0 + rng.randf_range(-1.0, 1.0)
		var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.8, 1.1)), Vector3(x, 0, SITE_SIZE.y + 4.0 + rng.randf_range(0, 6)))
		(trees_round if i % 3 else trees_pine).append(xf)
	_build_trees(root, "nr01-tree-round.glb", "TreesRound", trees_round, false)
	_build_trees(root, "nr01-pine-korean.glb", "TreesPine", trees_pine, true)
	# 원경 저층 건물·언덕(박스/저폴리)
	var far_buildings := [[Vector3(10, 0, -16), Vector3(12, 5, 6)], [Vector3(40, 0, -18), Vector3(16, 7, 7)], [Vector3(84, 0, 20), Vector3(6, 6, 14)], [Vector3(-34, ROAD_Y, 8), Vector3(7, 4, 10)]]
	for fb in far_buildings:
		var kit := PropBuilder.kit()
		var p: Vector3 = fb[0]
		var sz: Vector3 = fb[1]
		kit.box(p + Vector3(0, sz.y * 0.5, 0), sz, PropBuilder.color("cream_dark"))
		kit.box(p + Vector3(0, sz.y + 0.15, 0), Vector3(sz.x + 0.3, 0.3, sz.z + 0.3), PropBuilder.color("roof_dark"))
		_far(kit.to_instance(root, "FarBuilding", false))
	var hrng := RandomNumberGenerator.new()
	hrng.seed = 99
	for i in range(7):
		var c := Vector3(-30.0 + i * 22.0, -0.5, -50.0 - hrng.randf_range(0, 15))
		_hill(root, c, hrng.randf_range(18, 28), hrng.randf_range(7, 14), PropBuilder.color("grass").darkened(0.15 + hrng.randf() * 0.1))
	for i in range(4):
		var c := Vector3(110.0 + hrng.randf_range(0, 10), -0.5, -10.0 + i * 22.0)
		_hill(root, c, hrng.randf_range(16, 24), hrng.randf_range(6, 11), PropBuilder.color("grass").darkened(0.18))


## 나무는 구역 단위로 컬링하고, 그림자는 잎과 가지 대신 저폴리 수관으로 계산한다.
func _build_trees(parent: Node3D, asset: String, group_name: String, trees: Array[Transform3D], pine: bool) -> void:
	var groups := Node3D.new()
	groups.name = group_name
	parent.add_child(groups)
	var cells := {}
	for xf in trees:
		var cell := Vector2i(floori(xf.origin.x / SCENERY_CELL), floori(xf.origin.z / SCENERY_CELL))
		if not cells.has(cell):
			var transforms: Array[Transform3D] = []
			cells[cell] = transforms
		cells[cell].append(xf)
	var crown := SphereMesh.new()
	crown.radius = 1.0
	crown.height = 2.0
	crown.radial_segments = 6
	crown.rings = 3
	for cell: Vector2i in cells:
		var transforms: Array[Transform3D] = cells[cell]
		var batch := _multimesh_glb(groups, REUSE + asset, "Cell_%d_%d" % [cell.x, cell.y], transforms)
		for mesh: MultiMeshInstance3D in batch.get_children():
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var shadows := MultiMesh.new()
		shadows.transform_format = MultiMesh.TRANSFORM_3D
		shadows.mesh = crown
		var shapes := [Transform3D(Basis.from_scale(Vector3(2.0, 2.0, 2.0)), Vector3(0, 3.0, 0))]
		if pine:
			shapes = [
				Transform3D(Basis.from_scale(Vector3(2.0, 0.9, 1.75)), Vector3(-1.15, 3.9, 0.25)),
				Transform3D(Basis.from_scale(Vector3(2.2, 0.9, 1.8)), Vector3(1.1, 4.8, -0.4)),
			]
		shadows.instance_count = transforms.size() * shapes.size()
		for i in range(transforms.size()):
			for j in range(shapes.size()):
				shadows.set_instance_transform(i * shapes.size() + j, transforms[i] * shapes[j])
		var proxy := MultiMeshInstance3D.new()
		proxy.name = "CrownShadows"
		proxy.multimesh = shadows
		proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		batch.add_child(proxy)
		_far(batch)


## 6각 저폴리 언덕.
func _hill(parent: Node3D, c: Vector3, r: float, h: float, col: Color) -> void:
	var kit := PropBuilder.kit()
	var seg := 7
	var top := c + Vector3(0, h, 0)
	for i in range(seg):
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var p0 := c + Vector3(cos(a0) * r, 0, sin(a0) * r)
		var p1 := c + Vector3(cos(a1) * r, 0, sin(a1) * r)
		var m0 := c + Vector3(cos(a0) * r * 0.55, h * 0.6, sin(a0) * r * 0.55)
		var m1 := c + Vector3(cos(a1) * r * 0.55, h * 0.6, sin(a1) * r * 0.55)
		kit.quad_up(p0, p1, m1, m0, col)
		kit.quad_up(m0, m1, top, top, col.lightened(0.05))
	_far(kit.to_instance(parent, "Hill", false))


func _far(n: Node) -> void:
	if n == null:
		return
	if n is GeometryInstance3D:
		(n as GeometryInstance3D).visibility_range_end = VISIBILITY_FAR
	for c in n.find_children("*", "GeometryInstance3D", true, false):
		(c as GeometryInstance3D).visibility_range_end = VISIBILITY_FAR


## 반복 소품을 GLB 메시별 MultiMeshInstance3D로 그린다(충돌 없음). 반환: 묶음 Node3D.
func _multimesh_glb(parent: Node, path: String, node_name: String, xfs: Array[Transform3D]) -> Node3D:
	var root := Node3D.new()
	root.name = node_name
	parent.add_child(root)
	if xfs.is_empty() or not ResourceLoader.exists(path):
		return root
	var ps := load(path) as PackedScene
	if ps == null:
		return root
	var inst := ps.instantiate() as Node3D
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		var mesh_inst := mi as MeshInstance3D
		if mesh_inst.mesh == null:
			continue
		var local := _rel_to(mesh_inst, inst)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh_inst.mesh
		mm.instance_count = xfs.size()
		for i in range(xfs.size()):
			mm.set_instance_transform(i, xfs[i] * local)
		var mmi := MultiMeshInstance3D.new()
		mmi.name = String(mesh_inst.name)
		mmi.multimesh = mm
		if mesh_inst.material_override:
			mmi.material_override = mesh_inst.material_override
		root.add_child(mmi)
	inst.free()
	return root


func _rel_to(n: Node3D, ancestor: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = n
	while cur and cur != ancestor:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


# ─────────────────────────── 내부 도우미 ───────────────────────────

func _zone_rect(zone_id: String) -> Rect2:
	for z in ZONES:
		if z["zone_id"] == zone_id:
			var r: Array = z["rect"]
			return Rect2(r[0] - r[2] * 0.5, r[1] - r[3] * 0.5, r[2], r[3])
	return Rect2()


func _bounds(pts: PackedVector2Array) -> Rect2:
	var r := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		r = r.expand(p)
	return r


func _all_slots() -> Array[Marker3D]:
	var out: Array[Marker3D] = []
	for n in find_children("*", "Marker3D", true, false):
		if n.is_in_group(Contracts.GROUP_PALLET_SLOT):
			out.append(n as Marker3D)
	out.sort_custom(func(a: Marker3D, b: Marker3D) -> bool: return String(a.get_meta("slot_id")) < String(b.get_meta("slot_id")))
	return out


## 맵 루트 기준 변환(트리 밖에서도 동작).
func _map_xf(n: Node3D) -> Transform3D:
	return _rel_to(n, self)


func _shuffle(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
