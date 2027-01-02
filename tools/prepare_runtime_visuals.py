"""Create deterministic runtime GLBs with deduplicated original textures.
Source packs remain intact, with their own licenses and preview catalogue.
"""
import hashlib
import json
import os
import struct
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "assets/visual_v2"
TARGET = ROOT / "assets/runtime_visuals"
SELECT = {
    "street": ("buildings", "props", "lod"),
    "vehicles": ("player", "traffic", "npc", "props", "lod"),
    "road_details": ("traffic", "csgt", "street_details", "lod"),
    "variety": ("buildings", "player", "npc", "traffic", "props", "lod"),
}
def align(b):
    return b + b"\0" * (-len(b) % 4)

def convert(source, target):
    raw = source.read_bytes()
    magic, version, total = struct.unpack_from("<4sII", raw)
    assert (magic, version, total) == (b"glTF", 2, len(raw)), source
    json_size, chunk = struct.unpack_from("<I4s", raw, 12)
    assert chunk == b"JSON"
    doc = json.loads(raw[20:20+json_size])
    bin_size, chunk = struct.unpack_from("<I4s", raw, 20+json_size)
    assert chunk == b"BIN\0"
    binary = raw[28+json_size:28+json_size+bin_size]
    image_views = set()
    for img in doc.get("images", []):
        if "bufferView" not in img:
            raise ValueError(f"Expected embedded image: {source}")
        view_id = img.pop("bufferView")
        view = doc["bufferViews"][view_id]
        assert view.get("buffer", 0) == 0
        start = view.get("byteOffset", 0)
        data = binary[start:start+view["byteLength"]]
        ext = {"image/png": ".png", "image/jpeg": ".jpg", "image/webp": ".webp"}[img.pop("mimeType")]
        texture = hashlib.sha256(data).hexdigest()[:20] + ext
        (TARGET / "textures" / texture).write_bytes(data)
        img["uri"] = os.path.relpath(TARGET / "textures" / texture, target.parent).replace(os.sep, "/")
        image_views.add(view_id)
    # Geometry and animation views keep their indices. Obsolete image-only views become tiny unused views.
    out = bytearray()
    assert len(doc["buffers"]) == 1
    for i, view in enumerate(doc["bufferViews"]):
        old = view.get("byteOffset", 0)
        data = binary[old:old+view["byteLength"]] if i not in image_views else b"\0\0\0\0"
        assert len(out)%4==0
        view["byteOffset"] = len(out)
        view["byteLength"] = len(data)
        out.extend(align(data))
    doc["buffers"][0]["byteLength"] = len(out)
    j = json.dumps(doc, ensure_ascii=False, separators=(",", ":")).encode()
    j += b" " * (-len(j) % 4)
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(struct.pack("<4sII", b"glTF",2,28+len(j)+len(out)) + struct.pack("<I4s",len(j),b"JSON") + j + struct.pack("<I4s",len(out),b"BIN\0") + out)

def sha256_file(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def prepare_district_geometry():
    """Generate the large checked tile GLB from small, versioned map data.

    The 60+ MB raw generated GLB stays out of git. Before use, compare its
    complete SHA to the reviewed deterministic bake digest. Never substitute
    a missing or stale geometry; it contains real collision surfaces.
    """
    zone = ROOT / "assets/zones/osm_city_v2"
    metadata = zone / "district_expansion.tres"
    if not metadata.exists():
        return # old branches without QA1.4 expanded map
    digest_path = zone / "district_geometry.sha256"
    if not digest_path.exists():
        raise RuntimeError("Missing reviewed district_geometry.sha256")
    expected = digest_path.read_text().split()[0].lower()
    if len(expected) != 64 or any(c not in "0123456789abcdef" for c in expected):
        raise RuntimeError("Invalid district geometry SHA manifest")
    geometry = zone / "district_geometry.glb"
    if not geometry.exists() or sha256_file(geometry) != expected:
        subprocess.run([sys.executable, str(ROOT / "tools/bake_qa140_district_geometry.py")], cwd=ROOT, check=True)
    if not geometry.is_file() or sha256_file(geometry) != expected:
        raise RuntimeError("Generated district geometry SHA mismatch")
    print(f"District geometry verified SHA-256 {expected}")


def main():
    prepare_district_geometry()
    (TARGET/"textures").mkdir(parents=True, exist_ok=True)
    count = 0
    for pack, categories in SELECT.items():
        for cat in categories:
            for source in sorted((SOURCE/pack/cat).glob("*.glb")):
                convert(source, TARGET/pack/cat/source.name)
                count += 1
    (TARGET/"README.md").write_text("Generated from assets/visual_v2 by tools/prepare_runtime_visuals.py. Original asset licenses and notices reside in the source packs.\n")
    print(f"{count} runtime GLBs, {len(list((TARGET/'textures').glob('*.jpg')))} shared textures")
if __name__ == "__main__":
    main()
