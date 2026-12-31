extends Node
## Phase 3C regression (độc lập smoke 24/24, mobile_controls 28/28, phase2 42/42, phase3a 33/33):
## XDG_DATA_HOME="$(mktemp -d)" godot --headless --path . res://tests/phase3c.tscn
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
	var world := preload("res://scenes/main.tscn").instantiate()
	add_child(world)
	await get_tree().process_frame

	var bike = world.get_node("Player")
	var traffic = world.get_node("Traffic")
	var city = world.get_node("City")
	var cam: Camera3D = world.get_node("Camera3D")

	check(GameState.create_character("Phase3C QA", "Xanh ngọc", "59-3C 99999", "Sài Gòn"), "p3c: create character")
	GameState.resume_game()
	GameState.advance_clock(30)
	await get_tree().process_frame
	check(GameState.phase == "work", "p3c: entered work phase")
	check(float(Config.VEHICLE.max_speed) == 17.0, "p3c: max_speed remains 17.0 untouched")

	# 1. Hoạt ảnh xe người chơi: bánh xe quay theo vận tốc, nghiêng khi ôm cua, chúi mũi khi phanh gấp.
	GameState.fuel = 3.0
	var spin0: float = bike.front_wheel.rotation.x
	Input.action_press("gas")
	Input.action_press("steer_right")
	for i in 35:
		await get_tree().physics_frame
	var spin1: float = bike.front_wheel.rotation.x
	var lean1: float = bike.visual.rotation.z
	check(absf(spin1 - spin0) > 0.2 and is_equal_approx(bike.front_wheel.rotation.x, bike.rear_wheel.rotation.x), "p3c: player wheels spin with velocity")
	check(absf(lean1) > 0.05, "p3c: player visual leans when cornering (%.3f rad)" % lean1)
	Input.action_release("gas")
	Input.action_release("steer_right")
	Input.action_press("brake")
	for i in 12:
		await get_tree().physics_frame
	var brake_pitch: float = bike.visual.rotation.x
	var brake_dip: float = bike.visual.position.y
	Input.action_release("brake")
	check(brake_pitch < -0.015 and brake_dip < -0.005, "p3c: player visual pitches & dips on hard brake (pitch=%.3f, dip=%.3f)" % [brake_pitch, brake_dip])
	bike.restore_pose()

	# 2. Hoạt ảnh xe AI: bánh xe quay + AiWheelsMM MultiMesh + nghiêng cua / chúi mũi phanh.
	check(traffic._ai.size() == 8, "p3c: 8 route AI vehicles preserved")
	var ai0: Dictionary = traffic._ai[0]
	var ai_spin_before: float = float(ai0.wheel_spin)
	ai0.speed = 6.5
	traffic._animate_ai_motion(ai0, Vector3(1, 0, 0), 6.5, 0.1)
	check(not is_equal_approx(float(ai0.wheel_spin), ai_spin_before), "p3c: AI wheel_spin advances with velocity")
	# Mô phỏng ôm cua gắt & phanh gấp trên xe AI.
	ai0.node.rotation.y = 0.0
	ai0.yaw_init = true
	ai0.speed = 6.0
	traffic._animate_ai_motion(ai0, Vector3(1, 0, 0), 7.5, 0.08)
	var ai_vis: Node3D = ai0.visual
	check(absf(ai_vis.rotation.z) > 0.005 and ai_vis.rotation.x < -0.005, "p3c: AI visual leans on turn & pitches on brake (roll=%.3f, pitch=%.3f)" % [ai_vis.rotation.z, ai_vis.rotation.x])
	var wheels_mm := traffic.get_node_or_null("AiWheelsMM") as MultiMeshInstance3D
	check(wheels_mm != null and wheels_mm.multimesh.instance_count >= 22, "p3c: AiWheelsMM single MultiMesh batches all AI wheels")

	# 3. Object pooling < 20 m quanh camera & MultiMesh vỉa hè.
	GameState.minute = 480.0 # 08:00 cao điểm sáng
	traffic.advance(0.1)
	var stats_rush: Dictionary = traffic.get_density_stats()
	check(int(stats_rush.pool_vehicles_max) == int(Config.CROWD.pool_vehicles_max) and int(stats_rush.pool_walkers_max) == int(Config.CROWD.pool_walkers_max), "p3c: fixed pre-allocated pools for near vehicles & walkers")
	var recycles_before := int(stats_rush.pool_recycles)
	# Dịch chuyển camera sang góc khác và kiểm tra pool tự tái chế về quanh camera (< 20 m), không tăng node.
	var child_count_before := traffic.get_child_count()
	cam.global_position = Vector3(32.0, 6.2, -32.0)
	bike.position = Vector3(32.0, 0.05, -24.0)
	traffic.advance(0.1)
	var stats_after: Dictionary = traffic.get_density_stats()
	check(int(stats_after.pool_recycles) > recycles_before and traffic.get_child_count() == child_count_before, "p3c: object pool recycles without allocating new nodes (%d -> %d)" % [recycles_before, int(stats_after.pool_recycles)])
	var all_near := true
	for pv in traffic._pool_vehicles:
		if bool(pv.active):
			var d := Vector2((pv.node as Node3D).position.x - cam.global_position.x, (pv.node as Node3D).position.z - cam.global_position.z).length()
			if d > float(Config.CROWD.near_radius) + 1.5:
				all_near = false
	check(all_near, "p3c: active pooled vehicles stay within <20 m bubble around camera")

	var near_w_mm := traffic.get_node_or_null("NearWalkersMM") as MultiMeshInstance3D
	var sw_mm := traffic.get_node_or_null("SidewalkWalkersMM") as MultiMeshInstance3D
	var seat_mm := traffic.get_node_or_null("SeatedPatronsMM") as MultiMeshInstance3D
	check(near_w_mm != null and sw_mm != null and seat_mm != null, "p3c: NearWalkersMM, SidewalkWalkersMM & SeatedPatronsMM exist")
	check(sw_mm.multimesh.instance_count == int(Config.CROWD.sidewalk_walkers_max) and seat_mm.multimesh.instance_count == int(Config.CROWD.seated_patrons_max), "p3c: sidewalk & seated MultiMesh capacities match Config.CROWD")

	# 4. Lưu lượng theo khung giờ trong ngày (cao điểm đông hơn trưa vắng, tối bật đèn đường/xe).
	GameState.minute = 480.0 # 08:00 cao điểm sáng
	world._sync_environment(true)
	var rush: Dictionary = traffic.get_density_stats()
	GameState.minute = 750.0 # 12:30 trưa vắng
	world._sync_environment(true)
	var midday: Dictionary = traffic.get_density_stats()
	check(int(rush.active_pool_vehicles) > int(midday.active_pool_vehicles) and int(rush.visible_sidewalk_walkers) > int(midday.visible_sidewalk_walkers), "p3c: rush hour has higher vehicle & walker density than midday lull")
	check(not bool(midday.lights_on) and not city.are_night_lights_on(), "p3c: daytime keeps street lights & headlights off")

	GameState.minute = 990.0 # 16:30 chiều tối -> bật đèn đường & đèn xe
	world._sync_environment(true)
	var evening: Dictionary = traffic.get_density_stats()
	var ai_lights_mm := traffic.get_node_or_null("AiHeadlightsMM") as MultiMeshInstance3D
	var player_hl := bike.get_node_or_null("Visual/Body/Steering/HeadlightFX") as Node3D
	check(bool(evening.lights_on) and ai_lights_mm != null and ai_lights_mm.visible, "p3c: evening turns on AI vehicle headlights MultiMesh")
	check(city.are_night_lights_on() and player_hl != null and player_hl.visible, "p3c: evening turns on city street lights & player headlight")
	check(int(evening.visible_seated_patrons) > int(midday.visible_seated_patrons), "p3c: evening sidewalk cafe/stall patrons busier than midday")

	print("Phase3C: %d/%d PASS; failures: %d" % [total - failures, total, failures])
	GameState.running = false
	get_tree().quit(0 if failures == 0 else 1)
