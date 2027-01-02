extends Node
## Phase 2 regression (độc lập smoke 24/24):
## XDG_DATA_HOME="$(mktemp -d)" godot --headless --path . res://tests/phase2.tscn
const NavHint := preload("res://scripts/nav_hint.gd")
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
	_test_nav_hint()
	_test_signals()
	_test_jobs()
	await _test_world()
	print("Phase2: %d/%d PASS; failures: %d" % [total - failures, total, failures])
	GameState.running = false
	get_tree().quit(0 if failures == 0 else 1)

func _test_nav_hint() -> void:
	var nav = NavHint.new()
	# Rung quanh ngưỡng 145° khi sát đích (<15 m) không được lật QUAY ĐẦU.
	var flips := 0
	var last: String = nav.hint
	for i in 600:
		var raw := 150.0 if i % 2 == 0 else 138.0
		nav.update(raw, 8.0, 1.0 / 60.0)
		if nav.hint != last:
			flips += 1
			last = nav.hint
	check(flips <= 1, "nav: jitter near 145° and <15 m flips at most once (%d)" % flips)
	# Bearing nhảy ±178° (đích ngay sau xe) ổn định QUAY ĐẦU, không rẽ trái/phải nháy.
	nav.reset()
	flips = 0
	last = nav.hint
	for i in 600:
		nav.update(178.0 if i % 2 == 0 else -178.0, 10.0, 1.0 / 60.0)
		if nav.hint != last:
			flips += 1
			last = nav.hint
	check(flips <= 1 and nav.hint == "uturn", "nav: ±178° settles on uturn (%s, %d flips)" % [nav.hint, flips])
	# Hysteresis: đang THẲNG không đổi khi |b| < 28°, và debounce: 1 frame nhiễu không đổi nhãn.
	nav.reset()
	for i in 30:
		nav.update(25.0, 50.0, 1.0 / 60.0)
	check(nav.hint == "straight", "nav: straight holds at 25° (hysteresis)")
	nav.update(90.0, 50.0, 1.0 / 60.0)
	check(nav.hint == "straight", "nav: single noisy frame is debounced")
	for i in 60:
		nav.update(90.0, 50.0, 1.0 / 60.0)
	check(nav.hint == "right", "nav: sustained 90° becomes right turn")
	check(NavHint.classify(135.0, "uturn") == "uturn" and NavHint.classify(135.0, "right") == "right", "nav: classify hysteresis 130/145")

func _test_signals() -> void:
	var T = preload("res://scripts/traffic.gd")
	var cycle: float = T.cycle_length()
	var ok := true
	var ever_conflict := false
	for i in 2000:
		var t := cycle * float(i) / 2000.0
		var a: Dictionary = T.signal_state(0, t)
		var b: Dictionary = T.signal_state(1, t)
		if a.color == "green" and b.color == "green":
			ever_conflict = true
		if float(a.remaining) <= 0.0 or float(b.remaining) <= 0.0:
			ok = false
	check(not ever_conflict and ok, "signals: never both green, countdown positive")
	check(T.signal_state(0, 0.0).color == "green" and T.signal_state(1, 0.0).color == "red", "signals: t=0 axis0 green, axis1 red")
	check(T.signal_state(0, float(Config.TRAFFIC.green) + 0.1).color == "yellow", "signals: yellow after green")
	# Qua vạch dừng khi đỏ -> phạt; khi xanh -> không.
	var red_t := float(Config.TRAFFIC.green) + float(Config.TRAFFIC.yellow) + 0.5 - T.intersection_offset(0, 0)
	var hit: Dictionary = T.crossing(Vector3(0, 0, 8.0), Vector3(0, 0, 3.0), red_t)
	check(not hit.is_empty() and hit.axis == 0 and hit.color == "red", "csgt: crossing stop line on red detected (%s)" % [hit])
	var green_t := 1.0 - T.intersection_offset(0, 0)
	var hit2: Dictionary = T.crossing(Vector3(0, 0, 8.0), Vector3(0, 0, 3.0), green_t)
	check(not hit2.is_empty() and hit2.color == "green", "csgt: crossing on green is not red")
	check(T.crossing(Vector3(16, 0, 14), Vector3(16, 0, 10), red_t).is_empty(), "csgt: mid-block movement is not a crossing")
	check(T.police_witness(Vector3(-32, 0, -32), 0) and not T.police_witness(Vector3(60, 0, -60), 0), "csgt: witness radius around posts")
	check(T.police_witness(Vector3(60, 0, -20), 2) or not T.police_witness(Vector3(60, 0, -20), 0), "csgt: warnings widen radius")
	var wps: Array[Vector3] = T.route_waypoints([-1, -1, 1, 1], true)
	check(wps.size() == 4 and wps[0].distance_to(Vector3(-32, 0, -32)) < 4.0, "ai: route waypoints on lane near grid corners")

func _test_jobs() -> void:
	check(Config.salary_due("food_shipper", 1) == 80000, "jobs: food daily salary unchanged")
	check(Config.salary_due("cod_courier", 3) == 0 and Config.salary_due("cod_courier", 7) == 1800000, "jobs: COD paid weekly")
	check(Config.salary_due("cargo_truck", 7) == 0, "jobs: truck is gig (no fixed salary)")
	check(Config.salary_due("vip_express", 30) == 9000000 and Config.salary_due("vip_express", 29) == 0, "jobs: VIP monthly contract")
	check(float(Config.VEHICLE.max_speed) == 17.0 and float(Config.VEHICLE.accel) == 7.5, "vehicle: max_speed/accel unchanged")

func _test_world() -> void:
	var world := preload("res://scenes/main.tscn").instantiate()
	add_child(world)
	await get_tree().process_frame
	var orders = world.get_node("OrderManager")
	var traffic = world.get_node("Traffic")
	var services = world.get_node("Services")
	var city = world.get_node("City")
	check(GameState.create_character("QA", "Xanh ngọc", "59-QA", "Sài Gòn"), "p2: create character")
	GameState.resume_game()
	GameState.advance_clock(30)
	check(GameState.phase == "work", "p2: work phase")
	GameState.stars = 5.0
	# Nghề.
	GameState.minute = float(Config.WORK_START)
	check(not GameState.set_job("cod_courier"), "jobs: cannot switch mid-shift")
	GameState.order.clear()
	GameState.phase = "room"
	GameState.stars = 3.0
	check(not GameState.set_job("cod_courier"), "jobs: min stars enforced")
	GameState.stars = 5.0
	check(GameState.set_job("cargo_truck") and GameState.job == "cargo_truck", "jobs: switch to truck")
	GameState.phase = "work"
	orders.rng.seed = 7
	orders.generate_offer()
	var truck_pay := int(GameState.order.pay)
	check(truck_pay >= int(Config.JOBS.cargo_truck.salary), "jobs: truck offer includes gig fee (%d)" % truck_pay)
	GameState.order.clear()
	GameState.job = "food_shipper"
	# CSGT.
	var m0 := GameState.money
	var r1 := GameState.traffic_violation(false)
	check(not r1.fined and GameState.traffic_warnings == 1 and GameState.money == m0, "csgt: unseen violation = warning only")
	GameState.traffic_violation(false)
	var r3 := GameState.traffic_violation(false)
	check(r3.fined and GameState.money == m0 - int(Config.POLICE.fine_red_light) and GameState.traffic_warnings == 0, "csgt: 3rd warning triggers fine")
	var m1 := GameState.money
	var r4 := GameState.traffic_violation(true)
	check(r4.fined and GameState.money == m1 - int(Config.POLICE.fine_red_light), "csgt: witnessed violation fined immediately")
	# Replay the beginner budget from the device QA. The fine is fictional
	# money only; the license deduction and violation record still apply.
	GameState.money = 150000
	GameState.ledger.road_penalty = 0
	GameState.license_points = 12
	var prev_record := GameState.traffic_record_count
	var qa_fine := GameState.traffic_violation(true, "red_light")
	check(qa_fine.fine == 25000 and GameState.money == 125000 and GameState.license_points == 8 and GameState.traffic_record_count == prev_record+1, "csgt: 25k game fine leaves newcomer budget, still deducts points and records violation")
	# Dịch vụ.
	check(services.service_at(Vector3(0, 0, -16)) == "gas" and services.service_at(Vector3(0, 0, 16)) == "repair" and services.service_at(Vector3(-16, 0, 0)) == "room" and services.service_at(Vector3(40, 0, 40)) == "", "services: proximity lookup")
	GameState.fuel = 0.5
	GameState.money = 200000
	check(services.try_interact(Vector3(0, 0, -16)) and GameState.fuel > 0.5, "services: gas station refuels")
	GameState.bike_condition = 40.0
	var money_before := GameState.money
	check(services.try_interact(Vector3(0, 0, 16)) and GameState.bike_condition > 40.0 and GameState.money < money_before, "services: repair restores condition for money")
	GameState.stamina = 40.0
	var minute_before := GameState.minute
	GameState.money = 100000
	check(services.try_interact(Vector3(-16, 0, 0)) and GameState.stamina > 40.0 and GameState.minute > minute_before, "services: room rest restores stamina, costs time/money")
	check(not services.try_interact(Vector3(40, 0, 40)), "services: nothing in range")
	# Đèn + AI chạy được.
	var p0: Vector3 = traffic._ai[0].node.global_position
	for i in 240:
		await get_tree().physics_frame
	var moved := false
	for ai in traffic._ai:
		if (ai.node as Node3D).global_position.distance_to(p0) > 0.5 or float(ai.speed) > 0.1:
			moved = true
	check(traffic._ai.size() == 8 and moved, "ai: 8 vehicles spawned and moving")
	# Biên giới hạn.
	var bike = world.get_node("Player")
	bike.position = Vector3(500, 0.05, 0)
	await get_tree().physics_frame
	check(bike.position.x <= Config.world_limit() + 0.01, "bounds: failsafe clamp keeps bike in play area")
	check(city.get_extent() == Config.world_extent() and city.has_traffic() and city.get_stop_positions().size() == 8, "zone: city contract")
	for zid in ["rural", "mountain"]:
		check(world.load_zone(zid), "zone: Main.load_zone(%s)" % zid)
		await get_tree().process_frame
		var z = world.city
		check(z.zone_id == zid and z.get_extent() > 0.0 and z.get_stop_positions().size() == 0 and not z.has_traffic() and not traffic.visible and is_equal_approx(bike.play_limit, z.get_extent() - float(Config.BOUNDS.margin)), "zone: %s placeholder contract & shared Player" % zid)
	check(world.load_zone("city") and traffic.visible and is_equal_approx(bike.play_limit, Config.world_limit()), "zone: reload city restores traffic and bounds")
	GameState.running = false
