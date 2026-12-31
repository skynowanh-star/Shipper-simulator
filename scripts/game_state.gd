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
var bike_condition := 100.0 # độ bền xe 0..100, giảm khi va chạm mạnh, sửa ở tiệm
var running := false
var _autosave := 0.0

func _ready() -> void:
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

## CSGT: `witnessed` = có chốt thấy. Không thấy -> +1 cảnh báo; đủ warn_limit hoặc bị thấy -> phạt.
func traffic_violation(witnessed: bool) -> Dictionary:
	if not running or phase != "work":
		return {}
	var cfg := Config.POLICE
	var fined := witnessed or traffic_warnings + 1 >= int(cfg.warn_limit)
	var fine := 0
	if fined:
		fine = int(cfg.fine_red_light)
		money -= fine
		ledger.penalty += fine
		stars = maxf(0.0, stars - float(cfg.fine_stars))
		traffic_warnings = 0
		notice.emit("CSGT phạt vượt đèn đỏ -%s, giảm uy tín." % Config.money_text(fine))
	else:
		traffic_warnings += 1
		notice.emit("Vượt đèn đỏ! Cảnh báo CSGT %d/%d — vi phạm nữa sẽ bị phạt." % [traffic_warnings, int(cfg.warn_limit)])
	save_game()
	changed.emit()
	return {"fined": fined, "fine": fine, "warnings": traffic_warnings}

func wear_bike(amount: float) -> void:
	bike_condition = clampf(bike_condition - amount, 0.0, 100.0)

func bike_is_worn() -> bool:
	return bike_condition < float(Config.SERVICES.repair.worn_below)

func repair_bike() -> bool:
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
	bike_condition = minf(100.0, bike_condition + points)
	save_game()
	changed.emit()
	notice.emit("Đã sửa xe còn %d%% • -%s." % [roundi(bike_condition), Config.money_text(cost)])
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
	var missing := Config.fuel_capacity(int(upgrades.fuel_tank)) - fuel
	var liters := minf(maxf(0.0, missing), float(maxi(0, money)) / float(Config.LIVING.fuel_per_liter))
	if liters <= 0.001:
		notice.emit("Bình đầy hoặc không đủ tiền đổ xăng.")
		return
	var cost := mini(money, ceili(liters * float(Config.LIVING.fuel_per_liter)))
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
		"traffic_warnings": traffic_warnings, "bike_condition": bike_condition}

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
	bike_condition = clampf(float(data.get("bike_condition", 100.0)), 0.0, 100.0)
	return true

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST]:
		if running: save_game()
