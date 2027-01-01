"""Offline Zone manifest, exported paths and backward-compatible GIS profile QA."""
import contextlib
import copy
import io
import json
import math
from pathlib import Path, PurePosixPath
import re
import struct
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
TOOLS = ROOT / "tools"
MANIFEST = ROOT / "data" / "zones_manifest.json"
sys.path.insert(0, str(TOOLS))
import osm_to_glb as bake


def read_manifest():
    return json.loads(MANIFEST.read_text(encoding="utf-8"),
                      object_pairs_hook=bake._unique_json)


class ZoneManifestTests(unittest.TestCase):
    def setUp(self):
        self.manifest = read_manifest()
        self.zones = self.manifest["zones"]
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.out = Path(self.tmp.name)
        self.sample = TOOLS / "examples" / "sample.osm"
        self.dem = TOOLS / "examples" / "sample_dem.asc"

    def numeric(self, value, lo, hi, integer=False):
        self.assertIn(type(value), (int,) if integer else (int, float))
        self.assertTrue(math.isfinite(value))
        self.assertLessEqual(lo, value)
        self.assertLessEqual(value, hi)

    def godot_path(self, value, prefix="res://", suffix=None, existing=True):
        self.assertIsInstance(value, str)
        self.assertTrue(value.startswith(prefix))
        rel = value[len(prefix):]
        path = PurePosixPath(rel)
        self.assertFalse(path.is_absolute())
        self.assertNotIn("..", path.parts)
        self.assertNotIn("\\", rel)
        self.assertTrue(rel)
        if suffix:
            self.assertTrue(rel.endswith(suffix))
        if existing:
            full = (ROOT / rel).resolve()
            self.assertTrue(full.is_relative_to(ROOT.resolve()))
            self.assertTrue(full.is_file(), value)
            return full
        return path

    def run_bake(self, *args, out=None):
        out = out or self.out
        stderr = io.StringIO()
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(stderr):
            result = bake.main([*map(str, args), "--out-dir", str(out)])
        return result, stderr.getvalue()

    def metadata(self, out=None):
        return json.loads(((out or self.out) / "map_meta.json").read_text(encoding="utf-8"))

    def test_01_schema_and_activation(self):
        self.assertEqual(set(self.manifest), {"schema_version", "default_zone", "units",
                                             "activation", "packaging", "zones"})
        self.assertIs(type(self.manifest["schema_version"]), int)
        self.assertEqual(self.manifest["schema_version"], 1)
        self.assertEqual(self.manifest["units"], {"runtime_distance": "world_m",
                                                "bake_distance": "source_m", "size": "bytes"})
        self.assertEqual(self.manifest["default_zone"], "city")
        self.assertEqual(set(self.zones), {"city", "rural", "mountain"})
        activation = self.manifest["activation"]
        self.assertEqual(activation["fallback_zone"], "city")
        self.numeric(activation["max_active_zones"], 1, 1, integer=True)
        for key in ("require_ready_for_player", "require_no_active_order", "allow_placeholder_qa",
                    "require_collision_and_stop_qa"):
            self.assertIs(activation[key], True)
        self.assertEqual([k for k, v in self.zones.items() if v["default_enabled"]], ["city"])
        for zone, row in self.zones.items():
            with self.subTest(zone=zone):
                self.assertEqual(set(row), {"label", "scene_path", "ready", "default_enabled",
                                          "has_traffic", "extent_world_m", "status",
                                          "static_triangle_budget", "max_glb_bytes", "current_glb",
                                          "pool", "lod", "bake_profile", "package", "notes"})
                for key in ("ready", "default_enabled", "has_traffic"):
                    self.assertIs(row[key], zone == "city")
                self.assertEqual(row["status"], "playable" if row["ready"] else "placeholder")
                self.assertIsInstance(row["label"], str)
                self.assertTrue(row["label"].strip())
                self.assertIsInstance(row["notes"], str)
                self.assertTrue(row["notes"].strip())
                self.numeric(row["extent_world_m"], 10, 2000)

    def test_02_scene_paths_match_config_and_placeholders(self):
        config = (ROOT / "scripts" / "config.gd").read_text(encoding="utf-8")
        zone_block = config.split("const ZONES := {", 1)[1].split("\n}", 1)[0]
        seen = set()
        for zone, row in self.zones.items():
            with self.subTest(zone=zone):
                path = self.godot_path(row["scene_path"], suffix=".tscn")
                self.assertNotIn(path, seen)
                seen.add(path)
                text = path.read_text(encoding="utf-8")
                self.assertIn(f'zone_id = "{zone}"', text)
                cfg = next(line for line in zone_block.splitlines() if f'"{zone}":' in line)
                self.assertIn(f'"scene": "{row["scene_path"]}"', cfg)
                self.assertIn(f'"ready": {str(row["ready"]).lower()}', cfg)
                if row["ready"]:
                    self.assertIn('path="' + row["current_glb"]["path"] + '"', text)
                    self.assertIn('name="CityGLB"', text)
                    self.assertIn('path="res://scripts/city.gd"', text)
                    self.assertTrue((ROOT / "scripts/city.gd").is_file())
                else:
                    self.assertIsNone(row["current_glb"])
                    self.assertIn('path="res://scripts/zone.gd"', text)
                    self.assertTrue((ROOT / "scripts/zone.gd").is_file())
                    self.assertNotIn(".glb", text)
                    self.assertRegex(text, rf"(?m)^extent = {row['extent_world_m']}(?:\.0)?$")
                    self.assertRegex(cfg, rf'"extent": {row["extent_world_m"]}(?:\.0)?[,}}]')
        # city extent is radius * grid step + 8 in Config.world_extent().
        city_block = config.split("const CITY := {", 1)[1].split("\n}", 1)[0]
        step = float(re.search(r'"grid_step"\s*:\s*([\d.]+)', city_block)[1])
        radius = int(re.search(r'"grid_radius"\s*:\s*(\d+)', city_block)[1])
        self.assertEqual(self.zones["city"]["extent_world_m"], step * radius + 8)

    def test_03_city_glb_actual_stats(self):
        row = self.zones["city"]
        info = row["current_glb"]
        self.assertEqual(info["source"], "stylized_phase3b")
        raw = self.godot_path(info["path"], suffix=".glb").read_bytes()
        self.assertEqual(struct.unpack_from("<4sII", raw), (b"glTF", 2, len(raw)))
        size, kind = struct.unpack_from("<I4s", raw, 12)
        self.assertEqual(kind, b"JSON")
        gltf = json.loads(raw[20:20 + size])
        self.assertEqual({m["name"] for m in gltf["meshes"]}, {"RoadSurface", "CityStatic"})
        primitives = [p for mesh in gltf["meshes"] for p in mesh["primitives"]]
        triangles = 0
        for primitive in primitives:
            self.assertEqual(primitive.get("mode", 4), 4)
            count = gltf["accessors"][primitive["indices"]]["count"]
            self.assertEqual(count % 3, 0)
            triangles += count // 3
        self.assertEqual(info["triangles"], triangles)
        self.assertEqual(info["mesh_batches"], len(primitives))
        self.assertEqual(info["bytes"], len(raw))
        self.assertEqual(info["embedded_images"], len(gltf.get("images", [])))
        self.assertLessEqual(triangles, row["static_triangle_budget"])
        self.assertLessEqual(len(raw), row["max_glb_bytes"])

    def test_04_budget_pool_lod_and_profiles(self):
        config = (ROOT / "scripts/config.gd").read_text(encoding="utf-8")
        crowd = config.split("const CROWD := {", 1)[1].split("\n}", 1)[0]
        for zone, row in self.zones.items():
            with self.subTest(zone=zone):
                self.numeric(row["static_triangle_budget"], 35000, 35000, integer=True)
                self.numeric(row["max_glb_bytes"], 1, 1500000, integer=True)
                pool = row["pool"]
                self.numeric(pool["near_radius_world_m"], 1, row["extent_world_m"])
                self.numeric(pool["spawn_min_radius_world_m"], 1, pool["near_radius_world_m"] - 1)
                self.numeric(pool["player_safe_radius_world_m"], 1, pool["spawn_min_radius_world_m"])
                for key in ("vehicles_max", "walkers_max"):
                    self.numeric(pool[key], 0, 10, integer=True)
                if zone == "city":
                    for key, cfg_key in (("near_radius_world_m", "near_radius"),
                                         ("spawn_min_radius_world_m", "spawn_min_radius"),
                                         ("player_safe_radius_world_m", "player_safe_radius"),
                                         ("vehicles_max", "pool_vehicles_max"),
                                         ("walkers_max", "pool_walkers_max")):
                        self.assertEqual(pool[key], float(re.search(rf'"{cfg_key}":\s*([\d.]+)', crowd)[1]))
                lod = row["lod"]
                self.assertIs(lod["runtime_enabled"], False)
                near, mid, far = (lod[k + "_radius_world_m"] for k in ("near", "mid", "far"))
                self.numeric(near, pool["near_radius_world_m"], row["extent_world_m"])
                self.numeric(mid, near + 1, row["extent_world_m"] * 2)
                self.numeric(far, mid + 1, row["extent_world_m"] * 2)
                self.numeric(lod["hysteresis_world_m"], 0.1, min(mid - near, far - mid) / 2)
                profile = bake.load_zone_profile(MANIFEST, zone)
                self.assertEqual(profile["out_dir"], Path("tools/out") / zone)
                self.assertEqual(profile["max_triangles"], row["static_triangle_budget"])
                self.assertEqual(profile["max_glb_bytes"], row["max_glb_bytes"])
                for key, value in row["bake_profile"].items():
                    self.assertEqual(profile[key], value)

    def test_05_packaging_paths_and_current_export(self):
        pack = self.manifest["packaging"]
        self.assertEqual(pack["test_layout"], "embedded")
        self.assertIs(pack["external_packs_enabled"], False)
        self.numeric(pack["pack_contract_version"], 1, 1, integer=True)
        self.numeric(pack["base_ipa_growth_budget_bytes"], 1, 10 * 1024**2, integer=True)
        self.numeric(pack["max_optional_pack_bytes"], 1500000, 16 * 1024**2, integer=True)
        self.assertEqual(pack["texture_policy"], "vertex_color_first_astc_if_needed")
        paths = set()
        for zone, row in self.zones.items():
            package = row["package"]
            if zone == "city":
                self.assertEqual(package["test_delivery"], "base")
                self.assertIsNone(package["planned_pack_path"])
                self.assertIsNone(package["planned_resource_prefix"])
            else:
                self.assertEqual(package["test_delivery"], "placeholder_only")
                path = self.godot_path(package["planned_pack_path"], prefix="user://",
                                       suffix=".pck", existing=False)
                prefix = self.godot_path(package["planned_resource_prefix"], existing=False)
                self.assertEqual(path, PurePosixPath(f"zone_packs/{zone}-v1.pck"))
                self.assertEqual(prefix, PurePosixPath(f"zone_packs/{zone}"))
                self.assertNotIn(path, paths)
                paths.add(path)
                self.assertFalse((ROOT / prefix).exists(), "Pack contents must not leak into base IPA")
        presets = (ROOT / "export_presets.cfg").read_text(encoding="utf-8")
        ios = presets.split('name="iOS Xcode"', 1)[1]
        includes = next(line for line in ios.splitlines()
                        if line.startswith('include_filter=')).split('"')[1].split(',')
        self.assertIn('data/*.json', includes)
        self.assertIn('assets/zones/osm_city_v2/*.txt', includes)
        self.assertIn('assets/zones/osm_city_v2/ATTRIBUTION.md', includes)
        self.assertTrue((ROOT / 'assets/zones/osm_city_v2/CDLA-Permissive-2.0.txt').is_file())
        self.assertFalse((ROOT / "data/.gdignore").exists())
        project = (ROOT / "project.godot").read_text(encoding="utf-8")
        self.assertIn("textures/vram_compression/import_etc2_astc=true", project)

    def test_06_zone_bakes_apply_profile_and_keep_geometry_contract(self):
        for zone in self.zones:
            with self.subTest(zone=zone):
                out = self.out / zone
                rc, error = self.run_bake("--zone", zone, "--osm", self.sample,
                                          "--dem", self.dem, out=out)
                self.assertEqual(rc, 0, error)
                meta = self.metadata(out)
                applied = meta["zone"]
                self.assertEqual(applied["id"], zone)
                self.assertEqual(applied["manifest_schema_version"], 1)
                self.assertEqual(meta["schema_version"], 1)
                self.assertEqual(meta["glb"], "map.glb")
                for key, value in self.zones[zone]["bake_profile"].items():
                    self.assertEqual(applied["applied_profile"][key], value)
                stats = meta["mesh_stats"]
                self.assertLessEqual(stats["triangles"], self.zones[zone]["static_triangle_budget"])
                self.assertEqual(stats["glb_bytes"], (out / "map.glb").stat().st_size)
                self.assertTrue(meta["pickup_candidates"])
                self.assertTrue(meta["dropoff_candidates"])
                self.assertEqual(meta["source"]["type"], "synthetic_demo")

    def test_07_explicit_overrides_and_legacy_defaults(self):
        rc, error = self.run_bake("--zone", "mountain", "--osm", self.sample,
                                  "--scale", "0.5", "--terrain-step", "20",
                                  "--max-triangles", "20000")
        self.assertEqual(rc, 0, error)
        meta = self.metadata()
        self.assertEqual(meta["projection"]["scale_game_units_per_meter"], 0.5)
        self.assertEqual(meta["zone"]["applied_profile"]["terrain_step"], 20)
        self.assertEqual(meta["mesh_stats"]["limits"]["max_triangles"], 20000)
        rc, error = self.run_bake("--osm", self.sample, out=self.out / "legacy")
        self.assertEqual(rc, 0, error)
        legacy = self.metadata(self.out / "legacy")
        self.assertNotIn("zone", legacy)
        self.assertEqual(legacy["projection"]["scale_game_units_per_meter"], 1)
        self.assertEqual(legacy["mesh_stats"]["limits"], {"max_triangles": 35000,
                                                        "max_glb_bytes": 1500000})
        self.assertEqual(legacy["mesh_stats"]["triangles"], 96)

    def test_08_caps_fail_before_writing(self):
        for key, value in (("--max-triangles", 35001), ("--max-glb-bytes", 1500001),
                           ("--max-span", 401), ("--max-points-per-kind", 33)):
            with self.subTest(flag=key):
                rc, error = self.run_bake("--zone", "city", "--osm", self.sample, key, value)
                self.assertEqual(rc, 1)
                self.assertIn("zone cap", error)
                self.assertFalse((self.out / "map.glb").exists())
                self.assertFalse((self.out / "map_meta.json").exists())

    def test_09_invalid_custom_manifest_fails_closed(self):
        path = self.out / "bad.json"
        variants = [
            ("wrong_version", lambda m: m.update(schema_version=2)),
            ("bool_cap", lambda m: m["zones"]["city"].update(static_triangle_budget=True)),
            ("excess_triangles", lambda m: m["zones"]["city"].update(static_triangle_budget=35001)),
            ("bad_scale", lambda m: m["zones"]["city"]["bake_profile"].update(scale=0)),
            ("missing_zone", lambda m: m["zones"].pop("rural")),
            ("nonfinite", lambda m: m["zones"]["city"]["bake_profile"].update(terrain_step=float("nan"))),
        ]
        for name, mutate in variants:
            with self.subTest(case=name):
                bad = copy.deepcopy(self.manifest)
                mutate(bad)
                path.write_text(json.dumps(bad), encoding="utf-8")
                rc, error = self.run_bake("--zone", "city", "--manifest", path)
                self.assertEqual(rc, 1, error)
                self.assertFalse((self.out / "map.glb").exists())
                self.assertFalse((self.out / "map_meta.json").exists())
        path.write_text('{"schema_version":1,"schema_version":2}', encoding="utf-8")
        rc, error = self.run_bake("--zone", "city", "--manifest", path)
        self.assertEqual(rc, 1)
        self.assertIn("duplicate manifest key", error)
        rc, error = self.run_bake("--manifest", MANIFEST)
        self.assertEqual(rc, 1)
        self.assertIn("requires --zone", error)

    def test_10_default_staging_path_and_cwd_independent_manifest(self):
        # Run outside checkout; manifest discovery is relative to the script.
        proc = subprocess.run([sys.executable, str(TOOLS / "osm_to_glb.py"),
                               "--zone", "rural", "--osm", str(self.sample)],
                              cwd=self.out, capture_output=True, text=True)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        staging = self.out / "tools/out/rural"
        self.assertTrue((staging / "map.glb").is_file())
        self.assertEqual(self.metadata(staging)["zone"]["id"], "rural")
        self.assertFalse((self.out / "tools/out/map.glb").exists())


if __name__ == "__main__":
    unittest.main()
