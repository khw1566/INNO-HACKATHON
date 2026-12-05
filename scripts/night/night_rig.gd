class_name NightRig
extends RefCounted
## 원본: Excavator-Simulation/site-prototype/scripts/night/night_rig.gd
## Attaches night lights/emissive control to ALREADY PLACED assets, by node name.
## No edits to map/building scripts: NightCycle calls rig_scene() after scene load.
## Rules (name contains, case-insensitive):
##   pathlight / lx01 -> warm low OmniLight + emissive follow
##   worklight / lx03           -> cool spot downwards + emissive
##   lit_window / lx02          -> emissive only (window glow; real interior lights = building thread)
## Excavator (node with equip_bucket): 2 headlights on cab, 1 boom work light, 1 cab dome glow.

const LAMP_FIELD := preload("res://scripts/night/night_lamp_field.gd")
const WARM := Color("#ffc680")
const COOL := Color("#dfeaff")


static func rig_scene(cycle: Node, scene: Node) -> void:
	# Gyeongju map: street lamps / poles from data/night/street_lights.json (built once).
	if scene.has_node("Terrain") and scene.has_node("Transport") and not scene.has_meta("night_street_lights"):
		scene.set_meta("night_street_lights", true)
		var field = LAMP_FIELD.new()
		scene.add_child(field)
		field.build(cycle)
	for n in scene.find_children("*", "Node3D", true, false):
		var node := n as Node3D
		if node.has_meta("night_rigged") or node is Light3D:
			continue
		var key := String(node.name).to_lower()
		if key.contains("pathlight") or key.contains("lx01"):
			node.set_meta("night_rigged", true)
			cycle.mark_emissive(node)
			cycle.add_lamp(node, Vector3(0, 0.45, 0), WARM, 1.6, 7.0)
		elif key.contains("worklight") or key.contains("lx03"):
			node.set_meta("night_rigged", true)
			cycle.mark_emissive(node)
			cycle.add_spot(node, Vector3(0, 0, 0.1), -55.0, COOL, 4.0, 10.0, 55.0)
		elif key.contains("lit_window") or key.contains("lx02"):
			node.set_meta("night_rigged", true)
			cycle.mark_emissive(node)
		elif node.has_method("equip_bucket"):
			node.set_meta("night_rigged", true)
			_rig_excavator(cycle, node)


static func _rig_excavator(cycle: Node, machine: Node3D) -> void:
	var cab := machine.get("cab") as Node3D
	var boom := machine.get("boom") as Node3D
	if cab:
		# Cab forward is -Z (BoomPivot sits at z=-0.675). Positions are first estimates.
		cycle.add_spot(cab, Vector3(-0.55, 1.95, -1.1), -12.0, COOL, 6.0, 28.0, 32.0)
		cycle.add_spot(cab, Vector3(0.55, 1.95, -1.1), -12.0, COOL, 6.0, 28.0, 32.0)
	if boom:
		cycle.add_spot(boom, Vector3(0, 0.45, -1.0), -35.0, Color("#fff1d0"), 5.0, 16.0, 50.0)
