extends Node3D

const Art = preload("res://excavator/scripts/art.gd")
const Surface = preload("res://excavator/scripts/impact_surface.gd")
const ImpactProp = preload("res://excavator/scripts/impact_prop.gd")
const TestCourse = preload("res://excavator/scripts/test_course.gd")
signal surface_hit(body: CollisionObject3D, point: Vector3, normal: Vector3, strength: float)
const DIG_CENTER := Vector3(-0.05, 0.0, 2.44)
const DIG_SIZE := Vector2(4.32, 3.55)
const DROP_CENTER := Vector3(4.00, 0.005, 5.10)
const DROP_SIZE := Vector2(3.10, 3.45)
const MAIN_ROAD := Rect2(-18.1,-34.0,6.9,83.0)
const SIDE_ROAD := Rect2(-41.0,16.2,22.9,6.0)
const SITE_ACCESS := Rect2(-11.2,5.93,1.30,4.70)
const YARD_BOUNDS := Rect2(-9.9,-14.65,25.6,29.75)
const GATE_SPAN := Vector2(5.9,10.65)
const SHED_CENTER := Vector3(-6.9,0,-10.3)
const SHED_SIZE := Vector3(2.53,2.14,3.11)
const LIGHT_PROP_MAX_KG := 110.0

var rng := RandomNumberGenerator.new()
var materials: Dictionary
var environment: Environment
var trunk: Array[Transform3D] = []
var canopy: Array[Transform3D] = []
var leaves := PackedColorArray()
var dynamic_props: Array[RigidBody3D] = []
var prop_spawns: Array[Transform3D] = []
var catalog_assets := false
var impact_surfaces: Dictionary = {}
var base_prop_count := 0


func register_surface(body: CollisionObject3D, kind: Surface.Kind, renders: Array) -> void:
	if catalog_assets:
		return
	var at := Vector3i((body.global_position*1000.0).round())
	var key := "%d:%d:%d:%d" % [kind,at.x,at.y,at.z]
	impact_surfaces[key] = body
	body.set_meta(Surface.MATERIAL,kind)
	body.set_meta(Surface.KEY,key)
	for render: MeshInstance3D in renders:
		render.layers |= Surface.RENDER_LAYER


func make_site(include_tests := true) -> void:
	rng.seed = 9311
	palette()
	lighting()
	ground(include_tests)
	street()
	enclosure()
	stage_props()
	neighborhood()
	riverside()
	natural_detail(include_tests)
	base_prop_count = dynamic_props.size()
	if include_tests:
		TestCourse.build(self)


func layer(title: String) -> Node3D:
	var result := Node3D.new()
	result.name = title
	add_child(result)
	return result


func preview_asset(parent: Node3D, id: String, title: String) -> Node3D:
	# Review grouping is only needed when the asset viewer builds the yard.
	if not catalog_assets:
		return parent
	var group := Node3D.new()
	group.name = id
	group.set_meta("preview_asset_id", id)
	group.set_meta("preview_asset_title", title)
	group.add_to_group("yard_preview_asset")
	parent.add_child(group, true)
	return group


func placed_asset(parent: Node3D, id: String, title: String, at: Vector3) -> Node3D:
	if not catalog_assets:
		return parent
	return preview_asset(parent, "%s-x%d-z%d" % [id, roundi(at.x * 100), roundi(at.z * 100)],
		"%s (X %.2f, Z %.2f)" % [title, at.x, at.z])


func palette() -> void:
	materials = {
		"soil": Art.textured([Color("#9d7655"),Color("#bc946d"),Color("#dec29a")],0.072,0.57,47),
		"asphalt": Art.textured([Color("#3b3b3a"),Color("#5c5b58"),Color("#81817b")],0.115,1.3,16),
		"grass": Art.textured([Color("#4a5937"),Color("#748158"),Color("#a4a574")],0.041,0.37,71),
		"concrete": Art.textured([Color("#89857a"),Color("#b4ad99"),Color("#d7ccba")],0.055,0.87,85),
		"brick": Art.material(Color("#94735e")),
		"cream": Art.material(Color("#e4d5bd")),
		"roof": Art.material(Color("#5e6561")),
		"glass": Art.material(Color("#729792"),0.29,0.21),
		"fence": Art.material(Color("#abaea5"),0.68,0.15),
		"frame": Art.material(Color("#6f7a75"),0.7,0.23),
		"black": Art.material(Color("#3d403c")),
		"line": Art.material(Color("#eee3cb")),
		"ochre": Art.material(Color("#dfbe61")),
		"orange": Art.material(Color("#ce7447")),
		"pine": Art.material(Color("#9b7953")),
		"skip": Art.material(Color("#687750"),0.75,0.16),
		"skip_dark": Art.material(Color("#4d5e41"),0.8,0.15),
		"green": Art.material(Color("#879b5a")),
		"water": Art.material(Color("#668d93"),0.28,0.12),
	}
	materials.concrete.cull_mode = BaseMaterial3D.CULL_DISABLED
	if not catalog_assets:
		for key: String in materials:
			if key not in ["glass", "water"]:
				materials[key] = Art.cel_from_material(materials[key])


func lighting() -> void:
	var sun := DirectionalLight3D.new()
	sun.name = "LateMorning"
	sun.rotation_degrees = Vector3(-52,-34,0)
	sun.light_color = Color("#fff0d3")
	sun.light_energy = 1.06
	sun.shadow_blur = 0.8
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 59
	add_child(sun)
	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var air := ProceduralSkyMaterial.new()
	air.sky_top_color = Color("#749ab8")
	air.sky_horizon_color = Color("#d5dbd4")
	air.ground_horizon_color = Color("#d5dbd4")
	air.ground_bottom_color = Color("#8a826e")
	air.sun_angle_max = 18
	sky.sky_material = air
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#cedce0")
	environment.ambient_light_energy = 0.39
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = 0.86
	environment.ssao_enabled = true
	environment.ssao_radius = 0.8
	environment.ssao_intensity = 1.28
	environment.fog_enabled = true
	environment.fog_light_color = Color("#c9d3c9")
	environment.fog_density = 0.0033
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)


func ground(include_tests: bool) -> void:
	var base := layer("YardSurface")
	ground_strip(base,-82.0,82.0,-33,-15,materials.grass,-0.12)
	ground_strip(base,-82.0,82.0,15.5,50.0,materials.grass,-0.09)
	ground_strip(base,16.0,82.0,-15,15.5,materials.grass,-0.09)
	ground_strip(base,-82.0,-10.25,-15,15.5,materials.grass,-0.09)
	Art.solid(base,Vector3(0,-0.79,0),Vector3(145,0.80,90),0.0,8)
	Art.solid(base,Vector3(-15.15,-0.43,0),Vector3(9.70,0.80,90),0.0,8)
	if include_tests:
		Art.solid(base,Vector3(-14.65,-0.43,47),Vector3(9.70,0.80,4),0.0,8)
	# Driveable area includes the approach street and stops at the river edge.
	for p in [Vector3(-26,0,-5),Vector3(19,0,-5)]:
		Art.solid(base,p+Vector3(0,0.75,0),Vector3(0.45,1.5,59))
	Art.solid(base,Vector3(-4,0.75,-28),Vector3(45,1.5,0.45))
	if include_tests:
		Art.solid(base,Vector3(-23.1,0.75,24),Vector3(6.8,1.5,0.45))
		Art.solid(base,Vector3(4.3,0.75,24),Vector3(28.4,1.5,0.45))
	else:
		Art.solid(base,Vector3(-4,0.75,24),Vector3(45,1.5,0.45))


func ground_strip(parent: Node3D, x0: float, x1: float, z0: float, z1: float,
		material: Material, top := 0.0) -> void:
	if x1-x0 > 0.001 and z1-z0 > 0.001:
		var plane := PlaneMesh.new()
		plane.size = Vector2(x1-x0,z1-z0)
		Art.mesh(parent,plane,material,Vector3((x0+x1)*0.5,top,(z0+z1)*0.5))


func street() -> void:
	var road := layer("TwoLaneRoadAndSidewalk")
	for bounds: Rect2 in [MAIN_ROAD,SIDE_ROAD]:
		ground_strip(road,bounds.position.x,bounds.end.x,bounds.position.y,bounds.end.y,materials.asphalt,-0.016)
	ground_strip(road,SITE_ACCESS.position.x,SITE_ACCESS.end.x,SITE_ACCESS.position.y,SITE_ACCESS.end.y,materials.soil,0.084)
	for i in range(-10,14):
		Art.box(road,Vector3(-14.66,-0.009,i*3.3+1.2),Vector3(0.10,0.006,1.68),materials.ochre)
	for xx in [-17.83,-11.48]:
		Art.box(road,Vector3(xx,-0.008,-1.2),Vector3(0.081,0.004,62),materials.line)
	for z in range(-27,30,3):
		for x in [-18.91,-10.75]:
			if x<-18 and z>=15 and z<=21:
				continue
			if x>-11 and z+1.487>5.93 and z-1.487<10.63:
				# Subtract the driveway from the pavement footprint.
				for span: Vector2 in [Vector2(z-1.487,minf(5.93,z+1.487)),
						Vector2(maxf(10.63,z-1.487),z+1.487)]:
					if span.y>span.x:
						Art.box(road,Vector3(x,0.014,(span.x+span.y)*0.5),
							Vector3(1.53,0.105,span.y-span.x),materials.concrete)
				continue
			Art.box(road,Vector3(x,0.014,z),Vector3(1.53,0.105,2.974),materials.concrete)
			Art.box(road,Vector3(x-0.70,0.076,z),Vector3(0.14,0.07,2.981),materials.cream)
			if x<-18:
				Art.box(road,Vector3(x+0.27,0.076,z),Vector3(0.16,0.016,2.975),materials.ochre)
	for z in [-1.85,11.4]:
		var cover := preview_asset(road, "manhole", "맨홀")
		Art.cylinder(cover,Vector3(-13.10,-0.005,z),0.27,0.018,materials.frame,0.27,24)
		for j in range(5):
			Art.box(cover,Vector3(-13.10+0.068*j-0.136,0.006,z),Vector3(0.013,0.004,0.34),materials.black)
	for z in [-11.7,-4.6,4.35,12.65,21.9]:
		var drain := preview_asset(road, "storm-drain", "빗물받이")
		Art.box(drain,Vector3(-11.29,0.005,z),Vector3(0.19,0.021,0.45),materials.frame)
		for k in range(5):
			Art.box(drain,Vector3(-11.29,0.019,z-0.16+0.080*k),
				Vector3(0.141,0.006,0.026),materials.black)
	for k in range(-2,3):
		Art.box(road,Vector3(-14.7+0.87*k,-0.007,14.15),Vector3(0.50,0.005,1.23),materials.line)
	for z in [-22.0,-6.0,12.3,23.8]:
		var lamp := preview_asset(road, "streetlight", "가로등")
		var start := Vector3(-19.13,0.07,z)
		var top := start+Vector3(0,5.7,0)
		Art.cylinder(lamp,(start+top)*0.5,0.10,5.7,materials.concrete,0.075,12)
		Art.beam(lamp,top-Vector3(0,0.49,0),top+Vector3(1.45,-0.18,0),0.067,materials.frame)
		Art.box(lamp,top+Vector3(1.44,-0.19,0),Vector3(0.54,0.10,0.26),materials.cream)
		for i in range(3):
			Art.box(lamp,start+Vector3(0.076,0.36+i*0.23,0),Vector3(0.048,0.13,0.17),materials.ochre)
	for endpoints: Vector2 in [Vector2(-22,-6),Vector2(-6,12.3),Vector2(12.3,23.8)]:
		for i in range(2):
			var x := -19.13-i*0.38
			var a := Vector3(x,5.59-i*0.18,endpoints.x)
			var b := Vector3(x,5.18-i*0.18,(endpoints.x+endpoints.y)*0.5)
			var c := Vector3(x,5.59-i*0.18,endpoints.y)
			Art.beam(road,a,b,0.018,materials.black)
			Art.beam(road,b,c,0.018,materials.black)


func fence(parent: Node3D, a: Vector2, b: Vector2, height := 1.46) -> void:
	var span := a.distance_to(b)
	var id := "fence-to-x%d-z%d" % [roundi(b.x * 100), roundi(b.y * 100)]
	parent = placed_asset(parent, id, "울타리 %.1f m" % span, Vector3(a.x, 0, a.y))
	var axis := (b-a).normalized()
	var distance := span
	var count := ceili(distance/1.75)
	var step := distance/float(count)
	var yaw := -atan2(axis.y,axis.x)
	var panels: Array[MeshInstance3D] = []
	for i in range(count):
		var p := a+axis*step*(float(i)+0.5)
		panels.append(Art.box(parent,Vector3(p.x,height*0.5+0.13,p.y),Vector3(step-0.052,height,0.076),materials.fence,yaw))
		for h in [0.24,height+0.055]:
			panels.append(Art.box(parent,Vector3(p.x,h,p.y),Vector3(step,0.058,0.11),materials.frame,yaw))
	for i in range(count+1):
		var p := a+axis*step*float(i)
		Art.box(parent,Vector3(p.x,0.102,p.y),Vector3(0.34,0.20,0.26),materials.concrete)
		Art.box(parent,Vector3(p.x,height*0.5+0.20,p.y),
			Vector3(0.092,height+0.20,0.105),materials.frame)
	var center := (a+b)*0.5
	var body := Art.solid(parent,Vector3(center.x,height*0.5,center.y),Vector3(distance,height,0.10),yaw)
	var collider := body.get_child(0) as CollisionShape3D
	collider.position.y = 0.13
	register_surface(body,Surface.Kind.STEEL,panels)


func enclosure() -> void:
	var borders := layer("DemolitionSiteBoundaries")
	var nw := YARD_BOUNDS.position
	var se := YARD_BOUNDS.end
	var sw := Vector2(nw.x,se.y)
	var ne := Vector2(se.x,nw.y)
	fence(borders,nw,Vector2(nw.x,GATE_SPAN.x))
	fence(borders,Vector2(nw.x,GATE_SPAN.y),sw)
	fence(borders,sw,se,1.26)
	fence(borders,se,ne,1.20)
	fence(borders,nw,ne,1.33)
	for z in [5.88,10.66]:
		for i in range(6):
			Art.box(borders,Vector3(-9.96,0.24+i*0.187,z),Vector3(0.119,0.094,0.115),materials.ochre)
	for z in [5.35,11.1]:
		cone(borders,Vector3(-10.22,0.0,z))
	# Low, broken foundation at the rear of the site.
	var foundation := preview_asset(borders, "foundation", "철근 콘크리트 기초")
	for panel in [[Vector3(1.5,0.31,-11.9),Vector3(7.1,0.62,0.22)],
			[Vector3(-1.94,0.24,-10.54),Vector3(0.23,0.48,2.55)],
			[Vector3(5.01,0.36,-10.34),Vector3(0.22,0.72,3.05)]]:
		var face := Art.box(foundation,panel[0],panel[1],materials.concrete)
		register_surface(Art.solid(foundation,panel[0],panel[1]),Surface.Kind.CONCRETE,[face])
	for x in range(-2,6):
		Art.cylinder(foundation,Vector3(x+0.11,0.72,-11.86),0.014,0.40,materials.frame,0.014,8)


func cone(parent: Node3D, pos: Vector3) -> void:
	parent = preview_asset(parent, "traffic-cone", "안전 콘")
	var body := movable(parent,pos+Vector3.UP*0.095,0.0,2.1)
	Art.box(body,Vector3(0,-0.067,0),Vector3(0.30,0.056,0.30),materials.black)
	Art.cylinder(body,Vector3(0,0.125,0),0.135,0.25,materials.orange,0.077,12)
	Art.cylinder(body,Vector3(0,0.283,0),0.077,0.066,materials.cream,0.062,12)
	Art.cylinder(body,Vector3(0,0.373,0),0.062,0.114,materials.orange,0.035,12)
	var foot := BoxShape3D.new()
	foot.size = Vector3(0.30,0.056,0.30)
	add_shape(body,foot,Vector3(0,-0.067,0))
	var shell := ConvexPolygonShape3D.new()
	var points := PackedVector3Array()
	for i in range(8):
		var direction := Vector3(cos(i*TAU/8.0),0.0,sin(i*TAU/8.0))
		points.append(direction*0.13)
		points.append(direction*0.036+Vector3.UP*0.43)
	shell.points = points
	add_shape(body,shell)


func movable(parent: Node3D, pos: Vector3, yaw: float, weight: float, report_hits := false) -> RigidBody3D:
	var body: RigidBody3D
	if report_hits and not catalog_assets:
		var prop := ImpactProp.new()
		prop.struck.connect(surface_hit.emit,CONNECT_DEFERRED)
		body = prop
	else:
		body = RigidBody3D.new()
	body.position = pos
	body.rotation.y = yaw
	body.mass = weight
	body.collision_layer = Art.LIGHT_PROPS if weight<=LIGHT_PROP_MAX_KG else Art.HEAVY_PROPS
	body.collision_mask = 13 | Art.LIGHT_PROPS | Art.HEAVY_PROPS
	body.continuous_cd = true
	body.angular_damp = 0.8
	parent.add_child(body)
	dynamic_props.append(body)
	prop_spawns.append(body.global_transform)
	return body


func add_shape(body: CollisionObject3D, shape: Shape3D, at := Vector3.ZERO) -> void:
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position = at
	body.add_child(collider)


func reset_props() -> void:
	for i in range(dynamic_props.size()):
		var body := dynamic_props[i]
		var rid := body.get_rid()
		var pose := prop_spawns[i]
		body.global_transform = pose
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
		PhysicsServer3D.body_set_state(rid,PhysicsServer3D.BODY_STATE_TRANSFORM,pose)
		body.reset_physics_interpolation()
		body.sleeping = false


func stage_props() -> void:
	var row := layer("MovablePropsAndStock")
	var skip := Vector3(10.8,0,1.55)
	var bin := preview_asset(row, "skip-bin", "폐기물 적재함")
	var bin_faces := [Art.box(bin,skip+Vector3(0,0.10,0),Vector3(3.7,0.20,1.9),materials.skip_dark)]
	for side in [-1.0,1.0]:
		bin_faces.append(Art.box(bin,skip+Vector3(0,0.63,side*0.93),Vector3(3.75,0.99,0.10),materials.skip))
		bin_faces.append(Art.box(bin,skip+Vector3(0,1.18,side*0.93),Vector3(3.85,0.12,0.17),materials.skip_dark))
		bin_faces.append(Art.box(bin,skip+Vector3(side*1.83,0.64,0),Vector3(0.10,0.99,1.89),materials.skip))
		for j in range(6):
			bin_faces.append(Art.box(bin,skip+Vector3(-1.58+j*0.63,0.65,side*0.98),
				Vector3(0.085,1.0,0.10),materials.skip_dark))
	var bin_body := StaticBody3D.new()
	bin_body.position = skip+Vector3(0,0.57,0)
	bin.add_child(bin_body)
	for face: MeshInstance3D in bin_faces:
		var panel_shape := BoxShape3D.new()
		panel_shape.size = (face.mesh as BoxMesh).size
		add_shape(bin_body,panel_shape,face.position-bin_body.position)
	register_surface(bin_body,Surface.Kind.STEEL,bin_faces)
	for p: Vector3 in [Vector3(12.7,0,2.7),Vector3(12.2,0,2.9),Vector3(12.75,0,3.19)]:
		var drum := preview_asset(row, "steel-drum", "드럼통")
		Art.cylinder(drum,p+Vector3(0,0.31,0),0.229,0.62,materials.glass)
		for h in [0.12,0.51,0.612]:
			Art.cylinder(drum,p+Vector3(0,h,0),0.239,0.021,materials.frame)
	for p: Vector3 in [Vector3(-7.7,0,3.70),Vector3(-6.28,0,3.25),Vector3(11.12,0,3.27)]:
		pallet(row,p)
	for i in range(4):
		var x := 8.7+float(i%2)*0.82
		var y := 0.33+float(i/2)*0.61
		Art.tube(preview_asset(row, "concrete-pipe", "콘크리트 파이프"),Vector3(x,y,-6.2),0.35,1.35,materials.concrete)
	Art.solid(row,Vector3(9.13,0.64,-6.2),Vector3(2.03,1.28,0.91))
	for p in [Vector3(-2.03,0,1.13),Vector3(1.99,0,0.78),Vector3(2.34,0,6.84),Vector3(5.8,0,3.28),
			Vector3(-8.35,0,8.81),Vector3(9.38,0,3.5)]:
		cone(row,p)
	rubble(row,Vector3(-4.8,0,-5.0),3.0,false)
	rubble(row,Vector3(5.94,0,-7.95),2.26,true)


func pallet(parent: Node3D, origin: Vector3) -> void:
	parent = preview_asset(parent, "block-pallet", "블록 팔레트")
	for j in range(4):
		Art.box(parent,origin+Vector3(0.0,0.08,-0.45+j*0.30),Vector3(0.95,0.14,0.15),materials.pine)
	for z in range(3):
		for x in range(3):
			for y in range(2):
				Art.box(parent,origin+Vector3(-0.325+x*0.326,0.23+y*0.18,-0.335+z*0.34),
					Vector3(0.315,0.172,0.326),materials.concrete)
	Art.solid(parent,origin+Vector3(0,0.26,0),Vector3(1.04,0.52,1.05))


func rubble(parent: Node3D, center: Vector3, radius: float, burnt: bool) -> void:
	parent = placed_asset(parent, "rubble", "그을린 잔해 더미" if burnt else "콘크리트 잔해 더미", center)
	var tones: Array[Material] = []
	for i in range(5):
		tones.append(Art.material((Color("#a47760") if burnt and i%4!=0 else Color("#b0a69a"))
			.lerp(Color("#c5b8a4"),float(i)/6.0)))
	var cell := radius*0.206
	for z in range(-2,3):
		for x in range(-3,4):
			var distance := Vector2(x*0.7,z).length()
			if distance>2.64:
				continue
			var y := 0.007
			var tiers := 1+maxi(0, floori(2.35-distance))
			for tier in range(tiers):
				var size := Vector3(rng.randf_range(0.47,0.75),rng.randf_range(0.21,0.38),
					rng.randf_range(0.45,0.65))*cell
				var offset := Vector3(cell*x,y+size.y*0.5,cell*z)
				var body := movable(parent,center+offset,rng.randf_range(-0.43,0.43),
					maxf(4.0,size.x*size.y*size.z*1270.0),true)
				var face := Art.box(body,Vector3.ZERO,size,tones[rng.randi_range(0,4)])
				register_surface(body,Surface.Kind.BRICK if burnt else Surface.Kind.CONCRETE,[face])
				var collider := BoxShape3D.new()
				collider.size = size
				add_shape(body,collider)
				y += size.y+0.007


func building(parent: Node3D, center: Vector3, dims: Vector3, sides: int, brick := false) -> Node3D:
	parent = placed_asset(parent, "building", "벽돌 건물" if brick else "콘크리트 건물", center)
	var floors := int(dims.y/2.7)
	var solid_mat: Material = materials.brick if brick else materials.concrete
	var face := Art.box(parent,center+Vector3(0,dims.y*0.5,0),dims,solid_mat)
	Art.box(parent,center+Vector3(0,dims.y+0.08,0),dims*Vector3(1.035,0.0,1.035)+Vector3(0,0.16,0),materials.cream)
	Art.box(parent,center+Vector3(0.10,dims.y+0.43,-0.18),Vector3(1.70,0.54,1.53),materials.concrete)
	for floor_i in range(floors):
		var y := 1.48+float(floor_i)*2.62
		for wall in range(2):
			if wall == 1 and sides == 1:
				continue
			var facade_span := dims.z if wall==0 else dims.x
			var bays := maxi(2,floori(facade_span/1.72))
			for i in range(bays):
				var s := (i+0.5)*facade_span/float(bays)-facade_span*0.5
				var window := Vector3(0.039,1.09,1.21) if wall==0 else Vector3(1.21,1.09,0.039)
				var pos := Vector3(dims.x*0.5+0.026,y,s) if wall==0 else Vector3(s,y,dims.z*0.5+0.026)
				Art.box(parent,center+pos,window,materials.cream)
				Art.box(parent,center+pos+(Vector3.RIGHT if wall==0 else Vector3.BACK)*0.028,
					window*Vector3(1.0 if wall==0 else 0.86,0.83,0.86 if wall==0 else 1.0),materials.glass)
				if floor_i>0 and i%3==0 and wall==0:
					Art.box(parent,center+pos+Vector3(0.17,-0.66,0.37),
						Vector3(0.29,0.31,0.44),materials.fence)
		Art.box(parent,center+Vector3(0,0.21+floor_i*2.62,0),
			Vector3(dims.x+0.10,0.11,dims.z+0.11),materials.concrete)
	register_surface(Art.solid(parent,center+Vector3(0,dims.y*0.5,0),dims),
		Surface.Kind.BRICK if brick else Surface.Kind.CONCRETE,[face])
	return parent


func neighborhood() -> void:
	var blocks := layer("RiversideNeighborhood")
	var first := building(blocks,Vector3(-22.10,0,-4.9),Vector3(5.1,8.12,7.2),2,true)
	building(blocks,Vector3(-23,0,-13.7),Vector3(5.7,6.42,8.5),2)
	var third := building(blocks,Vector3(-23.3,0,3.40),Vector3(5.3,5.84,7.5),2)
	building(blocks,Vector3(-23.3,0,10.1),Vector3(5.3,5.61,5.4),2,true)
	building(blocks,Vector3(-3.5,-0.1,-21.0),Vector3(6.1,8.4,6.2),2,true)
	building(blocks,Vector3(4.40,-0.1,-21.6),Vector3(6.1,5.75,6.0),2)
	building(blocks,Vector3(23.9,-0.08,-9.9),Vector3(5.65,6.28,8.4),2)
	Art.box(first,Vector3(-19.3,2.78,-4.3),Vector3(1.15,0.14,4.63),materials.glass)
	Art.box(third,Vector3(-19.4,2.61,3.38),Vector3(0.97,0.16,3.55),materials.roof)
	var shed := SHED_CENTER
	var cabin := preview_asset(blocks, "site-shed", "현장 창고")
	Art.box(cabin,shed+Vector3(0,SHED_SIZE.y*0.5,0),SHED_SIZE,materials.cream)
	var roof := Art.box(cabin,shed+Vector3(0,2.19,0),Vector3(2.75,0.15,3.46),materials.roof)
	roof.rotation.z = -0.049
	Art.box(cabin,shed+Vector3(0.60,0.96,1.563),Vector3(0.72,1.75,0.055),materials.frame)
	Art.box(cabin,shed+Vector3(-0.57,1.26,1.57),Vector3(0.79,0.55,0.04),materials.glass)
	Art.solid(cabin,shed+Vector3(0,SHED_SIZE.y*0.5,0),SHED_SIZE)


func riverside() -> void:
	var hills := layer("RiverAndHills")
	ground_strip(hills,-82,82,-54,-36,materials.water,-0.61)
	ground_strip(hills,-82,82,-82,-54,materials.grass,-0.12)
	var bridge := preview_asset(hills, "river-bridge", "하천 교량")
	for j in range(5):
		Art.box(bridge,Vector3(-37+j*18,0.47,-40.2),Vector3(0.79,2.35,0.86),materials.concrete)
	Art.box(bridge,Vector3(5.0,1.73,-40.2),Vector3(92,0.65,5.15),materials.concrete)
	for z in [-42.57,-37.83]:
		Art.box(bridge,Vector3(5,2.19,z),Vector3(91,0.25,0.12),materials.frame)
	for i in range(11):
		var shade := Art.material(Color("#74856a").lerp(Color("#4d6859"),float(i%4)/4.0))
		var p := Vector3(-74+14.1*i,-2.9,-71.5-rng.randf_range(0,11))
		var hill := Art.mesh(hills,Art.sphere(1.0,19,7),shade,p)
		hill.scale = Vector3(rng.randf_range(15,26),rng.randf_range(8,17),rng.randf_range(11,18))
	for i in range(4):
		var moss := Art.material(Color("#74845a").lerp(Color("#526d4f"),0.22*i))
		var hill := Art.mesh(hills,Art.sphere(1.0,22,8),moss,Vector3(44.0+i*10,-3.2,-9.5+i*9.5))
		hill.scale = Vector3(12.0+i*4,6.6+i*1.85,20.0-i*1.8)
	for i in range(10):
		var p := Vector3(-24+i*5.4,1.7,-62.1)
		var tall := 2.7+float((i+2)%4)*0.91
		var apartment := preview_asset(hills, "riverside-building-%d" % ((i+2)%4+1),
			"강 건너편 건물 · 유형 %d" % ((i+2)%4+1))
		Art.box(apartment,p+Vector3(0,tall*0.5,0),Vector3(3.35,tall,2.7),materials.cream)
		for level in range(3):
			Art.box(apartment,p+Vector3(0,0.78+level*1.42,1.354),Vector3(2.72,0.15,0.055),materials.glass)


func add_tree(base: Vector3, scale_value: float) -> void:
	var height := scale_value*2.9
	trunk.append(Transform3D(Basis.IDENTITY.scaled(Vector3(0.17*scale_value,height,0.17*scale_value)),
		base+Vector3(0,height*0.5,0)))
	var palette_ := [Color("#586846"),Color("#728250"),Color("#889257"),Color("#9c9b63")]
	for i in range(7):
		var theta := rng.randf()*TAU
		var xz := rng.randf_range(0.0,0.71)*scale_value
		var p := base+Vector3(xz*cos(theta),height+rng.randf_range(-0.27,0.71)*scale_value,xz*sin(theta))
		var s := scale_value*rng.randf_range(0.72,1.24)
		canopy.append(Transform3D(Basis(Vector3.UP,theta).scaled(Vector3(s,s*0.81,s)),p))
		leaves.append(palette_[rng.randi_range(0,palette_.size()-1)])


func natural_detail(include_tests := false) -> void:
	var plants := layer("VegetationAndSurfaceDetail")
	track_prints(plants)
	for p in [Vector3(-18.65,0,-10.15),Vector3(-18.65,0,2.26),Vector3(-18.65,0,12.5),
			Vector3(-7.8,0,-13.25),Vector3(-2.1,0,-14.62),Vector3(9.4,0,-14.74),
			Vector3(14.14,0,-11.5),Vector3(15.4,0,9.7),Vector3(12.5,0,14.1)]:
		add_tree(p, rng.randf_range(0.82,1.26))
	for i in range(30):
		var p := Vector3(rng.randf_range(-34,34),-0.12,rng.randf_range(-34,-17))
		add_tree(p,rng.randf_range(0.67,1.26))
	for i in range(19):
		add_tree(Vector3(rng.randf_range(16.6,35.0),-0.09,rng.randf_range(-16,29)),
			rng.randf_range(0.55,1.04))
	if include_tests:
		var saved_rng := rng.state
		for i in range(29):
			var z := rng.randf_range(61.0,123.0)
			var center := TestCourse.road_center(z)
			var side := -1.0 if i%3!=0 else 1.0
			var p := Vector3(center.x+side*rng.randf_range(5.8,18.0),0,z)
			p.y = TestCourse.ground_y(p)-0.035
			add_tree(p,rng.randf_range(0.86,1.55))
		rng.state = saved_rng
	var stem := CylinderMesh.new()
	stem.height = 1.0
	stem.bottom_radius = 0.56
	stem.top_radius = 0.37
	stem.radial_segments = 8
	Art.instances(plants,stem,materials.pine,trunk)
	Art.instances(plants,Art.sphere(1.0,11,5),Art.material(Color.WHITE,0.92),canopy,leaves)
	weeds(plants)
	var stones: Array[Transform3D] = []
	var colors := PackedColorArray()
	for i in range(1480):
		var p := Vector3(rng.randf_range(-9.5,15.4),0.012,rng.randf_range(-14,14.7))
		if absf(p.x-DIG_CENTER.x)<DIG_SIZE.x*0.5 and absf(p.z-DIG_CENTER.z)<DIG_SIZE.y*0.5:
			continue
		if absf(p.x-DROP_CENTER.x)<DROP_SIZE.x*0.5 and absf(p.z-DROP_CENTER.z)<DROP_SIZE.y*0.5:
			continue
		var s := rng.randf_range(0.013,0.063)
		stones.append(Transform3D(Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3(s*1.18,s*0.42,s)),p))
		colors.append(Color("#947657").lerp(Color("#c2b398"),rng.randf()))
	Art.instances(plants,Art.sphere(1,6,2),Art.material(Color.WHITE),stones,colors)


func track_prints(parent: Node3D) -> void:
	var dust := Art.material(Color(0.30,0.21,0.15,0.22))
	dust.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var grooves: Array[Transform3D] = []
	var route := Curve3D.new()
	route.add_point(Vector3(-10.05,0.003,8.4),Vector3.ZERO,Vector3(2.5,0,0.25))
	route.add_point(Vector3(-4.2,0.003,7.5),Vector3(-2.14,0,1.7),Vector3(2.1,0,-1.9))
	route.add_point(Vector3(-2.30,0.003,3.75),Vector3(0.20,0,1.66),Vector3.ZERO)
	for i in range(45):
		var t := float(i)/45.0*route.get_baked_length()
		var p := route.sample_baked(t)
		var forward := (route.sample_baked(t+0.12)-p).normalized()
		var axis := Vector3.UP.cross(forward)
		for side in [-1,1]:
			var stamp := Basis(axis,Vector3.UP,-forward).scaled(Vector3(0.28,0.006,0.052))
			grooves.append(Transform3D(stamp,p+axis*(0.71*side)))
	var marks := Art.instances(parent,BoxMesh.new(),dust,grooves)
	marks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func weeds(parent: Node3D) -> void:
	var verts := SurfaceTool.new()
	verts.begin(Mesh.PRIMITIVE_TRIANGLES)
	for a in [0.1,1.1,2.0,3.1,4.4]:
		var forward := Vector3(sin(a),0,cos(a))
		var across := forward.cross(Vector3.UP)
		verts.add_vertex(-across*0.061+forward*0.032)
		verts.add_vertex(across*0.061+forward*0.032)
		verts.add_vertex(Vector3.UP*0.46+forward*0.19)
	verts.generate_normals()
	var weed_mat := Art.material(Color.WHITE)
	weed_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var poses: Array[Transform3D] = []
	var color := PackedColorArray()
	for i in range(510):
		var p := Vector3.ZERO
		if i%3==0:
			p = Vector3(rng.randf_range(-9.5,15.4),0.015,rng.randf_range(-14.55,-14.1))
		elif i%3==1:
			p = Vector3(rng.randf_range(15.18,16.75),-0.008,rng.randf_range(-14.0,14.0))
		else:
			p = Vector3(rng.randf_range(-8.5,15.3),-0.045,rng.randf_range(-17.9,-15.0))
		var s := rng.randf_range(0.36,0.94)
		poses.append(Transform3D(Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3(s*1.3,s,s)),p))
		color.append(Color("#6d7750").lerp(Color("#baa376"),rng.randf()))
	var batch := Art.instances(parent,verts.commit(),weed_mat,poses,color)
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
