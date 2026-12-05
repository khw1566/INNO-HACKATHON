extends RefCounted

const PATH := "user://riverside.save"
const VERSION := 1
const SCENE_META := "mx22_resume_site"
const LOAD_ERROR_META := "mx22_load_error"
const WORLD := ["time","total_cut","lost_volume","dropped_volume","bucket_mix","deposited_mix",
	"airborne_volume","pending_discharge","grain_cursor","grain_pos","grain_vel","grain_life",
	"grain_volume","grain_mix","grain_size","cam_yaw","cam_pitch","cam_range","close","cab_view","cab_look"]
const MACHINE := ["transform","angle","slew","fill","mode","pose_target","phase","travel_speed",
	"blade_down","blade_lowering","grade_mode","grade_height","brace_mode","brace_planted","brace_point"]
const GROUND := ["points","track_depth","loose_mix","relax"]
const SHIFT := ["cash","xp","fuel","elapsed","rewarded","condition","last_impact"]
const PROP := ["global_transform","linear_velocity","angular_velocity","sleeping"]


static func write(site) -> Error:
	var piles := {}
	for tile: Vector2i in site.spills:
		var pile: Array = site.spills[tile]
		piles[tile] = [pile[1],pile[2]]
	var props: Array[Dictionary] = []
	for body: RigidBody3D in site.yard.dynamic_props:
		props.append(fields(body,PROP))
	var state := {
		"version":VERSION, "world":fields(site,WORLD), "machine":fields(site.machine,MACHINE),
		"ground":fields(site.soil,GROUND), "shift":fields(site.shift,SHIFT), "props":props,
		"tilt":site.machine.chassis.rotation, "attachment":site.machine.attachment.id, "piles":piles,
		"rng":site.rng.state,
		"track_decals":site.track_decals.snapshot(),
		"impact_marks":site.impact_effects.snapshot(),
	}
	var staging := PATH+".tmp"
	var file := FileAccess.open(staging,FileAccess.WRITE)
	if file==null:
		return FileAccess.get_open_error()
	file.store_var(state,false)
	file.flush()
	var result := file.get_error()
	file.close()
	if result==OK:
		result = DirAccess.rename_absolute(staging,PATH)
	return result


static func read() -> Dictionary:
	var file := FileAccess.open(PATH,FileAccess.READ)
	if file==null or file.get_length()<12 or file.get_length()>16*1024*1024:
		return {}
	var state: Variant = file.get_var(false)
	if not state is Dictionary or state.get("version")!=VERSION:
		return {}
	return state


static func restore(site, state: Dictionary) -> bool:
	var vehicle = site.machine
	if not valid_fields(site,state.get("world"),WORLD) or not valid_fields(vehicle,state.get("machine"),MACHINE) or \
		not valid_fields(site.soil,state.get("ground"),GROUND) or not valid_fields(site.shift,state.get("shift"),SHIFT):
		return false
	var ground: Dictionary = state.ground
	var decals: Variant = state.get("track_decals",PackedFloat32Array())
	if not site.track_decals.valid_snapshot(decals):
		return false
	var impact_marks: Variant = state.get("impact_marks",[])
	if not site.impact_effects.valid_snapshot(impact_marks):
		return false
	var props: Variant = state.get("props")
	var piles: Variant = state.get("piles")
	if ground.points.size()!=site.soil.points.size() or ground.track_depth.size()!=site.soil.track_depth.size() or \
		not props is Array or props.size() not in [site.yard.base_prop_count,site.yard.dynamic_props.size()] or not piles is Dictionary or \
		not state.get("tilt") is Vector3 or not state.get("rng") is int:
		return false
	for key in ["grain_pos","grain_vel","grain_life","grain_volume","grain_mix","grain_size"]:
		if state.world[key].size()!=site.get(key).size():
			return false
	for mix: Variant in state.world.grain_mix:
		if not mix is Dictionary:
			return false
	for i in props.size():
		if not valid_fields(site.yard.dynamic_props[i],props[i],PROP):
			return false
	for tile: Variant in piles:
		var pile: Variant = piles[tile]
		if not tile is Vector2i or not pile is Array or pile.size()!=2 or not pile[0] is float or not pile[1] is Dictionary:
			return false
	if not vehicle.attachment.SPECS.has(state.get("attachment")):
		return false
	vehicle.equip_bucket(state.attachment,true)
	apply(site.soil,ground)
	for chunk: Vector2i in site.soil.chunks:
		site.soil.rebuild(chunk)
	site.soil.dirty.clear()
	site.track_decals.restore_marks(decals)
	for i in props.size():
		var body: RigidBody3D = site.yard.dynamic_props[i]
		apply(body,props[i])
		PhysicsServer3D.body_set_state(body.get_rid(),PhysicsServer3D.BODY_STATE_TRANSFORM,body.global_transform)
		body.reset_physics_interpolation()
	site.impact_effects.restore_marks(impact_marks,site.yard.impact_surfaces)
	apply(site.shift,state.shift)
	apply(vehicle,state.machine)
	vehicle.chassis.rotation = state.tilt
	vehicle.envelope.basis = vehicle.chassis.basis
	vehicle.envelope.position = vehicle.chassis.basis*Vector3(0,0.46,0)
	vehicle.update_blade()
	vehicle.update_treads(0.0,0.0,0.0)
	vehicle.update_pose()
	vehicle.refresh_load()
	vehicle.reset_bucket_motion()
	vehicle.previous_tooth = vehicle.tooth
	vehicle.reset_physics_interpolation()
	apply(site,state.world)
	site.rng.state = state.rng
	for tile: Vector2i in piles:
		var pile: Array = piles[tile]
		site.add_spill(Vector3(tile.x*0.63,0,tile.y*0.63),pile[0],pile[1])
	for i in site.grain_life.size():
		if site.grain_life[i]>0.0 or site.grain_volume[i]>0.0:
			site.draw_grain(i)
	site.hud.show_bucket(vehicle.attachment.id,"")
	var look: Vector2 = site.cab_look
	site.set_cab_view(site.cab_view)
	site.cab_look = look
	site.update_cab_camera()
	return true


static func fields(target: Object, keys: Array) -> Dictionary:
	var data := {}
	for key: String in keys:
		data[key] = target.get(key)
	return data


static func valid_fields(target: Object, data: Variant, keys: Array) -> bool:
	if not data is Dictionary or data.size()!=keys.size():
		return false
	for key: String in keys:
		if not data.has(key) or typeof(data[key])!=typeof(target.get(key)):
			return false
	return true


static func apply(target: Object, data: Dictionary) -> void:
	for key: String in data:
		target.set(key,data[key])
