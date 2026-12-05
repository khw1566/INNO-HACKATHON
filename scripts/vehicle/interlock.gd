class_name ForkliftInterlock
extends Node
## 인터록(A2-11, 모듈 설계 4장). 판정 자체는 순수 함수 evaluate()이고, 노드는 엔진·방향 상태만 보관한다.
## 시동 = 착석 ∧ N ∧ 주차 체결 ∧ key START. 구동 = 시동 ∧ 착석 ∧ 벨트 ∧ F/R ∧ 주차 해제. 유압 = 시동 ∧ 착석.

const MOVING_KMH := 0.5

const R_NONE := ""
const R_NOT_SEATED := "not_seated"
const R_NO_ENGINE := "no_engine"
const R_SEAT_BELT := "seat_belt"
const R_NEUTRAL := "neutral"
const R_PARKING := "parking_brake"
const R_DIR_MOVING := "direction_change_moving"
const R_TIPPED := "tipped_over"  # 추가: 전도 후 구동 차단

var engine_running := false
var active_direction := 0
var reason := ""
var drive_allowed := false
var hydraulics_allowed := false
var start_failed := ""  # 마지막 시동 실패 사유(디버그·HUD)


## 순수 판정. 입력은 기본형만 받는다(표 검사용).
## 반환: engine_running, active_direction, drive_allowed, hydraulics_allowed, reason, start_failed
static func evaluate(key_state: int, direction: int, parking_brake: bool, seat_belt: bool, seated: bool,
		speed_kmh: float, was_running: bool, prev_active_direction: int, tipped := false) -> Dictionary:
	var running := was_running
	var start_failed := ""
	if key_state == Contracts.KEY_OFF:
		running = false
	elif not running and key_state == Contracts.KEY_START:
		if not seated:
			start_failed = R_NOT_SEATED
		elif direction != Contracts.DIR_NEUTRAL:
			start_failed = R_NEUTRAL
		elif not parking_brake:
			start_failed = R_PARKING
		else:
			running = true
	# 방향: 움직이는 중 반대 방향 선택은 정지까지 보류. 중립·같은 방향은 즉시 반영.
	var moving := absf(speed_kmh) > MOVING_KMH
	var active := direction
	var dir_held := false
	if moving and direction != Contracts.DIR_NEUTRAL and prev_active_direction != Contracts.DIR_NEUTRAL \
			and direction != prev_active_direction:
		active = prev_active_direction
		dir_held = true
	elif moving and direction != Contracts.DIR_NEUTRAL and prev_active_direction == Contracts.DIR_NEUTRAL:
		# 중립 관성 주행 중 진행 방향과 반대를 고르면 보류.
		var travel := 1 if speed_kmh > 0.0 else -1
		if direction != travel:
			active = Contracts.DIR_NEUTRAL
			dir_held = true
	var why := R_NONE
	if tipped:
		why = R_TIPPED
	elif not seated:
		why = R_NOT_SEATED
	elif not running:
		why = R_NO_ENGINE
	elif not seat_belt:
		why = R_SEAT_BELT
	elif dir_held:
		why = R_DIR_MOVING
	elif direction == Contracts.DIR_NEUTRAL:
		why = R_NEUTRAL
	elif parking_brake:
		why = R_PARKING
	return {
		"engine_running": running,
		"active_direction": active,
		"drive_allowed": why == R_NONE,
		"hydraulics_allowed": running and seated and not tipped,
		"reason": why,
		"start_failed": start_failed,
	}


## 매 틱 호출. 결과를 노드 상태에 반영하고 반환.
func update(input: Contracts.InputState, seated: bool, speed_kmh: float, tipped := false) -> Dictionary:
	var r := evaluate(input.key_state, input.direction, input.parking_brake, input.seat_belt, seated,
		speed_kmh, engine_running, active_direction, tipped)
	engine_running = r["engine_running"]
	active_direction = r["active_direction"]
	drive_allowed = r["drive_allowed"]
	hydraulics_allowed = r["hydraulics_allowed"]
	reason = r["reason"]
	if r["start_failed"] != "":
		start_failed = r["start_failed"]
	elif engine_running:
		start_failed = ""
	return r


func reset() -> void:
	engine_running = false
	active_direction = 0
	reason = ""
	drive_allowed = false
	hydraulics_allowed = false
	start_failed = ""
