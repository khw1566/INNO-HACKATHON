extends "res://tools/test_a2_common.gd"
## A7 B(E01·E02) 헤드리스 검사 공용: 이벤트 수집, 목표 속도 주행.

var events: Array[Dictionary] = []


func bus() -> Node:
	return tree.root.get_node("/root/EventBus")


func capture_events() -> void:
	events.clear()
	for sig: StringName in [&"collision", &"hazard_started", &"hazard_resolved", &"zone_entered", &"tip_over"]:
		var cb := _on_event.bind(String(sig))
		if not bus().is_connected(sig, cb):
			bus().connect(sig, cb)


func release_events() -> void:
	for sig: StringName in [&"collision", &"hazard_started", &"hazard_resolved", &"zone_entered", &"tip_over"]:
		for conn in bus().get_signal_connection_list(sig):
			if conn["callable"].get_object() == self:
				bus().disconnect(sig, conn["callable"])


func _on_event(e: Dictionary, sig: String) -> void:
	var d := e.duplicate(true)
	d["signal"] = sig
	events.append(d)


func find(sig: String, key := "", value: Variant = null) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e in events:
		if e["signal"] != sig:
			continue
		if key != "" and e.get(key) != value:
			continue
		out.append(e)
	return out


## 목표 속도(km/h, 부호 무시)로 한 틱 조종한다.
func hold_speed(target_kmh: float) -> void:
	var s := absf(state().speed_kmh)
	var err := target_kmh - s
	if target_kmh <= 0.01:
		input.throttle = 0.0
		input.service_brake = 1.0
		return
	input.service_brake = clampf(-err * 0.6, 0.0, 1.0) if err < -0.6 else 0.0
	input.throttle = clampf(input.throttle + err * 0.02, 0.0, 1.0)


func teardown() -> void:
	release_events()
	if world:
		world.queue_free()
		world = null
	await tree.process_frame
	await tree.process_frame
