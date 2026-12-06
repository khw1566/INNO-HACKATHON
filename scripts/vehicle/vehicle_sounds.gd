extends Node3D
## 엔진 구동음, 경적, 후진 경보음, 전도 경고음.

const MIX_RATE := 22050
const ENGINE_SAMPLE_RPM := 1200.0
const ENGINE_IDLE := preload("res://assets/audio/forklift_engine_idle.wav")
const ENGINE_REV := preload("res://assets/audio/forklift_engine_rev.wav")
## Car Horn.wav — 15HPanska_Ruttner_Jan, CC0 1.0. Trimmed, amplified, and looped.
## https://commons.wikimedia.org/wiki/File:Car_Horn.wav
const HORN := preload("res://assets/audio/forklift_horn.wav")
const GEAR_SHIFT := preload("res://assets/audio/forklift_gear_shift.ogg")
const PARKING_BRAKE := preload("res://assets/audio/forklift_parking_brake.ogg")

var horn: AudioStreamPlayer3D
var reverse_beeper: AudioStreamPlayer3D
var tip_beeper: AudioStreamPlayer
var engine_idle: AudioStreamPlayer3D
var engine_rev: AudioStreamPlayer3D
var engine_gain := 0.0
var gear_click: AudioStreamPlayer3D
var parking_click: AudioStreamPlayer3D
var previous_gear := 0
var previous_parking_brake := true


func _ready() -> void:
	var engine_position := Vector3(0.0, 0.7, -1.5)
	engine_idle = _player3d("EngineIdle", ENGINE_IDLE, engine_position)
	engine_rev = _player3d("EngineRev", ENGINE_REV, engine_position)
	for player in [engine_idle, engine_rev]:
		player.bus = &"Effects"
		player.unit_size = 4.0
	horn = _player3d("Horn", HORN, Vector3(0, 1.0, 0.4))
	horn.bus = &"Effects"
	gear_click = _player3d("GearShift", GEAR_SHIFT, Vector3(0, 1.0, 0.0))
	gear_click.bus = &"Effects"
	parking_click = _player3d("ParkingBrake", PARKING_BRAKE, Vector3(0, 1.0, 0.0))
	parking_click.bus = &"Effects"
	parking_click.volume_db = -8.0
	reverse_beeper = _player3d("ReverseBeeper", _tone([1050.0], 1.0, 0.3, 0.5), Vector3(0, 1.2, -1.9))
	reverse_beeper.bus = &"Alarm"
	tip_beeper = AudioStreamPlayer.new()
	tip_beeper.name = "TipWarning"
	tip_beeper.bus = &"Alarm"
	tip_beeper.stream = _tone([1600.0], 0.4, 0.25, 0.5)
	tip_beeper.volume_db = -6.0
	add_child(tip_beeper)


func _player3d(node_name: String, stream: AudioStream, pos: Vector3) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.name = node_name
	p.stream = stream
	p.position = pos
	p.unit_size = 8.0
	add_child(p)
	return p


## 반복 재생되는 톤. duty: 한 주기(period 초) 중 소리 나는 비율.
static func _tone(freqs: Array, period: float, amp: float, duty: float) -> AudioStreamWAV:
	var n := int(MIX_RATE * period)
	var on := int(n * duty)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var v := 0.0
		if i < on:
			var t := float(i) / MIX_RATE
			for f in freqs:
				v += sin(TAU * float(f) * t)
			v = v / freqs.size() * amp
			var edge := mini(i, on - i)
			v *= clampf(float(edge) / 200.0, 0.0, 1.0)
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = MIX_RATE
	w.stereo = false
	w.data = data
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = n
	return w


func update(state: Contracts.VehicleState, tip_audio: bool, dt: float) -> void:
	_update_engine(state.engine_rpm, dt)
	if previous_gear != 0:
		if state.gear != previous_gear:
			gear_click.play()
		if state.parking_brake != previous_parking_brake:
			parking_click.pitch_scale = 1.0 if state.parking_brake else 1.13
			parking_click.play()
	previous_gear = state.gear
	previous_parking_brake = state.parking_brake
	_set_playing(horn, state.horn)
	var reversing: bool = state.engine_running and state.direction < 0 and state.speed_kmh < -0.1
	_set_playing(reverse_beeper, reversing)
	_set_playing(tip_beeper, tip_audio)


func stop_engine() -> void:
	engine_idle.stop()
	engine_rev.stop()
	engine_gain = 0.0


func _update_engine(rpm: float, dt: float) -> void:
	var running := rpm > 0.0
	var fade_time := 0.12 if running else 0.18
	engine_gain = move_toward(engine_gain, 1.0 if running else 0.0, dt / fade_time)
	if engine_gain == 0.0:
		if engine_idle.playing:
			stop_engine()
		return
	if running:
		var pitch := rpm / ENGINE_SAMPLE_RPM
		engine_idle.pitch_scale = pitch
		engine_rev.pitch_scale = pitch
	var playback_rpm := engine_idle.pitch_scale * ENGINE_SAMPLE_RPM
	var blend := smoothstep(VehicleParams.ENGINE_IDLE_RPM, VehicleParams.ENGINE_MAX_RPM, playback_rpm)
	var level := engine_gain * db_to_linear(lerpf(-17.0, -9.0, blend))
	engine_idle.volume_db = linear_to_db(maxf(level * (1.0 - blend), 0.0001))
	engine_rev.volume_db = linear_to_db(maxf(level * blend, 0.0001))
	if running and not engine_idle.playing:
		engine_idle.play()
		engine_rev.play()


func _set_playing(p: Node, on: bool) -> void:
	if p.playing != on:
		if on:
			p.play()
		else:
			p.stop()
