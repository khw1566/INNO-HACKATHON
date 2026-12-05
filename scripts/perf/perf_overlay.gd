extends CanvasLayer
## F9 성능 오버레이. 숨겨진 동안에는 성능 표시용 장면 순회를 하지 않는다.

const SAMPLE_SECONDS := 0.25
const MICROSECONDS_PER_MILLISECOND := 1000.0
const MILLISECONDS_PER_SECOND := 1000.0

var _label := Label.new()
var _sample_timer := 0.0
var _sample_start_usec := 0
var _frames := 0


func _ready() -> void:
	layer = 90
	_label.position = Vector2(12, 12)
	_label.add_theme_constant_override("outline_size", 6)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_label)
	hide()
	set_process(false)


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and key.physical_keycode == KEY_F9:
		set_overlay_visible(not visible)
		get_viewport().set_input_as_handled()


func set_overlay_visible(enabled: bool) -> void:
	visible = enabled
	set_process(enabled)
	if enabled:
		_label.text = "성능 측정 중"
		_sample_timer = 0.0
		_frames = 0
		_sample_start_usec = Time.get_ticks_usec()


func _process(delta: float) -> void:
	_frames += 1
	_sample_timer += delta
	if _sample_timer < SAMPLE_SECONDS:
		return
	var now := Time.get_ticks_usec()
	var frame_ms := (now - _sample_start_usec) / (MICROSECONDS_PER_MILLISECOND * _frames)
	var bodies := 0
	for body: RigidBody3D in get_parent().find_children("*", "RigidBody3D", true, false):
		if not body.freeze and not body.sleeping:
			bodies += 1
	_label.text = "%.1f FPS  |  프레임 %.2f ms  |  물리 %.2f ms\n드로우콜 %d  |  프리미티브 %d  |  활성 RigidBody %d" % [
		MILLISECONDS_PER_SECOND / maxf(frame_ms, 0.001),
		frame_ms,
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * MILLISECONDS_PER_SECOND,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		bodies,
	]
	_sample_timer = 0.0
	_sample_start_usec = now
	_frames = 0
