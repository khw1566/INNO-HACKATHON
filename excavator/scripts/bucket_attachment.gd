extends RefCounted
## Interchangeable bucket geometry and soil parameters in metres and cubic metres.

const Art = preload("res://excavator/scripts/art.gd")
const STANDARD := "dig-150"
const SPECS := {
	"dig-080": {"label":"소형 굴착", "liters":80, "size":Vector3(0.43,0.94,0.94), "teeth":4},
	"dig-150": {"label":"표준 굴착", "liters":150, "size":Vector3(0.65,1,1), "teeth":5},
	"dig-230": {"label":"대형 굴착", "liters":230, "size":Vector3(0.85,1.08,1.06), "teeth":6},
	"rock-120": {"label":"암석용", "liters":120, "size":Vector3(0.56,1.02,1.08), "teeth":4, "plate":0.045},
	"grade-200": {"label":"평탄화", "liters":200, "size":Vector3(1.16,0.79,0.85), "teeth":0},
	"micro-035": {"label":"좁은 트렌치", "liters":35, "size":Vector3(0.23,1.02,0.91), "teeth":2},
	"v-095": {"label":"V형 배수로", "liters":95, "size":Vector3(0.83,1.07,1.0), "teeth":3, "v_rise":0.28},
	"screen-140": {"label":"채버킷", "liters":140, "size":Vector3(0.68,1.0,1.0), "teeth":5, "ribs":9, "screen_rate":0.70},
	"rake-075": {"label":"갈퀴형 채버킷", "liters":75, "size":Vector3(0.88,0.90,1.03), "teeth":7, "ribs":7, "screen_rate":0.86},
}
# Inside surface from upper back to cutting lip, expressed as (Y, Z) at the CAD pivot.
const PROFILE := [
	Vector2(0.068,-0.15),Vector2(-0.026,-0.35),Vector2(-0.188,-0.47),
	Vector2(-0.349,-0.48),Vector2(-0.477,-0.39),Vector2(-0.53,-0.18),Vector2(-0.51,0.19),
]
# Outer rail of the V wings, from the back plate to the cutting edge (Y, Z).
const V_SIDE_RAIL := [
	Vector2(0.085,-0.15),Vector2(0.018,-0.35),Vector2(-0.075,-0.43),
	Vector2(-0.15,-0.42),Vector2(-0.19,-0.32),Vector2(-0.20,-0.17),Vector2(-0.22,0.09),
]
const SOLID_FACES := [[0,1,2,3],[4,5,6,7],[0,4,5,1],[1,5,6,2],[2,6,7,3],[3,7,4,0]]

var id: String
var capacity: float
var size: Vector3
var tooth: Vector3
var rims: PackedVector3Array
var bottom: Vector3
var full_center: Vector3
var v_rise: float
var screen_rate: float
var ribs: int
var contacts: Array[Shape3D] = []
var wall := ConvexPolygonShape3D.new()
var envelope := PackedVector3Array()


func _init(bucket_id: String) -> void:
	id = bucket_id
	var spec: Dictionary = SPECS[id]
	capacity = float(spec.liters)/1000.0
	size = spec.size
	v_rise = spec.get("v_rise",0.0)
	screen_rate = spec.get("screen_rate",0.0)
	ribs = spec.get("ribs",0)
	tooth = scaled_point(Vector3(0,-0.556,0.248) if spec.teeth>0 else Vector3(0,-0.54,0.21))
	bottom = scaled_point(Vector3(0,-0.48,-0.22))
	full_center = scaled_point(Vector3(0,-0.385,-0.17))
	rims.append(scaled_point(Vector3(0,-0.51,0.19)))
	for side in [-1.0,1.0]:
		rims.append(Vector3(size.x*side*(0.20 if v_rise>0.0 else 0.445),-0.445*size.y,0.15*size.z))
		rims.append(Vector3(size.x*side*0.445,-0.22*size.y,0.01*size.z))


func scaled_point(point: Vector3) -> Vector3:
	return point*Vector3(size.x/0.65,size.y,size.z)


func lip_width() -> float:
	return size.x*(0.38 if v_rise>0.0 else 1.0)


func make_model(cel_shading := false) -> Node3D:
	contacts.clear()
	envelope.clear()
	var model := Node3D.new()
	model.name = id.replace("-","_")
	var spec: Dictionary = SPECS[id]
	var plate: float = spec.get("plate",0.027)
	var shell := SurfaceTool.new()
	shell.begin(Mesh.PRIMITIVE_TRIANGLES)
	var edge := SurfaceTool.new()
	edge.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lip_panel := PROFILE.size()-2
	var lip_join := 0.86 if ribs>7 else 0.15
	var lip_end := 1.0 if ribs==7 else 1.03
	var lip_thickness := plate if ribs==7 else plate*1.5
	for i in PROFILE.size()-1:
		var on_lip := i==lip_panel and ribs!=7
		var shell_end := lip_join if on_lip else 1.0
		if ribs==0 or i==0:
			var hidden: Array = [4] if on_lip else []
			if v_rise>0.0:
				hidden.append_array([3,5])
			add_strip(shell,i,-0.5,0.5,plate,0.0,shell_end,hidden)
		else:
			var rib_width := rib_fraction()
			var crossbar := ribs>7 and i in [2,4,5]
			if crossbar:
				add_strip(shell,i,-0.5,0.5,plate,0.02,0.19)
			for rib in ribs:
				var x := rib_center(rib)
				var left := x-rib_width*0.5
				var right := x+rib_width*0.5
				if crossbar:
					add_strip(shell,i,left,right,plate,0.0,0.02,[4])
				var start := 0.19 if crossbar else 0.0
				var hidden: Array = [2] if crossbar else []
				if on_lip:
					hidden.append(4)
				add_strip(shell,i,left,right,plate,start,shell_end,hidden)
		if on_lip:
			add_strip(edge,i,-0.5,0.5,lip_thickness,lip_join,lip_end)
	for side in [-1.0,1.0]:
		if v_rise>0.0:
			add_v_side(shell,side,plate)
		elif ribs!=7:
			add_cheek(shell,side,plate)
	var steel: Material = Art.material(Color("#626460"),0.65,0.46)
	var paint: Material = Art.material(Color("#b88a39"),0.63,0.30)
	var cutting_edge: Material = Art.material(Color("#bdac87"),0.56,0.52)
	if cel_shading:
		steel = Art.cel_from_material(steel)
		paint = Art.cel_from_material(paint)
		cutting_edge = Art.cel_from_material(cutting_edge)
	shell.generate_normals()
	Art.mesh(model,shell.commit(),steel)
	var count: int = spec.teeth
	for i in count:
		var x := (rib_center(i) if ribs==7 else float(i+1)/(count+1)-0.5)*lip_width()
		var half := minf(0.078 if id=="rock-120" else 0.056,lip_width()/(count+2)*0.49)
		add_tooth(edge,x,half,lip_end,lip_thickness,plate)
	edge.generate_normals()
	Art.mesh(model,edge.commit(),cutting_edge)
	# Shared pin and linkage locations keep the existing rocker and dogbone geometry.
	for side in [-1.0,1.0]:
		var cheek := Art.box(model,Vector3(side*0.172,0.023,-0.122),Vector3(0.055,0.38,0.15),paint)
		cheek.rotation.x = -0.43
	for pin: Vector3 in [Vector3.ZERO,Vector3(0,0.19,-0.18)]:
		Art.cylinder(model,pin,0.039,0.43,steel,-1,12).rotation.z = PI*0.5
		envelope.append(pin+Vector3(-0.215,0.04,0.02))
		envelope.append(pin+Vector3(0.215,0.04,-0.02))
	wall.points = envelope
	return model


func rib_fraction() -> float:
	return (0.56 if ribs>7 else 0.36)/ribs


func rib_center(index: int) -> float:
	var width := rib_fraction()
	return lerpf(-0.5+width,0.5-width,float(index)/(ribs-1))


func sieve_gap_x(index: int) -> float:
	return (rib_center(index)+rib_center(index+1))*0.5*size.x


func sieve_opening_mm() -> float:
	if ribs<2:
		return 0.0
	return (rib_center(1)-rib_center(0)-rib_fraction())*size.x*1000.0


func section(index: int, fraction: float) -> Vector3:
	var p: Vector2 = PROFILE[index]
	var width := size.x
	if v_rise>0.0:
		width *= [1.0,0.96,0.80,0.55,0.39,0.37,0.38][index]
	return Vector3(width*fraction,p.x*size.y,p.y*size.z)


func add_strip(surface: SurfaceTool, i: int, left: float, right: float, thickness: float,
		start := 0.0, end := 1.0, hidden_faces: Array = []) -> void:
	var a := section(i,left)
	var b := section(i,right)
	var c := section(i+1,right)
	var d := section(i+1,left)
	var first := section_outward(i)
	var next := section_outward(i+1)
	var start_offset := first.lerp(next,start)*thickness
	var end_offset := first.lerp(next,end)*thickness
	var points := PackedVector3Array([a.lerp(d,start),b.lerp(c,start),b.lerp(c,end),a.lerp(d,end)])
	# Both curved panels use the same outer vertices at their common bend.
	points.append_array(PackedVector3Array([
		points[0]+start_offset,points[1]+start_offset,points[2]+end_offset,points[3]+end_offset,
	]))
	add_solid(surface,points,hidden_faces)


func strip_outward(index: int) -> Vector3:
	var along := section(index+1,0.0)-section(index,0.0)
	return Vector3(0,-along.z,along.y).normalized()


func section_outward(index: int) -> Vector3:
	if index==0:
		return strip_outward(0)
	if index==PROFILE.size()-1:
		return strip_outward(index-1)
	var before := strip_outward(index-1)
	var after := strip_outward(index)
	return (before+after)/(1.0+before.dot(after))


func add_tooth(surface: SurfaceTool, x: float, half: float, lip_end: float, lip_thickness: float, plate: float) -> void:
	var last := PROFILE.size()-1
	var root := section(last-1,0.0).lerp(section(last,0.0),lip_end)
	var tip_half := half*0.52
	var root_half := minf(half,rib_fraction()*size.x*0.5) if ribs==7 else half
	var upper := PackedVector3Array([
		root+Vector3(x-root_half,0,0),root+Vector3(x+root_half,0,0),
		Vector3(x+tip_half,tooth.y+0.009,tooth.z),
		Vector3(x-tip_half,tooth.y+0.009,tooth.z),
	])
	var root_offset := section_outward(last-1).lerp(section_outward(last),lip_end)*lip_thickness
	var tip_offset := Vector3.DOWN*maxf(0.018,plate*0.62)
	upper.append_array(PackedVector3Array([
		upper[0]+root_offset,upper[1]+root_offset,upper[2]+tip_offset,upper[3]+tip_offset,
	]))
	# The root is covered by the lip or rake tine. Keep it out of the render mesh.
	add_solid(surface,upper,[2])


func add_v_side(surface: SurfaceTool, side: float, plate: float) -> void:
	var last := PROFILE.size()-1
	for i in last:
		var rail_a: Vector2 = V_SIDE_RAIL[i]
		var rail_b: Vector2 = V_SIDE_RAIL[i+1]
		var upper_a := Vector3(side*size.x*0.48,rail_a.x*size.y,rail_a.y*size.z)
		var upper_b := Vector3(side*size.x*0.48,rail_b.x*size.y,rail_b.y*size.z)
		var base_a := section(i,side*0.5)
		var base_b := section(i+1,side*0.5)
		var side_offset := Vector3(side*plate,0,0)
		var panel := PackedVector3Array([
			base_a,base_b,upper_b,upper_a,
			base_a+section_outward(i)*plate,base_b+section_outward(i+1)*plate,
			upper_b+side_offset,upper_a+side_offset,
		])
		var hidden: Array = [2]
		if i>0:
			hidden.append(5)
		if i<last-1:
			hidden.append(3)
		add_solid(surface,panel,hidden)


func add_cheek(surface: SurfaceTool, side: float, plate: float) -> void:
	var inner := PackedVector3Array()
	for i in PROFILE.size():
		inner.append(section(i,0.5*side))
	var points := inner.duplicate()
	for point in inner:
		points.append(point+Vector3(side*plate,0,0))
	for i in range(1,inner.size()-1):
		add_face(surface,points,[0,i,i+1],Vector3(-side,0,0))
		var n := inner.size()
		add_face(surface,points,[n,n+i,n+i+1],Vector3(side,0,0))
	for i in inner.size():
		var j := (i+1)%inner.size()
		var side_edge := inner[j]-inner[i]
		add_face(surface,points,[i,j,j+inner.size(),i+inner.size()],Vector3(0,-side_edge.z,side_edge.y))
	add_contact(points)


func add_solid(surface: SurfaceTool, points: PackedVector3Array, hidden_faces: Array) -> void:
	var center := Vector3.ZERO
	for point in points:
		center += point/8.0
	for index in SOLID_FACES.size():
		if index in hidden_faces:
			continue
		var face: Array = SOLID_FACES[index]
		var face_center := Vector3.ZERO
		for point: int in face:
			face_center += points[point]*0.25
		add_face(surface,points,face,face_center-center)
	add_contact(points)


func add_face(surface: SurfaceTool, points: PackedVector3Array, face: Array, outward: Vector3) -> void:
	var a := points[face[0]]
	for i in range(1,face.size()-1):
		var b := points[face[i]]
		var c := points[face[i+1]]
		var normal := (b-a).cross(c-a)
		if normal.length_squared()<0.000000001:
			continue
		surface.add_vertex(a)
		surface.add_vertex(c if normal.dot(outward)>0.0 else b)
		surface.add_vertex(b if normal.dot(outward)>0.0 else c)


func add_contact(points: PackedVector3Array) -> void:
	var shape := ConvexPolygonShape3D.new()
	shape.points = points
	shape.margin = 0.002
	contacts.append(shape)
	envelope.append_array(points)
