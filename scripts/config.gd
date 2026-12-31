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
const JOBS := {
	"food_shipper": {"label": "Giao đồ ăn", "enabled": true, "pay_period": "day", "salary": 80000, "source": "app"},
	"cod_courier": {"label": "Giao COD", "enabled": false, "pay_period": "week", "salary": 1800000, "source": "warehouse"},
	"cargo_truck": {"label": "Chở hàng", "enabled": false, "pay_period": "gig", "salary": 250000, "source": "phone"},
	"vip_express": {"label": "Giao hỏa tốc VIP", "enabled": false, "pay_period": "month_contract", "salary": 9000000, "source": "contract"},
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

func stop_position(index: int) -> Vector3:
	var grid: Array = STOPS[index]["grid"]
	return Vector3(float(grid[0]) * CITY.grid_step, 0.0, float(grid[1]) * CITY.grid_step)

func route_km(from: int, to: int) -> float:
	var diff := stop_position(from) - stop_position(to)
	return (absf(diff.x) + absf(diff.z)) / float(CITY.world_meters_per_km)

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
