extends Node
## Một nguồn dữ liệu duy nhất; không lưu Node/Vector3 vào JSON.
signal changed
signal phase_changed(phase: String)
signal time_advanced(previous: float, current: float)
signal day_started
signal notice(message: String)
signal save_failed(message: String)

const SAVE_PATH := "user://save.json"
const SAVE_VERSION := 1
const PHASES := ["morning", "work", "summary", "room"]

var profile: Dictionary = {}
var money := Config.INITIAL_MONEY
var rent_debt := 0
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
var ledger := {"salary": 0, "delivery": 0, "tips": 0, "penalty": 0, "completed": 0, "failed": 0}
var bike_pose := [0.0, 0.0, 0.0] # x, z, yaw
var traffic_warnings := 0 # cảnh báo CSGT (0..warn_limit-1); đạt warn_limit -> phạt tiền
var traffic_record_count := 0 # số biên bản vi phạm đã xác nhận (để mở review tái phạm, không tự tạm giữ)
var license_points := 12 # điểm GPLX (0..12), tách riêng khỏi sao uy tín
var bike_condition := 100.0 # độ bền xe tổng hợp 0..100 (trung bình 4 bộ phận), sửa ở tiệm
var part_conditions := {"tires": 100.0, "brake_pads": 100.0, "engine": 100.0, "cargo_box": 100.0}
var part_warned := {"tires": false, "brake_pads": false, "engine": false, "cargo_box": false}
var part_failed := {"tires": false, "brake_pads": false, "engine": false, "cargo_box": false}
var running := false
var _autosave := 0.0
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.randomize()
	license_points = RpgData.license_points_max()
	load_game()

func has_character() -> bool:
	return not profile.is_empty()

func create_character(player_name: String, shirt: String, plate: String, origin: String) -> bool:
	if has_character() or player_name.strip_edges().is_empty() or plate.strip_edges().is_empty():
		return false
	if not Config.SHIRT_COLORS.has(shirt) or origin not in Config.ORIGINS:
		return false
	profile = {"name": player_name.strip_edges().left(24), "shirt": shirt, "plate": plate.strip_edges().left(16), "origin": origin}
	save_game()
	return true

func resume_game() -> void:
	if has_character():
		running = true
		phase_changed.emit(phase)
		changed.emit()

func _process(delta: float) -> void:
	if not running or phase == "room":
		return
	advance_clock(delta * Config.GAME_MINUTES_PER_REAL_SECOND)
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
	minute = float(Config.WORK_END)
	if not order.is_empty() and str(order.get("stage")) in ["pickup", "delivery"]:
		fail_order("Đến 17:00 còn đơn chưa giao.", false)
	order.clear() # Đơn đề nghị chưa nhận không bị phạt.
	var salary := Config.salary_due(job, day)
	money += salary
	ledger.salary += salary
	_set_phase("summary")

func fail_order(message: String, persist: bool = true) -> void:
	if order.is_empty() or str(order.get("stage")) not in ["pickup", "delivery"]:
		return
	var penalty := roundi(float(Config.ORDER.late_penalty) * float(Config.job_value(job, "late_penalty_mult", 1.0)))
	money -= penalty
	stars = maxf(0.0, stars - float(Config.ORDER.late_stars) * float(Config.job_value(job, "late_stars_mult", 1.0)))
	morale = maxf(0.0, morale - Config.MORALE_PER_FAILED_ORDER)
	ledger.penalty += penalty
	ledger.failed += 1
	order.clear()
	next_offer = minute + float(Config.ORDER.offer_every_minutes) * float(Config.job_value(job, "offer_mult", 1.0))
	if persist:
		save_game()
	changed.emit()
	notice.emit("%s -%s, giảm uy tín." % [message, Config.money_text(penalty)])

func complete_order(pay: int, tip: int, quality: float) -> void:
	if phase != "work" or str(order.get("stage")) != "delivery":
		return
	money += pay + tip
	ledger.delivery += pay
	ledger.tips += tip
	ledger.completed += 1
	stars = clampf(stars + (Config.ORDER.success_stars if quality >= Config.ORDER.quality_tip_threshold else -Config.ORDER.poor_quality_stars), 0.0, 5.0)
	order.clear()
	next_offer = minute + float(Config.ORDER.offer_every_minutes) * float(Config.job_value(job, "offer_mult", 1.0))
	save_game()
	changed.emit()

## Đang có đơn dở (đã nhận, chưa giao/chốt) -> khóa đổi nghề để tránh lệch tiền/cọc.
func has_active_order() -> bool:
	return not order.is_empty() and str(order.get("stage", "")) in ["pickup", "delivery"]

## Kiểm tra quyền đổi nghề: `allow_work_popup = true` cho phép mở từ nút `NGHỀ` trên HUD khi chưa ôm đơn dở.
func can_switch_job(allow_work_popup: bool = false) -> bool:
	if has_active_order():
		return false
	if phase in ["morning", "room"]:
		return true
	return allow_work_popup and phase == "work"

## Đổi nghề: mặc định ở sáng/phòng trọ, hoặc từ popup `NGHỀ` trên HUD khi chưa nhận đơn dở (`pickup`/`delivery`), và đủ sao uy tín.
func set_job(id: String, from_popup: bool = false) -> bool:
	if not Config.JOBS.has(id) or not bool(Config.JOBS[id].enabled) or id == job:
		return false
	if has_active_order():
		notice.emit("Đang có đơn dở — hoàn thành đơn trước khi đổi nghề để tránh lệch tiền/cọc.")
		return false
	if not can_switch_job(from_popup):
		notice.emit("Chỉ đổi nghề khi không có đơn đang chạy (sáng / phòng trọ hoặc nút NGHỀ).")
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
		money -= fine
		ledger.penalty += fine
		var rep_loss := float(game_v.get("reputation_loss_stars", float(cfg.fine_stars)))
		stars = maxf(0.0, stars - rep_loss)
		pts_deducted = int(legal.get("license_points_deducted", 0))
		if pts_deducted > 0:
			license_points = clampi(license_points - pts_deducted, 0, RpgData.license_points_max())
		traffic_warnings = 0
		traffic_record_count += 1
		repeat_review = traffic_record_count >= 2
		var label := str(v_data.get("label", "Vượt đèn đỏ"))
		var pts_txt := (" • -%dđ GPLX (%d/%d)" % [pts_deducted, license_points, RpgData.license_points_max()]) if pts_deducted > 0 else ""
		var review_txt := " • Mở kiểm tra tái phạm" if repeat_review else ""
		notice.emit("CSGT lập biên bản (%s): -%s%s%s." % [label, Config.money_text(fine), pts_txt, review_txt])
		if license_points == 0:
			notice.emit("⚠ GPLX còn 0/%d điểm — cần kiểm tra/phục hồi điểm, chạy thật cẩn thận!" % RpgData.license_points_max())
	else:
		traffic_warnings += 1
		var warn_line := RpgData.dialogue_line(str(RpgData.police_policy.get("warning_event_id", "police_warning")))
		if not warn_line.is_empty():
			notice.emit("Cảnh báo CSGT %d/%d: %s" % [traffic_warnings, int(cfg.warn_limit), warn_line])
		else:
			notice.emit("Vượt đèn đỏ! Cảnh báo CSGT %d/%d — vi phạm nữa sẽ bị phạt." % [traffic_warnings, int(cfg.warn_limit)])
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
	if is_ai_vehicle or level_id == "collision_severe":
		var comp_min := float(acc["gameplay_compensation_vnd"]["min"])
		var comp_max := float(acc["gameplay_compensation_vnd"]["max"])
		# Thang bồi thường gameplay nhẹ tay hơn mức tối đa để không phá vỡ vòng lặp 1 ca.
		var scale := 0.35 if is_ai_vehicle else 0.15
		compensation = roundi(lerpf(comp_min, comp_max, t * 0.5) * scale)
		if compensation > 0:
			money -= compensation
			ledger.penalty += compensation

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

	var stop_delivery := bool(acc.get("stop_delivery", false))
	var line := RpgData.dialogue_line(str(acc.get("event_id", "")))
	var parts_msg: Array[String] = ["%s (%s)" % [label, "xe AI" if is_ai_vehicle else "vật cản"]]
	if compensation > 0:
		parts_msg.append("-%s" % Config.money_text(compensation))
	if cargo_dmg >= 1.0:
		parts_msg.append("hàng -%d%%" % roundi(cargo_dmg))
	if police_called:
		parts_msg.append("CSGT ghi nhận")
	if not line.is_empty():
		notice.emit("%s • %s" % [" • ".join(parts_msg), line])
	else:
		notice.emit(" • ".join(parts_msg))

	# Nếu tai nạn nặng làm hư sạch hàng (integrity == 0) -> hủy đơn đang giao.
	if stop_delivery and not order.is_empty() and str(order.get("stage", "")) == "delivery" and float(order.integrity) <= 0.0:
		fail_order("Tai nạn làm hỏng toàn bộ hàng.", false)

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
	if not _spend(price):
		return false
	part_conditions[part_id] = maxf(cond, floor_pct)
	if part_conditions[part_id] >= 40.0:
		part_warned[part_id] = false
	if part_conditions[part_id] >= 20.0:
		part_failed[part_id] = false
	_recalc_bike_condition()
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
	var rate := int(Config.SERVICES.repair.cost_per_point)
	var points := minf(missing, float(maxi(0, money)) / float(rate))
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
	save_game()
	changed.emit()
	notice.emit("Đã sửa xe còn %d%% (Lốp/Phanh/Máy/Thùng) • -%s." % [roundi(bike_condition), Config.money_text(cost)])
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
	var price := Config.upgrade_price(id, int(upgrades[id]))
	if price < 0 or not _spend(price):
		return
	upgrades[id] = int(upgrades[id]) + 1
	save_game()
	changed.emit()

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
	stamina = minf(100.0, stamina + Config.LIVING.sleep_stamina)
	morale = minf(100.0, morale + Config.LIVING.sleep_morale)
	minute = float(Config.WAKE_MINUTE)
	order.clear()
	next_offer = float(Config.WORK_START)
	rain = false
	rain_checked = false
	ledger = {"salary": 0, "delivery": 0, "tips": 0, "penalty": 0, "completed": 0, "failed": 0}
	bike_pose = [0.0, 0.0, 0.0]
	_set_phase("morning")
	day_started.emit()

func snapshot() -> Dictionary:
	return {"version": SAVE_VERSION, "profile": profile, "money": money, "rent_debt": rent_debt,
		"day": day, "stars": stars, "stamina": stamina, "morale": morale, "upgrades": upgrades,
		"job": job, "minute": minute, "phase": phase, "fuel": fuel, "rain": rain,
		"rain_checked": rain_checked, "order": order, "next_offer": next_offer, "ledger": ledger, "bike_pose": bike_pose,
		"traffic_warnings": traffic_warnings, "traffic_record_count": traffic_record_count,
		"license_points": license_points, "bike_condition": bike_condition, "part_conditions": part_conditions}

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
		if int(saved_order.from) not in range(4) or int(saved_order.to) not in range(4,Config.STOPS.size()): return {}
	return data

func load_game() -> bool:
	var data := _read_save(SAVE_PATH)
	if data.is_empty(): data = _read_save(SAVE_PATH + ".bak")
	if data.is_empty(): return false
	profile = data.profile
	money = int(data.get("money", Config.INITIAL_MONEY))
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
		if str(order.get("stage")) not in ["offer", "pickup", "delivery"] or int(order.get("from", -1)) not in range(Config.STOPS.size()) or int(order.get("to", -1)) not in range(Config.STOPS.size()):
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
	return true

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST]:
		if running: save_game()
