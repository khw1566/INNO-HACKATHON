extends RefCounted
## 원본: Excavator-Simulation/site-prototype/scripts/cab_view_settings.gd
## 역할: 1인칭 시점 설정 항목과 user://settings.cfg 경로.

const PATH := "user://settings.cfg"
const SECTION := "gameplay"
const FOV := [58.0,65.0,72.0,78.0]
const SENSITIVITY := [0.5,0.7,1.0]
const MOUSE_SENSITIVITY := [0.5, 0.7, 1.0, 1.3]
const JOYSTICK_DEADZONE := [0.05, 0.10, 0.15, 0.20]
const OPTIONS := [
	["cab_stabilization","1인칭 수평 안정화",["끄기","켜기"],1],
	["cab_fov","1인칭 시야각 (세로)",["58°","65°","72°","78°"],1],
	["cab_sensitivity","1인칭 둘러보기 감도",["50%","70%","100%"],1],
]

static var mouse_sensitivity := 1.0
static var joystick_deadzone := 0.10


static func option(config: ConfigFile, section: String, field: Array) -> int:
	var value: Variant = config.get_value(section,field[0],field[3])
	return value if value is int and value>=0 and value<field[2].size() else field[3]
