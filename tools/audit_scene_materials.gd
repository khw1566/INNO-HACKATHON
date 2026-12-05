extends SceneTree
## Run with --headless --path game --script res://tools/audit_scene_materials.gd -- <output>.

const SCENES := [
	"res://scenes/factory_map.tscn",
	"res://assets/forklift/forklift.tscn",
	"res://scenes/forklift_tutorial.tscn",
	"res://excavator/scenes/site.tscn",
]
var _materials: Dictionary = {}


func _initialize() -> void:
	_scan.call_deferred()


func _scan() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		printerr("Specify one output path after --")
		quit(1)
		return
	var output := FileAccess.open(args[0], FileAccess.WRITE)
	if not output:
		printerr("Cannot write ", args[0], ": ", error_string(FileAccess.get_open_error()))
		quit(1)
		return
	paused = true
	output.store_line("■ 런타임 3D 재질 · 초기 로드 시점")
	output.store_line("셰이더에 연결된 텍스처와 절차 재질을 구분했다. 반복 인스턴스 묶음의 면은 한 번만 센다.")
	for path in SCENES:
		var scene := (load(path) as PackedScene).instantiate()
		root.add_child(scene)
		current_scene = scene
		var groups := {}
		for node in scene.find_children("*", "Node3D", true, false):
			if node is GeometryInstance3D and node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
				continue
			var group := String(scene.get_path_to(node).get_name(0))
			if not groups.has(group):
				groups[group] = {}
			if node is MeshInstance3D and node.mesh:
				for surface in node.mesh.get_surface_count():
					_add(groups[group], _describe(node.get_active_material(surface)))
			elif node is MultiMeshInstance3D and node.multimesh and node.multimesh.mesh:
				var mesh: Mesh = node.multimesh.mesh
				for surface in mesh.get_surface_count():
					var material: Material = node.material_override
					_add(groups[group], _describe(material if material else mesh.surface_get_material(surface)))
			elif node is Decal and node.texture_albedo:
				_add(groups[group], "데칼 | " + _texture(node.texture_albedo))
		output.store_line("\n" + path)
		var ordered_groups := groups.keys()
		ordered_groups.sort()
		for group in ordered_groups:
			var entries: Dictionary = groups[group]
			if entries.is_empty():
				continue
			output.store_line("  " + group)
			var descriptions := entries.keys()
			descriptions.sort()
			for description in descriptions:
				output.store_line("    %d | %s" % [entries[description], description])
		_materials.clear()
		current_scene = null
		scene.free()
	output.close()
	quit(0)


func _add(entries: Dictionary, key: String) -> void:
	entries[key] = int(entries.get(key, 0)) + 1


func _describe(material: Material) -> String:
	if not material:
		return "기본 재질"
	if _materials.has(material):
		return _materials[material]
	var label := "표준 재질"
	var images: PackedStringArray = []
	if material is BaseMaterial3D:
		for property: Dictionary in material.get_property_list():
			var key: String = property["name"]
			if key.ends_with("_texture"):
				var texture: Variant = material.get(key)
				if texture is Texture2D:
					images.append(key + "=" + _texture(texture))
		if images.is_empty():
			label = "정점색" if material.vertex_color_use_as_albedo else "단색"
	elif material is ShaderMaterial and material.shader:
		label = "셰이더 " + material.shader.resource_path.trim_prefix("res://")
		for uniform: Dictionary in material.shader.get_shader_uniform_list():
			var texture: Variant = material.get_shader_parameter(uniform["name"])
			if texture is Texture2D:
				images.append(String(uniform["name"]) + "=" + _texture(texture))
	var details := label
	if not images.is_empty():
		details += " | " + ", ".join(images)
	_materials[material] = details
	return details


func _texture(texture: Texture2D) -> String:
	var path := texture.resource_path.trim_prefix("res://")
	return "%s %dx%d" % [path if not path.is_empty() else "(생성 이미지)", texture.get_width(), texture.get_height()]
