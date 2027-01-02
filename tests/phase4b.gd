extends Node
## Phase 4B regression (chọn nghề tạo hồ sơ + khóa giữa ca, hộp thoại NPC 39 sự kiện / 68 lời thoại, quan hệ NPC, sự kiện theo ngày, save migration):
## XDG_DATA_HOME="$(mktemp -d)" godot --headless --path . res://tests/phase4b.tscn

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

	_test_dialogue_catalog()
	await _test_phase4b_flow()

	print("Phase4B: %d/%d PASS; failures: %d" % [total - failures, total, failures])
	GameState.running = false
	get_tree().quit(0 if failures == 0 else 1)

func _test_dialogue_catalog() -> void:
	check(RpgData.is_loaded("npc_dialogues"), "data: npc_dialogues.json loaded")
	check(RpgData.dialogue_event_count() == 40, "data: npc_dialogues has 40 events (%d)" % RpgData.dialogue_event_count())
	check(RpgData.dialogue_line_count() == 70, "data: npc_dialogues has 70 lines (%d)" % RpgData.dialogue_line_count())
	for eid: String in ["restaurant_ready", "customer_on_time", "customer_late", "customer_damaged", "customer_damage_refused", "customer_no_answer", "customer_refuse", "road_minor_collision", "police_red_light"]:
		check(not RpgData.dialogue_line(eid, 0).is_empty(), "data: event '%s' resolves valid Vietnamese line" % eid)

func _test_phase4b_flow() -> void:
	var world := preload("res://scenes/main.tscn").instantiate()
	add_child(world)
	await get_tree().process_frame

	var hud = world.get_node("HUD")
	var orders = world.get_node("OrderManager")
	var touch: Control = hud.touch_controls

	# 1. Chọn nghề ngay tại màn Tạo hồ sơ (InitialJobChoice + InitialJobSummary).
	hud._character_screen()
	var init_job := hud.menu_box.find_child("InitialJobChoice", true, false) as OptionButton
	var init_sum := hud.menu_box.find_child("InitialJobSummary", true, false) as Label
	check(init_job != null and init_job.item_count == 4 and init_sum != null and not init_sum.text.is_empty(), "ui: CharacterCreator exposes InitialJobChoice (4 careers) + InitialJobSummary")

	# Tạo nhân vật với nghề khởi điểm cod_courier trước khi vào ca.
	check(GameState.create_character("QA 4B", "Xanh ngọc", "59-4B", "Sài Gòn", "cod_courier"), "jobs: create_character accepts initial_job before shift")
	check(GameState.job == "cod_courier", "jobs: initial career persisted as cod_courier")
	GameState.resume_game()
	await get_tree().process_frame

	# Đầu ngày mới (morning 06:30): được phép đổi nghề qua JobButton / JobPopup.
	hud._update_work()
	var job_btn: Button = hud.job_button
	check(GameState.phase == "morning" and GameState.can_switch_job() and not job_btn.disabled, "jobs: morning phase allows career switching")
	check(GameState.set_job("food_shipper") and GameState.job == "food_shipper", "jobs: switched to food_shipper at start of day")

	# Vào ca work (07:00): khóa đổi nghề giữa ca (kể cả khi không có đơn), chỉ mở lại ở Phòng trọ / đầu ngày mới.
	GameState.advance_clock(30)
	hud._update_work()
	check(GameState.phase == "work" and not GameState.can_switch_job() and job_btn.disabled, "jobs: mid-shift work phase locks JobButton and can_switch_job")
	hud.open_job_popup()
	check(not hud.job_popup.visible and not GameState.set_job("cod_courier", true), "jobs: JobPopup and set_job blocked mid-shift")

	# 2. Hộp thoại NPC (DialogueBox) tồn tại trong SafeArea, không chặn TouchControls.
	var dlg_box := hud.get_node_or_null("SafeArea/DialogueBox") as PanelContainer
	check(dlg_box != null and dlg_box.mouse_filter == Control.MOUSE_FILTER_IGNORE, "ui: DialogueBox exists in SafeArea with MOUSE_FILTER_IGNORE")

	# Theo dõi signal npc_dialogue theo từng ngữ cảnh.
	var seen_events: Array[String] = []
	GameState.npc_dialogue.connect(func(p: Dictionary): seen_events.append(str(p.get("event_id", ""))))

	# 2a. Chủ quán (pickup) + Khách nhận đúng giờ (delivery) + hoàn thành sự kiện ngày 1.
	orders.rng.seed = 21
	orders.generate_offer()
	GameState.order.boom = false
	GameState.order.change_address = false
	GameState.order.from = 0 # Cơm tấm Bà Hạnh
	GameState.order.to = 4
	orders.interact_at(Vector3.ZERO) # accept -> pickup
	var rest_before := GameState.npc_relation("restaurant")
	orders.interact_at(Config.stop_position(0)) # pickup
	check(GameState.npc_relation("restaurant") > rest_before and str(GameState.last_dialogue.get("context", "")) == "restaurant", "npc: restaurant pickup emits restaurant dialogue & raises relation")
	check(dlg_box.visible and not hud.dialogue_line_label.text.is_empty(), "ui: DialogueBox displays active NPC speech line")

	var cust_before := GameState.npc_relation("customer")
	var money_before_story := GameState.money
	orders.interact_at(Config.stop_position(4)) # on-time delivery
	check(GameState.npc_relation("customer") > cust_before and str(GameState.last_dialogue.get("event_id", "")) in ["customer_on_time", "customer_tip"], "npc: on-time delivery emits customer dialogue & raises relation")
	check(bool(GameState.daily_story.get("completed", false)) and bool(GameState.daily_story.get("claimed", false)) and GameState.money > money_before_story, "story: Day 1 special event completes and grants reward once")

	# 2b. Khách nhận hàng móp (customer_damaged).
	orders.generate_offer()
	GameState.order.boom = false
	GameState.order.change_address = false
	orders.interact_at(Vector3.ZERO)
	orders.interact_at(Config.stop_position(int(GameState.order.from)))
	GameState.order.integrity = 40.0
	GameState.order.item_name = "Cơm gà"
	GameState.order.customer_name = "Đặng Thành Đạt"
	GameState.order.tip = 10000
	var tips_before_dmg := int(GameState.ledger.tips)
	var stars_before_dmg := GameState.stars
	var good_before_dmg := int(GameState.campaign.good)
	var cust_before_dmg := GameState.npc_relation("customer")
	orders.interact_at(Config.stop_position(int(GameState.order.to)))
	check(str(GameState.last_dialogue.get("event_id", "")) == "customer_damaged" and GameState.npc_relation("customer") < cust_before_dmg, "npc: damaged cargo triggers customer_damaged dialogue & lowers relation")

	check(str(GameState.last_dialogue.line).contains("Cơm gà") and not str(GameState.last_dialogue.line).contains("Nước đổ") and not str(GameState.last_dialogue.line).contains("chị"), "npc: food damage uses actual item and neutral pronouns")
	check(int(GameState.ledger.tips) == tips_before_dmg and GameState.stars < stars_before_dmg and int(GameState.campaign.good) == good_before_dmg, "economy: damaged delivery cannot earn tips/good-quality stars or milestone credit")

	# Regression from real iPhone replay: 3% integrity at customer door must
	# refuse the cargo, with one failure entry, no payout and no stuck order.
	orders.generate_offer()
	GameState.order.boom = false
	GameState.order.change_address = false
	GameState.order.item_name = "Cơm gà"
	orders.interact_at(Vector3.ZERO)
	orders.interact_at(Config.stop_position(int(GameState.order.from)))
	check(str(GameState.last_dialogue.line).contains("Cơm gà") and str(GameState.last_dialogue.event_id) in ["restaurant_ready", "restaurant_rush"], "npc: solid food pickup confirms actual packed item, not liquid or imaginary waiting")
	GameState.order.integrity = 3.0
	var fail_door := Config.stop_position(int(GameState.order.to))
	var fail_money := GameState.money
	var fail_completed := GameState.career_deliveries
	var fail_count := GameState.career_failed
	var fail_ledger := int(GameState.ledger.failed)
	var fail_tip := int(GameState.ledger.tips)
	var fail_income := GameState.career_income
	orders.interact_at(fail_door)
	check(GameState.order.is_empty() and str(GameState.last_dialogue.event_id) == "customer_damage_refused" and str(GameState.last_dialogue.line).contains("Cơm gà"), "npc: 3% damaged order refused, actual item named")
	check(GameState.money == fail_money - int(Config.ORDER.damage_refusal_penalty) and GameState.career_deliveries == fail_completed and GameState.career_failed == fail_count+1 and int(GameState.ledger.failed)==fail_ledger+1, "economy: refusal charges one bounded penalty and records one failure only")
	check(int(GameState.ledger.tips) == fail_tip and GameState.career_income == fail_income and not bool(GameState.delivery_history.back().success), "economy: refusal cannot produce payout/tip/career income")
	orders.interact_at(fail_door)
	check(GameState.money == fail_money-int(Config.ORDER.damage_refusal_penalty) and GameState.career_failed == fail_count+1, "economy: repeated tap cannot double charge refused order")
	check(GameState.load_game() and GameState.order.is_empty() and GameState.career_failed == fail_count+1, "save: failed damaged order persists without becoming active again")

	# 2c. Khách bom hàng (customer_no_answer / customer_refuse).
	orders.generate_offer()
	GameState.order.boom = true
	GameState.order.change_address = false
	orders.interact_at(Vector3.ZERO)
	orders.interact_at(Config.stop_position(int(GameState.order.from)))
	orders.interact_at(Config.stop_position(int(GameState.order.to)))
	check(str(GameState.last_dialogue.get("event_id", "")) in ["customer_no_answer", "customer_refuse"], "npc: boom order triggers customer_no_answer or customer_refuse")

	# 2d. Khách nhận trễ giờ hẹn (customer_late).
	orders.generate_offer()
	GameState.order.boom = false
	GameState.order.change_address = false
	orders.interact_at(Vector3.ZERO)
	GameState.order.deadline = GameState.minute + 1.0
	GameState.advance_clock(2.0)
	check(str(GameState.last_dialogue.get("event_id", "")) == "customer_late", "npc: overdue order triggers customer_late dialogue")

	# 2e. Người đi đường va quẹt (road_minor_collision).
	GameState.handle_collision(14.0, true, false)
	check(str(GameState.last_dialogue.get("event_id", "")) == "road_minor_collision" and str(GameState.last_dialogue.get("context", "")) == "road_user", "npc: light AI scrape triggers road_minor_collision dialogue")

	# 2f. CSGT nhắc nhở & lập biên bản (police_warning & police_red_light).
	var pol_before := GameState.npc_relation("police")
	GameState.traffic_violation(false, "red_light")
	check(str(GameState.last_dialogue.get("event_id", "")) == "police_warning" and GameState.npc_relation("police") < pol_before, "npc: unseen red light triggers police_warning & lowers police relation")
	GameState.traffic_record_count = 0
	GameState.traffic_violation(true, "red_light")
	check(str(GameState.last_dialogue.get("event_id", "")) == "police_red_light", "npc: witnessed red light triggers police_red_light dialogue")

	# 3. Chốt sổ -> Phòng trọ -> Ngủ sang ngày 2: mở khóa đổi nghề & chuyển sự kiện ngày 2.
	GameState.ledger.failed = 0
	GameState.ledger.completed = 2
	GameState.minute = 1019.0
	GameState.advance_clock(1.0)
	check(GameState.phase == "summary" and GameState.shift_streak == 1, "story: clean shift increments shift_streak to 1")
	check(hud.menu_box.find_child("StorySummaryLabel", true, false) != null, "ui: DaySummary shows StorySummaryLabel")

	GameState.advance_clock(60.0)
	check(GameState.phase == "room" and GameState.can_switch_job(), "jobs: Room phase unlocks career switching")
	check(hud.menu_box.find_child("NpcRelationsLabel", true, false) != null, "ui: RoomDashboard shows NpcRelationsLabel")
	check(GameState.set_job("cargo_truck") and GameState.job == "cargo_truck", "jobs: switched to cargo_truck in Room")

	GameState.sleep_next_day()
	check(GameState.day == 2 and GameState.phase == "morning" and str(GameState.daily_story.get("id", "")) == "day2_lunch_rush", "story: sleep_next_day advances to Day 2 special event")
	check(GameState.can_switch_job() and GameState.set_job("food_shipper"), "jobs: new day morning unlocks career switching")

	# 4. Save / Load round-trip & backward-compatible v1 migration.
	GameState.adjust_npc_relation("mechanic", 12)
	check(GameState.save_game(), "save: save_game persists Phase 4B state")
	var saved_mech := GameState.npc_relation("mechanic")
	var saved_streak := GameState.shift_streak
	GameState.npc_relations["mechanic"] = 10
	GameState.shift_streak = 0
	check(GameState.load_game() and GameState.npc_relation("mechanic") == saved_mech and GameState.shift_streak == saved_streak and str(GameState.daily_story.get("id", "")) == "day2_lunch_rush", "save: load_game restores npc_relations, shift_streak & daily_story")

	# Legacy v1 save without Phase 4B keys.
	var snap := GameState.snapshot()
	snap.erase("npc_relations")
	snap.erase("shift_streak")
	snap.erase("shift_violations")
	snap.erase("daily_story")
	var f := FileAccess.open(GameState.SAVE_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(snap))
	f.close()
	check(GameState.load_game() and GameState.npc_relation("restaurant") == 50 and GameState.shift_streak == 0 and str(GameState.daily_story.get("id", "")) == "day2_lunch_rush", "save: legacy v1 save migrates missing Phase 4B fields safely")

	# 5. Giữ nguyên contract lái & TouchControls không bị che.
	check(is_equal_approx(float(Config.VEHICLE.max_speed), 17.0) and touch != null and seen_events.size() >= 6, "contract: max_speed=17.0 preserved & >=6 contextual NPC dialogues fired (%d)" % seen_events.size())
