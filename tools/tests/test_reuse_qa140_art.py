import hashlib
import json
from pathlib import Path
import struct
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import split_asset_pack as sp
import reuse_qa140_art as reuse

class FrozenArtTests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory()
        self.d=Path(self.tmp.name)
        self.header=struct.pack("<4s5IQQ", b"GDPC",4,4,8,0,2,112,0)+bytes(72)
        self.full=self.d/"full.pck"
        self.old=self.d/"frozen.pck"
        self.core=self.d/"new-core.pck"
        self.mf=self.d/"manifest.json"
        sp.write_v4(self.full,self.header,self.records(b"original"))
        manifest=sp.split(self.full,self.d/"old-core.pck",self.old,"qa1.4.0-9","https://example.org/immutable.pck")
        self.mf.write_text(json.dumps(manifest))
        self.manifest=manifest
    def tearDown(self):
        self.tmp.cleanup()
    def records(self,art_data):
        rs=[sp.Record("project.binary",b"CORE"),sp.Record("scripts/game.gdc",b"NEW LOGIC")]
        names=[x.removeprefix("res://") for x in sp.REQUIRED_ART]+[f"assets/visual_antigravity/prop-{n}.glb" for n in range(60)]
        for i,n in enumerate(names):
            path=f".godot/imported/model{i}.scn"
            rs.extend([sp.Record(n+".import",f'[remap]\npath="res://{path}"\n'.encode()),sp.Record(path,art_data)])
        return rs
    def test_reuse_same_paths_with_platform_import_bytes(self):
        sp.write_v4(self.full,self.header,self.records(b"importer bytes changed"))
        with patch.object(reuse,"MANIFEST_FILE",self.mf):
            reuse.reuse(self.full,self.core,self.old,self.d/"report.json")
        _, entries=sp.read_v4(self.core)
        d={r.name:r.data for r in entries}
        self.assertEqual(json.loads(d[sp.MANIFEST]),self.manifest)
        self.assertEqual(d["scripts/game.gdc"],b"NEW LOGIC")
        self.assertEqual(reuse.sha256(self.old),self.manifest["sha256"])
    def test_reject_new_asset_paths(self):
        rs=self.records(b"original")
        rs.extend([sp.Record("assets/visual_antigravity/new.glb.import",b'[remap]\npath="res://.godot/imported/new.scn"\n'),sp.Record(".godot/imported/new.scn",b"x")])
        sp.write_v4(self.full,self.header,rs)
        with patch.object(reuse,"MANIFEST_FILE",self.mf),self.assertRaises(ValueError):
            reuse.reuse(self.full,self.core,self.old,self.d/"report.json")
    def test_reject_corrupt_frozen_pack(self):
        with self.old.open("r+b") as f:f.seek(112);f.write(b"!BAD")
        with patch.object(reuse,"MANIFEST_FILE",self.mf),self.assertRaises(ValueError):
            reuse.reuse(self.full,self.core,self.old,self.d/"report.json")
    def test_source_lock_rejects_changes(self):
        root=self.d/"source"; art=root/"assets/visual_antigravity/item.glb";art.parent.mkdir(parents=True);art.write_bytes(b"freeze")
        (root/"tools").mkdir()
        (root/"tools/frozen_qa140_art_sources.json").write_text(json.dumps({"assets/visual_antigravity/item.glb":hashlib.sha256(b"freeze").hexdigest()}))
        (root/"tools/frozen_qa140_generated_textures.json").write_text("{}")
        reuse.verify_sources(root)
        art.write_bytes(b"changed")
        with self.assertRaises(ValueError):reuse.verify_sources(root)

if __name__=="__main__":unittest.main()
