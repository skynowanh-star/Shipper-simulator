extends Node
## Phase 4A regression (tích hợp data/*.json: loader, hao mòn 4 bộ phận, va chạm, phạt/GPLX, kinh tế, save migration):
## XDG_DATA_HOME="$(mktemp -d)" godot --headless --path . res://tests/phase4a.tscn

const RpgDataScript := preload("res://scripts/rpg_data.gd")
const MainScript := preload("res://scripts/main.gd")

var failures := 0
var total := 0

func check(condition: bool, message: String) -> void:
	total += 1
	if not condition:
		failures += 1
		push_error("FAIL: " + message)
	else:
		print("PASS: " + message)

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	if GameState.has_character():
		push_error("Use a fresh isolated XDG_DATA_HOME.")
		get_tree().quit(2)
		return
	GameState.set_process(false)

	_test_rpg_data_loader()
	_test_rpg_data_fallback()
	await _test_gameplay_integration()

	print("Phase4A: %d/%d PASS; failures: %d" % [total - failures, total, failures])
	GameState.running = false
	get_tree().quit(0 if failures == 0 else 1)

func _test_rpg_data_loader() -> void:
	check(RpgData.all_loaded(), "loader: all 4 data/*.json files loaded cleanly")
	check(RpgData.warnings.is_empty(), "loader: zero validation warnings (%s)" % [RpgData.warnings])
	check(RpgData.parts_by_id.size() == 4, "loader: indexed 4 vehicle parts")
	check(RpgData.violations_by_id.size() == 6 and RpgData.accidents.size() == 3, "loader: indexed 6 violations & 3 accident bands")
	check(RpgData.careers_by_id.size() == 4 and RpgData.peak_windows.size() >= 3, "loader: indexed 4 careers & peak windows")
	check(RpgData.events_by_id.size() >= 25 and not RpgData.dialogue_line("police_red_light", 0).is_empty(), "loader: indexed Vietnamese NPC dialogues")
	check(RpgData.fuel_price_per_liter() == 20000, "loader: fuel price loaded from vehicle_wear.json (20000)")
	check(is_equal_approx(RpgData.part_multiplier("brake_pads", 50.0), 1.0) and is_equal_approx(RpgData.part_multiplier("brake_pads", 30.0), 0.8) and is_equal_approx(RpgData.part_multiplier("brake_pads", 10.0), 0.45), "loader: lowest matching threshold selected for brake_pads")
	check(RpgData.accident_for_score(0.0).is_empty(), "loader: score=0 is not treated as an accident")
	check(str(RpgData.accident_for_score(10.0).get("id", "")) == "collision_light" and str(RpgData.accident_for_score(40.0).get("id", "")) == "collision_medium" and str(RpgData.accident_for_score(100.0).get("id", "")) == "collision_severe", "loader: accident bands [0,25), [25,65), [65,100]")
	check(RpgData.order_economy_multiplier("food_shipper", 450.0, false) > 1.0 and RpgData.order_economy_multiplier("food_shipper", 450.0, true) <= 1.621, "loader: peak & rain multiplier capped at combined_multiplier_cap")

func _test_rpg_data_fallback() -> void:
	var broken := RpgDataScript.new()
	var ok := broken.reload_from_dir("res://nonexistent_phase4a_dir")
	check(not ok and not broken.all_loaded() and broken.warnings.size() >= 4, "fallback: missing dir fails safely with warnings")
	check(broken.fuel_price_per_liter() == int(Config.LIVING.fuel_per_liter), "fallback: fuel price falls back to Config")
	check(is_equal_approx(broken.part_multiplier("engine", 10.0), 1.0), "fallback: part_multiplier defaults to 1.0")
	broken.free()

func _test_gameplay_integration() -> void:
	var world := preload("res://scenes/main.tscn").instantiate()
	add_child(world)
	await get_tree().process_frame

	var bike = world.get_node("Player")
	var orders = world.get_node("OrderManager")
	var services = world.get_node("Services")
	var hud = world.get_node("HUD")

	check(GameState.create_character("QA 4A", "Xanh ngọc", "59-4A", "Sài Gòn"), "p4a: create character")
	GameState.resume_game()
	GameState.advance_clock(30)
	check(GameState.phase == "work", "p4a: entered work phase")

	# 1. Batched distance wear & 4-part condition sync.
	var eng_before := GameState.part_condition("engine")
	GameState.apply_distance_wear(10.0)
	check(GameState.part_condition("engine") < eng_before and GameState.part_condition("tires") < 100.0 and GameState.bike_condition < 100.0, "wear: distance degrades 4 parts and bike_condition")

	# 2. Mild physics & visual effects when worn (engine smoke, slower accel, weaker brake, cargo bruising).
	GameState.part_conditions["engine"] = 30.0
	GameState.part_conditions["brake_pads"] = 30.0
	GameState.part_conditions["cargo_box"] = 30.0
	GameState._recalc_bike_condition()
	for i in 2:
		await get_tree().physics_frame
	var smoke := bike.get_node_or_null("Visual/ExhaustSmoke") as Node3D
	check(smoke != null and smoke.visible, "wear: ExhaustSmoke turns visible when engine <40%")

	# Compare accel when engine worn vs healthy.
	bike.restore_pose()
	Input.action_press("gas")
	for i in 15:
		await get_tree().physics_frame
	var worn_speed := float(bike.speed)
	Input.action_release("gas")

	# Compare braking with worn brake_pads vs healthy.
	bike.speed = 10.0
	Input.action_press("brake")
	for i in 10:
		await get_tree().physics_frame
	var speed_after_worn_brake := float(bike.speed)
	Input.action_release("brake")

	GameState.part_conditions["engine"] = 100.0
	GameState.part_conditions["brake_pads"] = 100.0
	GameState._recalc_bike_condition()
	bike.restore_pose()
	Input.action_press("gas")
	for i in 15:
		await get_tree().physics_frame
	var healthy_speed := float(bike.speed)
	Input.action_release("gas")

	bike.speed = 10.0
	Input.action_press("brake")
	for i in 10:
		await get_tree().physics_frame
	var speed_after_healthy_brake := float(bike.speed)
	Input.action_release("brake")

	check(worn_speed > 0.5 and worn_speed < healthy_speed, "wear: worn engine accelerates slower than healthy (%.2f < %.2f)" % [worn_speed, healthy_speed])
	check(speed_after_worn_brake > speed_after_healthy_brake, "wear: worn brake_pads brake slower than healthy (%.2f > %.2f)" % [speed_after_worn_brake, speed_after_healthy_brake])
	check(smoke != null and not smoke.visible, "wear: ExhaustSmoke hides when engine healthy")

	# Worn cargo_box increases cargo shock damage.
	orders.rng.seed = 9
	orders.generate_offer()
	GameState.order.boom = false
	GameState.order.change_address = false
	orders.interact_at(Vector3.ZERO)
	orders.interact_at(Config.stop_position(int(GameState.order.from)))
	GameState.part_conditions["cargo_box"] = 100.0
	GameState.order.integrity = 100.0
	GameState.order.spill_reported = true
	orders.cargo_shock(1.0)
	var dmg_healthy := 100.0 - float(GameState.order.integrity)
	GameState.part_conditions["cargo_box"] = 30.0
	GameState.order.integrity = 100.0
	orders.cargo_shock(1.0)
	var dmg_worn := 100.0 - float(GameState.order.integrity)
	check(dmg_worn > dmg_healthy, "wear: worn cargo_box bruises cargo more (%.1f > %.1f)" % [dmg_worn, dmg_healthy])

	# 3. Repair & Refuel integration.
	GameState.money = 500000
	GameState.part_conditions["engine"] = 10.0
	check(not GameState.repair_part("engine", "change_oil"), "repair: oil change rejected on critically worn engine (<15%)")
	check(GameState.repair_part("engine", "engine_minor_repair") and GameState.part_condition("engine") >= 80.0, "repair: engine_minor_repair restores engine to >=80%")
	GameState.part_conditions["brake_pads"] = 30.0
	GameState._recalc_bike_condition()
	check(services.try_interact(Vector3(0, 0, 16)) and GameState.part_condition("brake_pads") > 99.0 and GameState.bike_condition > 99.0, "repair: roadside TIỆM SỬA XE restores all 4 parts")

	GameState.fuel = 1.0
	GameState.money = 200000
	var money_before_fuel := GameState.money
	GameState.refuel()
	var expected_cost := ceili((Config.fuel_capacity(0) - 1.0) * 20000.0)
	check(money_before_fuel - GameState.money == expected_cost, "fuel: refuel uses vehicle_wear.json 20000 đ/L (%d == %d)" % [money_before_fuel - GameState.money, expected_cost])

	# 4. Collisions (light / medium / severe) & CSGT / GPLX.
	check(MainScript.compute_impact_score(3.0, false) < 25.0 and MainScript.compute_impact_score(16.0, true) >= 65.0, "collision: impact_score maps low obstacle to light and high AI hit to severe")
	var stars_before := GameState.stars
	var money_before_col := GameState.money
	var res_light := GameState.handle_collision(12.0, false, false)
	check(res_light.level == "collision_light" and res_light.compensation == 0 and GameState.stars < stars_before, "collision: light obstacle scrape wears bike & stars without 3rd-party compensation")
	var res_med := GameState.handle_collision(45.0, true, true)
	check(res_med.level == "collision_medium" and res_med.compensation > 0 and res_med.police_called and GameState.money < money_before_col, "collision: medium AI hit applies compensation & police report")
	var res_sev := GameState.handle_collision(85.0, true, false)
	check(res_sev.level == "collision_severe" and res_sev.police_called and res_sev.stop_delivery, "collision: severe hit always triggers police & stop_delivery")

	# Red light violation deducts GPLX points separately from stars and never auto-impounds.
	GameState.license_points = 12
	GameState.traffic_record_count = 0
	var v1 := GameState.traffic_violation(true, "red_light")
	check(v1.fined and v1.points_deducted == 4 and GameState.license_points == 8 and not v1.repeat_review, "csgt: red_light deducts 4 GPLX points (12 -> 8)")
	var v2 := GameState.traffic_violation(true, "red_light")
	check(v2.fined and GameState.license_points == 4 and v2.repeat_review and GameState.running, "csgt: 2nd violation triggers repeat_review without auto-impound")

	# 5. Save/load backward compatibility (old v1 save without part_conditions/license_points).
	var snap := GameState.snapshot()
	snap.erase("part_conditions")
	snap.erase("license_points")
	snap.erase("traffic_record_count")
	snap["bike_condition"] = 72.0
	var f := FileAccess.open(GameState.SAVE_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(snap))
	f.close()
	check(GameState.load_game() and is_equal_approx(GameState.part_condition("tires"), 72.0) and GameState.license_points == 12, "save: v1 save migrates missing part_conditions & license_points cleanly")

	# 6. HUD compact status does not block touch & preserves Phase 3A contract.
	var vst := hud.get_node_or_null("SafeArea/WorkUI/StatusCard/VBoxContainer/VehicleStatusLabel") as Label
	var job_btn := hud.get_node_or_null("SafeArea/WorkUI/StatusCard/VBoxContainer/TopRow/JobButton") as Button
	check(vst != null and vst.mouse_filter == Control.MOUSE_FILTER_IGNORE and "GPLX" in vst.text, "hud: VehicleStatusLabel shows wear/GPLX with MOUSE_FILTER_IGNORE")
	check(job_btn != null and is_equal_approx(float(Config.VEHICLE.max_speed), 17.0), "contract: JobButton and max_speed=17.0 preserved")
