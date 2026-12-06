extends Node
## 주행 중 경고 음성과 충돌·화물 완료 효과음을 재생한다.

enum Voice { WARNING, DANGER, BRAKE, CRITICAL }

const VOICES := [
	preload("res://assets/audio/forklift_warning_en.wav"),
	preload("res://assets/audio/forklift_danger_en.wav"),
	preload("res://assets/audio/forklift_brake_en.wav"),
	preload("res://assets/audio/forklift_critical_en.wav"),
]
const IMPACT := preload("res://assets/audio/forklift_impact.wav")
const DELIVERY := preload("res://assets/audio/forklift_delivery.wav")
const BRAKE_MIN_SPEED_KMH := 1.0

@onready var alarm: AudioStreamPlayer = $Alarm
@onready var impact: AudioStreamPlayer = $Impact
@onready var delivery: AudioStreamPlayer = $Delivery

var current_voice: Voice


func _ready() -> void:
	impact.stream = IMPACT
	delivery.stream = DELIVERY
	EventBus.hazard_started.connect(_on_hazard_started)
	EventBus.proximity_alert.connect(_on_proximity_alert)
	EventBus.collision.connect(_on_collision)
	EventBus.load_event.connect(_on_load_event)


func _on_hazard_started(event: Dictionary) -> void:
	var meta: Variant = event.get("meta", {})
	if event.get("type") != "phone" and (event.has("pos") or (meta is Dictionary and meta.has("alert_target"))):
		_play_voice(Voice.WARNING)


func _on_proximity_alert(event: Dictionary) -> void:
	if event.get("kind") == "npc":
		var moving := absf(float(event.get("speed_kmh", 0.0))) >= BRAKE_MIN_SPEED_KMH
		_play_voice(Voice.BRAKE if moving else Voice.DANGER)


func _on_collision(event: Dictionary) -> void:
	if not impact.playing:
		impact.play()
	if event.get("kind") == "npc":
		_play_voice(Voice.CRITICAL)


func _on_load_event(event: Dictionary) -> void:
	# 주문 수량에 실제로 인정된 운반(shift.gd의 credited)에만 완료음을 낸다.
	if event.get("kind") == "credited":
		delivery.play()


func _play_voice(voice: Voice) -> void:
	if GameConfig.get_param("hazard_alerts", "none") == "none":
		return
	if alarm.playing and voice <= current_voice:
		return
	current_voice = voice
	alarm.stream = VOICES[voice]
	alarm.play()
