extends CharacterBody3D

signal obstacle_impact(part: String, strength: float)
signal surface_hit(body: CollisionObject3D, point: Vector3, normal: Vector3, strength: float)

const Art = preload("res://excavator/scripts/art.gd")
const Machine = preload("res://excavator/assets/mx22-modules.glb")
const CabInterior = preload("res://excavator/scripts/cab_interior.gd")
const BucketAttachment = preload("res://excavator/scripts/bucket_attachment.gd")
const TrackSystem = preload("res://excavator/scripts/track_system.gd")
const SPAWN := Vector3(0, 0.035, 5.20)
const TRACK_HALF := 0.715
const TRACK_WIDTH := 0.350
const TRACK_RADIUS := 0.244
const TRACK_STRAIGHT := 1.852
const TRACK_CLIMB_PITCH := 0.62 # Crawler gradeability and tip-over margin.
const TRACK_SAMPLE_RISE := 0.45 # Track rays start this high so a ledge top is found.
const TRACK_LOOP := TRACK_STRAIGHT * 2.0 + TAU * TRACK_RADIUS
const GRAVITY := 9.81
const MIN_SOIL_FLOW_SPEED := 0.025
const BUCKET_CURL_MIN := 24.0 # CAD bucket cylinder sweep starts here.
const GROUND_CLEARANCE := -0.035
const TOOTH_CONTACT_MARGIN := 0.045
const R := Vector2(1.210,0.130)
const T := Vector2(1.325,0.385)
const U := Vector2(1.43445,0.25339)
const LUG := Vector2(0.180,0.190)
const AXIS_BINDINGS := {
	"forward": KEY_W, "reverse": KEY_S, "left": KEY_A, "right": KEY_D,
	"slew_left": KEY_Q, "slew_right": KEY_E, "boom_up": KEY_R, "boom_down": KEY_F,
	"stick_out": KEY_T, "stick_in": KEY_G, "curl_in": KEY_Y, "curl_out": KEY_H,
}

var cab: Node3D
var cab_controls: CabInterior
var boom: Node3D
var stick: Node3D
var bucket: Node3D
var attachment := BucketAttachment.new(BucketAttachment.STANDARD)
var standard_bucket: MeshInstance3D
var standard_wall: Shape3D
var attachment_model: Node3D
var sieve_flow := 0.0
var rocker: Node3D
var dogbone: Node3D
var load_mesh: MeshInstance3D
var pistons: Array[Node3D] = []
var rods: Array[Node3D] = []
var tracks: Array[MultiMesh] = []
var phase := Vector2.ZERO
var travel_speed := 0.0
var fill := 0.0
var mode := ""
var pose_target := Vector3.ZERO
var angle := Vector3(25.0, -95.0, 79.0)
var slew := 0.0
var scooping := false
var soil_flow := Vector3.ZERO
var soil_rim := Vector3.ZERO
var soil_rim_velocity := Vector3.ZERO
var soil_releasing := false
var previous_bucket_pose := Transform3D.IDENTITY
var bucket_velocity := Vector3.ZERO
var bucket_acceleration := Vector3.ZERO
var previous_tooth := Vector3.ZERO
var tooth := Vector3.ZERO
var bucket_body: AnimatableBody3D
var chassis: Node3D
var envelope: CollisionShape3D
var blade: Node3D
var blade_body: AnimatableBody3D
var blade_arms: Array[MeshInstance3D] = []
var blade_lowering := 0.0
var ground_height: Callable
var track_support_height: Callable
var track_surface_layer := 0
var track_colliders: Array[CollisionShape3D] = []
var excavation_floor: Callable
var ground_traction: Callable
var track_turn_distance := 0.0
var wall_contact: Dictionary = {}
var drive_velocity := Vector3.ZERO
var climb_blocked := false
var blade_down := false
var grade_mode := false
var grade_height := INF
var brace_mode := false
var brace_planted := false
var brace_point := Vector3.ZERO
var arm_blocked := false
var arm_contacts: Array[AnimatableBody3D] = []
var arm_query := PhysicsShapeQueryParameters3D.new()
var wall_shapes: Array[Shape3D] = []
var wall_shape_offsets: Array[Transform3D] = []
var chassis_contact: AnimatableBody3D
var track_system := TrackSystem.new()
var track_lines: Array[PackedFloat32Array] = []
var track_lines_origin := 0.0
var track_droop := PackedFloat32Array()
var road_wheels: Array[Node3D] = []
var fall_speed := 0.0
var track_pose := {}
var track_sample_key := Vector4.INF
var track_sample_cache: Array[PackedFloat32Array] = []
var track_solve_key := Vector4.INF
var track_ray := PhysicsRayQueryParameters3D.new()


static func register_keys(bindings: Dictionary) -> void:
	for action: String in bindings:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		var event := InputEventKey.new()
		event.physical_keycode = bindings[action]
		InputMap.action_add_event(action, event)


func _ready() -> void:
	collision_layer = 0
	collision_mask = 1 | Art.HEAVY_PROPS
	var collision := CollisionShape3D.new()
	collision.name = "TrackEnvelope"
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.78,0.92,2.37)
	collision.shape = shape
	collision.position.y = 0.46
	add_child(collision)
	envelope = collision
	# The character reads solid obstacles. Loose props hit this separate infinite-mass body.
	chassis_contact = AnimatableBody3D.new()
	chassis_contact.name = "ChassisPropContact"
	chassis_contact.top_level = true
	chassis_contact.collision_layer = 4
	chassis_contact.collision_mask = Art.LIGHT_PROPS | Art.HEAVY_PROPS
	chassis_contact.sync_to_physics = false
	add_child(chassis_contact)
	var prop_envelope := CollisionShape3D.new()
	prop_envelope.shape = shape
	chassis_contact.add_child(prop_envelope)
	chassis = joint(self,"TrackSupport",Vector3.ZERO)
	var library := Machine.instantiate()
	var materials := {}
	for part: MeshInstance3D in library.find_children("*", "MeshInstance3D"):
		for surface in part.mesh.get_surface_count():
			var source := part.get_active_material(surface) as StandardMaterial3D
			if not materials.has(source):
				materials[source] = Art.cel_from_material(source)
			part.set_surface_override_material(surface, materials[source])
	add_part(library, "lower", chassis)
	build_running_gear(library.get_node("track_l") as MeshInstance3D)
	var shoe := library.get_node("shoe") as MeshInstance3D
	var shoe_mesh := shoe.mesh.duplicate() as Mesh
	for surface in shoe_mesh.get_surface_count():
		shoe_mesh.surface_set_material(surface, shoe.get_active_material(surface))
	for s in range(2):
		var poses: Array[Transform3D] = []
		poses.resize(52)
		for i in range(52):
			poses[i] = Transform3D.IDENTITY
		tracks.append(Art.instances(chassis,shoe_mesh,null,poses).multimesh)
	build_blade()
	cab = joint(chassis,"Slew",Vector3.ZERO)
	add_part(library,"upper",cab)
	cab_controls = CabInterior.new(true)
	cab_controls.name = "OperatorCab"
	cab_controls.position = CabInterior.MOUNT
	cab.add_child(cab_controls)
	boom = joint(cab,"BoomPivot",Vector3(0,1.070,-0.675))
	add_wall_shape(add_part(library,"boom",boom) as MeshInstance3D)
	stick = joint(boom,"StickPivot",Vector3(0,0,-2.20))
	add_wall_shape(add_part(library,"stick",stick) as MeshInstance3D)
	bucket = joint(stick,"BucketPivot",Vector3(0,0,-1.50))
	standard_bucket = add_part(library,"bucket",bucket) as MeshInstance3D
	add_wall_shape(standard_bucket)
	standard_wall = wall_shapes[2]
	bucket_body = AnimatableBody3D.new()
	bucket_body.name = "BucketContact"
	bucket_body.top_level = true
	bucket_body.collision_layer = 4
	bucket_body.collision_mask = Art.LIGHT_PROPS | Art.HEAVY_PROPS
	bucket_body.sync_to_physics = false
	add_child(bucket_body)
	add_standard_contacts()
	for size: Vector3 in [Vector3(0.23,0.23,1.88),Vector3(0.19,0.16,1.32)]:
		var contact := AnimatableBody3D.new()
		contact.top_level = true
		contact.sync_to_physics = false
		contact.collision_layer = 4
		contact.collision_mask = Art.LIGHT_PROPS | Art.HEAVY_PROPS
		var collider := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		collider.shape = box
		contact.add_child(collider)
		add_child(contact)
		arm_contacts.append(contact)
	arm_query.collision_mask = 1
	arm_query.exclude = [get_rid()]
	rocker = add_part(library,"rocker",stick)
	dogbone = add_part(library,"dogbone",stick)
	for i in range(1,4):
		pistons.append(add_part(library,"c%d_barrel" % i,cab))
		rods.append(add_part(library,"c%d_rod" % i,cab))
	library.free()
	load_mesh = Art.mesh(bucket, Art.sphere(0.28,10,4),
		Art.material(Color("#a67a50")),Vector3(0,-0.39,-0.17))
	load_mesh.visible = false
	reset_vehicle()


func enable_road_tracks(surface_layer: int, support_height: Callable) -> void:
	track_surface_layer = surface_layer
	track_support_height = support_height
	# Track ends follow the drive wheel and idler. Keep the belly clear of low crests.
	var belly := BoxShape3D.new()
	belly.size = Vector3(1.40,0.62,1.85)
	envelope.shape = belly
	var tread := ConvexPolygonShape3D.new()
	var points := PackedVector3Array()
	var end := TRACK_STRAIGHT*0.5
	for x in [-TRACK_WIDTH*0.5,TRACK_WIDTH*0.5]:
		for direction in [-1.0,1.0]:
			for degree in [0.0,30.0,60.0,90.0,120.0,150.0,180.0]:
				var arc := deg_to_rad(degree)
				points.append(Vector3(x,TRACK_RADIUS*(1.0-cos(arc)),direction*(end+TRACK_RADIUS*sin(arc))))
	tread.points = points
	for i in 2:
		var collider := CollisionShape3D.new()
		collider.name = "LeftTrack" if i==0 else "RightTrack"
		collider.shape = tread
		add_child(collider)
		track_colliders.append(collider)
	sync_track_colliders()


func sync_track_colliders() -> void:
	for i in track_colliders.size():
		var side := -TRACK_HALF if i==0 else TRACK_HALF
		track_colliders[i].transform = Transform3D(chassis.basis,chassis.basis*Vector3(side,0,0))


func add_standard_contacts() -> void:
	add_bucket_contact(Vector3(0,-0.49,-0.09),Vector3(0.63,0.10,0.56))
	add_bucket_contact(Vector3(0,-0.25,-0.43),Vector3(0.63,0.37,0.11))


func equip_bucket(id: String, restoring := false) -> String:
	if id==attachment.id:
		return ""
	if not BucketAttachment.SPECS.has(id):
		return "등록되지 않은 버킷입니다."
	if not restoring and fill>0.000001:
		return "버킷을 비운 뒤 교체하세요."
	if not restoring and (brace_planted or drive_velocity.length()>0.12):
		return "차체를 멈추고 버킷을 들어 올리세요."
	var model: Node3D
	var next := BucketAttachment.new(id)
	var hull := standard_wall
	var offset := standard_bucket.transform
	if id!=BucketAttachment.STANDARD:
		model = next.make_model(true)
		hull = next.wall
		offset = Transform3D.IDENTITY
	if not restoring:
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = hull
		query.transform = bucket.global_transform*offset
		query.collision_mask = 1
		var blocked := not get_world_3d().direct_space_state.intersect_shape(query,1).is_empty()
		if blocked or bucket_ground_gap(bucket.global_transform,next)<-0.07:
			if model!=null:
				model.free()
			return "버킷 주변의 여유 공간을 확보하세요."
	for collider in bucket_body.get_children():
		bucket_body.remove_child(collider)
		collider.queue_free()
	if attachment_model!=null:
		attachment_model.hide()
		attachment_model.queue_free()
	attachment_model = model
	attachment = next
	standard_bucket.visible = model==null
	wall_shapes[2] = hull
	wall_shape_offsets[2] = offset
	if model==null:
		add_standard_contacts()
	else:
		bucket.add_child(model)
		for shape in next.contacts:
			var collider := CollisionShape3D.new()
			collider.shape = shape
			bucket_body.add_child(collider)
	tooth = bucket.to_global(attachment.tooth)
	previous_tooth = tooth
	reset_bucket_motion()
	refresh_load()
	return ""


func bucket_ground_gap(frame: Transform3D, spec: BucketAttachment, digging := false) -> float:
	var gap := INF
	for across in [-0.48,0.0,0.48]:
		var edge := frame*(spec.tooth+Vector3(spec.lip_width()*across,0,0))
		gap = minf(gap,bucket_point_gap(edge,digging))
	if spec.v_rise>0.0:
		for side in [-1.0,1.0]:
			var wing := frame*Vector3(spec.size.x*0.48*side,-0.22*spec.size.y,0.09*spec.size.z)
			gap = minf(gap,bucket_point_gap(wing,digging))
	return gap


func bucket_point_gap(point: Vector3, digging: bool) -> float:
	var surface := floor_at(point)
	if digging and excavation_floor.is_valid():
		var limit: float = excavation_floor.call(point)
		surface = minf(surface,limit-GROUND_CLEARANCE)
	return point.y-surface


func teeth_touch_soil(frame: Transform3D) -> bool:
	if not excavation_floor.is_valid():
		return false
	for across in [-0.48,0.0,0.48]:
		var edge := frame*(attachment.tooth+Vector3(attachment.lip_width()*across,0,0))
		if not is_inf(excavation_floor.call(edge)) and edge.y<=floor_at(edge)+TOOTH_CONTACT_MARGIN:
			return true
	return false


func reset_bucket_motion() -> void:
	previous_bucket_pose = bucket.global_transform
	bucket_velocity = Vector3.ZERO
	bucket_acceleration = Vector3.ZERO
	soil_flow = Vector3.ZERO
	soil_rim = attachment.rims[0]
	soil_rim_velocity = Vector3.ZERO
	sieve_flow = 0.0
	soil_releasing = false


func add_bucket_contact(at: Vector3, size: Vector3) -> void:
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collider.shape = shape
	collider.position = at
	bucket_body.add_child(collider)


func add_wall_shape(part: MeshInstance3D) -> void:
	wall_shapes.append(part.mesh.create_convex_shape(true,false))
	wall_shape_offsets.append(part.transform)


func joint(parent: Node3D, title: String, pos: Vector3) -> Node3D:
	var node := Node3D.new()
	node.name = title
	node.position = pos
	parent.add_child(node)
	return node


func add_part(library: Node, title: String, parent: Node3D) -> Node3D:
	var node := library.get_node(title) as Node3D
	node.owner = null
	library.remove_child(node)
	parent.add_child(node)
	return node


func reset_vehicle(spawn := SPAWN, heading := 0.0) -> void:
	position = spawn
	rotation = Vector3(0.0, heading, 0.0)
	velocity = Vector3.ZERO
	travel_speed = 0.0
	chassis.rotation = Vector3.ZERO
	envelope.basis = Basis.IDENTITY
	envelope.position = Vector3.UP*0.46
	sync_track_colliders()
	blade_lowering = 0.0
	blade_down = false
	grade_mode = false
	grade_height = INF
	brace_mode = false
	brace_planted = false
	arm_blocked = false
	track_turn_distance = 0.0
	drive_velocity = Vector3.ZERO
	climb_blocked = false
	fall_speed = 0.0
	track_lines = []
	track_pose = {}
	track_sample_key = Vector4.INF
	track_solve_key = Vector4.INF
	update_blade()
	phase = Vector2.ZERO
	angle = Vector3(25.0,-95.0,79.0)
	slew = 0.0
	fill = 0.0
	mode = ""
	update_treads(0.0,0.0,0.0)
	update_pose()
	reset_bucket_motion()
	previous_tooth = tooth
	scooping = false
	refresh_load()
	cab_controls.release_operator_controls()
	cab_controls.commanded_left = Vector2.ZERO
	cab_controls.commanded_right = Vector2.ZERO
	cab_controls.commanded_tracks = Vector2.ZERO
	cab_controls.commanded_blade = false


func preset(which: String) -> void:
	mode = which
	match which:
		"dig":
			pose_target = Vector3(24.0,-97.0,78.0)
		"carry":
			pose_target = Vector3(44.0,-92.0,30.0)
		"dump":
			pose_target = Vector3(42.0,-64.0,80.0)


func physics_step(delta: float, control_axis := Callable(), travel_multiplier := 1.0) -> void:
	var read_axis: Callable = control_axis if control_axis.is_valid() else Input.get_axis
	var drive: float = read_axis.call("reverse","forward")
	var locked := grade_mode or brace_mode
	var throttle := 0.0 if locked else drive
	var steer: float = 0.0 if locked else read_axis.call("right","left")
	if locked:
		travel_speed = 0.0
	var turn_rate := steer*0.88*(1.0-0.38*absf(throttle))
	var limit := lerpf(2.9,1.33,blade_lowering)
	if ground_traction.is_valid():
		var left: float = ground_traction.call(to_global(Vector3(-TRACK_HALF,0,0)))
		var right: float = ground_traction.call(to_global(Vector3(TRACK_HALF,0,0)))
		limit *= (left+right)*0.5
	travel_speed = move_toward(travel_speed,throttle*limit*travel_multiplier,3.2*travel_multiplier*delta)
	var yaw_before := rotation.y
	var next_basis := Basis(Vector3.UP,rotation.y+turn_rate*delta)
	var turned := Transform3D(next_basis,global_position)
	if not is_zero_approx(turn_rate) and not solid_blocks(turned,Vector3.ZERO) and \
		arm_obstacle(angle,slew,turned*chassis.transform).is_empty():
		rotation.y += turn_rate*delta
	var direction := -global_transform.basis.z
	var heading := Basis(Vector3.UP,rotation.y)
	var com := centre_of_mass()
	climb_blocked = false
	if track_surface_layer==0 and absf(travel_speed)>0.06 and drive_step_blocked(direction,travel_speed*delta):
		climb_blocked = true
		travel_speed = 0.0
	# Rest the rigid track outline on the ground ahead. The lowest centre of mass decides
	# the pitch, so an edge lifts the nose until the machine tips over onto the ledge.
	var lines := sample_track_lines(global_position+direction*travel_speed*delta,heading)
	var supports := arm_supports(angle,slew,global_position.y)
	var target := solve_track_pose(lines,com,supports)
	if absf(travel_speed)>0.06 and (track_system.wall_ahead(lines,target,signf(travel_speed),0.30) or \
		(absf(target.pitch)>TRACK_CLIMB_PITCH and absf(target.pitch)>absf(chassis.rotation.x)+0.002)):
		climb_blocked = true
		travel_speed = 0.0
		lines = sample_track_lines(global_position,heading)
		target = solve_track_pose(lines,com,supports)
	track_lines = lines
	track_lines_origin = global_position.y
	track_pose = target
	var smooth := 1.0-exp(-11.0*delta)
	var pitch_now := chassis.rotation.x if locked else lerpf(chassis.rotation.x,target.pitch,smooth)
	var rest := track_system.pose_at(lines,com,pitch_now,supports)
	velocity.x = direction.x*travel_speed
	velocity.z = direction.z*travel_speed
	velocity.y = 0.0 if locked else settle_speed(rest.y,delta)
	var mounted := chassis.global_transform
	var start := global_position
	var drive_part := arm_obstacle(angle,slew,mounted.translated(velocity*delta),
		angle,slew,mounted,true)
	if not drive_part.is_empty():
		# Terrain-following lift can be blocked while horizontal retreat is clear.
		var horizontal := Vector3(velocity.x,0,velocity.z)
		if not horizontal.is_zero_approx() and arm_obstacle(angle,slew,mounted.translated(horizontal*delta)).is_empty():
			velocity = horizontal
		else:
			var strength := absf(travel_speed)*0.55
			obstacle_impact.emit(drive_part,strength)
			report_wall_contact(strength)
			travel_speed = 0.0
			var vertical := Vector3.UP*velocity.y
			velocity = vertical if arm_obstacle(angle,slew,mounted.translated(vertical*delta)).is_empty() else Vector3.ZERO
	var requested_move := velocity*delta
	if track_surface_layer!=0:
		# Travel surfaces are handled by the track outline above. Anything else is solid.
		var planar_motion := Vector3(requested_move.x,0,requested_move.z)
		if not planar_motion.is_zero_approx():
			var hit := solid_hit(global_transform,planar_motion)
			if not hit.is_empty():
				var normal: Vector3 = hit.normal
				var wall := Vector3(normal.x,0,normal.z).normalized()
				var approach := -(direction*travel_speed).dot(wall)
				if approach>0.90 and hit.collider!=null:
					surface_hit.emit(hit.collider,hit.point,normal,approach*0.55)
					if hit.collider is StaticBody3D:
						var side := to_local(hit.point).x
						if side<=0.12:
							obstacle_impact.emit("track_left",approach*0.55)
						if side>=-0.12:
							obstacle_impact.emit("track_right",approach*0.55)
				var slide := planar_motion.slide(wall) if not wall.is_zero_approx() and planar_motion.dot(wall)<0.0 else Vector3.ZERO
				planar_motion = slide if not slide.is_zero_approx() and solid_hit(global_transform,slide).is_empty() else Vector3.ZERO
				climb_blocked = planar_motion.is_zero_approx()
			requested_move.x = planar_motion.x
			requested_move.z = planar_motion.z
		global_position += requested_move
	elif not requested_move.is_zero_approx():
		move_and_slide()
		# A chassis slide along a wall may differ from the requested straight travel.
		if not (global_position-start).is_equal_approx(requested_move) and \
			not arm_obstacle(angle,slew,chassis.global_transform,angle,slew,mounted).is_empty():
			global_position = start
			travel_speed = 0.0
			velocity = Vector3.ZERO
		for i in get_slide_collision_count():
			var hit := get_slide_collision(i)
			var body := hit.get_collider() as CollisionObject3D
			if body!=null and absf(hit.get_normal().y)<0.45:
				var approach := -(direction*travel_speed).dot(hit.get_normal())
				if approach>0.90:
					surface_hit.emit(body,hit.get_position(),hit.get_normal(),approach*0.55)
					if body is StaticBody3D:
						var side := to_local(hit.get_position()).x
						if side<=0.12:
							obstacle_impact.emit("track_left",approach*0.55)
						if side>=-0.12:
							obstacle_impact.emit("track_right",approach*0.55)
	drive_velocity = (global_position-start)/delta
	var distance := drive_velocity.dot(direction)
	if track_surface_layer!=0:
		climb_blocked = climb_blocked or (absf(travel_speed)>0.12 and absf(distance)<0.025)
		if absf(distance)>0.0001:
			distance = signf(distance)*Vector2(distance,drive_velocity.y).length()
	var actual_turn := angle_difference(yaw_before,rotation.y)
	track_turn_distance = TRACK_HALF*actual_turn
	if not locked:
		var tilt := Vector3(pitch_now,0,lerpf(chassis.rotation.z,rest.roll,smooth))
		var tilted := global_transform*Transform3D(Basis.from_euler(tilt),chassis.position)
		if arm_obstacle(angle,slew,tilted).is_empty():
			chassis.rotation = tilt
	update_treads(distance,actual_turn/delta,delta)
	envelope.basis = chassis.basis
	envelope.position = chassis.basis*Vector3(0,0.46,0)
	sync_track_colliders()
	blade_lowering = move_toward(blade_lowering,1.0 if blade_down else 0.0,2.2*delta)
	update_blade()
	var old_slew := slew
	var old_angle := angle
	var swing: float = 0.0 if brace_mode else read_axis.call("slew_right","slew_left")
	if not brace_mode:
		slew = wrapf(slew+swing*1.03*delta,-PI,PI)

	var lift: float = read_axis.call("boom_down","boom_up")
	var extend: float = read_axis.call("stick_in","stick_out")
	var tip: float = read_axis.call("curl_in","curl_out")
	var manual := Vector3(lift,extend,tip)
	cab_controls.commanded_left = Vector2(-swing,extend)
	cab_controls.commanded_right = Vector2(tip,-lift)
	cab_controls.commanded_tracks = Vector2(throttle-steer,throttle+steer).clamp(-Vector2.ONE,Vector2.ONE)
	if cab_controls.operator_override and not locked:
		cab_controls.commanded_tracks = cab_controls.requested_tracks
	cab_controls.commanded_blade = blade_down
	if manual.length_squared()>0.0:
		mode = ""
	if mode.is_empty():
		angle += manual*Vector3(34.0,48.0,72.0)*delta
	else:
		angle.x = move_toward(angle.x,pose_target.x,36.0*delta)
		angle.y = move_toward(angle.y,pose_target.y,53.0*delta)
		angle.z = move_toward(angle.z,pose_target.z,70.0*delta)
	if brace_mode:
		var toe := arm_tip(old_angle,old_slew)
		if not brace_planted:
			var gap := toe.y-floor_at(toe)
			if absf(gap)<0.045:
				brace_point = toe
				brace_point.y = floor_at(toe)+0.014
				brace_planted = true
			elif absf(gap)<2.0 and absf(lift)<0.05:
				angle.x -= clampf(gap*60.0,-26.0,26.0)*delta
		elif drive>0.1:
			angle.y -= 23.0*drive*delta
			if global_position.y < brace_point.y+0.44:
				angle.x -= 24.0*drive*delta
		elif drive< -0.1:
			angle.y -= 19.0*drive*delta
	angle = angle.clamp(Vector3(16,-119,BUCKET_CURL_MIN),Vector3(63,-48,80))
	var dig_input := not locked and (tip < -0.1 or extend < -0.1 or lift < -0.1)
	scooping = false
	arm_blocked = not drive_part.is_empty()
	previous_tooth = tooth
	if brace_planted:
		var requested := brace_point-arm_tip(angle,slew)
		var shift := requested.limit_length(2.15*delta)
		var rest_y: float = track_lines_origin+track_system.pose_at(track_lines,centre_of_mass(),chassis.rotation.x,[]).y
		if (requested-shift).length()<=0.115 and global_position.y+shift.y >= rest_y-0.035 and \
			arm_obstacle(angle,slew,chassis.global_transform.translated(shift),old_angle,old_slew).is_empty() and \
			not solid_blocks(global_transform,shift):
			move_and_collide(shift)
		elif arm_tip(angle,slew).distance_to(brace_point)>0.115 or \
			not arm_obstacle(angle,slew,chassis.global_transform,old_angle,old_slew).is_empty():
			angle = old_angle
			arm_blocked = true
	else:
		var old_frame := arm_frames(old_angle,old_slew)[2]
		var next_frame := arm_frames(angle,slew)[2]
		var digging := dig_input and (teeth_touch_soil(old_frame) or teeth_touch_soil(next_frame))
		var clearance := -0.13 if grade_mode else GROUND_CLEARANCE
		var old_gap := bucket_ground_gap(old_frame,attachment,digging)
		var next_gap := bucket_ground_gap(next_frame,attachment,digging)
		var wall_part := arm_obstacle(angle,slew,chassis.global_transform,old_angle,old_slew,chassis.global_transform,true)
		if not wall_part.is_empty():
			var joint_speed := deg_to_rad(angle.distance_to(old_angle))/delta
			var slew_speed := absf(angle_difference(old_slew,slew))/delta
			var strength := maxf(joint_speed,slew_speed)
			if not try_arm_lift(old_angle,old_slew,lift):
				obstacle_impact.emit(wall_part,strength)
				report_wall_contact(strength)
				angle = old_angle
				slew = old_slew
				arm_blocked = true
		elif (next_gap<minf(clearance,old_gap-0.002) and not brace_mode) or \
			link_clearance(angle,slew)<minf(0.025,link_clearance(old_angle,old_slew)-0.002):
			if not try_arm_lift(old_angle,old_slew,lift):
				angle = old_angle
				if not grade_mode:
					slew = old_slew
				arm_blocked = true
		else:
			scooping = digging and teeth_touch_soil(next_frame) and not old_frame.is_equal_approx(next_frame)
	update_pose()


func drive_step_blocked(forward: Vector3, travel: float) -> bool:
	var direction := signf(travel)
	var local_support := support_at(global_position,global_basis)
	var ahead := support_at(global_position+forward*direction*0.32,global_basis)
	return ahead.x-local_support.x>0.32*0.88 or step_too_high(direction)


## Ground heights under each track centre line, relative to the current origin height,
## from the rear of the sample window to the front (chassis -Z is forward).
func sample_track_lines(origin: Vector3, heading: Basis) -> Array[PackedFloat32Array]:
	var key := Vector4(origin.x,origin.z,global_position.y,heading.get_euler().y)
	if track_sample_key.is_equal_approx(key) and track_sample_cache.size()==2:
		return track_sample_cache
	var result: Array[PackedFloat32Array] = []
	var sample := track_support_height if track_support_height.is_valid() else ground_height
	var base_y := global_position.y
	var space := get_world_3d().direct_space_state
	track_ray.collision_mask = track_surface_layer
	for side in 2:
		var line := PackedFloat32Array()
		line.resize(TrackSystem.SAMPLE_COUNT)
		var x := -TRACK_HALF if side==0 else TRACK_HALF
		for i in TrackSystem.SAMPLE_COUNT:
			var p := origin+heading*Vector3(x,0,TrackSystem.SAMPLE_START+TrackSystem.SAMPLE_STEP*i)
			p.y = base_y+TRACK_SAMPLE_RISE
			var h := base_y
			if track_surface_layer!=0:
				# Same query as the map's track sampler, batched with one reusable ray.
				track_ray.from = p+Vector3.UP*0.38
				track_ray.to = p+Vector3.DOWN*8.0
				var hit := space.intersect_ray(track_ray)
				if hit.is_empty():
					track_ray.from += Vector3(0.031,0,0.023)
					track_ray.to += Vector3(0.031,0,0.023)
					hit = space.intersect_ray(track_ray)
				if not hit.is_empty():
					h = hit.position.y
				else:
					h = floor_at(p) if ground_height.is_valid() else base_y-1.0
			elif sample.is_valid():
				h = sample.call(p)
			line[i] = h-base_y
		result.append(line)
	track_sample_key = key
	track_sample_cache = result
	return result


## Chassis-local centre of mass: the upper structure and counterweight sit slightly
## behind the slew ring; the arm and its load pull it toward the bucket.
func solve_track_pose(lines: Array[PackedFloat32Array], com: Vector3, supports: Array) -> Dictionary:
	# A parked machine keeps its pose until the ground samples or the arm move.
	var key := Vector4(com.x,com.y,com.z,float(hash([lines,supports])))
	if lines==track_lines and track_solve_key.is_equal_approx(key) and not track_pose.is_empty():
		return track_pose
	track_solve_key = key
	return track_system.solve(lines,com,supports,chassis.rotation.x)


## The bucket teeth as a chassis support while they rest on a travel surface. Pressing
## the boom down then lifts the front of the machine, as an operator does to climb a
## ledge. Not used where the ground can be dug, so digging never jacks the machine up.
func arm_supports(joints: Vector3, swivel: float, origin_y: float) -> Array:
	if track_surface_layer==0 or excavation_floor.is_valid() or brace_mode or grade_mode:
		return []
	var local := arm_frames_at(joints,swivel,Transform3D.IDENTITY)[2]*attachment.tooth
	var world := chassis.global_transform*local
	var surface := floor_at(world)
	if world.y-surface>0.06:
		return []
	return [[local,surface-origin_y]]


## Boom-down against the ground: keep the new arm angle and raise the chassis instead,
## pivoting on the tracks, when the lifted pose is clear of walls.
func try_arm_lift(old_angle: Vector3, old_slew: float, lift: float) -> bool:
	if lift>-0.05 or track_lines.size()!=2:
		return false
	var supports := arm_supports(angle,slew,track_lines_origin)
	if supports.is_empty():
		return false
	var pose := track_system.solve(track_lines,centre_of_mass(),supports,chassis.rotation.x)
	if absf(pose.pitch)>TRACK_CLIMB_PITCH or pose.y+track_lines_origin<global_position.y-0.002:
		return false
	var tilt := Vector3(pose.pitch,0,pose.roll)
	var lifted := Transform3D(global_basis,Vector3(global_position.x,track_lines_origin+pose.y,global_position.z))
	var mount := lifted*Transform3D(Basis.from_euler(tilt),chassis.position)
	if not arm_obstacle(angle,slew,mount,old_angle,old_slew).is_empty() or solid_blocks(lifted,Vector3.ZERO):
		return false
	var tip := mount*(arm_frames_at(angle,slew,Transform3D.IDENTITY)[2]*attachment.tooth)
	if tip.y<floor_at(tip)-0.03:
		return false
	global_position = lifted.origin
	chassis.rotation = tilt
	envelope.basis = chassis.basis
	envelope.position = chassis.basis*Vector3(0,0.46,0)
	sync_track_colliders()
	fall_speed = 0.0
	track_pose = pose
	return true


func centre_of_mass() -> Vector3:
	var frames := arm_frames_at(angle,slew,Transform3D.IDENTITY)
	var reach := (frames[0].origin+frames[2].origin)*0.5
	var payload := clampf(fill/maxf(attachment.capacity,0.001),0.0,1.0)*0.06
	return Vector3(0,0.58,0.16)*(0.84-payload)+reach*0.16+frames[2].origin*payload


func settle_speed(rise: float, delta: float) -> float:
	if rise>=-0.002:
		fall_speed = 0.0
		return minf(rise*30.0,3.2)
	fall_speed = minf(fall_speed+GRAVITY*delta,6.0)
	return -minf(fall_speed,-rise/delta)


func solid_blocks(from: Transform3D, motion: Vector3) -> bool:
	if track_surface_layer==0:
		return test_move(from,motion)
	return not solid_hit(from,motion).is_empty()


## First contact with something the tracks cannot climb. Travel surfaces touched below
## the idler grip height are left to the track outline and ignored here.
func solid_hit(from: Transform3D, motion: Vector3) -> Dictionary:
	var params := PhysicsTestMotionParameters3D.new()
	params.from = from
	params.motion = motion
	params.margin = 0.001
	params.max_collisions = 4
	var excluded: Array[RID] = []
	var result := PhysicsTestMotionResult3D.new()
	var frame := (from*chassis.transform).affine_inverse()
	for attempt in 8:
		params.exclude_bodies = excluded
		if not PhysicsServer3D.body_test_motion(get_rid(),params,result):
			return {}
		for k in result.get_collision_count():
			var body := result.get_collider(k) as CollisionObject3D
			var point := result.get_collision_point(k)
			if body==null or (body.collision_layer & track_surface_layer)==0 or \
				(frame*point).y>TrackSystem.CLIMB_HEIGHT+0.04:
				return {"collider":body,"point":point,"normal":result.get_collision_normal(k)}
			excluded.append(result.get_collider_rid(k))
	return {}


func step_bucket_soil(delta: float) -> void:
	var pose := bucket.global_transform
	# Measure the actual motion after track, chassis, slew and joint constraints.
	var measured_velocity := (pose * attachment.full_center - previous_bucket_pose * attachment.full_center)/delta
	var acceleration := ((measured_velocity-bucket_velocity)/delta).limit_length(40.0)
	bucket_acceleration = bucket_acceleration.lerp(acceleration,1.0-exp(-12.0*delta))
	bucket_velocity = measured_velocity
	var effective_down := pose.basis.transposed()*(Vector3.DOWN*GRAVITY-bucket_acceleration)
	sieve_flow = smoothstep(1.2,7.5,-effective_down.y)*attachment.screen_rate
	var ratio := clampf(fill/attachment.capacity,0.0,1.0)
	var center := attachment.bottom.lerp(attachment.full_center,ratio)
	# A low fill needs a steeper slope to break loose and climb over the lip.
	var yield_acceleration := GRAVITY*lerpf(0.34,0.28,ratio)
	var excess := 0.0
	var direction := Vector3.ZERO
	for rim: Vector3 in attachment.rims:
		var route := (rim-center).normalized()
		var drive := effective_down.dot(route)-yield_acceleration
		if drive>excess:
			excess = drive
			direction = route
			soil_rim = rim
	soil_releasing = excess>0.0
	var target_flow := direction*minf(2.0,excess*0.22) if fill>0.0 else Vector3.ZERO
	soil_flow = soil_flow.lerp(target_flow,1.0-exp(-6.0*delta))
	soil_rim_velocity = (pose * soil_rim - previous_bucket_pose * soil_rim)/delta
	previous_bucket_pose = pose


func soil_discharge_rate() -> float:
	var width_factor := lerpf(0.45,1.0,sqrt(clampf(fill/attachment.capacity,0.0,1.0)))
	var exit_speed := soil_flow.dot((soil_rim-attachment.bottom).normalized())
	return maxf(0.0,exit_speed-MIN_SOIL_FLOW_SPEED)*0.22*width_factor*attachment.lip_width()/0.65


func soil_exit_velocity() -> Vector3:
	return soil_rim_velocity+bucket.global_basis*soil_flow


func toggle_work_mode(which: String) -> void:
	mode = ""
	match which:
		"blade":
			blade_down = not blade_down
		"grade":
			grade_mode = not grade_mode
			brace_mode = false
			brace_planted = false
			grade_height = INF
		"brace":
			brace_mode = not brace_mode
			grade_mode = false
			brace_planted = false


func floor_at(p: Vector3) -> float:
	return ground_height.call(p) if ground_height.is_valid() else 0.0


func arm_frames(joints: Vector3, swivel: float) -> Array[Transform3D]:
	return arm_frames_at(joints,swivel,chassis.global_transform)


func arm_frames_at(joints: Vector3, swivel: float, mount: Transform3D) -> Array[Transform3D]:
	var upper := mount*Transform3D(Basis(Vector3.UP,swivel),Vector3.ZERO)
	var first := upper*Transform3D(Basis(Vector3.RIGHT,deg_to_rad(joints.x)),boom.position)
	var second := first*Transform3D(Basis(Vector3.RIGHT,deg_to_rad(joints.y)),stick.position)
	var tool := second*Transform3D(Basis(Vector3.RIGHT,deg_to_rad(joints.z)),bucket.position)
	return [first,second,tool]


func arm_tip(joints: Vector3, swivel: float) -> Vector3:
	return arm_frames(joints,swivel)[2]*attachment.tooth


func arm_obstacle(joints: Vector3, swivel: float, mount: Transform3D,
		old_joints := Vector3.INF, old_swivel := INF,
		old_mount := Transform3D(Basis.IDENTITY,Vector3.INF), capture := false) -> String:
	if capture:
		wall_contact = {}
	var from_mount := chassis.global_transform if is_inf(old_mount.origin.x) else old_mount
	var from_joints := angle if is_inf(old_joints.x) else old_joints
	var from_swivel := slew if is_inf(old_swivel) else old_swivel
	if mount.is_equal_approx(from_mount) and joints.is_equal_approx(from_joints) and is_equal_approx(swivel,from_swivel):
		return ""
	var from_frames := arm_frames_at(from_joints,from_swivel,from_mount)
	var to_frames := arm_frames_at(joints,swivel,mount)
	var space := get_world_3d().direct_space_state
	for i in 3:
		arm_query.shape = wall_shapes[i]
		var from := from_frames[i]*wall_shape_offsets[i]
		var to := to_frames[i]*wall_shape_offsets[i]
		var rotation_delta := from.basis.get_rotation_quaternion().angle_to(to.basis.get_rotation_quaternion())
		var steps := maxi(1,ceili(rotation_delta/0.025))
		for step in range(1,steps+1):
			var next := to if step==steps else from.interpolate_with(to,1.0/(steps-step+1))
			if wall_blocks_step(space,from,next,capture):
				return ["boom","stick","bucket"][i]
			from = next
	return ""


func wall_blocks_step(space: PhysicsDirectSpaceState3D, from: Transform3D, to: Transform3D, capture: bool) -> bool:
	arm_query.transform = to
	arm_query.motion = Vector3.ZERO
	var next_contacts := space.intersect_shape(arm_query)
	var next_depth := 0.0 if next_contacts.is_empty() else overlap_depth(space)
	arm_query.transform = from
	var old_contacts := space.intersect_shape(arm_query)
	if not old_contacts.is_empty():
		# Recovery can keep or reduce an existing contact, but cannot enter a new wall.
		for hit in next_contacts:
			if not old_contacts.any(func(old: Dictionary) -> bool: return old.rid==hit.rid):
				if capture:
					capture_wall_contact(space,to)
				return true
		var deepened := next_depth>overlap_depth(space)+0.0005
		if deepened and capture:
			capture_wall_contact(space,to)
		return deepened
	if not next_contacts.is_empty():
		if capture:
			capture_wall_contact(space,to)
		return true
	arm_query.motion = to.origin-from.origin
	if arm_query.motion.is_zero_approx():
		return false
	var fractions := space.cast_motion(arm_query)
	var blocked := not fractions.is_empty() and fractions[0]<1.0
	if blocked and capture:
		var swept := from.translated(arm_query.motion*fractions[1]+arm_query.motion.normalized()*0.003)
		capture_wall_contact(space,swept)
	return blocked


func capture_wall_contact(space: PhysicsDirectSpaceState3D, pose: Transform3D) -> void:
	arm_query.transform = pose
	arm_query.motion = Vector3.ZERO
	wall_contact = space.get_rest_info(arm_query)


func report_wall_contact(strength: float) -> void:
	if wall_contact.is_empty():
		return
	var body := instance_from_id(wall_contact.collider_id) as CollisionObject3D
	if is_instance_valid(body):
		surface_hit.emit(body,wall_contact.point,wall_contact.normal,strength)


func overlap_depth(space: PhysicsDirectSpaceState3D) -> float:
	var pairs := space.collide_shape(arm_query)
	var depth := 0.0
	for i in range(0,pairs.size(),2):
		depth = maxf(depth,pairs[i].distance_to(pairs[i+1]))
	return depth


func link_clearance(joints: Vector3, swivel: float) -> float:
	var frames := arm_frames(joints,swivel)
	var gap := INF
	for i in 2:
		var length := 2.2 if i==0 else 1.5
		for t in [0.15,0.50,0.92]:
			var edge: Vector3 = frames[i]*Vector3(0,0.0,-length*t)
			gap = minf(gap,edge.y-floor_at(edge))
	return gap


func support_at(origin: Vector3, heading: Basis) -> Vector3:
	var sample := track_support_height if track_support_height.is_valid() else ground_height
	if not sample.is_valid():
		return Vector3.ZERO
	var base := 0.0
	var fore := 0.0
	var aft := 0.0
	var side_slope := 0.0
	for side in [-1.0,1.0]:
		for z in [-0.91,-0.38,0.38,0.91]:
			var p := origin+heading*Vector3(TRACK_HALF*side,0,z)
			var h: float = sample.call(p)
			base += h/8.0
			side_slope += side*h/4.0
			if z<0.0:
				fore += h/4.0
			else:
				aft += h/4.0
	var nose := clampf(atan2(fore-aft,1.29),-0.67,0.67)
	var lean := clampf(atan2(side_slope,TRACK_HALF*2.0),-0.54,0.54)
	return Vector3(base+0.012,nose,lean)


func step_too_high(direction: float) -> bool:
	if not ground_height.is_valid():
		return false
	for side in [-1.0,1.0]:
		var front := to_global(Vector3(TRACK_HALF*side,0.0,-0.89*direction))
		var ahead := front-global_basis.z*(direction*0.33)
		var rise: float = ground_height.call(ahead)-ground_height.call(front)
		if rise>0.315:
			return true
	return false


func build_blade() -> void:
	var paint := Art.cel_material(Color("#c3984f"),0.58,0.18,true)
	var steel := Art.cel_material(Color("#68635a"),0.69,0.41)
	blade = joint(chassis,"GradingBlade",Vector3.ZERO)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var profile := [Vector2(-0.22,-0.14),Vector2(-0.06,-0.07),Vector2(0.10,-0.052),
		Vector2(0.235,-0.12),Vector2(0.235,-0.045),Vector2(0.10,0.018),
		Vector2(-0.08,-0.003),Vector2(-0.22,-0.062)]
	for i in profile.size():
		var a: Vector2 = profile[i]
		var b: Vector2 = profile[(i+1)%profile.size()]
		Art.quad(surface,PackedVector3Array([Vector3(-0.955,a.x,a.y),Vector3(0.955,a.x,a.y),
			Vector3(0.955,b.x,b.y),Vector3(-0.955,b.x,b.y)]))
	# Each end is a single triangulated profile rather than overlapping face plates.
	var caps := Geometry2D.triangulate_polygon(PackedVector2Array(profile))
	for side in [-1,1]:
		for i in range(0,caps.size(),3):
			for offset in ([0,1,2] if side==1 else [0,2,1]):
				var p: Vector2 = profile[caps[i+offset]]
				surface.add_vertex(Vector3(side*0.955,p.x,p.y))
	surface.generate_normals()
	Art.mesh(blade,surface.commit(),paint)
	Art.box(blade,Vector3(0,-0.207,-0.149),Vector3(1.90,0.041,0.035),steel)
	for side in [-1,1]:
		blade_arms.append(Art.box(chassis,Vector3(0,0,0),Vector3(0.116,0.11,1.0),steel))
		Art.cylinder(chassis,Vector3(0.54*side,0.38,-0.67),0.09,0.13,paint).rotation.z = PI*0.5
	blade_body = AnimatableBody3D.new()
	blade_body.name = "BladeContact"
	blade_body.top_level = true
	blade_body.collision_layer = 4
	blade_body.collision_mask = Art.LIGHT_PROPS | Art.HEAVY_PROPS
	blade_body.sync_to_physics = false
	add_child(blade_body)
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.91,0.45,0.13)
	collider.shape = shape
	collider.position.z = -0.088
	blade_body.add_child(collider)


func update_blade() -> void:
	blade.position = Vector3(0,lerpf(0.61,0.183,blade_lowering),lerpf(-1.36,-1.49,blade_lowering))
	if blade_lowering>0.36 and ground_height.is_valid():
		var edge := blade_edge()
		var across := blade.global_basis.x
		var left: float = ground_height.call(edge-across*1.1)
		var right: float = ground_height.call(edge+across*1.1)
		var shoulders := (left+right)*0.5
		# The lift linkage can follow the lane shoulders while the tracks ride up.
		var follow := smoothstep(0.36,1.0,blade_lowering)
		blade.position.y -= minf(0.36,maxf(0.0,edge.y-(shoulders-0.023)))*follow
	for i in blade_arms.size():
		var x := -0.54 if i==0 else 0.54
		var from := Vector3(x,0.38,-0.67)
		var to := blade.position+Vector3(x,0.0,0.028)
		var axis := to-from
		var arm := blade_arms[i]
		arm.position = (from+to)*0.5
		arm.basis = Basis.looking_at(axis.normalized(),Vector3.UP).scaled_local(Vector3(1,1,axis.length()))
	blade_body.global_transform = blade.global_transform


func blade_edge() -> Vector3:
	return blade.to_global(Vector3(0,-0.227,-0.164))


func to_planar(value: Vector2) -> Vector3:
	return Vector3(0,value.y,-value.x)


func update_pose() -> void:
	chassis_contact.global_transform = envelope.global_transform
	cab.rotation.y = slew
	boom.rotation.x = deg_to_rad(angle.x)
	stick.rotation.x = deg_to_rad(angle.y)
	bucket.rotation.x = deg_to_rad(angle.z)
	var u := Vector2(1.5,0)+LUG.rotated(bucket.rotation.x)
	var axis := (u-R).normalized()
	var span := u.distance_to(R)
	var rocker_len := R.distance_to(T)
	var dog_len := T.distance_to(U)
	var along := (rocker_len*rocker_len-dog_len*dog_len+span*span)/(2.0*span)
	var rise := sqrt(maxf(0.0,rocker_len*rocker_len-along*along))
	var cross := Vector2(-axis.y,axis.x)
	var a := R+axis*along+cross*rise
	var b := R+axis*along-cross*rise
	var t := a if a.distance_squared_to(T)<b.distance_squared_to(T) else b
	rocker.position = to_planar(R)
	rocker.rotation.x = (t-R).angle()-(T-R).angle()
	dogbone.position = to_planar(t)
	dogbone.rotation.x = (u-t).angle()-(U-T).angle()
	cylinder_pose(0,Vector3(0,0.775,-0.875),cab.to_local(boom.to_global(Vector3(0,0.095,-1.050))))
	cylinder_pose(1,cab.to_local(boom.to_global(Vector3(0,0.464,-1.05))),
			cab.to_local(stick.to_global(Vector3(0,0.18,0.19))))
	cylinder_pose(2,cab.to_local(stick.to_global(Vector3(0,0.185,-0.310))),
			cab.to_local(stick.to_global(to_planar(t))))
	tooth = bucket.to_global(attachment.tooth)
	bucket_body.global_transform = bucket.global_transform
	arm_contacts[0].global_transform = Transform3D(boom.global_basis,boom.to_global(Vector3(0,0.25,-1.06)))
	arm_contacts[1].global_transform = Transform3D(stick.global_basis,stick.to_global(Vector3(0,0,-0.76)))


func cylinder_pose(n: int, base: Vector3, top: Vector3) -> void:
	var vector := top-base
	var pitch_angle := atan2(vector.y,-vector.z)
	pistons[n].position = base
	pistons[n].rotation.x = pitch_angle
	rods[n].position = top
	rods[n].rotation.x = pitch_angle


func refresh_load() -> void:
	var ratio := clampf(fill/attachment.capacity,0.0,1.0)
	load_mesh.visible = ratio>0.012
	var load_width := lerpf(attachment.lip_width(),attachment.size.x,ratio)
	var pile_height := 0.20+0.48*ratio
	var pile_length := 0.55+0.30*ratio
	var shift := soil_flow*0.045
	if attachment.v_rise>0.0:
		# The pile follows the tapered cross-section. A full-width ellipsoid
		# sticks out through the lower side plates and the bottom of the V.
		load_width = attachment.lip_width()*lerpf(0.64,1.36,ratio)
		pile_height = lerpf(0.16,0.46,ratio)
		pile_length = lerpf(0.48,0.73,ratio)
		shift = shift.limit_length(0.028)
	load_mesh.scale = Vector3(load_width/0.65,pile_height*attachment.size.y,pile_length*attachment.size.z)
	load_mesh.position = attachment.bottom.lerp(attachment.full_center,ratio)+shift


func outlet() -> Vector3:
	return bucket.to_global(soil_rim if soil_flow.length_squared()>MIN_SOIL_FLOW_SPEED**2 else attachment.rims[0])


func build_running_gear(source: MeshInstance3D) -> void:
	var dark := source.get_active_material(0)
	var paint := source.get_active_material(1)
	var steel := source.get_active_material(2)
	for side in [-1.0,1.0]:
		var x: float = TRACK_HALF*side
		Art.box(chassis,Vector3(x,0.271,0),Vector3(0.23,0.286,1.884),dark)
		for z in [-TrackSystem.END_Z,TrackSystem.END_Z]:
			var end := Vector3(x,TrackSystem.END_Y,z)
			running_wheel(chassis,end,0.238,0.266,dark)
			running_wheel(chassis,end,0.138,0.280,paint)
			running_wheel(chassis,end,0.057,0.290,steel)
		for z in TrackSystem.WHEEL_Z:
			var hub := joint(chassis,"RoadWheel",Vector3(x,TrackSystem.WHEEL_Y,z))
			running_wheel(hub,Vector3.ZERO,TrackSystem.WHEEL_RADIUS,0.266,dark)
			running_wheel(hub,Vector3.ZERO,0.050,0.280,steel)
			road_wheels.append(hub)


func running_wheel(parent: Node3D, at: Vector3, radius: float, width: float, mat: Material) -> void:
	var disc := Art.cylinder(parent,at,radius,width,mat,-1.0,22)
	disc.rotation.z = PI*0.5


func update_treads(speed: float, turn: float, delta: float) -> void:
	var offset := TRACK_HALF * turn
	phase.x = fposmod(phase.x+(speed-offset)*delta,TRACK_LOOP)
	phase.y = fposmod(phase.y+(speed+offset)*delta,TRACK_LOOP)
	if track_lines.size()==2:
		track_droop = track_system.wheel_droop(track_lines,global_position.y-track_lines_origin,
			chassis.rotation.x,chassis.rotation.z)
	else:
		track_droop = PackedFloat32Array()
		track_droop.resize(TrackSystem.WHEEL_Z.size()*2)
	var wheels := TrackSystem.WHEEL_Z.size()
	for side in range(2):
		var track_x := -TRACK_HALF if side==0 else TRACK_HALF
		var distance := phase.x if side==0 else phase.y
		var shoes := TrackSystem.belt_shoes(TrackSystem.belt_path(track_droop,side),distance,TrackSystem.SHOES)
		for i in range(TrackSystem.SHOES):
			var shoe := shoes[i]
			tracks[side].set_instance_transform(i,Transform3D(Basis(Vector3.RIGHT,shoe.z),Vector3(track_x,shoe.y,shoe.x)))
		for k in wheels:
			road_wheels[side*wheels+k].position.y = TrackSystem.WHEEL_Y-track_droop[side*wheels+k]
