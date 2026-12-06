extends Node

const ENDPOINT := "https://sim.audreaming.com/api/inputs"
const LOCAL_ENDPOINT := "http://127.0.0.1:8787/api/inputs"
const SAMPLE_INTERVAL := 0.2
const BATCH_SIZE := 100
const MAX_PENDING := 90
const MAX_LOCAL_AGE := 86400

var enabled := false
var _endpoint := ENDPOINT
var _prefs_path := "user://input_sharing.cfg"
var _queue_dir := "user://input_uploads"
var _installation := ""
var _scene_instance := 0
var _equipment := ""
var _session := ""
var _sequence := 0
var _elapsed := 0.0
var _samples: Array = []
var _client := HTTPRequest.new()
var _pending_path := ""
var _retry := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if "--telemetry-local" in OS.get_cmdline_user_args():
		_endpoint = LOCAL_ENDPOINT
		_prefs_path = "user://input_sharing_local.cfg"
		_queue_dir = "user://input_uploads_local"
	var prefs := ConfigFile.new()
	if prefs.load(_prefs_path) == OK:
		enabled = bool(prefs.get_value("sharing", "enabled", false))
		_installation = str(prefs.get_value("sharing", "installation", ""))
		enabled = enabled and _installation.length() == 32
	_client.timeout = 8.0
	add_child(_client)
	_client.request_completed.connect(_uploaded)
	SceneFlow.scene_changing.connect(_scene_changing)


func set_sharing(value: bool) -> bool:
	if value == enabled:
		return true
	var prefs := ConfigFile.new()
	if value:
		_installation = _new_id()
		prefs.set_value("sharing", "enabled", true)
		prefs.set_value("sharing", "installation", _installation)
		if prefs.save(_prefs_path) != OK:
			return false
		enabled = true
		return true
	enabled = false
	_installation = ""
	_client.cancel_request()
	_pending_path = ""
	_samples.clear()
	_scene_changing("")
	if DirAccess.dir_exists_absolute(_queue_dir):
		for file in DirAccess.get_files_at(_queue_dir):
			if file.ends_with(".json") or file.ends_with(".json.tmp"):
				DirAccess.remove_absolute(_queue_dir.path_join(file))
	prefs.set_value("sharing", "enabled", false)
	if prefs.save(_prefs_path) == OK:
		return true
	return DirAccess.remove_absolute(_prefs_path) == OK


func should_sample(equipment: String, delta: float) -> bool:
	if not enabled:
		return false
	var scene := get_tree().current_scene
	if scene == null:
		return false
	if equipment == "forklift" and scene.scene_file_path not in [SceneFlow.MAIN, SceneFlow.TUTORIAL]:
		return false
	if equipment == "excavator" and scene.scene_file_path != SceneFlow.EXCAVATOR:
		return false
	if _scene_instance != scene.get_instance_id():
		_scene_changing("")
		_scene_instance = scene.get_instance_id()
		_equipment = equipment
		_session = _new_id()
	_elapsed += delta
	if _elapsed < SAMPLE_INTERVAL:
		return false
	_elapsed = fmod(_elapsed, SAMPLE_INTERVAL)
	return true


func capture(values: Array) -> void:
	var normalized := PackedInt32Array()
	for value in values:
		normalized.append(roundi(clampf(float(value), -1.0, 1.0) * 100.0))
	_samples.append(Array(normalized))
	if _samples.size() >= BATCH_SIZE:
		_flush()


func _exit_tree() -> void:
	if enabled:
		_flush()


func _scene_changing(_path: String) -> void:
	if enabled:
		_flush()
	_scene_instance = 0
	_session = ""
	_equipment = ""
	_elapsed = 0.0
	_sequence = 0


func _flush() -> void:
	if _samples.is_empty():
		return
	var body := JSON.stringify({
		"version": 1, "consent": true, "installation": _installation, "session": _session,
		"equipment": _equipment, "sequence": _sequence, "samples": _samples,
	})
	DirAccess.make_dir_recursive_absolute(_queue_dir)
	var name := "%013d_%s_%06d.json" % [int(Time.get_unix_time_from_system() * 1000), _session, _sequence]
	var path := _queue_dir.path_join(name)
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file != null:
		var written := file.store_string(body)
		file.close()
		if written:
			DirAccess.rename_absolute(path + ".tmp", path)
		DirAccess.remove_absolute(path + ".tmp")
	_samples.clear()
	_sequence += 1
	_pending_files()


func _process(delta: float) -> void:
	if not enabled or not _pending_path.is_empty():
		return
	_retry -= delta
	if _retry > 0.0:
		return
	_retry = 2.0
	var files := _pending_files()
	if files.is_empty():
		return
	var path := _queue_dir.path_join(files[0])
	var body := FileAccess.get_file_as_string(path)
	var queued: Variant = JSON.parse_string(body) if not body.is_empty() else null
	if not queued is Dictionary or queued.get("installation") != _installation:
		DirAccess.remove_absolute(path)
		return
	if _client.request(_endpoint, ["Content-Type: application/json"], HTTPClient.METHOD_POST, body) == OK:
		_pending_path = path
	else:
		_retry = 15.0


func _pending_files() -> PackedStringArray:
	var files := PackedStringArray()
	if not DirAccess.dir_exists_absolute(_queue_dir):
		return files
	var cutoff := Time.get_unix_time_from_system() - MAX_LOCAL_AGE
	for name in DirAccess.get_files_at(_queue_dir):
		if not name.ends_with(".json"):
			continue
		var path := _queue_dir.path_join(name)
		if path != _pending_path and FileAccess.get_modified_time(path) < cutoff:
			DirAccess.remove_absolute(path)
		else:
			files.append(name)
	files.sort()
	var index := 0
	while files.size() > MAX_PENDING and index < files.size():
		var path := _queue_dir.path_join(files[index])
		if path == _pending_path:
			index += 1
		else:
			DirAccess.remove_absolute(path)
			files.remove_at(index)
	return files


func _uploaded(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	if _pending_path.is_empty():
		return
	if result == HTTPRequest.RESULT_SUCCESS and code in [200, 201, 400, 413, 415]:
		DirAccess.remove_absolute(_pending_path)
	else:
		_retry = 60.0 if code == 429 else 15.0
	_pending_path = ""


func _new_id() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()
