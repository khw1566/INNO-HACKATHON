@tool
extends RefCounted
## A7 신규 사고 이벤트 현장 배치(에이전트 B 소유). factory_map이 _build_accident_sites()에서 build()를 부른다.
## E01·E02는 실제 구조물을 만들고, E06·E07은 에이전트 C가 쓸 구역 정보(Marker3D + 메타)만 둔다.
## 좌표는 맵 좌표(부모 = 맵 루트). 모든 노드는 그룹 "accident_site"와 메타 event_id·zone_id를 가진다.

const OverheadStructure := preload("res://scripts/map/accident/overhead_structure.gd")
const DockBay := preload("res://scripts/map/accident/dock_bay.gd")

const GROUP := "accident_site"

## E01 배관 브리지: 창고 셔터 1(x=22) 바깥 진출로를 동서로 가로지른다. 통과 방향 = 남북(Z).
const E01_PIPE_BRIDGE := {"event_id": "E01", "zone_id": "e01_pipe_bridge", "pos": [22.0, 0.0, 15.0],
	"yaw_deg": 0.0, "span": 7.0, "clearance": 2.40}
## E02 도크 베이: 남쪽 펜스 앞. 적재함 뒤끝(x=14.0), 경사로는 동쪽(+X)으로 내려가 x≈28.9에서 지면.
const E02_DOCK_BAY := {"event_id": "E02", "zone_id": "e02_dock_bay", "pos": [14.0, 0.0, 40.8], "yaw_deg": 0.0}
## E06 가공 고압선(에이전트 C 구현): 전선 경로, 높이, 접근 판정 구역. rect = (x, z, w, d) 북서 모서리 기준.
const E06_POWERLINE := {"event_id": "E06", "zone_id": "e06_powerline", "rect": [40.0, 36.6, 28.0, 3.8],
	"line": [[40.0, 3.2, 38.5], [68.0, 3.2, 38.5]], "voltage_kv": 22.9}
## E07 드럼 운반 구역(에이전트 C 구현): 창고 셔터 2와 하역장 사이. drop_point = 드럼 팔레트 내려놓는 곳.
const E07_DRUM_ZONE := {"event_id": "E07", "zone_id": "e07_drum_transfer", "rect": [44.0, 14.0, 7.0, 12.0],
	"pickup_point": [47.5, 0.0, 15.5], "drop_point": [47.5, 0.0, 24.0]}


static func _v(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


static func build(parent: Node3D) -> Node3D:
	var root := Node3D.new()
	root.name = "AccidentSites"
	parent.add_child(root)

	var e01 := OverheadStructure.new()
	e01.name = "E01_PipeBridge"
	e01.target_id = E01_PIPE_BRIDGE["zone_id"]
	e01.span = E01_PIPE_BRIDGE["span"]
	e01.clearance = E01_PIPE_BRIDGE["clearance"]
	e01.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(E01_PIPE_BRIDGE["yaw_deg"])), _v(E01_PIPE_BRIDGE["pos"]))
	e01.set_meta("zone_id", E01_PIPE_BRIDGE["zone_id"])
	root.add_child(e01)

	var e02 := DockBay.new()
	e02.name = "E02_DockBay"
	e02.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(E02_DOCK_BAY["yaw_deg"])), _v(E02_DOCK_BAY["pos"]))
	e02.set_meta("zone_id", E02_DOCK_BAY["zone_id"])
	root.add_child(e02)

	for site: Dictionary in [E06_POWERLINE, E07_DRUM_ZONE]:
		var m := Marker3D.new()
		var r: Array = site["rect"]
		m.name = str(site["zone_id"])
		m.position = Vector3(float(r[0]) + float(r[2]) * 0.5, 0.0, float(r[1]) + float(r[3]) * 0.5)
		m.set_meta("event_id", site["event_id"])
		m.set_meta("zone_id", site["zone_id"])
		m.set_meta("rect", Rect2(r[0], r[1], r[2], r[3]))
		for k in site:
			if k not in ["event_id", "zone_id", "rect"]:
				m.set_meta(k, site[k])
		m.add_to_group(GROUP)
		root.add_child(m)
	return root


## 현장 정보 목록(B → C·통합 담당 공유용). 노드를 만들지 않고도 읽을 수 있다.
static func site_table() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var foot := DockBay.ramp_foot_x()
	var e02 := E02_DOCK_BAY.duplicate(true)
	e02["ramp_foot"] = [E02_DOCK_BAY["pos"][0] + foot, 0.0, E02_DOCK_BAY["pos"][2]]
	e02["plate_zone_id"] = "e02_dock_plate"
	for s in [E01_PIPE_BRIDGE, e02, E06_POWERLINE, E07_DRUM_ZONE]:
		out.append(s.duplicate(true))
	return out
