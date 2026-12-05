extends Node3D
## 경적·후진 경보음·전도 경고음(A2-35, A2-32). 소리는 코드로 만든 PCM(AudioStreamWAV)이라 에셋이 필요 없다.

const MIX_RATE := 22050

var horn: AudioStreamPlayer3D
var reverse_beeper: AudioStreamPlayer3D
var tip_beeper: AudioStreamPlayer


func _ready() -> void:
	horn = _player3d("Horn", _tone([392.0, 494.0], 1.0, 0.35, 1.0), Vector3(0, 1.0, 0.4))
	reverse_beeper = _player3d("ReverseBeeper", _tone([1050.0], 1.0, 0.3, 0.5), Vector3(0, 1.2, -1.9))
	tip_beeper = AudioStreamPlayer.new()
	tip_beeper.name = "TipWarning"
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


func update(state, tip_audio: bool) -> void:
	_set_playing(horn, state.horn)
	var reversing: bool = state.engine_running and state.direction < 0 and state.speed_kmh < -0.1
	_set_playing(reverse_beeper, reversing)
	_set_playing(tip_beeper, tip_audio)


func _set_playing(p: Node, on: bool) -> void:
	if p.playing != on:
		if on:
			p.play()
		else:
			p.stop()
