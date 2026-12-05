extends Node3D

const Art = preload("res://excavator/scripts/art.gd")
const Catalog = preload("res://excavator/scripts/soil_catalog.gd")

const MIN_CUT := -0.31
const CELL := 0.18
const CHUNK := 16
const TRACK_DECAL_LAYER := 1 << 19
const NEIGHBORS := [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]

var bounds: Rect2
var cells: Vector2i
var pitch_m: Vector2
var points := PackedFloat32Array()
var initial := PackedFloat32Array()
var track_depth := PackedFloat32Array()
var surface_disturbance := PackedFloat32Array()
var profiles: Array[Dictionary] = []
var repose := PackedFloat32Array()
var loose_mix: Dictionary = {}
var cell_area: float
var chunks: Dictionary = {}
var dirty: Dictionary = {}
var relax: Dictionary = {}
var ground_mat: ShaderMaterial
var refresh_after := 0.0


func configure(area: Rect2, seed_center: Vector3, seed_size: Vector2, material: ShaderMaterial) -> void:
	bounds = area
	cells = Vector2i((area.size/CELL).ceil())
	pitch_m = area.size/Vector2(cells)
	cell_area = pitch_m.x*pitch_m.y
	points.resize((cells.x+1)*(cells.y+1))
	track_depth.resize(points.size())
	surface_disturbance.resize(points.size())
	profiles.resize(points.size())
	repose.resize(points.size())
	for z in range(cells.y+1):
		for x in range(cells.x+1):
			var v := Vector2i(x,z)
			var at := grid_xz(v)
			var key := profile_id(at)
			var i := index(v)
			profiles[i] = Catalog.PROFILES[key]
			repose[i] = tan(deg_to_rad(profiles[i].repose_deg))
			if key!=Catalog.DEFAULT and editable(v):
				var plot: Array = Catalog.PLOTS[key]
				var rect: Rect2 = plot[0]
				var uv := (at-rect.get_center())/(rect.size*0.5)
				points[i] = float(plot[1])*pow(maxf(0.0,1.0-uv.length()),0.78)
	for z in range(1,cells.y):
		for x in range(1,cells.x):
			var p := grid_xz(Vector2i(x,z))
			var uv := (p-Vector2(seed_center.x,seed_center.z))/(seed_size*0.5)
			var edge := maxf(0.0,1.0-maxf(absf(uv.x),absf(uv.y)))
			var digging_mound := 0.64*pow(edge,0.82)*(
				1.0+0.07*sin(uv.x*10.0+uv.y*8.0)+0.045*cos(uv.x*21.0))
			# Separate practice bank by the fence, out of the normal haul route.
			var bank := minf(clampf((9.7-p.y)/0.82,0.0,1.0),clampf((p.y-5.9)/1.38,0.0,1.0))
			bank *= smoothstep(1.35,0.75,absf(p.x+5.0))
			var i := index(Vector2i(x,z))
			points[i] = maxf(points[i],maxf(digging_mound,bank*0.97))
	initial = points.duplicate()
	ground_mat = material.duplicate() as ShaderMaterial
	ground_mat.set_shader_parameter("use_vertex_color", true)
	for z in range(0,cells.y,CHUNK):
		for x in range(0,cells.x,CHUNK):
			var key := Vector2i(x/CHUNK,z/CHUNK)
			var render := MeshInstance3D.new()
			render.layers |= TRACK_DECAL_LAYER
			render.material_override = ground_mat
			add_child(render)
			var body := StaticBody3D.new()
			body.collision_layer = 8
			body.collision_mask = Art.LIGHT_PROPS | Art.HEAVY_PROPS
			var collider := CollisionShape3D.new()
			body.add_child(collider)
			add_child(body)
			chunks[key] = [render,collider]
			rebuild(key)


func reset_patch() -> void:
	points = initial.duplicate()
	track_depth.fill(0.0)
	surface_disturbance.fill(0.0)
	loose_mix.clear()
	relax.clear()
	for key: Vector2i in chunks:
		rebuild(key)
	dirty.clear()


func area_has(world: Vector3) -> bool:
	return bounds.has_point(Vector2(world.x,world.z))


func excavation_floor(world: Vector3) -> float:
	return MIN_CUT if area_has(world) and editable(grid_nearest(world)) else INF


func profile_id(at: Vector2) -> String:
	for key: String in Catalog.PLOTS:
		if Catalog.PLOTS[key][0].has_point(at):
			return key
	return Catalog.DEFAULT


func traction_at(world: Vector3) -> float:
	if not area_has(world):
		return 1.0
	return profiles[index(grid_nearest(world))].traction


func index(v: Vector2i) -> int:
	return v.y*(cells.x+1)+v.x


func editable(v: Vector2i) -> bool:
	return v.x>0 and v.y>0 and v.x<cells.x and v.y<cells.y


func grid_xz(v: Vector2i) -> Vector2:
	return bounds.position+Vector2(v)*pitch_m


func grid_nearest(world: Vector3) -> Vector2i:
	return Vector2i(((Vector2(world.x,world.z)-bounds.position)/pitch_m).round())


func height_at(world: Vector3) -> float:
	return sample_grid(Vector2(world.x,world.z),points)


func disturbance_at(at: Vector2) -> float:
	return sample_grid(at,surface_disturbance)


func sample_grid(at: Vector2, values: PackedFloat32Array) -> float:
	var p := (at-bounds.position)/pitch_m
	var corner := Vector2i(p.floor()).clamp(Vector2i.ZERO,cells-Vector2i.ONE)
	var uv := (p-Vector2(corner)).clamp(Vector2.ZERO,Vector2.ONE)
	var a := values[index(corner)]
	var b := values[index(corner+Vector2i.RIGHT)]
	var c := values[index(corner+Vector2i.DOWN)]
	var d := values[index(corner+Vector2i.ONE)]
	# Interpolate inside the identical two triangles used by the visible surface.
	return a+(b-a)*uv.x+(d-b)*uv.y if uv.x>=uv.y else a+(d-c)*uv.x+(c-a)*uv.y


func change(v: Vector2i, depth: float, from_track := false) -> void:
	var i := index(v)
	points[i] += depth
	if not from_track:
		track_depth[i] = maxf(0.0,track_depth[i]-absf(depth))
		surface_disturbance[i] += absf(depth)
	# Adjacent chunk normals depend on this sample too.
	var lo := (v-Vector2i(2,2)).max(Vector2i.ZERO)/CHUNK
	var hi := (v+Vector2i.ONE).min(cells-Vector2i.ONE)/CHUNK
	for z in range(lo.y,hi.y+1):
		for x in range(lo.x,hi.x+1):
			dirty[Vector2i(x,z)] = true
	relax[v] = true


func cut(tip: Vector3, capacity: float, delta: float,
		across: Vector3, width: float, v_rise: float, recovered: Dictionary) -> float:
	if capacity<=0.0 or not area_has(tip):
		return 0.0
	var p := grid_nearest(tip)
	var horizontal_edge := Vector2(across.x,across.z)
	var side := horizontal_edge.normalized()
	var edge_slope := across.y/maxf(horizontal_edge.length(),0.001)
	var forward := Vector2(-side.y,side.x)
	var half_width := width*0.5+CELL*0.66
	var samples := ceili(maxf(0.48,half_width)/CELL)+1
	var removed := 0.0
	for z in range(-samples,samples+1):
		for x in range(-samples,samples+1):
			var v := p+Vector2i(x,z)
			if not editable(v):
				continue
			var offset := grid_xz(v)-Vector2(tip.x,tip.z)
			var lateral_offset := offset.dot(side)
			var lateral := absf(lateral_offset)
			var normalized := Vector2(lateral/half_width,offset.dot(forward)/0.48)
			var weight := maxf(0.0,1.0-normalized.length())
			var slope := clampf((lateral-0.19*width)/(0.31*width),0.0,1.0)
			var cut_y := maxf(MIN_CUT,tip.y-0.035+edge_slope*lateral_offset+v_rise*slope)
			var i := index(v)
			var available := maxf(0.0,points[i]-cut_y)
			var depth := minf(minf(available,weight*1.30*float(profiles[i].dig_rate)*delta),(capacity-removed)/cell_area)
			if depth>0.0:
				var amount := depth*cell_area
				collect(v,amount,recovered)
				change(v,-depth)
				removed += amount
	return removed


func collect(v: Vector2i, volume: float, recovered: Dictionary) -> void:
	var loose: Dictionary = loose_mix.get(v,{})
	var from_loose := Catalog.sample(loose,volume)
	Catalog.add_scaled(recovered,from_loose,1.0)
	Catalog.subtract(loose,from_loose)
	if loose.is_empty():
		loose_mix.erase(v)
	var native_volume := maxf(0.0,volume-Catalog.quantity(from_loose))
	Catalog.add_scaled(recovered,profiles[index(v)].recipe,native_volume)


func add_loose(v: Vector2i, mix: Dictionary, scale: float) -> void:
	if not loose_mix.has(v):
		loose_mix[v] = {}
	Catalog.add_scaled(loose_mix[v],mix,scale)


func deposit(location: Vector3, volume: float, mix: Dictionary) -> void:
	var p := grid_nearest(location).clamp(Vector2i.ONE,cells-Vector2i.ONE)
	var total := 0.0
	var weights: Dictionary = {}
	for z in range(-2,3):
		for x in range(-2,3):
			var weight := maxf(0.0,5-x*x-z*z)
			var v := p+Vector2i(x,z)
			if weight>0.0 and editable(v):
				weights[v] = weight
				total += weight
	for v: Vector2i in weights:
		var share := float(weights[v])/total
		change(v,volume*share/cell_area)
		add_loose(v,mix,share)


func transfer(from: Vector2i, to: Vector2i, depth: float) -> void:
	if from!=to and depth>0.000001 and editable(from) and editable(to):
		var mix := {}
		collect(from,depth*cell_area,mix)
		add_loose(to,mix,1.0)
		change(from,-depth)
		change(to,depth)


func press_track(contact: Vector3, heading: Vector3, distance: float, width: float, length: float) -> void:
	if distance<=0.0001:
		return
	var forward := Vector2(heading.x,heading.z).normalized()
	var side := forward.orthogonal()
	var center := Vector2(contact.x,contact.z)
	if not bounds.grow(length*0.5+width).has_point(center):
		return
	var half_width := width*0.5
	var half_length := length*0.5
	var samples := ceili(Vector2(half_width+CELL,half_length+CELL).length()/CELL)+1
	var grid := grid_nearest(contact)
	var response := 1.0-exp(-distance*1.95)
	for z in range(-samples,samples+1):
		for x in range(-samples,samples+1):
			var v := grid+Vector2i(x,z)
			if not editable(v):
				continue
			var at := grid_xz(v)
			var offset := at-center
			var lateral := offset.dot(side)
			var along := offset.dot(forward)
			var across_weight := 1.0-smoothstep(half_width-CELL*0.36,half_width+CELL*0.50,absf(lateral))
			var end_weight := 1.0-smoothstep(half_length-CELL,half_length+CELL*0.38,absf(along))
			if across_weight*end_weight<=0.0:
				continue
			var i := index(v)
			var profile := profiles[i]
			var depth := (float(profile.rut_m)*across_weight-track_depth[i])*response*end_weight
			if depth<0.00001:
				continue
			track_depth[i] += depth
			change(v,-depth,true)
			var shoulder := at+side*(1.0 if lateral>=0.0 else -1.0)*(half_width+CELL*0.65)
			var rim := grid_nearest(Vector3(shoulder.x,0.0,shoulder.y))
			if editable(rim):
				var displaced := depth*float(profile.shoulder)
				var mix := {}
				collect(v,displaced*cell_area,mix)
				add_loose(rim,mix,1.0)
				change(rim,displaced,true)


func scrape_blade(edge: Vector3, across: Vector3, forward: Vector3, distance: float, width := 1.92) -> void:
	if distance<=0.0:
		return
	var changed: Dictionary = {}
	var half_steps := maxi(1,ceili(width/0.36))
	for sample in range(-half_steps,half_steps+1):
		var across_m := float(sample)/half_steps*width*0.46
		var at := edge+across*across_m
		var from := grid_nearest(at)
		if not area_has(at) or not editable(from) or changed.has(from):
			continue
		var spare := maxf(0.0,points[index(from)]-maxf(-0.076,at.y))
		var amount := minf(spare,distance*0.74)
		transfer(from,grid_nearest(at+forward*0.37+across*across_m*0.23),amount*0.59)
		transfer(from,grid_nearest(at+forward*0.53+across*across_m*0.42),amount*0.41)
		changed[from] = true


func step(delta: float) -> void:
	# Settle steep faces locally without changing the sum of grid heights.
	for v: Vector2i in relax.keys().slice(0,150):
		relax.erase(v)
		var h := points[index(v)]
		var lowest := v
		var excess := 0.0
		for offset: Vector2i in NEIGHBORS:
			var neighbor := v+offset
			if not editable(neighbor):
				continue
			var span := pitch_m.x if offset.x!=0 else pitch_m.y
			var overflow := h-points[index(neighbor)]-span*repose[index(v)]
			if overflow>excess:
				excess = overflow
				lowest = neighbor
		transfer(v,lowest,minf(excess*0.33,delta*0.40))
	refresh_after -= delta
	if refresh_after<=0.0 and not dirty.is_empty():
		for key: Vector2i in dirty.keys().slice(0,8):
			rebuild(key)
			dirty.erase(key)
		refresh_after = 0.052


func rebuild(key: Vector2i) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var a := key*CHUNK
	var b := (a+Vector2i(CHUNK,CHUNK)).min(cells)
	for z in range(a.y,b.y):
		for x in range(a.x,b.x):
			for offset: Vector2i in [Vector2i.ZERO,Vector2i.RIGHT,Vector2i.ONE,
					Vector2i.ZERO,Vector2i.ONE,Vector2i.DOWN]:
				var v := Vector2i(x,z)+offset
				var i := index(v)
				var h := points[i]
				var p := grid_xz(v)
				var dx := points[index((v+Vector2i.RIGHT).min(cells))]-points[index((v+Vector2i.LEFT).max(Vector2i.ZERO))]
				var dz := points[index((v+Vector2i.DOWN).min(cells))]-points[index((v+Vector2i.UP).max(Vector2i.ZERO))]
				surface.set_normal(Vector3(-dx/(2.0*pitch_m.x),1.0,-dz/(2.0*pitch_m.y)).normalized())
				var color: Color = profiles[i].tint
				var disturbed := minf(0.62,absf(h+track_depth[i])*1.48)
				color = color.lerp(color*Color(0.67,0.60,0.52),disturbed)
				surface.set_color(color)
				surface.add_vertex(Vector3(p.x,h,p.y))
	var mesh := surface.commit()
	chunks[key][0].mesh = mesh
	chunks[key][1].shape = mesh.create_trimesh_shape()
