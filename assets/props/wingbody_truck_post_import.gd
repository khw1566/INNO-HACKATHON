@tool
extends EditorScenePostImport


func _post_import(scene: Node) -> Object:
	# The GLB stores its palette as linear COLOR_0 to keep one surface per part.
	for part in scene.find_children("*", "MeshInstance3D", true, false):
		var material := (part as MeshInstance3D).mesh.surface_get_material(0) as StandardMaterial3D
		material.vertex_color_use_as_albedo = true
	return scene
