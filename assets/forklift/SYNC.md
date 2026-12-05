# 실제 지게차 에셋 동기화 (A0-07)

외부 납품 폴더 `INNO HACKATHON/Godot 지게차 에셋/`은 **읽기 전용**이다. 게임에는 복사본만 둔다.

## 복사 대상

| 외부 폴더 | 게임 위치 |
|---|---|
| `meshes/*.glb` | `res://assets/forklift/meshes/` |
| `modules/*.tscn` | `res://assets/forklift/modules/` |
| `forklift.tscn` | `res://assets/forklift/forklift.tscn` |
| `forklift_rig.gd` | `res://assets/forklift/forklift_rig.gd` |

`.import` 파일과 `.godot/`는 복사하지 않는다(4.7.2 Forward+에서 다시 임포트). `asset_bench.*`, 외부 `project.godot`도 복사하지 않는다.

## 경로 치환 규칙

외부 프로젝트는 루트가 `res://`라서 `.tscn` 안 경로를 바꿔야 한다.

- `res://meshes/` → `res://assets/forklift/meshes/`
- `res://modules/` → `res://assets/forklift/modules/`
- `res://forklift_rig.gd` → `res://assets/forklift/forklift_rig.gd`
- `uid="uid://..."` 속성은 지운다(외부 프로젝트 UID와 충돌 방지, 경로로 로드).

## 실행

```powershell
powershell -ExecutionPolicy Bypass -File game/tools/sync_forklift.ps1
& "C:\Users\khw\Desktop\Excavator-Simulation\.tools\Godot_v4.7.2-stable_win64_console.exe" --headless --path game --import
```

동기화 후 확인(A0-11): `forklift.tscn` 인스턴스에서 `socket(...)`으로 `ForkTip`·`EyePoint` 찾기, 재질·발광 정상, `pose_*` 오류 없음.
리그의 리프트 스테이지 이동량은 0.65 m(포크 최고 약 1.3 m)로 플레이스홀더(0.75 m, 약 1.5 m)와 다르다. 게임 코드는 높이를 상수로 두지 말고 `ForkTip` 마커로 잰다.
