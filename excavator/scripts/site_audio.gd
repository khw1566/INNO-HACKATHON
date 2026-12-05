extends Node3D

const AMBIENCE = preload("res://excavator/assets/audio/site_ambience.ogg")
const DIESEL = preload("res://excavator/assets/audio/diesel_engine.ogg")
const IMPACT = preload("res://excavator/assets/audio/metal_impact.wav")
const TURN = preload("res://excavator/assets/audio/sharp_turn.wav")
const FAILURE = preload("res://excavator/assets/audio/equipment_failure.wav")
const SCOOP = preload("res://excavator/assets/audio/soil_scoop.wav")
const DUMP = preload("res://excavator/assets/audio/soil_dump.wav")

var engine: AudioStreamPlayer3D
var impact: AudioStreamPlayer3D
var turn: AudioStreamPlayer3D
var scoop: AudioStreamPlayer3D
var dump: AudioStreamPlayer3D
var failure: AudioStreamPlayer
var turning_sharply := false


func _ready() -> void:
	var ambience := AudioStreamPlayer.new()
	ambience.name = "Ambience"
	ambience.stream = AMBIENCE
	ambience.bus = &"Effects"
	ambience.volume_db = -8.0
	add_child(ambience)
	ambience.play()

	engine = _spatial_player("Engine", DIESEL, -4.0)
	engine.position.y = 1.2
	engine.play()
	impact = _spatial_player("Impact", IMPACT, -8.0)
	turn = _spatial_player("Turn", TURN, -13.0)
	scoop = _spatial_player("Scoop", SCOOP, -4.0)
	dump = _spatial_player("Dump", DUMP, -3.0)
	for source in [impact, scoop, dump]:
		source.top_level = true
	failure = AudioStreamPlayer.new()
	failure.name = "EquipmentFailure"
	failure.stream = FAILURE
	failure.bus = &"Alarm"
	add_child(failure)


func tick(delta: float, working: bool, travel_speed: float, track_turn_distance: float) -> void:
	var load := 1.0 if working else 0.0
	var blend := 1.0 - exp(-6.0 * delta)
	engine.pitch_scale = lerpf(engine.pitch_scale, 1.0 + 0.12 * load, blend)
	engine.volume_db = lerpf(engine.volume_db, -4.0 + 4.0 * load, blend)
	var sharp_turn := absf(travel_speed) >= 0.65 and absf(track_turn_distance) >= 0.34 * delta
	if sharp_turn and not turning_sharply and not turn.playing:
		turn.play()
	turning_sharply = sharp_turn


func on_surface_hit(_body: CollisionObject3D, at: Vector3, _normal: Vector3, strength: float) -> void:
	if strength >= 0.4:
		_play_at(impact, at)


func play_scoop(at: Vector3) -> void:
	_play_at(scoop, at)


func play_dump(at: Vector3) -> void:
	_play_at(dump, at)


func play_failure() -> void:
	if not failure.playing:
		failure.play()


func _spatial_player(node_name: String, stream: AudioStream, gain: float) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.name = node_name
	player.stream = stream
	player.bus = &"Effects"
	player.volume_db = gain
	player.unit_size = 10.0
	player.max_distance = 65.0
	add_child(player)
	return player


static func _play_at(player: AudioStreamPlayer3D, at: Vector3) -> void:
	if not player.playing:
		player.global_position = at
		player.play()
