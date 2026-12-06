extends Node3D

const Art = preload("res://excavator/scripts/art.gd")
const Yard = preload("res://excavator/scripts/yard.gd")
const Soil = preload("res://excavator/scripts/soil.gd")
const SoilCatalog = preload("res://excavator/scripts/soil_catalog.gd")
const Hud = preload("res://excavator/scripts/hud.gd")
const ShiftTelemetry = preload("res://excavator/scripts/shift_telemetry.gd")
const CabInterior = preload("res://excavator/scripts/cab_interior.gd")
const CabViewSettings = preload("res://excavator/scripts/cab_view_settings.gd")
const GraphicsSettings = preload("res://excavator/scripts/lobby_settings.gd")
const LodSettings = preload("res://excavator/scripts/lod_settings.gd")
const SoilDust = preload("res://excavator/scripts/soil_dust.gd")
const TestCourse = preload("res://excavator/scripts/test_course.gd")
const TrackDecals = preload("res://excavator/scripts/track_decals.gd")
const ImpactEffects = preload("res://excavator/scripts/impact_effects.gd")
const PauseMenu = preload("res://excavator/scripts/pause_menu.gd")
const SkillTree = preload("res://excavator/skill-tree/skill_tree_ui.gd")
const SiteSave = preload("res://excavator/scripts/site_save.gd")
const Excavator = preload("res://excavator/scripts/player.gd")
const SiteAudio = preload("res://excavator/scripts/site_audio.gd")
const GOAL := 0.12
const MAX_GRAINS := 84
const MIN_SOIL_CLUMP := 0.0014
const MAX_SOIL_CLUMP := 0.006
const WORK_TOGGLES := [["toggle_blade","blade"],["toggle_grade","grade"],["toggle_brace","brace"]]
const BINDINGS := {
	"pose_dig":KEY_1,"pose_carry":KEY_2,"pose_dump":KEY_3,
	"close_camera":KEY_C,"reset":KEY_BACKSPACE,"help":KEY_TAB,"debug":KEY_F3,
	"toggle_blade":KEY_B,"toggle_grade":KEY_V,"toggle_brace":KEY_X,
	"cab_view":KEY_F1,"bucket_menu":KEY_F2,
}

@onready var machine = $Excavator
@onready var camera: Camera3D = $OrbitCamera

var yard = Yard.new()
var soil = Soil.new()
var dust := SoilDust.new()
var track_decals := TrackDecals.new()
var impact_effects := ImpactEffects.new()
var site_audio: SiteAudio
var orbit_focus := CameraAttributesPractical.new()
var hud: Hud
var lobby_preview := false
var pause_menu: PauseMenu
var skill_tree: SkillTree
var preview_pose := -1
var preview_time := 0.0
var shift = ShiftTelemetry.new()
var ring: MeshInstance3D
var ring_mat: StandardMaterial3D
var spill_bin := Node3D.new()
var spills: Dictionary = {}
var dropped_volume := 0.0
var lost_volume := 0.0
var total_cut := 0.0
var time := 0.0
var cam_yaw := -0.97
var cam_pitch := 0.44
var cam_range := 21.2
var close := false
var orbiting := false
var cab_view := false
var cab_camera: Camera3D
var cab_stabilized := true
var cab_mouse_speed := 0.0021
var cab_look := Vector2.ZERO
var cab_drag := ""
var cab_drag_axis := Vector2.ZERO
var pending_hud_actions: Array[String] = []
var grain_cursor := 0
var grains: MultiMesh
var grain_pos := PackedVector3Array()
var grain_vel := PackedVector3Array()
var grain_life := PackedFloat32Array()
var grain_volume := PackedFloat64Array()
var grain_mix: Array[Dictionary] = []
var bucket_mix: Dictionary = {}
var deposited_mix: Dictionary = {}
var grain_size := PackedFloat32Array()
var airborne_volume := 0.0
var pending_discharge := 0.0
var pending_bucket := ""
var rng := RandomNumberGenerator.new()
## Node 1 auto drive: when valid, replaces the player's axis input (training/sequence_driver.gd).
var autopilot := Callable()


func _ready() -> void:
	rng.seed = 3229
	Excavator.register_keys(Excavator.AXIS_BINDINGS)
	Excavator.register_keys(BINDINGS)
	yard.name = "RiversideYard"
	add_child(yard)
	yard.make_site(not lobby_preview)
	soil.name = "DeformableYard"
	add_child(soil)
	soil.configure(Rect2(-10.30,-15.0,26.30,30.50),Yard.DIG_CENTER,Yard.DIG_SIZE,yard.materials.soil)
	track_decals.configure(soil,machine.TRACK_WIDTH)
	add_child(track_decals)
	add_child(impact_effects)
	machine.surface_hit.connect(impact_effects.hit)
	yard.surface_hit.connect(impact_effects.hit)
	machine.ground_height = surface_y
	machine.excavation_floor = soil.excavation_floor
	machine.ground_traction = soil.traction_at
	machine.obstacle_impact.connect(on_obstacle_impact)
	add_child(spill_bin)
	spill_bin.name = "SpilledSoil"
	make_markers()
	make_grains()
	add_child(dust)
	if lobby_preview:
		camera.h_offset = -2.6
		cam_yaw = -0.88
		cam_pitch = 0.34
		cam_range = 13.8
		ring.hide()
	else:
		site_audio = SiteAudio.new()
		site_audio.name = "SiteAudio"
		machine.add_child(site_audio)
		machine.surface_hit.connect(site_audio.on_surface_hit)
		yard.surface_hit.connect(site_audio.on_surface_hit)
		hud = Hud.new()
		add_child(hud)
		hud.action_requested.connect(on_hud_action)
		hud.bucket_requested.connect(queue_bucket)
		get_window().focus_exited.connect(cancel_pointer_controls)
		cab_camera = Camera3D.new()
		cab_camera.name = "CabCamera"
		load_cab_camera_options()
		cab_camera.near = 0.035
		cab_camera.far = camera.far
		machine.cab_controls.eye.add_child(cab_camera)
		update_cab_camera()
		if get_tree().has_meta("mx22_launch_debug"):
			hud.debug.visible = get_tree().get_meta("mx22_launch_debug")
			get_tree().remove_meta("mx22_launch_debug")
		pause_menu = PauseMenu.new()
		add_child(pause_menu)
		pause_menu.resumed.connect(hud.show)
		pause_menu.save_requested.connect(save_current_site)
		pause_menu.settings_saved.connect(apply_live_settings)
		skill_tree = SkillTree.new()
		skill_tree.name = "SkillTree"
		add_child(skill_tree)
		skill_tree.opening.connect(suspend_site_controls)
		skill_tree.closed.connect(hud.show)
		pause_menu.resumed.connect(skill_tree.show)
	orbit_focus.dof_blur_amount = 0.18
	orbit_focus.dof_blur_far_enabled = true
	orbit_focus.dof_blur_far_transition = 12.0
	var config := ConfigFile.new()
	config.load(CabViewSettings.PATH)
	apply_graphics(config)
	refresh_camera(0.0,true)
	if not lobby_preview and get_tree().has_meta(SiteSave.SCENE_META):
		var state: Dictionary = get_tree().get_meta(SiteSave.SCENE_META)
		get_tree().remove_meta(SiteSave.SCENE_META)
		if not SiteSave.restore(self,state):
			get_tree().set_meta(SiteSave.LOAD_ERROR_META,true)
			SceneFlow.to_lobby()


func apply_graphics(config: ConfigFile) -> void:
	LodSettings.apply_viewport(get_viewport(), LodSettings.level(config))
	yard.environment.fog_enabled = CabViewSettings.option(config,"graphics",GraphicsSettings.FOG) == 1
	var miniature := CabViewSettings.option(config,"graphics",GraphicsSettings.MINIATURE) == 1
	yard.environment.adjustment_enabled = miniature
	yard.environment.adjustment_brightness = 1.02
	yard.environment.adjustment_contrast = 1.13
	yard.environment.adjustment_saturation = 1.21
	camera.attributes = orbit_focus if miniature else null
	if cab_camera != null:
		# Keep the cab and the ground around the bucket sharp.
		var cab_focus := CameraAttributesPractical.new()
		cab_focus.dof_blur_amount = 0.11
		cab_focus.dof_blur_far_enabled = true
		cab_focus.dof_blur_far_distance = 14.0
		cab_focus.dof_blur_far_transition = 18.0
		cab_camera.attributes = cab_focus if miniature else null
	var particle_quality := CabViewSettings.option(config,"graphics",GraphicsSettings.PARTICLES)
	dust.set_quality(particle_quality)
	impact_effects.set_quality(particle_quality)


func _unhandled_input(event: InputEvent) -> void:
	if lobby_preview:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode in [KEY_F4,KEY_F5,KEY_F6]:
		get_viewport().set_input_as_handled()
		start_course(event.physical_keycode-KEY_F4)
		return
	if event.is_action_pressed("ui_cancel") and not event.is_echo():
		get_viewport().set_input_as_handled()
		suspend_site_controls()
		skill_tree.hide()
		pause_menu.open()
		return
	if event is InputEventMouse and (event.alt_pressed or hud.inspecting):
		cancel_pointer_controls()
		return
	if event is InputEventMouseButton:
		if cab_view and event.button_index==MOUSE_BUTTON_LEFT:
			if event.pressed and not orbiting:
				pick_cab_control(event.position)
			elif not event.pressed and not cab_drag.is_empty():
				cancel_cab_drag()
			return
		if event.button_index==MOUSE_BUTTON_RIGHT:
			orbiting = event.pressed
			if cab_view:
				cancel_cab_drag()
		if cab_view:
			return
		if event.pressed and event.button_index==MOUSE_BUTTON_WHEEL_UP:
			cam_range = maxf(5.8,cam_range-1.17)
		if event.pressed and event.button_index==MOUSE_BUTTON_WHEEL_DOWN:
			cam_range = minf(27.0,cam_range+1.25)
	elif event is InputEventMouseMotion:
		if cab_view and not cab_drag.is_empty():
			pull_cab_control(event.relative)
		elif orbiting:
			if cab_view:
				cab_look.x = clampf(cab_look.x-event.relative.x*cab_mouse_speed,-1.22,1.22)
				cab_look.y = clampf(cab_look.y-event.relative.y*cab_mouse_speed,-0.66,0.50)
				update_cab_camera()
			else:
				cam_yaw -= event.relative.x*0.006
				cam_pitch = clampf(cam_pitch+event.relative.y*0.004,0.18,1.14)
	elif event.is_action_pressed("bucket_menu") and not event.is_echo():
		cancel_pointer_controls()
		hud.open_bucket_menu()
	elif event.is_action_pressed("cab_view") and not event.is_echo():
		set_cab_view(not cab_view)
	elif event.is_action_pressed("close_camera"):
		toggle_camera()
	elif event.is_action_pressed("help"):
		hud.toggle_control_bar()
	elif event.is_action_pressed("debug"):
		hud.debug.visible = not hud.debug.visible


func suspend_site_controls() -> void:
	cancel_pointer_controls()
	machine.cab_controls.release_operator_controls()
	hud.bucket_menu.get_popup().hide()
	hud.hide()


func stop_orbit() -> void:
	orbiting = false


func cancel_pointer_controls() -> void:
	stop_orbit()
	cancel_cab_drag()


func set_cab_view(enabled: bool) -> void:
	cancel_pointer_controls()
	cab_view = enabled
	hud.set_cab_mode(enabled)
	if enabled:
		cab_look = Vector2.ZERO
		update_cab_camera()
		cab_camera.make_current()
	else:
		refresh_camera(0.0,true)
		camera.make_current()


func update_cab_camera() -> void:
	var pitch := deg_to_rad(-18)+cab_look.y
	if not cab_stabilized:
		cab_camera.rotation = Vector3(pitch,cab_look.x,0.0)
		return
	var chassis_back: Vector3 = machine.global_basis.z
	var yaw: float = atan2(chassis_back.x,chassis_back.z)+machine.slew+cab_look.x
	cab_camera.global_basis = Basis(Vector3.UP,yaw)*Basis(Vector3.RIGHT,pitch)


func load_cab_camera_options() -> void:
	var config := ConfigFile.new()
	config.load(CabViewSettings.PATH)
	apply_cab_options(config)


func apply_cab_options(config: ConfigFile) -> void:
	var options: Array[int] = []
	for field: Array in CabViewSettings.OPTIONS:
		options.append(CabViewSettings.option(config,CabViewSettings.SECTION,field))
	cab_stabilized = options[0]==1
	cab_camera.fov = CabViewSettings.FOV[options[1]]
	cab_mouse_speed = 0.003*CabViewSettings.SENSITIVITY[options[2]]


func pick_cab_control(point: Vector2) -> void:
	var start := cab_camera.project_ray_origin(point)
	var query := PhysicsRayQueryParameters3D.create(start,start+cab_camera.project_ray_normal(point)*1.65,CabInterior.PICK_LAYER)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return
	var key: String = hit.collider.get_meta("control_id","")
	if key=="blade":
		on_hud_action("toggle_blade")
	else:
		cab_drag = key
		cab_drag_axis = Vector2.ZERO
		pull_cab_control(Vector2.ZERO)


func pull_cab_control(relative: Vector2) -> void:
	cab_drag_axis = (cab_drag_axis+Vector2(relative.x,-relative.y)*0.013).clamp(-Vector2.ONE,Vector2.ONE)
	var left := cab_drag_axis if cab_drag=="left_stick" else Vector2.ZERO
	var right := cab_drag_axis if cab_drag=="right_stick" else Vector2.ZERO
	var tracks := Vector2(cab_drag_axis.y if cab_drag=="left_travel" else 0.0,
		cab_drag_axis.y if cab_drag=="right_travel" else 0.0)
	machine.cab_controls.set_operator_controls(left,right,tracks)


func cancel_cab_drag() -> void:
	if not cab_drag.is_empty():
		cab_drag = ""
		machine.cab_controls.release_operator_controls()


func save_current_site() -> void:
	var result := SiteSave.write(self)
	if result==OK:
		pause_menu.show_result(true,"현재 현장을 저장했습니다.")
	else:
		pause_menu.show_result(false,"저장하지 못했습니다. (%s)" % error_string(result))


func apply_live_settings(config: ConfigFile) -> void:
	apply_graphics(config)
	apply_cab_options(config)
	update_cab_camera()


func on_obstacle_impact(part: String, strength: float) -> void:
	var previous_health: int = shift.condition.get(part, 100)
	shift.impact(part, strength)
	if site_audio and previous_health > 25 and shift.condition.get(part, 100) <= 25:
		site_audio.play_failure()


func toggle_camera() -> void:
	if cab_view:
		set_cab_view(false)
	close = not close
	cam_range = 7.8 if close else 21.2


func on_hud_action(action: String) -> void:
	if action=="close_camera":
		toggle_camera()
	elif not pending_hud_actions.has(action):
		pending_hud_actions.append(action)


func queue_bucket(id: String) -> void:
	pending_bucket = id


func apply_bucket_request() -> void:
	if pending_bucket.is_empty():
		return
	var previous: String = machine.attachment.id
	var message: String = machine.equip_bucket(pending_bucket)
	pending_bucket = ""
	if machine.attachment.id!=previous:
		pending_discharge = 0.0
	hud.show_bucket(machine.attachment.id,message)


func _physics_process(delta: float) -> void:
	apply_bucket_request()
	if lobby_preview:
		preview_step(delta)
	else:
		read_play_controls()
	var previous_slew: float = machine.slew
	var previous_angle: Vector3 = machine.angle
	var previous_blade: float = machine.blade_lowering
	var control_axis := Callable()
	if lobby_preview:
		control_axis = preview_axis
	elif autopilot.is_valid():
		control_axis = autopilot
	elif machine.cab_controls.operator_override:
		control_axis = machine.cab_controls.control_axis
	machine.physics_step(delta,control_axis)
	if not lobby_preview and not autopilot.is_valid() and InputTelemetry.should_sample("excavator", delta):
		var controls = machine.cab_controls
		InputTelemetry.capture([controls.commanded_tracks.x, controls.commanded_tracks.y,
			-controls.commanded_left.x, controls.commanded_left.y, controls.commanded_right.x,
			-controls.commanded_right.y, int(controls.commanded_blade)])
	var working: bool = absf(machine.travel_speed)>0.06 or absf(machine.track_turn_distance)>0.0001 or \
		not is_equal_approx(previous_slew,machine.slew) or not previous_angle.is_equal_approx(machine.angle) or \
		not is_equal_approx(previous_blade,machine.blade_lowering)
	shift.step(delta,working)
	if site_audio:
		site_audio.tick(delta, working, machine.travel_speed, machine.track_turn_distance)
	calculate_soil(delta)
	work_ground(delta)
	soil.step(delta)
	animate_grains(delta)
	track_decals.advance(delta)
	time += delta


func read_play_controls() -> void:
	if Input.is_action_just_pressed("reset") or pending_hud_actions.has("reset"):
		reset_site()
	for pair: Array in WORK_TOGGLES:
		if Input.is_action_just_pressed(pair[0]) or pending_hud_actions.has(pair[0]):
			machine.toggle_work_mode(pair[1])
	pending_hud_actions.clear()
	for pair in [["pose_dig","dig"],["pose_carry","carry"],["pose_dump","dump"]]:
		if Input.is_action_just_pressed(pair[0]):
			machine.preset(pair[1])


func preview_step(delta: float) -> void:
	preview_time += delta
	if preview_time>=8.0:
		reset_site()
		preview_time = 0.0
		preview_pose = -1
	if preview_pose<0:
		machine.preset("dig")
		preview_pose = 0
	elif preview_pose==0 and preview_time>=1.12:
		machine.preset("carry")
		preview_pose = 1
	elif preview_pose==1 and preview_time>=3.45:
		machine.preset("dump")
		preview_pose = 2


func preview_axis(_negative: String, positive: String) -> float:
	match positive:
		"curl_out":
			return -1.0 if preview_time>=0.30 and preview_time<0.94 else 0.0
		"stick_out":
			return -1.0 if preview_time>=0.94 and preview_time<1.12 else 0.0
		"slew_left":
			return -1.0 if preview_time>=1.88 and preview_time<3.40 else 0.0
	return 0.0


func _process(delta: float) -> void:
	machine.cab_controls.step_art(delta)
	machine.cab_controls.update_meter(shift.fuel,ShiftTelemetry.FUEL_CAPACITY,machine.fill,machine.attachment.capacity,shift.condition.values().any(
		func(health: int) -> bool: return health<=25))
	if lobby_preview:
		cam_yaw = -0.88+sin(time*0.40)*0.17
		refresh_camera(delta)
		return
	if Input.is_key_pressed(KEY_ALT):
		cancel_pointer_controls()
	if cab_view:
		update_cab_camera()
	else:
		refresh_camera(delta)
	var tip: Vector3 = machine.tooth
	var hit: Vector3 = machine.outlet()
	ring.visible = machine.brace_planted or soil.area_has(tip) or machine.fill>0.003 or airborne_volume>0.0
	var point := hit if machine.fill>0.003 or airborne_volume>0.0 else tip
	if machine.brace_planted:
		point = machine.brace_point
	point.y = surface_y(point) + 0.024
	ring.global_position = point
	ring_mat.albedo_color = Color("#96d090") if machine.brace_planted or drop_area(point,0.01) else Color("#f0ca7c")
	hud.update_view(machine.fill,machine.attachment.capacity,dropped_volume,GOAL,dropped_volume>=GOAL)
	hud.update_status(shift,machine.global_position,machine.rotation.y,machine.slew,machine.angle,machine.blade_down)
	hud.update_controls(machine.blade_down,machine.grade_mode,machine.brace_mode,machine.brace_planted,close)
	var under: Vector3 = machine.global_position
	var ground_label: String = "단단한 노면"
	if soil.area_has(under):
		ground_label = SoilCatalog.PROFILES[soil.profile_id(Vector2(under.x,under.z))].label
	hud.show_surface(ground_label)


func calculate_soil(delta: float) -> void:
	machine.step_bucket_soil(delta)
	if machine.scooping:
		var grown: float = soil.cut(machine.tooth,machine.attachment.capacity-machine.fill,delta,
			machine.bucket.global_basis.x,machine.attachment.size.x,machine.attachment.v_rise,bucket_mix)
		if grown>0.0:
			machine.fill += grown
			total_cut += grown
			var contact: Vector3 = machine.tooth
			contact.y = surface_y(contact)
			if site_audio:
				site_audio.play_scoop(contact)
			dust.release(SoilDust.Source.SCOOP,contact,grown)
			if rng.randf() < 0.6:
				grain(machine.tooth,0.36)
	# Active teeth feed the bucket. Resume spilling when the stroke leaves the soil.
	var discharge: float = 0.0 if machine.scooping else machine.soil_discharge_rate()
	if discharge>0.0 and machine.fill>0.0:
		pending_discharge = minf(machine.fill,minf(MAX_SOIL_CLUMP,pending_discharge+discharge*delta))
		var amount: float = pending_discharge
		if amount>=minf(MIN_SOIL_CLUMP,machine.fill):
			var out: Vector3 = machine.outlet()
			if is_zero_approx(machine.soil_rim.x):
				var spread: float = lerpf(0.06,0.28,machine.fill/machine.attachment.capacity)*machine.attachment.lip_width()
				out += machine.bucket.global_basis.x*rng.randf_range(-spread,spread)
			var payload := SoilCatalog.sample(bucket_mix,amount)
			if grain(out,0.0,amount,machine.soil_exit_velocity(),1.0,payload):
				dust.release(SoilDust.Source.POUR,out,amount)
				SoilCatalog.subtract(bucket_mix,payload)
				machine.fill -= amount
				airborne_volume += amount
				pending_discharge = 0.0
	else:
		pending_discharge = 0.0
	sift_soil(delta)
	machine.refresh_load()


func sift_soil(delta: float) -> void:
	if machine.sieve_flow<=0.0:
		return
	var opening: float = machine.attachment.sieve_opening_mm()
	var available: float = minf(SoilCatalog.quantity(bucket_mix,opening),machine.fill)
	var amount: float = minf(available,delta*0.14*machine.sieve_flow)
	if amount<=0.0:
		return
	var gap: int = rng.randi_range(0,machine.attachment.ribs-2)
	var gap_x: float = machine.attachment.sieve_gap_x(gap)
	var under_floor: Vector3 = machine.attachment.bottom+Vector3(gap_x,-0.09,-0.03)
	var out: Vector3 = machine.bucket.to_global(under_floor)
	var passed := SoilCatalog.sample(bucket_mix,amount,opening)
	if grain(out,-0.18,amount,machine.bucket_velocity,0.43,passed):
		dust.release(SoilDust.Source.POUR,out,amount)
		SoilCatalog.subtract(bucket_mix,passed)
		machine.fill -= amount
		airborne_volume += amount


func settle_soil(at: Vector3, amount: float, mix: Dictionary) -> void:
	if site_audio:
		site_audio.play_dump(at)
	dust.release(SoilDust.Source.IMPACT,at,amount)
	if soil.area_has(at):
		soil.deposit(at,amount,mix)
		if drop_area(at):
			SoilCatalog.add_scaled(deposited_mix,mix,1.0)
			dropped_volume += amount
			if dropped_volume>=GOAL:
				shift.award_mission()
	else:
		add_spill(at,amount,mix)
		lost_volume += amount


func surface_y(p: Vector3) -> float:
	if soil.area_has(p):
		return soil.height_at(p)
	return TestCourse.ground_y(p) if not lobby_preview else 0.0


func start_course(index: int) -> void:
	var at: Vector3 = TestCourse.STARTS[index]
	at.y = surface_y(at)+0.015
	cancel_pointer_controls()
	machine.cab_controls.release_operator_controls()
	machine.position = at
	machine.rotation.y = PI
	machine.velocity = Vector3.ZERO
	machine.drive_velocity = Vector3.ZERO
	machine.travel_speed = 0.0
	machine.chassis.rotation = Vector3.ZERO
	machine.envelope.basis = Basis.IDENTITY
	machine.envelope.position = Vector3.UP*0.46
	machine.brace_mode = false
	machine.brace_planted = false
	machine.grade_mode = false
	machine.slew = 0.0
	machine.angle = Vector3(44,-92,39)
	machine.mode = ""
	machine.update_pose()
	machine.reset_bucket_motion()
	machine.previous_tooth = machine.tooth
	machine.reset_physics_interpolation()
	cam_yaw = 2.97 if index==2 else 2.65
	if index==2 and not close:
		cam_range = 13.0
	refresh_camera(0.0,true)


func drop_area(p: Vector3, margin := 0.0) -> bool:
	return absf(p.x-Yard.DROP_CENTER.x)<=Yard.DROP_SIZE.x*0.5-margin and \
		absf(p.z-Yard.DROP_CENTER.z)<=Yard.DROP_SIZE.y*0.5-margin


func work_ground(delta: float) -> void:
	var travel: Vector3 = machine.drive_velocity
	var forward: Vector3 = -machine.global_basis.z
	var distance := travel.dot(forward)*delta
	var left_distance := absf(distance-machine.track_turn_distance)
	var right_distance := absf(distance+machine.track_turn_distance)
	var left: Vector3 = machine.to_global(Vector3(-machine.TRACK_HALF,0,0))
	var right: Vector3 = machine.to_global(Vector3(machine.TRACK_HALF,0,0))
	soil.press_track(left,forward,left_distance,machine.TRACK_WIDTH,machine.TRACK_STRAIGHT)
	soil.press_track(right,forward,right_distance,machine.TRACK_WIDTH,machine.TRACK_STRAIGHT)
	track_decals.follow(0,left)
	track_decals.follow(1,right)
	if machine.blade_lowering>0.36 and distance>0.0005:
		soil.scrape_blade(machine.blade_edge(),machine.blade.global_basis.x,forward,distance)
	if machine.grade_mode:
		var toe: Vector3 = machine.tooth
		var sweep: Vector3 = toe-machine.previous_tooth
		sweep.y = 0.0
		var y := surface_y(toe)
		if not soil.area_has(toe) or toe.y>y+0.045:
			machine.grade_height = INF
		elif sweep.length_squared()>0.000004:
			if is_inf(machine.grade_height):
				machine.grade_height = maxf(y-0.14,toe.y)
			toe.y = maxf(toe.y,machine.grade_height)
			var direction := sweep.normalized()
			soil.scrape_blade(toe,direction.cross(Vector3.UP),direction,sweep.length(),machine.attachment.lip_width())


func add_spill(p: Vector3, volume: float, mix: Dictionary) -> void:
	var tile := Vector2i(roundi(p.x/0.63),roundi(p.z/0.63))
	if not spills.has(tile):
		var m := Art.mesh(spill_bin,Art.sphere(0.44,12,5),yard.materials.soil,
			Vector3(tile.x*0.63,-0.015,tile.y*0.63))
		spills[tile] = [m,0.0,{}]
	var data: Array = spills[tile]
	data[1] += volume
	SoilCatalog.add_scaled(data[2],mix,1.0)
	var pile := data[0] as MeshInstance3D
	var radius := minf(1.9,0.26+pow(data[1]*4.0,0.333))
	pile.scale = Vector3(radius,radius*0.27,radius)
	pile.position.y = radius*0.065-0.023


func make_markers() -> void:
	var target := Node3D.new()
	target.name = "MarkedDropArea"
	add_child(target)
	var marker_mat := Art.material(Color("#91b57c"),0.85)
	marker_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var c := Yard.DROP_CENTER
	var d := Yard.DROP_SIZE*0.5
	for sx in [-1,1]:
		for sz in [-1,1]:
			var corner := c+Vector3(sx*d.x,0.015,sz*d.y)
			Art.box(target,corner-Vector3(sx*0.24,0,0),Vector3(0.57,0.013,0.095),marker_mat)
			Art.box(target,corner-Vector3(0,0,sz*0.289),Vector3(0.095,0.013,0.478),marker_mat)
	for sx in [-1,1]:
		var p := c+Vector3(sx*(d.x+0.085),0.00,-d.y-0.1)
		Art.cylinder(target,p+Vector3(0,0.28,0),0.037,0.56,yard.materials.green,0.037,10)
		Art.box(target,p+Vector3(0,0.59,0),Vector3(0.23,0.10,0.08),marker_mat)
	ring_mat = Art.material(Color("#ecc285"),0.8)
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var shape := TorusMesh.new()
	shape.inner_radius = 0.238
	shape.outer_radius = 0.277
	shape.rings = 24
	shape.ring_segments = 6
	ring = Art.mesh(self,shape,ring_mat)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func make_grains() -> void:
	var transforms: Array[Transform3D] = []
	grain_pos.resize(MAX_GRAINS)
	grain_vel.resize(MAX_GRAINS)
	grain_life.resize(MAX_GRAINS)
	grain_volume.resize(MAX_GRAINS)
	grain_mix.resize(MAX_GRAINS)
	grain_size.resize(MAX_GRAINS)
	for i in range(MAX_GRAINS):
		transforms.append(Transform3D(Basis.IDENTITY,Vector3(0,-100,0)))
	grains = Art.instances(self,Art.sphere(0.055,6,2),Art.material(Color("#aa835a")),transforms).multimesh
	grains.custom_aabb = AABB(Vector3(-31,-4,-29),Vector3(62,14,60))


func grain(p: Vector3, speed: float, volume := 0.0, inherited_velocity := Vector3.ZERO,
		visual_scale := 1.0, mix: Dictionary = {}) -> bool:
	for i in range(MAX_GRAINS):
		var slot := (grain_cursor+i)%MAX_GRAINS
		if grain_volume[slot]>0.0 or (volume==0.0 and grain_life[slot]>0.0):
			continue
		var spread := 0.027*visual_scale if volume>0.0 else 0.20
		grain_pos[slot] = p+Vector3(rng.randf_range(-spread,spread),0.025,rng.randf_range(-spread,spread))
		grain_vel[slot] = inherited_velocity+Vector3(rng.randf_range(-spread,spread),speed,rng.randf_range(-spread,spread))
		grain_life[slot] = rng.randf_range(0.24,0.70)
		grain_volume[slot] = volume
		grain_mix[slot] = mix
		grain_size[slot] = visual_scale*(pow(volume/MIN_SOIL_CLUMP,1.0/3.0) if volume>0.0 else 1.0)
		draw_grain(slot)
		grain_cursor = (slot+1)%MAX_GRAINS
		return true
	return false


func draw_grain(slot: int) -> void:
	var size := grain_size[slot]
	var shape := Basis.from_scale(Vector3(size,size*0.82,size))
	grains.set_instance_transform(slot,Transform3D(shape,grain_pos[slot]))


func animate_grains(delta: float) -> void:
	for i in range(MAX_GRAINS):
		if grain_life[i]<=0.0 and grain_volume[i]<=0.0:
			continue
		var previous := grain_pos[i]
		grain_life[i] -= delta
		grain_vel[i].y -= 9.81*delta
		grain_pos[i] += grain_vel[i]*delta
		var height := surface_y(grain_pos[i])+0.019
		var hit := grain_pos[i].y <= height
		if hit and grain_volume[i]>0.0:
			var fraction := clampf((previous.y-height)/maxf(0.0001,previous.y-grain_pos[i].y),0.0,1.0)
			settle_soil(previous.lerp(grain_pos[i],fraction),grain_volume[i],grain_mix[i])
			airborne_volume = maxf(0.0,airborne_volume-grain_volume[i])
			grain_volume[i] = 0.0
			grain_mix[i] = {}
		if hit or (grain_volume[i]<=0.0 and grain_life[i]<=0.0):
			grain_life[i] = 0
			grain_pos[i].y = -100
		draw_grain(i)


func refresh_camera(delta: float, immediate := false) -> void:
	var target: Vector3 = machine.global_position + Vector3(-0.75,0.88,-1.43)
	if close:
		target = machine.global_position.lerp(machine.tooth,0.56)+Vector3(0,0.81,0)
	var arm := Vector3(sin(cam_yaw)*cos(cam_pitch),sin(cam_pitch),cos(cam_yaw)*cos(cam_pitch))
	var next := target + arm*cam_range
	var ray := PhysicsRayQueryParameters3D.create(target,next,1,[machine.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if not hit.is_empty():
		next = hit.position - arm*0.23
	var blend := 1.0 if immediate else 1.0-exp(-8.3*delta)
	camera.global_position = camera.global_position.lerp(next,blend)
	camera.look_at(target,Vector3.UP)
	if camera.attributes == orbit_focus:
		var target_depth := -camera.to_local(target).z
		var bucket_depth := -camera.to_local(machine.tooth).z
		orbit_focus.dof_blur_far_distance = maxf(target_depth,bucket_depth) + 2.5


func reset_site() -> void:
	machine.reset_vehicle()
	shift.reset()
	yard.reset_props()
	soil.reset_patch()
	track_decals.clear()
	impact_effects.clear()
	for child in spill_bin.get_children():
		child.queue_free()
	spills.clear()
	bucket_mix.clear()
	deposited_mix.clear()
	dropped_volume = 0.0
	total_cut = 0.0
	lost_volume = 0.0
	airborne_volume = 0.0
	pending_discharge = 0.0
	pending_bucket = ""
	dust.clear()
	for i in range(MAX_GRAINS):
		grain_life[i] = 0.0
		grain_volume[i] = 0.0
		grain_mix[i] = {}
		grains.set_instance_transform(i,Transform3D(Basis.IDENTITY,Vector3(0,-100,0)))
	refresh_camera(0,true)
