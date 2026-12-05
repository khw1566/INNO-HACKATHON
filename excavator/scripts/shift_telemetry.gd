extends RefCounted

const FUEL_CAPACITY := 42.0
const START_MINUTE := 8 * 60
const SECONDS_PER_MINUTE := 3.0
const REWARD_WON := 120000
const REWARD_XP := 100
const XP_PER_TIER := 100
const PARTS := [
	["track_left","좌측 궤도"],["track_right","우측 궤도"],
	["boom","붐"],["stick","암"],["bucket","버킷"],
]
const NORMAL := Color("#afd1aa")
const WARNING := Color("#efbf70")
const FAILED := Color("#fa8f83")

var cash := 0
var xp := 0
var fuel := FUEL_CAPACITY
var elapsed := 0.0
var rewarded := false
var condition: Dictionary = {}
var last_impact: Dictionary = {}


func _init() -> void:
	reset()


func reset() -> void:
	cash = 0
	xp = 0
	fuel = FUEL_CAPACITY
	elapsed = 0.0
	rewarded = false
	last_impact.clear()
	for part: Array in PARTS:
		condition[part[0]] = 100


func step(delta: float, working: bool) -> void:
	elapsed += delta
	var liters_per_hour := 8.4 if working else 3.0
	fuel = maxf(0.0,fuel-liters_per_hour*delta/3600.0)


func award_mission() -> void:
	if rewarded:
		return
	rewarded = true
	cash += REWARD_WON
	xp += REWARD_XP


func impact(part: String, strength: float) -> void:
	if not condition.has(part) or strength < 0.40 or elapsed-last_impact.get(part,-10.0)<0.75:
		return
	last_impact[part] = elapsed
	condition[part] = maxi(0,condition[part]-roundi(10.0*clampf(strength,0.4,1.6)))


static func severity(health: int) -> int:
	return 2 if health<=25 else (1 if health<=65 else 0)


static func part_color(health: int) -> Color:
	return [NORMAL,WARNING,FAILED][severity(health)]
