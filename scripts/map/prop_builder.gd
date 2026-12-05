@tool
extends RefCounted
## 맵 공용 메시·충돌 빌더. 박스/원기둥을 정점 색 하나의 ArrayMesh로 합쳐 드로우콜을 줄인다.
## 재사용 GLB 배치(크기 맞춤, 실패 시 박스 대체)와 정적 충돌 생성 헬퍼도 둔다.

const PALETTE := {
	"concrete": Color("#c9c3b4"),
	"concrete_dark": Color("#b4ae9f"),
	"asphalt": Color("#55585a"),
	"lane_yellow": Color("#e3b23c"),
	"lane_white": Color("#e9e6dc"),
	"cream": Color("#e8dfc8"),
	"cream_dark": Color("#d6ccb2"),
	"roof": Color("#7d8b8f"),
	"roof_dark": Color("#66747a"),
	"grass": Color("#9fb27a"),
	"walk_green": Color("#4f9a5a"),
	"wood": Color("#b58a57"),
	"wood_dark": Color("#8f6a40"),
	"steel_blue": Color("#3d6f9e"),
	"steel_orange": Color("#e07a2f"),
	"steel_grey": Color("#6e7579"),
	"dark": Color("#2f3336"),
	"glass": Color("#8fb4c4"),
	"curb": Color("#d9d4c7"),
	"cardboard": Color("#c49a62"),
	"sack": Color("#ddd2b0"),
	"drum": Color("#2f6fb0"),
	"truck_cab": Color("#e9ecef"),
	"truck_wing": Color("#cfd6dc"),
	"rubber": Color("#26282a"),
	"warn_red": Color("#c8463b"),
}

## 정점 색을 알베도로 쓰는 공유 재질(플랫 셰이딩 로우폴리 톤).
static func material() -> StandardMaterial3D:
	return Kit.material()


static func color(key: String) -> Color:
	return PALETTE.get(key, Color.MAGENTA)


## 메시 누적기. add_* 로 쌓고 commit()으로 ArrayMesh를 얻는다.
class Kit:
	extends RefCounted
	static var _shared_material: StandardMaterial3D
	var st := SurfaceTool.new()
	var count := 0

	func _init() -> void:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)

	static func material() -> StandardMaterial3D:
		if _shared_material == null:
			var m := StandardMaterial3D.new()
			m.vertex_color_use_as_albedo = true
			m.vertex_color_is_srgb = true
			m.roughness = 0.92
			m.metallic = 0.0
			_shared_material = m
		return _shared_material

	func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, col: Color) -> void:
		st.set_color(col)
		st.set_normal(n)
		st.add_vertex(a)
		st.add_vertex(b)
		st.add_vertex(c)
		st.add_vertex(a)
		st.add_vertex(c)
		st.add_vertex(d)
		count += 1

	## 축 정렬 박스. xf가 있으면 박스 로컬 → 키트 좌표 변환.
	func box(center: Vector3, size: Vector3, col: Color, xf := Transform3D.IDENTITY) -> void:
		var h := size * 0.5
		var p := [
			Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(-h.x, h.y, -h.z),
			Vector3(-h.x, -h.y, h.z), Vector3(h.x, -h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z),
		]
		var w: Array[Vector3] = []
		for v in p:
			w.append(xf * (center + v))
		var nb := xf.basis.orthonormalized()
		# 반시계(바깥에서 볼 때) 순서. Godot 앞면 = 시계 방향이므로 뒤집어 넣는다.
		_quad(w[4], w[7], w[6], w[5], nb * Vector3.BACK, col)     # +Z
		_quad(w[1], w[2], w[3], w[0], nb * Vector3.FORWARD, col)  # -Z
		_quad(w[5], w[6], w[2], w[1], nb * Vector3.RIGHT, col)    # +X
		_quad(w[0], w[3], w[7], w[4], nb * Vector3.LEFT, col)     # -X
		_quad(w[3], w[2], w[6], w[7], nb * Vector3.UP, col)       # +Y
		_quad(w[0], w[4], w[5], w[1], nb * Vector3.DOWN, col)     # -Y

	## 최소/최대 꼭짓점으로 박스.
	func box_mm(a: Vector3, b: Vector3, col: Color) -> void:
		box((a + b) * 0.5, (b - a).abs(), col)

	## Y축 원기둥(바닥 중심 base). segments는 로우폴리용으로 작게.
	func cylinder(base: Vector3, radius: float, height: float, col: Color, segments := 10, xf := Transform3D.IDENTITY) -> void:
		var nb := xf.basis.orthonormalized()
		for i in range(segments):
			var a0 := TAU * float(i) / segments
			var a1 := TAU * float(i + 1) / segments
			var d0 := Vector3(cos(a0), 0, sin(a0))
			var d1 := Vector3(cos(a1), 0, sin(a1))
			var b0 := base + d0 * radius
			var b1 := base + d1 * radius
			var t0 := b0 + Vector3.UP * height
			var t1 := b1 + Vector3.UP * height
			var n := ((d0 + d1) * 0.5).normalized()
			_quad(xf * b0, xf * b1, xf * t1, xf * t0, nb * n, col)
			var top := base + Vector3.UP * height
			st.set_color(col)
			st.set_normal(nb * Vector3.UP)
			st.add_vertex(xf * top)
			st.add_vertex(xf * t0)
			st.add_vertex(xf * t1)
			st.set_normal(nb * Vector3.DOWN)
			st.add_vertex(xf * base)
			st.add_vertex(xf * b1)
			st.add_vertex(xf * b0)

	## X축으로 누운 원기둥(바퀴). center는 원기둥 중심.
	func wheel(center: Vector3, radius: float, width: float, col: Color, segments := 12) -> void:
		var xf := Transform3D(Basis(Vector3.BACK, deg_to_rad(90.0)), center + Vector3(width * 0.5, 0, 0))
		cylinder(Vector3.ZERO, radius, width, col, segments, xf)

	## 지면 위 얇은 평면(바닥 표시). y는 표면 높이.
	func flat(a: Vector2, b: Vector2, y: float, col: Color) -> void:
		var x0 := minf(a.x, b.x)
		var x1 := maxf(a.x, b.x)
		var z0 := minf(a.y, b.y)
		var z1 := maxf(a.y, b.y)
		_quad(Vector3(x0, y, z0), Vector3(x1, y, z0), Vector3(x1, y, z1), Vector3(x0, y, z1), Vector3.UP, col)

	## 두 점 사이 폭 width인 지면 띠(보행 통로 라인 등).
	func strip(p0: Vector3, p1: Vector3, width: float, col: Color) -> void:
		var d := p1 - p0
		d.y = 0.0
		if d.length() < 0.001:
			return
		var side := Vector3(-d.z, 0, d.x).normalized() * width * 0.5
		_quad(p0 - side, p1 - side, p1 + side, p0 + side, Vector3.UP, col)

	## 임의 사각형(4점, 위에서 볼 때 순서 무관하게 위를 향하도록 처리).
	func quad_up(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
		var n := (b - a).cross(c - a).normalized()
		if n.y > 0.0:
			_quad(a, d, c, b, Vector3.UP, col)
			return
		_quad(a, b, c, d, Vector3.UP, col)

	func commit() -> ArrayMesh:
		st.index()
		var m := st.commit()
		if m.get_surface_count() > 0:
			m.surface_set_material(0, Kit.material())
		return m

	## MeshInstance3D로 만들어 parent에 붙인다.
	func to_instance(parent: Node, node_name: String, cast_shadow := true) -> MeshInstance3D:
		var mi := MeshInstance3D.new()
		mi.name = node_name
		mi.mesh = commit()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi)
		return mi


static func kit() -> Kit:
	return Kit.new()


## 정적 충돌 바디(박스 여러 개). boxes: [[center: Vector3, size: Vector3], ...]
static func static_boxes(parent: Node, node_name: String, layer: int, boxes: Array, xf := Transform3D.IDENTITY) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = node_name
	body.collision_layer = layer
	body.collision_mask = 0
	body.transform = xf
	for i in range(boxes.size()):
		var cs := CollisionShape3D.new()
		cs.name = "Box%d" % i
		var shape := BoxShape3D.new()
		shape.size = boxes[i][1]
		cs.shape = shape
		cs.position = boxes[i][0]
		body.add_child(cs)
	parent.add_child(body)
	return body


## 재사용 GLB를 배치한다. fit이 0이 아니면 그 축 크기에 맞춰 균일 스케일(fit_axis: 0=x,1=y,2=z).
## 로드 실패 시 fallback_size 박스로 대체하고 false를 메타 "reuse_ok"에 남긴다.
static func place_glb(parent: Node, path: String, node_name: String, xf: Transform3D, fit := 0.0, fit_axis := 0, fallback_size := Vector3.ONE, fallback_color := Color("#9a9a9a")) -> Node3D:
	var root: Node3D
	var ok := false
	if ResourceLoader.exists(path):
		var ps := load(path) as PackedScene
		if ps:
			root = ps.instantiate() as Node3D
			ok = root != null
	if not ok:
		var k := Kit.new()
		k.box(Vector3(0, fallback_size.y * 0.5, 0), fallback_size, fallback_color)
		root = Node3D.new()
		k.to_instance(root, "Fallback")
	if ok:
		use_vertex_colors(root)
	root.name = node_name
	root.set_meta("reuse_ok", ok)
	root.transform = xf
	if ok and fit > 0.0:
		var box := aabb_of(root)
		var s := box.size[fit_axis]
		if s > 0.001:
			root.scale = Vector3.ONE * (fit / s)
	parent.add_child(root)
	return root


## 정점 색으로만 칠해진 재사용 GLB는 임포트 재질이 정점 색을 쓰지 않아 흰색으로 보인다.
## 텍스처 없는 표면 중 정점 색이 있는 재질을 정점 색 알베도로 켠다(공유 리소스라 한 번만 바뀐다).
static func use_vertex_colors(root: Node) -> void:
	var meshes: Array[Node] = root.find_children("*", "MeshInstance3D", true, false)
	if root is MeshInstance3D:
		meshes.append(root)
	for node in meshes:
		var mesh := (node as MeshInstance3D).mesh as ArrayMesh
		if mesh == null:
			continue
		for surface in mesh.get_surface_count():
			var material := mesh.surface_get_material(surface) as BaseMaterial3D
			if material == null or material.vertex_color_use_as_albedo or material.albedo_texture:
				continue
			if mesh.surface_get_format(surface) & Mesh.ARRAY_FORMAT_COLOR:
				material.vertex_color_use_as_albedo = true


## 메시를 목표 삼각형 수 근처로 줄인 사본(Godot LOD 생성기의 인덱스를 그대로 쓴다). 실패하면 원본을 돌려준다.
static func simplified_mesh(source: Mesh, target_triangles: int) -> Mesh:
	var total := 0
	for surface in source.get_surface_count():
		total += _triangle_count(source.surface_get_arrays(surface))
	if total <= target_triangles:
		return source
	var ratio := float(target_triangles) / total
	var out := ArrayMesh.new()
	for surface in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface)
		var importer := ImporterMesh.new()
		importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays)
		# 평면 음영(정점 공유 없음) GLB도 줄도록 법선 각도 제한을 풀어 위치 기준으로 병합한다.
		importer.generate_lods(180.0, 180.0, [])
		var want := int(_triangle_count(arrays) * ratio) * 3
		var best := PackedInt32Array()
		for lod in importer.get_surface_lod_count(0):
			var indices := importer.get_surface_lod_indices(0, lod)
			if best.is_empty() or absi(indices.size() - want) < absi(best.size() - want):
				best = indices
		if not best.is_empty() and best.size() < _triangle_count(arrays) * 3:
			arrays[Mesh.ARRAY_INDEX] = best
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_material(surface, source.surface_get_material(surface))
		out.surface_set_name(surface, source.surface_get_name(surface))
	return out


static func _triangle_count(arrays: Array) -> int:
	var indices = arrays[Mesh.ARRAY_INDEX]
	return (indices.size() if indices else arrays[Mesh.ARRAY_VERTEX].size()) / 3


## 노드 하위 메시 전체의 로컬 AABB(루트 변환 제외).
static func aabb_of(n: Node3D) -> AABB:
	return _aabb_rec(n, Transform3D.IDENTITY, true)


static func _aabb_rec(n: Node, xf: Transform3D, is_root: bool) -> AABB:
	var t := xf
	if n is Node3D and not is_root:
		t = xf * (n as Node3D).transform
	var out := AABB()
	var first := true
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		out = t * (n as MeshInstance3D).mesh.get_aabb()
		first = false
	for c in n.get_children():
		var b := _aabb_rec(c, t, false)
		if b.size == Vector3.ZERO:
			continue
		out = b if first else out.merge(b)
		first = false
	return out


## Y축 회전(도)과 위치로 Transform3D.
static func yaw_xf(pos: Vector3, yaw_deg := 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), pos)
