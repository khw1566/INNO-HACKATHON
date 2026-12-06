extends Node
## 낙하·전도한 팔레트의 화물 쏟아짐. arm()으로 감시를 걸면 팔레트가 크게 기울거나(TILT_DEG)
## 땅에 세게 부딪힐 때(IMPACT_MS) 화물 한 덩어리 충돌체를 끄고 낱개(상자 8·마대 6·드럼 4) RigidBody3D로 흩뜨린다.
## 낱개는 미션 화물 그룹에 넣지 않는다(포크 픽업 대상 아님). 충돌 이벤트·판정 키는 바꾸지 않는다.

const Pallets := preload("res://scripts/map/pallet_builder.gd")
const PropBuilder := preload("res://scripts/map/prop_builder.gd")
const TILT_DEG := 38.0
const IMPACT_MS := 2.2  # 한 틱 속도 변화(m/s)
const WATCH_S := 5.0
const PIECE_FRICTION := 0.6
const GROUP := "spilled_cargo"

var pallet: RigidBody3D
var cause := ""
var _t := 0.0
var _prev_v := Vector3.ZERO
var _armed_tick := 0


## 팔레트에 감시를 건다(이미 쏟았거나 빈 팔레트면 무시).
static func arm(target: RigidBody3D, why: String) -> void:
	if target == null or not is_instance_valid(target) or target.has_meta("spilled"):
		return
	if not Pallets.LOADED_TYPES.has(str(target.get_meta("cargo_type", ""))):
		return
	if target.get_node_or_null("CargoSpill") != null:
		return
	var w: Node = (load("res://scripts/vehicle/cargo_spill.gd") as GDScript).new()
	w.name = "CargoSpill"
	w.pallet = target
	w.cause = why
	w.set("_prev_v", target.linear_velocity)
	target.add_child(w)


func _physics_process(dt: float) -> void:
	if pallet == null or not is_instance_valid(pallet):
		queue_free()
		return
	_t += dt
	if pallet.freeze:
		# 다시 포크에 실렸다.
		queue_free()
		return
	var v := pallet.linear_velocity
	var jolt := (v - _prev_v).length()
	_prev_v = v
	var tilt := rad_to_deg(acos(clampf(pallet.global_basis.y.normalized().dot(Vector3.UP), -1.0, 1.0)))
	if tilt >= TILT_DEG or (_t > 0.1 and jolt >= IMPACT_MS):
		spill(pallet, cause)
		queue_free()
	elif _t >= WATCH_S:
		queue_free()


## 즉시 쏟는다. 팔레트는 빈 팔레트 외형·질량으로 바뀐다.
static func spill(target: RigidBody3D, why := "") -> Array[RigidBody3D]:
	var out: Array[RigidBody3D] = []
	if target == null or target.has_meta("spilled"):
		return out
	var cargo_type := str(target.get_meta("cargo_type", ""))
	if not Pallets.LOADED_TYPES.has(cargo_type):
		return out
	var parent := target.get_parent()
	if parent == null:
		return out
	var spec: Dictionary = Pallets.CARGO_TYPES[cargo_type]
	var size: Vector3 = spec["size"]
	var pieces := _pieces(cargo_type, size)
	var piece_mass := float(spec["mass_kg"]) / maxf(pieces.size(), 1)
	var xf := target.global_transform
	var cargo_id := str(target.get_meta("cargo_id", target.name))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(cargo_id)
	var com := target.global_transform * target.center_of_mass
	var i := 0
	for p in pieces:
		var body := _piece_body(cargo_type, p, piece_mass)
		body.name = "Spill_%s_%d" % [cargo_id, i]
		body.set_meta("spill_of", cargo_id)
		body.set_meta("entity_id", "%s_piece%d" % [cargo_id, i])
		body.add_to_group(GROUP)
		parent.add_child(body)
		body.global_transform = xf * Transform3D(p["basis"], p["pos"])
		var r: Vector3 = body.global_position - com
		var jitter := Vector3(rng.randf_range(-0.6, 0.6), rng.randf_range(0.0, 0.5), rng.randf_range(-0.6, 0.6))
		body.linear_velocity = target.linear_velocity + target.angular_velocity.cross(r) + jitter
		body.angular_velocity = target.angular_velocity + Vector3(rng.randf_range(-2, 2), rng.randf_range(-2, 2), rng.randf_range(-2, 2))
		out.append(body)
		i += 1
	var cs := target.get_node_or_null("CargoShape") as CollisionShape3D
	if cs:
		cs.disabled = true
	var old := target.get_node_or_null("Visual")
	if old:
		target.remove_child(old)
		old.queue_free()
	var kit := PropBuilder.kit()
	Pallets._pallet_visual(kit)
	kit.to_instance(target, "Visual").material_override = Pallets.PALLET_SURFACE
	target.mass = Pallets.PALLET_MASS
	target.center_of_mass = Vector3(0, Pallets.PALLET_SIZE.y * 0.5, 0)
	target.set_meta("spilled", true)
	target.set_meta("spill_cause", why)
	DustBurst.spawn(parent, xf * Vector3(0, Pallets.PALLET_SIZE.y, 0), 1.0)
	return out


## 화물 종류별 낱개: {pos(팔레트 로컬 중심), basis, size, shape("box"|"drum")}
static func _pieces(cargo_type: String, size: Vector3) -> Array:
	var out := []
	var y0 := Pallets.PALLET_SIZE.y
	match cargo_type:
		"boxes":
			var cell := size / 2.0
			for ix in range(2):
				for iy in range(2):
					for iz in range(2):
						out.append({"pos": Vector3(-size.x * 0.5 + cell.x * (ix + 0.5), y0 + cell.y * (iy + 0.5), -size.z * 0.5 + cell.z * (iz + 0.5)),
							"basis": Basis.IDENTITY, "size": cell - Vector3(0.02, 0.01, 0.02), "shape": "box", "shade": (ix + iy + iz) % 2})
		"sacks":
			for iy in range(3):
				for ix in range(2):
					out.append({"pos": Vector3(-0.25 + ix * 0.5, y0 + 0.1 + iy * 0.2, 0), "basis": Basis.IDENTITY,
						"size": Vector3(0.48, 0.19, 0.98), "shape": "box", "shade": (ix + iy) % 2})
		"drums":
			var r := Pallets.DRUM_RADIUS
			for ix in [-1, 1]:
				for iz in [-1, 1]:
					out.append({"pos": Vector3(ix * r, y0 + size.y * 0.5, iz * r), "basis": Basis.IDENTITY,
						"size": Vector3(r * 2.0, size.y, r * 2.0), "shape": "drum", "shade": 0})
	return out


static func _piece_body(cargo_type: String, p: Dictionary, piece_mass: float) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.collision_layer = Contracts.LAYER_CARGO
	body.collision_mask = Contracts.LAYER_WORLD | Contracts.LAYER_FORKLIFT | Contracts.LAYER_FORKS \
		| Contracts.LAYER_CARGO | Contracts.LAYER_DRIVE | Contracts.LAYER_BUILDING | Contracts.LAYER_NPC
	body.mass = piece_mass
	var pm := PhysicsMaterial.new()
	pm.friction = PIECE_FRICTION
	pm.bounce = 0.05
	body.physics_material_override = pm
	var size: Vector3 = p["size"]
	var cs := CollisionShape3D.new()
	var kit := PropBuilder.kit()
	if p["shape"] == "drum":
		var cyl := CylinderShape3D.new()
		cyl.radius = size.x * 0.5
		cyl.height = size.y
		cs.shape = cyl
		var d := Color(PropBuilder.color("drum"), Pallets.SURFACE_DRUM)
		var base := Vector3(0, -size.y * 0.5, 0)
		kit.cylinder(base, size.x * 0.5 - 0.01, size.y, d, 12)
		kit.cylinder(base + Vector3(0, size.y * 0.33, 0), size.x * 0.5, 0.03, d.darkened(0.2), 12)
		kit.cylinder(base + Vector3(0, size.y * 0.66, 0), size.x * 0.5, 0.03, d.darkened(0.2), 12)
	else:
		var box := BoxShape3D.new()
		box.size = size
		cs.shape = box
		var key := "sack" if cargo_type == "sacks" else "cardboard"
		var surface := Pallets.SURFACE_CANVAS if cargo_type == "sacks" else Pallets.SURFACE_CARDBOARD
		var c := Color(PropBuilder.color(key), surface)
		kit.box(Vector3.ZERO, size, c.darkened(0.08) if int(p["shade"]) == 1 else c)
	body.add_child(cs)
	kit.to_instance(body, "Visual").material_override = Pallets.PALLET_SURFACE
	return body


## 먼지 한 번 피어오름(CPUParticles3D, 끝나면 스스로 지운다).
class DustBurst:
	static func spawn(parent: Node, pos: Vector3, strength := 1.0) -> void:
		if parent == null or not parent.is_inside_tree():
			return
		var p := CPUParticles3D.new()
		p.name = "DustBurst"
		p.one_shot = true
		p.emitting = false
		p.amount = int(28 * strength)
		p.lifetime = 1.6
		p.explosiveness = 0.9
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		p.emission_sphere_radius = 0.5 * strength
		p.direction = Vector3.UP
		p.spread = 75.0
		p.initial_velocity_min = 0.6
		p.initial_velocity_max = 1.8 * strength
		p.gravity = Vector3(0, 0.15, 0)
		p.damping_min = 1.2
		p.damping_max = 2.0
		p.scale_amount_min = 0.5
		p.scale_amount_max = 1.2
		var curve := Curve.new()
		curve.add_point(Vector2(0, 0.4))
		curve.add_point(Vector2(0.3, 1.0))
		curve.add_point(Vector2(1, 1.6))
		p.scale_amount_curve = curve
		var grad := Gradient.new()
		grad.set_color(0, Color(0.62, 0.58, 0.52, 0.55))
		grad.set_color(1, Color(0.62, 0.58, 0.52, 0.0))
		p.color_ramp = grad
		var mesh := QuadMesh.new()
		mesh.size = Vector2(0.45, 0.45)
		var mat := StandardMaterial3D.new()
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		mat.vertex_color_use_as_albedo = true
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mesh.material = mat
		p.mesh = mesh
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(p)
		p.global_position = pos
		p.emitting = true
		p.finished.connect(p.queue_free)
