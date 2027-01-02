"""Source-only packaging and GIS regression checks; no Godot/build dependencies."""
import configparser
import contextlib
import copy
from fnmatch import fnmatchcase
import io
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
TOOLS = ROOT / "tools"
MANIFEST = ROOT / "data/zones_manifest.json"
sys.path.insert(0, str(TOOLS))
import osm_to_glb as bake


def quoted(value):
    return json.loads(value)


class IOSReleaseReadinessTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.base = Path(self.tmp.name)
        self.out = self.base / "out"
        self.manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
        self.sample = TOOLS / "examples/sample.osm"

    def run_bake(self, *args, out=None):
        out = out or self.out
        stderr = io.StringIO()
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(stderr):
            rc = bake.main([*map(str, args), "--out-dir", str(out)])
        return rc, stderr.getvalue()

    def read_meta(self, out=None):
        return json.loads(((out or self.out) / "map_meta.json").read_text(encoding="utf-8"))

    def test_01_export_filters_cover_exact_runtime_and_planning_data(self):
        presets = configparser.ConfigParser(interpolation=None, strict=True)
        presets.read(ROOT / "export_presets.cfg", encoding="utf-8")
        loader = (ROOT / "scripts/rpg_data.gd").read_text(encoding="utf-8")
        required = json.loads(re.search(r"const REQUIRED_FILES := (\[[^\n]+\])", loader)[1])
        declared = {f"data/{domain}.json" for domain in required}
        self.assertEqual(declared, {"data/vehicle_wear.json", "data/traffic_fines.json",
                                    "data/jobs_economy.json", "data/npc_dialogues.json"})
        self.assertIn('const DEFAULT_DATA_DIR := "res://data"', loader)
        calls = set(re.findall(r'(?m)^\s*_load_\w+\(base \+ "/([^"]+\.json)"\)', loader))
        self.assertEqual({f"data/{name}" for name in calls}, declared)
        self.assertNotIn("zones_manifest", loader, "Zone manifest is planning-only until runtime loader ships")
        files = list((ROOT / "data").glob("*.json"))
        expected = declared | {"data/zones_manifest.json", "data/shop_catalog.json", "data/city_asset_catalog.json", "data/qa150_greenery.json", "data/qa160_frontage_layers.json", "data/qa160_road_details.json", "data/qa160_canopy_layout.json", "data/qa160_street_life.json", "data/qa160_dog_routes.json"}
        self.assertEqual({p.relative_to(ROOT).as_posix() for p in files}, expected)
        for path in files:
            doc = json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=bake._unique_json,
                             parse_constant=bake._reject_json_constant, parse_float=bake._finite_json_float)
            if path.name == "qa150_greenery.json":
                self.assertEqual(doc["schema"], 1)
                self.assertTrue(doc["fictional_planting"])
                self.assertGreaterEqual(len(doc["sites"]), 1472)
            elif path.name == "qa160_frontage_layers.json":
                self.assertEqual(doc["schema"], 1)
                self.assertEqual(len(doc["rows"]), 2493)
                self.assertEqual(len(doc["models"]), 13)
                self.assertLessEqual(doc["max_outer_depth_m"], .70)
                self.assertTrue(all(len(row)==9 and 0<=row[5]<len(doc["models"]) for row in doc["rows"]))
            elif path.name == "qa160_road_details.json":
                self.assertEqual(doc["schema"], 1)
                self.assertEqual(len(doc["edges"]), 2318)
                self.assertEqual(len(doc["lane"]), 800)
                self.assertEqual(doc["stats"]["protected_stops"], 60)
                self.assertEqual(sum(row[3] == 2 for row in doc["lane"]), 210)
                self.assertTrue(all(len(row)==8 for row in doc["edges"]))
                self.assertTrue(all(len(row)==6 and row[3] in (0,1,2) and row[4]>0 and row[5]>0 for row in doc["lane"]))
            elif path.name == "qa160_canopy_layout.json":
                self.assertEqual(doc["schema"], 1)
                self.assertEqual(len(doc["rows"]), 390)
                self.assertEqual(doc["arterial_count"] + doc["residential_count"], 390)
                self.assertEqual(doc["prototype_count"], 14)
            elif path.name == "qa160_street_life.json":
                self.assertEqual(doc["schema"], 1)
                self.assertGreaterEqual(len(doc["signs"]), 10)
                self.assertGreaterEqual(len(doc["props"]), 15)
                self.assertGreaterEqual(len(doc["vendor_candidates"]), 100)
            elif path.name == "qa160_dog_routes.json":
                self.assertEqual(doc["schema"], 1)
                self.assertEqual(len(doc["routes"]), 5)
                self.assertTrue(all(len(row)==4 for row in doc["routes"]))
            else:
                self.assertEqual(doc["schema_version"], 1)
            if path.relative_to(ROOT).as_posix() in declared:
                self.assertEqual(doc["currency"], "VND")
            else:
                self.assertNotIn("currency", doc)
            for parent in (path.parent, ROOT):
                self.assertFalse((parent / ".gdignore").exists(), f"Export ignored: {parent}")
        for name in ("iOS Xcode", "Android APK", "Android AAB"):
            section = next(s for s in presets.sections()
                           if presets[s].get("name") == json.dumps(name))
            cfg = presets[section]
            self.assertEqual(quoted(cfg["export_filter"]), "all_resources")
            includes = [p.strip() for p in quoted(cfg["include_filter"]).split(",")]
            excludes = [p.strip() for p in quoted(cfg["exclude_filter"]).split(",")]
            for path in expected:
                self.assertTrue(any(fnmatchcase(path, p) for p in includes), (name, path))
                self.assertFalse(any(fnmatchcase(path, p) for p in excludes), (name, path))
            self.assertTrue(any(fnmatchcase("data/README.md", p) for p in excludes))
            self.assertTrue(any(fnmatchcase("tests/smoke.tscn", p) for p in excludes))
            if name == "iOS Xcode":
                self.assertEqual(quoted(cfg["platform"]), "iOS")
                self.assertEqual(presets[section + ".options"]["application/export_project_only"], "true")
        self.assertTrue((TOOLS / ".gdignore").is_file(), "Tools/raw fixtures must not enter game export")
        project = (ROOT / "project.godot").read_text(encoding="utf-8")
        self.assertIn('RpgData="*res://scripts/rpg_data.gd"', project)
        self.assertEqual(project.count("[rendering]"), 1)
        self.assertIn("textures/vram_compression/import_etc2_astc=true", project)

    def test_02_pck_budget_and_placeholder_contract(self):
        pack = self.manifest["packaging"]
        self.assertEqual(pack["max_optional_pack_bytes"], 8 * 1024**2)
        self.assertEqual(pack["base_ipa_growth_budget_bytes"], 5 * 1024**2)
        self.assertEqual(pack["test_layout"], "embedded")
        self.assertIs(pack["external_packs_enabled"], False)
        self.assertEqual(self.manifest["activation"]["fallback_zone"], "city")
        docs = (ROOT / "docs/zone_packaging.md").read_text(encoding="utf-8")
        self.assertIn("8 MiB", docs)
        for zone in ("rural", "mountain"):
            row = self.manifest["zones"][zone]
            self.assertIs(row["ready"], False)
            self.assertIsNone(row["current_glb"])
            self.assertEqual(row["package"]["test_delivery"], "placeholder_only")
            self.assertEqual(row["package"]["planned_pack_path"], f"user://zone_packs/{zone}-v1.pck")
            self.assertFalse((ROOT / f"zone_packs/{zone}").exists())
        self.assertTrue(self.manifest["zones"]["city"]["ready"])

    def test_03_all_bake_profiles_validated_even_when_other_zone_selected(self):
        altered = copy.deepcopy(self.manifest)
        altered["zones"]["mountain"]["bake_profile"]["terrain_step"] = 0
        path = self.base / "invalid.json"
        path.write_text(json.dumps(altered), encoding="utf-8")
        rc, err = self.run_bake("--zone", "city", "--manifest", path, "--osm", self.sample)
        self.assertEqual(rc, 1)
        self.assertIn("mountain: invalid terrain_step", err)
        self.assertFalse(self.out.exists())

    def test_04_invalid_json_constants_or_overflow_outside_selected_profile(self):
        path = self.base / "invalid.json"
        for token in ("NaN", "Infinity", "-Infinity", "1e999"):
            with self.subTest(token=token):
                source = json.dumps(self.manifest)[:-1] + ', "irrelevant": ' + token + "}"
                path.write_text(source, encoding="utf-8")
                rc, err = self.run_bake("--zone", "city", "--manifest", path)
                self.assertEqual(rc, 1)
                self.assertRegex(err, r"invalid manifest JSON constant|non-finite manifest JSON number")
                self.assertFalse(self.out.exists())

    def test_05_valid_custom_manifest_unicode_relative_path(self):
        folder = self.base / "Dữ liệu kiểm thử"
        folder.mkdir()
        path = folder / "profile khác.json"
        custom = copy.deepcopy(self.manifest)
        custom["zones"]["rural"]["bake_profile"]["terrain_step"] = 19
        custom["zones"]["rural"]["static_triangle_budget"] = 20000
        path.write_text(json.dumps(custom, ensure_ascii=False), encoding="utf-8")
        command = [sys.executable, str(TOOLS / "osm_to_glb.py"), "--zone", "rural",
                   "--manifest", str(path.relative_to(self.base)), "--osm", str(self.sample),
                   "--out-dir", "out test"]
        result = subprocess.run(command, cwd=self.base, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        meta = self.read_meta(self.base / "out test")
        self.assertEqual(meta["zone"]["applied_profile"]["terrain_step"], 19)
        self.assertEqual(meta["mesh_stats"]["limits"]["max_triangles"], 20000)
        self.assertEqual(json.loads(path.read_text(encoding="utf-8")), custom)

    def test_06_manifest_errors_leave_previous_outputs_untouched(self):
        rc, err = self.run_bake("--osm", self.sample)
        self.assertEqual(rc, 0, err)
        names = ("map.glb", "map_meta.json")
        before = {name: (self.out / name).read_bytes() for name in names}
        malformed = self.base / "malformed.json"
        malformed.write_text("{", encoding="utf-8")
        for source in (malformed, self.base / "missing.json", self.base):
            with self.subTest(source=source):
                rc, err = self.run_bake("--zone", "city", "--manifest", source, "--osm", self.sample)
                self.assertEqual(rc, 1, err)
                self.assertTrue(err.startswith("ERROR:"))
                self.assertEqual(before, {name: (self.out / name).read_bytes() for name in names})

    def test_07_refuses_to_overwrite_manifest_or_its_temp_alias(self):
        for filename in ("map.glb", "map_meta.json", "map.glb.tmp", "map_meta.json.tmp"):
            with self.subTest(filename=filename):
                out = self.base / filename.replace(".", "_")
                out.mkdir()
                manifest_path = out / filename
                manifest_path.write_text(json.dumps(self.manifest), encoding="utf-8")
                before = manifest_path.read_bytes()
                rc, err = self.run_bake("--zone", "city", "--manifest", manifest_path, out=out)
                self.assertEqual(rc, 1)
                self.assertIn("output would overwrite zones manifest", err)
                self.assertEqual(manifest_path.read_bytes(), before)
                self.assertEqual(list(out.iterdir()), [manifest_path])

    def test_08_manifest_output_symlink_alias_rejected(self):
        path = self.base / "manifest.json"
        path.write_text(json.dumps(self.manifest), encoding="utf-8")
        before = path.read_bytes()
        self.out.mkdir()
        alias = self.out / "map_meta.json.tmp"
        try:
            alias.symlink_to(path)
        except (OSError, NotImplementedError):
            self.skipTest("symlinks not available")
        rc, err = self.run_bake("--zone", "city", "--manifest", path)
        self.assertEqual(rc, 1)
        self.assertIn("output would overwrite zones manifest", err)
        self.assertEqual(path.read_bytes(), before)
        self.assertFalse((self.out / "map.glb").exists())

    def test_09_legacy_does_not_require_zone_manifest(self):
        with patch.object(bake, "ZONE_MANIFEST", self.base / "absent.json"):
            rc, err = self.run_bake("--osm", self.sample)
        self.assertEqual(rc, 0, err)
        meta = self.read_meta()
        self.assertNotIn("zone", meta)
        self.assertEqual(meta["schema_version"], 1)
        self.assertEqual(meta["mesh_stats"]["triangles"], 96)
        self.assertEqual(meta["mesh_stats"]["limits"], {"max_triangles": 35000,
                                                        "max_glb_bytes": 1500000})


if __name__ == "__main__":
    unittest.main()
