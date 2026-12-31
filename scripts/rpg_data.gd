extends Node
## Phase 4A: Nạp, kiểm tra hợp lệ và đánh chỉ mục 4 file dữ liệu RPG từ `res://data/*.json`.
## - Chỉ đọc 1 lần khi khởi động (hoặc reload_from_dir trong test), không truy cập mạng, không I/O theo frame.
## - Nếu bất kỳ file nào thiếu hoặc sai cấu trúc -> ghi cảnh báo (debug) và fallback an toàn về Config, không crash.

const DEFAULT_DATA_DIR := "res://data"
const PART_IDS := ["tires", "brake_pads", "engine", "cargo_box"]
const REQUIRED_FILES := ["vehicle_wear", "traffic_fines", "jobs_economy", "npc_dialogues"]

var loaded := {
	"vehicle_wear": false,
	"traffic_fines": false,
	"jobs_economy": false,
	"npc_dialogues": false,
}
var warnings: Array[String] = []

# Indexed data (rỗng nếu file tương ứng chưa nạp / lỗi -> caller dùng helper có fallback Config).
var fuel: Dictionary = {}
var parts_by_id: Dictionary = {}
var police_policy: Dictionary = {}
var violations_by_id: Dictionary = {}
var accidents: Array[Dictionary] = []
var accidents_by_id: Dictionary = {}
var careers_by_id: Dictionary = {}
var peak_windows: Array[Dictionary] = []
var cod_rules: Dictionary = {}
var penalty_rules: Dictionary = {}
var events_by_id: Dictionary = {}

var _dialogue_cursor := 0

func _ready() -> void:
	reload_from_dir(DEFAULT_DATA_DIR)

func reload_from_dir(dir_path: String = DEFAULT_DATA_DIR) -> bool:
	warnings.clear()
	for k: String in loaded:
		loaded[k] = false
	fuel = {}
	parts_by_id = {}
	police_policy = {}
	violations_by_id = {}
	accidents.clear()
	accidents_by_id = {}
	careers_by_id = {}
	peak_windows.clear()
	cod_rules = {}
	penalty_rules = {}
	events_by_id = {}

	var base := dir_path.trim_suffix("/")
	# Nạp npc_dialogues trước để cross-check event_id từ 3 file còn lại.
	_load_npc_dialogues(base + "/npc_dialogues.json")
	_load_vehicle_wear(base + "/vehicle_wear.json")
	_load_traffic_fines(base + "/traffic_fines.json")
	_load_jobs_economy(base + "/jobs_economy.json")
	return all_loaded()

func is_loaded(domain: String) -> bool:
	return bool(loaded.get(domain, false))

func all_loaded() -> bool:
	for k: String in REQUIRED_FILES:
		if not bool(loaded.get(k, false)):
			return false
	return true

func _warn(msg: String) -> void:
	warnings.append(msg)
	if OS.is_debug_build():
		push_warning("RpgData: " + msg)

func _read_json_doc(path: String, required_keys: Array[String]) -> Dictionary:
	if not FileAccess.file_exists(path):
		_warn("Không tìm thấy file %s — dùng fallback Config." % path)
		return {}
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		_warn("File rỗng hoặc không đọc được: %s" % path)
		return {}
	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		_warn("JSON không hợp lệ (root không phải Dictionary): %s" % path)
		return {}
	var doc: Dictionary = parsed
	if int(doc.get("schema_version", -1)) != 1 or str(doc.get("currency", "")) != "VND":
		_warn("Sai schema_version/currency trong %s" % path)
		return {}
	for key in required_keys:
		if not doc.has(key):
			_warn("Thiếu khóa '%s' trong %s" % [key, path])
			return {}
	return doc

func _valid_interval(v: Variant, lo: float = 0.0, hi: float = 1e12) -> bool:
	if not v is Dictionary:
		return false
	var d: Dictionary = v
	if not d.has("min") or not d.has("max"):
		return false
	if not (d["min"] is int or d["min"] is float) or not (d["max"] is int or d["max"] is float):
		return false
	var a := float(d["min"])
	var b := float(d["max"])
	return not is_nan(a) and not is_nan(b) and a >= lo and b >= a and b <= hi

func _load_npc_dialogues(path: String) -> void:
	var doc := _read_json_doc(path, ["locale", "events"])
	if doc.is_empty() or not doc["events"] is Array:
		return
	var idx: Dictionary = {}
	for raw in doc["events"]:
		if not raw is Dictionary:
			_warn("Event không phải Dictionary trong %s" % path)
			return
		var ev: Dictionary = raw
		var eid := str(ev.get("id", ""))
		var lines: Variant = ev.get("lines", [])
		if eid.is_empty() or idx.has(eid) or not lines is Array or (lines as Array).is_empty():
			_warn("Event lỗi hoặc trùng id '%s' trong %s" % [eid, path])
			return
		idx[eid] = ev
	if idx.is_empty():
		_warn("Danh sách events rỗng trong %s" % path)
		return
	events_by_id = idx
	loaded["npc_dialogues"] = true

func _load_vehicle_wear(path: String) -> void:
	var doc := _read_json_doc(path, ["fuel", "parts"])
	if doc.is_empty() or not doc["fuel"] is Dictionary or not doc["parts"] is Array:
		return
	var f: Dictionary = doc["fuel"]
	var price := float(f.get("game_price_vnd_per_liter", -1))
	var cons := float(f.get("consumption_l_per_km", -1))
	if price < 1000.0 or cons <= 0.0:
		_warn("Thông số fuel không hợp lệ trong %s" % path)
		return
	var p_idx: Dictionary = {}
	for raw in doc["parts"]:
		if not raw is Dictionary:
			_warn("Part không hợp lệ trong %s" % path)
			return
		var part: Dictionary = raw
		var pid := str(part.get("id", ""))
		if pid.is_empty() or p_idx.has(pid):
			_warn("Trùng hoặc thiếu id part '%s' trong %s" % [pid, path])
			return
		var thresholds: Variant = part.get("thresholds", [])
		var services: Variant = part.get("services", [])
		if not thresholds is Array or (thresholds as Array).is_empty() or not services is Array or (services as Array).is_empty():
			_warn("Thiếu thresholds/services cho part '%s'" % pid)
			return
		if float(part.get("wear_per_km_pct", -1)) < 0.0 or float(part.get("wear_per_impact_pct", -1)) < 0.0:
			_warn("Hệ số wear âm cho part '%s'" % pid)
			return
		var sorted_t: Array[Dictionary] = []
		for t_raw in thresholds:
			if not t_raw is Dictionary:
				_warn("Threshold lỗi ở part '%s'" % pid)
				return
			var td: Dictionary = t_raw
			var ev_id := str(td.get("event_id", ""))
			if is_loaded("npc_dialogues") and not events_by_id.has(ev_id):
				_warn("event_id '%s' không tồn tại cho part '%s'" % [ev_id, pid])
			sorted_t.append(td)
		sorted_t.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a.get("below_pct", 0.0)) > float(b.get("below_pct", 0.0))
		)
		var svc_idx: Dictionary = {}
		for s_raw in services:
			if not s_raw is Dictionary:
				_warn("Service lỗi ở part '%s'" % pid)
				return
			var sd: Dictionary = s_raw
			var sid := str(sd.get("id", ""))
			if sid.is_empty() or not _valid_interval(sd.get("price_vnd", {}), 1.0) or not _valid_interval(sd.get("duration_game_minutes", {}), 1.0):
				_warn("Service '%s' thiếu trường hợp lệ ở part '%s'" % [sid, pid])
				return
			svc_idx[sid] = sd
		var entry := part.duplicate(false)
		entry["thresholds"] = sorted_t
		entry["services_by_id"] = svc_idx
		p_idx[pid] = entry
	for req_pid: String in PART_IDS:
		if not p_idx.has(req_pid):
			_warn("Thiếu bộ phận bắt buộc '%s' trong %s" % [req_pid, path])
			return
	fuel = f
	parts_by_id = p_idx
	loaded["vehicle_wear"] = true

func _load_traffic_fines(path: String) -> void:
	var doc := _read_json_doc(path, ["police_policy", "violations", "accidents"])
	if doc.is_empty() or not doc["police_policy"] is Dictionary or not doc["violations"] is Array or not doc["accidents"] is Array:
		return
	var pol: Dictionary = doc["police_policy"]
	if int(pol.get("license_points_max", 0)) <= 0:
		_warn("license_points_max không hợp lệ trong %s" % path)
		return
	var v_idx: Dictionary = {}
	for raw in doc["violations"]:
		if not raw is Dictionary:
			_warn("Violation lỗi trong %s" % path)
			return
		var v: Dictionary = raw
		var vid := str(v.get("id", ""))
		var legal: Variant = v.get("legal", {})
		var game: Variant = v.get("gameplay", {})
		if vid.is_empty() or v_idx.has(vid) or not legal is Dictionary or not game is Dictionary:
			_warn("Violation '%s' không hợp lệ" % vid)
			return
		if not _valid_interval((legal as Dictionary).get("fine_vnd", {}), 0.0):
			_warn("fine_vnd lỗi ở violation '%s'" % vid)
			return
		var ev_id := str((game as Dictionary).get("event_id", ""))
		if is_loaded("npc_dialogues") and not events_by_id.has(ev_id):
			_warn("event_id '%s' không tồn tại cho violation '%s'" % [ev_id, vid])
		v_idx[vid] = v
	var acc_list: Array[Dictionary] = []
	var acc_idx: Dictionary = {}
	for raw in doc["accidents"]:
		if not raw is Dictionary:
			_warn("Accident lỗi trong %s" % path)
			return
		var a: Dictionary = raw
		var aid := str(a.get("id", ""))
		if aid.is_empty() or acc_idx.has(aid) or not _valid_interval(a.get("impact_score", {}), 0.0, 100.0):
			_warn("Accident '%s' không hợp lệ" % aid)
			return
		if not _valid_interval(a.get("cargo_damage_pct", {}), 0.0, 100.0) or not _valid_interval(a.get("gameplay_compensation_vnd", {}), 0.0):
			_warn("Khoảng damage/compensation lỗi ở accident '%s'" % aid)
			return
		var ev_id := str(a.get("event_id", ""))
		if is_loaded("npc_dialogues") and not events_by_id.has(ev_id):
			_warn("event_id '%s' không tồn tại cho accident '%s'" % [ev_id, aid])
		acc_list.append(a)
		acc_idx[aid] = a
	if acc_list.is_empty() or v_idx.is_empty():
		_warn("violations/accidents rỗng trong %s" % path)
		return
	acc_list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["impact_score"]["min"]) < float(b["impact_score"]["min"])
	)
	police_policy = pol
	violations_by_id = v_idx
	accidents = acc_list
	accidents_by_id = acc_idx
	loaded["traffic_fines"] = true

func _load_jobs_economy(path: String) -> void:
	var doc := _read_json_doc(path, ["careers", "peak_windows_game_minutes", "cod_rules", "penalty_rules"])
	if doc.is_empty() or not doc["careers"] is Array or not doc["peak_windows_game_minutes"] is Array:
		return
	var c_idx: Dictionary = {}
	for raw in doc["careers"]:
		if not raw is Dictionary:
			_warn("Career lỗi trong %s" % path)
			return
		var c: Dictionary = raw
		var cid := str(c.get("id", ""))
		if cid.is_empty() or c_idx.has(cid):
			_warn("Career id lỗi/trùng '%s'" % cid)
			return
		if float(c.get("peak_multiplier", 0.0)) < 1.0 or float(c.get("rain_multiplier", 0.0)) < 1.0:
			_warn("Multiplier < 1 cho career '%s'" % cid)
			return
		var ev_ids: Variant = c.get("event_ids", [])
		if is_loaded("npc_dialogues") and ev_ids is Array:
			for eid in ev_ids:
				if not events_by_id.has(str(eid)):
					_warn("event_id '%s' không tồn tại cho career '%s'" % [str(eid), cid])
		c_idx[cid] = c
	var wins: Array[Dictionary] = []
	for raw in doc["peak_windows_game_minutes"]:
		if not raw is Dictionary:
			_warn("Peak window lỗi trong %s" % path)
			return
		var w: Dictionary = raw
		if int(w.get("end_minute", 0)) <= int(w.get("start_minute", 0)):
			_warn("Peak window start >= end trong %s" % path)
			return
		wins.append(w)
	if c_idx.is_empty():
		return
	careers_by_id = c_idx
	peak_windows = wins
	cod_rules = doc["cod_rules"] if doc["cod_rules"] is Dictionary else {}
	penalty_rules = doc["penalty_rules"] if doc["penalty_rules"] is Dictionary else {}
	loaded["jobs_economy"] = true

# ---------- Query helpers (luôn có fallback an toàn về Config) ----------

func fuel_price_per_liter() -> int:
	if is_loaded("vehicle_wear"):
		return int(fuel.get("game_price_vnd_per_liter", Config.LIVING.fuel_per_liter))
	return int(Config.LIVING.fuel_per_liter)

func part_data(part_id: String) -> Dictionary:
	return parts_by_id.get(part_id, {})

func part_label(part_id: String) -> String:
	var p := part_data(part_id)
	if not p.is_empty():
		return str(p.get("label", part_id))
	match part_id:
		"tires": return "Lốp xe"
		"brake_pads": return "Bố thắng"
		"engine": return "Máy / nhớt"
		"cargo_box": return "Thùng hàng"
	return part_id

func part_wear_per_km(part_id: String) -> float:
	var p := part_data(part_id)
	if not p.is_empty():
		return float(p.get("wear_per_km_pct", 0.0))
	match part_id:
		"tires": return 0.12
		"brake_pads": return 0.16
		"engine": return 0.20
		"cargo_box": return 0.035
	return 0.10

func part_wear_per_impact(part_id: String) -> float:
	var p := part_data(part_id)
	if not p.is_empty():
		return float(p.get("wear_per_impact_pct", 0.0))
	return float(Config.SERVICES.repair.wear_per_impact)

## Chọn ngưỡng thấp nhất phù hợp (thresholds sắp xếp giảm dần theo below_pct).
func part_threshold(part_id: String, condition_pct: float) -> Dictionary:
	var p := part_data(part_id)
	var chosen: Dictionary = {}
	if not p.is_empty():
		for t: Dictionary in p.get("thresholds", []):
			if condition_pct < float(t.get("below_pct", 0.0)):
				chosen = t
	return chosen

func part_multiplier(part_id: String, condition_pct: float) -> float:
	var t := part_threshold(part_id, condition_pct)
	return float(t.get("multiplier", 1.0)) if not t.is_empty() else 1.0

func part_service(part_id: String, service_id: String) -> Dictionary:
	var p := part_data(part_id)
	var by_id: Variant = p.get("services_by_id", {})
	return (by_id as Dictionary).get(service_id, {}) if by_id is Dictionary else {}

func license_points_max() -> int:
	if is_loaded("traffic_fines"):
		return int(police_policy.get("license_points_max", 12))
	return 12

func violation(violation_id: String) -> Dictionary:
	return violations_by_id.get(violation_id, {})

## Trả về mức tai nạn cho impact_score > 0 (dải liên tiếp [min, max), dải cuối gồm 100).
func accident_for_score(impact_score: float) -> Dictionary:
	if impact_score <= 0.0 or accidents.is_empty():
		return {}
	var s := clampf(impact_score, 0.0, 100.0)
	for i in accidents.size():
		var row := accidents[i]
		var lo := float(row["impact_score"]["min"])
		var hi := float(row["impact_score"]["max"])
		var is_last := i == accidents.size() - 1
		if s >= lo and (s < hi or (is_last and s <= hi)):
			return row
	return accidents[-1]

func career(job_id: String) -> Dictionary:
	return careers_by_id.get(job_id, {})

func is_peak_hour(game_minute: float) -> bool:
	for w in peak_windows:
		if game_minute >= float(w.get("start_minute", 0)) and game_minute < float(w.get("end_minute", 0)):
			return true
	return false

func order_economy_multiplier(job_id: String, game_minute: float, is_rain: bool) -> float:
	var c := career(job_id)
	if c.is_empty():
		return 1.0
	var mult := 1.0
	if is_peak_hour(game_minute):
		mult *= float(c.get("peak_multiplier", 1.0))
	if is_rain:
		mult *= float(c.get("rain_multiplier", 1.0))
	var cap := float(c.get("combined_multiplier_cap", mult))
	return minf(mult, cap)

func dialogue_event(event_id: String) -> Dictionary:
	return events_by_id.get(event_id, {})

func dialogue_line(event_id: String, index: int = -1) -> String:
	var ev := dialogue_event(event_id)
	if ev.is_empty():
		return ""
	var lines: Array = ev.get("lines", [])
	if lines.is_empty():
		return ""
	var idx := index if index >= 0 and index < lines.size() else (_dialogue_cursor % lines.size())
	if index < 0:
		_dialogue_cursor += 1
	return str(lines[idx])

func dialogue_speaker(context: String) -> String:
	match context:
		"restaurant": return "Chủ quán"
		"customer": return "Khách nhận"
		"road_user": return "Người đi đường"
		"police": return "CSGT"
		"mechanic": return "Thợ sửa xe"
		"environment": return "Tin đường phố"
	return "NPC"

func dialogue_event_count() -> int:
	return events_by_id.size()

func dialogue_line_count() -> int:
	var total := 0
	for ev: Dictionary in events_by_id.values():
		var lines: Variant = ev.get("lines", [])
		if lines is Array:
			total += (lines as Array).size()
	return total

