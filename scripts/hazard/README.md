# A3 NPC·위험 이벤트 통합

[A3 세부 개발계획](../../../세부%20개발계획서/A3_NPC_위험이벤트.md)의 A3-10~14, A3-20~22 작업 결과입니다. 기존 역할별 보행 GLB와 NPC 씬을 사용합니다.

## A0 연결

- IC3에서 `Main/Npcs`에 `res://scripts/npc/npc_spawner.gd`를 연결합니다. `res://scenes/npc/npc_spawner.tscn`으로 자리를 교체해도 됩니다.
- IC4에서 `Main/Directors/HazardDirector`에 `res://scripts/hazard/hazard_director.gd`를 연결합니다. 독립 씬은 `res://scenes/npc/hazard_director.tscn`입니다.
- 두 노드 모두 기존 `setup(main)` 호출을 사용합니다. 디렉터는 로비에서 정한 `GameConfig.scenario_id`를 읽고 `shift_started`와 `shift_ended`를 구독합니다. `free_drive`에서는 배경 인원만 배치합니다.
- 미션에서 전도 유도 이벤트의 목적지를 바꿀 때는 `hazard_started`의 `meta.slot_id` 및 `meta.target_pos`를 사용합니다. HUD가 이동 중인 위험 대상의 방향을 추적할 때는 `active_events()`의 `meta.alert_target`을 사용합니다.

## 검사

```powershell
godot --path game res://scenes/test/test_a3_factory.tscn -- --a3-scenario=demo_short
godot --headless --path game --disable-render-loop --fixed-fps 10 res://scenes/test/test_a3_checks.tscn
```

검사 씬은 실제 공장 맵의 구역과 경로를 사용합니다. 자동 검사는 가짜 지게차 상태를 입력해 NPC 양보·경적·접촉, 데모 6종의 시작·해소, 시드 재현, 전화 응답·거절, 전도 및 야간 조명 결과를 확인합니다.

## A7 신규 사고 이벤트 연결

| 시나리오 항목 | 처리 |
|---|---|
| `type: "environment"`, `params.event_id`: E06·E07·E08 | `EnvironmentDirector.start_event`에 위임한다. 나머지 params는 환경 모델 기본값을 덮어쓴다. `_active`에 넣지 않으므로 `after_event`는 시작 시점부터 센다. |
| `type: "dock_hazard"` | 맵의 E02 도크에 `configure(params)`를 호출한다(`plate_secured`, `truck_chocked`, `secure_after_s`, `depart_trigger`, `depart_delay_s`, `slip_speed_kmh`). 위험 시작·종료 이벤트는 도크가 직접 보낸다. |
| 시나리오 최상위 `stacked_cargo: {from_zone, count}` | 시프트 시작 때 `from_zone`의 바닥 슬롯 화물을 같은 cargo_id의 다단 화물(E03)로 바꾼다. 랙 슬롯은 상단 박스가 위 보에 닿아 쓰지 않는다. |

- E01 배관 브리지는 맵에 항상 있다. E04는 경사로를 전진으로 내려가면, E05는 주차 브레이크를 풀고 **E 키**로 내리면 발생한다(E 키를 다시 누르면 재탑승).
- 판정 키: R09 `vehicle_rollaway`(E05), R10 `stack_top_fall`(E03)·`ramp_descent_fall`(E04), R11 `overhead_contact`·`facility_damage`(E01), R12 `dock_unsafe_entry`·`truck_bed_fall`(E02), R13 고압선(E06), R14 정전기(E07), R15 저시정(E08). 사고 확정이 같은 대상의 앞선 접촉·절차 위반을 흡수하고(`merged_into`, 감점 0), E02 이탈 뒤 5초 안의 전도도 한 건으로 감점한다.
- 검사: `godot --headless --path game --fixed-fps 60 --script res://tools/test_a7_integration.gd`
