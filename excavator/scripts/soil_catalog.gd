extends RefCounted
## Game tuning. Volumes are in m³ and constituent sizes are nominal screen sizes.

const DEFAULT := "loam"
const CONTAMINATED := ["contaminated_fines", "contaminated_clod"]
# label, size (mm), apparent density (kg/m³)
const PARTICLES := {
	"fines": ["고운 흙", 3, 1550],
	"sand": ["모래", 5, 1650],
	"clay_clod": ["점토 덩어리", 48, 1900],
	"organic": ["유기물", 22, 850],
	"fine_gravel": ["잔자갈", 18, 1770],
	"coarse_gravel": ["굵은 자갈", 55, 1900],
	"stone": ["돌", 120, 2200],
	"concrete": ["콘크리트 파편", 76, 2100],
	"brick": ["벽돌 파편", 52, 1620],
	"metal": ["혼합 고철", 104, 2860],
	"wood": ["목재 조각", 115, 480],
	"contaminated_fines": ["오염 미세토", 3, 1660],
	"contaminated_clod": ["오염 토괴", 68, 1870],
	"asphalt": ["아스팔트 파쇄물", 65, 2030],
	"slate": ["풍화암 조각", 94, 2240],
	"riprap": ["사석", 180, 2390],
}
# rut_m is the center depression limit. shoulder is the displaced share.
# traction and dig_rate are relative multipliers. Repose is a slope in degrees.
const PROFILES := {
	"loam": { "label":"일반 토사", "tint":Color(1.0, 0.95, 0.86), "rut_m":0.047, "shoulder":0.44, "traction":0.96, "dig_rate":1.0, "repose_deg":35.0,
		"recipe":{"fines":0.58, "sand":0.16, "clay_clod":0.13, "fine_gravel":0.10, "organic":0.03}, "tier":1, "work":"기초 굴착·적치" },
	"loose_sand": { "label":"느슨한 모래", "tint":Color(1.0, 1.0, 0.64), "rut_m":0.084, "shoulder":0.72, "traction":0.84, "dig_rate":1.24, "repose_deg":31.0,
		"recipe":{"sand":0.90, "fines":0.06, "fine_gravel":0.04}, "tier":1, "work":"모래 운반·되메우기" },
	"wet_mud": { "label":"포화 진흙", "tint":Color(0.59, 0.53, 0.44), "rut_m":0.115, "shoulder":0.79, "traction":0.67, "dig_rate":0.76, "repose_deg":21.0,
		"recipe":{"fines":0.42, "clay_clod":0.43, "organic":0.10, "sand":0.05}, "tier":2, "work":"저접지 지반 통과·배수" },
	"compact_clay": { "label":"다진 점토", "tint":Color(0.89, 0.58, 0.45), "rut_m":0.026, "shoulder":0.34, "traction":0.91, "dig_rate":0.69, "repose_deg":43.0,
		"recipe":{"clay_clod":0.69, "fines":0.22, "fine_gravel":0.09}, "tier":2, "work":"좁은 트렌치·배수로 굴착" },
	"graded_gravel": { "label":"다짐 자갈", "tint":Color(0.73, 0.79, 0.83), "rut_m":0.013, "shoulder":0.23, "traction":0.99, "dig_rate":0.84, "repose_deg":39.0,
		"recipe":{"fine_gravel":0.46, "coarse_gravel":0.40, "sand":0.11, "fines":0.03}, "tier":2, "work":"쇄석 포설·노반 고르기" },
	"rocky_fill": { "label":"돌 혼합 흙", "tint":Color(0.83, 0.77, 0.65), "rut_m":0.039, "shoulder":0.52, "traction":0.88, "dig_rate":0.59, "repose_deg":40.0,
		"recipe":{"fines":0.30, "sand":0.12, "fine_gravel":0.09, "coarse_gravel":0.18, "stone":0.31}, "tier":2, "work":"돌 골라내기·암석용 버킷 작업" },
	"contaminated_fill": { "label":"오염된 흙", "tint":Color(0.54, 0.57, 0.51), "rut_m":0.058, "shoulder":0.56, "traction":0.82, "dig_rate":0.79, "repose_deg":33.0,
		"recipe":{"contaminated_fines":0.61, "contaminated_clod":0.19, "sand":0.08, "coarse_gravel":0.08, "metal":0.04}, "tier":3, "work":"오염토 분리·격리 적치" },
	"demolition_fill": { "label":"건설폐기물 혼합 흙", "tint":Color(0.78, 0.78, 0.72), "rut_m":0.029, "shoulder":0.42, "traction":0.83, "dig_rate":0.56, "repose_deg":42.0,
		"recipe":{"fines":0.25, "sand":0.10, "concrete":0.27, "brick":0.19, "metal":0.06, "wood":0.06, "stone":0.07}, "tier":3, "work":"콘크리트·벽돌·고철 회수" },
	"organic_topsoil": { "label":"유기질 표토", "tint":Color(0.60, 0.55, 0.43), "rut_m":0.077, "shoulder":0.47, "traction":0.76, "dig_rate":1.13, "repose_deg":29.0,
		"recipe":{"fines":0.54, "organic":0.26, "clay_clod":0.12, "sand":0.08}, "tier":2, "work":"표토 박리·복토" },
	"recycled_base": { "label":"재생 노반 혼합재", "tint":Color(0.60, 0.65, 0.72), "rut_m":0.018, "shoulder":0.28, "traction":0.95, "dig_rate":0.62, "repose_deg":38.0,
		"recipe":{"concrete":0.27, "asphalt":0.28, "fine_gravel":0.27, "sand":0.12, "fines":0.06}, "tier":3, "work":"재생 골재 분급·정밀 평탄화" },
	"weathered_rock": { "label":"풍화암 혼합층", "tint":Color(0.84, 0.69, 0.56), "rut_m":0.015, "shoulder":0.21, "traction":0.89, "dig_rate":0.40, "repose_deg":46.0,
		"recipe":{"slate":0.45, "stone":0.28, "coarse_gravel":0.15, "fines":0.12}, "tier":4, "work":"강화 치형·중부하 굴착" },
	"riprap_fill": { "label":"사석 성토층", "tint":Color(0.69, 0.71, 0.68), "rut_m":0.010, "shoulder":0.13, "traction":0.79, "dig_rate":0.35, "repose_deg":44.0,
		"recipe":{"riprap":0.56, "stone":0.24, "coarse_gravel":0.12, "fines":0.08}, "tier":4, "work":"고하중 버킷·사석 호안 작업" },
}

# Native work-yard plots in Godot X/Z metres. A positive mound height makes a stockpile.
const PLOTS := {
	"loose_sand": [Rect2(-2.7,-4.6,4.8,3.9), 0.0],
	"wet_mud": [Rect2(2.8,-4.4,4.3,4.0), 0.0],
	"compact_clay": [Rect2(-9.0,-3.5,4.7,5.1), 0.0],
	"graded_gravel": [Rect2(-1.8,-11.5,6.1,4.3), 0.0],
	"rocky_fill": [Rect2(-6.55,5.8,3.10,4.10), 0.0],
	"demolition_fill": [Rect2(5.8,6.55,4.2,3.6), 0.44],
	"contaminated_fill": [Rect2(10.65,6.55,3.8,3.6), 0.36],
}


static func add_scaled(target: Dictionary, source: Dictionary, scale: float) -> void:
	for kind: String in source:
		target[kind] = float(target.get(kind,0.0))+float(source[kind])*scale


static func quantity(mix: Dictionary, max_mm := INF) -> float:
	var volume := 0.0
	for kind: String in mix:
		if PARTICLES[kind][1]<=max_mm:
			volume += float(mix[kind])
	return volume


static func sample(mix: Dictionary, volume: float, max_mm := INF) -> Dictionary:
	var result := {}
	var available := quantity(mix,max_mm)
	if volume>0.0 and available>0.0:
		var share := minf(1.0,volume/available)
		for kind: String in mix:
			if PARTICLES[kind][1]<=max_mm:
				result[kind] = float(mix[kind])*share
	return result


static func subtract(target: Dictionary, taken: Dictionary) -> void:
	for kind: String in taken:
		var left := float(target[kind])-float(taken[kind])
		if left<=0.000000001:
			target.erase(kind)
		else:
			target[kind] = left


static func mass_kg(mix: Dictionary) -> float:
	var mass := 0.0
	for kind: String in mix:
		mass += float(mix[kind])*float(PARTICLES[kind][2])
	return mass


static func contaminated_volume(mix: Dictionary) -> float:
	return float(mix.get(CONTAMINATED[0],0.0))+float(mix.get(CONTAMINATED[1],0.0))
