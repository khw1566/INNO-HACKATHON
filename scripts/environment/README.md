# A7 C파트 · 환경 사고 이벤트 (E06·E07·E08)

[A7 병렬 작업 계획](../../../세부%20개발계획서/A7_신규_사고_이벤트_병렬_작업계획.md)의 에이전트 C 결과물이다. 이 폴더(`scripts/environment/`)와 `tools/test_a7c_*`, `docs/captures/a7c_*`만 C가 소유한다. 공통 판정·시나리오·리플레이 파일(`rule_engine.gd`, `rules.json`, `hazard_director.gd`, `scenarios.json`, 결과 화면)은 수정하지 않았다.

## 구성

| 파일 | 역할 |
|---|---|
| `env_hazard_model.gd` (`EnvHazardModel`) | 판정 모델. 입력은 리플레이 스냅샷의 `forklift` 객체와 틱뿐이다. `evaluate_replay(replay)`로 저장 리플레이를 다시 평가한다. |
| `environment_director.gd` (`EnvironmentDirector`) | 실시간 실행기. 그룹 `environment_director`. 녹화 중이면 `ReplayRecorder.snapshot_taken`의 스냅샷을 그대로 모델에 넣고, 녹화가 없으면 6틱마다 같은 형식으로 만든다. |
| `env_visuals.gd` | 표시 전용 노드다. 전선과 전주, 드럼과 누출 웅덩이, 유증기 구름, 접지봉, 아크·착화 섬광, 해무를 만든다. 해무는 `WorldEnvironment` 안개를 바꾸고 이벤트가 끝나면 원래 값으로 되돌린다. |

## 통합 담당 연결 방법

1. `Main/Directors` 아래에 `EnvironmentDirector` 노드를 추가한다. 다른 디렉터처럼 `setup(main)`을 호출할 수 있다.
2. 이벤트는 `start_event({"id": "<hazard_id>", "event_id": "E06"|"E07"|"E08", "params": {...}})`로 시작한다. `HazardDirector`의 시나리오 트리거(시간, 구역 진입 등)에서 이 함수를 부르면 된다. `HazardDirector._begin`에 이 타입을 직접 넣으면 기본 처리 경로가 이벤트를 `avoided`로 닫아 버리므로 넣지 않는다.
3. 시프트가 끝나면(`shift_ended`) 진행 중인 이벤트를 `outcome`과 함께 닫는다.
4. 점수 반영은 아래 "rules.json 제안"을 추가한 뒤 `RuleEngine`에서 처리한다. `RuleEngine.evaluate`에서 `EnvHazardModel.evaluate_replay(replay)["records"]` 중 `scored == true`인 항목을 위반으로 바꾸면, 실시간 판정과 재평가가 같은 결과를 낸다. 이렇게 연결하면 디렉터의 `emit_violations`를 `false`로 바꿔 HUD 위반 표시가 중복되지 않게 한다.

## 이벤트 기록 형식

디렉터가 내보내는 EventBus 이벤트:

- `hazard_started`: `{id, type, env_event_id, source: "env", params(병합된 전체 값), meta: {message, event_id, target_id}}`. HUD는 `meta.message`를 표시한다.
- 감점 대상 기록은 `violation`, 감점 없는 기록은 `proximity_alert`(`kind: "env"`)로 보낸다. 두 경우 모두 녹화된다.
- `hazard_resolved`: `{id, type, env_event_id, outcome, cause, external, response_time, records}`. `external`은 시프트 종료처럼 바깥에서 닫았는지 나타낸다. 재평가는 이 값이 참일 때만 기록된 종료 틱을 따른다.

기록 1건의 필드:

| 필드 | 내용 |
|---|---|
| `event_id`, `hazard_id`, `type` | E06·E07·E08, 시나리오 id, 위험 유형 |
| `rule_id`, `title` | 제안 규칙 번호(R11~R13)와 제목 |
| `check_id`, `judgment_type`, `severity`, `scored` | 세부 판정 키, 판정 유형(`active`·`passive`·`record`), 심각도, 감점 여부 |
| `tick` | 발생 틱. 실시간은 EventBus 틱(녹화 시 상대 틱)이고, 재평가 결과에서는 `env_tick`이다. |
| `target_id`, `cause`, `outcome` | 대상 ID, 원인, 결과 |
| `incident` | 기존 `RuleEngine`과 같은 `{tick, target_id, cause, outcome}` |
| `evidence`, `pos` | 근거 수치(이격 거리, 대전량, 가시거리 등)와 위치 |

## 이벤트별 조건

| 이벤트 | 발동 조건 | 정상 대응(`avoided`·`stopped`) | 절차 위반만(`ignored`) | 사고 확정(`collided`) |
|---|---|---|---|---|
| E06 고압선 근접 아크 | 마스트 최상단이나 화물(캐리지) 최상단과 전선 사이의 3D 거리 | 마스트·포크를 내리고 통과한다. 이격 거리가 0.8 m보다 크다. | 0.8 m 이하가 되면 `power_line_approach`(passive, warn)를 기록한다. 원인은 `mast_clearance` 또는 `load_clearance`다. | 0.35 m 이하이고 전선에 전기가 흐르면 `power_line_arc`(active, critical)를 기록하고 아크 섬광을 표시한다. 대상은 `hv_line_01`이다. |
| E07 정전기 유증기 착화 | 주행 거리에 비례해 쌓이는 대전량과 유증기 구역 진입 | 접지봉 1.6 m 안에서 주차 브레이크를 걸고 2초 정지하면 `grounding_done`이 기록되고 대전량이 0이 된다. 이후 대전량 8 이하로 진입한다. | 대전량이 8을 넘은 채 진입하면 `ungrounded_vapor_entry`(passive, warn)를 기록한다. 원인은 `ungrounded`다. | 구역 안에서 대전량 15 이상이 0.5초 이어지면 `vapor_ignition`(active, critical)을 기록한다. 원인은 `static_discharge`, 대상은 `drum_vapor_01`이다. |
| E08 해무·분진 저시정 | 가시거리 곡선(60 m에서 18초 동안 2 m로 악화, 40초 유지, 15초 회복) | 가시거리가 3 m 이하가 되면 `visibility_limited`(감점 없음)를 기록한다. 이후 정지하면 `low_visibility_stop`(감점 없음)을 기록하고 결과는 `stopped`다. | 3 m 도달 3초 뒤에도 3 km/h를 넘어 주행하면 `low_visibility_driving`(active, warn)을 기록한다. 원인은 `continued_driving`이다. | 해당 없음. 저시정 중의 충돌은 기존 R01·R10이 판정한다. |

- E08의 기상 발생 자체는 감점하지 않는다(`scored: false`). 점수에는 `low_visibility_driving`만 반영한다. 제한 구역(`zone_center`, `zone_radius`) 밖에 있으면 기상 기록만 남는다.
- 모든 이벤트는 `timeout_s`가 지나면 그때까지의 결과로 닫힌다. E06·E07은 구역을 지나쳐 벗어나면 닫히고, E08은 가시거리가 회복되면 닫힌다.

## rules.json 제안(통합 담당 결정)

```json
"R11": {"title": "고압선 접근", "severity": "warn", "checks": {"power_line_approach": "passive", "power_line_arc": "active"}},
"R12": {"title": "정전기 착화 위험", "severity": "warn", "checks": {"ungrounded_vapor_entry": "passive", "vapor_ignition": "active"}},
"R13": {"title": "저시정 운행", "severity": "warn", "checks": {"low_visibility_driving": "active"}}
```

`power_line_arc`와 `vapor_ignition`은 기록의 `severity`가 `critical`이다. 기존 `tip_over`처럼 사고 항목만 심각도를 올린다.

## 다른 담당과의 연결 지점

- **A → C(마스트 최상단)**: 스냅샷 `forklift`에 `mast_top`(월드 좌표 배열)이 있으면 그 값을 그대로 쓴다. 없으면 `fork_tip_height`로 추정한다(정지 마스트 2.2 m에 포크 높이의 0.5배를 더한다). A가 `ReplayProbe.forklift_snapshot`에 `mast_top`을 추가하면 E01과 E06이 같은 위치를 쓰게 된다.
- **B → C(배치)**: 디렉터는 시작할 때 그룹 `accident_site` 마커(B의 `scripts/map/accident/accident_sites.gd`)를 읽는다(`use_map_sites`). E06은 마커의 `line`에서 평면 경로를 가져오고, E07은 `pickup_point`를 누출원으로, `drop_point`에서 동쪽 2.5 m 지점을 접지봉으로 쓴다. 대상 ID는 마커의 `zone_id`(`e06_powerline`, `e07_drum_transfer`)다. 마커가 없으면 모델 기본 배치를 쓴다. 기본 배치는 야드 동서 주행로를 가로지르는 전선(x = 30, z 13~26.5)과 트럭 베이 동쪽의 드럼 구역(중심 47, 34.5)이다. 시나리오 `params`가 마커 값보다 우선한다.
- **전선 높이**: B 마커의 전선 높이는 4.6 m지만, 실차 리그의 마스트 최상단은 최대 약 2.95 m라서 닿을 수 없다. 그래서 평면 경로는 B 값을 쓰고, 높이는 `line_height_m`(3.2 m)으로 둔다. 원래 높이는 `params.site_line_height_m`에 남긴다. 전선을 그리는 것은 C의 `env_visuals.gd`이므로 화면과 판정의 높이가 같다.
- 높이 기준은 실차 리그의 도달 높이(최대 약 2.95 m)에 맞춘 게임 값이다. 실제 22.9 kV 차량 접근 한계(3 m)는 훈련 안내 문구에서 설명하면 된다.

## 검사

```powershell
godot --headless --path game --fixed-fps 60 --script res://tools/test_a7c_env.gd
godot --path game --resolution 1280x720 --script res://tools/test_a7c_capture.gd
```

첫 번째 검사(26건)는 이벤트별 정상 대응, 절차 위반, 사고 확정 경로를 합성 스냅샷으로 비교한다. 또 실제 `ReplayRecorder`로 녹화한 뒤 JSON 왕복을 거친 리플레이를 재평가해서, 실시간 기록과 발생 틱·대상·원인·결과·해소 결과가 같은지 대조한다. 두 번째는 렌더링 캡처로, `docs/captures/a7c_*.png`를 만든다.
