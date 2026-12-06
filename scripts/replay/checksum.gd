class_name ReplayChecksum
extends RefCounted
## 스냅샷 체크섬(A5-01, 전체 계획서 5.5). 키 정렬·양자화한 상태를 JSON으로 직렬화해 SHA-256 앞 8자리.
## 같은 상태면 실행·저장·읽기를 거쳐도 같은 값이 나오도록 숫자는 int/float 구분 없이 키 규칙으로 양자화한다.

const EMPTY_CHAIN := "00000000"
const HEX_LEN := 8

## 키 이름 → 양자화 규칙. 없는 키의 숫자는 비율(0.001) 규칙.
enum Rule { RATIO, POS, QUAT, ANGLE, INT, SKIP }
const RULES := {
	"pos": Rule.POS, "vel": Rule.POS, "ang_vel": Rule.POS, "linear_velocity": Rule.POS,
	"angular_velocity": Rule.POS, "wheel_travel": Rule.POS, "fork_tip_height": Rule.POS,
	"lateral_accel": Rule.POS, "distance": Rule.POS,
	"rot": Rule.QUAT,
	"steer_angle": Rule.ANGLE, "yaw": Rule.ANGLE, "heading": Rule.ANGLE,
	"tick": Rule.INT,
	"checksum": Rule.SKIP,
	"view": Rule.SKIP,  # 렌더링 카메라는 차량 물리 재검증 대상이 아니다.
	"harbor_traffic": Rule.SKIP,  # 부두의 연출 차량 위치를 재생용으로 기록한다.
}


static func compute(snapshot: Dictionary) -> String:
	var canon: Variant = canonical(snapshot)
	return _hash(JSON.stringify(canon, "", true))


static func chain(prev: String, current: String) -> String:
	return _hash(prev + current)


## 체크섬 배열을 처음부터 연결한 누적값.
static func chain_all(checksums: Array) -> String:
	var acc := EMPTY_CHAIN
	for c in checksums:
		acc = chain(acc, str(c))
	return acc


## 체크섬 계산용 정규형(디버그·필드 비교에도 사용).
static func canonical(snapshot: Dictionary) -> Dictionary:
	return _canon_dict(snapshot)


static func _canon_dict(d: Dictionary) -> Dictionary:
	var out := {}
	for k in d:
		var key := str(k)
		var rule: int = RULES.get(key, Rule.RATIO)
		if rule == Rule.SKIP:
			continue
		out[key] = _canon_value(rule, d[k])
	return out


static func _canon_value(rule: int, v: Variant) -> Variant:
	match typeof(v):
		TYPE_DICTIONARY:
			return _canon_dict(v)
		TYPE_ARRAY:
			return _canon_array(rule, v)
		TYPE_INT, TYPE_FLOAT:
			return _quant_number(rule, float(v))
		TYPE_BOOL:
			return v
		TYPE_VECTOR3:
			return Contracts.quantize_vec3(v)
		TYPE_QUATERNION:
			return Contracts.quantize_quat(v)
		TYPE_STRING_NAME:
			return String(v)
		TYPE_NIL:
			return null
		_:
			return str(v)


static func _canon_array(rule: int, a: Array) -> Array:
	if rule == Rule.QUAT and a.size() == 4 and _all_numbers(a):
		return Contracts.quantize_quat(Quaternion(float(a[0]), float(a[1]), float(a[2]), float(a[3])))
	var out: Array = []
	for item in a:
		out.append(_canon_value(rule, item))
	# NPC·화물처럼 id를 가진 객체 배열은 id 순서로(수집 순서와 무관하게).
	if not out.is_empty() and _all_have_id(out):
		out.sort_custom(func(p: Dictionary, q: Dictionary) -> bool: return str(p["id"]) < str(q["id"]))
	return out


static func _quant_number(rule: int, x: float) -> int:
	match rule:
		Rule.POS:
			return roundi(x / Contracts.QUANT_POS)
		Rule.INT:
			return roundi(x)
		Rule.ANGLE:
			return Contracts.quantize_angle(x)
	return roundi(x / Contracts.QUANT_RATIO)


static func _all_numbers(a: Array) -> bool:
	for x in a:
		if typeof(x) != TYPE_INT and typeof(x) != TYPE_FLOAT:
			return false
	return true


static func _all_have_id(a: Array) -> bool:
	for x in a:
		if typeof(x) != TYPE_DICTIONARY or not (x as Dictionary).has("id"):
			return false
	return true


static func _hash(text: String) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(text.to_utf8_buffer())
	return ctx.finish().hex_encode().substr(0, HEX_LEN)


## 두 스냅샷의 정규형 차이(재시뮬레이션 불일치 보고용). "forklift.pos" → {a, b} 형태.
static func field_diffs(a: Dictionary, b: Dictionary) -> Dictionary:
	var out := {}
	_diff_into(out, "", canonical(a), canonical(b))
	return out


static func _diff_into(out: Dictionary, prefix: String, a: Variant, b: Variant) -> void:
	if typeof(a) == TYPE_DICTIONARY and typeof(b) == TYPE_DICTIONARY:
		var keys := {}
		for k in (a as Dictionary).keys():
			keys[k] = true
		for k in (b as Dictionary).keys():
			keys[k] = true
		for k in keys.keys():
			_diff_into(out, (prefix + "." + str(k)) if prefix != "" else str(k), (a as Dictionary).get(k), (b as Dictionary).get(k))
		return
	if typeof(a) == TYPE_ARRAY and typeof(b) == TYPE_ARRAY and (a as Array).size() == (b as Array).size() \
			and not (a as Array).is_empty() and typeof((a as Array)[0]) == TYPE_DICTIONARY:
		for i in (a as Array).size():
			_diff_into(out, "%s[%d]" % [prefix, i], (a as Array)[i], (b as Array)[i])
		return
	if a != b:
		out[prefix] = {"recorded": a, "current": b}
