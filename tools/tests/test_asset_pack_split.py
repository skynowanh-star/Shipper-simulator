import importlib.util
import sys
import struct
import tempfile
import unittest
from pathlib import Path

module_path = Path(__file__).resolve().parents[1] / "split_asset_pack.py"
spec = importlib.util.spec_from_file_location("shipper_asset_split", module_path)
m = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = m
spec.loader.exec_module(m)


class AssetSplitTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.d = Path(self.tmp.name)
        self.header = struct.pack("<4s5IQQ", b"GDPC", 4, 4, 8, 0, 2, 112, 0) + bytes(72)

    def tearDown(self):
        self.tmp.cleanup()

    def fixture(self):
        records = [
            m.Record("project.binary", b"CORE"),
            m.Record("scripts/game.gdc", b"SCRIPT"),
            m.Record("data/save_schema.json", b"schema"),
            m.Record("assets/antigravity_v1/licenses/LICENSES.md", b"source notices"),
        ]
        for i in range(101):
            target = f".godot/imported/prop-{i}.scn"
            records.extend([
                m.Record(f"assets/visual_antigravity/prop-{i}.glb.import", f'[remap]\npath="res://{target}"\n'.encode()),
                m.Record(target, bytes([i % 250])),
            ])
        for i, name in enumerate(m.REQUIRED_ART):
            target = f".godot/imported/required-{i}.scn"
            records.extend([
                m.Record(name.removeprefix("res://") + ".import", f'[remap]\npath="res://{target}"\n'.encode()),
                m.Record(target, b"required geometry"),
            ])
        # Shared import dependency must remain in the core, even if art references it.
        records.append(m.Record("assets/core/shared.glb.import", b'[remap]\npath="res://.godot/imported/prop-0.scn"\n'))
        return records

    def test_roundtrip_and_core_license(self):
        full, core, art = [self.d / s for s in ("full.pck", "core.pck", "art.pck")]
        records = self.fixture()
        m.write_v4(full, self.header, records)
        manifest = m.split(full, core, art, "qa1.4.0-9", "https://example.org/art.pck")
        _, core_entries = m.read_v4(core)
        _, art_entries = m.read_v4(art)
        by_core = {r.name for r in core_entries}
        by_art = {r.name for r in art_entries}
        self.assertIn("assets/antigravity_v1/licenses/LICENSES.md", by_core)
        self.assertIn(".godot/imported/prop-0.scn", by_core)
        self.assertNotIn(".godot/imported/prop-0.scn", by_art)
        self.assertIn(m.DISTRICT_IMPORT, by_art)
        self.assertIn(m.WATER_IMPORT, by_art)
        self.assertFalse(by_core & by_art)
        combined = {r.name: r.data for r in core_entries + art_entries if r.name not in (m.MANIFEST, m.MARKER)}
        self.assertEqual(combined, {r.name: r.data for r in records})
        self.assertEqual(manifest["entry_count"], len(by_art))
        self.assertEqual(manifest["bytes"], art.stat().st_size)
        self.assertTrue(all(x.startswith((".godot/imported/", "assets/visual_antigravity/", "assets/antigravity_v1/", m.MARKER, m.DISTRICT_IMPORT, m.WATER_IMPORT)) for x in by_art))

    def test_reject_paths_and_duplicate(self):
        for bad in ("/absolute", "../escape", "assets/../code", "res://path", "x\\y", "a//b"):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                m.write_v4(self.d / "bad.pck", self.header, [m.Record(bad, b"X")])
        with self.assertRaises(ValueError):
            m.write_v4(self.d / "bad.pck", self.header, [m.Record("x", b"X"), m.Record("x", b"X")])

    def test_reject_checksum(self):
        p = self.d / "corrupt.pck"
        m.write_v4(p, self.header, [m.Record("x", b"VALID BYTES")])
        with p.open("r+b") as handle:
            handle.seek(112)
            handle.write(b"!")
        with self.assertRaises(ValueError):
            m.read_v4(p)

    def test_reject_script_from_art_remap(self):
        p = self.d / "full.pck"
        records = self.fixture() + [m.Record("assets/visual_antigravity/bad.glb.import", b'[remap]\npath="res://scripts/game.gdc"\n')]
        m.write_v4(p, self.header, records)
        with self.assertRaises(ValueError):
            m.split(p, self.d / "core.pck", self.d / "art.pck", "qa1.4.0-9", "https://example.org/art.pck")

    def test_reject_missing_required_map_geometry(self):
        p = self.d / "full.pck"
        m.write_v4(p, self.header, [r for r in self.fixture() if r.name != m.WATER_IMPORT])
        with self.assertRaises(ValueError):
            m.split(p, self.d / "core.pck", self.d / "art.pck", "qa1.4.0-9", "https://example.org/art.pck")

    def test_reject_insecure_url_and_version(self):
        p = self.d / "full.pck"
        m.write_v4(p, self.header, self.fixture())
        for v, url in (("../bad", "https://example.org/art.pck"), ("valid", "http://example.org/art.pck"), ("valid", "https://user:pass@example.org/art.pck")):
            with self.assertRaises(ValueError):
                m.split(p, self.d / "core.pck", self.d / "art.pck", v, url)


if __name__ == "__main__":
    unittest.main()
