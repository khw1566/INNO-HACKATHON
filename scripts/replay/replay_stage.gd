extends Node3D
## A4 리플레이 뷰어에 인스턴스하는 3D 장면. 플레이어·궤적·A2 카메라를 연결한다.

const PalletBuilder := preload("res://scripts/map/pallet_builder.gd")
const HarborMap := preload("res://scripts/map/harbor_map.gd")
const HARBOR_ENV := preload("res://assets/map/harbor_environment.tres")
const FALLBACK_CARGO_TYPE := "empty"

@onready var player: ReplayPlayer = $ReplayPlayer
@onready var trail: ReplayTrailRenderer = $Trail
@onready var vehicle: Node3D = $Forklift
@onready var camera_rig: Node3D = $CameraRig
@onready var replay_cameras: Node3D = $FactoryMap/Markers/ReplayCams
@onready var _factory: Node3D = $FactoryMap
@onready var _factory_env: Environment = $WorldEnvironment.environment

var _previous_night := 0.0
var _recorded_cargo := Node3D.new()
var _stock_cargo: Dictionary = {}


func _ready() -> void:
	_previous_night = ReplayProbe.night_factor(get_tree())
	var forklift_body := vehicle as RigidBody3D
	forklift_body.collision_layer = 0
	forklift_body.collision_mask = 0
	forklift_body.contact_monitor = false
	for proxy: CollisionObject3D in vehicle.find_children("*", "CollisionObject3D", true, false):
		proxy.collision_layer = 0
		proxy.collision_mask = 0
	_recorded_cargo.name = "RecordedCargo"
	add_child(_recorded_cargo)
	_collect_stock_cargo(_factory)
	player.prepare_scene()
	player.data_loaded.connect(_prepare_replay)
	player.loaded.connect(_on_replay_loaded)
	vehicle.hide()
	set_camera_mode("fixed", replay_cameras.get_node("Top"))


func _exit_tree() -> void:
	if is_instance_valid(_factory) and _factory.get_parent() == null:
		_factory.queue_free()
	var night := get_node_or_null("/root/NightCycle")
	if night:
		night.call("set_night", _previous_night, true)


func _on_replay_loaded(ok: bool, _error: String) -> void:
	vehicle.visible = ok
	if ok:
		set_camera_mode("follow")
	else:
		set_camera_mode("fixed", replay_cameras.get_node("Top"))


func _prepare_replay(replay: Dictionary) -> void:
	_select_map(str(replay["header"]["map_id"]))
	for body in _recorded_cargo.get_children():
		_recorded_cargo.remove_child(body)
		body.queue_free()
	var types: Variant = replay["header"].get("cargo_types", {})
	if not types is Dictionary:
		types = {}
	var wanted := {}
	for snapshot in replay["snapshots"]:
		for cargo in snapshot.get("cargo", []):
			wanted[str(cargo.get("id", ""))] = true
	wanted.erase("")
	for id: String in _stock_cargo:
		var body: RigidBody3D = _stock_cargo[id]
		body.visible = wanted.has(id) and not types.has(id)
		if body.visible and not body.is_in_group(Contracts.GROUP_CARGO):
			body.add_to_group(Contracts.GROUP_CARGO)
		elif not body.visible and body.is_in_group(Contracts.GROUP_CARGO):
			body.remove_from_group(Contracts.GROUP_CARGO)
	for id: String in wanted:
		if not types.has(id) and _stock_cargo.has(id):
			continue
		var body := PalletBuilder.build(str(types.get(id, FALLBACK_CARGO_TYPE)), id)
		body.freeze = true
		body.collision_layer = 0
		body.collision_mask = 0
		_recorded_cargo.add_child(body)
	trail.build(replay)


func _select_map(map_id: String) -> void:
	var harbor := get_node_or_null("HarborMap") as Node3D
	if map_id == Contracts.HARBOR_MAP_ID:
		if harbor == null:
			remove_child(_factory)
			harbor = HarborMap.new()
			harbor.name = "HarborMap"
			harbor.replay_mode = true
			add_child(harbor)
			$WorldEnvironment.environment = HARBOR_ENV.duplicate_deep()
		replay_cameras = harbor.get_node("ShiftLayout/Markers/ReplayCams")
		_collect_stock_cargo(harbor)
	else:
		if harbor:
			remove_child(harbor)
			harbor.queue_free()
			add_child(_factory)
			$WorldEnvironment.environment = _factory_env
		_factory.set_replay_map(map_id)
		replay_cameras = _factory.get_node("Markers/ReplayCams")
		_collect_stock_cargo(_factory)


func _collect_stock_cargo(map_node: Node) -> void:
	_stock_cargo.clear()
	for body: RigidBody3D in map_node.find_children("*", "RigidBody3D", true, false):
		if body.has_meta("cargo_id"):
			_stock_cargo[ReplayProbe.cargo_id(body)] = body
			body.collision_layer = 0
			body.collision_mask = 0
			body.freeze = true


func set_camera_mode(mode: String, target: Node3D = null) -> void:
	if mode == "fixed" and target == null:
		return
	camera_rig.set_mode(mode, target if target else vehicle)
