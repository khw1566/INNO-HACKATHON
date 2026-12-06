extends Node
## 게임 설정(autoload "GameConfig"). 난이도·시나리오·시드 보관, data/difficulty.json(A2 소유) 읽기.
## 파일이 없거나 키가 빠지면 내장 기본값(전체 계획서 5.8, A2 문서 6장)으로 채운다.

signal difficulty_changed(name: String)

const DIFFICULTY_PATH := "res://data/difficulty.json"
const DIFFICULTIES := ["easy", "normal", "hard"]
const HARBOR_SCENARIOS := ["harbor_day", "harbor_night"]
const DEFAULTS := {
	"easy": {"camera": "third_person", "allow_camera_toggle": true, "hud": "full", "controls": "simple",
		"hazard_alerts": "visual_audio", "rule_multiplier": 0.5, "tip_threshold_scale": 1.3,
		"stability_assist": 1.0, "steer_rate": 1.7, "steer_return_rate": 2.3, "hydraulic_delay": 0.0},
	"normal": {"camera": "first_person", "allow_camera_toggle": true, "hud": "full", "controls": "standard",
		"hazard_alerts": "audio", "rule_multiplier": 1.0, "tip_threshold_scale": 1.0,
		"stability_assist": 0.7, "steer_rate": 1.4, "steer_return_rate": 2.0, "hydraulic_delay": 0.05},
	"hard": {"camera": "first_person", "allow_camera_toggle": false, "hud": "none", "controls": "realistic",
		"hazard_alerts": "none", "rule_multiplier": 1.5, "tip_threshold_scale": 0.85,
		"stability_assist": 0.3, "steer_rate": 1.2, "steer_return_rate": 1.7, "hydraulic_delay": 0.15},
}

var difficulty: String = "normal"
var scenario_id: String = "free_drive"
var seed: int = 1234
var params: Dictionary = {}
## 런타임 덮어쓰기(업그레이드 효과 등). get_param이 params보다 먼저 본다.
var overrides: Dictionary = {}
var _file_data: Dictionary = {}


func _ready() -> void:
	load_difficulty()


func load_difficulty() -> void:
	_file_data = {}
	if FileAccess.file_exists(DIFFICULTY_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIFFICULTY_PATH))
		if parsed is Dictionary:
			_file_data = parsed
		else:
			push_warning("GameConfig: %s is not a JSON object, using defaults" % DIFFICULTY_PATH)
	_rebuild_params()


func set_difficulty(name: String) -> void:
	if not (name in DIFFICULTIES):
		push_warning("GameConfig: unknown difficulty '%s'" % name)
		return
	difficulty = name
	_rebuild_params()
	difficulty_changed.emit(name)


func get_param(key: String, default: Variant = null) -> Variant:
	if overrides.has(key):
		return overrides[key]
	return params.get(key, default)


func is_harbor_shift() -> bool:
	return scenario_id in HARBOR_SCENARIOS


func _rebuild_params() -> void:
	var p: Dictionary = (DEFAULTS.get(difficulty, DEFAULTS["normal"]) as Dictionary).duplicate(true)
	var from_file: Variant = _file_data.get(difficulty, {})
	if from_file is Dictionary:
		p.merge(from_file, true)
	params = p
