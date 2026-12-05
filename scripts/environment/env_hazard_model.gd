class_name EnvHazardModel
extends RefCounted
## A7 C파트 환경 사고 이벤트 판정 모델: E06 가공 고압선 근접 아크, E07 정전기 유증기 착화, E08 해무·분진 저시정.
## 입력은 리플레이 스냅샷의 forklift 객체(ReplayProbe.forklift_snapshot)와 틱뿐이다. 실시간 디렉터와
## 저장된 리플레이 재평가(evaluate_replay)가 같은 스냅샷을 같은 순서로 넣으므로 기록이 틱 단위로 일치한다.

const HZ := Contracts.PHYSICS_HZ
const SOURCE := "env"

## 이벤트 ID → hazard_started/hazard_resolved의 type.
const TYPES := {"E06": "power_line_arc", "E07": "static_ignition", "E08": "low_visibility"}
## 통합 담당에게 제안하는 rules.json 규칙 번호(인계 문서 참고). 판정 모델 자체는 점수를 매기지 않는다.
const RULE_IDS := {"E06": "R11", "E07": "R12", "E08": "R13"}
const TITLES := {"E06": "고압선 접근", "E07": "정전기 착화 위험", "E08": "저시정 운행"}

## check_id → [judgment_type, severity, scored, 한국어 설명]. judgment_type "record"는 감점 없는 상태 기록이다.
const CHECKS := {
	"power_line_approach": ["passive", "warn", true, "마스트나 화물이 고압선 접근 한계 안으로 들어갔습니다."],
	"power_line_arc": ["active", "critical", true, "마스트가 고압선에 근접해 아크 방전이 발생했습니다."],
	"grounding_done": ["record", "info", false, "접지 지점에서 차량을 접지했습니다."],
	"ungrounded_vapor_entry": ["passive", "warn", true, "접지하지 않은 차량으로 유증기 구역에 들어갔습니다."],
	"vapor_ignition": ["active", "critical", true, "정전기 방전으로 유증기가 착화했습니다."],
	"visibility_limited": ["record", "info", false, "가시거리가 3 m 이하로 떨어졌습니다."],
	"low_visibility_stop": ["record", "info", false, "가시거리 제한 후 차량을 안전하게 정지했습니다."],
	"low_visibility_driving": ["active", "warn", true, "가시거리 제한 구간에서 정지하지 않고 계속 주행했습니다."],
	"visibility_restored": ["record", "info", false, "가시거리가 회복됐습니다."],
}

## 기본 배치(야드 동서 주행로를 가로지르는 전선, 트럭 베이 동쪽 드럼 구역)는 B 담당 맵 배치가 정해지면 params로 바꾼다.
## 기본값. 시나리오 params가 덮어쓰고, hazard_started에는 병합된 전체 값이 실려 리플레이 재평가에 쓰인다.
## 높이는 실차 리그 도달 높이(정지 마스트 약 2.2 m, 최대 약 2.95 m)에 맞춘 게임 값이다. 실제 22.9 kV 접근 한계는 3 m다.
const DEFAULTS := {
	"E06": {
		"target_id": "hv_line_01",
		"lines": [[[30.0, 3.2, 13.0], [30.0, 3.2, 26.5]]],
		"energized": true,
		"warn_m": 0.8,
		"arc_m": 0.35,
		"near_m": 4.0,
		"exit_m": 7.0,
		"timeout_s": 120.0,
		"message": "야드 상공에 고압선이 있습니다. 마스트와 포크를 내리고 통과하세요.",
	},
	"E07": {
		"target_id": "drum_vapor_01",
		"vapor_center": [47.0, 0.0, 34.5],
		"vapor_radius": 3.0,
		"ground_post": [42.0, 0.0, 34.5],
		"ground_radius": 1.6,
		"ground_hold_s": 2.0,
		"charge_per_m": 1.0,
		"load_charge_mult": 1.5,
		"charge_decay_per_s": 0.05,
		"max_charge": 30.0,
		"start_charge": 20.0,
		"safe_charge": 8.0,
		"ignite_charge": 15.0,
		"ignite_dwell_s": 0.5,
		"exit_margin_m": 3.0,
		"timeout_s": 150.0,
		"message": "드럼 보관 구역에서 용제가 새고 있습니다. 접지 지점에서 차량을 접지한 뒤 진입하세요.",
	},
	"E08": {
		"target_id": "weather_fog_01",
		"kind": "sea_fog",
		"zone_center": [0.0, 0.0, 0.0],
		"zone_radius": 0.0,
		"start_visibility_m": 60.0,
		"min_visibility_m": 2.0,
		"limit_m": 3.0,
		"worsen_s": 18.0,
		"hold_s": 40.0,
		"clear_s": 15.0,
		"response_s": 3.0,
		"stop_kmh": 0.3,
		"crawl_kmh": 3.0,
		"timeout_s": 120.0,
		"message": "해무가 짙어지고 있습니다. 가시거리가 확보되지 않으면 정지하세요.",
	},
}

## 마스트 최상단 추정(차량 자세 데이터 A→C 인계 전 대체값). forklift 객체에 mast_top(월드 좌표)이 있으면 그 값을 쓴다.
const MAST_FORWARD_M := 0.3
const MAST_STATIC_TOP_M := 2.2
const MAST_RISE_RATIO := 0.5
const CARRIAGE_TOP_M := 1.0
const LOAD_FORWARD_M := 0.9
const LOAD_TOP_M := 1.0

var event_id := ""
var hazard_id := ""
var type := ""
var params: Dictionary = {}
var start_tick := 0
var done := false
var outcome := ""
var end_tick := -1
var end_cause := ""
## finish()로 바깥에서 끝냈는지(시프트 종료 등). 재평가는 이 경우에만 기록된 해소 틱을 따른다.
var external_end := false
var records: Array[Dictionary] = []
var _s: Dictionary = {}


static func create(spec: Dictionary, tick: int) -> EnvHazardModel:
	var event := str(spec.get("event_id", ""))
	if not TYPES.has(event):
		return null
	var model := EnvHazardModel.new()
	model.event_id = event
	model.hazard_id = str(spec.get("id", event.to_lower()))
	model.type = TYPES[event]
	model.params = DEFAULTS[event].duplicate(true)
	model.params.merge(spec.get("params", {}), true)
	model.start_tick = tick
	model._s = {"last_tick": tick, "first": true}
	if event == "E07":
		model._s["charge"] = float(model.params["start_charge"])
	return model


## hazard_started 페이로드. env_event_id와 병합된 params가 재평가의 입력이 된다.
func start_payload() -> Dictionary:
	return {"id": hazard_id, "type": type, "env_event_id": event_id, "source": SOURCE,
		"params": params.duplicate(true), "env_tick": start_tick,
		"meta": {"message": params.get("message", ""), "event_id": event_id, "target_id": params["target_id"]}}


## hazard_resolved 페이로드.
func resolve_payload() -> Dictionary:
	return {"id": hazard_id, "type": type, "env_event_id": event_id, "source": SOURCE, "outcome": outcome,
		"cause": end_cause, "external": external_end, "env_tick": end_tick, "response_time": float(end_tick - start_tick) / HZ,
		"records": records.duplicate(true), "meta": {"event_id": event_id, "target_id": params["target_id"]}}


## 스냅샷 1개를 반영한다. 새로 생긴 기록만 돌려준다.
func step(tick: int, forklift: Dictionary) -> Array[Dictionary]:
	var before := records.size()
	if done or tick < start_tick or forklift.is_empty():
		return []
	var dt := maxi(0, tick - int(_s["last_tick"]))
	match event_id:
		"E06": _step_power_line(tick, forklift)
		"E07": _step_static(tick, forklift, dt)
		"E08": _step_visibility(tick, forklift, dt)
	_s["last_tick"] = tick
	_s["first"] = false
	if not done and tick - start_tick >= _ticks(float(params["timeout_s"])):
		_end(tick, _default_outcome(), "timeout")
	return records.slice(before)


## 외부 종료(시프트 종료 등). 이미 끝났으면 아무것도 하지 않는다.
func finish(tick: int, cause := "stopped") -> void:
	if not done:
		_end(tick, _default_outcome(), cause)
		external_end = true


## E08 가시거리(m). 경과 초의 결정적 함수라 시각 효과와 판정이 같은 곡선을 쓴다.
func visibility_at(elapsed_s: float) -> float:
	var start := float(params.get("start_visibility_m", 60.0))
	var low := float(params.get("min_visibility_m", 2.0))
	var worsen := maxf(0.01, float(params.get("worsen_s", 18.0)))
	var hold := float(params.get("hold_s", 40.0))
	var clear := maxf(0.01, float(params.get("clear_s", 15.0)))
	if elapsed_s <= 0.0:
		return start
	if elapsed_s < worsen:
		return start * pow(low / start, elapsed_s / worsen)
	if elapsed_s < worsen + hold:
		return low
	var back := minf(1.0, (elapsed_s - worsen - hold) / clear)
	return low * pow(start / low, back)


# --- E06 고압선 ---------------------------------------------------------------

func _step_power_line(tick: int, f: Dictionary) -> void:
	var best := INF
	var part := ""
	var contact := Vector3.ZERO
	for point: Dictionary in top_points(f):
		for line: Array in params["lines"]:
			var a := _vec(line[0])
			var b := _vec(line[1])
			var near := Geometry3D.get_closest_point_to_segment(point["pos"], a, b)
			var d: float = (point["pos"] as Vector3).distance_to(near)
			if d < best:
				best = d
				part = point["part"]
				contact = near
	var pos := _vec(f.get("pos", []))
	var horizontal := INF
	for line: Array in params["lines"]:
		horizontal = minf(horizontal, _segment_distance_2d(pos, _vec(line[0]), _vec(line[1])))
	_s["nearest"] = minf(float(_s.get("nearest", INF)), best)
	var evidence := {"clearance_m": snappedf(best, 0.001), "part": part, "speed_kmh": f.get("speed_kmh", 0.0),
		"lift": f.get("lift", 0.0), "fork_tip_height": f.get("fork_tip_height", 0.0)}
	if bool(params["energized"]) and best <= float(params["arc_m"]):
		_add(tick, "power_line_arc", part + "_clearance", evidence, _coords(contact))
		_end(tick, "collided", "arc")
		return
	if best <= float(params["warn_m"]) and not _s.get("warned", false):
		_s["warned"] = true
		_add(tick, "power_line_approach", part + "_clearance", evidence, _coords(contact))
	if horizontal <= float(params["near_m"]):
		_s["near"] = true
	elif _s.get("near", false) and horizontal > float(params["exit_m"]):
		_end(tick, _default_outcome(), "passed")


## 마스트 최상단과 화물(또는 캐리지) 최상단의 월드 위치.
static func top_points(f: Dictionary) -> Array[Dictionary]:
	var pos := _vec(f.get("pos", []))
	var rot: Array = f.get("rot", [0, 0, 0, 1])
	var basis := Basis(Quaternion(float(rot[0]), float(rot[1]), float(rot[2]), float(rot[3])).normalized())
	var up := basis.y.normalized()
	var forward := basis.z.normalized()
	var fork_h := maxf(0.0, float(f.get("fork_tip_height", pos.y)) - pos.y)
	var points: Array[Dictionary] = []
	if f.get("mast_top") is Array and (f["mast_top"] as Array).size() >= 3:
		points.append({"part": "mast", "pos": _vec(f["mast_top"])})
	else:
		var mast_h := MAST_STATIC_TOP_M + MAST_RISE_RATIO * fork_h
		points.append({"part": "mast", "pos": pos + forward * MAST_FORWARD_M + up * mast_h})
	var flags: Dictionary = f.get("flags", {})
	var load_h := fork_h + (LOAD_TOP_M if flags.get("load_attached", false) else CARRIAGE_TOP_M)
	points.append({"part": "load" if flags.get("load_attached", false) else "carriage",
		"pos": pos + forward * LOAD_FORWARD_M + up * load_h})
	return points


# --- E07 정전기 착화 -----------------------------------------------------------

func _step_static(tick: int, f: Dictionary, dt: int) -> void:
	var pos := _vec(f.get("pos", []))
	var flags: Dictionary = f.get("flags", {})
	var speed := absf(float(f.get("speed_kmh", 0.0)))
	var charge := float(_s["charge"])
	if not _s["first"]:
		var moved := _flat(pos).distance_to(_flat(_s["last_pos"]))
		var mult := float(params["load_charge_mult"]) if flags.get("load_attached", false) else 1.0
		charge += moved * float(params["charge_per_m"]) * mult
		charge -= float(params["charge_decay_per_s"]) * float(dt) / HZ
	_s["last_pos"] = pos
	var post := _vec(params["ground_post"])
	var at_post := _flat(pos).distance_to(_flat(post)) <= float(params["ground_radius"])
	if at_post and speed <= 0.3 and flags.get("parking_brake", false):
		_s["ground_ticks"] = int(_s.get("ground_ticks", 0)) + dt
		if int(_s["ground_ticks"]) >= _ticks(float(params["ground_hold_s"])) and charge > 0.0:
			charge = 0.0
			if not _s.get("grounded", false):
				_s["grounded"] = true
				_add(tick, "grounding_done", "grounding_post", {"post": params["ground_post"]}, _coords(post))
	else:
		_s["ground_ticks"] = 0
	charge = clampf(charge, 0.0, float(params["max_charge"]))
	_s["charge"] = charge
	var center := _vec(params["vapor_center"])
	var distance := _flat(pos).distance_to(_flat(center))
	var inside := distance <= float(params["vapor_radius"])
	var evidence := {"charge": snappedf(charge, 0.01), "grounded": _s.get("grounded", false),
		"distance_m": snappedf(distance, 0.001), "speed_kmh": f.get("speed_kmh", 0.0)}
	if inside and not _s.get("entered", false):
		_s["entered"] = true
		if charge > float(params["safe_charge"]):
			_s["violated"] = true
			_add(tick, "ungrounded_vapor_entry", "ungrounded" if not _s.get("grounded", false) else "recharged",
				evidence, _coords(pos))
	if inside and charge >= float(params["ignite_charge"]):
		_s["ignite_ticks"] = int(_s.get("ignite_ticks", 0)) + dt
		if int(_s["ignite_ticks"]) >= _ticks(float(params["ignite_dwell_s"])):
			_add(tick, "vapor_ignition", "static_discharge", evidence, _coords(pos))
			_end(tick, "collided", "ignition")
			return
	else:
		_s["ignite_ticks"] = 0
	if _s.get("entered", false) and distance > float(params["vapor_radius"]) + float(params["exit_margin_m"]):
		_end(tick, _default_outcome(), "passed")


## 현재 정전기 대전량(시각·HUD용).
func charge() -> float:
	return float(_s.get("charge", 0.0))


# --- E08 저시정 ---------------------------------------------------------------

func _step_visibility(tick: int, f: Dictionary, dt: int) -> void:
	var elapsed := float(tick - start_tick) / HZ
	var vis := visibility_at(elapsed)
	var limit := float(params["limit_m"])
	var pos := _vec(f.get("pos", []))
	var radius := float(params["zone_radius"])
	var in_zone := radius <= 0.0 or _flat(pos).distance_to(_flat(_vec(params["zone_center"]))) <= radius
	var speed := absf(float(f.get("speed_kmh", 0.0)))
	var limited := vis <= limit
	var evidence := {"visibility_m": snappedf(vis, 0.01), "speed_kmh": f.get("speed_kmh", 0.0),
		"in_zone": in_zone, "headlamps": f.get("flags", {}).get("headlamps", false)}
	if limited and not _s.get("limited", false):
		_s["limited"] = true
		_s["limit_tick"] = tick
		_add(tick, "visibility_limited", str(params["kind"]), evidence, _coords(pos))
	if _s.get("limited", false) and not limited and not _s.get("restored", false):
		_s["restored"] = true
		_add(tick, "visibility_restored", str(params["kind"]), evidence, _coords(pos))
		_end(tick, _default_outcome(), "restored")
		return
	if not limited:
		return
	if not in_zone:
		_s.erase("zone_tick")
		return
	_s["exposed"] = true
	if not _s.has("zone_tick"):
		_s["zone_tick"] = tick
	var since := tick - maxi(int(_s["limit_tick"]), int(_s["zone_tick"]))
	if speed <= float(params["stop_kmh"]):
		if not _s.get("stopped", false) and not _s.get("violated", false):
			_s["stopped"] = true
			evidence["response_s"] = snappedf(float(tick - int(_s["limit_tick"])) / HZ, 0.001)
			_add(tick, "low_visibility_stop", "stopped", evidence, _coords(pos))
	elif speed > float(params["crawl_kmh"]) and since >= _ticks(float(params["response_s"])) \
			and not _s.get("violated", false):
		_s["violated"] = true
		evidence["since_limit_s"] = snappedf(float(since) / HZ, 0.001)
		_add(tick, "low_visibility_driving", "continued_driving", evidence, _coords(pos))


# --- 공통 --------------------------------------------------------------------

func _default_outcome() -> String:
	match event_id:
		"E06":
			return "ignored" if _s.get("warned", false) else "avoided"
		"E07":
			return "ignored" if _s.get("violated", false) else "avoided"
		"E08":
			if _s.get("violated", false):
				return "ignored"
			return "stopped" if _s.get("stopped", false) else "avoided"
	return "avoided"


func _add(tick: int, check_id: String, cause: String, evidence: Dictionary, pos: Array) -> void:
	var check: Array = CHECKS[check_id]
	var target := str(params["target_id"])
	records.append({
		"source": SOURCE, "event_id": event_id, "hazard_id": hazard_id, "type": type,
		"rule_id": RULE_IDS[event_id], "title": TITLES[event_id], "check_id": check_id,
		"judgment_type": check[0], "severity": check[1], "scored": check[2], "detail": check[3],
		"env_tick": tick, "target_id": target, "cause": cause, "outcome": check_id, "pos": pos,
		"evidence": evidence.duplicate(true),
		"incident": {"tick": tick, "target_id": target, "cause": cause, "outcome": check_id},
	})


func _end(tick: int, result: String, cause: String) -> void:
	done = true
	outcome = result
	end_tick = tick
	end_cause = cause


## 저장된 리플레이를 다시 평가한다. hazard_started(env_event_id) 이후 스냅샷을 그대로 넣는다.
## 반환: {"records": [...], "resolutions": [{hazard_id, event_id, outcome, cause, env_tick}]}
static func evaluate_replay(replay: Dictionary) -> Dictionary:
	var events: Array = replay.get("events", [])
	var models: Array[EnvHazardModel] = []
	var ends: Dictionary = {}
	var starts: Array = []
	for event: Dictionary in events:
		if not event.has("env_event_id"):
			continue
		match str(event.get("signal", "")):
			"hazard_started":
				starts.append(event)
			"hazard_resolved":
				if bool(event.get("external", false)):
					ends[str(event.get("id", ""))] = int(event.get("tick", 0))
	var next := 0
	var records: Array[Dictionary] = []
	for snapshot: Dictionary in replay.get("snapshots", []):
		var tick := int(snapshot.get("tick", 0))
		while next < starts.size() and int(starts[next].get("tick", 0)) <= tick:
			var start: Dictionary = starts[next]
			var model := create({"id": start.get("id", ""), "event_id": start["env_event_id"],
				"params": start.get("params", {})}, int(start.get("tick", 0)))
			if model:
				models.append(model)
			next += 1
		for model in models:
			if not model.done and ends.has(model.hazard_id) and ends[model.hazard_id] <= tick:
				model.finish(ends[model.hazard_id])
			records.append_array(model.step(tick, snapshot.get("forklift", {})))
	var resolutions: Array[Dictionary] = []
	for model in models:
		if not model.done:
			model.finish(int(ends.get(model.hazard_id, model._s["last_tick"])))
		resolutions.append({"hazard_id": model.hazard_id, "event_id": model.event_id, "outcome": model.outcome,
			"cause": model.end_cause, "env_tick": model.end_tick})
	return {"records": records, "resolutions": resolutions}


static func _ticks(seconds: float) -> int:
	return roundi(seconds * HZ)


static func _vec(a: Variant) -> Vector3:
	if a is Vector3:
		return a
	if a is Array and (a as Array).size() >= 3:
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return Vector3.ZERO


static func _flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)


static func _coords(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]


static func _segment_distance_2d(p: Vector3, a: Vector3, b: Vector3) -> float:
	var q := Geometry2D.get_closest_point_to_segment(_flat(p), _flat(a), _flat(b))
	return q.distance_to(_flat(p))
