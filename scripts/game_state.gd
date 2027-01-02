extends Node
## Một nguồn dữ liệu duy nhất; không lưu Node/Vector3 vào JSON.
signal changed
signal phase_changed(phase: String)
signal time_advanced(previous: float, current: float)
signal day_started
signal notice(message: String)
signal save_failed(message: String)
signal npc_dialogue(payload: Dictionary)
signal vehicle_changed(id: String)

const SAVE_PATH := "user://city_v2_qa_save.json"
const SAVE_VERSION := 1
const PHASES := ["morning", "work", "summary", "room"]
# Giá cân bằng game (VND ảo), không phải giá thị trường. Xe đầu tiên luôn miễn phí.
const VEHICLE_CATALOG := {
	"starter": {"label": "Xe máy khởi nghiệp", "cost": 0, "deliveries": 0, "speed":1.0, "accel":1.0, "grip":1.0, "fuel":1.0, "brake":1.0, "detail":"Xe tiêu chuẩn"},
	"underbone": {"label": "Xe số giao hàng", "cost": 600000, "deliveries": 5, "speed":1.02, "accel":.98, "grip":1.08, "fuel":.82, "brake":1.0, "detail":"Tiết kiệm xăng, dễ luồn hẻm"},
	"scooter": {"label": "Xe tay ga giao hàng", "cost": 1800000, "deliveries": 15, "speed":1.08, "accel":1.12, "grip":.96, "fuel":.96, "brake":1.08, "detail":"Tăng tốc và phanh tốt hơn"},
}
const Campaign := preload("res://scripts/campaign.gd")
const ECONOMY_HISTORY_LIMIT := 48
const MAX_BANK_BALANCE := 1000000000

var profile: Dictionary = {}
var money := Config.INITIAL_MONEY
var rent_debt := 0
var bank_balance := 0
var selected_vehicle := "starter"
var owned_vehicles: Array[String] = ["starter"]
var career_deliveries := 0
var career_failed := 0
var career_income := 0
var delivery_history: Array[Dictionary] = []
var day := 1
var stars := Config.INITIAL_STARS
var stamina := 100.0
var morale := 100.0
var upgrades := {"thermal_bag": 0, "suspension": 0, "fuel_tank": 0, "grip_tires": 0}
var job := "food_shipper"
var minute := float(Config.WAKE_MINUTE)
var phase := "morning"
var fuel := float(Config.VEHICLE.fuel_capacity)
var rain := false
var rain_checked := false
var order: Dictionary = {}
var next_offer := float(Config.WORK_START)
var ledger := {"salary": 0, "delivery": 0, "tips": 0, "penalty": 0, "road_penalty": 0, "dog_bites": 0, "completed": 0, "failed": 0}
var bike_pose := [0.0, 0.0, 0.0] # x, z, yaw
var traffic_warnings := 0 # cảnh báo CSGT (0..warn_limit-1); đạt warn_limit -> phạt tiền
var traffic_record_count := 0 # số biên bản vi phạm đã xác nhận (để mở review tái phạm, không tự tạm giữ)
var license_points := 12 # điểm GPLX (0..12), tách riêng khỏi sao uy tín
var bike_condition := 100.0 # độ bền xe tổng hợp 0..100 (trung bình 4 bộ phận), sửa ở tiệm
var part_conditions := {"tires": 100.0, "brake_pads": 100.0, "engine": 100.0, "cargo_box": 100.0}
var part_warned := {"tires": false, "brake_pads": false, "engine": false, "cargo_box": false}
var part_failed := {"tires": false, "brake_pads": false, "engine": false, "cargo_box": false}
var npc_relations := {"restaurant": 50, "customer": 50, "police": 50, "mechanic": 50}
var shift_streak := 0
var shift_violations := 0
var daily_story: Dictionary = {}
var campaign := {"good":0,"doors":[],"clean":0,"savings":0}
var last_dialogue: Dictionary = {}
var running := false
var _autosave := 0.0
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.randomize()
	license_points = RpgData.license_points_max()
	daily_story = _make_daily_story(day)
	load_game()

func has_character() -> bool:
	return not profile.is_empty()

func create_character(player_name: String, shirt: String, plate: String, origin: String, initial_job: String = "") -> bool:
	if has_character() or player_name.strip_edges().is_empty() or plate.strip_edges().is_empty():
		return false
	if not Config.SHIRT_COLORS.has(shirt) or origin not in Config.ORIGINS:
		return false
	if not initial_job.is_empty():
		if not Config.JOBS.has(initial_job) or not bool(Config.JOBS[initial_job].enabled):
			return false
		if stars < float(Config.job_value(initial_job, "min_stars", 0.0)):
			return false
		job = initial_job
	profile = {"name": player_name.strip_edges().left(24), "shirt": shirt, "plate": plate.strip_edges().left(16), "origin": origin}
	bike_pose = Config.default_bike_pose()
	daily_story = _make_daily_story(day)
	save_game()
	return true

func resume_game() -> void:
	if has_character():
		running = true
		phase_changed.emit(phase)
		changed.emit()

## Optional skip of preparation only. Never advances a live order or a completed shift.
func start_shift_now() -> bool:
	if not running or phase != "morning" or not order.is_empty():
		return false
	advance_clock(maxf(0.0, float(Config.WORK_START) - minute))
	return phase == "work"

func _process(delta: float) -> void:
	if not running or phase == "room":
		return
	# City morning waits on the player fetching their parked bike, not on a
	# timer. The shift starts explicitly when mounting; legacy grid unchanged.
	if phase=="morning" and Config.active_road_graph!=null:return
	# OSM uses true city scale: a full shift takes ~11 minutes of real play,
	# leaving time for round trips across districts. The legacy grid keeps its old pacing.
	var clock_rate := 0.9 if Config.active_road_graph != null else Config.GAME_MINUTES_PER_REAL_SECOND
	advance_clock(delta * clock_rate)
	_autosave += delta
	if _autosave >= Config.AUTOSAVE_SECONDS:
		_autosave = 0.0
		save_game()

func advance_clock(game_minutes: float) -> void:
	if not running or game_minutes <= 0.0 or phase == "room":
		return
	# Tách ranh giới ca để 17:00 luôn được xử lý đúng một lần.
	var remaining := game_minutes
	while remaining > 0.001 and phase != "room":
		var boundary := float(Config.WORK_START if phase == "morning" else Config.WORK_END if phase == "work" else Config.HOME_MINUTE)
		var previous := minute
		var step := minf(remaining, maxf(0.0, boundary - minute))
		minute += step
		remaining -= step
		if phase == "work":
			stamina = maxf(0.0, stamina - step * Config.STAMINA_PER_GAME_MINUTE)
			time_advanced.emit(previous, minute)
		if minute >= boundary:
			if phase == "morning":
				_set_phase("work")
			elif phase == "work":
				close_shift()
			elif phase == "summary":
				_set_phase("room")
		else:
			break

func _set_phase(value: String) -> void:
	phase = value
	if value == "work" and traffic_warnings > 0:
		notice.emit("Hồ sơ CSGT: cảnh báo %d/%d — chốt kiểm tra nhìn xa hơn, đừng vượt đèn đỏ." % [traffic_warnings, int(Config.POLICE.warn_limit)])
	save_game()
	phase_changed.emit(phase)
	changed.emit()

func close_shift() -> void:
	if phase != "work":
		return
	var before := int(campaign_status().completed)
	minute = float(Config.WORK_END)
	if not order.is_empty() and str(order.get("stage")) in ["pickup", "delivery"]:
		fail_order("Đến 17:00 còn đơn chưa giao.", false)
	order.clear() # Đơn đề nghị chưa nhận không bị phạt.
	var salary := Config.salary_due(job, day)
	money += salary
	ledger.salary += salary
	career_income += salary
	if int(ledger.completed) >= 1 and int(ledger.failed) == 0:
		shift_streak += 1
	else:
		shift_streak = 0
	if shift_violations == 0 and int(ledger.completed) >= 1:
		adjust_npc_relation("police", 3)
		if int(ledger.failed) == 0: campaign.clean += 1
	_campaign_notice(before)
	check_daily_story(true)
	if job == "cod_courier":
		emit_npc_dialogue("cod_reconcile", "Kho COD • Đối soát cuối ca")
	_set_phase("summary")

func fail_order(message: String, persist: bool = true, penalty_override: int = -1) -> void:
	if order.is_empty() or str(order.get("stage")) not in ["pickup", "delivery"]:
		return
	var stage_before := str(order.get("stage", ""))
	var penalty := penalty_override if penalty_override >= 0 else roundi(float(Config.ORDER.late_penalty) * float(Config.job_value(job, "late_penalty_mult", 1.0)))
	money -= penalty
	stars = maxf(0.0, stars - float(Config.ORDER.late_stars) * float(Config.job_value(job, "late_stars_mult", 1.0)))
	morale = maxf(0.0, morale - Config.MORALE_PER_FAILED_ORDER)
	ledger.penalty += penalty
	ledger.failed += 1
	career_failed += 1
	_record_delivery(false, -penalty, 0, message)
	if stage_before == "pickup":
		adjust_npc_relation("restaurant", -2)
	else:
		adjust_npc_relation("customer", -4)
	order.clear()
	next_offer = minute + float(Config.ORDER.offer_every_minutes) * float(Config.job_value(job, "offer_mult", 1.0))
	if persist:
		save_game()
	changed.emit()
	notice.emit("%s -%s, giảm uy tín." % [message, Config.money_text(penalty)])

func complete_order(pay: int, tip: int, quality: float) -> void:
	if phase != "work" or str(order.get("stage")) != "delivery":
		return
	var before := int(campaign_status().completed)
	money += pay + tip
	ledger.delivery += pay
	ledger.tips += tip
	ledger.completed += 1
	career_deliveries += 1
	career_income += pay + tip
	_record_delivery(true, pay, tip, "")
	var good := quality >= Config.ORDER.quality_tip_threshold and float(order.get("integrity", 100.0)) >= Config.ORDER.damaged_integrity
	var damaged := not good
	stars = clampf(stars + (Config.ORDER.success_stars if good else -Config.ORDER.poor_quality_stars), 0.0, 5.0)
	adjust_npc_relation("customer", -2 if damaged else 3)
	if not damaged: campaign.good += 1
	var door := int(order.get("to", -1))
	if door >= 0 and not campaign.doors.has(door): campaign.doors.append(door)
	_campaign_notice(before)
	order.clear()
	next_offer = minute + float(Config.ORDER.offer_every_minutes) * float(Config.job_value(job, "offer_mult", 1.0))
	check_daily_story(false)
	save_game()
	changed.emit()

## Đang có đơn dở (đã nhận, chưa giao/chốt) -> khóa đổi nghề để tránh lệch tiền/cọc.
func has_active_order() -> bool:
	return not order.is_empty() and str(order.get("stage", "")) in ["pickup", "delivery"]

## Kiểm tra quyền đổi nghề (Phase 4B): khóa giữa ca `work` và khóa khi đang có đơn dở;
## chỉ cho đổi ở đầu ngày mới (`morning`) hoặc tại Phòng trọ (`room`).
func can_switch_job(_allow_work_popup: bool = false) -> bool:
	if has_active_order():
		return false
	return phase in ["morning", "room"]

## Đổi nghề: chỉ cho phép ở đầu ngày mới (`morning`) hoặc Phòng trọ (`room`), khi không có đơn dở và đủ sao uy tín.
func set_job(id: String, from_popup: bool = false) -> bool:
	if not Config.JOBS.has(id) or not bool(Config.JOBS[id].enabled) or id == job:
		return false
	if has_active_order():
		notice.emit("Đang có đơn dở — hoàn thành đơn trước khi đổi nghề để tránh lệch tiền/cọc.")
		return false
	if not can_switch_job(from_popup):
		notice.emit("Đang trong ca làm — chỉ đổi nghề ở đầu ngày mới (06:30) hoặc tại Phòng trọ (18:00).")
		return false
	var need := float(Config.job_value(id, "min_stars", 0.0))
	if stars < need:
		notice.emit("Cần tối thiểu %.1f★ để nhận nghề này (hiện %.1f★)." % [need, stars])
		return false
	job = id
	if not order.is_empty() and str(order.get("stage", "")) == "offer":
		order.clear()
	next_offer = maxf(next_offer, minute if phase == "work" else float(Config.WORK_START))
	save_game()
	changed.emit()
	notice.emit("Đã chuyển sang: %s." % Config.JOBS[id].label)
	return true

## Ghi chi phí thực trả, chia sẻ ngân sách giữa CSGT và va chạm; không thu thêm khi hết hạn mức.
## ledger được lưu theo ca; save v1 cũ thiếu road_penalty tự mặc định 0.
func _charge_road_penalty(requested: int) -> int:
	var remaining := maxi(0, int(Config.ROAD_BALANCE.daily_cap) - int(ledger.get("road_penalty", 0)))
	var available := maxi(0, money - int(Config.ROAD_BALANCE.debt_floor))
	var paid := mini(maxi(0, requested), mini(remaining, available))
	money -= paid
	ledger.penalty += paid
	ledger.road_penalty = int(ledger.get("road_penalty", 0)) + paid
	return paid

## Fictional game incident, separate from road fines. No real-world medical
## pricing or treatment claim. Each event is contact-latched by the dog actor;
## cap at two incidents each game day and never introduce vaccination debt.
func handle_dog_bite()->Dictionary:
	if not running or phase!="work" or int(ledger.get("dog_bites",0))>=2:return {}
	var cost:=mini(15000,maxi(0,money))
	money-=cost
	ledger.penalty+=cost
	ledger.dog_bites=int(ledger.get("dog_bites",0))+1
	stamina=maxf(0.,stamina-4.)
	var line:="Chó cắn! Chi phí chích ngừa (game) -%s, thể lực -4."%Config.money_text(cost)
	notice.emit(line)
	save_game()
	changed.emit()
	return {"cost":cost,"stamina_loss":4,"incidents":ledger.dog_bites}

## CSGT: `witnessed` = có chốt thấy. Không thấy -> +1 cảnh báo; đủ warn_limit hoặc bị thấy -> phạt + trừ điểm GPLX.
func traffic_violation(witnessed: bool, violation_id: String = "red_light") -> Dictionary:
	if not running or phase != "work":
		return {}
	var cfg := Config.POLICE
	var v_data := RpgData.violation(violation_id)
	var legal: Dictionary = v_data.get("legal", {}) if not v_data.is_empty() else {}
	var game_v: Dictionary = v_data.get("gameplay", {}) if not v_data.is_empty() else {}
	var fined := witnessed or traffic_warnings + 1 >= int(cfg.warn_limit)
	var fine := 0
	var pts_deducted := 0
	var repeat_review := false
	var legal_min := int((legal.get("fine_vnd", {}) as Dictionary).get("min", 0))
	var legal_max := int((legal.get("fine_vnd", {}) as Dictionary).get("max", 0))
	var article := str(legal.get("article", ""))
	if fined:
		# Giữ nguyên Config.POLICE.fine_red_light cho red_light (balance game & tương thích test Phase 2);
		# các lỗi khác quy đổi theo thang game mà vẫn giữ nguyên khung luật tham chiếu trong RpgData.
		if violation_id == "red_light":
			fine = int(cfg.fine_red_light)
		elif legal_min > 0:
			fine = maxi(50000, roundi(float(legal_min) * 0.025))
		else:
			fine = int(cfg.fine_red_light)
		var requested := fine
		fine = _charge_road_penalty(requested)
		var rep_loss := float(game_v.get("reputation_loss_stars", float(cfg.fine_stars)))
		stars = maxf(0.0, stars - rep_loss)
		pts_deducted = int(legal.get("license_points_deducted", 0))
		if pts_deducted > 0:
			license_points = clampi(license_points - pts_deducted, 0, RpgData.license_points_max())
		traffic_warnings = 0
		traffic_record_count += 1
		shift_violations += 1
		repeat_review = traffic_record_count >= 2
		adjust_npc_relation("police", -6)
		var label := str(v_data.get("label", "Vượt đèn đỏ"))
		var pts_txt := (" • -%dđ GPLX (%d/%d)" % [pts_deducted, license_points, RpgData.license_points_max()]) if pts_deducted > 0 else ""
		var review_txt := " • Mở kiểm tra tái phạm" if repeat_review else ""
		var cap_txt := " • Đã chạm giới hạn tiền game" if fine < requested else ""
		var detail := "%s: phạt game -%s%s%s%s." % [label, Config.money_text(fine), pts_txt, review_txt, cap_txt]
		if license_points == 0:
			detail += " GPLX còn 0 điểm."
		var police_ev := "police_impound_review" if repeat_review else str(game_v.get("event_id", "police_red_light"))
		if emit_npc_dialogue(police_ev, "CSGT • Chốt kiểm tra", -6, detail).is_empty():
			notice.emit("CSGT: " + detail)
	else:
		traffic_warnings += 1
		shift_violations += 1
		adjust_npc_relation("police", -2)
		var warn_ev := str(RpgData.police_policy.get("warning_event_id", "police_warning"))
		var detail := "Vượt đèn đỏ • Cảnh báo %d/%d" % [traffic_warnings, int(cfg.warn_limit)]
		if emit_npc_dialogue(warn_ev, "CSGT • Nhắc nhở", -2, detail).is_empty():
			notice.emit("CSGT: " + detail)
	save_game()
	changed.emit()
	return {
		"fined": fined, "fine": fine, "warnings": traffic_warnings,
		"violation_id": violation_id, "points_deducted": pts_deducted,
		"license_points": license_points, "repeat_review": repeat_review,
		"legal_fine_min": legal_min, "legal_fine_max": legal_max, "article": article,
	}

## Xử lý va chạm thật (impact_score > 0 trong [0..100]) theo bảng traffic_fines.json -> accidents[].
## Ghi nhận hư hàng đúng 1 lần (không cộng trùng), áp hao mòn 4 bộ phận và nối CSGT theo police_trigger.
func handle_collision(impact_score: float, is_ai_vehicle: bool, witnessed: bool) -> Dictionary:
	if not running or phase != "work" or impact_score <= 0.0:
		return {}
	var score := clampf(impact_score, 0.0, 100.0)
	var acc := RpgData.accident_for_score(score)
	if acc.is_empty():
		wear_bike(float(Config.SERVICES.repair.wear_per_impact) * clampf(score / 40.0, 0.5, 2.0))
		return {"level": "fallback", "impact_score": score}

	var level_id := str(acc.get("id", "collision_light"))
	var label := str(acc.get("label", "Va chạm"))
	var lo := float(acc["impact_score"]["min"])
	var hi := float(acc["impact_score"]["max"])
	var t := clampf((score - lo) / maxf(1.0, hi - lo), 0.0, 1.0)

	# 1. Hao mòn 4 bộ phận theo tỷ lệ lực va chạm.
	apply_impact_wear(lerpf(0.55, 1.85, score / 100.0))

	# 2. Hư hàng 1 lần duy nhất nếu đang giao đơn.
	var cargo_dmg := 0.0
	if not order.is_empty() and str(order.get("stage", "")) == "delivery":
		var dmg_min := float(acc["cargo_damage_pct"]["min"])
		var dmg_max := float(acc["cargo_damage_pct"]["max"])
		var base_dmg := lerpf(dmg_min, dmg_max, t)
		var damping := 1.0 - int(upgrades.suspension) * float(Config.UPGRADES.suspension.effect_per_level)
		var box_mult := maxf(0.4, part_multiplier("cargo_box"))
		var box_factor := clampf(1.0 / box_mult, 1.0, 1.8)
		cargo_dmg = base_dmg * damping * box_factor * float(Config.job_value(job, "damage_mult", 1.0))
		order.integrity = maxf(0.0, float(order.integrity) - cargo_dmg)

	# 3. Uy tín & bồi thường gameplay (chỉ tính bồi thường khi đụng xe AI hoặc tai nạn nặng).
	var rep_loss := float(acc.get("reputation_loss_stars", 0.0))
	if not is_ai_vehicle and level_id == "collision_light":
		rep_loss *= 0.5
	stars = maxf(0.0, stars - rep_loss)

	var compensation := 0
	var charge_limited := false
	if is_ai_vehicle or level_id == "collision_severe":
		var comp_min := float(acc["gameplay_compensation_vnd"]["min"])
		var comp_max := float(acc["gameplay_compensation_vnd"]["max"])
		# Thang bồi thường gameplay nhẹ tay hơn mức tối đa để không phá vỡ vòng lặp 1 ca.
		var scale := 0.35 if is_ai_vehicle else 0.15
		var requested := roundi(lerpf(comp_min, comp_max, t * 0.5) * scale)
		compensation = _charge_road_penalty(mini(requested, int(Config.ROAD_BALANCE.get(level_id, 25000))))
		charge_limited = compensation < requested

	# 4. Nối CSGT / điểm GPLX theo police_trigger (không tự áp phạt lỗi gây tai nạn chỉ vì có va chạm).
	var police_trigger := str(acc.get("police_trigger", "report_or_dispute"))
	var police_called := false
	var pts_deducted := 0
	if police_trigger == "always":
		police_called = true
		if is_ai_vehicle and witnessed:
			var v_gap := RpgData.violation("unsafe_gap_collision")
			var g_pts := int((v_gap.get("legal", {}) as Dictionary).get("license_points_deducted", 0))
			pts_deducted = g_pts
			traffic_record_count += 1
		else:
			traffic_warnings = mini(int(Config.POLICE.warn_limit) - 1, traffic_warnings + 1)
	elif police_trigger == "report_or_injury_or_dispute" and is_ai_vehicle and witnessed:
		police_called = true
		traffic_warnings = mini(int(Config.POLICE.warn_limit) - 1, traffic_warnings + 1)
	elif police_trigger == "report_or_dispute" and is_ai_vehicle and witnessed:
		traffic_warnings = mini(int(Config.POLICE.warn_limit) - 1, traffic_warnings + 1)

	if pts_deducted > 0:
		license_points = clampi(license_points - pts_deducted, 0, RpgData.license_points_max())
	if police_called:
		shift_violations += 1
		adjust_npc_relation("police", -3)

	var stop_delivery := bool(acc.get("stop_delivery", false))
	var acc_ev := str(acc.get("event_id", "road_minor_collision"))
	var parts_msg: Array[String] = ["%s (%s)" % [label, "xe AI" if is_ai_vehicle else "vật cản"]]
	if compensation > 0:
		parts_msg.append("-%s" % Config.money_text(compensation))
	if charge_limited:
		parts_msg.append("Đã giới hạn bồi thường game")
	if cargo_dmg >= 1.0:
		parts_msg.append("hàng -%d%%" % roundi(cargo_dmg))
	if police_called:
		parts_msg.append("CSGT ghi nhận")
	var detail := " • ".join(parts_msg)
	var dialogue: Dictionary
	if police_called and level_id == "collision_severe":
		dialogue = emit_npc_dialogue("police_collision", "CSGT • Hiện trường va chạm", -3, detail)
	else:
		dialogue = emit_npc_dialogue(acc_ev, "Người đi đường" if is_ai_vehicle else "Người đi đường • Ven phố", 0, detail)
	if dialogue.is_empty():
		notice.emit(detail)

	# Nếu tai nạn nặng làm hư sạch hàng (integrity == 0) -> hủy đơn đang giao.
	if stop_delivery and not order.is_empty() and str(order.get("stage", "")) == "delivery" and float(order.integrity) <= 0.0:
		fail_order("Tai nạn làm hỏng toàn bộ hàng; đơn đã hủy.", false, int(Config.ORDER.damage_refusal_penalty))

	save_game()
	changed.emit()
	return {
		"level": level_id, "impact_score": score, "is_ai_vehicle": is_ai_vehicle,
		"cargo_damage_pct": cargo_dmg, "compensation": compensation,
		"reputation_loss": rep_loss, "police_called": police_called,
		"stop_delivery": stop_delivery, "license_points": license_points,
	}

func _recalc_bike_condition() -> void:
	var sum := 0.0
	for pid: String in RpgData.PART_IDS:
		sum += clampf(float(part_conditions.get(pid, 100.0)), 0.0, 100.0)
	bike_condition = clampf(sum / float(RpgData.PART_IDS.size()), 0.0, 100.0)

func part_condition(part_id: String) -> float:
	return clampf(float(part_conditions.get(part_id, bike_condition)), 0.0, 100.0)

func part_multiplier(part_id: String) -> float:
	return RpgData.part_multiplier(part_id, part_condition(part_id))

func _check_part_thresholds(part_id: String, km_delta: float = 0.0) -> void:
	var cond := part_condition(part_id)
	var th := RpgData.part_threshold(part_id, cond)
	if th.is_empty():
		return
	var below := float(th.get("below_pct", 0.0))
	var fail_p := float(th.get("failure_probability_per_km", 0.0))
	var ev_id := str(th.get("event_id", ""))
	if fail_p <= 0.0:
		if not bool(part_warned.get(part_id, false)):
			part_warned[part_id] = true
			var line := RpgData.dialogue_line(ev_id)
			var msg := "🔧 %s <%d%%: %s" % [RpgData.part_label(part_id), roundi(below), line if not line.is_empty() else "cần ghé tiệm sửa xe."]
			notice.emit(msg)
			emit_npc_dialogue(ev_id, "Thợ sửa xe • Nhắc bảo dưỡng")
	elif km_delta > 0.0 and not bool(part_failed.get(part_id, false)):
		var p_step := 1.0 - pow(1.0 - clampf(fail_p, 0.0, 1.0), km_delta)
		if _rng.randf() < p_step:
			part_failed[part_id] = true
			part_warned[part_id] = true
			var ev := RpgData.dialogue_event(ev_id)
			var line := RpgData.dialogue_line(ev_id)
			var ev_dmg := float(ev.get("cargo_damage_pct", 0.0))
			if ev_dmg > 0.0 and not order.is_empty() and str(order.get("stage", "")) == "delivery":
				order.integrity = maxf(0.0, float(order.integrity) - ev_dmg)
			notice.emit("⚠ Sự cố %s: %s" % [RpgData.part_label(part_id), line if not line.is_empty() else "Ghé TIỆM SỬA XE ngay!"])
			emit_npc_dialogue(ev_id, "Thợ sửa xe • Sự cố xe")

## Áp hao mòn 4 bộ phận theo quãng đường game (km), gọi theo đợt chứ không gọi mỗi frame.
func apply_distance_wear(km: float) -> void:
	if km <= 0.0:
		return
	for pid: String in RpgData.PART_IDS:
		var w := RpgData.part_wear_per_km(pid) * km
		part_conditions[pid] = clampf(float(part_conditions.get(pid, 100.0)) - w, 0.0, 100.0)
		_check_part_thresholds(pid, km)
	_recalc_bike_condition()

## Áp hao mòn 4 bộ phận khi có va chạm thật.
func apply_impact_wear(scale: float = 1.0) -> void:
	var s := clampf(scale, 0.25, 2.5)
	for pid: String in RpgData.PART_IDS:
		var w := RpgData.part_wear_per_impact(pid) * s
		part_conditions[pid] = clampf(float(part_conditions.get(pid, 100.0)) - w, 0.0, 100.0)
		_check_part_thresholds(pid, 0.0)
	_recalc_bike_condition()

func wear_bike(amount: float) -> void:
	if amount <= 0.0:
		return
	for pid: String in RpgData.PART_IDS:
		part_conditions[pid] = clampf(float(part_conditions.get(pid, 100.0)) - amount, 0.0, 100.0)
		_check_part_thresholds(pid, 0.0)
	_recalc_bike_condition()

func bike_is_worn() -> bool:
	return bike_condition < float(Config.SERVICES.repair.worn_below) or part_condition("engine") < 40.0

## Sửa cụ thể 1 bộ phận theo dịch vụ trong vehicle_wear.json (tôn trọng mode/restore_floor_pct).
func repair_part(part_id: String, service_id: String = "") -> bool:
	if not part_conditions.has(part_id):
		return false
	var p := RpgData.part_data(part_id)
	var svc: Dictionary = {}
	if not service_id.is_empty():
		svc = RpgData.part_service(part_id, service_id)
	elif not p.is_empty():
		var svcs: Array = p.get("services", [])
		for candidate: Dictionary in svcs:
			if str(candidate.get("mode", "")) == "replace":
				svc = candidate
				break
		if svc.is_empty() and not svcs.is_empty():
			svc = svcs[0]
	if svc.is_empty():
		return false
	var mode := str(svc.get("mode", "repair"))
	var cond := part_condition(part_id)
	# Thay dầu / bảo dưỡng không sửa được hỏng máy nặng (<15% hoặc đã báo sự cố).
	if mode == "maintenance" and (cond < 15.0 or bool(part_failed.get(part_id, false))):
		notice.emit("Hỏng nặng không thể chỉ %s — cần sửa chữa/thay mới." % str(svc.get("label", mode)))
		return false
	var floor_pct := float(svc.get("restore_floor_pct", 100.0))
	if cond >= floor_pct - 0.5:
		notice.emit("%s hiện còn %d%%, chưa cần %s." % [RpgData.part_label(part_id), roundi(cond), str(svc.get("label", ""))])
		return false
	var price := int((svc.get("price_vnd", {}) as Dictionary).get("min", 30000))
	if npc_relation("mechanic") >= 70:
		price = roundi(float(price) * 0.9)
	if not _spend(price):
		return false
	part_conditions[part_id] = maxf(cond, floor_pct)
	if part_conditions[part_id] >= 40.0:
		part_warned[part_id] = false
	if part_conditions[part_id] >= 20.0:
		part_failed[part_id] = false
	_recalc_bike_condition()
	adjust_npc_relation("mechanic", 4)
	var dur := float((svc.get("duration_game_minutes", {}) as Dictionary).get("min", 10))
	if running and phase == "work" and minute + dur < float(Config.WORK_END):
		advance_clock(dur)
	save_game()
	changed.emit()
	notice.emit("Đã %s (%s %d%%) • -%s." % [str(svc.get("label", "sửa")), RpgData.part_label(part_id), roundi(part_conditions[part_id]), Config.money_text(price)])
	return true

func repair_bike() -> bool:
	# Đồng bộ nếu test hoặc caller bên ngoài gán trực tiếp bike_condition thấp hơn trung bình 4 bộ phận.
	var avg := 0.0
	for pid: String in RpgData.PART_IDS:
		avg += float(part_conditions.get(pid, 100.0))
	avg /= float(RpgData.PART_IDS.size())
	if bike_condition < avg - 0.5:
		for pid: String in RpgData.PART_IDS:
			part_conditions[pid] = minf(float(part_conditions.get(pid, 100.0)), bike_condition)
	var missing := 100.0 - bike_condition
	if missing < 0.5:
		notice.emit("Xe còn tốt, không cần sửa.")
		return false
	var rate := float(Config.SERVICES.repair.cost_per_point) * (0.9 if npc_relation("mechanic") >= 70 else 1.0)
	var points := minf(missing, float(maxi(0, money)) / maxf(1.0, rate))
	if points < 1.0:
		notice.emit("Không đủ tiền sửa xe.")
		return false
	var cost := mini(money, ceili(points * rate))
	money -= cost
	var ratio := clampf(points / maxf(0.01, missing), 0.0, 1.0)
	for pid: String in RpgData.PART_IDS:
		var c := float(part_conditions.get(pid, 100.0))
		part_conditions[pid] = clampf(c + (100.0 - c) * ratio, 0.0, 100.0)
		if part_conditions[pid] >= 40.0:
			part_warned[pid] = false
		if part_conditions[pid] >= 20.0:
			part_failed[pid] = false
	_recalc_bike_condition()
	adjust_npc_relation("mechanic", 4)
	save_game()
	changed.emit()
	notice.emit("Đã sửa xe còn %d%% (Lốp/Phanh/Máy/Thùng) • -%s." % [roundi(bike_condition), Config.money_text(cost)])
	return true

## Phase 4B: Hệ uy tín / quan hệ NPC (0..100), hộp thoại ngữ cảnh & chuỗi sự kiện theo ngày.
func npc_relation(npc_id: String) -> int:
	return clampi(int(npc_relations.get(npc_id, 50)), 0, 100)

func npc_relation_tier(npc_id: String) -> String:
	var v := npc_relation(npc_id)
	if v < 30:
		return "Căng thẳng"
	if v < 60:
		return "Quen biết"
	if v < 80:
		return "Thân thiết"
	return "Ruột"

func adjust_npc_relation(npc_id: String, delta: int) -> int:
	if not npc_relations.has(npc_id) or delta == 0:
		return npc_relation(npc_id)
	npc_relations[npc_id] = clampi(int(npc_relations[npc_id]) + delta, 0, 100)
	return int(npc_relations[npc_id])

func emit_npc_dialogue(event_id: String, speaker_override: String = "", rep_delta: int = 0, extra_note: String = "", line_override: String = "") -> Dictionary:
	var ev := RpgData.dialogue_event(event_id)
	var line := line_override if not line_override.is_empty() else RpgData.dialogue_line(event_id)
	if ev.is_empty() or line.is_empty():
		return {}
	var ctx := str(ev.get("context", "customer"))
	var speaker := speaker_override if not speaker_override.is_empty() else RpgData.dialogue_speaker(ctx)
	var payload := {
		"event_id": event_id,
		"context": ctx,
		"speaker": speaker,
		"line": line,
		"rep_delta": rep_delta,
		"extra_note": extra_note,
		"next_state": str(ev.get("next_state", "")),
		"stop_required": bool(ev.get("stop_required", false)),
		"duration": 4.8,
	}
	last_dialogue = payload
	npc_dialogue.emit(payload)
	return payload

func _make_daily_story(for_day: int) -> Dictionary:
	var d := maxi(1, for_day)
	if d % int(Config.LIVING.rent_due_every_days) == 0:
		return {
			"day": d,
			"id": "rent_day_push",
			"title": "Ngày đóng tiền trọ",
			"summary": "Gắng hoàn thành 3 đơn trong ngày để gom đủ tiền trọ (+80k thưởng).",
			"target_orders": 3,
			"clean_traffic": false,
			"reward_vnd": 80000,
			"reward_npc": "customer",
			"reward_rep": 6,
			"completed": false,
			"claimed": false,
		}
	if d % 7 == 0:
		return {
			"day": d,
			"id": "weekly_settlement",
			"title": "Chốt tuần rộn ràng",
			"summary": "Hoàn thành 3 đơn trong ngày cuối tuần để nhận thưởng chốt tuần (+50k).",
			"target_orders": 3,
			"clean_traffic": false,
			"reward_vnd": 50000,
			"reward_npc": "restaurant",
			"reward_rep": 6,
			"completed": false,
			"claimed": false,
		}
	var templates: Array = Config.DAILY_STORIES
	var tpl: Dictionary = templates[(d - 1) % templates.size()]
	var story := tpl.duplicate(true)
	story["day"] = d
	story["completed"] = false
	story["claimed"] = false
	return story

func check_daily_story(at_shift_close: bool = false) -> bool:
	if daily_story.is_empty() or int(daily_story.get("day", 0)) != day:
		daily_story = _make_daily_story(day)
	if bool(daily_story.get("claimed", false)):
		return false
	var need_orders := int(daily_story.get("target_orders", 1))
	var need_clean := bool(daily_story.get("clean_traffic", false))
	if need_clean and not at_shift_close:
		return false
	if int(ledger.completed) < need_orders:
		return false
	if need_clean and shift_violations > 0:
		return false
	daily_story["completed"] = true
	daily_story["claimed"] = true
	var bonus := int(daily_story.get("reward_vnd", 0))
	if bonus > 0:
		money += bonus
	var npc_id := str(daily_story.get("reward_npc", ""))
	var rep := int(daily_story.get("reward_rep", 0))
	if not npc_id.is_empty() and rep != 0:
		adjust_npc_relation(npc_id, rep)
	notice.emit("★ Hoàn thành sự kiện ngày (%s): +%s!" % [str(daily_story.get("title", "")), Config.money_text(bonus)])
	return true

## Nghỉ trưa ở phòng trọ ngay trong ca: tốn phí + 1 giờ game, hồi thể lực. Không khi đang có đơn nhận.
func rest_at_room() -> bool:
	if phase != "work" or str(order.get("stage", "")) in ["pickup", "delivery"]:
		notice.emit("Hoàn thành đơn đang chạy rồi hãy ghé phòng trọ nghỉ.")
		return false
	var cfg := Config.SERVICES.room
	if not _spend(int(cfg.fee)):
		return false
	order.clear()
	advance_clock(float(cfg.rest_minutes))
	stamina = minf(100.0, stamina + float(cfg.rest_stamina))
	save_game()
	changed.emit()
	notice.emit("Nghỉ trưa xong: +%d thể lực, -%s." % [roundi(float(cfg.rest_stamina)), Config.money_text(int(cfg.fee))])
	return true

func _spend(cost: int) -> bool:
	if cost < 0 or money < cost:
		notice.emit("Không đủ tiền.")
		return false
	money -= cost
	return true

func living_action(action: String) -> void:
	if phase != "room":
		return
	match action:
		"meal":
			if stamina >= 100.0 or not _spend(Config.LIVING.meal): return
			stamina = minf(100.0, stamina + Config.LIVING.meal_stamina)
		"coffee":
			if morale >= 100.0 or not _spend(Config.LIVING.coffee): return
			morale = minf(100.0, morale + Config.LIVING.coffee_morale)
		"hangout":
			if morale >= 100.0 or not _spend(Config.LIVING.hangout): return
			morale = minf(100.0, morale + Config.LIVING.hangout_morale)
		"rent":
			var payment := mini(rent_debt, maxi(0, money))
			if payment <= 0: return
			money -= payment
			rent_debt -= payment
		_: return
	save_game()
	changed.emit()

func refuel() -> void:
	if phase not in ["morning", "work", "room"]:
		return
	var price_per_liter := float(RpgData.fuel_price_per_liter())
	var missing := Config.fuel_capacity(int(upgrades.fuel_tank)) - fuel
	var liters := minf(maxf(0.0, missing), float(maxi(0, money)) / price_per_liter)
	if liters <= 0.001:
		notice.emit("Bình đầy hoặc không đủ tiền đổ xăng.")
		return
	var cost := mini(money, ceili(liters * price_per_liter))
	money -= cost
	fuel += liters
	save_game()
	changed.emit()

func buy_upgrade(id: String) -> void:
	if phase != "room" or not upgrades.has(id):
		return
	_purchase_upgrade(id)

func _purchase_upgrade(id: String) -> void:
	if not upgrades.has(id): return
	var price := Config.upgrade_price(id, int(upgrades[id]))
	if price < 0 or not _spend(price):
		return
	upgrades[id] = int(upgrades[id]) + 1
	save_game()
	changed.emit()

## Economy facilities share existing safe roadside bays during QA. They never place a service in a travel lane.
func facility_position(id: String) -> Vector3:
	return Config.service_position("room" if id == "bank" else "repair")

func can_use_facility(id: String, position: Vector3) -> bool:
	if not has_character() or not running or phase != "work" or id not in ["bank", "shop"]:
		return false
	var p := facility_position(id)
	return Vector2(position.x - p.x, position.z - p.z).length() <= float(Config.SERVICES.radius)

func bank_transfer(amount: int, deposit: bool, position: Vector3) -> bool:
	if not can_use_facility("bank", position):
		notice.emit("Hãy đến ATM cạnh phòng trọ và dừng xe.")
		return false
	if amount <= 0 or amount > MAX_BANK_BALANCE:
		return false
	if (deposit and (amount > money or bank_balance + amount > MAX_BANK_BALANCE)) or (not deposit and amount > bank_balance):
		notice.emit("Số dư không đủ.")
		return false
	var previous_money := money
	var previous_bank := bank_balance
	var previous_peak := int(campaign.savings)
	var before := int(campaign_status().completed)
	var delta := amount if deposit else -amount
	money -= delta
	bank_balance += delta
	campaign.savings = maxi(previous_peak, bank_balance)
	if not save_game():
		money = previous_money
		bank_balance = previous_bank
		campaign.savings = previous_peak
		return false
	_campaign_notice(before)
	changed.emit()
	return true

func can_purchase_vehicle(id: String) -> bool:
	if not VEHICLE_CATALOG.has(id) or owned_vehicles.has(id):
		return false
	var spec: Dictionary = VEHICLE_CATALOG[id]
	return career_deliveries >= int(spec.deliveries) and money >= int(spec.cost)

func purchase_vehicle(id: String, position: Vector3) -> bool:
	if not can_use_facility("shop", position) or has_active_order() or not can_purchase_vehicle(id):
		return false
	var previous_money := money
	var before := int(campaign_status().completed)
	money -= int(VEHICLE_CATALOG[id].cost)
	owned_vehicles.append(id)
	if not save_game():
		money = previous_money
		owned_vehicles.erase(id)
		return false
	_campaign_notice(before)
	changed.emit()
	return true

func select_vehicle(id: String, position: Vector3) -> bool:
	if not can_use_facility("shop", position) or has_active_order() or not owned_vehicles.has(id) or not VEHICLE_CATALOG.has(id):
		return false
	if selected_vehicle == id: return true
	var previous := selected_vehicle
	selected_vehicle = id
	# Preserve current wear, fuel, and upgrades across vehicle swaps; no free repair/refuel exploit.
	if not save_game():
		selected_vehicle = previous
		return false
	vehicle_changed.emit(id)
	changed.emit()
	return true

func buy_upgrade_at_shop(id: String, position: Vector3) -> void:
	if can_use_facility("shop", position) and not has_active_order():
		_purchase_upgrade(id)

func campaign_status() -> Dictionary:
	return Campaign.status(campaign, career_deliveries, owned_vehicles.size() > 1)

func _campaign_notice(before: int) -> void:
	var status := campaign_status()
	if int(status.completed) > before:
		notice.emit("Hành trình • " + str(status.title) + " — xem trong điện thoại.")

func career_rank() -> String:
	if career_deliveries >= 30: return "Shipper chuyên nghiệp"
	if career_deliveries >= 10: return "Shipper kinh nghiệm"
	if career_deliveries >= 5: return "Shipper tin cậy"
	return "Shipper mới"

func _record_delivery(success: bool, pay: int, tip: int, reason: String) -> void:
	delivery_history.append({"day": day, "from": int(order.get("from", -1)), "to": int(order.get("to", -1)), "customer_name":str(order.get("customer_name","")).left(64),
		"success": success, "pay": pay, "tip": tip, "reason": reason.left(96)})
	while delivery_history.size() > ECONOMY_HISTORY_LIMIT:
		delivery_history.pop_front()

func sleep_next_day() -> void:
	if phase != "room":
		return
	# Ngày 30, 60... thu tiền trọ đúng một lần khi ngủ kết thúc ngày đó.
	if day % int(Config.LIVING.rent_due_every_days) == 0:
		rent_debt += int(Config.LIVING.rent)
		var payment := mini(rent_debt, maxi(0, money))
		money -= payment
		rent_debt -= payment
	day += 1
	traffic_warnings = maxi(0, traffic_warnings - int(Config.POLICE.warning_decay_per_day))
	if traffic_warnings == 0:
		adjust_npc_relation("police", 2)
	shift_violations = 0
	daily_story = _make_daily_story(day)
	stamina = minf(100.0, stamina + Config.LIVING.sleep_stamina)
	morale = minf(100.0, morale + Config.LIVING.sleep_morale)
	minute = float(Config.WAKE_MINUTE)
	order.clear()
	next_offer = float(Config.WORK_START)
	rain = false
	rain_checked = false
	ledger = {"salary": 0, "delivery": 0, "tips": 0, "penalty": 0, "road_penalty": 0, "dog_bites": 0, "completed": 0, "failed": 0}
	bike_pose = Config.default_bike_pose()
	_set_phase("morning")
	day_started.emit()

func snapshot() -> Dictionary:
	return {"version": SAVE_VERSION, "profile": profile, "money": money, "rent_debt": rent_debt,
		"day": day, "stars": stars, "stamina": stamina, "morale": morale, "upgrades": upgrades,
		"job": job, "minute": minute, "phase": phase, "fuel": fuel, "rain": rain,
		"rain_checked": rain_checked, "order": order, "next_offer": next_offer, "ledger": ledger, "bike_pose": bike_pose,
		"traffic_warnings": traffic_warnings, "traffic_record_count": traffic_record_count,
		"license_points": license_points, "bike_condition": bike_condition, "part_conditions": part_conditions,
		"npc_relations": npc_relations, "shift_streak": shift_streak,
		"shift_violations": shift_violations, "daily_story": daily_story,
		"bank_balance": bank_balance, "selected_vehicle": selected_vehicle, "owned_vehicles": owned_vehicles,
		"career_deliveries": career_deliveries, "career_failed": career_failed, "career_income": career_income,
		"delivery_history": delivery_history, "campaign": campaign}

func save_game() -> bool:
	if not has_character(): return false
	var temp := SAVE_PATH + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		save_failed.emit("Không ghi được save.")
		return false
	file.store_string(JSON.stringify(snapshot()))
	file.flush()
	var write_error := file.get_error()
	file.close()
	if write_error != OK:
		save_failed.emit("Lỗi ghi save.")
		return false
	# Một backup của checkpoint trước; rename file tạm chỉ sau khi ghi xong.
	if FileAccess.file_exists(SAVE_PATH):
		var backup_error := DirAccess.copy_absolute(SAVE_PATH, SAVE_PATH + ".bak")
		if backup_error != OK:
			save_failed.emit("Không tạo được bản sao save.")
			return false
	if DirAccess.rename_absolute(temp, SAVE_PATH) != OK:
		save_failed.emit("Không thay thế được save.")
		return false
	return true

func _read_save(path: String) -> Dictionary:
	if not FileAccess.file_exists(path): return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return {}
	var data: Variant = JSON.parse_string(file.get_as_text())
	if not data is Dictionary: return {}
	if int(data.get("version", -1)) != SAVE_VERSION or not data.get("profile") is Dictionary: return {}
	if str(data.profile.get("name", "")).is_empty() or str(data.get("phase")) not in PHASES: return {}
	var saved_order: Variant = data.get("order", {})
	if not saved_order is Dictionary: return {}
	if not saved_order.is_empty():
		for key in ["stage","from","to","km","pay","tip","deadline","hot","integrity","boom","change_address","address_changed","event_at","spill_reported"]:
			if not saved_order.has(key): return {}
		if str(saved_order.stage) not in ["offer","pickup","delivery"]: return {}
		if not Config.valid_delivery_pair(int(saved_order.from),int(saved_order.to)): return {}
	return data

func load_game() -> bool:
	var data := _read_save(SAVE_PATH)
	if data.is_empty(): data = _read_save(SAVE_PATH + ".bak")
	if data.is_empty(): return false
	profile = data.profile
	money = int(data.get("money", Config.INITIAL_MONEY))
	bank_balance = clampi(int(data.get("bank_balance", 0)), 0, MAX_BANK_BALANCE)
	owned_vehicles.assign(["starter"])
	var saved_vehicles: Variant = data.get("owned_vehicles", [])
	if saved_vehicles is Array:
		for entry in saved_vehicles:
			var id := str(entry)
			if VEHICLE_CATALOG.has(id) and not owned_vehicles.has(id): owned_vehicles.append(id)
	var selected := str(data.get("selected_vehicle", "starter"))
	selected_vehicle = selected if owned_vehicles.has(selected) else "starter"
	career_deliveries = maxi(0, int(data.get("career_deliveries", data.get("ledger", {}).get("completed", 0) if data.get("ledger") is Dictionary else 0)))
	career_failed = maxi(0, int(data.get("career_failed", data.get("ledger", {}).get("failed", 0) if data.get("ledger") is Dictionary else 0)))
	career_income = maxi(0, int(data.get("career_income", 0)))
	delivery_history.clear()
	var history: Variant = data.get("delivery_history", [])
	if history is Array:
		for item in history.slice(maxi(0, history.size() - ECONOMY_HISTORY_LIMIT)):
			if item is Dictionary:
				delivery_history.append({"day": maxi(1, int(item.get("day", 1))),
					"from": int(item.get("from", -1)), "to": int(item.get("to", -1)), "customer_name":str(item.get("customer_name","")).left(64),
					"success": bool(item.get("success", false)), "pay": int(item.get("pay", 0)),
					"tip": maxi(0, int(item.get("tip", 0))), "reason": str(item.get("reason", "")).left(96)})
	rent_debt = maxi(0, int(data.get("rent_debt", 0)))
	day = maxi(1, int(data.get("day", 1)))
	stars = clampf(float(data.get("stars", 4.5)), 0, 5)
	stamina = clampf(float(data.get("stamina", 100)), 0, 100)
	morale = clampf(float(data.get("morale", 100)), 0, 100)
	var saved_upgrades: Variant = data.get("upgrades", {})
	if saved_upgrades is Dictionary:
		for id in upgrades:
			upgrades[id] = clampi(int(saved_upgrades.get(id, 0)), 0, Config.UPGRADES[id].prices.size())
	var saved_job := str(data.get("job", "food_shipper"))
	job = saved_job if Config.JOBS.has(saved_job) and Config.JOBS[saved_job].enabled else "food_shipper"
	phase = str(data.phase)
	var starts := {"morning": Config.WAKE_MINUTE, "work": Config.WORK_START, "summary": Config.WORK_END, "room": Config.HOME_MINUTE}
	var ends := {"morning": Config.WORK_START, "work": Config.WORK_END, "summary": Config.HOME_MINUTE, "room": Config.HOME_MINUTE}
	minute = clampf(float(data.get("minute", starts[phase])), starts[phase], ends[phase])
	fuel = clampf(float(data.get("fuel", 0)), 0, Config.fuel_capacity(int(upgrades.fuel_tank)))
	rain = bool(data.get("rain", false))
	rain_checked = bool(data.get("rain_checked", false))
	var saved_order: Variant = data.get("order", {})
	order = saved_order if saved_order is Dictionary and phase == "work" else {}
	if not order.is_empty():
		if str(order.get("stage")) not in ["offer", "pickup", "delivery"] or not Config.valid_delivery_pair(int(order.get("from",-1)),int(order.get("to",-1))):
			order.clear()
	next_offer = float(data.get("next_offer", Config.WORK_START))
	var saved_ledger: Variant = data.get("ledger", {})
	if saved_ledger is Dictionary:
		for id in ledger: ledger[id] = maxi(0, int(saved_ledger.get(id, 0)))
	var pose: Variant = data.get("bike_pose", [])
	if pose is Array and pose.size() == 3: bike_pose = pose
	traffic_warnings = clampi(int(data.get("traffic_warnings", 0)), 0, int(Config.POLICE.warn_limit) - 1)
	traffic_record_count = maxi(0, int(data.get("traffic_record_count", 0)))
	license_points = clampi(int(data.get("license_points", RpgData.license_points_max())), 0, RpgData.license_points_max())
	bike_condition = clampf(float(data.get("bike_condition", 100.0)), 0.0, 100.0)
	var saved_parts: Variant = data.get("part_conditions", {})
	for pid: String in RpgData.PART_IDS:
		var fallback_c := bike_condition
		var c := clampf(float((saved_parts as Dictionary).get(pid, fallback_c)), 0.0, 100.0) if saved_parts is Dictionary else fallback_c
		part_conditions[pid] = c
		part_warned[pid] = c < 40.0
		part_failed[pid] = false
	_recalc_bike_condition()
	var saved_rels: Variant = data.get("npc_relations", {})
	for fid: String in Config.NPC_FACTIONS:
		var def_val := int(Config.NPC_FACTIONS[fid].default)
		var v := clampi(int((saved_rels as Dictionary).get(fid, def_val)), 0, 100) if saved_rels is Dictionary else def_val
		npc_relations[fid] = v
	shift_streak = maxi(0, int(data.get("shift_streak", 0)))
	shift_violations = maxi(0, int(data.get("shift_violations", 0)))
	var saved_story: Variant = data.get("daily_story", {})
	if saved_story is Dictionary and not (saved_story as Dictionary).is_empty() and int((saved_story as Dictionary).get("day", -1)) == day:
		daily_story = (saved_story as Dictionary).duplicate(true)
	else:
		daily_story = _make_daily_story(day)
	campaign = Campaign.validated(data.get("campaign", {}), 10000)
	campaign.savings = maxi(int(campaign.savings), bank_balance)
	# Older saves only prove their existing totals and successful destinations;
	# never invent delivery quality or an earlier penalty-free shift.
	if not data.has("campaign"):
		for entry in delivery_history:
			var door := int(entry.to)
			if bool(entry.success) and door >= 0 and not campaign.doors.has(door):
				campaign.doors.append(door)
	return true

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST]:
		if running: save_game()
