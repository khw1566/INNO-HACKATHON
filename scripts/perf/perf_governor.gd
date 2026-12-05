extends Node
## 공통 그래픽 품질 설정을 적용하고 녹화 헤더에 현재 물리 설정을 제공한다.

const LodSettings := preload("res://scripts/ui/lod_settings.gd")
const CabViewSettings := preload("res://scripts/ui/cab_view_settings.gd")
const SHADOW_DISTANCE := [30.0, 50.0, 80.0]
const SHADOW_MODES := [
	DirectionalLight3D.SHADOW_ORTHOGONAL,
	DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS,
	DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS,
]
const AUTHORED_VISIBILITY_END := &"perf_authored_visibility_end"
const AUTHORED_FADE_MARGIN := &"perf_authored_fade_margin"


func _enter_tree() -> void:
	add_to_group(ReplayRecorder.GROUP_PERF)


func _ready() -> void:
	var config := ConfigFile.new()
	config.load(CabViewSettings.PATH)
	apply_quality(LodSettings.level(config))


func apply_quality(quality: int) -> void:
	var level := clampi(quality, 0, SHADOW_DISTANCE.size() - 1)
	var scope := get_parent()
	LodSettings.apply_viewport(get_viewport(), level)
	for light: DirectionalLight3D in scope.find_children("*", "DirectionalLight3D", true, false):
		light.directional_shadow_max_distance = SHADOW_DISTANCE[level]
		light.directional_shadow_mode = SHADOW_MODES[level]
	var scale: float = LodSettings.DISTANCE_SCALES[level]
	for geometry: GeometryInstance3D in scope.find_children("*", "GeometryInstance3D", true, false):
		if geometry.visibility_range_end <= 0.0:
			continue
		if not geometry.has_meta(AUTHORED_VISIBILITY_END):
			geometry.set_meta(AUTHORED_VISIBILITY_END, geometry.visibility_range_end)
			geometry.set_meta(AUTHORED_FADE_MARGIN, geometry.visibility_range_end_margin)
		geometry.visibility_range_end = float(geometry.get_meta(AUTHORED_VISIBILITY_END)) * scale
		geometry.visibility_range_end_margin = float(geometry.get_meta(AUTHORED_FADE_MARGIN)) * scale


func physics_profile() -> Dictionary:
	return ReplayRecorder.physics_profile()
