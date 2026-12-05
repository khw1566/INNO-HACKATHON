extends RefCounted

const Art = preload("res://excavator/scripts/art.gd")
const Barrier = preload("res://excavator/assets/props/l2/A022-concrete-jersey-barrier.glb")
const Post = preload("res://excavator/assets/props/l2/A069-slim-delineator-post.glb")
const KimChunSik = preload("res://excavator/assets/characters/kim-chun-sik/kim-chun-sik-basic.glb")
const Protagonist = preload("res://excavator/assets/characters/protagonist-student/protagonist-student-basic.glb")
const CharacterAtlas = preload("res://excavator/shaders/character_atlas.gdshader")
const LANE := 3.45
const STARTS := [
	Vector3(-14.65,0,28), Vector3(-14.65,0,56), Vector3(-14.65,0,127),
]
const LABELS := ["장애물 돌파", "산지 도로", "건물 밀집지역"]
const PROFILE := [
	Vector3(-14.65,0,49), Vector3(-14.65,0,58), Vector3(-13,0.55,63),
	Vector3(-8,1.95,71), Vector3(-6,3.35,79), Vector3(-9,4.48,86),
	Vector3(-15,4.48,94), Vector3(-20,3.44,102), Vector3(-20,2.16,110),
	Vector3(-16,0.8,119), Vector3(-14.65,0,126), Vector3(-14.65,0,168),
]
const RAMP := [Vector2(36,0),Vector2(38,0.27),Vector2(40,0.58),Vector2(42,0.27),Vector2(44,0)]
const RAMP_HALF := 1.47
# Kim Chun-sik and the protagonist greet the F4 start from the east shoulder, clear of the 3.45 m lane.
const GUIDE_AT := Vector3(-9.7,0,33.0)
const GUIDE_HEIGHT := 1.7
const PLAYER_AT := Vector3(-8.85,0,32.25)
const PLAYER_HEIGHT := 1.72
# Meshy image-to-3d mesh bounds: 0.951 units tall, centred on its origin.
const GUIDE_MESH_HEIGHT := 0.951
const PLAYER_MESH_HEIGHT := 0.950
# Face the start line to the south-west so the arriving operator sees them head-on.
const CHARACTER_YAW := -PI*0.82


static func road_center(z: float) -> Vector3:
	for i in range(1,PROFILE.size()):
		var a: Vector3 = PROFILE[i-1]
		var b: Vector3 = PROFILE[i]
		if z<=b.z:
			return a.lerp(b,clampf(inverse_lerp(a.z,b.z,z),0,1))
	return PROFILE.back()


static func shoulder(offset: float, elevation: float) -> float:
	return elevation + clampf((absf(offset)-LANE)/8.0,0,1)*elevation*(0.55 if offset<0 else -0.74)


static func ground_y(p: Vector3) -> float:
	if p.z>=49.0 and p.z<=168.0:
		var center := road_center(p.z)
		return shoulder(p.x-center.x,center.y)
	if absf(p.x-STARTS[0].x)>RAMP_HALF or p.z<RAMP[0].x or p.z>RAMP.back().x:
		return 0.0
	for i in range(1,RAMP.size()):
		var a: Vector2 = RAMP[i-1]
		var b: Vector2 = RAMP[i]
		if p.z<=b.x:
			return lerpf(a.y,b.y,inverse_lerp(a.x,b.x,p.z))
	return 0.0


static func build(yard) -> void:
	var root: Node3D = yard.layer("ConnectedDrivingTests")
	terrain(yard,root)
	obstacles(yard,root)
	mountain(yard,root)
	district(yard,root)
	course_characters(yard,root)
	for i in STARTS.size():
		var start: Vector3 = STARTS[i]
		signpost(yard,root,start+Vector3(-4.8,0,2),LABELS[i])
	for x in [-45.0,15.0]:
		Art.solid(root,Vector3(x,2,97),Vector3(0.35,8,144))
	Art.solid(root,Vector3(-15,1,168),Vector3(61,3,0.4))


static func terrain(yard, root: Node3D) -> void:
	var road: Node3D = yard.preview_asset(root,"test-course-road","연결 훈련장 도로와 산지 경사")
	var offsets := [-31.0,-11.45,-LANE,LANE,11.45,31.0]
	var material: Dictionary = yard.materials
	for band in range(offsets.size()-1):
		for i in range(PROFILE.size()-1):
			var a: Vector3 = PROFILE[i]
			var b: Vector3 = PROFILE[i+1]
			var route := band==2
			var mat: Material = material.grass
			if route:
				mat = material.soil if a.z>=58 and b.z<=126 else material.asphalt
			var low: float = offsets[band]
			var high: float = offsets[band+1]
			var quad := PackedVector3Array([
				actual(a,low),actual(a,high),actual(b,high),actual(b,low),
			])
			var segment := SurfaceTool.new()
			segment.begin(Mesh.PRIMITIVE_TRIANGLES)
			Art.quad(segment,quad)
			segment.generate_normals()
			var render := Art.mesh(road,segment.commit(),mat)
			render.create_trimesh_collision()
			(render.get_child(0) as StaticBody3D).collision_layer = 8


static func actual(center: Vector3, offset: float) -> Vector3:
	return Vector3(center.x+offset,shoulder(offset,center.y)-0.016,center.z)


static func obstacles(yard, root: Node3D) -> void:
	var ramp: Node3D = yard.preview_asset(root,"test-course-earth-ramp","장애물 돌파 흙 램프")
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(1,RAMP.size()):
		var a: Vector2 = RAMP[i-1]
		var b: Vector2 = RAMP[i]
		var x: float = STARTS[0].x
		var left := Vector3(x-RAMP_HALF,a.y,a.x)
		var right := Vector3(x+RAMP_HALF,a.y,a.x)
		var back_left := Vector3(x-RAMP_HALF,b.y,b.x)
		var back_right := Vector3(x+RAMP_HALF,b.y,b.x)
		Art.quad(surface,PackedVector3Array([left,right,back_right,back_left]))
		for side in [Vector2(-1,0),Vector2(1,0)]:
			var near := left if side.x<0 else right
			var far := back_left if side.x<0 else back_right
			Art.quad(surface,PackedVector3Array([near,far,Vector3(far.x,0,far.z),Vector3(near.x,0,near.z)]),side.x<0)
	surface.generate_normals()
	var render := Art.mesh(ramp,surface.commit(),yard.materials.soil)
	render.create_trimesh_collision()
	(render.get_child(0) as StaticBody3D).collision_layer = 8
	# Loose pieces are moved by the blade. The concrete barriers set the slalom edges.
	for p: Vector3 in [Vector3(-14.9,0,32),Vector3(-13.5,0,33.4),Vector3(-15.5,0,34.2),Vector3(-14.8,0,45.4)]:
		yard.cone(root,p)
	var blocks: Node3D = yard.preview_asset(root,"test-course-loose-block","돌파 코스 이동식 콘크리트 블록")
	for i in 3:
		var body: RigidBody3D = yard.movable(blocks,Vector3(-15.1+i*0.46,0.17,33.7),0.24*i,22.0)
		var shape := BoxShape3D.new()
		shape.size = Vector3(0.40,0.32,0.36)
		Art.box(body,Vector3.ZERO,shape.size,yard.materials.concrete)
		yard.add_shape(body,shape)
	for p: Vector2 in [Vector2(-17.0,31.0),Vector2(-12.25,35.1),Vector2(-17.0,46.4)]:
		place_barrier(yard,root,Vector3(p.x,0,p.y),PI*0.42)


static func place_barrier(_yard, root: Node3D, at: Vector3, yaw: float) -> void:
	var piece := Barrier.instantiate() as Node3D
	piece.position = at
	piece.rotation.y = yaw
	root.add_child(piece)
	Art.solid(piece,Vector3(0,0.42,0),Vector3(2.35,0.84,0.60))


static func mountain(yard, root: Node3D) -> void:
	for z in range(61,124,4):
		var at := road_center(float(z))
		for side in [-1,1]:
			var post := Post.instantiate() as Node3D
			post.position = at+Vector3(side*3.15,0,0)
			root.add_child(post)
			for visual: MeshInstance3D in post.find_children("*","MeshInstance3D",true,false):
				for index in visual.mesh.get_surface_count():
					var mat := visual.get_active_material(index)
					match mat.resource_name:
						"RubberBase": visual.set_surface_override_material(index,yard.materials.black)
						"OrangePost": visual.set_surface_override_material(index,yard.materials.orange)
						"ReflectiveCollars": visual.set_surface_override_material(index,yard.materials.line)
	for z in range(66,119,7):
		var center := road_center(float(z))
		var at := center+Vector3(3.7,0,0)
		at.y = ground_y(at)-0.02
		place_barrier(yard,root,at,PI*0.5)


static func district(yard, root: Node3D) -> void:
	for i in 3:
		var z := 137.0+i*10.0
		for side in [-1,1]:
			var x: float = -14.65+side*(6.55+(0.5 if i==1 and side<0 else 0.0))
			var center := Vector3(x,0,z)
			var height := 5.4+i*2.7
			var block: Node3D = yard.placed_asset(root,"test-course-building","밀집 구역 저층 건물",center)
			yard.building(block,center,Vector3(6.3,height,7.5),4,(i+side)%2==0)
			if side>0:
				for floor_idx in range(int(height/2.7)):
					for bay in [-2.0,0.0,2.0]:
						var frame := center+Vector3(-3.178,1.48+floor_idx*2.62,bay)
						Art.box(block,frame,Vector3(0.04,1.09,1.21),yard.materials.cream)
						Art.box(block,frame-Vector3(0.028,0,0),Vector3(0.037,0.90,1.04),yard.materials.glass)
		var rail: Node3D = yard.preview_asset(root,"test-course-curb","밀집 구역 차도 경계석")
		for side in [-1,1]:
			var curb := Vector3(-14.65+side*3.23,0.06,z)
			Art.box(rail,curb,Vector3(0.16,0.13,7.7),yard.materials.concrete)
			Art.solid(root,curb,Vector3(0.16,0.13,7.7))
	for z in range(130,166,4):
		Art.box(root,Vector3(-14.65,-0.008,z),Vector3(0.09,0.012,1.85),yard.materials.ochre)
	for p: Vector2 in [Vector2(-12.95,140),Vector2(-16.35,150),Vector2(-12.95,159)]:
		place_barrier(yard,root,Vector3(p.x,0,p.y),PI*0.06)


static func signpost(yard, root: Node3D, at: Vector3, caption: String) -> void:
	var sign: Node3D = yard.preview_asset(root,"test-course-sign","훈련 구역 안내 표지")
	Art.cylinder(sign,at+Vector3(0,0.9,0),0.042,1.8,yard.materials.frame)
	Art.box(sign,at+Vector3(0,1.58,0),Vector3(1.78,0.59,0.10),yard.materials.black)
	var text := Label3D.new()
	text.text = caption
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Malgun Gothic","맑은 고딕","Noto Sans CJK KR"])
	text.font = font
	text.font_size = 46
	text.pixel_size = 0.0051
	text.modulate = Color("#ffe4a0")
	text.position = at+Vector3(0,1.58,-0.052)
	text.rotation.y = PI
	sign.add_child(text)


static func course_characters(yard, root: Node3D) -> void:
	var guide: Node3D = yard.preview_asset(root,"npc-kim-chun-sik-basic","김춘식 기본 복장 NPC")
	stand_character(guide,KimChunSik,"KimChunSik",GUIDE_AT,GUIDE_HEIGHT,GUIDE_MESH_HEIGHT,Vector3(0.62,GUIDE_HEIGHT,0.42))
	var player: Node3D = yard.preview_asset(root,"character-protagonist-student-basic","주인공 초반 복장 캐릭터")
	stand_character(player,Protagonist,"ProtagonistStudent",PLAYER_AT,PLAYER_HEIGHT,PLAYER_MESH_HEIGHT,Vector3(0.52,PLAYER_HEIGHT,0.34))


static func stand_character(parent: Node3D, model: PackedScene, title: String, at: Vector3, height: float,
		mesh_height: float, blocker: Vector3) -> void:
	# Meshy exports are centred on the origin: scale to the real height, then lift by half of it.
	var figure := model.instantiate() as Node3D
	figure.name = title
	figure.scale = Vector3.ONE*(height/mesh_height)
	figure.position = at+Vector3.UP*(height*0.5)
	figure.rotation.y = CHARACTER_YAW
	# Meshy atlases pack UV islands tightly; the atlas shader clamps the mip level so seams stay clean at distance.
	for mesh: MeshInstance3D in figure.find_children("*","MeshInstance3D",true,false):
		for index in mesh.mesh.get_surface_count():
			var source := mesh.get_active_material(index) as BaseMaterial3D
			var atlas := ShaderMaterial.new()
			atlas.shader = CharacterAtlas
			atlas.set_shader_parameter("albedo_texture",source.albedo_texture)
			mesh.set_surface_override_material(index,atlas)
	parent.add_child(figure)
	Art.solid(parent,at+Vector3(0,height*0.5,0),blocker,CHARACTER_YAW)
