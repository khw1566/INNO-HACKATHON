extends Node3D

const Soil = preload("res://excavator/scripts/soil.gd")
const Catalog = preload("res://excavator/scripts/soil_catalog.gd")

# Four shoes per projector. The MX-22 has 52 shoes on a roughly 5.24 m loop.
const SPACING := 0.404
const LIFETIME := 34.0
const FADE_AFTER := 13.0
const REFRESH_INTERVAL := 0.12
const BURY_START := 0.008
const BURY_END := 0.035
const MAX_MARKS := 416
const SAVE_STRIDE := 5

class Mark:
	var decal: Decal
	var at: Vector2
	var yaw: float
	var age: float
	var wear: float
	var strength: float
	var probes: PackedVector2Array
	var original: PackedFloat32Array

var soil: Soil
var width: float
var tread: Texture2D
var active: Array[Mark] = []
var spare: Array[Decal] = []
var previous: Array[Vector3] = [Vector3.INF,Vector3.INF]
var carry := PackedFloat32Array([SPACING*0.5,SPACING*0.5])
var refresh_in := REFRESH_INTERVAL


func configure(ground: Soil, track_width: float) -> void:
	name = "TrackDecals"
	soil = ground
	width = track_width
	tread = make_tread_texture()


func follow(side: int, contact: Vector3) -> void:
	var start := previous[side]
	previous[side] = contact
	if not start.is_finite():
		return
	var travel := Vector2(contact.x-start.x,contact.z-start.z)
	var length := travel.length()
	if length>1.0:
		carry[side] = SPACING*0.5
		return
	if length<0.0004:
		return
	var yaw := atan2(-travel.x,-travel.y)
	var next := SPACING-carry[side]
	while next<=length:
		var point := start.lerp(contact,next/length)
		var at := Vector2(point.x,point.z)
		if soil.bounds.has_point(at) and absf(point.y-soil.height_at(point))<0.26:
			stamp(at,yaw,0.0,0.0)
		next += SPACING
	carry[side] = SPACING-next+length


func stamp(at: Vector2, yaw: float, age: float, wear: float) -> void:
	if active.size()>=MAX_MARKS:
		retire(0)
	var decal: Decal = spare.pop_back() if not spare.is_empty() else create_projector()
	var longitudinal := Vector2(sin(yaw),cos(yaw))
	var lateral := longitudinal.orthogonal()
	var mark := Mark.new()
	mark.decal = decal
	mark.at = at
	mark.yaw = yaw
	mark.age = age
	mark.wear = wear
	var profile: Dictionary = Catalog.PROFILES[soil.profile_id(at)]
	mark.strength = lerpf(0.44,0.84,smoothstep(0.008,0.115,float(profile.rut_m)))
	mark.probes = PackedVector2Array([
		at,at+longitudinal*SPACING*0.40,at-longitudinal*SPACING*0.40,
		at+lateral*width*0.35,at-lateral*width*0.35,
	])
	for probe: Vector2 in mark.probes:
		mark.original.append(soil.disturbance_at(probe))
	decal.rotation.y = yaw
	update_projector(mark,wear)
	decal.show()
	active.append(mark)


func create_projector() -> Decal:
	var decal := Decal.new()
	decal.size = Vector3(width,0.64,SPACING)
	decal.texture_albedo = tread
	decal.cull_mask = Soil.TRACK_DECAL_LAYER
	decal.normal_fade = 0.28
	decal.upper_fade = 0.12
	decal.lower_fade = 0.12
	decal.distance_fade_enabled = true
	decal.distance_fade_begin = 32.0
	decal.distance_fade_length = 13.0
	add_child(decal)
	return decal


func disturbance(mark: Mark) -> float:
	var change := 0.0
	for i in mark.probes.size():
		change = maxf(change,soil.disturbance_at(mark.probes[i])-mark.original[i])
	return mark.wear+change


func update_projector(mark: Mark, wear: float) -> void:
	var point := Vector3(mark.at.x,0.0,mark.at.y)
	point.y = soil.height_at(point)
	mark.decal.position = point
	var fading := 1.0-smoothstep(FADE_AFTER,LIFETIME,mark.age)
	var buried := smoothstep(BURY_START,BURY_END,wear)
	mark.decal.albedo_mix = mark.strength*fading*(1.0-buried)


func advance(delta: float) -> void:
	for mark: Mark in active:
		mark.age += delta
	refresh_in -= delta
	if refresh_in>0.0:
		return
	refresh_in = REFRESH_INTERVAL
	for i in range(active.size()-1,-1,-1):
		var mark := active[i]
		var wear := disturbance(mark)
		if mark.age>=LIFETIME or wear>=BURY_END:
			retire(i)
		else:
			update_projector(mark,wear)


func retire(index: int) -> void:
	var decal := active[index].decal
	decal.hide()
	spare.append(decal)
	active.remove_at(index)


func clear() -> void:
	while not active.is_empty():
		retire(active.size()-1)
	previous.assign([Vector3.INF,Vector3.INF])
	carry.fill(SPACING*0.5)
	refresh_in = REFRESH_INTERVAL


func snapshot() -> PackedFloat32Array:
	# X, Z, yaw, age in seconds, and accumulated local surface wear in metres.
	var state := PackedFloat32Array()
	for mark: Mark in active:
		var wear := disturbance(mark)
		if mark.age<LIFETIME and wear<BURY_END:
			state.append_array(PackedFloat32Array([mark.at.x,mark.at.y,mark.yaw,mark.age,wear]))
	return state


func valid_snapshot(state: Variant) -> bool:
	if not state is PackedFloat32Array or state.size()%SAVE_STRIDE!=0 or state.size()>MAX_MARKS*SAVE_STRIDE:
		return false
	for i in range(0,state.size(),SAVE_STRIDE):
		var at := Vector2(state[i],state[i+1])
		var yaw: float = state[i+2]
		var age: float = state[i+3]
		var wear: float = state[i+4]
		if not at.is_finite() or not soil.bounds.has_point(at) or \
				not is_finite(yaw) or absf(yaw)>PI+0.00001 or not is_finite(age) or age<0.0 or age>=LIFETIME or \
				not is_finite(wear) or wear<0.0 or wear>=BURY_END:
			return false
	return true


func restore_marks(state: PackedFloat32Array) -> void:
	clear()
	for i in range(0,state.size(),SAVE_STRIDE):
		stamp(Vector2(state[i],state[i+1]),state[i+2],state[i+3],state[i+4])


func make_tread_texture() -> ImageTexture:
	const W := 112
	const H := 160
	var mask := Image.create_empty(W,H,false,Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.seed = 5243
	noise.frequency = 0.11
	for y in H:
		for x in W:
			var u := (float(x)+0.5)/W*2.0-1.0
			var t := (float(y)+0.5)/H*4.0
			var grit := noise.get_noise_2d(x,y)
			var edge := 1.0-smoothstep(0.77,0.99,absf(u)+grit*0.075)
			var rib_center := 0.50+0.15*absf(u)+grit*0.063
			var line := absf(fposmod(t,1.0)-rib_center)
			var rib := 1.0-smoothstep(0.105,0.214,line)
			var pad := (1.0-smoothstep(0.34,0.46,line))*0.27
			var gaps := smoothstep(0.025,0.073,absf(absf(u)-0.64))
			var alpha := edge*maxf(rib*gaps,pad)*clampf(0.78+grit*0.47,0.0,1.0)
			var pigment := Color("#453023").lerp(Color("#684932"),smoothstep(0.15,0.34,line))
			mask.set_pixel(x,y,Color(pigment,alpha))
	mask.generate_mipmaps()
	return ImageTexture.create_from_image(mask)
