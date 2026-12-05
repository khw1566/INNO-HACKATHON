@tool
extends RefCounted
## 창고 벽과 야드 가장자리의 고정 소품. 슬롯, 보행로, 셔터 개구부 밖에 둔다.

const PropBuilder := preload("res://scripts/map/prop_builder.gd")
const PalletBuilder := preload("res://scripts/map/pallet_builder.gd")
const CONE := "res://assets/reuse/props/traffic-cone.glb"


static func build(parent: Node3D) -> void:
	var root := Node3D.new()
	root.name = "YardDressing"
	parent.add_child(root)

	var stacks := [
		["WestEmptyPallets", "empty", Vector3(16.5, 0, 12.76), -9.0, 3],
		["WarehouseCrates", "boxes", Vector3(30.4, 0, 12.77), -8.0, 1],
		["WarehouseDrums", "drums", Vector3(32.0, 0, 12.76), 7.0, 1],
		["WarehouseEmptyPallets", "empty", Vector3(33.7, 0, 12.76), 5.0, 2],
		["FenceDrums", "drums", Vector3(63.0, 0, 42.4), 7.0, 1],
		["FenceCrates", "boxes", Vector3(64.4, 0, 42.6), -4.0, 1],
	]
	for stack in stacks:
		var label: String = stack[0]
		var cargo: String = stack[1]
		var point: Vector3 = stack[2]
		var size: Vector3 = PalletBuilder.CARGO_TYPES[cargo]["size"]
		size.x = PalletBuilder.PALLET_SIZE.x
		size.z = PalletBuilder.PALLET_SIZE.z
		size.y += PalletBuilder.PALLET_SIZE.y * int(stack[4])
		var xf := PropBuilder.yaw_xf(point, stack[3])
		for level in range(stack[4]):
			var layer_xf := xf.translated(Vector3.UP * level * PalletBuilder.PALLET_SIZE.y)
			PalletBuilder.place_static_visual(root, "%s%d" % [label, level + 1], cargo, layer_xf)
		PropBuilder.static_boxes(root, label + "Collision", Contracts.LAYER_WORLD,
			[[Vector3.UP * size.y * 0.5, size]], xf)

	for point in [Vector3(17.6, 0, 12.78), Vector3(29.45, 0, 12.87), Vector3(34.66, 0, 13.0)]:
		PropBuilder.place_glb(root, CONE, "WarehouseCone", PropBuilder.yaw_xf(point, 0.0),
			0.52, 1, Vector3(0.3, 0.52, 0.3), PropBuilder.color("steel_orange"))
