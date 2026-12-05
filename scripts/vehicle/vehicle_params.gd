class_name VehicleParams
extends RefCounted
## 지게차 물리 파라미터(A2-00). 상수만 둔다. 난이도별로 달라지는 값은 data/difficulty.json.
## 좌표: 루트 = 앞액슬 중심 지면점, +Z = 포크 전방, +X = 운전자 왼쪽(전체 계획서 2장).

# --- 질량·무게중심 ---
const MASS := 2600.0  # kg, 1.5 t급 엔진식
const CENTER_OF_MASS := Vector3(0.0, 0.55, -0.95)  # 카운터웨이트 쪽
const RATED_LOAD := 1500.0  # kg @ 하중 중심 0.5 m
const LOAD_CENTER := 0.5  # m
const GRAVITY := 9.8

# --- 바퀴(허브 위치는 외부 에셋·플레이스홀더와 동일) ---
const WHEEL_NAMES := ["FL", "FR", "RL", "RR"]
const WHEEL_HUBS := {
	"FL": Vector3(0.66, 0.38, 0.0), "FR": Vector3(-0.66, 0.38, 0.0),
	"RL": Vector3(0.49, 0.29, -1.55), "RR": Vector3(-0.49, 0.29, -1.55),
}
const FRONT_RADIUS := 0.38
const REAR_RADIUS := 0.285
const WHEELBASE := 1.55
const REAR_HALF_TRACK := 0.49
const FRONT_HALF_TRACK := 0.66

# --- 서스펜션(A2-12) ---
const SPRING_K := 90000.0  # N/m
const SPRING_C := 7000.0  # N·s/m
const SUSPENSION_TRAVEL := 0.10  # m, 휴지 길이
const RAY_LIFT := 0.30  # 레이 시작을 허브 위로 올리는 양(살짝 박혀도 접지 유지)
## 정지 평형에서 루트가 지면보다 이만큼 아래(타이어 눌림). 플레이스홀더 포크가 lift 0에서
## 팔레트 포켓(상단 0.128 m)에 들어가도록 둔 값. A0가 포크 하단을 낮추면 0으로 되돌린다.
const RIDE_OFFSET := -0.03

# --- 구동·제동(A2-13) ---
## 계획서 초안 14 kN/18 kN은 목표 거동(0→10 km/h 약 4 s, 10→0 제동 약 2 m)과 맞지 않아
## 거동 기준으로 조정했다. 구동력은 최고속 근처에서 1 − (v/vmax)³로 줄고, 액셀 응답은
## ENGINE_SPOOL_RATE로 늦춘다. 5.2 kN은 1.5 t 적재 상태로 10% 경사로를 오를 수 있는 값.
const DRIVE_FORCE_MAX := 5200.0  # N, 전륜 합계
const ENGINE_SPOOL_RATE := 0.6  # 1/s, 구동력 단계 상승 속도
const ENGINE_IDLE_RPM := 850.0
const ENGINE_MAX_RPM := 2600.0
const BRAKE_FORCE_MAX := 4000.0  # N, 4륜 합계(엔진 브레이크 1.5 kN 별도)
const ENGINE_BRAKE_FORCE := 1500.0  # N, 액셀 오프
const ROLLING_RESIST := 0.012  # 수직력 비율
const PARKING_GRIP := 30000.0  # N per m/s, 주차 브레이크 정지 마찰
const MAX_SPEED_FWD_KMH := 19.0
const MAX_SPEED_REV_KMH := 4.5
const FORWARD_GEAR_SPEEDS := [3.0, 6.0, MAX_SPEED_FWD_KMH]
const REVERSE_GEAR_SPEEDS := [2.0, 3.2, MAX_SPEED_REV_KMH]
const STOP_SPEED := 0.25  # m/s 이하에서 제동은 속도 비례(떨림 방지)

# --- 조향·횡력(A2-14) ---
const MAX_STEER_DEG := 41.0
const LATERAL_STIFFNESS := 25000.0  # N per m/s
const TIRE_MU := 0.9

# --- 자세 보조(A2-15) ---
const ASSIST_RESTORE := 60000.0  # N·m/rad (stability_assist 1.0 기준)
const ASSIST_DAMP := 9000.0  # N·m·s/rad
const ASSIST_YAW_DAMP := 600.0  # 저속 요 떨림 감쇠

# --- 유압(A2-20) ---
const LIFT_RATE_EMPTY := 0.35  # 1/s
const LIFT_RATE_LOADED := 0.25
const LOWER_RATE := 0.45
const TILT_RATE := 0.6
const SHIFT_RATE := 0.8
const LIFT_STAGE_TRAVEL := 0.75  # lift 1 ↔ 스테이지 0.75 m(포크 1.5 m)
const MAX_TILT_DEG := 8.0

# --- 적재(A2-22~24) ---
const POCKET_CENTER_X := 0.30
const POCKET_HALF_W := 0.175
const POCKET_TOP_DEFAULT := 0.128  # 팔레트 바닥에서 포켓 상단(갑판 하면)
const PALLET_HALF_DEPTH := 0.55
const MIN_INSERT := 0.36  # m, 양쪽 포크가 팔레트 안으로 들어간 최소 깊이
const ATTACH_TOL := 0.025  # 포크 상면 ≥ 포켓 상단 − 이 값
const DETACH_GAP := 0.03  # 팔레트 하면 아래 지지면 거리
const SLOT_SNAP := 0.4  # m, pallet_slot 판정 거리
const FALL_TILT := -0.6  # 전경(음수) 임계
const FALL_HEIGHT := 0.5
const FALL_DECEL := 3.0  # m/s²
const FALL_IMPACT := 9000.0  # N·s 근사 충격량

# --- 전도(A2-30~31) ---
const TIP_ACCEL_TAU := 0.15  # s, 가속도 저역통과
## 들린 하중이 마스트를 흔들어 횡가속을 키우는 효과(게임 근사): 1 + k × 포크높이 × 하중/1000.
const MAST_SWAY_K := 1.2  # 높이 든 하중의 마스트 휨에 의한 횡가속 증폭(1.2 m·1 t에서 약 2.4배). 전도는 하중+포크 상승 때만 가능
const TIP_ACCEL_MAX_G := 0.8  # 타이어 접지력 한계. 이보다 큰 수평 가속(충돌·접촉 튐)은 전도 모멘트로 쓰지 않는다
const TIP_MAST_COM_RISE := 0.12  # m, 최대 높이에서 상승하는 무부하 무게중심
const TIP_HOLD := 0.25  # s
## 실제 전도는 화물을 싣고 포크를 이 높이 이상 든 상태에서만 일어난다. 그 밖에는 안정 여유가 줄어도 경고만 약하게 표시한다.
const TIP_MIN_LOAD_KG := 100.0
const TIP_MIN_FORK_M := 0.6  # m, 지면 기준 포크 높이
const TIP_IDLE_RISK_SCALE := 0.6  # 전도 불가 상태의 위험도 배율(경고 기준 아래로 유지)
const TIP_WARN := 0.7
const TIP_HIGH_FORK_M := 1.20
const TIP_HIGH_SPEED_KMH := 15.0
const TIP_SHARP_STEER := 0.65  # 속도별 조향 보정 전 입력 비율
const TIP_ROLL_IMPULSE := 5200.0  # N·m·s
const TIP_ROLL_TORQUE := 16000.0  # N·m
const TIP_WHEEL_RELEASE_DEG := 45.0
const TIP_ROLL_RELEASE_DEG := 65.0
const TIP_SETTLE_TIMEOUT := 5.0  # s
const TIP_VIEW_SECONDS := 2.0

# --- 센서·이벤트(A2-33~34) ---
const PROXIMITY_RADIUS := 3.0
const PROXIMITY_ALERT := 2.0
const PROXIMITY_REARM := 3.0
const PROXIMITY_PERIOD := 0.1
const COLLISION_MIN_IMPULSE := 300.0
const COLLISION_COOLDOWN := 1.0
## 차체 평면 외곽(로컬 XZ, 포크 포함) – 근접 거리 계산용.
const FOOTPRINT_MIN := Vector2(-0.62, -2.05)
const FOOTPRINT_MAX := Vector2(0.62, 1.55)
