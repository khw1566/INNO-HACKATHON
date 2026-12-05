extends SceneTree
## A1 재사용 GLB의 AABB(X/Y/Z 치수)를 출력한다. 맵 배치 시 맞춤 스케일 근거.
## 실행: godot --headless --path game --script res://tools/test_a1_asset_dims.gd

const DIR := "res://assets/reuse/props/"


func _initialize() -> void:
	var fails := 0
	for f in DirAccess.get_files_at(DIR):
		if not f.ends_with(".glb"):
			continue
		var ps := load(DIR + f) as PackedScene
		if ps == null:
			printerr("load failed: ", f)
			fails += 1
			continue
		var inst := ps.instantiate() as Node3D
		var box := _aabb(inst, Transform3D.IDENTITY)
		print("%-36s size=(%.2f, %.2f, %.2f) min=(%.2f, %.2f, %.2f)" % [f, box.size.x, box.size.y, box.size.z, box.position.x, box.position.y, box.position.z])
		inst.free()
	quit(1 if fails > 0 else 0)


func _aabb(n: Node, xf: Transform3D) -> AABB:
	var out := AABB()
	var first := true
	var t := xf
	if n is Node3D:
		t = xf * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		out = t * (n as MeshInstance3D).mesh.get_aabb()
		first = false
	for c in n.get_children():
		var b := _aabb(c, t)
		if b.size == Vector3.ZERO:
			continue
		out = b if first else out.merge(b)
		first = false
	return out
