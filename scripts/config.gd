extends Node
## Toàn bộ giá trị balance MVP; tiền tính bằng VND, giờ tính bằng phút từ 00:00.

const WAKE_MINUTE := 390
const WORK_START := 420
const WORK_END := 1020
const HOME_MINUTE := 1080
const GAME_MINUTES_PER_REAL_SECOND := 2.5 # 1 phút thực = 2,5 giờ game
const AUTOSAVE_SECONDS := 5.0

const VEHICLE := {
	"max_speed": 17.0, # m/s ~61 km/h
	"reverse_speed": 3.0,
	"accel": 7.5,
	"brake": 13.0,
	"drag": 3.0,
	"turn_rate": 1.75, # rad/s
	"low_speed_turn_scale": 0.48, # steer khi đang thoát góc tường / đề-pa
	"lean_degrees": 19.0,
	"cargo_slosh": 0.85,
	"hard_brake_threshold": 8.5,
	"impact_threshold": 5.5,
	"fuel_burn_rate": 0.00028, # lít / mét
	"fuel_capacity": 3.0,
	"rain_speed_factor": 0.62,
	"gravity": 18.0,
}
## Hệ số nghề (mặc định 1.0 nếu thiếu khóa, xem `job_value`). pay_period: day / week / gig / month_contract.
## `salary`: lương cứng theo kỳ (day/week/month_contract) hoặc phí cố định cộng vào mỗi đơn (gig).
const JOBS := {
	"food_shipper": {"label": "Giao đồ ăn", "enabled": true, "pay_period": "day", "salary": 80000, "source": "app"},
	"cod_courier": {"label": "Giao COD (lương tuần)", "enabled": true, "pay_period": "week", "salary": 1800000, "source": "warehouse",
		"pay_mult": 0.55, "tip_mult": 0.3, "deadline_mult": 1.3, "late_penalty_mult": 1.0, "damage_mult": 0.6,
		"boom_chance": 0.15, "cold_chain": false, "min_stars": 3.5, "offer_mult": 0.8, "noun": "đơn COD"},
	"cargo_truck": {"label": "Chở hàng ba gác", "enabled": true, "pay_period": "gig", "salary": 250000, "source": "phone",
		"pay_mult": 1.6, "tip_mult": 0.5, "deadline_mult": 1.6, "late_penalty_mult": 3.0, "damage_mult": 1.8,
		"fuel_mult": 2.2, "boom_chance": 0.05, "cold_chain": false, "min_stars": 0.0, "offer_mult": 2.5, "noun": "kèo chở hàng"},
	"vip_express": {"label": "Hỏa tốc VIP (hợp đồng tháng)", "enabled": true, "pay_period": "month_contract", "salary": 9000000, "source": "contract",
		"pay_mult": 1.4, "tip_mult": 2.0, "deadline_mult": 0.5, "late_penalty_mult": 4.0, "late_stars_mult": 3.0, "damage_mult": 1.3,
		"boom_chance": 0.0, "cold_chain": false, "min_stars": 4.3, "offer_mult": 1.5, "noun": "đơn hỏa tốc"},
}
const UPGRADES := {
	"thermal_bag": {"label": "Túi giữ nhiệt", "prices": [90000, 180000, 320000], "effect_per_level": 0.18},
	"suspension": {"label": "Giảm xóc", "prices": [120000, 240000, 420000], "effect_per_level": 0.20},
	"fuel_tank": {"label": "Bình xăng", "prices": [100000, 200000, 350000], "effect_per_level": 1.0},
	"grip_tires": {"label": "Lốp bám đường", "prices": [110000, 230000, 400000], "effect_per_level": 0.10},
}
const LIVING := {
	"fuel_per_liter": 23000,
	"meal": 30000, "meal_stamina": 30.0,
	"coffee": 20000, "coffee_morale": 20.0,
	"hangout": 60000, "hangout_morale": 40.0,
	"rent": 1500000, "rent_due_every_days": 30,
	"sleep_stamina": 55.0, "sleep_morale": 15.0,
}
const INITIAL_MONEY := 150000
const INITIAL_STARS := 4.5
const STAMINA_PER_GAME_MINUTE := 0.06
const MORALE_PER_FAILED_ORDER := 7.0
const WORK_STAMINA_MIN := 10.0

const ORDER := {
	"offer_every_minutes": 18.0,
	"deadline_minutes": 95.0,
	"interaction_radius": 5.0,
	"base_pay": 12000,
	"pay_per_km": 4500,
	"tip_max": 12000,
	"late_penalty": 12000, "late_stars": 0.2,
	"success_stars": 0.08, "poor_quality_stars": 0.10,
	"quality_tip_threshold": 0.65, "minimum_pay_factor": 0.65,
	"damaged_integrity": 70.0, "refusal_integrity": 25.0, "damage_refusal_penalty": 8000,
	"address_change_delay": 8.0, "address_extension_factor": 0.35,
	"spill_extra_damage_factor": 0.5,
	"hot_loss_per_minute": 0.70,
	"rough_damage": 17.0,
	"boom_chance": 0.12, "address_change_chance": 0.18,
	"rain_chance": 0.55, "rain_start": 780,
	"spill_chance": 0.35,
}
const CITY := {
	"grid_step": 32.0, "grid_radius": 2,
	"road_width": 9.0, "world_meters_per_km": 50.0,
}
const STOPS := [
	{"name": "Cơm tấm Bà Hạnh", "grid": [-2, -1]},
	{"name": "Bún bò Góc Phố", "grid": [0, -2]},
	{"name": "Cà phê Hẻm Nhỏ", "grid": [2, 0]},
	{"name": "Bánh mì Sáng", "grid": [-1, 1]},
	{"name": "Nhà phố Bông Giấy", "grid": [1, -1]},
	{"name": "Chung cư Bình An", "grid": [-2, 2]},
	{"name": "Văn phòng Mặt Trời", "grid": [2, 2]},
	{"name": "Hẻm Hoa Sứ", "grid": [0, 1]},
]
const ORIGINS := ["Sài Gòn", "Miền Tây", "Miền Trung", "Miền Bắc", "Đông Nam Bộ"]
const SHIRT_COLORS := {
	"Xanh ngọc": "#169b89", "Cam": "#ed8437", "Xanh dương": "#3983c7", "Tím": "#8868bc"
}

## Parking/interaction bays are on the street frontage, halfway between crossings.
## Keep the stable stop indices (old orders/save state remain compatible).
const RoadGraphScript := preload("res://scripts/road_graph.gd")
var active_road_graph: RefCounted
var _osm_catalog: RefCounted

## Catalog available even before the startup scene activates the map, so saves
## with new stable delivery IDs validate without resetting character progress.
func osm_catalog() -> RefCounted:
	if _osm_catalog != null: return _osm_catalog
	var graph := RoadGraphScript.new()
	if not graph.load_data("res://assets/zones/osm_city_v2/road_graph.tres"):
		return null
	_osm_catalog=graph
	return graph

func activate_osm_city() -> bool:
	active_road_graph=osm_catalog()
	return active_road_graph!=null

func delivery_stop_ids(kind: String = "") -> Array[int]:
	var result: Array[int]=[]
	if active_road_graph!=null:
		for stop in active_road_graph.stops:
			if str(stop.kind) in ["pickup","dropoff"] and (kind.is_empty() or str(stop.kind)==kind):
				result.append(int(stop.id))
	else:
		for i in STOPS.size():
			if kind.is_empty() or kind==("pickup" if i<4 else "dropoff"): result.append(i)
	return result

func stop_kind(index: int) -> String:
	if index<0: return ""
	if index<4: return "pickup"
	if index<8: return "dropoff"
	if index<11: return "service"
	if index==11: return "spawn"
	var graph:=osm_catalog()
	if graph!=null and index<graph.stops.size(): return str(graph.stops[index].kind)
	return ""

func valid_delivery_pair(from: int,to: int) -> bool:
	return stop_kind(from)=="pickup" and stop_kind(to)=="dropoff"

func stop_name(index: int) -> String:
	if index<0: return "Điểm giao"
	if active_road_graph!=null and index<active_road_graph.stops.size(): return str(active_road_graph.stops[index].name)
	if index<STOPS.size(): return str(STOPS[index].name)
	var graph:=osm_catalog()
	return str(graph.stops[index].name) if graph!=null and index<graph.stops.size() else "Điểm giao"

func order_destination_label(order: Dictionary) -> String:
	var name:=str(order.get("customer_name","")).strip_edges()
	var place:=stop_name(int(order.get("to",-1)))
	return place if name.is_empty() else "%s • %s" % [name,place]

## Physical bay interaction: a rider must actually enter the narrow parking pad
## at the door. The old grid retains the original larger interaction radius.
func is_at_delivery_stop(index: int,position: Vector3) -> bool:
	var center:=stop_position(index)
	var delta:=Vector3(position.x-center.x,0,position.z-center.z)
	if active_road_graph==null or not active_road_graph.stops[index].has("frontage_xz"):
		return delta.length()<=float(ORDER.interaction_radius)
	var direction:Vector3=active_road_graph.point_xz(active_road_graph.stops[index].approach_xz)
	var side:=Vector3(-direction.z,0,direction.x)
	return absf(delta.dot(direction))<=1.8 and absf(delta.dot(side))<=.65

func deactivate_osm_city() -> void:
	active_road_graph = null

func default_bike_pose() -> Array:
	if active_road_graph == null:
		return [0.0,0.0,0.0]
	var p: Vector3 = active_road_graph.stop_at(11)
	var d: Vector3 = active_road_graph.point_xz(active_road_graph.stops[11].approach_xz)
	return [p.x,p.z,atan2(-d.x,-d.z)]

const STOP_BAY_SIDE := 5.5
const STOP_BAY_ALONG := 16.0
func stop_position(index: int) -> Vector3:
	if active_road_graph != null:
		return active_road_graph.stop_at(index)
	if index>=STOPS.size():
		var graph:=osm_catalog()
		return graph.stop_at(index) if graph!=null and index<graph.stops.size() else Vector3.ZERO
	var grid: Array = STOPS[index]["grid"]
	var side := -1.0 if int(grid[0]) >= int(CITY.grid_radius) else 1.0
	var along := -1.0 if int(grid[1]) >= int(CITY.grid_radius) else 1.0
	return Vector3(float(grid[0]) * CITY.grid_step + STOP_BAY_SIDE * side, 0.0, float(grid[1]) * CITY.grid_step + STOP_BAY_ALONG * along)

## Position of restaurant/customer frontage (different from where the bike parks).
func stop_frontage(index: int) -> Vector3:
	if active_road_graph != null:
		var stop:Dictionary=active_road_graph.stops[index]
		return active_road_graph.point_xz(stop.frontage_xz) if stop.has("frontage_xz") else active_road_graph.stop_at(index)
	var grid: Array = STOPS[index]["grid"]
	var side := -1.0 if int(grid[0]) >= int(CITY.grid_radius) else 1.0
	return stop_position(index) + Vector3(side * 1.25, 0.0, 0.0)

## Grid-route projection for the legacy city. The new OSM zone needs its own graph.
## Each waypoint outside the side parking bay follows a road centerline, not a block.
func road_route_points(start: Vector3, target: Vector3) -> PackedVector3Array:
	if active_road_graph != null:
		return active_road_graph.route(start,target)
	var step := float(CITY.grid_step)
	var limit := step * float(CITY.grid_radius)
	var fx := clampf(roundf(start.x / step) * step, -limit, limit)
	var fz := clampf(roundf(start.z / step) * step, -limit, limit)
	var tx := clampf(roundf(target.x / step) * step, -limit, limit)
	var tz := clampf(roundf(target.z / step) * step, -limit, limit)
	var from_vertical := absf(start.x - fx) <= absf(start.z - fz)
	var to_vertical := absf(target.x - tx) <= absf(target.z - tz)
	var a := Vector3(fx, 0.0, start.z) if from_vertical else Vector3(start.x, 0.0, fz)
	var b := Vector3(tx, 0.0, target.z) if to_vertical else Vector3(target.x, 0.0, tz)
	var result := PackedVector3Array([Vector3(start.x, 0.0, start.z), a])
	if from_vertical and to_vertical and not is_equal_approx(a.x, b.x):
		var cross_z := clampf(roundf((a.z + b.z) * 0.5 / step) * step, -limit, limit)
		result.append(Vector3(a.x, 0, cross_z))
		result.append(Vector3(b.x, 0, cross_z))
	elif not from_vertical and not to_vertical and not is_equal_approx(a.z, b.z):
		var cross_x := clampf(roundf((a.x + b.x) * 0.5 / step) * step, -limit, limit)
		result.append(Vector3(cross_x, 0, a.z))
		result.append(Vector3(cross_x, 0, b.z))
	elif from_vertical != to_vertical:
		result.append(Vector3(a.x if from_vertical else b.x, 0, b.z if from_vertical else a.z))
	result.append(b)
	result.append(Vector3(target.x, 0, target.z))
	var clean := PackedVector3Array()
	for point in result:
		if clean.is_empty() or not clean[-1].is_equal_approx(point):
			clean.append(point)
	return clean

func route_km(from: int, to: int) -> float:
	var points := road_route_points(stop_position(from), stop_position(to))
	var meters := 0.0
	for i in range(1, points.size()):
		meters += points[i - 1].distance_to(points[i])
	return meters / (1000.0 if active_road_graph != null else float(CITY.world_meters_per_km))

func clock_text(minutes: float) -> String:
	var total := int(minutes)
	return "%02d:%02d" % [total / 60, total % 60]

func money_text(value: int) -> String:
	return "%s đ" % str(value)

func upgrade_price(id: String, level: int) -> int:
	var prices: Array = UPGRADES[id]["prices"]
	return int(prices[level]) if level < prices.size() else -1

func fuel_capacity(level: int) -> float:
	return float(VEHICLE.fuel_capacity) + level * float(UPGRADES.fuel_tank.effect_per_level)

## Nghề: đọc hệ số, thiếu khóa dùng mặc định (nghề giao đồ ăn giữ nguyên balance cũ).
func job_value(job_id: String, key: String, default_value: Variant = 1.0) -> Variant:
	return JOBS.get(job_id, {}).get(key, default_value)

## Lương cứng đến hạn khi chốt ca 17:00 của ngày `day` (1-based).
func salary_due(job_id: String, day: int) -> int:
	var job: Dictionary = JOBS.get(job_id, {})
	var salary := int(job.get("salary", 0))
	match str(job.get("pay_period", "")):
		"day": return salary
		"week": return salary if day % 7 == 0 else 0
		"month_contract": return salary if day % int(LIVING.rent_due_every_days) == 0 else 0
	return 0 # gig: trả theo từng đơn

## Biên vùng chơi: rào chắn ở `extent`, kẹp vị trí xe cách rào `margin` mét.
const BOUNDS := {"margin": 1.8, "warn_distance": 12.0, "warn_cooldown": 6.0}
func world_extent() -> float:
	if active_road_graph != null:
		return minf(active_road_graph.bounds.size.x, active_road_graph.bounds.size.y) * 0.5 - 1.0
	return float(CITY.grid_step) * float(CITY.grid_radius) + 8.0
func world_limit() -> float:
	return world_extent() - float(BOUNDS.margin)

## Điều hướng: hysteresis/debounce chỉ dẫn QUAY ĐẦU (xem nav_hint.gd).
const NAV := {"near_enter": 15.0, "near_exit": 18.0, "hold_far": 0.30, "hold_near": 0.80}

## Đèn giao thông (giây thực): chu kỳ = 2 × (green + yellow + all_red).
const TRAFFIC := {"green": 9.0, "yellow": 2.5, "all_red": 1.0, "stop_line": 5.5, "violation_min_speed": 2.0,
	"violation_cooldown": 10.0, "violation_release_radius": 12.0, "ai_speed_bike": 7.5, "ai_speed_car": 6.0, "ai_lane_offset": 2.2, "ai_follow_gap": 6.0}
## AI chạy tuyến cố định: vòng chữ nhật theo đường lưới [lưới x0, z0, x1, z1], chiều kim đồng hồ nếu cw.
const AI_ROUTES := [
	{"kind": "bike", "rect": [-1, -1, 1, 1], "cw": true, "count": 3},
	{"kind": "car", "rect": [-2, -2, 2, 2], "cw": false, "count": 3},
	{"kind": "bike", "rect": [1, -2, 2, 0], "cw": true, "count": 2},
]
## CSGT: chốt tại giao lộ lưới `grid`; thấy trong bán kính -> phạt ngay, không thấy -> tăng cảnh báo.
const POLICE := {"posts": [{"grid": [-1, -1], "corner": [1, -1]}, {"grid": [1, 1], "corner": [-1, -1]}],
	"witness_radius": 38.0, "radius_per_warning": 0.25, "warn_limit": 3,
	"fine_red_light": 25000, "fine_stars": 0.15, "warning_decay_per_day": 1}
## Giới hạn chi phí đường phố trong game (không đổi khung luật tham chiếu trong JSON).
const ROAD_BALANCE := {"daily_cap": 200000, "debt_floor": -100000,
	"collision_light": 25000, "collision_medium": 45000, "collision_severe": 80000,
	"contact_release_seconds": 2.5}
## Dịch vụ ven đường (tương tác bằng nút `interact`, bán kính `radius`).
const SERVICES := {
	"gas": {"label": "TRẠM XĂNG", "pos": [0.0, -16.0], "color": "#ef4444"},
	"repair": {"label": "TIỆM SỬA XE", "pos": [0.0, 16.0], "color": "#3b82f6", "cost_per_point": 800, "worn_below": 35.0, "wear_per_impact": 4.0, "worn_fuel_mult": 1.5},
	"room": {"label": "PHÒNG TRỌ (nghỉ trưa)", "pos": [-16.0, 0.0], "color": "#22c55e", "fee": 15000, "rest_minutes": 60.0, "rest_stamina": 25.0},
	"radius": 6.0,
}
## Khung đa địa hình (chỉ metadata; scene xem scenes/zones/). Hợp đồng: scripts/zone.gd.
func service_position(id: String) -> Vector3:
	if active_road_graph != null:
		var service_idx := 8 if id=="gas" else 9 if id=="repair" else 10
		return active_road_graph.stop_at(service_idx)
	var pos: Array = SERVICES[id].pos
	return Vector3(float(pos[0]),0,float(pos[1]))

const ZONES := {
	"osm_city": {"scene": "res://scenes/zones/map_osm_city.tscn", "label": "Sài Gòn đường thật (QA riêng)", "ready": false},
	"city": {"scene": "res://scenes/zones/map_city.tscn", "label": "Sài Gòn (phố)", "ready": true},
	"rural": {"scene": "res://scenes/zones/map_rural.tscn", "label": "Nông thôn (placeholder)", "ready": false, "extent": 120.0},
	"mountain": {"scene": "res://scenes/zones/map_mountain.tscn", "label": "Miền núi (placeholder)", "ready": false, "extent": 120.0},
}
## Phase 3C: mật độ "đông ảo" quanh camera (object pooling <20 m + MultiMesh vỉa hè) & khung giờ trong ngày.
const CROWD := {
	"near_radius": 20.0,
	"spawn_min_radius": 8.5,
	"player_safe_radius": 6.0,
	"pool_vehicles_max": 10,
	"pool_walkers_max": 10,
	"sidewalk_walkers_max": 48,
	"seated_patrons_max": 40,
	"lights_on_minute": 960.0, # 16:00 chiều muộn / chạng vạng -> bật đèn đường & đèn xe
}

## Trả về hồ sơ khung giờ: period, traffic_density (0..1), walker_density (0..1), seated_density (0..1), lights_on (bool).
static func time_of_day_profile(minute: float) -> Dictionary:
	var lights := minute >= float(CROWD.lights_on_minute)
	if minute < 540.0: # 06:30–09:00 cao điểm sáng
		return {"period": "morning_rush", "traffic_density": 1.0, "walker_density": 0.90, "seated_density": 0.85, "lights_on": false}
	if minute < 690.0: # 09:00–11:30 giữa sáng
		return {"period": "mid_morning", "traffic_density": 0.70, "walker_density": 0.68, "seated_density": 0.65, "lights_on": false}
	if minute < 840.0: # 11:30–14:00 trưa nắng vắng
		return {"period": "midday", "traffic_density": 0.35, "walker_density": 0.35, "seated_density": 0.55, "lights_on": false}
	if minute < 930.0: # 14:00–15:30 chiều sớm
		return {"period": "afternoon", "traffic_density": 0.65, "walker_density": 0.65, "seated_density": 0.65, "lights_on": false}
	# 15:30–18:00+ cao điểm chiều / tối
	return {"period": "evening_rush", "traffic_density": 1.0, "walker_density": 0.95, "seated_density": 1.0, "lights_on": lights}

## Phase 4B: nhóm quan hệ NPC & chuỗi sự kiện đặc biệt theo ngày.
const NPC_FACTIONS := {
	"restaurant": {"label": "Chủ quán", "default": 50},
	"customer": {"label": "Khách hàng", "default": 50},
	"police": {"label": "CSGT", "default": 50},
	"mechanic": {"label": "Thợ sửa xe", "default": 50},
}

const DAILY_STORIES := [
	{
		"id": "day1_first_shift",
		"title": "Ngày đầu ra phố",
		"summary": "Giao trọn vẹn ít nhất 1 đơn để tạo uy tín với quán và khách.",
		"target_orders": 1,
		"clean_traffic": false,
		"reward_vnd": 15000,
		"reward_npc": "restaurant",
		"reward_rep": 4,
	},
	{
		"id": "day2_lunch_rush",
		"title": "Cao điểm cơm trưa",
		"summary": "Quán xá đông khách — hoàn thành 2 đơn trong ca để nhận thưởng quán.",
		"target_orders": 2,
		"clean_traffic": false,
		"reward_vnd": 25000,
		"reward_npc": "restaurant",
		"reward_rep": 5,
	},
	{
		"id": "day3_saigon_rain",
		"title": "Cơn mưa Sài Gòn",
		"summary": "Chiều dễ đổ mưa — giao 2 đơn an toàn để ghi điểm với khách quen.",
		"target_orders": 2,
		"clean_traffic": false,
		"reward_vnd": 30000,
		"reward_npc": "customer",
		"reward_rep": 5,
	},
	{
		"id": "day4_traffic_patrol",
		"title": "Cao điểm tuần tra CSGT",
		"summary": "Hoàn thành ít nhất 1 đơn và giữ trọn ca không vi phạm đèn đỏ.",
		"target_orders": 1,
		"clean_traffic": true,
		"reward_vnd": 35000,
		"reward_npc": "police",
		"reward_rep": 6,
	},
	{
		"id": "day5_regular_customer",
		"title": "Khách ruột khu chung cư",
		"summary": "Chạy 3 đơn trong ngày để mở thưởng khách ruột và tăng uy tín.",
		"target_orders": 3,
		"clean_traffic": false,
		"reward_vnd": 45000,
		"reward_npc": "customer",
		"reward_rep": 6,
	},
]


