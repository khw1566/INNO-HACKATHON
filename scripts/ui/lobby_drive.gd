extends Node3D
## 로비 전용 자동 주행. 인게임 공장과 지게차 리그를 사용한다.

const ROAD_CENTER := Vector3(32.0, 0.0, 21.0)
const CAMERA_OFFSET := Vector3(-4.8, 2.9, 5.8)
const SPEED := 2.1
const CURVE_HANDLE := 0.552285
const STEERING_PROBE := 0.65

@onready var forklift: Node3D = $Forklift
@onready var camera: Camera3D = $Camera3D

var route := Curve3D.new()
var route_length := 0.0
var travel := 0.0


func _ready() -> void:
	var long_x := Vector3(9.0, 0.0, 0.0)
	var short_z := Vector3(0.0, 0.0, 4.0)
	_add_route_point(-short_z, long_x)
	_add_route_point(long_x, short_z)
	_add_route_point(short_z, -long_x)
	_add_route_point(-long_x, -short_z)
	_add_route_point(-short_z, long_x)
	route_length = route.get_baked_length()
	forklift.pose_mechanisms(0.10, 0.14, 0.0)
	_pose()


func _process(delta: float) -> void:
	travel += SPEED * delta
	_pose()


func _add_route_point(offset: Vector3, tangent: Vector3) -> void:
	var handle := tangent * CURVE_HANDLE
	route.add_point(ROAD_CENTER + offset, -handle, handle)


func _sample(distance: float) -> Vector3:
	return route.sample_baked(fposmod(distance, route_length), true)


func _pose() -> void:
	var pos := _sample(travel)
	var before := _sample(travel - STEERING_PROBE)
	var after := _sample(travel + STEERING_PROBE)
	var forward := (after - before).normalized()
	var basis := Basis.looking_at(forward, Vector3.UP, true)
	forklift.transform = Transform3D(basis, pos)
	var turn := (pos - before).signed_angle_to(after - pos, Vector3.UP)
	var steering := atan(turn * VehicleParams.WHEELBASE / STEERING_PROBE) / deg_to_rad(VehicleParams.MAX_STEER_DEG)
	forklift.pose_wheels(steering, travel)
	forklift.pose_lights(false, 0.0, true, travel / SPEED)

	var eye := pos + basis * CAMERA_OFFSET
	# 창고 벽과 트럭 적재함 사이의 열린 공간 안에서 촬영한다.
	eye.z = clampf(eye.z, 13.5, 29.0)
	var focus := pos + Vector3.UP * 1.2
	var camera_right := Basis.looking_at(focus - eye, Vector3.UP).x
	camera.look_at_from_position(eye, focus - camera_right * 2.35, Vector3.UP)
