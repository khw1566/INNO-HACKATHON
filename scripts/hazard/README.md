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
