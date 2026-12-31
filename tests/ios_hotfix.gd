extends Node
## Isolated regression: XDG_DATA_HOME="$(mktemp -d)" godot --headless --path . res://tests/ios_hotfix.tscn
const MainScript := preload("res://scripts/main.gd")
const TrafficScript := preload("res://scripts/traffic.gd")
var total := 0
var failures := 0

func check(ok: bool, msg: String) -> void:
	total += 1
	if ok:
		print("PASS: " + msg)
	else:
		failures += 1
		push_error("FAIL: " + msg)

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	if GameState.has_character():
		get_tree().quit(2)
		return
	GameState.set_process(false)
	var world := preload("res://scenes/main.tscn").instantiate()
	add_child(world)
	await get_tree().process_frame
	var traffic = world.get_node("Traffic")
	var bike = world.get_node("Player")
	var hud = world.get_node("HUD")
	var city = world.get_node("City")
	traffic.set_physics_process(false)
	check(int(ProjectSettings.get_setting("display/window/handheld/orientation.ios")) == 2 and MainScript.preferred_landscape_orientation("iOS") == DisplayServer.SCREEN_REVERSE_LANDSCAPE, "iOS native/runtime orientation agrees")
	check(traffic._ai.size() == 8, "all eight collidable AI still spawned")
	var spawn_clear := true
	for ai in traffic._ai:
		var pos: Vector3 = ai.node.global_position
		var step := float(Config.CITY.grid_step)
		var center := Vector2(roundf(pos.x / step), roundf(pos.z / step)) * step
		spawn_clear = spawn_clear and Vector2(pos.x, pos.z).distance_to(center) >= 9.0 and pos.distance_to(bike.position) >= 8.0
	check(spawn_clear, "AI starts away from intersections and rider")
	var clear := true
	var start: Vector3 = traffic._ai[0].node.position
	for i in 900:
		traffic.time += 1.0 / 60.0
		traffic._move_ai(1.0 / 60.0)
		for ai in traffic._ai:
			clear = clear and traffic._footprint_clear(ai, ai.node.global_position, ai.node.rotation.y)
	check(clear, "AI footprints stay clear through 900 simulation steps")
	check(start.distance_to(traffic._ai[0].node.position) > 1.0, "AI continues moving")
	traffic._reset_ai_spawns()
	check(traffic._ai.size() == 8, "next-day reposition preserves AI pool")
	traffic._refresh_signals(true)
	var visible_count := 0
	for pole in traffic._poles:
		if pole.label.visible:
			visible_count += 1
	check(visible_count <= 2 and float(traffic._poles[0].label.pixel_size) <= 0.0061, "small countdowns only near relevant junction")

	check(GameState.create_character("QA", "Xanh ngọc", "59-QA", "Sài Gòn"), "new profile")
	GameState.resume_game()
	GameState.advance_clock(30.0)
	check(GameState.phase == "work", "work phase")
	traffic.time = float(Config.TRAFFIC.green) + float(Config.TRAFFIC.yellow) + 0.5
	traffic._cooldown = 0.0
	var prev := Vector3(0, 0, 8)
	var next := Vector3(0, 0, 3)
	var before: int = traffic.violations
	traffic._check_player_crossing(prev, next, 5.0)
	check(traffic.violations == before + 1, "actual red light produces one violation")
	traffic._cooldown = 0.0
	traffic._check_player_crossing(prev, next, 5.0)
	check(traffic.violations == before + 1, "same junction remains latched after cooldown")
	traffic._check_player_crossing(next, Vector3(0, 0, -18), 0.0)
	traffic._check_player_crossing(prev, next, 5.0)
	check(traffic.violations == before + 2, "a new pass after leaving junction can be penalized")
	traffic._check_player_crossing(next, Vector3(0, 0, -18), 0.0)
	traffic._check_player_crossing(prev, next, 5.0)
	check(traffic.violations == before + 2, "global CSGT cooldown also suppresses immediate re-entry")

	GameState.money = 150000
	GameState.ledger.penalty = 0
	GameState.ledger.road_penalty = 0
	GameState.order.clear()
	var first := GameState.handle_collision(100.0, true, true)
	check(first.compensation <= int(Config.ROAD_BALANCE.collision_severe) and first.compensation > 0, "severe incident compensation is capped")
	for i in 12:
		GameState.handle_collision(100.0, true, true)
		GameState.traffic_violation(true)
	check(GameState.ledger.road_penalty == int(Config.ROAD_BALANCE.daily_cap) and GameState.money == -50000, "mixed road charges obey shared daily cap")
	GameState.save_game()
	GameState.ledger.road_penalty = 0
	check(GameState.load_game() and GameState.ledger.road_penalty == int(Config.ROAD_BALANCE.daily_cap), "daily road cap survives save/load")
	GameState.money = -99999
	GameState.ledger.road_penalty = 0
	var fine := GameState.traffic_violation(true)
	check(fine.fine == 1 and GameState.money == -100000 and fine.fined, "debt floor limits charge but preserves official gameplay record")

	var safe: Control = hud.safe
	hud.safe_area_override = Rect2i(get_viewport().get_screen_transform() * Rect2(95, 20, 1090, 650))
	hud._layout_safe()
	await get_tree().process_frame
	await get_tree().process_frame
	hud.show_message("Thông báo thử nghiệm")
	hud.show_npc_dialogue({"context": "police", "speaker": "CSGT", "line": "Mời tấp vào lề.", "extra_note": "Phạt 100.000đ"})
	await get_tree().process_frame
	check(hud.dialogue_panel.visible and not hud.notification_panel.visible and "100.000" in hud.dialogue_line_label.text, "single dialogue banner with financial detail")
	var pad_clear := true
	var panel_rect: Rect2 = hud.dialogue_panel.get_global_rect()
	for pad in hud._touch_buttons:
		pad_clear = pad_clear and safe.get_global_rect().encloses(pad.get_global_rect()) and not panel_rect.intersects(pad.get_global_rect())
	check(pad_clear and safe.get_global_rect().encloses(panel_rect), "banner and all driving pads stay inside safe rect without overlap")
	hud.show_message("Cảnh báo khác")
	hud._process(5.0)
	check(not hud.dialogue_panel.visible and hud.notification_panel.visible and hud.notification.text == "Cảnh báo khác", "deferred system notice appears after dialogue")

	var end_box := city.get_node_or_null("RoadEndZ_0_1") as StaticBody3D
	check(end_box != null and absf(end_box.position.z - (Config.world_extent() - 1.85)) < 0.01, "road-end collider matches baked Jersey blocks")
	var limit := Config.world_extent()
	var cam := MainScript.constrain_camera(Vector3(limit + 8.0, 6, -limit - 10.0), limit)
	check(absf(cam.x) < limit and absf(cam.z) < limit and cam.y == 6.0, "chase camera stays inside perimeter")
	GameState.bike_pose = [0.0, Config.world_limit(), PI]
	bike.restore_pose()
	check(bike.position.z <= limit - 3.3 + 0.01, "old save pose pulled in before barrier")
	# Actual physics: coast into new end collider, then reverse away from it.
	GameState.fuel = 3.0
	bike.position = Vector3(0, 0.05, limit - 7.0)
	bike.rotation.y = PI
	bike.speed = 17.0
	Input.action_press("gas")
	for i in 40:
		await get_tree().physics_frame
	Input.action_release("gas")
	check(bike.position.z < limit - 2.0, "bike cannot penetrate road-end blocks at full speed")
	var stopped_at: float = bike.position.z
	Input.action_press("reverse")
	for i in 45:
		await get_tree().physics_frame
	Input.action_release("reverse")
	check(bike.position.z < stopped_at - 0.5, "bike reverses away from barrier instead of sticking")
	GameState.phase = "room"
	GameState.sleep_next_day()
	check(int(GameState.ledger.road_penalty) == 0, "road cap resets next day")
	GameState.running = false
	print("iOS hotfix: %d/%d PASS; failures: %d" % [total - failures, total, failures])
	get_tree().quit(0 if failures == 0 else 1)
