#!/usr/bin/env python3
"""Split a full, unencrypted Godot 4.8 V4 PCK into core + immutable art PCK.

Designed for the exact native export (including platform texture variants).
The core always retains scripts, scenes, map/save data, licenses, project settings.
Only art (including the large tiled district geometry) path remaps and their exclusive .godot/imported scene/texture files move.
No resampling, reimporting or modifying artwork. Data files keep original MD5.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import struct
from dataclasses import dataclass
from pathlib import Path
from urllib.parse import urlparse

ART_PREFIXES = ("assets/antigravity_v1/", "assets/visual_antigravity/", "assets/muse_selected/")
DISTRICT_IMPORT = "assets/zones/osm_city_v2/district_geometry.glb.import"
WATER_IMPORT = "assets/zones/osm_city_v2/district_water.glb.import"
WORLD_IMPORTS = (DISTRICT_IMPORT, WATER_IMPORT)
REQUIRED_ART = [
    "res://assets/visual_antigravity/characters/char_shipper_main.glb",
    "res://assets/visual_antigravity/vehicles/moto_wave_underbone.glb",
    "res://assets/antigravity_v1/animations/shared_humanoid_rig.glb",
    "res://assets/zones/osm_city_v2/district_geometry.glb",
    "res://assets/zones/osm_city_v2/district_water.glb",
]
MANIFEST = "data/asset_pack_manifest.json"
MARKER = "assets/shipper_art_pack_version.txt"
ENTRY = struct.Struct("<QQ16sI")
ALLOWED_ASSET_TYPE = (".glb.import", ".gltf.import", ".png.import", ".jpg.import", ".jpeg.import", ".webp.import", ".exr.import")
ALLOWED_IMPORTED_TYPE = (".scn", ".ctex")


@dataclass(frozen=True)
class Record:
    name: str
    data: bytes


def safe_name(name: str) -> bool:
    return bool(name) and all(part not in ("", ".", "..") for part in name.split("/")) and "\\" not in name and ":" not in name and "\0" not in name


def read_v4(path: Path) -> tuple[bytes, list[Record]]:
    """Strictly accept only this exporter format; fail if Godot format changes."""
    file_size = path.stat().st_size
    with path.open("rb") as f:
        header = f.read(112)
        if len(header) != 112 or struct.unpack_from("<4s5I", header) != (b"GDPC", 4, 4, 8, 0, 2):
            raise ValueError("Expected standalone unencrypted Godot 4.8.0 V4 PCK, relative offsets")
        data_base, directory = struct.unpack_from("<QQ", header, 24)
        if data_base != len(header) or not data_base < directory < file_size:
            raise ValueError("Unexpected PCK data or directory offset")
        f.seek(directory)
        count = struct.unpack("<I", f.read(4))[0]
        if not 1 <= count <= 50_000:
            raise ValueError("Unexpected PCK entry count")
        metadata = []
        names = set()
        for _ in range(count):
            length = struct.unpack("<I", f.read(4))[0]
            if not 0 < length <= 4096 or length % 4:
                raise ValueError("Invalid PCK path length")
            name = f.read(length).rstrip(b"\0").decode("utf-8", "strict")
            offset, size, digest, flags = ENTRY.unpack(f.read(ENTRY.size))
            if not safe_name(name) or name in names or flags or offset + data_base + size > directory:
                raise ValueError(f"Invalid PCK entry: {name}")
            names.add(name)
            metadata.append((name, offset, size, digest))
        if f.tell() != file_size:
            raise ValueError("Unexpected trailing PCK data")
        records = []
        for name, offset, size, digest in metadata:
            f.seek(data_base + offset)
            data = f.read(size)
            if len(data) != size or hashlib.md5(data).digest() != digest:
                raise ValueError(f"Bad PCK entry checksum: {name}")
            records.append(Record(name, data))
    return header, records


def write_v4(path: Path, template: bytes, records: list[Record]) -> None:
    """Use original Godot header settings; compute new safe aligned offsets."""
    path.parent.mkdir(parents=True, exist_ok=True)
    names = set()
    index = []
    with path.open("wb") as f:
        f.write(template)
        for r in sorted(records, key=lambda x: x.name):
            if not safe_name(r.name) or r.name in names:
                raise ValueError(f"Bad or duplicate entry: {r.name}")
            names.add(r.name)
            f.write(b"\0" * (-f.tell() % 16))
            offset = f.tell() - len(template)
            f.write(r.data)
            index.append((r.name, offset, len(r.data), hashlib.md5(r.data).digest()))
        f.write(b"\0" * (-f.tell() % 16))
        directory = f.tell()
        f.write(struct.pack("<I", len(index)))
        for name, offset, size, digest in index:
            encoded = name.encode("utf-8")
            encoded += b"\0" * (-len(encoded) % 4)
            f.write(struct.pack("<I", len(encoded)))
            f.write(encoded)
            f.write(ENTRY.pack(offset, size, digest, 0))
        f.seek(32)
        f.write(struct.pack("<Q", directory))


def imported_targets(r: Record) -> set[str]:
    if not r.name.endswith(".import"):
        return set()
    try:
        text = r.data.decode("utf-8", "strict")
    except UnicodeError as e:
        raise ValueError(f"Invalid import remap {r.name}") from e
    return set(re.findall(r'(?m)^path(?:\.[a-zA-Z0-9_]+)?="res://([^"\r\n]+)"', text))


def split(full: Path, core: Path, art: Path, version: str, url: str) -> dict:
    if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9._-]{1,63}", version):
        raise ValueError("Invalid art version")
    parsed = urlparse(url)
    local = parsed.hostname in ("127.0.0.1", "localhost")
    if parsed.scheme != "https" and not (local and parsed.scheme == "http"):
        raise ValueError("Asset URL must be HTTPS (HTTP only for explicit localhost tests)")
    if not parsed.netloc or parsed.username or parsed.password:
        raise ValueError("Invalid URL")
    header, records = read_v4(full)
    r_by_name = {r.name: r for r in records}
    art_remaps = {
        r.name for r in records if (r.name.startswith(ART_PREFIXES)
        and r.name.endswith(ALLOWED_ASSET_TYPE)) or r.name in WORLD_IMPORTS
    }
    missing = {name.removeprefix("res://") + ".import" for name in REQUIRED_ART} - art_remaps
    if missing:
        raise ValueError(f"Required art resources cannot be split: {sorted(missing)}")
    art_imports = set()
    core_imports = set()
    for r in records:
        targets = imported_targets(r)
        if r.name in art_remaps:
            if not targets:
                raise ValueError(f"No import targets: {r.name}")
            for target in targets:
                if not target.startswith(".godot/imported/") or not target.endswith(ALLOWED_IMPORTED_TYPE):
                    raise ValueError(f"Unexpected (non-art) import target: {target}")
                if target not in r_by_name:
                    raise ValueError(f"Missing imported file: {target}")
            art_imports |= targets
        else:
            core_imports |= targets
    moving = art_remaps | (art_imports - core_imports)
    if len(moving) < 100:
        raise ValueError("No full exported art pack found")
    if MANIFEST in r_by_name or MARKER in r_by_name:
        raise ValueError("Input already split or reserved paths exist")
    # Verify all configured art dependencies are preserved, no extension scripts,
    # packed project settings, arbitrary paths or symlink/path traversal.
    art_records = [r_by_name[p] for p in moving]
    art_records.append(Record(MARKER, version.encode("ascii")))
    write_v4(art, header, art_records)
    sha = hashlib.sha256()
    with art.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            sha.update(chunk)
    art_digest = sha.hexdigest()
    manifest = {
        "schema": 1, "version": version, "url": url,
        "bytes": art.stat().st_size, "sha256": art_digest,
        "entry_count": len(art_records), "marker": "res://" + MARKER,
        "required": REQUIRED_ART,
    }
    core_records = [r for r in records if r.name not in moving]
    core_records.append(Record(MANIFEST, json.dumps(manifest, separators=(",", ":"), ensure_ascii=True).encode("ascii")))
    write_v4(core, header, core_records)
    # Independently read back both PCKs and compare *every* original entry.
    _, extracted_core = read_v4(core)
    _, extracted_art = read_v4(art)
    combined = {r.name: r for r in extracted_core + extracted_art if r.name not in (MANIFEST, MARKER)}
    if combined != r_by_name:
        raise ValueError("Split roundtrip lost or mutated an original exported resource")
    if set(r.name for r in extracted_core) & set(r.name for r in extracted_art):
        raise ValueError("Split generated file overlay collision")
    return manifest


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("full", type=Path)
    p.add_argument("core", type=Path)
    p.add_argument("art", type=Path)
    p.add_argument("--version", required=True)
    p.add_argument("--url", required=True)
    p.add_argument("--manifest-out", type=Path)
    args = p.parse_args()
    if len(set(x.resolve() for x in (args.full, args.core, args.art))) != 3:
        p.error("full/core/art must be distinct (never overwrite input)")
    result = split(args.full, args.core, args.art, args.version, args.url)
    if args.manifest_out:
        args.manifest_out.write_text(json.dumps(result, indent=2) + "\n")
    print(json.dumps({"full_bytes": args.full.stat().st_size, "core_bytes": args.core.stat().st_size, **result}, indent=2))


if __name__ == "__main__":
    main()
