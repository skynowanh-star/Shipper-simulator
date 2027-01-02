extends Node
## Một đơn tại một thời điểm. State lưu mọi dữ liệu cần để resume giữa ca.
signal target_changed(index: int)
signal message_received(message: String)
var rng := RandomNumberGenerator.new()
const CUSTOMER_FAMILY := ["Nguyễn","Trần","Lê","Phạm","Võ","Huỳnh","Đặng","Bùi","Phan","Trương","Hồ","Đỗ","Ngô","Dương","Lý"]
const CUSTOMER_GIVEN := ["Minh An","Thanh Mai","Gia Hân","Quang Huy","Ngọc Anh","Thảo Vy","Tuấn Kiệt","Hoàng Nam","Khánh Linh","Bảo Ngọc","Nhật Minh","Mỹ Duyên","Anh Khoa","Hải Yến","Thiên Phúc","Diệu Linh","Hà My","Phương Thảo","Đức Long","Thành Đạt","Gia Bảo","Thu Trang","Ngọc Hà","Hữu Tài"]

func _new_customer_name() -> String:
	return "%s %s" % [CUSTOMER_FAMILY[rng.randi_range(0,CUSTOMER_FAMILY.size()-1)],CUSTOMER_GIVEN[rng.randi_range(0,CUSTOMER_GIVEN.size()-1)]]

func _cargo_word() -> String:
	return "món" if GameState.job=="food_shipper" else "hàng"

## Saved orders may predate item names. Default conservatively rather than
## assuming liquid based on a shop ID or a new randomly selected product.
func _item_label(order: Dictionary) -> String:
	var item := str(order.get("item_name", "")).strip_edges()
	return item if not item.is_empty() else ("Đơn món ăn" if GameState.job == "food_shipper" else "Kiện hàng")

func _is_liquid(order: Dictionary) -> bool:
	if GameState.job != "food_shipper":
		return false
	var item := _item_label(order).to_lower()
	for term in ["bún bò", "bún riêu", "phở", "cháo", "súp", "canh", "cà phê", "bạc xỉu", "cold brew", "trà ", "nước ", "sinh tố"]:
		if item.contains(term):
			return true
	return false

func _damaged_line(order: Dictionary, refused: bool) -> String:
	var item := _item_label(order)
	if refused:
		return "%s hư hỏng nặng, tôi không thể nhận. Nhờ báo hỗ trợ hủy giao, hoàn tiền nếu đã thanh toán." % item
	if float(order.integrity) < Config.ORDER.damaged_integrity:
		if _is_liquid(order) and bool(order.get("spill_reported", false)):
			return "%s bị đổ một phần. Tôi vẫn nhận nhưng nhờ ghi nhận tình trạng đơn." % item
		return "Bao gói %s bị hư hỏng. Tôi vẫn nhận nhưng nhờ ghi nhận tình trạng đơn." % item
	return "%s không còn đủ chất lượng như lúc nhận. Tôi vẫn nhận nhưng sẽ phản hồi trên app." % item

func _random_stop(kind: String) -> int:
	var choices:=Config.delivery_stop_ids(kind)
	if kind=="pickup" and Config.active_road_graph!=null and GameState.job=="food_shipper":
		choices=choices.filter(func(id:int)->bool:return str(Config.active_road_graph.stops[id].get("shop_category","food"))!="warehouse")
	return choices[rng.randi_range(0,choices.size()-1)] if not choices.is_empty() else -1

func _order_item(from_id:int)->String:
	if Config.active_road_graph!=null and from_id>=0 and from_id<Config.active_road_graph.stops.size():
		var products:Array=Config.active_road_graph.stops[from_id].get("products",[])
		if GameState.job=="food_shipper" and not products.is_empty():return str(products[rng.randi_range(0,products.size()-1)])
	if GameState.job=="food_shipper":return "Đơn món ăn"
	return ["Kiện hàng COD","Gói bưu phẩm","Thùng hàng gia dụng"][rng.randi_range(0,2)]


func _ready() -> void:
	rng.randomize()
	GameState.time_advanced.connect(_on_time)
	GameState.phase_changed.connect(_on_phase)
	GameState.changed.connect(refresh_target)
	refresh_target()

func _on_phase(_phase: String) -> void:
	refresh_target()

func _on_time(previous: float, current: float) -> void:
	if not GameState.rain_checked and current >= float(Config.ORDER.rain_start):
		GameState.rain_checked = true
		if rng.randf() < Config.ORDER.rain_chance:
			GameState.rain = true
			var rain_line := RpgData.dialogue_line("environment_rain")
			GameState.emit_npc_dialogue("environment_rain", "Tin đường phố • Mưa chiều")
			_message("Tin thời tiết: mưa chiều. %s" % (rain_line if not rain_line.is_empty() else "Hẻm ngập, xe chạy chậm hơn."))
		GameState.save_game()
	if current >= Config.WORK_END: return # GameState xử lý phạt 17:00.
	var order := GameState.order
	if not order.is_empty(): _migrate_expanded_order(order)
	if order.is_empty():
		if current >= GameState.next_offer:
			generate_offer()
		return
	if current >= float(order.get("deadline", current)):
		if order.stage == "offer":
			GameState.order.clear()
			GameState.next_offer = current + Config.ORDER.offer_every_minutes
			GameState.changed.emit()
		else:
			var cust_name := Config.order_destination_label(order)
			GameState.emit_npc_dialogue("customer_late", "Khách nhận • %s" % cust_name, -4)
			GameState.fail_order("Giao trễ giờ hẹn.")
		return
	if order.stage == "delivery":
		var bag := int(GameState.upgrades.thermal_bag)
		var cold_chain := bool(Config.job_value(GameState.job, "cold_chain", true))
		var loss := float(Config.ORDER.hot_loss_per_minute) * (1.0 - bag * float(Config.UPGRADES.thermal_bag.effect_per_level)) * (1.0 if cold_chain else 0.0)
		order.hot = maxf(0.0, float(order.hot) - loss * (current - previous))
		if bool(order.get("change_address", false)) and not bool(order.get("address_changed", false)) and current >= float(order.get("event_at", current)):
			order.address_changed = true
			var old := int(order.to)
			var choices: Array[int] = []
			for i in Config.delivery_stop_ids("dropoff"):
				if i != old: choices.append(i)
			order.to = choices[rng.randi_range(0, choices.size() - 1)]
			order.km = Config.route_km(int(order.from), int(order.to))
			# Giữ nguyên tiền đề nghị, gia hạn deadline có giới hạn bởi ca.
			var extension := float(Config.ORDER.deadline_minutes)*float(Config.ORDER.address_extension_factor)
			if Config.active_road_graph != null:
				extension=maxf(extension,Config.route_km(old,int(order.to))*1000.0/7.0*0.9)
			order.deadline=minf(Config.WORK_END,float(order.deadline)+extension)
			var reroute_line := RpgData.dialogue_line("customer_address_change")
			GameState.emit_npc_dialogue("customer_address_change", "Khách nhận • %s" % Config.order_destination_label(order))
			_message("Khách đổi địa chỉ -> %s. %s" % [Config.order_destination_label(order), reroute_line])
			GameState.save_game()
			GameState.changed.emit()

## A larger 1:1 road network needs travel-time-based deadlines, not the old grid's
## uniform 95 minutes. Estimate the route via pickup plus delivery at a forgiving
## 7m/s average, add stop/wait buffer. Legacy city progression remains unchanged.
func _expanded_deadline_minutes(from: int,to: int,job: String) -> float:
	var base := float(Config.ORDER.deadline_minutes)*float(Config.job_value(job,"deadline_mult",1.0))
	if Config.active_road_graph == null: return base
	var pose: Array = GameState.bike_pose
	var path := Config.road_route_points(Vector3(float(pose[0]),0,float(pose[1])),Config.stop_position(from))
	var meters := Config.route_km(from,to)*1000.0
	for i in range(1,path.size()): meters+=path[i-1].distance_to(path[i])
	var expected := meters/7.0*0.9+35.0
	return maxf(base,expected*maxf(0.85,float(Config.job_value(job,"deadline_mult",1.0))))

## Active orders saved by the smaller QA map still point to stable stop IDs.
## Preserve payout, stage and cargo condition; adapt their distance/deadline once
## when map geometry changes. World origin is unchanged, so bike pose needs no
## coordinate transform; main's existing collision-safe restore remains authoritative.
func _migrate_expanded_order(order: Dictionary) -> void:
	if Config.active_road_graph == null or Config.active_road_graph.bounds.size.x<1000.0 or int(order.get("map_revision",0))>=3: return
	var from := int(order.from)
	var to := int(order.to)
	var duration := _expanded_deadline_minutes(from,to,GameState.job)
	if str(order.stage)=="delivery":
		var pose: Array=GameState.bike_pose
		var route := Config.road_route_points(Vector3(float(pose[0]),0,float(pose[1])),Config.stop_position(to))
		var meters := 0.0
		for i in range(1,route.size()): meters+=route[i-1].distance_to(route[i])
		duration=maxf(40.0,meters/7.0*0.9+35.0)
	order["km"]=Config.route_km(from,to)
	order["deadline"]=minf(Config.WORK_END,maxf(float(order.deadline),GameState.minute+duration))
	order["map_revision"]=3
	if str(order.get("customer_name","")).strip_edges().is_empty(): order["customer_name"]=_new_customer_name()
	GameState.save_game()

func generate_offer() -> void:
	if GameState.phase != "work" or not GameState.order.is_empty(): return
	var from := _random_stop("pickup")
	var to := _random_stop("dropoff")
	if not Config.valid_delivery_pair(from,to): return
	var km := Config.route_km(from, to)
	var job := GameState.job
	# Don't offer impossible cross-city runs near closing. Try several legal stop
	# pairs; wait until next offer tick if no feasible pair remains.
	var duration := _expanded_deadline_minutes(from,to,job)
	if Config.active_road_graph != null:
		for attempt in 15:
			if duration <= Config.WORK_END-GameState.minute: break
			from=_random_stop("pickup")
			to=_random_stop("dropoff")
			duration=_expanded_deadline_minutes(from,to,job)
		if duration>Config.WORK_END-GameState.minute:
			GameState.next_offer=GameState.minute+Config.ORDER.offer_every_minutes
			return
		km=Config.route_km(from,to)
	var gig_fee := int(Config.JOBS[job].salary) if str(Config.JOBS[job].pay_period) == "gig" else 0
	var boom_chance := float(Config.job_value(job, "boom_chance", Config.ORDER.boom_chance))
	var econ_mult := RpgData.order_economy_multiplier(job, GameState.minute, GameState.rain)
	var base_payout := (Config.ORDER.base_pay + km * float(Config.ORDER.pay_per_km)) * float(Config.job_value(job, "pay_mult", 1.0)) * econ_mult
	GameState.order = {
		"stage": "offer", "from": from, "to": to, "km": km,
		"pay": roundi(base_payout) + gig_fee,
		"tip": roundi(rng.randi_range(0, int(Config.ORDER.tip_max)) * float(Config.job_value(job, "tip_mult", 1.0))),
		"deadline": minf(Config.WORK_END,GameState.minute+duration),
		"hot": 100.0, "integrity": 100.0,
		"boom": rng.randf() < boom_chance,
		"change_address": rng.randf() < Config.ORDER.address_change_chance,
		"address_changed": false, "event_at": 0.0, "spill_reported": false,
		"map_revision": 3 if Config.active_road_graph != null and Config.active_road_graph.bounds.size.x>=1000.0 else 0,
		"customer_name": _new_customer_name(), "item_name": _order_item(from),
	}
	GameState.save_game()
	GameState.changed.emit()
	if job == "cargo_truck":
		GameState.emit_npc_dialogue("cargo_phone_offer", "Khách gọi kèo • Ba gác")
	var surge_txt := " (x%.2f cao điểm/mưa)" % econ_mult if econ_mult > 1.01 else ""
	_message("Có %s mới%s! Nhấn NHẬN ĐƠN để bắt đầu." % [str(Config.job_value(job, "noun", "đơn đồ ăn")), surge_txt])

## Phone can decline only an unaccepted offer; accepted jobs still use the original failure flow.
func decline_offer() -> bool:
	if GameState.phase != "work" or str(GameState.order.get("stage", "")) != "offer":
		return false
	GameState.order.clear()
	GameState.next_offer = GameState.minute + float(Config.ORDER.offer_every_minutes)
	GameState.save_game()
	GameState.changed.emit()
	_message("Đã bỏ qua đơn; đợi đơn mới.")
	return true

func interact_at(position: Vector3) -> void:
	if GameState.phase != "work": return
	var order := GameState.order
	if order.is_empty():
		_message("Đang tìm đơn mới...")
		return
	if order.stage == "offer":
		if GameState.stamina < Config.WORK_STAMINA_MIN:
			_message("Quá mệt để nhận thêm đơn hôm nay.")
			return
		order.stage = "pickup"
		GameState.save_game()
		GameState.changed.emit()
		_message("Đến %s nhận %s." % [Config.stop_name(int(order.from)),_cargo_word()])
		return
	var index := target_index()
	var flat := Vector3(position.x, 0, position.z)
	if index < 0 or not Config.is_at_delivery_stop(index,flat):
		_message("Hãy tấp xe vào ô dừng ngay cửa nhận/giao hàng.")
		return
	if order.stage == "pickup":
		order.stage = "delivery"
		order.hot = 100.0
		order.integrity = 100.0
		order.event_at = GameState.minute + Config.ORDER.address_change_delay
		GameState.adjust_npc_relation("restaurant", 2)
		var from_idx := int(order.from)
		var pickup_ev := "restaurant_liquid" if _is_liquid(order) else ("restaurant_rush" if RpgData.is_peak_hour(GameState.minute) else "restaurant_ready")
		var pickup_line := "Đơn %s đã đóng gói và đối chiếu người nhận. %s" % [_item_label(order), "Giữ túi đứng để tránh đổ nhé." if _is_liquid(order) else "Kiểm tra đủ hàng rồi đi cẩn thận nhé."]
		var pickup_payload := GameState.emit_npc_dialogue(pickup_ev, "Điểm nhận • %s" % Config.stop_name(from_idx), 2, "", pickup_line)
		GameState.save_game()
		GameState.changed.emit()
		_message("Đã nhận %s → %s. %s" % [_item_label(order), Config.order_destination_label(order), str(pickup_payload.get("line", pickup_line))])

	elif order.stage == "delivery":
		var cust_speaker := "Khách nhận • %s" % Config.order_destination_label(order)
		if bool(order.get("boom", false)):
			var boom_ev := "customer_no_answer" if rng.randi_range(0, 1) == 0 else "customer_refuse"
			GameState.emit_npc_dialogue(boom_ev, cust_speaker, -4)
			GameState.fail_order("Khách không nghe máy / boom đơn.")
			return
		# The order is failed atomically once: never award revenue, tip, career
		# completion, or a second penalty if another tap reaches this door.
		var integrity := clampf(float(order.integrity), 0.0, 100.0)
		if integrity <= Config.ORDER.refusal_integrity:
			var refusal_line := _damaged_line(order, true)
			GameState.emit_npc_dialogue("customer_damage_refused", cust_speaker, -4, "", refusal_line)
			GameState.fail_order("Khách từ chối vì hàng hư hỏng nặng; đơn đã hủy.", true, int(Config.ORDER.damage_refusal_penalty))
			_message("Hủy đơn: không có phí giao/tip, phí xử lý game -%s. %s" % [Config.money_text(int(Config.ORDER.damage_refusal_penalty)), refusal_line])
			return
		var cold_chain := bool(Config.job_value(GameState.job, "cold_chain", true))
		var quality := clampf((float(order.hot) + integrity) / 200.0 if cold_chain else integrity / 100.0, 0.0, 1.0)
		var damaged := integrity < Config.ORDER.damaged_integrity or quality < Config.ORDER.quality_tip_threshold
		if damaged:
			quality = minf(quality, integrity / 100.0)
		var pay := roundi(float(order.pay) * (Config.ORDER.minimum_pay_factor + (1.0 - Config.ORDER.minimum_pay_factor) * quality))
		var tip := roundi(float(order.tip) * quality) if not damaged else 0
		if tip > 0 and GameState.npc_relation("customer") >= 70:
			tip = roundi(float(tip) * 1.1)
		var cust_ev := "customer_damaged" if damaged else ("customer_tip" if tip > 0 else "customer_on_time")
		var line := _damaged_line(order, false) if damaged else ("Đã nhận đủ %s, cảm ơn bạn. %s" % [_item_label(order), "Tôi gửi thêm tiền tip trên app nhé." if tip > 0 else "Đi đường cẩn thận nhé."])
		GameState.complete_order(pay, tip, quality)
		var cust_payload := GameState.emit_npc_dialogue(cust_ev, cust_speaker, -2 if damaged else 3, "", line)
		_message("%s +%s (tip %s). %s" % ["Đã giao, giảm phí do chất lượng." if damaged else "Đã giao!", Config.money_text(pay + tip), Config.money_text(tip), str(cust_payload.get("line", line))])

func cargo_shock(strength: float) -> void:
	var order := GameState.order
	if GameState.phase != "work" or order.is_empty() or order.stage != "delivery": return
	var damping := 1.0 - int(GameState.upgrades.suspension) * float(Config.UPGRADES.suspension.effect_per_level)
	var box_mult := maxf(0.4, GameState.part_multiplier("cargo_box"))
	var box_factor := clampf(1.0 / box_mult, 1.0, 1.8)
	var damage := float(Config.ORDER.rough_damage) * clampf(strength, 0.1, 2.0) * float(Config.VEHICLE.cargo_slosh) * damping * box_factor * float(Config.job_value(GameState.job, "damage_mult", 1.0))
	order.integrity = maxf(0.0, float(order.integrity) - damage)
	if _is_liquid(order) and not bool(order.get("spill_reported", false)) and rng.randf() < Config.ORDER.spill_chance:
		order.spill_reported = true
		order.integrity = maxf(0.0, float(order.integrity) - damage * Config.ORDER.spill_extra_damage_factor)
		var brake_payload := GameState.emit_npc_dialogue("road_hard_brake", "Cảnh báo hàng hóa", 0, "", "Xe vừa xóc mạnh, %s có thể bị đổ." % _item_label(order))
		var brake_line := str(brake_payload.get("line", ""))
		_message(brake_line if not brake_line.is_empty() else "Tin nhắn: chạy xóc làm đổ nước, hàng bị giảm chất lượng.")
	GameState.save_game()
	GameState.changed.emit()

func target_index() -> int:
	var order := GameState.order
	if GameState.phase != "work" or order.is_empty(): return -1
	match str(order.stage):
		"pickup": return int(order.from)
		"delivery": return int(order.to)
	return -1

func refresh_target() -> void:
	target_changed.emit(target_index())

func _message(message: String) -> void:
	message_received.emit(message)
