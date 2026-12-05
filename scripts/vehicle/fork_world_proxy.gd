extends RefCounted
## 포크·운반 화물의 지형 충돌. ForkBody(AnimatableBody3D)는 화물·NPC를 밀기만 하고 정적 지형(트럭·벽·랙)과는
## 반응하지 않아 포크와 들고 있는 화물이 벽을 뚫고 지나갔다. 같은 모양을 차체 RigidBody3D의 충돌체로 복제해
## 지형이 차체를 실제로 밀어내게 한다(차체의 기존 충돌 마스크·충돌 이벤트를 그대로 쓴다).
## - 차체 관성은 원래 차체 충돌체 기준 값으로 고정해 프록시가 핸들링을 바꾸지 않게 한다.
## - 차체 바닥면에서 CLEAR_Y 아래 부분은 잘라 낸다. 포크를 내린 채 달려도 도크 연결판 턱·바닥 이음매에
##   걸리지 않게 하고, 그 위(트럭 적재함·벽·랙 빔)는 막는다.

const CLEAR_Y := 0.12  # 차체 로컬 y(원점이 노면보다 약 3 cm 아래) → 노면 위 약 9 cm
const LOAD_INSET := 0.01  # 화물 상자 면마다 줄이는 양(내려놓기 직전 지지면과 겹쳐 튀지 않게)
const MIN_THICK := 0.01
const MAX_INERTIA_TRIES := 600
const PLACE_EPS_M := 0.001
const PLACE_EPS_ROT := 0.001

var body: RigidBody3D
## 각 항목: {cs, base(원래 상자 크기), src(포크 원본 CollisionShape3D|null), rel(화물 루트 기준), top(bool)}
var _fork: Array[Dictionary] = []
var _load: Array[Dictionary] = []
var _load_id := 0
var _top_id := 0
var _inertia_per_kg := Vector3.ZERO
var _inertia_tries := 0
var _built := false
var _active := true


func setup(vehicle: RigidBody3D, fork_shapes: Array) -> void:
	clear()
	body = vehicle
	for e in fork_shapes:
		var src: CollisionShape3D = e[0]
		var n := String(src.name)
		if not (n.begins_with("Col_Fork") or n.begins_with("Col_Shank")):
			continue
		var size := (src.shape as BoxShape3D).size
		_fork.append(_entry("Proxy_" + n, size, {"src": src}))


func clear() -> void:
	for e in _fork + _load:
		_free(e)
	_fork.clear()
	_load.clear()
	_load_id = 0
	_top_id = 0


## 매 물리 틱(적재·다단 갱신 후). load_xf/top_xf: 이번 틱 화물의 전역 변환. 화물이 없으면 null.
## active=false(바퀴가 지지를 잃음·전도 중)면 모두 끈다: 앞바퀴가 틈에 빠지거나 넘어질 때 포크가 받쳐 버티지 않게.
func sync(pallet: RigidBody3D, load_xf: Transform3D, top: RigidBody3D, top_xf: Transform3D, active := true) -> void:
	if body == null or not body.is_inside_tree():
		return
	if not _lock_inertia():
		return
	var inv := body.global_transform.affine_inverse()
	_active = active
	for e in _fork:
		_place(e, (e["src"] as CollisionShape3D).transform)
	var pid := pallet.get_instance_id() if pallet != null else 0
	var tid := top.get_instance_id() if top != null else 0
	if pid != _load_id or tid != _top_id:
		_rebuild_load(pallet, top)
	for e in _load:
		_place(e, inv * (top_xf if e["top"] else load_xf) * (e["rel"] as Transform3D))
	var want := _inertia_per_kg * body.mass
	if not body.inertia.is_equal_approx(want):
		body.inertia = want


func _rebuild_load(pallet: RigidBody3D, top: RigidBody3D) -> void:
	for e in _load:
		_free(e)
	_load.clear()
	_load_id = pallet.get_instance_id() if pallet != null else 0
	_top_id = top.get_instance_id() if top != null else 0
	if pallet != null:
		_copy_shapes(pallet, false)
	if top != null:
		_copy_shapes(top, true)


func _copy_shapes(src_body: RigidBody3D, is_top: bool) -> void:
	for c in src_body.get_children():
		var cs := c as CollisionShape3D
		if cs == null or cs.disabled or not (cs.shape is BoxShape3D):
			continue
		var size := ((cs.shape as BoxShape3D).size - Vector3.ONE * (LOAD_INSET * 2.0)).max(Vector3.ONE * MIN_THICK)
		_load.append(_entry("Proxy_Load_" + String(cs.name), size, {"rel": cs.transform, "top": is_top}))


func _entry(node_name: String, size: Vector3, extra: Dictionary) -> Dictionary:
	var cs := CollisionShape3D.new()
	cs.name = node_name
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	cs.disabled = true  # 첫 _place에서 켠다(관성을 읽기 전에는 꺼 둔다)
	body.add_child(cs)
	var e := {"cs": cs, "base": size, "on": false}
	e.merge(extra)
	return e


func _free(e: Dictionary) -> void:
	var cs: CollisionShape3D = e["cs"]
	if is_instance_valid(cs):
		if cs.get_parent():
			cs.get_parent().remove_child(cs)
		cs.queue_free()


## 바닥 여유선 아래를 잘라 낸 상자로 놓는다. 충돌체 변환·크기를 바꿀 때마다 Jolt가 차체 모양을 다시 만들므로
## 전역→로컬 계산의 부동소수 잡음으로는 갱신하지 않는다.
func _place(e: Dictionary, xf: Transform3D) -> void:
	var cs: CollisionShape3D = e["cs"]
	var base: Vector3 = e["base"]
	var b := xf.basis
	var ext_y := absf(b.x.y) * base.x * 0.5 + absf(b.y.y) * base.y * 0.5 + absf(b.z.y) * base.z * 0.5
	var size := base
	var on := _active and xf.origin.y + ext_y > CLEAR_Y + MIN_THICK
	var bottom := xf.origin.y - ext_y
	if on and bottom < CLEAR_Y:
		var up := absf(b.y.y)
		if up < 0.5:
			on = false  # 크게 기운 상자(전도 중)는 자르지 않고 끈다
		else:
			var cut := minf((CLEAR_Y - bottom) / up, base.y - MIN_THICK)
			size.y = base.y - cut
			xf.origin += b.y * (cut * 0.5 * signf(b.y.y))
	if on != e["on"]:
		e["on"] = on
		cs.disabled = not on
	if not on:
		return
	var box := cs.shape as BoxShape3D
	if absf(box.size.y - size.y) > PLACE_EPS_M:
		box.size = size
	var cur := cs.transform
	if cur.origin.distance_squared_to(xf.origin) < PLACE_EPS_M * PLACE_EPS_M \
			and (cur.basis.x - b.x).length_squared() < PLACE_EPS_ROT * PLACE_EPS_ROT \
			and (cur.basis.y - b.y).length_squared() < PLACE_EPS_ROT * PLACE_EPS_ROT:
		return
	cs.transform = xf


## 프록시를 켜기 전 원래 충돌체로 계산된 관성을 읽어 kg당 값으로 고정한다(질량은 적재에 따라 바뀐다).
func _lock_inertia() -> bool:
	if _built:
		return true
	if body.inertia != Vector3.ZERO:
		_inertia_per_kg = body.inertia / body.mass
	else:
		var st := PhysicsServer3D.body_get_direct_state(body.get_rid())
		var inv_i := st.inverse_inertia if st != null else Vector3.ZERO
		if inv_i.x > 0.0 and inv_i.y > 0.0 and inv_i.z > 0.0:
			_inertia_per_kg = Vector3(1.0 / inv_i.x, 1.0 / inv_i.y, 1.0 / inv_i.z) / body.mass
		else:
			_inertia_tries += 1
			if _inertia_tries < MAX_INERTIA_TRIES:
				return false
			_inertia_per_kg = _box_inertia_per_kg()
	_built = true
	return true


## 대체값: 차체 기본 충돌체(Col_*)를 균일 밀도 상자로 보고 무게중심 기준 관성을 구한다.
func _box_inertia_per_kg() -> Vector3:
	var boxes := []
	var vol := 0.0
	for c in body.get_children():
		var cs := c as CollisionShape3D
		if cs == null or not (cs.shape is BoxShape3D) or String(cs.name).begins_with("Proxy_"):
			continue
		var s := (cs.shape as BoxShape3D).size
		boxes.append([s, cs.position])
		vol += s.x * s.y * s.z
	if vol <= 0.0:
		return Vector3(1.0, 1.2, 0.6)
	var out := Vector3.ZERO
	for b in boxes:
		var s: Vector3 = b[0]
		var d: Vector3 = b[1] - body.center_of_mass
		var m := s.x * s.y * s.z / vol
		out += m * Vector3((s.y * s.y + s.z * s.z) / 12.0 + d.y * d.y + d.z * d.z,
			(s.x * s.x + s.z * s.z) / 12.0 + d.x * d.x + d.z * d.z,
			(s.x * s.x + s.y * s.y) / 12.0 + d.x * d.x + d.y * d.y)
	return out
