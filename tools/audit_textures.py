"""Inventory GLB material coverage and Godot scene sources for a texture pass."""

import argparse
import base64
from collections import Counter
from io import BytesIO
import json
from pathlib import Path
import re
import struct
from urllib.parse import unquote

from PIL import Image


PALETTE_MAX_THICKNESS = 4
SOURCE_SUFFIXES = {".gd", ".tscn", ".tres", ".gdshader", ".gdshaderinc"}
CHANNELS = {
    "baseColorTexture": "baseColor", "metallicRoughnessTexture": "metal/rough",
    "normalTexture": "normal", "occlusionTexture": "AO", "emissiveTexture": "emission",
}
STATUS = ("표면 맵 있음", "표면 맵과 미텍스처 혼합", "팔레트만", "정점색/단색")


def gltf_document(path):
    if path.suffix == ".gltf":
        return json.loads(path.read_bytes()), b""
    raw = path.read_bytes()
    if raw[:4] != b"glTF" or struct.unpack_from("<I", raw, 4)[0] != 2:
        raise ValueError(f"{path}: expected GLB 2")
    length, kind = struct.unpack_from("<I4s", raw, 12)
    if kind != b"JSON":
        raise ValueError(f"{path}: missing JSON chunk")
    end = 20 + length
    binary = raw[end + 8:] if raw[end + 4:end + 8] == b"BIN\0" else b""
    return json.loads(raw[20:end]), binary


def image_size(path, model, binary, index):
    item = model["images"][index]
    if "bufferView" in item:
        view = model["bufferViews"][item["bufferView"]]
        start = view.get("byteOffset", 0)
        buffer = model["buffers"][view["buffer"]]
        contents = read_uri(path, buffer["uri"]) if "uri" in buffer else binary
        data = contents[start:start + view["byteLength"]]
    else:
        data = read_uri(path, item["uri"])
    if data[:12] == b"\xabKTX 20\xbb\r\n\x1a\n":
        return struct.unpack_from("<II", data, 20)
    with Image.open(BytesIO(data)) as image:
        return image.size


def read_uri(path, uri):
    if uri.startswith("data:"):
        return base64.b64decode(uri.split(",", 1)[1])
    return (path.parent / unquote(uri)).read_bytes()


def texture_slots(branch):
    for key, value in branch.items():
        if not isinstance(value, dict):
            continue
        if key.endswith("Texture") and "index" in value:
            yield CHANNELS.get(key, key), value["index"]
        else:
            yield from texture_slots(value)


def describe_model(path):
    model, binary = gltf_document(path)
    sizes = [image_size(path, model, binary, i) for i in range(len(model.get("images", [])))]
    counts, channels = Counter(), set()
    materials = model.get("materials", [])
    for mesh in model.get("meshes", []):
        for primitive in mesh["primitives"]:
            material = materials[primitive["material"]] if "material" in primitive else {}
            attributes = primitive["attributes"]
            primitive_status = "vertex" if "COLOR_0" in attributes else "solid"
            for channel, index in texture_slots(material):
                texture = model["textures"][index]
                source = texture.get("source")
                for extension in texture.get("extensions", {}).values():
                    source = extension.get("source", source)
                if source is None:
                    raise ValueError(f"{path}: texture {index} has no source")
                width, height = sizes[source]
                channels.add(f"{channel} {width}x{height}")
                if min(width, height) > PALETTE_MAX_THICKNESS:
                    primitive_status = "surface"
                elif primitive_status != "surface":
                    primitive_status = "palette"
            counts[primitive_status] += 1
    if counts["surface"]:
        category = STATUS[0] if counts["surface"] == counts.total() else STATUS[1]
    else:
        category = STATUS[2] if counts["palette"] else STATUS[3]
    return category, counts, sorted(channels)


def inventory(root, report):
    files = sorted(path for path in root.rglob("*") if path.is_file()
                   and not {".godot", ".git", "build", "__pycache__"}.intersection(path.relative_to(root).parts))
    sources = {path: path.read_text(encoding="utf-8-sig") for path in files if path.suffix in SOURCE_SUFFIXES}
    models = [path for path in files if path.suffix in {".glb", ".gltf"}]
    results = [(path, *describe_model(path)) for path in models]
    categories = Counter(status for _, status, _, _ in results)
    print(f"■ {root.name} | 3D 모델 {len(models)}개 | 씬 {sum(p.suffix == '.tscn' for p in sources)}개", file=report)
    for status in STATUS:
        print(f"  {status}: {categories[status]}개", file=report)
    print("  면 집계 순서: 표면 맵 / 팔레트 / 정점색 / 단색·기본 재질", file=report)
    for path, status, counts, channels in results:
        relative = path.relative_to(root).as_posix()
        references = [other.relative_to(root).as_posix()
                      for other, source in sources.items() if f'"{path.name}"' in source
                      or f'/{path.name}"' in source]
        details = "/".join(str(counts[key]) for key in ("surface", "palette", "vertex", "solid"))
        print(f"  {relative} | {status} | {details} | {', '.join(channels) or '—'}", file=report)
        print(f"    파일명 참조 {len(references)}곳: {', '.join(references) or '—'}", file=report)

    print("\n  Godot 씬과 재질 선언 · 직접 선언 수(하위 인스턴스·런타임 생성 제외)", file=report)
    for path, source in sources.items():
        if path.suffix in {".tscn", ".tres"}:
            solids = len(re.findall(r'type="(?:StandardMaterial3D|ORMMaterial3D)"', source))
            shaders = len(re.findall(r'type="ShaderMaterial"', source))
            texture_links = len(re.findall(r'^\w*_texture\s*=|^\[ext_resource type="Texture\w*"', source, re.M))
            meshes = len(re.findall(r'^\[node .*type="(?:MeshInstance3D|MultiMeshInstance3D)"', source, re.M))
            print(f"    {path.relative_to(root).as_posix()} | 메시 노드 {meshes} | 표준 {solids} | "
                  f"셰이더 {shaders} | 텍스처 선언 {texture_links}", file=report)
    print(file=report)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--runtime", type=Path)
    args = parser.parse_args()
    game = Path(__file__).resolve().parents[1]
    with args.output.open("w", encoding="utf-8-sig") as report:
        print("INNO 3D 에셋 텍스처 전수 조사\n", file=report)
        print("GLB/glTF의 메시 프리미티브별 실제 연결 슬롯과 이미지 크기를 검사했다. "
              "짧은 변이 4px 이하인 맵은 색상/재질 팔레트로 집계했다. "
              "파일명 출현은 참조 단서이며 플레이 노출을 보장하지 않는다.\n", file=report)
        print("제작 및 적용 상태\n"
              "  적용: 지게차 차체·후방 카운터웨이트·운전석 프레임의 도장 마모, "
              "게임에서 생성하는 목재 팔레트·상자·드럼통, 윙바디 트럭의 외장 표면.\n"
              "  추가 적용: 지게차 타이어·마스트·포크·차축, 창고 랙과 상단 보관 화물, "
              "화물 마대, 야적장 나무와 관목.\n"
              "  기존: 야드 포장·창고 골강판·회벽은 절차 셰이더, 바닥 도색은 생성 이미지 데칼.\n"
              "  후속 후보: 지게차 조작부, 부스·방호벽, 굴착기 외장.\n"
              "  GLB 집계는 원본 파일 기준이라 Godot의 런타임 재질 덮어쓰기는 아래 런타임 항목에 표시한다.\n",
              file=report)
        inventory(game, report)
        inventory(game.parent / "Godot 지게차 에셋", report)
        print("저작 원본과 범위\n"
              "제작/Forklift.blend, 제작/Safety_Props.blend는 편집 원본으로 식별했다. "
              "메시별 커버리지 집계는 내보낸 GLB 기준이다. "
              "배포 빌드, 에디터 캐시, UI용 2D 이미지는 3D 모델 집계에서 제외했다.", file=report)
        if args.runtime:
            print("\n" + args.runtime.read_text(encoding="utf-8-sig"), file=report)


if __name__ == "__main__":
    main()
