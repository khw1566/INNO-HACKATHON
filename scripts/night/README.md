# 야간 광원 시스템 (NightCycle)

오토로드 `NightCycle` (project.godot [autoload]) + `night_rig.gd`. 기존 맵/건물 스크립트는 수정하지 않는다.

## 계약 (간판·창문·가로등 스레드용)
- 셰이더 전역값 `night_factor`, `sign_glow` (float 0=낮 ~ 1=밤, 동일 값). gdshader에서 `global uniform float sign_glow;`
- `NightCycle.night_factor`, 시그널 `night_changed(f)`, `set_night(v, instant)`, `toggle()`
- 그룹 `night_light`: Light3D, 메타 `night_energy`=야간 최대 밝기. 카메라 가까운 최대 8개만 켜짐(그림자 없음).
- 그룹 `night_emissive` / `mark_emissive(root)`: 발광 머티리얼을 낮 0 → 밤 원래 값으로 구동.
- 헬퍼 `add_lamp()`, `add_spot()`. 디버그 키 F11(낮/밤 전환, 2.5초 페이드).

## 이미 배치된 에셋에 자동 부착 (이름 규칙, night_rig.gd)
| 에셋 | 이름 포함 문자열 | 처리 |
|---|---|---|
| LX01 경관등 (BomunPathLight, WoljeonggyoPathLight) | pathlight/lx01 | 발광 + 따뜻한 OmniLight(7m) |
| LX03 정비고 작업등 | worklight/lx03 | 발광 + 아래로 SpotLight |
| LX02 창문 모듈 | lit_window/lx02 | 발광만 |
| MX-22 굴착기 | equip_bucket 메서드 보유 | 캡 전조등 2 + 붐 작업등 1 (위치는 추정값, 게임에서 조정 필요) |
하늘/해/환경광/안개는 낮 값을 저장해 두고 밤 값으로 보간.

## 가로등·전신주 (night_lamp_field.gd)
- 신규 GLB: A037 가로등(6.5m), A038 전신주(9m, 변압기·완금), A037B 가로등 겸용 전신주 (`tools/props/l2_street_assets.py`, 피벗=기둥 바닥, 팔은 +X)
- 배치 계획: `python site-prototype/tools/night/plan_street_lights.py` → `data/night/street_lights.json` (235개: 가로등 181, 전신주 37, 겸용 17; 도심 도로 30~36m 간격 좌우 교대, 농촌 R03·F01·F05·F06 전신주, 교차로·교량·건물·하천 회피)
- 런타임: MultiMesh + 지형 레이캐스트로 높이, 등기구 유리는 night_factor로 발광, 실광원은 카메라 근처 6개만 램프로 이동(그림자 없음).
- 아직 충돌체 없음(굴착기가 통과).

## 성능 예산
실광원 최대 8개(근거리), 그림자 없음. 창문·간판·건물은 발광 재질만. 하향 SpotLight는 굴착기 3개만 상시.

## 남은 작업
- A037 도로 가로등 GLB는 아직 없음(조명 훅은 NightCycle.add_lamp로 바로 가능). 도로 중심선 데이터 필요.
- building_surface.gdshader 창문 마스크에 `global uniform float night_factor` 연결 (건물 스레드 소관).
- LX04 유산 상향광, LX07 물 야간 반사, 월지/월정교 실제 배치.
- 게임 내 검증 필요: 이 스레드는 Godot를 실행하지 못해 파싱/동작 미검증.
