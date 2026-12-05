extends Control

const ShiftTelemetry = preload("res://excavator/scripts/shift_telemetry.gd")
const INK := Color("#17231e")
const JOINT := Color("#f2e7cf")
const DECK := Color("#af9b70")
const SCALE := 20.0

var swivel := INF
var joints := Vector3.ZERO
var blade_down := false
var health: Dictionary = {}
var diagram_font: Font


func update_pose(slew: float, angles: Vector3, blade: bool, condition: Dictionary) -> void:
	if is_equal_approx(swivel,slew) and joints.is_equal_approx(angles) and blade_down==blade and health==condition:
		return
	swivel = slew
	joints = angles
	blade_down = blade
	health = condition.duplicate()
	queue_redraw()


func part_color(part: String) -> Color:
	return ShiftTelemetry.part_color(health.get(part,100))


func plate(outline: PackedVector2Array, tint: Color) -> void:
	draw_colored_polygon(outline,tint)
	outline.append(outline[0])
	draw_polyline(outline,INK,1.5,true)


func link(a: Vector2, b: Vector2, tint: Color, width: float) -> void:
	draw_line(a,b,INK,width+3.0,true)
	draw_line(a,b,tint,width,true)
	draw_circle(a,3.3,INK,true,-1.0,true)
	draw_circle(a,1.85,JOINT,true,-1.0,true)


func _draw() -> void:
	var scale_factor := minf(1.0,(size.y-4.0)/172.0)
	draw_set_transform(size*0.5,0.0,Vector2.ONE*scale_factor)
	var center := Vector2.ZERO
	var chassis_dir := Vector2.UP
	draw_arc(center,69.0,0,TAU,68,Color("#46574c"),1.0,true)
	draw_arc(center,48.0,0,TAU,48,Color("#394a40"),1.0,true)
	for i in 12:
		var tick := chassis_dir.rotated(TAU*i/12.0)
		draw_line(center+tick*69.0,center+tick*(74.0 if i%3==0 else 72.0),Color("#66766a"),1.0,true)
	draw_dashed_line(center+Vector2(0,-79),center+Vector2(0,78),Color("#718474"),1.0,5.0,true,true)
	draw_colored_polygon(PackedVector2Array([center+Vector2(0,-83),center+Vector2(-4,-76),center+Vector2(4,-76)]),JOINT)
	var slew := 0.0 if is_inf(swivel) else -swivel
	var upper_dir := chassis_dir.rotated(slew)
	var upper_right := Vector2.RIGHT.rotated(slew)
	if absf(slew)>0.015:
		draw_arc(center,69.0,minf(-PI*0.5,-PI*0.5+slew),maxf(-PI*0.5,-PI*0.5+slew),48,Color("#efc17c"),2.5,true)
	draw_circle(center+upper_dir*69.0,3.2,Color("#efc17c"),true,-1.0,true)
	draw_rect(Rect2(center-Vector2(18,20),Vector2(36,40)),Color("#788277"))
	for side in [-1,1]:
		var part := "track_left" if side<0 else "track_right"
		var x: float = center.x+side*22.0
		var tint := part_color(part)
		draw_line(Vector2(x,center.y-22),Vector2(x,center.y+22),INK,12.0,true)
		draw_line(Vector2(x,center.y-21),Vector2(x,center.y+21),tint,9.0,true)
		for y in range(-18,19,6):
			draw_line(Vector2(x-4,center.y+y),Vector2(x+4,center.y+y),tint.darkened(0.48),1.2)
		if diagram_font:
			var label_x: float = center.x+side*39.0-5.5
			draw_string(diagram_font,Vector2(label_x,center.y+22),"좌" if side<0 else "우",HORIZONTAL_ALIGNMENT_LEFT,-1,13,tint)
	var blade := Rect2(center+Vector2(-24,-32),Vector2(48,5))
	draw_rect(blade,Color("#e2bc75") if blade_down else Color("#697a70"))
	draw_rect(blade,INK,false,1.0)
	var body := PackedVector2Array()
	for p: Vector2 in [Vector2(-16,-13),Vector2(13,-13),Vector2(17,12),Vector2(11,19),Vector2(-12,19),Vector2(-17,13)]:
		body.append(center+p.rotated(slew))
	plate(body,DECK)
	var glass := PackedVector2Array()
	for p: Vector2 in [Vector2(-14,-11),Vector2(-4,-11),Vector2(-4,5),Vector2(-14,7)]:
		glass.append(center+p.rotated(slew))
	plate(glass,Color("#90aaa4"))
	var mount := center+upper_dir*0.675*SCALE
	var elbow := mount+upper_dir*cos(deg_to_rad(joints.x))*2.20*SCALE
	var hinge := elbow+upper_dir*cos(deg_to_rad(joints.x+joints.y))*1.50*SCALE
	link(mount,elbow,part_color("boom"),9.0)
	link(elbow,hinge,part_color("stick"),7.0)
	var curl := deg_to_rad(joints.x+joints.y+joints.z)
	var mouth := upper_dir*(7.0+5.0*sin(curl))
	plate(PackedVector2Array([hinge-upper_right*8,hinge+upper_right*8,
		hinge+upper_right*9+mouth,hinge-upper_right*9+mouth]),part_color("bucket"))
	for offset in [-6,0,6]:
		var tooth: Vector2 = hinge+upper_right*offset+mouth
		draw_line(tooth,tooth+upper_dir*3.2,part_color("bucket"),2.0,true)
	draw_circle(center,3.6,INK,true,-1.0,true)
	draw_circle(center,1.8,JOINT,true,-1.0,true)
	draw_set_transform(Vector2.ZERO)
	if diagram_font:
		draw_string(diagram_font,Vector2(3,15),"전방 ↑",HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color("#ded8bd"))
