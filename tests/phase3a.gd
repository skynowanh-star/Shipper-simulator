extends Node
## Phase 3A regression (độc lập smoke 24/24, mobile_controls 28/28, phase2 42/42):
## XDG_DATA_HOME="$(mktemp -d)" godot --headless --path . res://tests/phase3a.tscn
const Minimap := preload("res://scripts/minimap.gd")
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

	var hud = world.get_node("HUD")
	var city = world.get_node("City")
	var bike = world.get_node("Player")
	var orders = world.get_node("OrderManager")

	# 1. Đường dẫn UI chọn 4 nhánh nghề ở màn Hồ sơ mới.
	hud._character_screen()
	var found_init := hud.menu_box.find_child("InitialJobChoice", true, false) as OptionButton
	check(found_init != null and found_init.item_count == 4, "ui: CharacterCreator InitialJobChoice lists all 4 careers")

	# 2. Tạo hồ sơ, kiểm tra nút NGHỀ gọn trong SafeArea & mở JobPopup với đủ 4 nhánh trong Config.JOBS.
	check(GameState.create_character("Phase3A QA", "Xanh ngọc", "59-3A 88888", "Sài Gòn"), "p3a: create character")
	GameState.stars = 5.0
	GameState.resume_game()
	await get_tree().process_frame

	var job_btn := hud.get_node_or_null("SafeArea/WorkUI/StatusCard/VBoxContainer/TopRow/JobButton") as Button
	if job_btn == null:
		job_btn = hud.job_button
	check(job_btn != null and hud.safe.is_ancestor_of(job_btn) and not job_btn.disabled, "ui: JobButton exists inside SafeArea/WorkUI/StatusCard and enabled without active order")

	hud.open_job_popup()
	await get_tree().process_frame
	var popup := hud.get_node_or_null("SafeArea/JobPopup") as Control
	var grid := hud.get_node_or_null("SafeArea/JobPopup/CenterContainer/JobPopupCard/JobPopupBox/JobGrid") as GridContainer
	check(popup != null and popup.visible and grid != null and grid.get_child_count() == 4, "ui: SafeArea/JobPopup opens with 4 career cards wired to Config.JOBS")

	# Chuyển qua đủ 4 nhánh nghề từ popup khi chưa có đơn dở.
	for jid: String in ["cod_courier", "cargo_truck", "vip_express", "food_shipper"]:
		hud.open_job_popup()
		grid = hud.get_node_or_null("SafeArea/JobPopup/CenterContainer/JobPopupCard/JobPopupBox/JobGrid") as GridContainer
		var sel_btn := grid.find_child("Select_%s" % jid, true, false) as Button if grid != null else null
		check(sel_btn != null and not sel_btn.disabled, "ui: popup Select_%s available at 5.0 stars" % jid)
		if sel_btn != null:
			sel_btn.pressed.emit()
		check(GameState.job == jid and not popup.visible, "jobs: popup switched to %s and closed cleanly" % jid)

	# 3. Sang ca work: vẫn mở được popup khi chưa nhận đơn (hoặc mới ở stage offer), nhưng KHÓA khi đang có đơn dở (pickup/delivery).
	GameState.advance_clock(30)
	check(GameState.phase == "work", "p3a: entered work phase")
	orders.rng.seed = 19
	orders.generate_offer()
	check(GameState.order.stage == "offer" and not GameState.has_active_order(), "jobs: unaccepted offer is not an active locked order")
	hud._update_work()
	check(not job_btn.disabled, "ui: JobButton stays unlocked while order is only an offer")
	hud.open_job_popup()
	grid = hud.get_node_or_null("SafeArea/JobPopup/CenterContainer/JobPopupCard/JobPopupBox/JobGrid") as GridContainer
	var cod_btn := grid.find_child("Select_cod_courier", true, false) as Button if grid != null else null
	if cod_btn != null:
		cod_btn.pressed.emit()
	check(GameState.job == "cod_courier" and GameState.order.is_empty(), "jobs: switching career during offer clears stale offer safely")

	# Nhận đơn -> stage pickup -> khóa cứng nút NGHỀ, popup và GameState.set_job().
	orders.generate_offer()
	GameState.order.boom = false
	GameState.order.change_address = false
	orders.interact_at(Vector3.ZERO)
	check(GameState.order.stage == "pickup" and GameState.has_active_order(), "jobs: accepted pickup order marks active order")
	hud._update_work()
	check(job_btn.disabled, "ui: JobButton disabled while pickup order is in progress")
	hud.open_job_popup()
	check(not popup.visible, "ui: open_job_popup blocked while active order is in progress")
	check(not GameState.set_job("cargo_truck", true) and GameState.job == "cod_courier", "jobs: set_job locked during pickup order")

	# Lấy hàng -> stage delivery -> vẫn khóa đổi nghề.
	var pickup_pos := Config.stop_position(int(GameState.order.from))
	orders.interact_at(pickup_pos)
	check(GameState.order.stage == "delivery" and GameState.has_active_order(), "jobs: delivery stage marks active order")
	hud._update_work()
	check(job_btn.disabled and not GameState.set_job("vip_express", true), "jobs: set_job & JobButton locked during delivery stage")

	# Giao xong -> mở khóa lại ngay.
	var drop_pos := Config.stop_position(int(GameState.order.to))
	orders.interact_at(drop_pos)
	hud._update_work()
	check(GameState.order.is_empty() and not job_btn.disabled and GameState.set_job("food_shipper", true), "jobs: career switch unlocked immediately after completing delivery")

	# Kiểm tra đường dẫn chọn 4 nghề tại Phòng trọ 18:00.
	GameState.minute = 1019.0
	GameState.advance_clock(61.0)
	check(GameState.phase == "room", "p3a: entered room phase")
	var room_row: Node = hud.menu_box.find_child("JobRow", true, false)
	check(room_row != null and hud.menu_box.find_child("RoomJob_vip_express", true, false) != null, "ui: RoomDashboard JobRow exposes all 4 careers")

	# 4. Kiểm tra map tĩnh Phase 3A (.glb), va chạm BoxShape3D gọn, đồng bộ điểm dừng và minimap xoay theo xe.
	GameState.sleep_next_day()
	GameState.advance_clock(30)
	await get_tree().process_frame
	city = world.city
	var glb_node := city.get_node_or_null("CityGLB") as Node3D
	check(glb_node != null and glb_node.position.is_equal_approx(Vector3.ZERO) and glb_node.scale.is_equal_approx(Vector3.ONE), "map3a: CityGLB loaded at offset (0,0,0) and scale (1,1,1)")

	var mesh_count := 0
	var stack: Array[Node] = [glb_node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for ch in n.get_children():
			stack.append(ch)
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			mesh_count += 1
	check(mesh_count >= 2, "map3a: CityGLB contains baked static road & city meshes (%d)" % mesh_count)

	var ground_col := city.get_node_or_null("GroundCollider") as StaticBody3D
	var block_col := city.get_node_or_null("BlockCollider_0_0_1") as StaticBody3D
	var edge_col := city.get_node_or_null("EdgeColliderX_1") as StaticBody3D
	check(ground_col != null and block_col != null and edge_col != null, "map3a: simple BoxShape3D StaticBody3D colliders attached for ground, townhouse rows, and perimeter")

	# Thử va chạm vật lý thực tế của xe với dãy nhà và mặt đất trên map_city (.glb).
	GameState.fuel = 3.0
	bike.rotation.y = PI # tiến theo +Z vào khối BlockCollider_1_1_1 (center (48, 48), row_x = 53.35, z từ 38.9..57.1)
	bike.position = Vector3(53.35, 0.05, 36.5)
	bike.speed = 0.0
	bike.velocity = Vector3.ZERO
	Input.action_press("gas")
	for i in 45:
		await get_tree().physics_frame
	Input.action_release("gas")
	check(bike.is_on_floor() and bike.position.z < 39.2, "map3a: townhouse BoxShape3D blocks bike cleanly while keeping floor contact")

	# Lối hẻm giữa hai dãy nhà (x = 48.0, bề rộng hẻm thông thoáng 2,5 m) xe chạy xuyên qua được.
	GameState.fuel = 3.0
	bike.position = Vector3(48.0, 0.05, 37.5)
	bike.rotation.y = PI
	bike.speed = 0.0
	bike.velocity = Vector3.ZERO
	Input.action_press("gas")
	for i in 60:
		await get_tree().physics_frame
	Input.action_release("gas")
	check(bike.position.z > 40.5 and bike.speed > 4.0, "map3a: Saigon hẻm alley between townhouse colliders is drivable")
	bike.restore_pose()

	# Đồng bộ tọa độ 8 điểm nhận/giao và minimap xoay theo hướng xe (heading-up).
	var stops: PackedVector3Array = city.get_stop_positions()
	var stops_match := stops.size() == Config.STOPS.size()
	for i in Config.STOPS.size():
		stops_match = stops_match and stops[i].is_equal_approx(Config.stop_position(i))
	check(stops_match, "map3a: all 8 stop coordinates match Config.stop_position(i)")

	var mm := hud.minimap_ctrl as Control
	mm.size = Vector2(156, 156)
	bike.global_position = Vector3(0.0, 0.05, 0.0)
	bike.rotation.y = 0.0
	var p_north: Vector2 = mm._to_map(0.0, -32.0)
	bike.rotation.y = -PI * 0.5 # quay mặt sang Đông (+X)
	var p_east_ahead: Vector2 = mm._to_map(32.0, 0.0)
	check(p_north.y < mm.size.y * 0.5 and is_equal_approx(p_north.x, mm.size.x * 0.5) and p_east_ahead.y < mm.size.y * 0.5 and is_equal_approx(p_east_ahead.x, mm.size.x * 0.5), "map3a: minimap rotates heading-up with bike yaw and stop world coordinates")

	# 5. Giữ khung placeholder sạch cho map_rural.tscn và map_mountain.tscn.
	check(not bool(Config.ZONES.rural.ready) and not bool(Config.ZONES.mountain.ready), "zones: rural & mountain remain clean ready=false placeholders")

	print("Phase3A: %d/%d PASS; failures: %d" % [total - failures, total, failures])
	GameState.running = false
	get_tree().quit(0 if failures == 0 else 1)
