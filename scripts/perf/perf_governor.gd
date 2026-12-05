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
const AUTHORED_CAST_SHADOW := &"perf_authored_cast_shadow"
## 낮음·중간에서 그림자를 그리지 않을 작은 물체(월드 AABB 최장 변, m)와 배경 묶음 노드 이름.
## Intel UHD 1600x900 측정(F1-3): 그림자를 끄면 드로우콜 513→363, 41→54 FPS. 그림자 패스 비용이 크다.
const SMALL_CASTER_M := 0.6
const SCENERY_NODE := "Scenery"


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
	_apply_shadow_casters(scope, level < SHADOW_DISTANCE.size() - 1)
	var scale: float = LodSettings.DISTANCE_SCALES[level]
	for geometry: GeometryInstance3D in scope.find_children("*", "GeometryInstance3D", true, false):
		if geometry.visibility_range_end <= 0.0:
			continue
		if not geometry.has_meta(AUTHORED_VISIBILITY_END):
			geometry.set_meta(AUTHORED_VISIBILITY_END, geometry.visibility_range_end)
			geometry.set_meta(AUTHORED_FADE_MARGIN, geometry.visibility_range_end_margin)
		geometry.visibility_range_end = float(geometry.get_meta(AUTHORED_VISIBILITY_END)) * scale
		geometry.visibility_range_end_margin = float(geometry.get_meta(AUTHORED_FADE_MARGIN)) * scale


## reduce=true: 배경(Scenery) 아래 전부와 작은 물체의 그림자 투영을 끈다. false면 원래 설정으로 되돌린다.
func _apply_shadow_casters(scope: Node, reduce: bool) -> void:
	var scenery: Array[Node] = scope.find_children(SCENERY_NODE, "Node3D", true, false)
	for geometry: GeometryInstance3D in scope.find_children("*", "GeometryInstance3D", true, false):
		if not geometry.has_meta(AUTHORED_CAST_SHADOW):
			if geometry.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				continue
			geometry.set_meta(AUTHORED_CAST_SHADOW, geometry.cast_shadow)
		var authored: int = geometry.get_meta(AUTHORED_CAST_SHADOW)
		var off := reduce and (_is_small(geometry) or scenery.any(func(n: Node) -> bool: return n.is_ancestor_of(geometry)))
		# 그림자 전용 대리 메시(나무 수관 구 등)는 그림자를 끄면 흰 구가 그대로 보이므로 숨긴다.
		if authored == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			geometry.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			geometry.visible = not off
			continue
		geometry.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if off else authored as GeometryInstance3D.ShadowCastingSetting


static func _is_small(geometry: GeometryInstance3D) -> bool:
	if geometry is MultiMeshInstance3D:
		return false
	var size := geometry.get_aabb().size * geometry.global_basis.get_scale().abs()
	return maxf(size.x, maxf(size.y, size.z)) < SMALL_CASTER_M


func physics_profile() -> Dictionary:
	return ReplayRecorder.physics_profile()
