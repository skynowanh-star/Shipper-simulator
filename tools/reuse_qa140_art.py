"""Keep the immutable QA1.4.0 asset pack in QA1.5 when artwork source is unchanged.

Before import, validate every original source asset hash. After export, split the
new full PCK for comparison, validate identical art entry paths and remap
references, then pin the *original* public pack's digest/version in the new core.
The iOS-tested pack is reused without re-encoding even if import binaries differ.
"""
import argparse
import hashlib
import json
from pathlib import Path
import tempfile
import split_asset_pack as sp
ROOT = Path(__file__).resolve().parents[1]
SOURCE_FILE = ROOT / "tools/frozen_qa140_art_sources.json"
MANIFEST_FILE = ROOT / "tools/frozen_qa140_art_manifest.json"
PREFIXES = ("assets/antigravity_v1", "assets/visual_antigravity", "assets/muse_selected")

def sha256(path):
    h=hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024*1024), b""): h.update(block)
    return h.hexdigest()

def verify_sources(root=ROOT):
    expected=json.loads((root/"tools/frozen_qa140_art_sources.json").read_text())
    optional_generated=json.loads((root/"tools/frozen_qa140_generated_textures.json").read_text())
    for name, digest in expected.items():
        path=root/name
        if not path.is_file() or sha256(path)!=digest:
            raise ValueError(f"Frozen art source changed or missing: {name}")
    for prefix in PREFIXES:
        for path in (root/prefix).rglob("*"):
            if path.is_file() and path.suffix not in (".import",".uid"):
                name=path.relative_to(root).as_posix()
                if name not in expected and (name not in optional_generated or sha256(path)!=optional_generated[name]):
                    raise ValueError(f"New source inside frozen artwork pack: {name}")
    print(f"Verified {len(expected)} immutable art source files")

def verify_pack(path, manifest):
    if path.stat().st_size!=manifest["bytes"] or sha256(path)!=manifest["sha256"]:
        raise ValueError("Frozen hosted artwork size or SHA-256 mismatch")
    _, records=sp.read_v4(path)
    data={r.name:r for r in records}
    if len(records)!=manifest["entry_count"] or data[sp.MARKER].data.decode("ascii")!=manifest["version"]:
        raise ValueError("Frozen art pack schema or marker mismatch")
    remaps={r.name for r in records if (r.name.startswith(sp.ART_PREFIXES) and r.name.endswith(sp.ALLOWED_ASSET_TYPE)) or r.name in sp.WORLD_IMPORTS}
    targets=set().union(*(sp.imported_targets(data[k]) for k in remaps))
    for name in data:
        if name==sp.MARKER or name in remaps: continue
        if name not in targets or not name.startswith(".godot/imported/") or not name.endswith(sp.ALLOWED_IMPORTED_TYPE):
            raise ValueError(f"Unexpected frozen artwork entry: {name}")
    return data,remaps

def reuse(full, core, frozen, output_manifest):
    manifest=json.loads(MANIFEST_FILE.read_text())
    old,old_remaps=verify_pack(frozen,manifest)
    with tempfile.TemporaryDirectory() as td:
        p=Path(td)
        candidate=p/"candidate-art.pck"
        candidate_core=p/"candidate-core.pck"
        sp.split(full,candidate_core,candidate,manifest["version"],manifest["url"])
        _, candidate_entries=sp.read_v4(candidate)
        new={r.name:r for r in candidate_entries}
        if old.keys()!=new.keys():
            raise ValueError("New art entry paths differ from frozen pack; require a new approved art version.")
        for name in old_remaps:
            if sp.imported_targets(old[name])!=sp.imported_targets(new[name]):
                raise ValueError(f"Changed art remap dependency: {name}")
        header,records=sp.read_v4(candidate_core)
        final=[r for r in records if r.name!=sp.MANIFEST]
        final.append(sp.Record(sp.MANIFEST,json.dumps(manifest,separators=(",",":"),ensure_ascii=True).encode("ascii")))
        sp.write_v4(core,header,final)
        _,readback=sp.read_v4(core)
        check={r.name:r for r in readback}
        if json.loads(check[sp.MANIFEST].data)!=manifest or set(check)&set(old):
            raise ValueError("Final core failed readback or overrides frozen assets")
        if {r.name:r.data for r in final}!={r.name:r.data for r in readback}:
            raise ValueError("Core data altered during packaging")
    output_manifest.parent.mkdir(parents=True,exist_ok=True)
    output_manifest.write_text(json.dumps(manifest,indent=2)+"\n")
    print(f"Reused frozen pack {manifest['version']}: {manifest['entry_count']} art entries, SHA {manifest['sha256']}")

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--check-sources",action="store_true")
    p.add_argument("--full",type=Path);p.add_argument("--core",type=Path)
    p.add_argument("--frozen",type=Path);p.add_argument("--manifest-out",type=Path)
    a=p.parse_args()
    if a.check_sources:verify_sources()
    else:
        if not all((a.full,a.core,a.frozen,a.manifest_out)):p.error("reuse requires --full --core --frozen --manifest-out")
        reuse(a.full,a.core,a.frozen,a.manifest_out)
if __name__=="__main__":main()
