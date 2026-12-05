extends RefCounted

const CabViewSettings = preload("res://excavator/scripts/cab_view_settings.gd")
const SECTION := "graphics"
const OPTION := ["lod_quality", "거리별 디테일 (LOD)", ["낮음", "중간", "높음"], 1]
const MESH_THRESHOLDS := [2.5, 1.0, 0.5]
const DISTANCE_SCALES := [0.65, 1.0, 1.35]


static func level(config: ConfigFile) -> int:
	return CabViewSettings.option(config, SECTION, OPTION)


static func apply_viewport(viewport: Viewport, quality: int) -> void:
	viewport.mesh_lod_threshold = MESH_THRESHOLDS[quality]
