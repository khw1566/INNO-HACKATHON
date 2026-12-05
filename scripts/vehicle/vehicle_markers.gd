class_name VehicleMarkers
extends RefCounted
## 시각 리그 마커 조회를 한 곳에 모은다(A2 위험 대응). 리그(외부 ForkliftRig 또는 플레이스홀더)에
## 마커가 없으면 플레이스홀더 기본 좌표로 대체 노드를 만들고 경고를 출력한다.

const FALLBACK := {
	"EyePoint": Vector3(0, 1.95, -0.85),
	"ForkTip": Vector3(0.3, 0.12, 1.5),
	"MastHinge": Vector3(0, 0.35, 0.3),
	"HeadlampMount_L": Vector3(0.42, 2.02, -0.14),
	"HeadlampMount_R": Vector3(-0.42, 2.02, -0.14),
	"BeaconMount": Vector3(0, 2.17, -1.05),
	"ExhaustOutlet": Vector3(-0.4, 1.05, -1.9),
}

## 리그 하위 노드 이름(마커 외 자세 노드). 외부 리그와 플레이스홀더 모두 이 이름을 쓴다.
const POSE_NODES := ["ForkMount", "Carriage", "OuterMast", "InnerMast", "ForkTineL", "ForkTineR"]
const ALIASES := {"EyePoint": "DriverView", "ForkTineL": "ForkL", "ForkTineR": "ForkR"}


## 두 리그의 마커 이름을 같은 API로 찾는다.
static func find(visual: Node, node_name: String) -> Node3D:
	if visual == null:
		return null
	var n := visual.find_child(node_name, true, false) as Node3D
	if n == null and ALIASES.has(node_name):
		n = visual.find_child(ALIASES[node_name], true, false) as Node3D
	return n


## 마커를 찾고, 없으면 대체 Marker3D를 visual 아래에 만든다.
static func require(visual: Node3D, node_name: String) -> Node3D:
	var n := find(visual, node_name)
	if n != null:
		return n
	push_warning("VehicleMarkers: '%s' not found in rig, using placeholder default" % node_name)
	var m := Marker3D.new()
	m.name = node_name
	m.position = FALLBACK.get(node_name, Vector3.ZERO)
	visual.add_child(m)
	return m
