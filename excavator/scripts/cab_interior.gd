extends Node3D

const Art = preload("res://excavator/scripts/art.gd")
const PICK_LAYER := 32
const MOUNT := Vector3(-0.51,0.844,0.0)
const EYE := Vector3(0.0,1.01,0.245)
const HALF_WIDTH := 0.43
const REAR := 0.675
const FRONT_LOW := -0.605
const FRONT_HIGH := -0.319
const ROOF := 1.33

var eye: Marker3D
var sticks: Array[Node3D] = []
var pedals: Array[Node3D] = []
var blade_lever: Node3D
var display: Label3D
var meter_bars: Array[MeshInstance3D] = []
var meter_colors: Array[StandardMaterial3D] = []
var warning: MeshInstance3D
var grip_targets: Dictionary = {}
var operator_override := false
var requested_left := Vector2.ZERO
var requested_right := Vector2.ZERO
var requested_tracks := Vector2.ZERO
var commanded_left := Vector2.ZERO
var commanded_right := Vector2.ZERO
var commanded_tracks := Vector2.ZERO
var commanded_blade := false

var trim := Art.material(Color("#c9b892"),0.62,0.16)
var dark := Art.material(Color("#303431"),0.75)
var rubber := Art.material(Color("#222523"),0.92)
var steel: Material = Art.material(Color("#69716c"),0.40,0.45)
var cushion := Art.material(Color("#4a4840"),0.94)
var orange := Art.material(Color("#db7b43"),0.56)
var bolts: Material = Art.material(Color("#aba69a"),0.38,0.56)


func _init(cel_shading := false) -> void:
	if cel_shading:
		steel = Art.cel_from_material(steel)
		bolts = Art.cel_from_material(bolts)


func _ready() -> void:
	build_shell()
	build_seat()
	build_controls()
	build_display()
	eye = Marker3D.new()
	eye.name = "SeatedEye"
	eye.position = EYE
	add_child(eye)


func build_shell() -> void:
	var shell := pivot(self,"CabShell",Vector3.ZERO)
	var glass := Art.material(Color(0.62,0.82,0.79,0.105),0.18)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	var roof := molded(shell,Vector3(0,1.345,0.171),Vector3(0.925,0.058,1.04),0.019,trim)
	roof.name = "Roof"
	molded(shell,Vector3(0,1.302,0.172),Vector3(0.84,0.028,0.97),0.008,dark)
	molded(shell,Vector3(0,0.024,0.028),Vector3(0.855,0.058,1.278),0.015,dark)
	molded(shell,Vector3(0,0.059,-0.19),Vector3(0.82,0.023,0.77),0.009,rubber)
	for z in range(9):
		Art.box(shell,Vector3(0,0.073,-0.522+z*0.078),Vector3(0.62,0.007,0.015),dark)
	for side in [-1,1]:
		var x: float = side*HALF_WIDTH
		var a := Vector3(x,0.28,FRONT_LOW)
		var b := Vector3(x,ROOF,FRONT_HIGH)
		var c := Vector3(x,ROOF,REAR)
		var d := Vector3(x,0.28,REAR)
		for segment: Array in [[a,b,0.047],[b,c,0.039],[c,d,0.044],[d,a,0.035]]:
			Art.beam(shell,segment[0],segment[1],segment[2],trim)
		var gutter: float = x-side*0.022
		Art.beam(shell,Vector3(gutter,0.287,FRONT_LOW),Vector3(gutter,ROOF,FRONT_HIGH),0.014,rubber)
		Art.beam(shell,Vector3(x,0.29,0.262),Vector3(x,1.31,0.262),0.025,trim)
		pane(shell,[a,b,c,d],glass)
		molded(shell,Vector3(x,0.15,0.04),Vector3(0.045,0.273,1.265),0.014,trim)
	Art.beam(shell,Vector3(-HALF_WIDTH,0.28,FRONT_LOW),Vector3(HALF_WIDTH,0.28,FRONT_LOW),0.049,trim)
	Art.beam(shell,Vector3(-HALF_WIDTH,ROOF,FRONT_HIGH),Vector3(HALF_WIDTH,ROOF,FRONT_HIGH),0.041,trim)
	pane(shell,[windshield(-HALF_WIDTH,0.28),windshield(-HALF_WIDTH,ROOF),
		windshield(HALF_WIDTH,ROOF),windshield(HALF_WIDTH,0.28)],glass)
	molded(shell,Vector3(0,0.146,-0.605),Vector3(0.865,0.27,0.042),0.011,dark)
	molded(shell,Vector3(0,0.157,REAR),Vector3(0.86,0.29,0.041),0.012,trim)
	pane(shell,[Vector3(-HALF_WIDTH,0.28,REAR),Vector3(-HALF_WIDTH,ROOF,REAR),
		Vector3(HALF_WIDTH,ROOF,REAR),Vector3(HALF_WIDTH,0.28,REAR)],glass)
	var wiper_base := windshield(-0.343,0.30)+Vector3(0,0,0.017)
	var wiper_end := windshield(-0.299,0.92)+Vector3(0,0,0.017)
	Art.beam(shell,wiper_base,wiper_end,0.012,steel)
	Art.beam(shell,wiper_end,windshield(-0.273,1.23)+Vector3(0,0,0.018),0.015,rubber)
	molded(shell,wiper_base,Vector3(0.031,0.038,0.018),0.004,rubber)


func windshield(x: float, y: float) -> Vector3:
	return Vector3(x,y,lerpf(FRONT_LOW,FRONT_HIGH,(y-0.28)/(ROOF-0.28)))


func build_seat() -> void:
	var seat := pivot(self,"Seat",Vector3(0,0,0.238))
	molded(seat,Vector3(0,0.246,0.030),Vector3(0.389,0.455,0.331),0.028,dark)
	molded(seat,Vector3(0,0.498,-0.003),Vector3(0.435,0.104,0.425),0.03,cushion)
	for side in [-1,1]:
		var x: float = side*0.177
		molded(seat,Vector3(x,0.539,0),Vector3(0.086,0.073,0.393),0.023,cushion)
		var rest := molded(seat,Vector3(side*0.263,0.632,0.179),Vector3(0.084,0.058,0.206),0.016,rubber)
		rest.rotation.x = deg_to_rad(3)
	var backing := molded(seat,Vector3(0,0.795,0.245),Vector3(0.417,0.510,0.128),0.028,cushion)
	backing.rotation.x = deg_to_rad(-10)
	molded(seat,Vector3(0,1.050,0.284),Vector3(0.249,0.124,0.103),0.022,cushion)


func build_controls() -> void:
	for i in 2:
		var side := -1.0 if i==0 else 1.0
		var x := side*0.317
		var name_side := "Left" if i==0 else "Right"
		var console := pivot(self,name_side+"Console",Vector3(x,0,-0.116))
		molded(console,Vector3(0,0.212,0.036),Vector3(0.193,0.388,0.54),0.020,dark)
		molded(console,Vector3(0,0.403,0.002),Vector3(0.204,0.043,0.53),0.012,rubber)
		var knob := Art.cylinder(console,Vector3(0,0.446,0.171),0.032,0.040,rubber,0.031,24)
		for ridge in 16:
			var theta := TAU*ridge/16.0
			Art.box(knob,Vector3(cos(theta)*0.032,0,sin(theta)*0.032),Vector3(0.004,0.023,0.004),dark)
		var stick := pivot(console,name_side+"Joystick",Vector3(0,0.419,-0.100))
		sticks.append(stick)
		for ring in range(4):
			var width := 0.143-ring*0.021
			molded(stick,Vector3(0,0.012+ring*0.014,0),Vector3(width,0.019,width*0.91),0.007,rubber)
		Art.cylinder(stick,Vector3(0,0.118,-0.004),0.021,0.121,dark,0.018)
		var grip := molded(stick,Vector3(0,0.172,-0.015),Vector3(0.071,0.096,0.053),0.015,dark)
		grip.rotation.x = deg_to_rad(-14)
		molded(grip,Vector3(-side*0.013,0.025,0.025),Vector3(0.018,0.027,0.007),0.003,steel)
		var thumb := Art.cylinder(grip,Vector3(side*0.015,0.026,0.026),0.009,0.006,rubber,-1,12)
		thumb.rotation.x = PI*0.5
		add_pick(stick,"left_stick" if i==0 else "right_stick",grip.position,Vector3(0.12,0.125,0.106))

		var pedal_x := side*0.080
		molded(self,Vector3(pedal_x,0.086,-0.409),Vector3(0.125,0.027,0.222),0.007,steel)
		var pedal := pivot(self,name_side+"TravelPedal",Vector3(pedal_x,0.105,-0.358))
		pedals.append(pedal)
		var tread := molded(pedal,Vector3(0,0.018,-0.060),Vector3(0.109,0.025,0.194),0.008,rubber)
		tread.rotation.x = deg_to_rad(8)
		for bar in range(6):
			Art.box(tread,Vector3(0,0.014,-0.071+bar*0.027),Vector3(0.086,0.005,0.008),steel)
		Art.beam(pedal,Vector3(0,0.020,-0.130),Vector3(0,0.391,-0.173),0.019,steel)
		molded(pedal,Vector3(0,0.394,-0.174),Vector3(0.072,0.049,0.052),0.010,dark)
		add_pick(pedal,"left_travel" if i==0 else "right_travel",
			Vector3(0,0.37,-0.151),Vector3(0.12,0.112,0.12))
		add_pick(pedal,"left_travel" if i==0 else "right_travel",
			tread.position,Vector3(0.124,0.065,0.20),false)
		for dx: float in [-0.044,0.044]:
			Art.cylinder(self,Vector3(pedal_x+dx,0.103,-0.315),0.005,0.006,bolts,-1,6)

	var mount := Vector3(-0.363,0.428,-0.040)
	molded(self,mount,Vector3(0.065,0.017,0.074),0.005,steel)
	blade_lever = pivot(self,"BladeLever",mount)
	Art.cylinder(blade_lever,Vector3(0,0.054,0),0.009,0.108,steel)
	molded(blade_lever,Vector3(0,0.115,0),Vector3(0.043,0.058,0.036),0.010,orange)
	add_pick(blade_lever,"blade",Vector3(0,0.115,0),Vector3(0.072,0.093,0.066))


func build_display() -> void:
	var meter := pivot(self,"InstrumentDisplay",Vector3(0.265,0.416,-0.392))
	meter.rotation = Vector3(deg_to_rad(-26),deg_to_rad(-10),0)
	molded(meter,Vector3.ZERO,Vector3(0.185,0.121,0.043),0.010,rubber)
	var face := Art.material(Color("#102528"),0.40)
	molded(meter,Vector3(0,0.010,0.024),Vector3(0.158,0.077,0.006),0.003,face)
	for i in 4:
		molded(meter,Vector3(-0.052+i*0.034,-0.041,0.023),Vector3(0.022,0.010,0.006),0.002,steel)
	warning = Art.box(meter,Vector3(0.071,0.040,0.030),Vector3(0.009,0.008,0.004),orange)
	warning.hide()
	display = Label3D.new()
	display.text = "F 42.0 L\nB   0 L"
	display.position = Vector3(-0.068,0.010,0.029)
	display.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	display.font_size = 19
	display.pixel_size = 0.00063
	display.modulate = Color("#acf4d4")
	display.outline_size = 0
	meter.add_child(display)
	for color: Color in [Color("#304948"),Color("#68c5a6"),Color("#e0ab61")]:
		var ink := Art.material(color)
		ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		meter_colors.append(ink)
	for row in 2:
		for segment in 5:
			meter_bars.append(Art.box(meter,Vector3(0.016+segment*0.011,0.019-row*0.020,0.029),
				Vector3(0.008,0.009,0.001),meter_colors[0]))


func set_operator_controls(left: Vector2, right: Vector2, tracks: Vector2) -> void:
	requested_left = left.limit_length() if left.is_finite() else Vector2.ZERO
	requested_right = right.limit_length() if right.is_finite() else Vector2.ZERO
	requested_tracks = tracks.clamp(-Vector2.ONE,Vector2.ONE) if tracks.is_finite() else Vector2.ZERO
	operator_override = true


func release_operator_controls() -> void:
	operator_override = false
	requested_left = Vector2.ZERO
	requested_right = Vector2.ZERO
	requested_tracks = Vector2.ZERO


func control_axis(_negative: String, positive: String) -> float:
	match positive:
		"forward": return (requested_tracks.x+requested_tracks.y)*0.5
		"left": return (requested_tracks.y-requested_tracks.x)*0.5
		"slew_left": return -requested_left.x
		"stick_out": return requested_left.y
		"boom_up": return -requested_right.y
		"curl_out": return requested_right.x
	return 0.0


func step_art(delta: float) -> void:
	var blend := 1.0-exp(-24.0*delta)
	for i in 2:
		var input := commanded_left if i==0 else commanded_right
		var tilt := Vector3(-input.y,0,-input.x)*deg_to_rad(19)
		sticks[i].rotation = sticks[i].rotation.lerp(tilt,blend)
		var track := commanded_tracks[i]
		pedals[i].rotation.x = lerpf(pedals[i].rotation.x,-track*deg_to_rad(17),blend)
	blade_lever.rotation.x = lerpf(blade_lever.rotation.x,deg_to_rad(-23 if commanded_blade else 11),blend)


func update_meter(fuel: float, fuel_capacity: float, cargo: float, cargo_capacity: float, fault: bool) -> void:
	var next := "F %4.1f L\nB %3d L" % [fuel,roundi(cargo*1000)]
	if next!=display.text:
		display.text = next
	var levels := Vector2(fuel/fuel_capacity,cargo/cargo_capacity)
	for row in 2:
		for segment in 5:
			var mat := meter_colors[row+1] if levels[row]*5.0>segment else meter_colors[0]
			var bar := meter_bars[row*5+segment]
			if bar.material_override!=mat:
				bar.material_override = mat
	warning.visible = fault or fuel<=10.5


func add_pick(parent: Node3D, id: String, pos: Vector3, volume: Vector3, primary := true) -> void:
	var area := Area3D.new()
	area.name = id+"Target" if primary else id+"TreadTarget"
	area.position = pos
	area.collision_layer = PICK_LAYER
	area.collision_mask = 0
	area.monitoring = false
	area.set_meta("control_id",id)
	parent.add_child(area)
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = volume
	collider.shape = box
	area.add_child(collider)
	if primary:
		grip_targets[id] = pivot(area,"GripAnchor",Vector3.ZERO)


func pivot(parent: Node3D, title: String, at: Vector3) -> Marker3D:
	var node := Marker3D.new()
	node.name = title
	node.position = at
	parent.add_child(node)
	return node


func pane(parent: Node3D, corners: Array, material: Material) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	Art.quad(surface,PackedVector3Array(corners))
	surface.generate_normals()
	var glass := Art.mesh(parent,surface.commit(),material)
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func molded(parent: Node3D, center: Vector3, size: Vector3, bevel: float, material: Material) -> MeshInstance3D:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_smooth_group(-1)
	var half := size*0.5
	bevel = minf(bevel,0.39*minf(size.x,minf(size.y,size.z)))
	var rounds: Array[PackedVector3Array] = []
	for i in 4:
		var inset := bevel*0.62 if i==0 or i==3 else 0.0
		var x := half.x-inset
		var z := half.z-inset
		var t := bevel*0.72
		var y: float = [-half.y,-half.y+bevel*0.7,half.y-bevel*0.7,half.y][i]
		rounds.append(PackedVector3Array([Vector3(-x+t,y,-z),Vector3(x-t,y,-z),
			Vector3(x,y,-z+t),Vector3(x,y,z-t),Vector3(x-t,y,z),Vector3(-x+t,y,z),
			Vector3(-x,y,z-t),Vector3(-x,y,-z+t)]))
	for i in 3:
		for j in 8:
			var k := (j+1)%8
			Art.quad(surface,PackedVector3Array([rounds[i][j],rounds[i][k],rounds[i+1][k],rounds[i+1][j]]))
	for i in range(1,7):
		for at: Vector3 in [rounds[3][0],rounds[3][i],rounds[3][i+1],rounds[0][0],rounds[0][i+1],rounds[0][i]]:
			surface.add_vertex(at)
	surface.generate_normals()
	return Art.mesh(parent,surface.commit(),material,center)
