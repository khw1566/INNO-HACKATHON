# A7 B파트 · E01 마스트 상단 충돌, E02 화물 트럭 적재함 이탈

[A7 작업계획](../../../../세부%20개발계획서/A7_신규_사고_이벤트_병렬_작업계획.md)의 에이전트 B(맵·도크) 결과다. 공통 판정·시나리오·리플레이 파일(`rules.json`, `rule_engine.gd`, `hazard_director.gd`, `scenario_loader.gd`, `scripts/replay/`)은 건드리지 않았다. 아래 이벤트를 판정에 연결하는 일은 통합 담당이 한다.

## 파일

| 파일 | 내용 |
|---|---|
| `mast_top_probe.gd` | 차량 자세가 반영된 마스트·적재물 최상단 점. 차량에 `get_mast_top()`이 생기면(에이전트 A) 그 값을 먼저 쓴다. |
| `overhead_structure.gd` | E01 배관 브리지(높이 제한 구조물). 접촉과 파손을 판정한다. |
| `dock_bay.gd` | E02 이동식 도크 경사로, 도크 연결판, 카고 트럭 충돌체, 신호등, 조기 출발을 구현한다. |
| `accident_sites.gd` | 맵 배치 표. E01·E02 구조물을 만들고 E06·E07 구역 마커를 둔다. |
| `../factory_map.gd` | `build_accident_sites`(기본 true), `get_accident_sites()`를 추가했다. |

## 맵 배치(맵 좌표)

| 이벤트 | zone_id | 위치 |
|---|---|---|
| E01 | `e01_pipe_bridge` | 창고 셔터 1 바깥 (22, 0, 15). 동서 경간 7 m, 보 하단 2.40 m. 남북으로 통과한다. |
| E02 | `e02_dock_bay` | 남쪽 펜스 앞. 적재함 뒤끝 (14.0, 0, 40.8), 경사로 아래끝 x≈28.9, 접근 구역 x 28.9~34.9. 연결판 구역 ID `e02_dock_plate`. |
| E06 | `e06_powerline` | 에이전트 C용. 전선 (40, 3.2, 38.5)→(68, 3.2, 38.5), 22.9 kV, 접근 구역 rect (40, 36.6, 28, 3.8). C 요청으로 높이를 3.2 m로 맞췄다. |
| E07 | `e07_drum_transfer` | 에이전트 C용. rect (44, 14, 7, 12), pickup (47.5, 0, 15.5), drop (47.5, 0, 24). |

모든 현장 노드는 그룹 `accident_site`와 메타 `event_id`·`zone_id`를 가진다. `map.get_accident_sites()`는 노드 없이 같은 표를 돌려준다.

## E01 판정

마스트 최상단 점(적재 중이면 적재물 윗면 포함)이 보 하단 체적에 들어오면 접촉이다.

- **접촉** 시 보가 버틴다. 차량의 보 쪽 속도 성분을 없애므로 차량은 보 앞에서 멈춘다.
- **파손**은 다음 중 하나다. 접촉 순간 보 쪽 속도가 3.0 km/h 이상이거나, 접촉 상태에서 1.0 s 넘게 계속 밀거나, 구조물 아래에서 0.4 s 넘게 포크를 계속 올린 경우다. 파손되면 배관이 꺾여 처지고 파편이 떨어진다. 이후에는 막지 않는다. 파편은 바닥과만 충돌한다.

이벤트는 모두 `collision` 시그널이다(현재 `rule_engine`은 `kind`가 npc·rack이 아니면 무시한다).

| 단계 | kind | result | 주요 필드 |
|---|---|---|---|
| 접촉 | `overhead_structure` | `contact` | `event_id:"E01"`, `target_id`/`other_id:"e01_pipe_bridge"`, `cause`(`mast_raised`·`load_too_high`·`lift_under_structure`), `speed_kmh`, `impulse`, `approach`(north·south·below), `clearance_m`, `top_m`, `lift`, `pos` |
| 파손 | `facility_damage` | `damaged` | 같은 필드. 고속 충돌이면 접촉과 같은 틱이다. |

## E02 판정

신호등은 연결판 고정, 트럭 고임목, 트럭 정지가 모두 갖춰지면 초록이다. 기본 설정은 안전 상태(초록)이며 이벤트가 없다. 시나리오는 `dock.configure({...})`로 위험 상태를 만든다.

| 키 | 기본 | 뜻 |
|---|---|---|
| `plate_secured` | true | false면 연결판 미고정. `slip_speed_kmh`(2.5) 이상으로 연결판에 오르면 립이 빠지고 판이 떨어진다. 그보다 느리면 2 cm 밀리기만 한다. |
| `truck_chocked` | true | false면 `depart_trigger` 뒤 `depart_delay_s` 후 트럭이 앞으로 최대 3 m 움직인다. |
| `depart_trigger` | `plate_entry` | `plate_entry`·`bed_entry`·`approach` |
| `secure_after_s` | -1 | 0 이상이면 위험 시작 후 그 시간이 지나면 작업자가 고정과 고임목 설치를 마치고 신호가 초록으로 바뀐다(대기 경로). |

**사고 확정**은 지게차가 경사로·적재함 높이에 있을 때 바퀴 허브 아래 지지면이 0.75 m 넘게 사라진 상태가 2틱 이어진 첫 틱이다.

| 시점 | 시그널 | 주요 필드 |
|---|---|---|
| 신호 빨강일 때 접근 구역 진입 | `hazard_started` | `id:"e02_dock_bay"`, `type:"dock_transfer"`, `event_id:"E02"`, `target_id:"e02_cargo_truck"`, `cause`, `meta{plate_secured, truck_chocked, depart_trigger, secure_after_s, slip_speed_kmh}` |
| 빨강에서 연결판 진입(절차 위반) | `zone_entered` | `who:"forklift"`, `zone_id:"e02_dock_plate"`, `event_id:"E02"`, `result:"procedure_violation"`, `signal_state:"red"`, `cause`(`plate_unsecured`·`truck_unchocked`·`truck_early_departure`), `speed_kmh` |
| 사고 확정 | `collision` | `kind:"truck_bed_fall"`, `result:"support_lost"`, `other_id`/`target_id:"e02_cargo_truck"`, `cause`(`plate_unsecured`·`truck_early_departure`·`edge_drive_off`), `wheel`, `location`(ramp·dock_plate·truck_bed), `plate_state`, `truck_offset_m` |
| 종료 | `hazard_resolved` | `outcome`: `collided`(사고), `ignored`(위반만), `avoided`(대기 후 진입·미진입), `response_time`. 구역을 30틱 벗어나거나 `shift_ended`에서 닫힌다. |

## 통합 담당에게 제안(미적용)

`rules.json`에 아래 항목을 추가하고 `rule_engine._event()`에서 위 kind를 매핑하는 방식을 제안한다. 키 이름은 통합 담당이 확정한다.

```json
"R11": {"title": "시설물 상단 충돌", "severity": "warn", "checks": {"overhead_contact": "active", "facility_damage": "active"}},
"R12": {"title": "도크 적재함 진입 절차", "severity": "warn", "checks": {"dock_unsafe_entry": "passive", "truck_bed_fall": "active"}}
```

- `facility_damage`와 `truck_bed_fall`은 critical로 올려 `_add_incident`로 기록한다. incident의 target_id·cause·outcome에 위 필드를 그대로 쓴다.
- 같은 E01 사고에서 접촉과 파손이 함께 나오면 파손 한 건만 감점하고 접촉은 경고로 남기는 것을 권한다.
- E02 사고 뒤 차량 전도(`tip_over`, R03)가 이어질 수 있다. 같은 사고로 묶을지 정해야 한다.

## 리플레이

두 구조물 모두 `get_snapshot()`·`apply_snapshot(d)`·`reset_state()`를 제공한다. 재생 중에는 `events_enabled = false`로 두고 `set_physics_process(false)` 후 스냅숏만 적용하면 된다. 재시뮬레이션(입력 재생) 경로에서는 상태가 차량 상태와 틱만으로 정해지므로 같은 이벤트가 다시 나온다.

## 에이전트 A 연결

`mast_top_probe.gd`는 차량의 `get_mast_top()`을 먼저 찾는다. 반환값이 `Vector3`(최상단 중심)이면 양옆 ±0.36 m 점을 더한다. `{"point", "half_width"}`나 `{"points": [...]}` 형식도 받는다. 없으면 리그 메시로 계산한다. 실측값은 lift 0/0.5/1에서 2.125/2.453/2.816 m다.

## 검사

```powershell
godot --headless --path game --fixed-fps 60 --script res://tools/test_a7b_e01.gd
godot --headless --path game --fixed-fps 60 --script res://tools/test_a7b_e02.gd
godot --headless --path game --fixed-fps 60 --script res://tools/test_a7b_map.gd
```

- E01은 다섯 경로를 검사한다. 최상단 탐지, 포크를 내리고 통과(무사), 올린 채 저속 접촉(접촉만·정지), 올린 채 6 km/h 충돌(파손), 아래에서 포크 상승(접촉 후 파손)이다.
- E02도 다섯 경로를 검사한다. 초록 신호 진입(무사), 연결판 미고정 5 km/h(사고), 미고정 1.5 km/h(위반만, ignored), 트럭 조기 출발(사고), 신호 대기 후 진입(avoided)이다.
