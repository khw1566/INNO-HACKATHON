extends Node
## 시뮬레이션 시계(autoload "SimClock"). 물리 틱마다 가장 먼저 tick을 1 올린다.
## 모든 이벤트·리플레이·판정의 시간 기준. paused 동안은 증가하지 않는다.

signal ticked(tick: int)

var tick: int = 0
var t: float = 0.0
var paused: bool = false


func _ready() -> void:
	process_priority = -1000
	process_physics_priority = -1000


func reset() -> void:
	tick = 0
	t = 0.0
	paused = false


func _physics_process(_delta: float) -> void:
	if paused:
		return
	tick += 1
	t = float(tick) / float(Contracts.PHYSICS_HZ)
	ticked.emit(tick)
