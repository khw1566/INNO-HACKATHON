extends Node3D
## 메인 조립 씬. 난이도 로드·시계 리셋 후, 각 자리(World, Forklift, Npcs, Directors/*, CameraRig, Hud)의
## 노드에 setup(main)이 있으면 호출한다(덕 타이핑). 다른 트랙은 자기 씬을 자리에 끼워 넣기만 하면 된다.

const SLOTS := ["World", "Forklift", "Npcs", "Directors/HazardDirector", "Directors/Recorder",
	"CameraRig", "Directors/Shift", "Hud"]

## 맵 교체 전 기본 스폰(앞액슬 지면점).
const DEFAULT_SPAWN := Transform3D.IDENTITY
## 임시 카메라 위치(지게차 로컬: 오른쪽 뒤 위).
const PLACEHOLDER_CAMERA_OFFSET := Vector3(-3.0, 3.2, -5.5)
const HarborMap := preload("res://scripts/map/harbor_map.gd")
const HARBOR_ENV := preload("res://assets/map/harbor_environment.tres")


func _enter_tree() -> void:
	if not GameConfig.is_harbor_shift():
		return
	var world := $World
	var factory := world.get_node("FactoryMap")
	world.remove_child(factory)
	factory.queue_free()
	var harbor := HarborMap.new()
	harbor.name = "HarborMap"
	world.add_child(harbor)
	$WorldEnvironment.environment = HARBOR_ENV.duplicate_deep()
	$Sun.rotation_degrees = Vector3(-42, -32, 0)
	$Sun.directional_shadow_max_distance = 155.0
	$CameraRig/Camera3D.far = 650.0

func _ready() -> void:
	GameConfig.load_difficulty()
	SimClock.reset()
	EventBus.clear_log()
	if GameConfig.scenario_id not in ["", "free_drive"]:
		var scenario: Dictionary = HazardScenarioLoader.load_all().get(GameConfig.scenario_id, {})
		if not scenario.is_empty():
			GameConfig.seed = int(scenario["seed"])
			NightCycle.set_night(1.0 if scenario["night"] else 0.0, true)
	place_forklift_at_spawn()
	place_placeholder_camera()
	for path in SLOTS:
		var slot := get_node_or_null(path)
		if slot == null:
			continue
		# 자리 노드가 자기 하위 부품을 초기화한다. 컨테이너인 경우에만 자식 씬을 찾는다.
		if slot.has_method("setup"):
			slot.call("setup", self)
			continue
		for n in slot.get_children():
			if n.has_method("setup"):
				n.call("setup", self)


## 맵의 Markers/PlayerSpawn(전체 계획서 5.9)이 있으면 지게차를 거기로 옮긴다.
func place_forklift_at_spawn() -> void:
	var forklift := get_node_or_null("Forklift") as Node3D
	if forklift == null:
		return
	var spawn := get_node("World").find_child("PlayerSpawn", true, false) as Node3D
	forklift.global_transform = spawn.global_transform if spawn else DEFAULT_SPAWN


## A2 camera_rig가 붙기 전 임시 카메라: 지게차 뒤쪽 위에서 바라본다. 자리에 setup이 있으면 건드리지 않는다.
func place_placeholder_camera() -> void:
	var rig := get_node_or_null("CameraRig")
	var cam := get_node_or_null("CameraRig/Camera3D") as Camera3D
	var forklift := get_node_or_null("Forklift") as Node3D
	if rig == null or cam == null or forklift == null or rig.has_method("setup"):
		return
	var xf := forklift.global_transform
	var eye := xf * PLACEHOLDER_CAMERA_OFFSET
	cam.global_transform = Transform3D(Basis(), eye).looking_at(xf * Vector3(0, 1.0, 1.5), Vector3.UP)


## 그룹 forklift의 첫 노드(다른 트랙이 차량을 찾을 때 경로 대신 사용).
func get_forklift() -> Node:
	return get_tree().get_first_node_in_group(Contracts.GROUP_FORKLIFT)


func get_shift_map() -> Node:
	return $World.get_child(0)
