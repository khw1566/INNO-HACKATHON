extends RefCounted

const SAMPLE_RATE := 22050
const ADVICE := "res://assets/audio/llm_advice.ogg"
static var clips: Dictionary = {}


static func play(host: Node, alarm := false) -> void:
	var key := "alarm" if alarm else "tap"
	if not clips.has(key):
		clips[key] = make_clip(alarm)
	play_clip(host, clips[key], 0.0, &"Alarm" if alarm else &"Effects")


static func play_advice(host: Node) -> void:
	play_clip(host, load(ADVICE), -9.0)


static func play_clip(host: Node, stream: AudioStream, volume_db: float, bus := &"Effects") -> void:
	var audio := AudioStreamPlayer.new()
	audio.stream = stream
	audio.bus = bus
	audio.volume_db = volume_db
	audio.process_mode = Node.PROCESS_MODE_ALWAYS
	audio.finished.connect(audio.queue_free)
	host.add_child(audio)
	audio.play()


static func make_clip(alarm: bool) -> AudioStreamWAV:
	var seconds := 0.24 if alarm else 0.045
	var count := int(SAMPLE_RATE * seconds)
	var data := PackedByteArray()
	data.resize(count * 2)
	for i in count:
		var t := float(i) / SAMPLE_RATE
		var phase := fmod(t, 0.12) if alarm else t
		var pulse := 0.075 if alarm else seconds
		var envelope := clampf(minf(phase / 0.004, (pulse - phase) / 0.018), 0, 1)
		var hz := 1040.0 if alarm else 650.0
		data.encode_s16(i * 2, int(sin(TAU * hz * t) * envelope * 4600))
	var clip := AudioStreamWAV.new()
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	clip.mix_rate = SAMPLE_RATE
	clip.data = data
	return clip
