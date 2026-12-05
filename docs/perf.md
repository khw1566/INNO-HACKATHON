# A5 리플레이 및 성능 검증

## 그래픽 품질과 물리 기록

`PerfGovernor`는 `user://settings.cfg`의 거리별 디테일 설정을 읽는다. 낮음, 중간, 높음에 따라 메시 LOD 임계값, 맵에서 지정한 가시 거리, 태양 그림자 거리와 분할 수를 적용한다. 이 값들은 렌더링에만 사용한다.

리플레이 헤더의 `perf_profile`에는 물리 틱 주기, 물리 엔진, Jolt 침투 허용치를 기록한다. NPC 처리 주기를 줄이려면 A3의 업데이트 주기 API와 재시뮬레이션 검증이 필요하다. 화물 수면 상태는 물리 엔진이 관리한다.

`PerfOverlay`에서 F9를 누르면 FPS, 프레임 시간, 물리 처리 시간, 드로우콜, 렌더링 프리미티브, 활성 RigidBody 수가 표시된다. 렌더링 프리미티브에는 궤적 선도 포함된다.

## 1080p 측정

프로젝트 상위 폴더에서 Godot 4.7.2 콘솔 실행 파일로 실행한다.

```powershell
godot --path game --fullscreen --resolution 1920x1080 --script res://tools/test_a5_perf.gd
```

검사는 중간 LOD에서 `demo_short`의 10,800 물리 틱 동안 실제 차량에 자동 입력을 준다. 메인 씬의 NPC와 위험 이벤트를 사용하고 시프트 자동 종료는 끈다. 초당 평균 프레임 수는 전체 프레임 수와 시간을 사용한다. 1% 최저 FPS는 가장 느린 1% 프레임의 평균 시간을 FPS로 환산한다. 목표는 평균 60 FPS, 1% 최저 45 FPS, 평균 물리 처리 3 ms 이하다.

첫 측정에서는 Intel UHD Graphics, Vulkan Forward+, 1920×1055 창 모드에서 위험 이벤트 6건이 발생했다. 평균 40.07 FPS, 1% 최저 13.34 FPS, 평균 물리 처리 8.341 ms였다.

중간 품질의 태양 그림자를 2분할로 조정한 뒤 같은 PC의 1920×1080 전체 화면에서 180.04초를 측정했다. 10,800틱 동안 프레임 7,146개를 기록했고 위험 이벤트 6건이 발생했다.

| 지표 | 측정값 | 목표 |
| --- | ---: | ---: |
| 평균 FPS | 39.69 | 60 이상 |
| 1% 최저 FPS | 25.11 | 45 이상 |
| 평균 물리 처리 시간 | 7.104 ms | 3 ms 이하 |
| 최대 물리 처리 시간 | 201.515 ms | |

## 리플레이 검증

- 실제 차량으로 60초를 녹화했다. 스냅샷 601개와 누적 체크섬을 검증했으며, 녹화 처리는 평균 0.091 ms, 최대 6.565 ms였다.
- 스냅샷 시점의 차량 위치 오차가 1 mm 이내였고, 4배속 재생에서 마지막 틱까지 이동했다. 3D 씬에서 A2 카메라, 궤적, NPC·화물 표시, F9 오버레이를 확인했다.
- 0틱부터 녹화한 60초 검사에서는 보정 없이 601/601개 스냅샷이 일치했다. 시동 입력이 녹화 시작 전에 발생한 기록에서는 재시뮬레이션에 필요한 초기 입력이 빠져 일치율이 0%였다.

## 통합

- A0는 메인 씬의 `Directors/Recorder` 슬롯에 `scripts/replay/recorder.gd`를 붙인다. 메인 루트에는 `scripts/perf/perf_governor.gd` 노드와 `scripts/perf/perf_overlay.gd` CanvasLayer를 추가한다.
- A4는 `scripts/replay/replay_stage.tscn`을 뷰어의 3D 씬으로 인스턴스하고 `stage.player`, `stage.trail`, `stage.vehicle`, `stage.camera_rig`를 사용한다. `player.load()` 및 `player.load_data()`가 화물과 궤적을 함께 준비한다.
- 재시뮬레이션 검사는 새 메인 씬에 시드, 시나리오, 난이도를 설정하고 기록 입력을 주입한다. `--correct`를 추가하면 불일치가 발생한 틱에서 지게차 위치·속도와 화물 변환을 보정한다. NPC 내부 경로 상태와 차량 인터록, 유압 내부 상태의 복원은 남아 있다.

```powershell
godot --headless --path game --fixed-fps 60 --script res://tools/test_a5_resim.gd -- user://a5_test/record_latest.json
```
