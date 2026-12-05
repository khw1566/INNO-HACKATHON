extends SceneTree
## 3분 분량의 체크섬 포함 A6 판정용 합성 리플레이를 생성한다.

const HZ := Contracts.PHYSICS_HZ
const OUT := "user://a6_test/replay_sample.json"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var path := args[0] if not args.is_empty() else OUT
	var io := ReplayIO.new()
	var error := io.write(path, make())
	if error == OK:
		print(ProjectSettings.globalize_path(path))
	else:
		printerr(io.error)
	quit(0 if error == OK else 1)


static func make() -> Dictionary:
	var snapshots: Array = []
	var chain := ReplayChecksum.EMPTY_CHAIN
	var duration := 180 * HZ
	for tick in range(0, duration + 1, HZ / Contracts.SNAPSHOT_HZ):
		var sec := float(tick) / HZ
		var speed := 0.0
		if (sec >= 15.0 and sec < 25.0) or (sec >= 75.0 and sec < 77.0) or (sec >= 95.0 and sec < 98.0):
			speed = 4.0
		if sec >= 45.0 and sec < 47.0:
			speed = 8.0
		elif sec >= 60.0 and sec < 64.0:
			speed = 13.0
		elif (sec >= 119.0 and sec < 124.5) or (sec >= 140.0 and sec < 152.0):
			speed = 3.0
		var raised := (sec >= 45.0 and sec < 47.0) or sec >= 175.0
		var risky := sec >= 45.0 and sec < 47.0
		var npcs := []
		if sec >= 75.0 and sec < 77.0:
			npcs.append({"id": "worker", "pos": [0.9, 0.0, 0.0], "yaw": 0.0, "state": "WALK"})
		if sec >= 120.0 and sec < 125.0:
			npcs.append({"id": "npc_hazard_visitor", "pos": [4.0, 0.0, 0.0], "yaw": 0.0, "state": "WALK"})
		var snap := {"tick": tick, "forklift": {"pos": [0.0, 0.0, 0.0], "rot": [0.0, 0.0, 0.0, 1.0],
			"vel": [0.0, 0.0, speed / 3.6], "lift": 0.8 if raised else 0.0,
			"fork_tip_height": 1.2 if raised else 0.04, "tip_risk": 0.9 if risky else 0.0,
			"lateral_accel": 3.0 if risky else 0.0, "speed_kmh": speed,
			"flags": {"seated": tick < duration, "seat_belt": sec >= 25.0, "parking_brake": speed == 0.0,
				"engine": sec < 175.0}}, "npcs": npcs, "cargo": [], "night_factor": 1.0 if sec >= 140.0 else 0.0}
		snap["checksum"] = ReplayChecksum.compute(snap)
		chain = ReplayChecksum.chain(chain, snap["checksum"])
		snapshots.append(snap)
	var events := [
		_event("load_event", 30, {"kind": "picked", "load_id": "sample"}),
		_event("zone_entered", 58, {"zone_id": "warehouse", "who": "forklift"}),
		_event("zone_exited", 67, {"zone_id": "warehouse", "who": "forklift"}),
		_event("phone_event", 94, {"id": "phone", "state": "ring"}),
		_event("phone_event", 95, {"id": "phone", "state": "answered"}),
		_event("hazard_started", 120, {"id": "visitor", "type": "intruder", "pos": [4.0, 0.0, 0.0]}),
		_event("hazard_resolved", 125, {"id": "visitor", "type": "intruder", "outcome": "stopped", "response_time": 4.5}),
		_event("hazard_started", 140, {"id": "night", "type": "night_start"}),
		_event("collision", 160, {"kind": "rack", "impulse": 1000, "speed_kmh": 5.0}),
		_event("load_event", 160, {"kind": "fell", "load_id": "sample"}),
		_event("collision", 167, {"kind": "npc", "impulse": 500, "speed_kmh": 4.0}),
		_event("shift_ended", 180, {"loads_total": 2, "loads_delivered": 0}),
	]
	return {"schema": Contracts.REPLAY_SCHEMA, "header": {"map_id": Contracts.MAP_ID, "scenario_id": "demo_short",
		"difficulty": "normal", "seed": 3101, "physics_hz": HZ, "snapshot_hz": Contracts.SNAPSHOT_HZ, "duration_ticks": duration},
		"inputs": [], "snapshots": snapshots, "events": events, "chain_checksum": chain}


static func _event(signal_name: String, sec: int, fields: Dictionary) -> Dictionary:
	fields.merge({"signal": signal_name, "tick": sec * HZ, "t": sec})
	return fields
