extends Control

const Yard = preload("res://excavator/scripts/yard.gd")
const SoilCatalog = preload("res://excavator/scripts/soil_catalog.gd")
const TestCourse = preload("res://excavator/scripts/test_course.gd")
const DIG := Color("#c9781a")
const DROP := Color("#17806d")
const VEHICLE := Color("#1b2b19")
const LAND := Color("#b3c7a1")
const ROAD := Color("#eeecdc")
const YARD := Color("#ced8aa")
const FENCE := Color("#66775a")
const GRID := Color("#9fb48e")
const EDGE := Color("#6c8160")
const ZOOMS := [1.0,1.7,2.6,3.8]

const BOUNDS := Rect2(-29.0,-19.0,48.0,39.0)

var location := Vector2.INF
var heading := INF
var map_font: Font
var zoom := 1.0


func update_pose(world_position: Vector3, yaw: float) -> void:
	var next := Vector2(world_position.x,world_position.z)
	if next.distance_squared_to(location)<0.0004 and is_equal_approx(heading,yaw):
		return
	location = next
	heading = yaw
	queue_redraw()


func point(at: Vector2) -> Vector2:
	var scale_px := minf(size.x/BOUNDS.size.x,size.y/BOUNDS.size.y)
	return (size-BOUNDS.size*scale_px)*0.5+(at-BOUNDS.position)*scale_px


func footprint(world: Rect2) -> Rect2:
	var clipped := BOUNDS.intersection(world)
	return Rect2(point(clipped.position),point(clipped.end)-point(clipped.position))


func zone(world: Vector3, dimensions: Vector2, color: Color) -> void:
	var rect := footprint(Rect2(Vector2(world.x,world.z)-dimensions*0.5,dimensions))
	draw_rect(rect,Color(color,0.33))
	draw_rect(rect,color,false,1.5)


func set_zoom(value: float) -> void:
	if not is_equal_approx(zoom,value):
		zoom = value
		queue_redraw()


func training_mode() -> bool:
	return location.y>=21.0 and location.y<=171.0


## 확대하면 내 장비가 화면 한가운데 오도록 시점을 옮긴다.
func apply_view() -> void:
	if zoom<=1.001 or is_inf(location.x):
		draw_set_transform(Vector2.ZERO,0.0,Vector2.ONE)
		return
	var pivot: Vector2
	if training_mode():
		pivot = training_point(Vector3(location.x,0,location.y)).clamp(Vector2(10,9),size-Vector2(10,9))
	else:
		var inset := BOUNDS.grow(-2.0)
		pivot = point(location.clamp(inset.position,inset.end))
	draw_set_transform(size*0.5-pivot*zoom,0.0,Vector2.ONE*zoom)


func _draw() -> void:
	apply_view()
	if location.y>=21.0 and location.y<=171.0:
		draw_training()
		return
	var map := footprint(BOUNDS)
	draw_rect(map,LAND)
	for x in range(-25,20,5):
		draw_line(point(Vector2(x,BOUNDS.position.y)),point(Vector2(x,BOUNDS.end.y)),GRID,1.0)
	for z in range(-15,20,5):
		draw_line(point(Vector2(BOUNDS.position.x,z)),point(Vector2(BOUNDS.end.x,z)),GRID,1.0)
	draw_rect(footprint(Yard.MAIN_ROAD),ROAD)
	draw_rect(footprint(Yard.SIDE_ROAD),ROAD)
	draw_rect(footprint(Yard.SITE_ACCESS),YARD)
	var yard := footprint(Yard.YARD_BOUNDS)
	draw_rect(yard,YARD)
	for key: String in SoilCatalog.PLOTS:
		var tint: Color = SoilCatalog.PROFILES[key].tint
		draw_rect(footprint(SoilCatalog.PLOTS[key][0]),Color(tint,0.47))
	for z in range(-18,20,3):
		draw_line(point(Vector2(-14.65,z)),point(Vector2(-14.65,z+1.25)),Color("#8f8157"),1.0)
	var nw := yard.position
	var se := yard.end
	var ne := Vector2(se.x,nw.y)
	var sw := Vector2(nw.x,se.y)
	draw_polyline(PackedVector2Array([nw,ne,se,sw]),FENCE,1.5,true)
	draw_line(nw,point(Vector2(Yard.YARD_BOUNDS.position.x,Yard.GATE_SPAN.x)),FENCE,1.5,true)
	draw_line(sw,point(Vector2(Yard.YARD_BOUNDS.position.x,Yard.GATE_SPAN.y)),FENCE,1.5,true)
	var shed := Vector2(Yard.SHED_CENTER.x,Yard.SHED_CENTER.z)
	var shed_size := Vector2(Yard.SHED_SIZE.x,Yard.SHED_SIZE.z)
	draw_rect(footprint(Rect2(shed-shed_size*0.5,shed_size)),Color("#adb29c"))
	zone(Yard.DIG_CENTER,Yard.DIG_SIZE,DIG)
	zone(Yard.DROP_CENTER,Yard.DROP_SIZE,DROP)
	draw_rect(map,EDGE,false,1.0)
	if not is_inf(location.x):
		var inset := BOUNDS.grow(-2.0)
		var at := point(location.clamp(inset.position,inset.end))
		var inside := BOUNDS.has_point(location)
		draw_vehicle(at,VEHICLE if inside else Color("#7d8b72"),1.0)
		if not inside and map_font:
			draw_string(map_font,map.position+Vector2(8,18),"지도 범위 밖",HORIZONTAL_ALIGNMENT_LEFT,-1,13,VEHICLE)
	if map_font:
		var north := Vector2(map.end.x-15,map.position.y+17)
		draw_string(map_font,north-Vector2(5,0),"N",HORIZONTAL_ALIGNMENT_LEFT,-1,15,VEHICLE)
		draw_line(north+Vector2(0,5),north+Vector2(0,17),VEHICLE,1.0)
		var scale_start := point(BOUNDS.end-Vector2(7,1.6))
		var scale_end := point(BOUNDS.end-Vector2(2,1.6))
		for end: Vector2 in [scale_start,scale_end]:
			draw_line(end-Vector2(0,2),end+Vector2(0,2),VEHICLE,1.0)
		draw_line(scale_start,scale_end,VEHICLE,1.5)
		draw_string(map_font,scale_start-Vector2(0,4),"5 m",HORIZONTAL_ALIGNMENT_LEFT,-1,12,VEHICLE)


func draw_training() -> void:
	var map := Rect2(Vector2.ZERO,size)
	draw_rect(map,LAND)
	draw_rect(map,EDGE,false,1.0)
	var route := PackedVector2Array([training_point(Vector3(-14.65,0,21))])
	for node: Vector3 in TestCourse.PROFILE:
		route.append(training_point(node))
	draw_polyline(route,Color("#f6f4e8"),8.0,true)
	draw_polyline(route,Color("#b5aa84"),1.25,true)
	for i in TestCourse.STARTS.size():
		var at := training_point(TestCourse.STARTS[i])
		var color: Color = [DIG,Color("#4f7a2a"),DROP][i]
		draw_circle(at,3.8,color,true,-1,true)
		if map_font:
			var label_at := Vector2(size.x*0.42,clampf(at.y+7,16.0,size.y-13.0))
			draw_string(map_font,label_at,"F%d  %s" % [4+i,TestCourse.LABELS[i]],HORIZONTAL_ALIGNMENT_LEFT,-1,14,color)
	var marker := training_point(Vector3(location.x,0,location.y))
	draw_vehicle(marker.clamp(Vector2(10,9),size-Vector2(10,9)),VEHICLE,0.69)


func training_point(at: Vector3) -> Vector2:
	return Vector2(size.x*0.30,8)+Vector2(at.x+14.65,at.z-21)*(size.y-16)/147.0


func draw_vehicle(at: Vector2, tint: Color, scale_px: float) -> void:
	var marker := PackedVector2Array()
	for p: Vector2 in [Vector2(0,-12),Vector2(6,6),Vector2(0,3),Vector2(-6,6)]:
		marker.append(at+p.rotated(-heading)*scale_px)
	draw_circle(at,8.5*scale_px,Color("#f6f4e8"),true,-1.0,true)
	draw_arc(at,8.5*scale_px,0,TAU,20,VEHICLE,1.2,true)
	draw_colored_polygon(marker,tint)
