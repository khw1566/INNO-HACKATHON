extends Node3D
class_name ForkliftRig
## Articulated asset assembly. Control inputs drive transforms and lamps.

const WORN_ENAMEL := preload("res://assets/materials/forklift_enamel.tres")
const TYRE_RUBBER := preload("res://assets/materials/forklift_rubber.tres")
const WORKED_STEEL := preload("res://assets/materials/forklift_steel.tres")
const CabDisplay := preload("res://assets/forklift/cab_display.gd")
const MAST := "OuterMast"
const INNER := MAST + "/InnerMast"
const CARRIAGE := INNER + "/Carriage"
const CAB := "CabFrame/"
const MAX_STAGE_TRAVEL := 0.75
const MAX_FORK_TRAVEL := 2.0 * MAX_STAGE_TRAVEL
const MAX_SIDE_TRAVEL := 0.12

var _mast_tilt := 0.0
var joints: Dictionary[String, Node3D] = {}
var lamp_materials: Array[StandardMaterial3D] = []
var beacon_material: StandardMaterial3D
var beacon_rotor: Node3D
var side_shift_installed := false
var cockpit_detail_visible := true
var cab_display_viewport: SubViewport
var cab_display: CabDisplay


func _ready() -> void:
	for module_path in ["Chassis/Visual", "Counterweight/Visual", "CabFrame/Visual"]:
		_apply_palette_finish(get_node(module_path), WORN_ENAMEL)
	for module_path in [MAST, "FrontAxle/Visual", "RearAxle/Visual", "TiltCylinderL/Visual", "TiltCylinderR/Visual"]:
		_apply_palette_finish(get_node(module_path), WORKED_STEEL)
	for side in ["L", "R"]:
		_apply_palette_finish(get_node("FrontAxle/FrontWheel" + side), TYRE_RUBBER)
		_apply_palette_finish(get_node("RearAxle/Steer%s/RearWheel%s" % [side, side]), TYRE_RUBBER)
	for entry in [
		["wheel", CAB + "SteeringWheel", "WheelSpin"],
		["horn", CAB + "SteeringWheel", "HornButton"],
		["accelerator", CAB + "Accelerator", "PedalPivot"],
		["brake", CAB + "Brake", "PedalPivot"],
		["key", CAB + "Ignition", "KeyPivot"],
		["direction", CAB + "Direction", "SelectorPivot"],
		["parking", CAB + "ParkingBrake", "LeverPivot"],
		["lift_lever", CAB + "LiftLever", "LeverPivot"],
		["tilt_lever", CAB + "TiltLever", "LeverPivot"],
		["shift_lever", CAB + "SideShiftLever", "LeverPivot"],
		["door", "CabFrame", "DoorHinge"],
		["door_glass", "Glazing", "DoorHinge"],
		["slide", CARRIAGE + "/SideShift", "SideShiftSlide"],
		["fixed_run", INNER + "/Chain", "FixedChainRun"],
		["carriage_run", INNER + "/Chain", "CarriageChainRun"],
		["light_switch", CAB + "Instrument", "HeadlampSwitch"],
		["beacon_switch", CAB + "Instrument", "BeaconSwitch"],
	]:
		joints[entry[0]] = socket(entry[1], entry[2])
	for side in ["L", "R"]:
		joints["front" + side] = socket("FrontAxle/FrontWheel" + side, "WheelSpin")
		joints["rear" + side] = socket("RearAxle/Steer%s/RearWheel%s" % [side, side], "WheelSpin")
		joints["knuckle" + side] = socket("RearAxle", "SteerPivot_" + side)
	for part in ["HeadlampL", "HeadlampR", "Counterweight/TailLampL", "Counterweight/TailLampR"]:
		lamp_materials.append(_instance_emissive(part, "LampLens"))
	beacon_material = _instance_emissive("CabFrame/Beacon", "BeaconLens")
	beacon_rotor = socket("CabFrame/Beacon", "BeaconRotor")
	for side in ["L", "R"]:
		var headlight := SpotLight3D.new()
		headlight.position = Vector3(0, 0, .05)
		headlight.rotation.y = PI
		headlight.light_color = Color(1, .87, .63)
		headlight.spot_range = 7.0
		headlight.spot_angle = 35.0
		get_node("Headlamp" + side).add_child(headlight)
		joints["beam" + side] = headlight
	var sweep := SpotLight3D.new()
	sweep.rotation.x = -.50
	sweep.light_color = Color(1, .55, .12)
	sweep.spot_range = 3.5
	sweep.spot_angle = 40.0
	beacon_rotor.add_child(sweep)
	joints["beacon_beam"] = sweep
	install_side_shift(false)
	pose_mechanisms(0.0, 0.0, 0.0)
	pose_controls(0.0, 0.0, 0.0, 0, 0, true, 0.0, 0.0, 0.0)
	pose_lights(false, 0.0, false, 0.0)
	_mount_cab_display()


func _apply_palette_finish(module: Node, material: ShaderMaterial) -> void:
	for part: MeshInstance3D in module.find_children("*", "MeshInstance3D", true, false):
		for surface in part.mesh.get_surface_count():
			var finish := part.get_active_material(surface) as StandardMaterial3D
			if finish and finish.albedo_texture and finish.albedo_texture.get_height() == 1:
				part.set_surface_override_material(surface, material)


func socket(module_path: String, node_name: String) -> Node3D:
	return get_node(module_path).find_child(node_name, true, false) as Node3D


func _mount_cab_display() -> void:
	var face := socket(CAB + "Instrument", "DisplaySurface") as MeshInstance3D
	if face == null:
		return
	var bounds := face.get_aabb()
	cab_display_viewport = SubViewport.new()
	cab_display_viewport.name = "DisplayViewport"
	cab_display_viewport.size = CabDisplay.RESOLUTION
	cab_display_viewport.disable_3d = true
	cab_display_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	face.add_child(cab_display_viewport)
	cab_display = CabDisplay.new()
	cab_display_viewport.add_child(cab_display)

	var screen := MeshInstance3D.new()
	screen.name = "LiveDisplay"
	var quad := QuadMesh.new()
	# Leave the curved bezel around the flat +Z face of the mesh.
	quad.size = Vector2(bounds.size.x, bounds.size.y) - Vector2(0.014, 0.005)
	screen.mesh = quad
	screen.position = bounds.get_center()
	screen.position.z = bounds.end.z + 0.001
	screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_texture = cab_display_viewport.get_texture()
	screen.material_override = material
	face.add_child(screen)
	pose_instruments(Contracts.VehicleState.new())


func pose_instruments(state: Contracts.VehicleState) -> void:
	if cab_display and cab_display.update_from_state(state) and cockpit_detail_visible:
		cab_display_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _instance_emissive(module_path: String, mesh_name: String) -> StandardMaterial3D:
	var mesh := socket(module_path, mesh_name) as MeshInstance3D
	var material := mesh.get_active_material(0).duplicate() as StandardMaterial3D
	mesh.set_surface_override_material(0, material)
	material.emission_enabled = true
	material.emission = material.albedo_color
	return material


func install_side_shift(installed: bool) -> void:
	side_shift_installed = installed
	get_node(CAB + "SideShiftLever").visible = installed and cockpit_detail_visible
	get_node(CARRIAGE + "/SideShift").visible = installed
	if not installed:
		joints["slide"].position.x = 0.0
	var fork_mount := get_node(CARRIAGE + "/ForkMount") as Node3D
	fork_mount.position.z = .131 if installed else .040
	if not installed:
		fork_mount.position.x = 0.0


func set_cockpit_detail_visible(visible: bool) -> void:
	if cockpit_detail_visible == visible:
		return
	cockpit_detail_visible = visible
	for part in $CabFrame.get_children():
		if part.is_in_group("cockpit_detail"):
			part.visible = visible and (part.name != &"SideShiftLever" or side_shift_installed)
	if cab_display_viewport:
		cab_display_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE if visible else SubViewport.UPDATE_DISABLED


func pose_controls(steering: float, throttle: float, brake: float, key_state: int,
		direction: int, parking: bool, lift: float, tilt: float, shift: float, horn := false) -> void:
	joints["wheel"].rotation.z = clampf(steering, -1, 1) * TAU * .67
	joints["horn"].position.z = .009 if horn else .012
	joints["accelerator"].rotation.x = deg_to_rad(24) * clampf(throttle, 0, 1)
	joints["brake"].rotation.x = deg_to_rad(20) * clampf(brake, 0, 1)
	joints["key"].rotation.z = deg_to_rad(-42 + clampi(key_state, 0, 2) * 42)
	joints["direction"].rotation.x = deg_to_rad(26 * clampi(direction, -1, 1))
	joints["parking"].rotation.x = deg_to_rad(-32 if parking else 0)
	joints["lift_lever"].rotation.x = deg_to_rad(-22) * clampf(lift, -1, 1)
	joints["tilt_lever"].rotation.x = deg_to_rad(-22) * clampf(tilt, -1, 1)
	joints["shift_lever"].rotation.x = deg_to_rad(-22) * clampf(shift, -1, 1)


func pose_wheels(steering: float, wheel_travel: float) -> void:
	var command := clampf(steering, -1, 1)
	var front_travel := wheel_travel / .38
	var rear_travel := wheel_travel / .286
	var axle := $RearAxle
	# Rear wheels turn opposite the requested forward yaw, with distinct inner/outer angles.
	var center := deg_to_rad(41.0) * absf(command)
	for side in ["L", "R"]:
		var sign_of_side: float = 1.0 if side == "L" else -1.0
		var yaw := 0.0
		if center > .0001:
			var radius := 1.55 / tan(center)
			yaw = -signf(command) * atan2(1.55, radius - sign_of_side * signf(command) * .493)
		var knuckle := joints["knuckle" + side]
		knuckle.rotation.y = yaw
		var wheel_mount := axle.get_node("Steer" + side) as Node3D
		wheel_mount.transform = axle.global_transform.affine_inverse() * knuckle.global_transform
		joints["front" + side].rotation.x = front_travel * sign_of_side
		joints["rear" + side].rotation.x = rear_travel * sign_of_side


func pose_mechanisms(lift: float, tilt: float, shift: float) -> void:
	var travel := clampf(lift, 0, 1) * MAX_STAGE_TRAVEL
	var mast := $OuterMast
	var inner := get_node(INNER) as Node3D
	var carriage := get_node(CARRIAGE) as Node3D
	_mast_tilt = deg_to_rad(-8) * clampf(tilt, -1, 1)
	mast.rotation = Vector3(_mast_tilt, 0, 0)  # 출렁임 연출(pose_sway)도 함께 걷어 낸다
	inner.position.y = travel
	carriage.position.y = .041 + travel
	var slide := clampf(shift, -1, 1) * MAX_SIDE_TRAVEL if side_shift_installed else 0.0
	joints["slide"].position.x = slide
	carriage.get_node("ForkMount").position.x = slide
	joints["fixed_run"].scale.y = .845 + travel
	joints["carriage_run"].scale.y = 1.189 - travel
	_pin_cylinder(MAST + "/LiftCylinder", socket(MAST, "LiftBasePin"), socket(INNER, "LiftRodPin"), .583)
	for side in ["L", "R"]:
		_pin_cylinder("TiltCylinder" + side, socket("Chassis", "TiltBasePin_" + side),
			socket(MAST, "TiltRodPin_" + side), .197)


## 렌더 프레임 연출: 마스트를 틸트 각에 더해 앞뒤(pitch)·좌우(roll)로 출렁이게 한다(물리 틱에서 pose_mechanisms가 되돌린다).
func pose_sway(pitch: float, roll: float) -> void:
	var mast := $OuterMast as Node3D
	mast.rotation = Vector3(_mast_tilt + pitch, 0, roll)
	for side in ["L", "R"]:
		_pin_cylinder("TiltCylinder" + side, socket("Chassis", "TiltBasePin_" + side),
			socket(MAST, "TiltRodPin_" + side), .197)


func _pin_cylinder(path: String, base: Node3D, target: Node3D, gland: float) -> void:
	var cylinder := get_node(path) as Node3D
	var parent := cylinder.get_parent() as Node3D
	var base_local := parent.to_local(base.global_position)
	var delta := parent.to_local(target.global_position) - base_local
	var forward := delta.normalized()
	var up := forward.cross(Vector3.RIGHT).normalized()
	cylinder.transform = Transform3D(Basis(up.cross(forward), up, forward), base_local)
	socket(path, "RodSlide").position.z = delta.length()
	var exposed_at_rest := socket(path, "ShaftEnd").position.z
	socket(path, "RodShaft").scale.z = maxf(delta.length() - gland, .005) / exposed_at_rest


func pose_door(open_amount: float) -> void:
	var angle := deg_to_rad(72) * clampf(open_amount, 0, 1)
	joints["door"].rotation.y = angle
	joints["door_glass"].rotation.y = angle


func pose_lights(headlamps: bool, brake: float, beacon: bool, time: float) -> void:
	lamp_materials[0].emission_energy_multiplier = 1.5 if headlamps else .09
	lamp_materials[1].emission_energy_multiplier = lamp_materials[0].emission_energy_multiplier
	lamp_materials[2].emission_energy_multiplier = .08 + (.32 if headlamps else 0.0) + clampf(brake, 0, 1) * 1.6
	lamp_materials[3].emission_energy_multiplier = lamp_materials[2].emission_energy_multiplier
	beacon_material.emission_energy_multiplier = 0.68 + .32 * cos(time * 9.0) if beacon else .1
	beacon_rotor.rotation.y = time * 9.0
	(joints["beacon_beam"] as SpotLight3D).light_energy = 1.8 if beacon else 0.0
	for side in ["L", "R"]:
		(joints["beam" + side] as SpotLight3D).light_energy = 2.0 if headlamps else 0.0
	joints["light_switch"].rotation.x = .14 if headlamps else -.14
	joints["beacon_switch"].rotation.x = .14 if beacon else -.14
