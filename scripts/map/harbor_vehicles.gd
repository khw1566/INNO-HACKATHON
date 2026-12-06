extends RefCounted
## Meshy 차량 외형을 +Z 전진 방향과 지면 높이에 맞춘다. 물리 차량은 이 외형을 자식으로 사용한다.

const Props := preload("res://scripts/map/prop_builder.gd")
const VEHICLES := {
	"terminal_tractor": {
		"length": 4.75,
		"markers": {"FifthWheel": Vector3(0, 1.37, -1.29), "RearTow": Vector3(0, 0.49, -2.36)},
	},
	"container_chassis": {
		"size": Vector3(2.55, 1.46, 12.55),
		"pitch": 4.5,
		"markers": {"Kingpin": Vector3(0, 1.20, 5.70), "ContainerMount": Vector3(0, 1.40, 0)},
	},
	"flatbed_cart": {
		"length": 3.65,
		"markers": {"TowEye": Vector3(0, 0.43, 1.78), "RearTow": Vector3(0, 0.39, -1.75), "Payload": Vector3(0, 0.66, -0.18)},
	},
	"electric_cart": {
		"length": 2.95,
		"markers": {"Payload": Vector3(0, 0.68, -0.90)},
	},
}
const BASE := "res://assets/harbor/vehicles/"


static func add_visual(parent: Node3D, asset: String, at: Vector3, heading := 0.0) -> Node3D:
	if not VEHICLES.has(asset):
		push_error("Unknown harbor vehicle: %s" % asset)
		return null
	var scene := load(BASE + asset + ".glb") as PackedScene
	if scene == null:
		return null
	var spec: Dictionary = VEHICLES[asset]
	var root := Node3D.new()
	root.name = asset.to_pascal_case()
	root.position = at
	root.rotation_degrees.y = heading
	var visual := scene.instantiate() as Node3D
	# Meshy 네 모델은 전방이 -X다. 축을 보정한 상위 노드에서 미터 단위로 스케일한다.
	var oriented := Node3D.new()
	oriented.name = "Visual"
	var alignment := Node3D.new()
	alignment.name = "SourceAlignment"
	alignment.basis = Basis(Vector3.UP, PI * 0.5) * Basis(Vector3.BACK, deg_to_rad(spec.get("pitch", 0.0)))
	alignment.add_child(visual)
	oriented.add_child(alignment)
	root.add_child(oriented)
	var bounds := Props.aabb_of(root)
	if bounds.size.z <= 0.001:
		root.free()
		push_error("Invalid harbor vehicle dimensions: %s" % asset)
		return null
	var scale_factor := Vector3.ONE * (float(spec.get("length", 1.0)) / bounds.size.z)
	if spec.has("size"):
		scale_factor = spec.size / bounds.size
	var center := bounds.get_center()
	oriented.scale = Vector3.ONE * scale_factor
	oriented.position = -Vector3(center.x, bounds.position.y, center.z) * scale_factor
	for marker_name in spec.markers:
		var marker := Marker3D.new()
		marker.name = marker_name
		marker.position = spec.markers[marker_name]
		root.add_child(marker)
	parent.add_child(root, true)
	return root
