extends SceneTree
## A1 맵 캡처(렌더링 필요, --headless 금지). 결과: docs/captures/a1_<name>.png
## godot --path game --script res://tools/test_a1_capture.gd
## -- --measure: 1920×1080에서 맵만 렌더링하고 가시·그림자 패스 비용을 출력한다.

const MAP := "res://scenes/factory_map.tscn"
const PlaceholderScene := "res://assets/forklift_placeholder/forklift_placeholder.tscn"
const WarehouseBuilder := preload("res://scripts/map/warehouse_builder.gd")
const RackBuilder := preload("res://scripts/map/rack_builder.gd")
const MAP_FONT := preload("res://assets/reuse/fonts/IBMPlexSansKR-Bold.ttf")
const DRAW_BUDGET := 300
const PRIMITIVE_BUDGET := 400000

var _cam: Camera3D
var _measure := false
var _failed := false


class DimensionOverlay extends Node2D:
	var dimensions: Array = []

	func _draw() -> void:
		var ink := Color("#153541")
		var paper := Color("#f7f1dc")
		for dim in dimensions:
			var a: Vector2 = dim[0]
			var b: Vector2 = dim[1]
			var text: String = dim[2]
			var side := (b - a).normalized().orthogonal() * 6.0
			draw_line(a, b, paper, 5.0, true)
			draw_line(a, b, ink, 2.0, true)
			draw_line(a - side, a + side, ink, 2.0, true)
			draw_line(b - side, b + side, ink, 2.0, true)
			var width := MAP_FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 21).x
			var panel := (a + b) * 0.5 + Vector2(dim[3], -22)
			var left := panel - Vector2(width * 0.5, 11)
			draw_rect(Rect2(left - Vector2(8, 5), Vector2(width + 16, 34)), ink)
			draw_string(MAP_FONT, left + Vector2(0, 19), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 21, paper)


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	_measure = "--measure" in OS.get_cmdline_user_args()
	if _measure:
		root.size = Vector2i(1920, 1080)
		root.content_scale_size = Vector2i(1920, 1080)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		print("GPU: ", RenderingServer.get_video_adapter_name())
	var scene := Node3D.new()
	scene.name = "A1CaptureScene"
	root.add_child(scene)
	current_scene = scene
	_add_environment(scene)
	var map := (load(MAP) as PackedScene).instantiate() as Node3D
	scene.add_child(map)
	# 크기 비교용 플레이스홀더 지게차(PlayerSpawn)
	if not _measure and ResourceLoader.exists(PlaceholderScene):
		var fl := (load(PlaceholderScene) as PackedScene).instantiate() as Node3D
		scene.add_child(fl)
		fl.global_transform = (map.get_node("Markers/PlayerSpawn") as Node3D).global_transform
	_cam = Camera3D.new()
	_cam.fov = 55.0
	_cam.far = 600.0
	scene.add_child(_cam)
	_cam.make_current()
	for i in range(20):
		await process_frame
	await _shot("top_day", Vector3(32, 70, 52), Vector3(32, 0, 21), 50.0)
	await _shot("yard_day", Vector3(10, 9, 40), Vector3(34, 0, 14))
	await _shot("gate_ramp", Vector3(-24, 5, 33), Vector3(-2, 0, 21))
	await _shot("warehouse_inside", Vector3(31, 4.5, 11.3), Vector3(22, 0.5, 2.5))
	await _shot("truck_side", Vector3(27, 4.5, 24), Vector3(31, 1.2, 33.5))
	await _shot("dock_day", Vector3(46, 8, 34), Vector3(59, 0, 19))
	if _measure:
		await _shot("driver_yard", Vector3(24, 1.65, 16), Vector3(39, 1.4, 26), 65.0)
	else:
		await _dimension_shot(map)
	var nc := root.get_node_or_null("NightCycle")
	if nc:
		nc.set_night(1.0, true)
		for i in range(40):
			await process_frame
		await _shot("yard_night", Vector3(10, 9, 40), Vector3(34, 0, 14))
		await _shot("top_night", Vector3(32, 70, 52), Vector3(32, 0, 21), 50.0)
		if _measure:
			await _shot("driver_night", Vector3(24, 1.65, 16), Vector3(39, 1.4, 26), 65.0)
	quit(1 if _failed else 0)


func _shot(n: String, pos: Vector3, target: Vector3, fov := 55.0) -> void:
	_cam.fov = fov
	_cam.global_transform = Transform3D(Basis(), pos).looking_at(target, Vector3.UP)
	for i in range(12):
		await process_frame
	await RenderingServer.frame_post_draw
	if _measure:
		var start := Time.get_ticks_usec()
		for i in 35:
			await RenderingServer.frame_post_draw
		var fps := 35000000.0 / float(Time.get_ticks_usec() - start)
		var visible_calls := root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
		var visible_prims := root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
		var shadow_calls := root.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
		var shadow_prims := root.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
		var within_budget := visible_calls + shadow_calls <= DRAW_BUDGET and visible_prims + shadow_prims <= PRIMITIVE_BUDGET
		_failed = _failed or not within_budget or visible_calls <= 0
		print("%s: %s, visible %d draws / %d primitives, shadow %d draws / %d primitives, %.1f FPS [%s]" % [
			n, root.get_texture().get_size(), visible_calls, visible_prims, shadow_calls, shadow_prims, fps,
			"OK" if within_budget and visible_calls > 0 else "BUDGET"])
		return
	_save_image(n)


func _dimension_shot(map: Node3D) -> void:
	var roof := map.get_node("Warehouse/Roof") as GeometryInstance3D
	var shadow := map.get_node("Warehouse/ShadowProxy") as GeometryInstance3D
	roof.hide()
	shadow.hide()
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.keep_aspect = Camera3D.KEEP_WIDTH
	_cam.size = 105.0
	_cam.global_transform = Transform3D(Basis.IDENTITY, Vector3(24, 53, 22)).looking_at(
		Vector3(24, 0, 22), Vector3.FORWARD)
	var overlay := DimensionOverlay.new()
	for i in map.SHUTTERS_X.size():
		var x: float = map.SHUTTERS_X[i]
		var rack_offset: float = (map.RACK_ROWS[2 * i + 1]["x"] - map.RACK_ROWS[2 * i]["x"] - RackBuilder.DEPTH) * 0.5
		var offset: float = -64.0 if i == 0 else 64.0
		overlay.dimensions.append(_dimension(Vector3(x - rack_offset, 0, 5.3),
			Vector3(x + rack_offset, 0, 5.3), "랙 통로 %.2f m" % (rack_offset * 2.0), offset))
		var door := WarehouseBuilder.SHUTTER_W * 0.5
		overlay.dimensions.append(_dimension(Vector3(x - door, 0, 12.6), Vector3(x + door, 0, 12.6),
			"셔터 %.2f m" % WarehouseBuilder.SHUTTER_W, offset))
	overlay.dimensions.append(_dimension(Vector3(31, 0, 17), Vector3(31, 0, 23), "야드 주 동선 6.00 m", 122.0))
	overlay.dimensions.append(_dimension(Vector3(map.FENCE_X_WEST, 0, map.GATE_Z.x),
		Vector3(map.FENCE_X_WEST, 0, map.GATE_Z.y), "정문 %.2f m" % (map.GATE_Z.y - map.GATE_Z.x), -102.0))
	root.add_child(overlay)
	await process_frame
	await RenderingServer.frame_post_draw
	_save_image("graybox_top")
	overlay.queue_free()
	_cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	_cam.keep_aspect = Camera3D.KEEP_HEIGHT
	shadow.show()
	roof.show()


func _dimension(a: Vector3, b: Vector3, label: String, x_offset: float) -> Array:
	return [_cam.unproject_position(a), _cam.unproject_position(b), label, x_offset]


func _save_image(n: String) -> void:
	var img := root.get_texture().get_image()
	var path := ProjectSettings.globalize_path("res://docs/captures/a1_%s.png" % n)
	var result := img.save_png(path)
	if result == OK:
		print("captured ", path)
	else:
		_failed = true
		printerr("capture failed: ", path, " ", error_string(result))


## main.tscn과 같은 MX-22 낮 하늘(A0 a0_build_main.gd 값).
func _add_environment(parent: Node) -> void:
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-52, -35, 0)
	sun.light_color = Color("#fff1dc")
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 140.0
	parent.add_child(sun)
	var air := ProceduralSkyMaterial.new()
	air.sky_top_color = Color("#72a2ce")
	air.sky_horizon_color = Color("#d3e1df")
	air.ground_horizon_color = Color("#becbc3")
	air.ground_bottom_color = Color("#9aa193")
	var sky := Sky.new()
	sky.sky_material = air
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.60
	env.ambient_light_color = Color("#e5e8d2")
	env.ambient_light_energy = 0.63
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color("#c5d5ce")
	env.fog_sky_affect = 0.28
	env.fog_density = 0.002
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	parent.add_child(we)
