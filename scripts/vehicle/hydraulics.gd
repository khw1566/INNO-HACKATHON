class_name ForkliftHydraulics
extends Node
## 유압(A2-20). 레버 입력(−1..1) → 속도 제한된 lift(0..1)·tilt(−1..1)·side_shift(−1..1).
## 레버 중립·유압 불가·시동 꺼짐이면 현재 자세 유지. hydraulic_delay(난이도)만큼 레버 응답을 늦춘다.

const P := preload("res://scripts/vehicle/vehicle_params.gd")

var lift := 0.0
var tilt := 0.0
var side_shift := 0.0
## 마지막 틱 변화율(1/s). 적재 판정(상승 중/하강 중)에 쓴다.
var lift_velocity := 0.0
var delay := 0.0
var _queue: Array = []  # [lift, tilt, shift] 레버 지연 버퍼


func reset(to_lift := 0.0, to_tilt := 0.0, to_shift := 0.0) -> void:
	lift = to_lift
	tilt = to_tilt
	side_shift = to_shift
	lift_velocity = 0.0
	_queue.clear()


func update(input: Contracts.InputState, dt: float, allowed: bool, loaded: bool) -> void:
	var cmd := [input.lift, input.tilt, input.side_shift]
	var steps := int(round(delay / dt)) if dt > 0.0 else 0
	_queue.append(cmd)
	while _queue.size() > steps + 1:
		_queue.pop_front()
	var c: Array = _queue[0] if _queue.size() > steps else [0.0, 0.0, 0.0]
	var before := lift
	if allowed:
		var lv: float = c[0]
		if lv > 0.0:
			lift = minf(1.0, lift + lv * (P.LIFT_RATE_LOADED if loaded else P.LIFT_RATE_EMPTY) * dt)
		elif lv < 0.0:
			lift = maxf(0.0, lift + lv * P.LOWER_RATE * dt)
		tilt = clampf(tilt + float(c[1]) * P.TILT_RATE * dt, -1.0, 1.0)
		side_shift = clampf(side_shift + float(c[2]) * P.SHIFT_RATE * dt, -1.0, 1.0)
	lift_velocity = (lift - before) / dt if dt > 0.0 else 0.0
