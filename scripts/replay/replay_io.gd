class_name ReplayIO
extends RefCounted
## 리플레이 파일 IO(A5-02·03, 스키마 inno-forklift-replay-v1). 임시 파일에 쓰고 rename,
## 32 MiB 제한·스키마 검사·한국어 오류 메시지, 헤더만 빠르게 읽기, 입력 델타 인코딩.
## 패턴 참고: Excavator-Simulation/site-prototype/scripts/training/replay_data.gd, demo_recorder.gd

const MAX_FILE_BYTES := 32 * 1024 * 1024
const REPLAY_DIR := "user://replays"
const MAX_KEEP := 20
## 파일 맨 앞 두 줄은 schema, header 고정(read_header가 앞부분만 읽는다).
const ORDERED_KEYS := ["schema", "header", "inputs", "snapshots", "events", "chain_checksum"]
const REQUIRED_HEADER := ["map_id", "scenario_id", "difficulty", "seed", "physics_hz", "snapshot_hz"]

var error := ""


## data를 path에 원자적으로 쓴다. 키 순서: ORDERED_KEYS, 나머지는 뒤에.
func write(path: String, data: Dictionary) -> Error:
	error = ""
	var lines: PackedStringArray = []
	var keys: Array = []
	for k in ORDERED_KEYS:
		if data.has(k):
			keys.append(k)
	for k in data.keys():
		if not (str(k) in ORDERED_KEYS):
			keys.append(str(k))
	for k in keys:
		lines.append("%s:%s" % [JSON.stringify(str(k)), JSON.stringify(json_safe(data[k]), "", false)])
	var text := "{" + ",\n".join(lines) + "}\n"
	if text.length() > MAX_FILE_BYTES:
		error = "리플레이가 32 MiB를 넘어 저장할 수 없습니다."
		return ERR_FILE_CANT_WRITE
	var dir := path.get_base_dir()
	if dir != "" and not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var tmp := path + ".tmp"
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		error = "리플레이 파일을 만들 수 없습니다(%s)." % error_string(FileAccess.get_open_error())
		return FileAccess.get_open_error()
	file.store_string(text)
	file.close()
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	var err := DirAccess.rename_absolute(tmp, path)
	if err != OK:
		error = "리플레이 파일 이름을 바꿀 수 없습니다."
	return err


## 전체 읽기 + 검사. 실패 시 {}와 error(한국어).
func read(path: String) -> Dictionary:
	error = ""
	if not FileAccess.file_exists(path):
		error = "리플레이 파일이 없습니다."
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		error = "리플레이 파일을 열 수 없습니다."
		return {}
	if file.get_length() > MAX_FILE_BYTES:
		error = "리플레이 파일이 32 MiB를 초과합니다."
		return {}
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or typeof(json.data) != TYPE_DICTIONARY:
		error = "리플레이 JSON을 읽을 수 없습니다(파일이 손상되었을 수 있습니다)."
		return {}
	var data: Dictionary = json.data
	if not validate(data):
		return {}
	return data


## 구조 검사. 실패하면 error를 채우고 false.
func validate(data: Dictionary) -> bool:
	error = ""
	if data.get("schema") != Contracts.REPLAY_SCHEMA:
		error = "지원하지 않는 리플레이 형식입니다(%s 필요)." % Contracts.REPLAY_SCHEMA
		return false
	var header: Variant = data.get("header")
	if typeof(header) != TYPE_DICTIONARY:
		error = "리플레이 헤더가 없습니다."
		return false
	for k in REQUIRED_HEADER:
		if not (header as Dictionary).has(k):
			error = "리플레이 헤더에 '%s' 항목이 없습니다." % k
			return false
	for k in ["inputs", "snapshots", "events"]:
		if typeof(data.get(k)) != TYPE_ARRAY:
			error = "리플레이의 '%s' 데이터가 올바르지 않습니다." % k
			return false
	var last := -1
	for s in data["snapshots"]:
		if typeof(s) != TYPE_DICTIONARY or typeof((s as Dictionary).get("tick")) not in [TYPE_INT, TYPE_FLOAT] \
				or typeof((s as Dictionary).get("forklift")) != TYPE_DICTIONARY:
			error = "리플레이 스냅샷 데이터가 올바르지 않습니다."
			return false
		var t := int(s["tick"])
		if t <= last:
			error = "리플레이 스냅샷 순서가 올바르지 않습니다."
			return false
		last = t
	last = -1
	for i in data["inputs"]:
		if typeof(i) != TYPE_DICTIONARY or typeof((i as Dictionary).get("tick")) not in [TYPE_INT, TYPE_FLOAT] \
				or typeof((i as Dictionary).get("in")) != TYPE_DICTIONARY or int(i["tick"]) < last or int(i["tick"]) < 0:
			error = "리플레이 입력 데이터가 올바르지 않습니다."
			return false
		last = int(i["tick"])
	var chain := ReplayChecksum.EMPTY_CHAIN
	for snapshot in data["snapshots"]:
		if not data.has("chain_checksum") and not snapshot.has("checksum"):
			continue
		var checksum := ReplayChecksum.compute(snapshot)
		if checksum != snapshot.get("checksum"):
			error = "리플레이 스냅샷 체크섬이 일치하지 않습니다(%d틱)." % int(snapshot["tick"])
			return false
		chain = ReplayChecksum.chain(chain, checksum)
	if data.has("chain_checksum") and data["chain_checksum"] != chain:
		error = "리플레이 누적 체크섬이 일치하지 않습니다."
		return false
	return true


## 앞 두 줄(schema, header)만 읽는다. 목록 화면용. 실패 시 {}.
func read_header(path: String) -> Dictionary:
	error = ""
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		error = "리플레이 파일을 열 수 없습니다."
		return {}
	var first := file.get_line()
	var second := file.get_line()
	if not first.contains(JSON.stringify(Contracts.REPLAY_SCHEMA)) or not second.begins_with("\"header\":"):
		error = "리플레이 헤더를 읽을 수 없습니다."
		return {}
	var body := second.substr("\"header\":".length())
	if body.ends_with(","):
		body = body.left(-1)
	var json := JSON.new()
	var parsed: Variant = json.data if json.parse(body) == OK else null
	if typeof(parsed) != TYPE_DICTIONARY:
		error = "리플레이 헤더를 읽을 수 없습니다."
		return {}
	return parsed


## 저장된 리플레이 목록(최신 먼저): [{path, header}].
func list_replays(dir := REPLAY_DIR) -> Array:
	var out: Array = []
	var d := DirAccess.open(dir)
	if d == null:
		return out
	var names := d.get_files()
	names.sort()
	names.reverse()
	for n in names:
		if not n.ends_with(".json"):
			continue
		var p := dir.path_join(n)
		var h := read_header(p)
		if not h.is_empty():
			out.append({"path": p, "header": h})
	error = ""
	return out


static func read_report(path: String) -> Dictionary:
	var report_path := path.trim_suffix(".json") + ".report.json"
	if FileAccess.file_exists(report_path):
		var report: Variant = JSON.parse_string(FileAccess.get_file_as_string(report_path))
		if report is Dictionary and report.get("schema") == Contracts.REPORT_SCHEMA:
			return report
	return {}


## 녹화 파일을 이름(=시각) 순으로 keep개 남기고, 지운 녹화의 보고서·피드백도 정리한다.
static func prune(dir := REPLAY_DIR, keep := MAX_KEEP) -> int:
	var d := DirAccess.open(dir)
	if d == null:
		return 0
	var names: Array = []
	for n in d.get_files():
		if n.ends_with(".json") and not n.ends_with(".report.json") and not n.ends_with(".feedback.json"):
			names.append(n)
	names.sort()
	var removed := 0
	while names.size() > keep:
		var path := dir.path_join(names.pop_front())
		if DirAccess.remove_absolute(path) == OK:
			var base := path.trim_suffix(".json")
			for suffix: String in [".report.json", ".feedback.json"]:
				var sidecar: String = base + suffix
				if FileAccess.file_exists(sidecar):
					DirAccess.remove_absolute(sidecar)
			removed += 1
	return removed


## user://replays/YYYYMMDD_HHMMSS_<scenario>_<difficulty>.json
static func make_path(scenario_id: String, difficulty: String, dir := REPLAY_DIR) -> String:
	var dt := Time.get_datetime_dict_from_system()
	var stamp := "%04d%02d%02d_%02d%02d%02d" % [dt.year, dt.month, dt.day, dt.hour, dt.minute, dt.second]
	var safe := scenario_id.validate_filename().replace(" ", "_")
	var path := dir.path_join("%s_%s_%s.json" % [stamp, safe, difficulty])
	var sequence := 1
	while FileAccess.file_exists(path):
		path = dir.path_join("%s_%s_%s_%03d.json" % [stamp, safe, difficulty, sequence])
		sequence += 1
	return path


## 입력 프레임 배열(틱 = 인덱스 + start_tick) → 델타 [{tick, in}]. 첫 프레임은 전체, 이후 바뀐 키만.
static func encode_inputs(frames: Array, start_tick := 0) -> Array:
	var out: Array = []
	var prev: Contracts.InputState = null
	for i in frames.size():
		var cur: Contracts.InputState = frames[i]
		var delta := cur.diff(prev)
		if not delta.is_empty():
			out.append({"tick": start_tick + i, "in": delta})
		prev = cur
	return out


## 델타 → 틱별 완전한 입력 Dictionary(0..total_ticks-1). 기록 이전 틱은 기본 InputState.
static func decode_inputs(arr: Array, total_ticks: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var state := Contracts.InputState.new()
	var idx := 0
	for t in total_ticks:
		while idx < arr.size() and int(arr[idx]["tick"]) <= t:
			state.apply_dict(arr[idx]["in"])
			idx += 1
		out.append(state.to_dict())
	return out


## 특정 틱의 입력(델타 배열에서). 재생기 리그 자세용.
static func input_at(arr: Array, tick: int) -> Contracts.InputState:
	var state := Contracts.InputState.new()
	for e in arr:
		if int(e["tick"]) > tick:
			break
		state.apply_dict(e["in"])
	return state


## Vector3·Quaternion·Transform3D·StringName 등을 JSON 값으로(재귀).
static func json_safe(v: Variant) -> Variant:
	match typeof(v):
		TYPE_DICTIONARY:
			var d := {}
			for k in (v as Dictionary).keys():
				d[str(k)] = json_safe(v[k])
			return d
		TYPE_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_INT32_ARRAY, \
				TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_STRING_ARRAY:
			var a: Array = []
			for x in v:
				a.append(json_safe(x))
			return a
		TYPE_PACKED_VECTOR3_ARRAY:
			var pa: Array = []
			for x in v:
				pa.append([x.x, x.y, x.z])
			return pa
		TYPE_VECTOR3:
			return [v.x, v.y, v.z]
		TYPE_VECTOR2:
			return [v.x, v.y]
		TYPE_QUATERNION:
			return [v.x, v.y, v.z, v.w]
		TYPE_TRANSFORM3D:
			var q: Quaternion = (v as Transform3D).basis.get_rotation_quaternion()
			var o: Vector3 = (v as Transform3D).origin
			return {"pos": [o.x, o.y, o.z], "rot": [q.x, q.y, q.z, q.w]}
		TYPE_COLOR:
			return [v.r, v.g, v.b, v.a]
		TYPE_STRING_NAME, TYPE_NODE_PATH:
			return str(v)
		TYPE_OBJECT:
			if v == null:
				return null
			if v is Node:
				return str((v as Node).name)
			return str(v)
		TYPE_FLOAT:
			return v if is_finite(v) else 0.0
		_:
			return v
