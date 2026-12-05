extends Node
## 트랙 간 이벤트 버스(autoload "EventBus", 전체 계획서 5.4). 시그널 선언 + emit_event 헬퍼.
## emit_event가 tick/t를 자동 기입하고 event_log(최근 MAX_LOG개, "signal" 키 포함)에 보관한다.

signal hazard_started(e: Dictionary)
signal hazard_resolved(e: Dictionary)
signal proximity_alert(e: Dictionary)
signal collision(e: Dictionary)
signal tip_over(e: Dictionary)
signal load_event(e: Dictionary)
signal interlock_blocked(e: Dictionary)
signal violation(e: Dictionary)
signal zone_entered(e: Dictionary)
signal zone_exited(e: Dictionary)
signal shift_started(e: Dictionary)
signal shift_ended(e: Dictionary)
signal phone_event(e: Dictionary)

const MAX_LOG := 2000

var event_log: Array[Dictionary] = []


## payload에 tick·t를 채워 발신. 반환값은 실제로 보낸 페이로드(복사본).
func emit_event(signal_name: StringName, payload: Dictionary = {}) -> Dictionary:
	if not has_signal(signal_name) or not (signal_name in Contracts.EVENT_SIGNALS):
		push_error("EventBus: unknown signal '%s'" % signal_name)
		return {}
	var e := payload.duplicate(true)
	if not e.has("tick"):
		e["tick"] = SimClock.tick
	if not e.has("t"):
		e["t"] = SimClock.t
	var logged := e.duplicate(true)
	logged["signal"] = String(signal_name)
	event_log.append(logged)
	if event_log.size() > MAX_LOG:
		event_log.pop_front()
	emit_signal(signal_name, e)
	return e


func clear_log() -> void:
	event_log.clear()


## tick 이후(포함) 이벤트만. 리플레이 events 배열 작성용.
func events_since(from_tick: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e in event_log:
		if int(e["tick"]) >= from_tick:
			out.append(e)
	return out
