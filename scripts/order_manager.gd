extends Node
## Một đơn tại một thời điểm. State lưu mọi dữ liệu cần để resume giữa ca.
signal target_changed(index: int)
signal message_received(message: String)
var rng := RandomNumberGenerator.new()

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
			_message("Tin thời tiết: mưa chiều, hẻm ngập. Xe chạy chậm hơn.")
		GameState.save_game()
	if current >= Config.WORK_END: return # GameState xử lý phạt 17:00.
	var order := GameState.order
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
			for i in range(4, Config.STOPS.size()):
				if i != old: choices.append(i)
			order.to = choices[rng.randi_range(0, choices.size() - 1)]
			order.km = Config.route_km(int(order.from), int(order.to))
			# Giữ nguyên tiền đề nghị, gia hạn deadline có giới hạn bởi ca.
			order.deadline = minf(Config.WORK_END, float(order.deadline) + Config.ORDER.deadline_minutes * Config.ORDER.address_extension_factor)
			_message("Khách nhắn: đổi địa chỉ phút chót! Hãy đến %s." % Config.STOPS[int(order.to)].name)
			GameState.save_game()
			GameState.changed.emit()

func generate_offer() -> void:
	if GameState.phase != "work" or not GameState.order.is_empty(): return
	var from := rng.randi_range(0, 3)
	var to := rng.randi_range(4, Config.STOPS.size() - 1)
	var km := Config.route_km(from, to)
	var job := GameState.job
	var gig_fee := int(Config.JOBS[job].salary) if str(Config.JOBS[job].pay_period) == "gig" else 0
	var boom_chance := float(Config.job_value(job, "boom_chance", Config.ORDER.boom_chance))
	GameState.order = {
		"stage": "offer", "from": from, "to": to, "km": km,
		"pay": int((Config.ORDER.base_pay + km * float(Config.ORDER.pay_per_km)) * float(Config.job_value(job, "pay_mult", 1.0))) + gig_fee,
		"tip": roundi(rng.randi_range(0, int(Config.ORDER.tip_max)) * float(Config.job_value(job, "tip_mult", 1.0))),
		"deadline": minf(Config.WORK_END, GameState.minute + float(Config.ORDER.deadline_minutes) * float(Config.job_value(job, "deadline_mult", 1.0))),
		"hot": 100.0, "integrity": 100.0,
		"boom": rng.randf() < boom_chance,
		"change_address": rng.randf() < Config.ORDER.address_change_chance,
		"address_changed": false, "event_at": 0.0, "spill_reported": false,
	}
	GameState.save_game()
	GameState.changed.emit()
	_message("Có %s mới! Nhấn NHẬN ĐƠN để bắt đầu." % str(Config.job_value(job, "noun", "đơn đồ ăn")))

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
		_message("Đến %s nhận món." % Config.STOPS[int(order.from)].name)
		return
	var index := target_index()
	var flat := Vector3(position.x, 0, position.z)
	if index < 0 or flat.distance_to(Config.stop_position(index)) > Config.ORDER.interaction_radius:
		_message("Hãy đến gần điểm đánh dấu.")
		return
	if order.stage == "pickup":
		order.stage = "delivery"
		order.hot = 100.0
		order.integrity = 100.0
		order.event_at = GameState.minute + Config.ORDER.address_change_delay
		GameState.save_game()
		GameState.changed.emit()
		_message("Đã nhận món. Giao đến %s." % Config.STOPS[int(order.to)].name)
	elif order.stage == "delivery":
		if bool(order.get("boom", false)):
			GameState.fail_order("Khách không nghe máy / boom đơn.")
			return
		var quality := clampf((float(order.hot) + float(order.integrity)) / 200.0, 0.0, 1.0)
		var pay := roundi(float(order.pay) * (Config.ORDER.minimum_pay_factor + (1.0 - Config.ORDER.minimum_pay_factor) * quality))
		var tip := roundi(float(order.tip) * quality) if quality >= Config.ORDER.quality_tip_threshold else 0
		GameState.complete_order(pay, tip, quality)
		_message("Đã giao! +%s (tip %s)." % [Config.money_text(pay + tip), Config.money_text(tip)])

func cargo_shock(strength: float) -> void:
	var order := GameState.order
	if GameState.phase != "work" or order.is_empty() or order.stage != "delivery": return
	var damping := 1.0 - int(GameState.upgrades.suspension) * float(Config.UPGRADES.suspension.effect_per_level)
	var damage := float(Config.ORDER.rough_damage) * clampf(strength, 0.1, 2.0) * float(Config.VEHICLE.cargo_slosh) * damping * float(Config.job_value(GameState.job, "damage_mult", 1.0))
	order.integrity = maxf(0.0, float(order.integrity) - damage)
	if not bool(order.spill_reported) and rng.randf() < Config.ORDER.spill_chance:
		order.spill_reported = true
		order.integrity = maxf(0.0, float(order.integrity) - damage * Config.ORDER.spill_extra_damage_factor)
		_message("Tin nhắn: chạy xóc làm đổ nước, hàng bị giảm chất lượng.")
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
