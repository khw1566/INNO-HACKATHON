extends RefCounted
## 원본: Excavator-Simulation/site-prototype/scripts/lod_settings.gd
## 역할: 거리별 디테일(LOD) 설정. A5가 apply_viewport()를 메인·리플레이 씬에서 호출한다.

const CabViewSettings = preload("res://scripts/ui/cab_view_settings.gd")
const SECTION := "graphics"
const OPTION := ["lod_quality", "거리별 디테일 (LOD)", ["낮음", "중간", "높음"], 1]
const MESH_THRESHOLDS := [2.5, 1.0, 0.5]
const DISTANCE_SCALES := [0.65, 1.0, 1.35]


static func level(config: ConfigFile) -> int:
	return CabViewSettings.option(config, SECTION, OPTION)


static func apply_viewport(viewport: Viewport, quality: int) -> void:
	viewport.mesh_lod_threshold = MESH_THRESHOLDS[quality]
