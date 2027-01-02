"""Schema/invariant regression tests for isolated RPG data (stdlib only)."""
import json
import math
import re
import unittest
from datetime import date
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DATA = ROOT / "data"
FILES = ("vehicle_wear", "traffic_fines", "jobs_economy", "npc_dialogues")
ID = re.compile(r"^[a-z][a-z0-9_]*$")
SOURCE_ROW = re.compile(r"^\| `([a-z][a-z0-9_]*)` \| \[", re.MULTILINE)


def unique_object(pairs):
    obj = {}
    for key, value in pairs:
        if key in obj:
            raise ValueError(f"Duplicate JSON key: {key}")
        obj[key] = value
    return obj


def reject_constant(token):
    raise ValueError(f"Invalid JSON constant: {token}")


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=unique_object,
                      parse_constant=reject_constant)


def walk(value):
    yield value
    if isinstance(value, dict):
        for item in value.values():
            yield from walk(item)
    elif isinstance(value, list):
        for item in value:
            yield from walk(item)


class TestRpgData(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.data = {name: read_json(DATA / f"{name}.json") for name in FILES}
        cls.readme = (DATA / "README.md").read_text(encoding="utf-8")
        cls.events = cls.data["npc_dialogues"]["events"]
        cls.event_ids = {e["id"] for e in cls.events}

    def keys(self, obj, *required):
        self.assertIsInstance(obj, dict)
        self.assertFalse(set(required) - obj.keys(),
                         f"Missing keys: {set(required) - obj.keys()} in {obj}")

    def string(self, value):
        self.assertIsInstance(value, str)
        self.assertTrue(value.strip())
        self.assertNotIn("\ufffd", value)

    def identifier(self, value):
        self.string(value)
        self.assertRegex(value, ID)

    def num(self, value, lo=0, hi=None, integer=False):
        # bool is a subclass of int; do not accept true as a price, etc.
        self.assertIn(type(value), (int,) if integer else (int, float))
        self.assertTrue(math.isfinite(value))
        self.assertGreaterEqual(value, lo)
        if hi is not None:
            self.assertLessEqual(value, hi)

    def boolean(self, value):
        self.assertIs(type(value), bool)

    def array(self, value, minimum=1):
        self.assertIsInstance(value, list)
        self.assertGreaterEqual(len(value), minimum)

    def enum(self, value, choices):
        self.string(value)
        self.assertIn(value, choices)

    def interval(self, value, *, lo=0, hi=None, integer=False):
        self.keys(value, "min", "max")
        self.assertEqual(set(value), {"min", "max"})
        self.num(value["min"], lo, hi, integer)
        self.num(value["max"], lo, hi, integer)
        self.assertLessEqual(value["min"], value["max"])

    def money(self, value, hi=100_000_000):
        self.interval(value, hi=hi, integer=True)

    def refs(self, values, valid, minimum=0):
        self.array(values, minimum)
        for val in values:
            self.identifier(val)
            self.assertIn(val, valid)
        self.assertEqual(len(values), len(set(values)))

    def iso_date(self, value):
        self.string(value)
        self.assertEqual(date.fromisoformat(value).isoformat(), value)

    def test_01_utf8_json_and_isolation(self):
        self.assertFalse((DATA / ".gdignore").exists(),
                         "Phase 4A requires removing data/.gdignore so Godot exports data/*.json")
        presets = (ROOT / "export_presets.cfg").read_text(encoding="utf-8")
        filters = [line.split('"')[1].split(',') for line in presets.splitlines()
                   if line.startswith('include_filter=')]
        self.assertEqual(len(filters), 3)
        for includes in filters:
            self.assertIn('data/*.json', includes)
            self.assertIn('assets/zones/osm_city_v2/*.txt', includes)
            self.assertIn('assets/zones/osm_city_v2/ATTRIBUTION.md', includes)
        self.assertIn('data/README.md', presets)
        self.assertEqual({p.name for p in DATA.glob("*.json")},
                         {f"{name}.json" for name in FILES} | {"zones_manifest.json", "shop_catalog.json", "city_asset_catalog.json", "qa150_greenery.json", "qa160_frontage_layers.json", "qa160_road_details.json", "qa160_canopy_layout.json", "qa160_street_life.json", "qa160_dog_routes.json"})
        shops=json.loads((DATA/"shop_catalog.json").read_text(encoding="utf-8"))["shops"]
        self.assertEqual(set(map(int,shops)),{0,1,2,3,*range(12,24),*range(40,48)})
        self.assertEqual(len({v["name"] for v in shops.values()}),24)
        self.assertTrue(all(v["products"] and v["shop_facade"] if "shop_facade" in v else v["products"] and v["facade"] for v in shops.values()))
        style=json.loads((DATA/"city_asset_catalog.json").read_text(encoding="utf-8"))
        self.assertEqual(set(style["districts"]),{"commercial","residential","alley"})
        for pools in style["districts"].values():
            for key,ids in pools.items():
                self.assertTrue(ids and all(0<=i<len(style[key]) for i in ids))
        for name, doc in self.data.items():
            with self.subTest(file=name):
                self.keys(doc, "schema_version", "currency", "balance_note")
                self.num(doc["schema_version"], 1, 1, integer=True)
                self.assertEqual(doc["currency"], "VND")
                self.string(doc["balance_note"])

    def test_02_no_negative_nonfinite_or_duplicate_ids(self):
        seen = set()
        for name, doc in self.data.items():
            for item in walk(doc):
                with self.subTest(file=name):
                    if type(item) in (int, float):
                        self.num(item)
                    if isinstance(item, str):
                        self.string(item)
                    if isinstance(item, dict) and "id" in item:
                        ident = item["id"]
                        self.identifier(ident)
                        self.assertNotIn(ident, seen)
                        seen.add(ident)

    def test_03_research_sources(self):
        source_ids = SOURCE_ROW.findall(self.readme)
        self.assertGreaterEqual(len(source_ids), 10)
        self.assertEqual(len(set(source_ids)), len(source_ids))
        referenced = set()
        for doc in self.data.values():
            for obj in walk(doc):
                if isinstance(obj, dict) and "source_ids" in obj:
                    self.refs(obj["source_ids"], set(source_ids))
                    referenced.update(obj["source_ids"])
        self.assertEqual(referenced, set(source_ids), "Unused or unlisted sources")
        for source_id in source_ids:
            row = next(line for line in self.readme.splitlines()
                       if line.startswith(f"| `{source_id}` |"))
            self.assertIn("](https://", row)

    def test_04_fuel(self):
        doc = self.data["vehicle_wear"]
        self.keys(doc, "fuel", "parts")
        fuel = doc["fuel"]
        self.keys(fuel, "label", "game_price_vnd_per_liter",
                  "consumption_l_per_km", "price_snapshots")
        self.string(fuel["label"])
        self.num(fuel["game_price_vnd_per_liter"], 5000, 100000, integer=True)
        self.num(fuel["consumption_l_per_km"], 0.005, 0.2)
        self.array(fuel["price_snapshots"], 2)
        dates = []
        for snapshot in fuel["price_snapshots"]:
            self.keys(snapshot, "id", "date", "grade", "retail_ceiling_vnd_per_liter", "source_ids")
            self.iso_date(snapshot["date"])
            dates.append(snapshot["date"])
            self.enum(snapshot["grade"], {"RON95-III", "E10RON95-III"})
            self.num(snapshot["retail_ceiling_vnd_per_liter"], 5000, 100000, integer=True)
            self.array(snapshot["source_ids"])
        self.assertEqual(dates, sorted(set(dates)))
        self.assertTrue({"2025", "2026"} <= {d[:4] for d in dates})

    def test_05_vehicle_parts(self):
        parts = self.data["vehicle_wear"]["parts"]
        self.array(parts, 4)
        effects = {"tires": "grip", "brake_pads": "braking_force",
                   "engine": "acceleration", "cargo_box": "cargo_protection"}
        self.assertEqual({p["id"] for p in parts}, set(effects))
        self.assertEqual(len(parts), 4)
        for part in parts:
            with self.subTest(part=part["id"]):
                self.keys(part, "id", "label", "max_condition_pct", "wear_per_km_pct",
                          "wear_per_impact_pct", "thresholds", "services")
                self.string(part["label"])
                self.num(part["max_condition_pct"], 100, 100, integer=True)
                self.num(part["wear_per_km_pct"], 0.001, 10)
                self.num(part["wear_per_impact_pct"], 0.001, 100)
                self.array(part["thresholds"], 2)
                levels, mults, chances = [], [], []
                for threshold in part["thresholds"]:
                    self.keys(threshold, "id", "below_pct", "effect", "multiplier",
                              "failure_probability_per_km", "event_id")
                    self.num(threshold["below_pct"], 1, 99, integer=True)
                    self.assertEqual(threshold["effect"], effects[part["id"]])
                    self.num(threshold["multiplier"], 0, 1)
                    self.num(threshold["failure_probability_per_km"], 0, 1)
                    self.assertIn(threshold["event_id"], self.event_ids)
                    levels.append(threshold["below_pct"])
                    mults.append(threshold["multiplier"])
                    chances.append(threshold["failure_probability_per_km"])
                self.assertEqual(levels, sorted(set(levels), reverse=True))
                self.assertTrue({40, 15} <= set(levels))
                self.assertEqual(mults, sorted(mults, reverse=True))
                self.assertEqual(chances, sorted(chances))
                self.assertGreater(chances[-1], 0)

    def test_06_vehicle_services(self):
        parts = self.data["vehicle_wear"]["parts"]
        for part in parts:
            self.array(part["services"], 2)
            replacements = []
            for service in part["services"]:
                with self.subTest(service=service["id"]):
                    self.keys(service, "id", "label", "mode", "price_vnd",
                              "duration_game_minutes", "restore_floor_pct", "source_ids", "note")
                    self.string(service["label"])
                    self.string(service["note"])
                    self.enum(service["mode"], {"maintenance", "repair", "replace"})
                    self.money(service["price_vnd"], hi=10_000_000)
                    self.assertGreater(service["price_vnd"]["min"], 0)
                    self.interval(service["duration_game_minutes"], lo=1, hi=1440, integer=True)
                    self.num(service["restore_floor_pct"], 1, 100, integer=True)
                    if service["mode"] == "replace":
                        self.assertEqual(service["restore_floor_pct"], 100)
                        replacements.append(service)
                    else:
                        self.assertLess(service["restore_floor_pct"], 100)
            self.assertTrue(replacements)

    def test_07_legal_violations(self):
        doc = self.data["traffic_fines"]
        self.keys(doc, "legal_as_of", "scope", "police_policy", "violations", "accidents")
        self.iso_date(doc["legal_as_of"])
        self.string(doc["scope"])
        self.array(doc["violations"], 6)
        # Snapshot referenced in README: Article 7, ND 168/2024 and ND 238/2026.
        expected = {
            "red_light": (4_000_000, 6_000_000, 4),
            "wrong_way": (4_000_000, 6_000_000, 2),
            "wrong_lane": (600_000, 800_000, 0),
            "no_helmet": (400_000, 600_000, 0),
            "unsafe_gap_collision": (600_000, 800_000, 0),
            "violation_causing_accident": (10_000_000, 14_000_000, 10),
        }
        self.assertEqual({v["id"] for v in doc["violations"]}, set(expected))
        for violation in doc["violations"]:
            with self.subTest(violation=violation["id"]):
                self.keys(violation, "id", "label", "legal", "gameplay")
                self.string(violation["label"])
                legal, game = violation["legal"], violation["gameplay"]
                self.keys(legal, "fine_vnd", "license_points_deducted", "article",
                          "conditions", "source_ids")
                self.money(legal["fine_vnd"])
                self.num(legal["license_points_deducted"], 0, 12, integer=True)
                actual = (legal["fine_vnd"]["min"], legal["fine_vnd"]["max"],
                          legal["license_points_deducted"])
                self.assertEqual(actual, expected[violation["id"]])
                self.string(legal["article"])
                self.string(legal["conditions"])
                self.assertEqual(set(legal["source_ids"]), {"law_168", "law_238"})
                self.keys(game, "reputation_loss_stars", "event_id", "handling",
                          "repeat_handling", "automatic_impound")
                self.num(game["reputation_loss_stars"], 0, 5)
                self.assertIn(game["event_id"], self.event_ids)
                self.assertEqual(game["handling"], "record_and_decision")
                self.assertEqual(game["repeat_handling"], "review_by_police")
                self.assertIs(game["automatic_impound"], False)

    def test_08_police_policy(self):
        policy = self.data["traffic_fines"]["police_policy"]
        self.keys(policy, "license_points_max", "warning_event_id", "record_event_id",
                  "impound_review_event_id", "warning_rule", "impound_rule",
                  "automatic_repeat_impound", "source_ids", "fine_selection", "accident_rule")
        self.num(policy["license_points_max"], 12, 12, integer=True)
        self.assertIs(policy["automatic_repeat_impound"], False)
        for key in ("warning_event_id", "record_event_id", "impound_review_event_id"):
            self.assertIn(policy[key], self.event_ids)
        for key in ("warning_rule", "impound_rule", "accident_rule"):
            self.string(policy[key])
        self.assertEqual(policy["fine_selection"], "legal_range_only_on_confirmed_violation")
        self.assertEqual(set(policy["source_ids"]), {"law_168", "law_238"})

    def test_09_accident_levels(self):
        rows = self.data["traffic_fines"]["accidents"]
        self.array(rows, 3)
        self.assertEqual([a["id"] for a in rows],
                         ["collision_light", "collision_medium", "collision_severe"])
        previous = 0
        last_comp, last_damage = 0, 0
        for row in rows:
            with self.subTest(level=row["id"]):
                self.keys(row, "id", "label", "impact_score", "gameplay_compensation_vnd",
                          "cargo_damage_pct", "reputation_loss_stars", "event_id",
                          "police_trigger", "stop_delivery")
                self.string(row["label"])
                self.interval(row["impact_score"], hi=100)
                self.assertEqual(previous, row["impact_score"]["min"])
                self.assertGreater(row["impact_score"]["max"], previous)
                previous = row["impact_score"]["max"]
                self.money(row["gameplay_compensation_vnd"])
                self.interval(row["cargo_damage_pct"], hi=100)
                self.assertGreaterEqual(row["gameplay_compensation_vnd"]["min"], last_comp)
                self.assertGreaterEqual(row["cargo_damage_pct"]["min"], last_damage)
                last_comp = row["gameplay_compensation_vnd"]["max"]
                last_damage = row["cargo_damage_pct"]["max"]
                self.num(row["reputation_loss_stars"], 0, 5)
                self.assertIn(row["event_id"], self.event_ids)
                self.enum(row["police_trigger"],
                          {"report_or_dispute", "report_or_injury_or_dispute", "always"})
                self.boolean(row["stop_delivery"])
                self.assertEqual(row["stop_delivery"], row["id"] != "collision_light")
        self.assertEqual(previous, 100)
        self.assertEqual(rows[-1]["police_trigger"], "always")

    def test_10_careers(self):
        doc = self.data["jobs_economy"]
        self.keys(doc, "careers", "peak_windows_game_minutes", "cod_rules", "penalty_rules")
        careers = doc["careers"]
        self.array(careers, 4)
        contracts = {"food_shipper": ("day", "app"), "cod_courier": ("week", "warehouse"),
                     "cargo_truck": ("gig", "phone"), "vip_express": ("month_contract", "contract")}
        self.assertEqual(len(careers), len(contracts))
        self.assertEqual({c["id"] for c in careers}, set(contracts))
        money_keys = ("starting_capital_vnd", "refundable_deposit_vnd", "cod_float_vnd",
                      "order_payout_vnd", "tip_vnd", "late_penalty_vnd", "damage_penalty_vnd")
        for job in careers:
            with self.subTest(job=job["id"]):
                self.keys(job, "id", "label", "pay_period", "order_source", "base_salary_vnd",
                          *money_keys, "peak_multiplier", "rain_multiplier", "combined_multiplier_cap",
                          "penalty_cap_pct_of_order_payout", "late_reputation_loss_stars",
                          "event_ids", "source_ids", "note")
                self.string(job["label"])
                self.string(job["note"])
                self.assertEqual((job["pay_period"], job["order_source"]), contracts[job["id"]])
                self.num(job["base_salary_vnd"], 0, 100_000_000, integer=True)
                if job["pay_period"] == "gig":
                    self.assertEqual(job["base_salary_vnd"], 0)
                else:
                    self.assertGreater(job["base_salary_vnd"], 0)
                for key in money_keys:
                    self.money(job[key])
                self.assertGreater(job["order_payout_vnd"]["min"], 0)
                self.assertEqual(job["tip_vnd"]["min"], 0)
                self.assertLessEqual(job["cod_float_vnd"]["max"], job["starting_capital_vnd"]["max"])
                self.num(job["peak_multiplier"], 1, 3)
                self.num(job["rain_multiplier"], 1, 3)
                self.num(job["combined_multiplier_cap"],
                         max(job["peak_multiplier"], job["rain_multiplier"]), 5)
                self.assertLessEqual(job["combined_multiplier_cap"],
                                     job["peak_multiplier"] * job["rain_multiplier"] + 0.005)
                self.num(job["penalty_cap_pct_of_order_payout"], 0, 100, integer=True)
                self.num(job["late_reputation_loss_stars"], 0, 5)
                self.refs(job["event_ids"], self.event_ids, minimum=1)
                self.array(job["source_ids"])

    def test_11_peak_windows(self):
        windows = self.data["jobs_economy"]["peak_windows_game_minutes"]
        self.array(windows, 3)
        previous = 0
        for window in windows:
            self.keys(window, "id", "start_minute", "end_minute")
            self.identifier(window["id"])
            self.num(window["start_minute"], previous, 1439, integer=True)
            self.num(window["end_minute"], window["start_minute"] + 1, 1440, integer=True)
            previous = window["end_minute"]

    def test_12_cod_and_penalties(self):
        doc = self.data["jobs_economy"]
        cod, penalty = doc["cod_rules"], doc["penalty_rules"]
        self.keys(cod, "settle_each_shift", "cod_is_income", "deposit_is_income",
                  "deposit_refundable_subject_to_settlement", "retry_event_id",
                  "unreachable_event_id", "refused_event_id", "note")
        for key in ("settle_each_shift", "deposit_refundable_subject_to_settlement"):
            self.assertIs(cod[key], True)
        for key in ("cod_is_income", "deposit_is_income"):
            self.assertIs(cod[key], False)
        for key in ("retry_event_id", "unreachable_event_id", "refused_event_id"):
            self.assertIn(cod[key], self.event_ids)
        self.string(cod["note"])
        self.keys(penalty, "verified_driver_fault_only", "external_delay_grace_game_minutes",
                  "cap_combined_penalties", "note")
        self.assertIs(penalty["verified_driver_fault_only"], True)
        self.assertIs(penalty["cap_combined_penalties"], True)
        self.num(penalty["external_delay_grace_game_minutes"], 0, 120, integer=True)
        self.string(penalty["note"])

    def test_13_event_schema_and_scenarios(self):
        doc = self.data["npc_dialogues"]
        self.keys(doc, "locale", "events")
        self.assertEqual(doc["locale"], "vi-VN")
        self.array(self.events, 25)
        contexts = {"restaurant", "customer", "road_user", "police", "environment", "mechanic"}
        self.assertEqual({e["context"] for e in self.events}, contexts)
        needed = {"restaurant_ready", "restaurant_rush", "restaurant_busy", "restaurant_liquid",
                  "customer_on_time", "customer_tip", "customer_late", "customer_damaged", "customer_damage_refused",
                  "customer_no_answer", "customer_refuse", "customer_reschedule",
                  "customer_address_change", "road_cutoff", "road_hard_brake",
                  "road_minor_collision", "road_medium_collision", "road_severe_collision",
                  "police_warning", "police_record", "police_red_light", "police_wrong_lane",
                  "police_collision", "police_impound_review", "environment_traffic",
                  "environment_rain", "environment_flood", "environment_breakdown"}
        self.assertTrue(needed <= self.event_ids)
        for e in self.events:
            with self.subTest(event=e["id"]):
                self.keys(e, "id", "context", "trigger_state", "next_state", "probability",
                          "delay_game_minutes", "speed_multiplier", "cargo_damage_pct",
                          "stop_required", "lines", "source_ids")
                self.enum(e["context"], contexts)
                self.identifier(e["trigger_state"])
                self.identifier(e["next_state"])
                self.num(e["probability"], 0, 1)
                self.num(e["delay_game_minutes"], 0, 1440, integer=True)
                self.num(e["speed_multiplier"], 0, 1)
                self.num(e["cargo_damage_pct"], 0, 100)
                self.boolean(e["stop_required"])
                self.array(e["lines"])
                for line in e["lines"]:
                    self.string(line)
                    self.assertLessEqual(len(line), 180)
                    self.assertTrue(any(ord(c) > 127 for c in line), "Expected Vietnamese UTF-8")
                self.assertEqual(len(e["lines"]), len(set(e["lines"])))

    def test_14_event_links(self):
        # Validate all cross-file singular/plural references, including future entries.
        by_id = {e["id"]: e for e in self.events}
        for doc in self.data.values():
            for obj in walk(doc):
                if isinstance(obj, dict):
                    for k, value in obj.items():
                        if k == "event_id" or k.endswith("_event_id"):
                            self.assertIn(value, by_id)
                        if k == "event_ids":
                            self.refs(value, set(by_id), minimum=1)
        for part in self.data["vehicle_wear"]["parts"]:
            for threshold in part["thresholds"]:
                event = by_id[threshold["event_id"]]
                self.assertEqual(event["context"], "mechanic")
                if threshold["failure_probability_per_km"] > 0:
                    self.assertTrue(event["stop_required"])
        for v in self.data["traffic_fines"]["violations"]:
            self.assertEqual(by_id[v["gameplay"]["event_id"]]["context"], "police")
        for a in self.data["traffic_fines"]["accidents"]:
            event = by_id[a["event_id"]]
            self.assertEqual(event["context"], "road_user")
            self.assertEqual(event["cargo_damage_pct"], 0, "No duplicate collision damage")
            self.assertEqual(event["stop_required"], a["stop_delivery"])

    def test_15_strict_decoder_rejects_invalid_json(self):
        for bad in ('{"x":1,"x":2}', '{"x":NaN}', '{"x":Infinity}', '{"x":-Infinity}'):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                json.loads(bad, object_pairs_hook=unique_object, parse_constant=reject_constant)


if __name__ == "__main__":
    unittest.main()
