extends Node3D
## Giao thông Phase 2: đèn xanh/vàng/đỏ có đếm giờ tại mọi ngã tư, xe máy/ô tô AI chạy tuyến cố định
## và CSGT phát hiện vượt đèn đỏ của người chơi.
##
## Contract đèn đỏ / CSGT (xem HANDOFF.md):
##  - Đồng hồ đèn là `time` (giây thực, tiến bằng `advance(dt)`), mỗi ngã tư (ix, iz) lệch pha cố định.
##  - Trục 0 = xe chạy dọc Z (Bắc-Nam), trục 1 = dọc X. Chu kỳ = 2×(green+yellow+all_red).
##  - Vi phạm = xe vượt vạch dừng (cách tâm ngã tư `stop_line` m, phía đi tới) khi đèn trục đó ĐỎ
##    (vàng không bị phạt) với tốc độ ≥ `violation_min_speed`; mỗi lần cách nhau ≥ `violation_cooldown` s.
##  - Chỉ tính khi GameState.phase == "work". `red_light_violation(pos, witnessed)` phát ra rồi gọi
##    GameState.traffic_violation(witnessed). `witnessed` = có chốt CSGT trong bán kính
##    witness_radius × (1 + radius_per_warning × cảnh_báo_hiện_tại).

signal red_light_violation(pos: Vector3, witnessed: bool)

const PropAssets := preload("res://scripts/prop_assets.gd")
const STREET_PROPS_GLB := "res://assets/props/street_props.glb"
const TRAFFIC_VEHICLES_GLB := "res://assets/props/traffic_vehicles.glb"
const COL_OFF := Color("#27303a")

var time := 0.0
var player: Node3D
var camera: Camera3D
var violations := 0

var _poles: Array[Dictionary] = []
var _bulb_mats: Dictionary = {}
var _ai: Array[Dictionary] = []
var _prev_player := Vector3.ZERO
var _have_prev := false
var _cooldown := 0.0
var _junction_latch := Vector2i(999, 999)
var _last_work_day := -1
var _paint_mats: Dictionary = {}
var _street_meshes: Dictionary = {}
var _vehicle_meshes: Dictionary = {}
var _vcol_street_mat: StandardMaterial3D
var _vcol_vehicle_mat: StandardMaterial3D

# Phase 3C: hoạt ảnh bánh/đèn xe AI, object pool (<20 m quanh camera) & MultiMesh vỉa hè.
var _ai_wheels_mm: MultiMeshInstance3D
var _ai_headlights_mm: MultiMeshInstance3D
var _pool_vehicles: Array[Dictionary] = []
var _pool_walkers: Array[Dictionary] = []
var _near_walkers_mm: MultiMeshInstance3D
var _sidewalk_walkers_mm: MultiMeshInstance3D
var _sidewalk_walkers: Array[Dictionary] = []
var _seated_patrons_mm: MultiMeshInstance3D
var _seated_patrons: Array[Dictionary] = []
var _pool_rng := RandomNumberGenerator.new()
var _tod_period := "morning_rush"
var _lights_on := false
var _active_pool_vehicles := 0
var _active_pool_walkers := 0
var _pool_recycles := 0

func _ready() -> void:
	player = get_parent().get_node_or_null("Player") as Node3D
	camera = get_parent().get_node_or_null("Camera3D") as Camera3D
	_pool_rng.seed = 303
	_street_meshes = PropAssets.load_meshes(STREET_PROPS_GLB)
	_vehicle_meshes = PropAssets.load_meshes(TRAFFIC_VEHICLES_GLB)
	_vcol_street_mat = PropAssets.vertex_color_material(0.72, 0.1)
	_vcol_vehicle_mat = PropAssets.vertex_color_material(0.72, 0.05)
	for c in ["red", "yellow", "green"]:
		var bright := Color({"red": "#ef4444", "yellow": "#fbbf24", "green": "#22c55e"}[c])
		_bulb_mats[c] = _unshaded(bright)
	_bulb_mats["off"] = _unshaded(COL_OFF)
	_build_signals()
	_build_police_posts()
	_build_ai()
	GameState.day_started.connect(func(): _reset_ai_spawns.call_deferred())
	_build_vehicle_pool()
	_build_ai_wheel_and_light_multimeshes()
	_build_crowd_multimeshes()
	apply_time_of_day(GameState.minute)
	_refresh_signals(true)
	_sync_ai_wheels_and_lights()

# ---------- Logic thuần (static, test được) ----------

static func cycle_length() -> float:
	return 2.0 * (float(Config.TRAFFIC.green) + float(Config.TRAFFIC.yellow) + float(Config.TRAFFIC.all_red))

## Trạng thái đèn của một trục tại thời điểm t: {color: green|yellow|red, remaining: giây}.
static func signal_state(axis: int, t: float) -> Dictionary:
	var g := float(Config.TRAFFIC.green)
	var y := float(Config.TRAFFIC.yellow)
	var half := g + y + float(Config.TRAFFIC.all_red)
	var cycle := half * 2.0
	var u := fposmod(t - (half if axis == 1 else 0.0), cycle)
	if u < g:
		return {"color": "green", "remaining": g - u}
	if u < g + y:
		return {"color": "yellow", "remaining": g + y - u}
	return {"color": "red", "remaining": cycle - u}

## Lệch pha cố định theo ngã tư để lưới không đổi đèn đồng loạt.
static func intersection_offset(ix: int, iz: int) -> float:
	return float(posmod(ix * 3 + iz * 5, 7)) * 2.3

static func grid_index(v: float) -> int:
	return roundi(v / float(Config.CITY.grid_step))

## Phát hiện qua vạch dừng giữa prev→cur. Trả {} nếu không vượt; ngược lại {ix, iz, axis, color}.
static func crossing(prev: Vector3, cur: Vector3, t: float) -> Dictionary:
	var step := float(Config.CITY.grid_step)
	var radius := int(Config.CITY.grid_radius)
	var half := float(Config.CITY.road_width) * 0.5
	var line := float(Config.TRAFFIC.stop_line)
	var d := Vector2(cur.x - prev.x, cur.z - prev.z)
	if d.length_squared() < 1e-8:
		return {}
	var axis := 0 if absf(d.y) >= absf(d.x) else 1
	for ix in range(-radius, radius + 1):
		for iz in range(-radius, radius + 1):
			var c := Vector2(ix * step, iz * step)
			var along_prev := prev.z - c.y if axis == 0 else prev.x - c.x
			var along_cur := cur.z - c.y if axis == 0 else cur.x - c.x
			var lateral := (cur.x - c.x) if axis == 0 else (cur.z - c.y)
			if absf(lateral) > half:
				continue
			var sgn := signf(along_cur - along_prev)
			# Vạch dừng nằm phía xe đi tới: toạ độ tương đối -sgn * line.
			var stop_at := -sgn * line
			if (along_prev - stop_at) * sgn < 0.0 and (along_cur - stop_at) * sgn >= 0.0:
				var st := signal_state(axis, t + intersection_offset(ix, iz))
				return {"ix": ix, "iz": iz, "axis": axis, "color": st.color}
	return {}

## Có chốt CSGT nhìn thấy `pos` không (bán kính tăng theo cảnh báo).
static func police_witness(pos: Vector3, warnings: int) -> bool:
	var radius := float(Config.POLICE.witness_radius) * (1.0 + float(Config.POLICE.radius_per_warning) * warnings)
	var step := float(Config.CITY.grid_step)
	for post in Config.POLICE.posts:
		var p := Vector3(float(post.grid[0]) * step, 0.0, float(post.grid[1]) * step)
		if Vector2(pos.x - p.x, pos.z - p.z).length() <= radius:
			return true
	return false

# ---------- Vòng lặp ----------

func advance(dt: float) -> void:
	time += dt
	_cooldown = maxf(0.0, _cooldown - dt)
	apply_time_of_day(GameState.minute)
	_refresh_signals(false)
	_move_ai(dt)
	_update_vehicle_pool(dt)
	_sync_ai_wheels_and_lights()
	_update_crowd(dt)

func _physics_process(delta: float) -> void:
	var vis := is_visible_in_tree()
	for ai in _ai:
		var sh := ai.get("shape") as CollisionShape3D
		if sh != null and sh.disabled == vis:
			sh.disabled = not vis
	if not vis:
		_have_prev = false
		return
	advance(delta)
	if player == null or not is_instance_valid(player):
		return
	var cur := player.global_position
	if not GameState.running or GameState.phase != "work":
		_have_prev = false
		return
	if GameState.day != _last_work_day:
		_last_work_day = GameState.day
		_have_prev = false
		_cooldown = 0.0
		_junction_latch = Vector2i(999, 999)
	# A save/zone/day teleport is not a traffic offence.
	if _have_prev and _prev_player.distance_to(cur) <= maxf(3.0, float(Config.VEHICLE.max_speed) * delta + 1.0):
		_check_player_crossing(_prev_player, cur, absf(float(player.get("speed"))))
	_prev_player = cur
	_have_prev = true

func _check_player_crossing(prev: Vector3, cur: Vector3, speed: float) -> void:
	var step := float(Config.CITY.grid_step)
	var latched_center := Vector2(_junction_latch) * step
	if Vector2(cur.x, cur.z).distance_to(latched_center) > float(Config.TRAFFIC.violation_release_radius):
		_junction_latch = Vector2i(999, 999)
	if _cooldown > 0.0 or speed < float(Config.TRAFFIC.violation_min_speed):
		return
	var hit := crossing(prev, cur, time)
	if not hit.is_empty() and hit.color == "red":
		var junction := Vector2i(int(hit.ix), int(hit.iz))
		if junction != _junction_latch:
			_junction_latch = junction
			_register_violation(cur)

func _register_violation(pos: Vector3) -> void:
	_cooldown = float(Config.TRAFFIC.violation_cooldown)
	violations += 1
	var witnessed := police_witness(pos, GameState.traffic_warnings)
	red_light_violation.emit(pos, witnessed)
	GameState.traffic_violation(witnessed)

# ---------- Đèn giao thông ----------

func _unshaded(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m

func _paint_material(color: Color) -> StandardMaterial3D:
	var key := color.to_html()
	if not _paint_mats.has(key):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mat.roughness = 0.48
		mat.metallic = 0.1
		_paint_mats[key] = mat
	return _paint_mats[key]

func _build_signals() -> void:
	var step := float(Config.CITY.grid_step)
	var radius := int(Config.CITY.grid_radius)
	var corner := float(Config.CITY.road_width) * 0.5 + 0.5
	var pole_mesh := _street_meshes.get("TrafficSignalPole", null) as Mesh
	var bulb_mesh := CylinderMesh.new()
	bulb_mesh.top_radius = 0.095
	bulb_mesh.bottom_radius = 0.095
	bulb_mesh.height = 0.04
	bulb_mesh.radial_segments = 6
	bulb_mesh.rings = 0
	bulb_mesh.cap_bottom = false
	for ix in range(-radius, radius + 1):
		for iz in range(-radius, radius + 1):
			var center := Vector3(ix * step, 0.0, iz * step)
			# Trụ trục 0 (xe dọc Z) ở góc (+,+); trụ trục 1 (xe dọc X) ở góc (-,+); mặt đèn quay về hướng xe tới.
			for axis in 2:
				var off := Vector3(corner if axis == 0 else -corner, 0.0, corner)
				var pole := Node3D.new()
				pole.name = "Signal_%d_%d_%d" % [ix, iz, axis]
				pole.position = center + off + Vector3(0, 0.19, 0)
				add_child(pole)
				if pole_mesh != null:
					var post_mi := MeshInstance3D.new()
					post_mi.name = "SignalPost"
					post_mi.mesh = pole_mesh
					post_mi.material_override = _vcol_street_mat
					if axis == 1:
						post_mi.rotation.y = PI * 0.5
					post_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					pole.add_child(post_mi)
				var bulbs: Array[MeshInstance3D] = []
				# Hai mặt đèn tròn (trước/sau theo trục) nằm trong mái che chống chói.
				for face in [-1.0, 1.0]:
					for k in 3:
						var b := MeshInstance3D.new()
						b.mesh = bulb_mesh
						b.position = Vector3(0, 3.85 - k * 0.3, 0.21 * face) if axis == 0 else Vector3(0.21 * face, 3.85 - k * 0.3, 0)
						b.rotation = Vector3(PI * 0.5, 0.0, 0.0) if axis == 0 else Vector3(0.0, 0.0, PI * 0.5)
						b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
						pole.add_child(b)
						bulbs.append(b)
				var label := Label3D.new()
				label.name = "Countdown"
				label.position = Vector3(0, 4.28, 0)
				label.font_size = 26
				label.pixel_size = 0.006
				label.outline_size = 4
				label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				pole.add_child(label)
				_poles.append({"ix": ix, "iz": iz, "axis": axis, "node": pole, "bulbs": bulbs, "label": label, "color": "", "sec": -1})

func _refresh_signals(force: bool) -> void:
	var ppos := player.global_position if player != null and is_instance_valid(player) else Vector3.ZERO
	for p in _poles:
		var st := signal_state(int(p.axis), time + intersection_offset(int(p.ix), int(p.iz)))
		var label: Label3D = p.label
		var center := Vector2(float(p.ix), float(p.iz)) * float(Config.CITY.grid_step)
		var diff := Vector2(ppos.x, ppos.z) - center
		var approach_axis := 0 if absf(diff.y) >= absf(diff.x) else 1
		var near := diff.length() < 18.0 and int(p.axis) == approach_axis
		label.visible = near
		var sec := int(ceil(float(st.remaining)))
		if force or st.color != p.color:
			p.color = st.color
			var bulbs: Array = p.bulbs
			for i in bulbs.size():
				var lit: String = ["red", "yellow", "green"][i % 3]
				bulbs[i].material_override = _bulb_mats[lit] if lit == st.color else _bulb_mats["off"]
			label.modulate = {"red": Color("#fca5a5"), "yellow": Color("#fde68a"), "green": Color("#86efac")}[st.color]
			p.sec = -1
		if near and sec != p.sec:
			p.sec = sec
			label.text = str(sec)

# ---------- CSGT ----------

func _build_police_posts() -> void:
	var step := float(Config.CITY.grid_step)
	var booth_mesh := _street_meshes.get("PoliceBooth", null) as Mesh
	for post in Config.POLICE.posts:
		var center := Vector3(float(post.grid[0]) * step, 0.19, float(post.grid[1]) * step)
		var corner: Array = post.corner
		var p := center + Vector3(float(corner[0]) * 4.9, 0.0, float(corner[1]) * 4.9)
		var booth := Node3D.new()
		booth.name = "PoliceBooth"
		booth.position = p
		add_child(booth)
		if booth_mesh != null:
			var mi := MeshInstance3D.new()
			mi.name = "BoothMesh"
			mi.mesh = booth_mesh
			mi.material_override = _vcol_street_mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			booth.add_child(mi)
		var lbl := Label3D.new()
		lbl.text = "CSGT"
		lbl.font_size = 40
		lbl.pixel_size = 0.014
		lbl.outline_size = 8
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.position = Vector3(0, 3.25, 0)
		lbl.modulate = Color("#bfdbfe")
		booth.add_child(lbl)

# ---------- AI tuyến cố định ----------

## Điểm góc của vòng chữ nhật, đã dịch sang làn phải theo chiều chạy.
static func route_waypoints(rect: Array, clockwise: bool) -> Array[Vector3]:
	var step := float(Config.CITY.grid_step)
	var x0 := float(rect[0]) * step
	var z0 := float(rect[1]) * step
	var x1 := float(rect[2]) * step
	var z1 := float(rect[3]) * step
	# Chiều kim đồng hồ nhìn từ trên (x phải, z xuống): (x0,z0)→(x1,z0)→(x1,z1)→(x0,z1).
	var corners: Array[Vector3] = [Vector3(x0, 0, z0), Vector3(x1, 0, z0), Vector3(x1, 0, z1), Vector3(x0, 0, z1)]
	if not clockwise:
		corners.reverse()
	var lane := float(Config.TRAFFIC.ai_lane_offset)
	var out: Array[Vector3] = []
	for i in corners.size():
		var prev := corners[(i + corners.size() - 1) % corners.size()]
		var cur := corners[i]
		var nxt := corners[(i + 1) % corners.size()]
		var d_in := (cur - prev).normalized()
		var d_out := (nxt - cur).normalized()
		out.append(cur + _right(d_in) * lane + _right(d_out) * lane)
	return out

static func _right(d: Vector3) -> Vector3:
	return Vector3(-d.z, 0.0, d.x)

func _build_ai() -> void:
	for route in Config.AI_ROUTES:
		var wps := route_waypoints(route.rect, bool(route.cw))
		var length := 0.0
		for i in wps.size():
			length += wps[i].distance_to(wps[(i + 1) % wps.size()])
		var is_car := str(route.kind) == "car"
		for n in int(route.count):
			var body := AnimatableBody3D.new()
			body.name = "%s_AI_%d" % [route.kind, _ai.size()]
			body.sync_to_physics = false
			var shape := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(1.9, 1.5, 4.2) if is_car else Vector3(0.8, 1.6, 1.9)
			shape.shape = box
			shape.position = Vector3(0, 0.8, 0)
			body.add_child(shape)
			var vis := _build_ai_visual(body, is_car, n + _ai.size())
			var ai := {"node": body, "visual": vis, "shape": shape, "wps": wps, "seg": 0, "speed": 0.0, "car": is_car,
				"max": float(Config.TRAFFIC.ai_speed_car if is_car else Config.TRAFFIC.ai_speed_bike),
				"wheel_spin": 0.0, "lean": 0.0, "pitch": 0.0, "yaw_init": false}
			# Rải đều dọc tuyến trước khi add_child để không bao giờ quét collider qua gốc (0,0,0).
			var dist := length * float(n) / float(route.count) + 6.0
			ai.spawn_distance = dist
			ai.route_length = length
			if not _find_clear_spawn(ai, dist, length):
				# With the current routes this cannot occur; avoid a live overlapping body on future layouts.
				body.free()
				continue
			add_child(body)
			_ai.append(ai)

# A conservative horizontal footprint keeps collider corners clear even when turning.
static func footprints_overlap(a: Vector3, a_yaw: float, a_half: Vector2, b: Vector3, b_yaw: float, b_half: Vector2) -> bool:
	var diff := Vector2(b.x - a.x, b.z - a.z)
	var radius_sum := a_half.length() + b_half.length()
	if diff.length_squared() >= radius_sum * radius_sum:
		return false
	var ax := Vector2(cos(a_yaw), -sin(a_yaw))
	var az := Vector2(sin(a_yaw), cos(a_yaw))
	var bx := Vector2(cos(b_yaw), -sin(b_yaw))
	var bz := Vector2(sin(b_yaw), cos(b_yaw))
	for axis: Vector2 in [ax, az, bx, bz]:
		var ra := a_half.x * absf(ax.dot(axis)) + a_half.y * absf(az.dot(axis))
		var rb := b_half.x * absf(bx.dot(axis)) + b_half.y * absf(bz.dot(axis))
		if absf(diff.dot(axis)) >= ra + rb:
			return false
	return true

static func _ai_half(ai: Dictionary) -> Vector2:
	return Vector2(1.04, 2.19) if bool(ai.car) else Vector2(0.49, 1.04)

func _footprint_clear(ai: Dictionary, pos: Vector3, yaw: float) -> bool:
	var half := _ai_half(ai)
	for other in _ai:
		if other == ai:
			continue
		var body: Node3D = other.node
		if footprints_overlap(pos, yaw, half, body.global_position, body.rotation.y, _ai_half(other)):
			return false
	if is_instance_valid(player) and footprints_overlap(pos, yaw, half, player.global_position, player.rotation.y, Vector2(0.62, 1.17)):
		return false
	return true

func _find_clear_spawn(ai: Dictionary, preferred: float, length: float) -> bool:
	var step := float(Config.CITY.grid_step)
	var node: Node3D = ai.node
	for i in ceili(length / 2.0):
		_place_on_route(ai, fposmod(preferred + float(i) * 2.0, length))
		var pos := node.position
		var junction := Vector2(roundf(pos.x / step), roundf(pos.z / step)) * step
		if Vector2(pos.x, pos.z).distance_to(junction) < 9.0:
			continue
		if is_instance_valid(player) and pos.distance_to(player.position) < 8.0:
			continue
		if _footprint_clear(ai, pos, node.rotation.y):
			return true
	return false

func _reset_ai_spawns() -> void:
	# Called deferred after Player.restore_pose. All candidates exclude other cars.
	for ai in _ai:
		var body: Node3D = ai.node
		var old_pos := body.position
		var old_yaw := body.rotation.y
		var old_seg := int(ai.seg)
		if not _find_clear_spawn(ai, float(ai.spawn_distance), float(ai.route_length)):
			body.position = old_pos
			body.rotation.y = old_yaw
			ai.seg = old_seg
		ai.speed = 0.0
	_have_prev = false

func _build_ai_visual(body: Node3D, is_car: bool, seed_i: int) -> Node3D:
	var vis := Node3D.new()
	vis.name = "Visual"
	body.add_child(vis)
	var palette := [Color("#e11d48"), Color("#0ea5e9"), Color("#f59e0b"), Color("#8b5cf6"), Color("#10b981"), Color("#f8fafc")]
	var col: Color = palette[seed_i % palette.size()]
	var mesh_name := "AiCar" if is_car else "AiBike"
	var veh_mesh := _vehicle_meshes.get(mesh_name, null) as Mesh
	if veh_mesh == null:
		return vis
	var mi := MeshInstance3D.new()
	mi.name = "VehicleMesh"
	mi.mesh = veh_mesh
	mi.set_surface_override_material(0, _paint_material(col))
	if veh_mesh.get_surface_count() > 1:
		mi.set_surface_override_material(1, _vcol_vehicle_mat)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	vis.add_child(mi)
	return vis

func _place_on_route(ai: Dictionary, dist: float) -> void:
	var wps: Array = ai.wps
	var d := dist
	var seg := 0
	while true:
		var a: Vector3 = wps[seg]
		var b: Vector3 = wps[(seg + 1) % wps.size()]
		var l := a.distance_to(b)
		if d <= l:
			(ai.node as Node3D).position = a.lerp(b, d / l)
			_face(ai, (b - a).normalized())
			ai.yaw_init = true
			ai.seg = (seg + 1) % wps.size()
			return
		d -= l
		seg = (seg + 1) % wps.size()

func _face(ai: Dictionary, dir: Vector3) -> void:
	(ai.node as Node3D).rotation.y = atan2(-dir.x, -dir.z)

## Cập nhật quay bánh xe theo vận tốc + nghiêng thân xe khi ôm cua / chúi mũi khi phanh cho cả xe AI tuyến & pool.
func _animate_ai_motion(ai: Dictionary, dir: Vector3, prev_speed: float, dt: float) -> void:
	var node: Node3D = ai.node
	var vis: Node3D = ai.get("visual") as Node3D
	var target_yaw := atan2(-dir.x, -dir.z)
	var yaw_rate := 0.0
	if not bool(ai.get("yaw_init", false)):
		node.rotation.y = target_yaw
		ai.yaw_init = true
	else:
		var prev_yaw := node.rotation.y
		var next_yaw := lerp_angle(prev_yaw, target_yaw, minf(dt * 9.5, 1.0))
		node.rotation.y = next_yaw
		yaw_rate = angle_difference(prev_yaw, next_yaw) / maxf(dt, 0.001)
	var spd := float(ai.speed)
	var is_car := bool(ai.car)
	var wheel_r := 0.34 if is_car else 0.32
	ai.wheel_spin = wrapf(float(ai.get("wheel_spin", 0.0)) - (spd * dt) / wheel_r, -TAU, TAU)
	var speed_ratio := clampf(spd / maxf(float(ai.max), 0.1), 0.0, 1.0)
	var target_lean := clampf(-yaw_rate * 0.04 * speed_ratio, -0.055, 0.055) if is_car else clampf(yaw_rate * 0.15 * speed_ratio, -0.22, 0.22)
	var decel := maxf(0.0, (prev_speed - spd) / maxf(dt, 0.001))
	var brake_ratio := clampf(decel / 6.0, 0.0, 1.0)
	var target_pitch := -brake_ratio * (0.045 if is_car else 0.08)
	var blend := minf(dt * 10.0, 1.0)
	ai.lean = lerpf(float(ai.get("lean", 0.0)), target_lean, blend)
	ai.pitch = lerpf(float(ai.get("pitch", 0.0)), target_pitch, blend)
	if vis != null:
		vis.rotation.z = float(ai.lean)
		vis.rotation.x = float(ai.pitch)

## Xe AI phải dừng nếu: đèn trục đang đi không xanh và còn chưa qua vạch dừng; hoặc có vật cản (xe AI khác / người chơi) phía trước.
func _ai_should_stop(ai: Dictionary, pos: Vector3, dir: Vector3) -> bool:
	var axis := 0 if absf(dir.z) > absf(dir.x) else 1
	var step := float(Config.CITY.grid_step)
	var line := float(Config.TRAFFIC.stop_line)
	var along := pos.z if axis == 0 else pos.x
	var sgn := dir.z if axis == 0 else dir.x
	# Ngã tư kế tiếp phía trước trên trục chạy.
	var idx := floorf(along / step) + 1.0 if sgn > 0.0 else ceilf(along / step) - 1.0
	var cross := idx * step
	var dist := (cross - along) * signf(sgn) - line # >0: chưa tới vạch dừng
	var lateral_coord := pos.x if axis == 0 else pos.z
	var lat_idx := grid_index(lateral_coord)
	if dist >= -0.2 and dist < 7.0 and absi(grid_index(cross)) <= int(Config.CITY.grid_radius):
		var ix := lat_idx if axis == 0 else grid_index(cross)
		var iz := grid_index(cross) if axis == 0 else lat_idx
		var st := signal_state(axis, time + intersection_offset(ix, iz))
		if st.color == "red" or (st.color == "yellow" and dist > 2.0):
			return true
	var gap := float(Config.TRAFFIC.ai_follow_gap)
	for other in _ai:
		if other == ai:
			continue
		var rel: Vector3 = (other.node as Node3D).global_position - pos
		var ahead := rel.dot(dir)
		if ahead > 0.0 and ahead < gap and absf(rel.dot(_right(dir))) < 1.6:
			return true
	if player != null and is_instance_valid(player):
		var rp := player.global_position - pos
		var pa := rp.dot(dir)
		if pa > 0.0 and pa < gap + 1.5 and absf(rp.dot(_right(dir))) < 1.8:
			return true
	return false

func _move_ai(dt: float) -> void:
	for ai in _ai:
		var node: Node3D = ai.node
		var wps: Array = ai.wps
		var target: Vector3 = wps[ai.seg]
		var to := target - node.global_position
		to.y = 0.0
		if to.length() < 0.4:
			ai.seg = (int(ai.seg) + 1) % wps.size()
			target = wps[ai.seg]
			to = target - node.global_position
			to.y = 0.0
		var dir := to.normalized()
		var prev_speed := float(ai.speed)
		var want := 0.0 if _ai_should_stop(ai, node.global_position, dir) else float(ai.max)
		ai.speed = move_toward(prev_speed, want, (6.0 if want == 0.0 else 3.0) * dt)
		var next := node.global_position + dir * minf(float(ai.speed) * dt, to.length())
		var yaw := lerp_angle(node.rotation.y, atan2(-dir.x, -dir.z), minf(dt * 9.5, 1.0))
		# Traffic bodies are moved by script, not move_and_slide(). Never commit an overlapping
		# position/rotation (including perpendicular traffic and the player's bike).
		if _footprint_clear(ai, next, yaw):
			node.global_position = next
			_animate_ai_motion(ai, dir, prev_speed, dt)
		else:
			ai.speed = 0.0
			_animate_ai_motion(ai, -node.global_transform.basis.z, prev_speed, dt)

# ---------- Phase 3C: Object Pooling xe gần camera (<20 m) & MultiMesh bánh/đèn/người vỉa hè ----------

func _camera_anchor() -> Vector3:
	if camera != null and is_instance_valid(camera) and camera.is_inside_tree():
		return Vector3(camera.global_position.x, 0.0, camera.global_position.z)
	if player != null and is_instance_valid(player):
		return Vector3(player.global_position.x, 0.0, player.global_position.z)
	return Vector3.ZERO

func _build_vehicle_pool() -> void:
	var pool_max := int(Config.CROWD.pool_vehicles_max)
	for i in pool_max:
		var is_car := (i % 3 == 2) # 7 xe máy + 3 ô tô trong pool 10 xe
		var holder := Node3D.new()
		holder.name = "Pool_%s_%d" % ["car" if is_car else "bike", i]
		holder.visible = false
		var vis := _build_ai_visual(holder, is_car, i + 17)
		add_child(holder)
		var pv := {
			"node": holder, "visual": vis, "car": is_car, "active": false,
			"axis": 0, "road_idx": 0, "dir_sign": 1.0, "speed": 0.0,
			"max": float(Config.TRAFFIC.ai_speed_car if is_car else Config.TRAFFIC.ai_speed_bike) * (0.92 + float(i % 3) * 0.06),
			"wheel_spin": 0.0, "lean": 0.0, "pitch": 0.0, "yaw_init": false,
		}
		_pool_vehicles.append(pv)

func _recycle_pool_vehicle(pv: Dictionary, anchor: Vector3) -> void:
	var step := float(Config.CITY.grid_step)
	var radius := int(Config.CITY.grid_radius)
	var lane := float(Config.TRAFFIC.ai_lane_offset)
	var near_r := float(Config.CROWD.near_radius)
	var min_r := float(Config.CROWD.spawn_min_radius)
	var safe_r := float(Config.CROWD.player_safe_radius)
	var lim := Config.world_extent() - 7.0
	var ppos := Vector3(player.global_position.x, 0.0, player.global_position.z) if player != null and is_instance_valid(player) else Vector3(999.0, 0.0, 999.0)

	var best_pos := anchor + Vector3(lane, 0.0, min_r + 2.0)
	var best_axis := 0
	var best_road := clampi(roundi(anchor.x / step), -radius, radius)
	var best_sgn := 1.0
	var found := false
	for _try in 10:
		var axis := _pool_rng.randi_range(0, 1)
		var base_idx := roundi((anchor.x if axis == 0 else anchor.z) / step)
		var road_idx := clampi(base_idx + _pool_rng.randi_range(-1, 1), -radius, radius)
		var sgn := -1.0 if _pool_rng.randi_range(0, 1) == 0 else 1.0
		var dir := Vector3(0.0, 0.0, sgn) if axis == 0 else Vector3(sgn, 0.0, 0.0)
		var right := _right(dir)
		var road_coord := float(road_idx) * step
		var perp_dist := absf((anchor.x if axis == 0 else anchor.z) - road_coord)
		if perp_dist >= near_r - 1.5:
			continue
		var max_along := sqrt(maxf(4.0, (near_r - 1.2) * (near_r - 1.2) - perp_dist * perp_dist))
		var along_center := anchor.z if axis == 0 else anchor.x
		var along := clampf(along_center + _pool_rng.randf_range(-max_along, max_along), -lim, lim)
		var cand := (Vector3(road_coord, 0.0, along) if axis == 0 else Vector3(along, 0.0, road_coord)) + right * lane
		cand.x = clampf(cand.x, -lim, lim)
		cand.z = clampf(cand.z, -lim, lim)
		var d_cam := Vector2(cand.x - anchor.x, cand.z - anchor.z).length()
		var d_ply := Vector2(cand.x - ppos.x, cand.z - ppos.z).length()
		if d_cam >= min_r and d_cam <= near_r - 0.8 and d_ply >= safe_r:
			best_pos = cand
			best_axis = axis
			best_road = road_idx
			best_sgn = sgn
			found = true
			break
	if not found:
		var road_c := float(best_road) * step
		var dir_fb := Vector3(0.0, 0.0, best_sgn)
		best_pos = Vector3(road_c, 0.0, clampf(anchor.z + 11.0, -lim, lim)) + _right(dir_fb) * lane
		var d_fb := Vector2(best_pos.x - anchor.x, best_pos.z - anchor.z)
		if d_fb.length() > near_r - 1.0:
			var clamped := anchor + Vector3(d_fb.normalized().x, 0.0, d_fb.normalized().y) * (near_r - 2.0)
			best_pos = Vector3(clampf(clamped.x, -lim, lim), 0.0, clampf(clamped.z, -lim, lim))
	pv.axis = best_axis
	pv.road_idx = best_road
	pv.dir_sign = best_sgn
	pv.speed = float(pv.max) * 0.65
	pv.yaw_init = false
	var dir_init := Vector3(0.0, 0.0, best_sgn) if best_axis == 0 else Vector3(best_sgn, 0.0, 0.0)
	var node: Node3D = pv.node
	node.position = best_pos
	node.rotation.y = atan2(-dir_init.x, -dir_init.z)
	pv.yaw_init = true
	pv.active = true
	node.visible = true
	_pool_recycles += 1

func _update_vehicle_pool(dt: float) -> void:
	var anchor := _camera_anchor()
	var near_r := float(Config.CROWD.near_radius)
	var lim := Config.world_extent() - 6.0
	for i in _pool_vehicles.size():
		var pv: Dictionary = _pool_vehicles[i]
		var node: Node3D = pv.node
		if i >= _active_pool_vehicles:
			pv.active = false
			node.visible = false
			continue
		if not bool(pv.active):
			_recycle_pool_vehicle(pv, anchor)
		var pos := node.position
		var dist_cam := Vector2(pos.x - anchor.x, pos.z - anchor.z).length()
		if dist_cam > near_r or absf(pos.x) > lim or absf(pos.z) > lim:
			_recycle_pool_vehicle(pv, anchor)
			pos = node.position
		var dir := Vector3(0.0, 0.0, float(pv.dir_sign)) if int(pv.axis) == 0 else Vector3(float(pv.dir_sign), 0.0, 0.0)
		var prev_speed := float(pv.speed)
		var want := 0.0 if _ai_should_stop(pv, node.global_position, dir) else float(pv.max)
		pv.speed = move_toward(prev_speed, want, (6.0 if want == 0.0 else 3.2) * dt)
		node.position += dir * float(pv.speed) * dt
		_animate_ai_motion(pv, dir, prev_speed, dt)

func _build_spoke_wheel_mesh() -> ArrayMesh:
	# Hai thanh nan chữ thập siêu nhẹ (4 tam giác/mặt × 2 = 8 tam giác) đặt ngoài mâm bánh AI để thấy rõ bánh quay.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var col := Color("#e2e8f0")
	var hub := Color("#334155")
	for side: float in [-1.0, 1.0]:
		var x := side * 0.5
		var n := Vector3(side, 0.0, 0.0)
		for bar in 2:
			var w := 0.055
			var l := 0.48
			var pts: Array[Vector3]
			if bar == 0:
				pts = [Vector3(x, -l, -w), Vector3(x, l, -w), Vector3(x, l, w), Vector3(x, -l, w)]
			else:
				pts = [Vector3(x, -w, -l), Vector3(x, w, -l), Vector3(x, w, l), Vector3(x, -w, l)]
			var idx := [0, 1, 2, 0, 2, 3] if side > 0.0 else [0, 2, 1, 0, 3, 2]
			for k in idx:
				st.set_color(col if bar == 0 else hub)
				st.set_normal(n)
				st.add_vertex(pts[k])
	return st.commit()

func _build_ai_wheel_and_light_multimeshes() -> void:
	# 1 MultiMesh duy nhất cho toàn bộ bánh xe AI (8 xe tuyến + 10 xe pool <= 52 bánh = 1 draw call).
	var max_wheels := 0
	for ai in _ai:
		max_wheels += 4 if bool(ai.car) else 2
	for pv in _pool_vehicles:
		max_wheels += 4 if bool(pv.car) else 2
	var wmm := MultiMesh.new()
	wmm.transform_format = MultiMesh.TRANSFORM_3D
	wmm.mesh = _build_spoke_wheel_mesh()
	wmm.instance_count = max_wheels
	_ai_wheels_mm = MultiMeshInstance3D.new()
	_ai_wheels_mm.name = "AiWheelsMM"
	_ai_wheels_mm.multimesh = wmm
	_ai_wheels_mm.material_override = PropAssets.vertex_color_material(0.55, 0.15)
	_ai_wheels_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ai_wheels_mm)

	# 1 MultiMesh duy nhất cho chùm đèn pha xe AI lúc chiều tối (0 draw call ban ngày, 1 draw call buổi tối).
	var beam := CylinderMesh.new()
	beam.top_radius = 0.09
	beam.bottom_radius = 0.72
	beam.height = 3.8
	beam.radial_segments = 6
	beam.rings = 0
	beam.cap_top = false
	beam.cap_bottom = false
	var lmat := StandardMaterial3D.new()
	lmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lmat.albedo_color = Color(1.0, 0.94, 0.68, 0.28)
	lmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var lmm := MultiMesh.new()
	lmm.transform_format = MultiMesh.TRANSFORM_3D
	lmm.mesh = beam
	lmm.instance_count = _ai.size() + _pool_vehicles.size()
	_ai_headlights_mm = MultiMeshInstance3D.new()
	_ai_headlights_mm.name = "AiHeadlightsMM"
	_ai_headlights_mm.multimesh = lmm
	_ai_headlights_mm.material_override = lmat
	_ai_headlights_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ai_headlights_mm.visible = false
	add_child(_ai_headlights_mm)

func _sync_ai_wheels_and_lights() -> void:
	if _ai_wheels_mm == null or _ai_headlights_mm == null:
		return
	var wmm := _ai_wheels_mm.multimesh
	var lmm := _ai_headlights_mm.multimesh
	var zero_xf := Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO)
	var wi := 0
	var li := 0
	var beam_local := Transform3D(Basis.from_euler(Vector3(-1.42, 0.0, 0.0)), Vector3(0.0, 0.45, -2.5))
	var groups := [_ai, _pool_vehicles]
	for grp in groups:
		for v in grp:
			var is_car := bool(v.car)
			var active := bool(v.get("active", true))
			var node: Node3D = v.node
			var vis: Node3D = v.get("visual") as Node3D
			var base_xf := node.transform * (vis.transform if vis != null else Transform3D.IDENTITY)
			var spin := float(v.get("wheel_spin", 0.0))
			var spin_basis := Basis(Vector3.RIGHT, spin)
			if is_car:
				var sc := Vector3(0.255, 0.40, 0.40)
				for sx: float in [-0.86, 0.86]:
					for sz: float in [-1.24, 1.24]:
						if active:
							wmm.set_instance_transform(wi, base_xf * Transform3D(spin_basis.scaled(sc), Vector3(sx, 0.34, sz)))
						else:
							wmm.set_instance_transform(wi, zero_xf)
						wi += 1
			else:
				var sb := Vector3(0.17, 0.38, 0.38)
				for sz: float in [-0.66, 0.64]:
					if active:
						wmm.set_instance_transform(wi, base_xf * Transform3D(spin_basis.scaled(sb), Vector3(0.0, 0.32, sz)))
					else:
						wmm.set_instance_transform(wi, zero_xf)
					wi += 1
			if _lights_on and active:
				var lf := beam_local if not is_car else Transform3D(Basis.from_euler(Vector3(-1.42, 0.0, 0.0)).scaled(Vector3(1.45, 1.0, 1.0)), Vector3(0.0, 0.48, -3.55))
				lmm.set_instance_transform(li, base_xf * lf)
			else:
				lmm.set_instance_transform(li, zero_xf)
			li += 1

func _add_box_to_st(st: SurfaceTool, center: Vector3, sz: Vector3, col: Color) -> void:
	var h := sz * 0.5
	var faces := [
		[Vector3(0, 0, 1), Vector3(-h.x, -h.y, h.z), Vector3(h.x, -h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z)],
		[Vector3(0, 0, -1), Vector3(h.x, -h.y, -h.z), Vector3(-h.x, -h.y, -h.z), Vector3(-h.x, h.y, -h.z), Vector3(h.x, h.y, -h.z)],
		[Vector3(1, 0, 0), Vector3(h.x, -h.y, h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(h.x, h.y, h.z)],
		[Vector3(-1, 0, 0), Vector3(-h.x, -h.y, -h.z), Vector3(-h.x, -h.y, h.z), Vector3(-h.x, h.y, h.z), Vector3(-h.x, h.y, -h.z)],
		[Vector3(0, 1, 0), Vector3(-h.x, h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(h.x, h.y, -h.z), Vector3(-h.x, h.y, -h.z)],
	]
	for f in faces:
		var n: Vector3 = f[0]
		for k in [1, 2, 3, 1, 3, 4]:
			st.set_color(col)
			st.set_normal(n)
			st.add_vertex(center + (f[k] as Vector3))

func _build_pedestrian_mesh(seated: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pants := Color("#475569")
	var skin := Color("#f1c29b")
	var hair := Color("#1e293b")
	var stool := Color("#dc2626")
	if seated:
		# Ghế nhựa thấp + người ngồi quán vỉa hè (5 khối = 50 tam giác)
		_add_box_to_st(st, Vector3(0.0, 0.22, 0.0), Vector3(0.36, 0.44, 0.36), stool)
		_add_box_to_st(st, Vector3(0.0, 0.32, -0.22), Vector3(0.34, 0.46, 0.24), pants)
		_add_box_to_st(st, Vector3(0.0, 0.78, 0.02), Vector3(0.42, 0.56, 0.28), Color.WHITE) # nhận instance color
		_add_box_to_st(st, Vector3(0.0, 1.20, 0.02), Vector3(0.24, 0.25, 0.24), skin)
		_add_box_to_st(st, Vector3(0.0, 1.35, 0.02), Vector3(0.26, 0.08, 0.26), hair)
	else:
		# Người đi bộ đứng gọn (4 khối = 40 tam giác)
		_add_box_to_st(st, Vector3(0.0, 0.40, 0.0), Vector3(0.34, 0.80, 0.24), pants)
		_add_box_to_st(st, Vector3(0.0, 1.08, 0.0), Vector3(0.44, 0.58, 0.28), Color.WHITE) # nhận instance color
		_add_box_to_st(st, Vector3(0.0, 1.50, 0.0), Vector3(0.24, 0.25, 0.24), skin)
		_add_box_to_st(st, Vector3(0.0, 1.65, 0.0), Vector3(0.27, 0.09, 0.27), hair)
	return st.commit()

func _build_crowd_multimeshes() -> void:
	var shirt_palette := [
		Color("#f59e0b"), Color("#38bdf8"), Color("#fb7185"), Color("#34d399"),
		Color("#a78bfa"), Color("#f8fafc"), Color("#fb923c"), Color("#2dd4bf"),
	]
	var npc_mat := PropAssets.vertex_color_material(0.84, 0.0)
	var stand_mesh := _build_pedestrian_mesh(false)
	var seat_mesh := _build_pedestrian_mesh(true)

	# 1. Object pool người đi bộ hoạt động gần camera (<20 m) — 1 draw call (MultiMesh).
	var near_max := int(Config.CROWD.pool_walkers_max)
	var nmm := MultiMesh.new()
	nmm.transform_format = MultiMesh.TRANSFORM_3D
	nmm.use_colors = true
	nmm.mesh = stand_mesh
	nmm.instance_count = near_max
	for i in near_max:
		nmm.set_instance_color(i, shirt_palette[i % shirt_palette.size()])
		nmm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
		_pool_walkers.append({"pos": Vector3.ZERO, "dir": Vector3(0, 0, 1), "speed": 1.35 + float(i % 3) * 0.2,
			"phase": float(i) * 0.9, "active": false, "axis": 0, "sidewalk": 5.55})
	_near_walkers_mm = MultiMeshInstance3D.new()
	_near_walkers_mm.name = "NearWalkersMM"
	_near_walkers_mm.multimesh = nmm
	_near_walkers_mm.material_override = npc_mat
	_near_walkers_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_near_walkers_mm)

	# 2. MultiMesh người đi bộ trên vỉa hè toàn khu phố (48 người = 1 draw call).
	var sw_max := int(Config.CROWD.sidewalk_walkers_max)
	var step := float(Config.CITY.grid_step)
	var radius := int(Config.CITY.grid_radius)
	var sw_mm := MultiMesh.new()
	sw_mm.transform_format = MultiMesh.TRANSFORM_3D
	sw_mm.use_colors = true
	sw_mm.mesh = stand_mesh
	sw_mm.instance_count = sw_max
	var idx := 0
	for gx in range(-radius, radius):
		for gz in range(-radius, radius):
			var cx := (float(gx) + 0.5) * step
			var cz := (float(gz) + 0.5) * step
			for k in 3:
				if idx >= sw_max:
					break
				var side := -1.0 if (k % 2 == 0) else 1.0
				var along_z := (k < 2)
				var base := Vector3(cx + side * 10.45, 0.19, cz) if along_z else Vector3(cx + side * 5.8, 0.19, cz + side * 10.45)
				var span := 8.2 if along_z else 3.0
				var dir := Vector3(0.0, 0.0, 1.0) if along_z else Vector3(1.0, 0.0, 0.0)
				_sidewalk_walkers.append({"base": base, "dir": dir, "span": span, "speed": 1.1 + float(idx % 4) * 0.18, "phase": float(idx) * 1.13})
				sw_mm.set_instance_color(idx, shirt_palette[(idx + 2) % shirt_palette.size()])
				idx += 1
	_sidewalk_walkers_mm = MultiMeshInstance3D.new()
	_sidewalk_walkers_mm.name = "SidewalkWalkersMM"
	_sidewalk_walkers_mm.multimesh = sw_mm
	_sidewalk_walkers_mm.material_override = npc_mat
	_sidewalk_walkers_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_sidewalk_walkers_mm)

	# 3. MultiMesh khách ngồi quán vỉa hè (ghế nhựa quanh 4 quán nhận đơn & góc phố — 40 người = 1 draw call).
	var seat_max := int(Config.CROWD.seated_patrons_max)
	var seat_mm := MultiMesh.new()
	seat_mm.transform_format = MultiMesh.TRANSFORM_3D
	seat_mm.use_colors = true
	seat_mm.mesh = seat_mesh
	seat_mm.instance_count = seat_max
	var si := 0
	# 16 khách ngồi quanh 4 quán ăn / cà phê (Config.STOPS 0..3), đặt gọn trên vỉa hè.
	for stop_i in 4:
		var sp := Config.stop_frontage(stop_i)
		var side := signf(sp.x - Config.stop_position(stop_i).x)
		for k in 4:
			if si >= seat_max:
				break
			var ox := -side * (0.4 + float(k % 2) * 0.15)
			var oz := -4.0 + float(k / 2) * 8.0
			var pos := Vector3(sp.x + ox, 0.19, sp.z + oz)
			var yaw := -PI * 0.5 + (0.25 if k % 2 == 0 else -0.25)
			_seated_patrons.append({"pos": pos, "yaw": yaw, "phase": float(si) * 0.7})
			seat_mm.set_instance_color(si, shirt_palette[(si + 3) % shirt_palette.size()])
			si += 1
	# 24 khách ngồi quán vỉa hè rải đều tại 12 góc nhà ống (tránh lối hẻm 2,5 m ở cx ± 1.25).
	for gx in range(-radius, radius):
		for gz in range(-radius, radius):
			if si >= seat_max:
				break
			var cx := (float(gx) + 0.5) * step
			var cz := (float(gz) + 0.5) * step
			for pair in 2:
				if si >= seat_max:
					break
				var pos := Vector3(cx + 10.25, 0.19, cz - 4.8 + float(pair) * 1.15)
				var yaw := PI * 0.5 if pair == 0 else PI * 0.35
				_seated_patrons.append({"pos": pos, "yaw": yaw, "phase": float(si) * 0.85})
				seat_mm.set_instance_color(si, shirt_palette[(si + 1) % shirt_palette.size()])
				si += 1
	_seated_patrons_mm = MultiMeshInstance3D.new()
	_seated_patrons_mm.name = "SeatedPatronsMM"
	_seated_patrons_mm.multimesh = seat_mm
	_seated_patrons_mm.material_override = npc_mat
	_seated_patrons_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_seated_patrons_mm)

func _recycle_pool_walker(w: Dictionary, anchor: Vector3) -> void:
	var step := float(Config.CITY.grid_step)
	var radius := int(Config.CITY.grid_radius)
	var near_r := float(Config.CROWD.near_radius)
	var min_r := float(Config.CROWD.spawn_min_radius)
	var lim := Config.world_extent() - 7.5
	var sw_off := 5.55 # giữa vỉa hè (mép đường 4.5 m, mép nhà 6.55 m)
	var axis := _pool_rng.randi_range(0, 1)
	var base_idx := clampi(roundi((anchor.x if axis == 0 else anchor.z) / step), -radius, radius)
	var side := -1.0 if _pool_rng.randi_range(0, 1) == 0 else 1.0
	var sgn := -1.0 if _pool_rng.randi_range(0, 1) == 0 else 1.0
	var road_c := float(base_idx) * step
	var along_c := anchor.z if axis == 0 else anchor.x
	var along := clampf(along_c + _pool_rng.randf_range(-near_r + 2.0, near_r - 2.0), -lim, lim)
	var pos := Vector3(road_c + side * sw_off, 0.19, along) if axis == 0 else Vector3(along, 0.19, road_c + side * sw_off)
	var d := Vector2(pos.x - anchor.x, pos.z - anchor.z)
	if d.length() < min_r:
		var push := Vector2(0.0, sgn) if axis == 0 else Vector2(sgn, 0.0)
		pos.x = clampf(pos.x + push.x * min_r, -lim, lim)
		pos.z = clampf(pos.z + push.y * min_r, -lim, lim)
	elif d.length() > near_r - 0.8:
		var clamped := anchor + Vector3(d.normalized().x, 0.0, d.normalized().y) * (near_r - 1.5)
		pos = Vector3(clampf(clamped.x, -lim, lim), 0.19, clampf(clamped.z, -lim, lim))
	w.pos = pos
	w.dir = Vector3(0.0, 0.0, sgn) if axis == 0 else Vector3(sgn, 0.0, 0.0)
	w.axis = axis
	w.active = true
	_pool_recycles += 1

func _update_crowd(dt: float) -> void:
	var anchor := _camera_anchor()
	var near_r := float(Config.CROWD.near_radius)
	var lim := Config.world_extent() - 7.0
	var zero_xf := Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO)

	if _near_walkers_mm != null:
		var nmm := _near_walkers_mm.multimesh
		for i in _pool_walkers.size():
			var w: Dictionary = _pool_walkers[i]
			if i >= _active_pool_walkers:
				w.active = false
				nmm.set_instance_transform(i, zero_xf)
				continue
			if not bool(w.active):
				_recycle_pool_walker(w, anchor)
			var pos: Vector3 = w.pos
			var dir: Vector3 = w.dir
			pos += dir * float(w.speed) * dt
			if Vector2(pos.x - anchor.x, pos.z - anchor.z).length() > near_r or absf(pos.x) > lim or absf(pos.z) > lim:
				_recycle_pool_walker(w, anchor)
				pos = w.pos
				dir = w.dir
			w.pos = pos
			w.phase = float(w.phase) + dt * 7.2
			var bob := absf(sin(float(w.phase))) * 0.075
			var sway := sin(float(w.phase)) * 0.055
			var yaw := atan2(-dir.x, -dir.z)
			var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.FORWARD, sway)
			nmm.set_instance_transform(i, Transform3D(basis, Vector3(pos.x, pos.y + bob, pos.z)))

	if _sidewalk_walkers_mm != null:
		var sw_mm := _sidewalk_walkers_mm.multimesh
		var sw_vis := sw_mm.visible_instance_count
		for i in sw_vis:
			var sw: Dictionary = _sidewalk_walkers[i]
			var ph := float(sw.phase) + time * float(sw.speed) * 0.35
			var offset := sin(ph) * float(sw.span)
			var move_sgn := 1.0 if cos(ph) >= 0.0 else -1.0
			var dir: Vector3 = (sw.dir as Vector3) * move_sgn
			var base: Vector3 = sw.base
			var pos := base + (sw.dir as Vector3) * offset
			var bob := absf(sin(time * 6.5 + float(sw.phase))) * 0.06
			var basis := Basis(Vector3.UP, atan2(-dir.x, -dir.z))
			sw_mm.set_instance_transform(i, Transform3D(basis, Vector3(pos.x, pos.y + bob, pos.z)))

	if _seated_patrons_mm != null:
		var seat_mm := _seated_patrons_mm.multimesh
		var seat_vis := seat_mm.visible_instance_count
		for i in seat_vis:
			var sp: Dictionary = _seated_patrons[i]
			var pos: Vector3 = sp.pos
			var sway := sin(time * 1.6 + float(sp.phase)) * 0.04
			var basis := Basis(Vector3.UP, float(sp.yaw)) * Basis(Vector3.RIGHT, sway)
			seat_mm.set_instance_transform(i, Transform3D(basis, pos))

## Điều chỉnh lưu lượng xe pool / NPC vỉa hè & bật/tắt đèn xe AI theo khung giờ trong ngày.
func apply_time_of_day(minute: float) -> void:
	var prof := Config.time_of_day_profile(minute)
	_tod_period = str(prof.period)
	_lights_on = bool(prof.lights_on)
	_active_pool_vehicles = clampi(roundi(float(_pool_vehicles.size()) * float(prof.traffic_density)), 2, _pool_vehicles.size())
	_active_pool_walkers = clampi(roundi(float(_pool_walkers.size()) * float(prof.walker_density)), 2, _pool_walkers.size())
	if _sidewalk_walkers_mm != null:
		_sidewalk_walkers_mm.multimesh.visible_instance_count = clampi(roundi(float(_sidewalk_walkers.size()) * float(prof.walker_density)), 6, _sidewalk_walkers.size())
	if _seated_patrons_mm != null:
		_seated_patrons_mm.multimesh.visible_instance_count = clampi(roundi(float(_seated_patrons.size()) * float(prof.seated_density)), 6, _seated_patrons.size())
	if _ai_headlights_mm != null:
		_ai_headlights_mm.visible = _lights_on

func get_density_stats() -> Dictionary:
	return {
		"period": _tod_period,
		"lights_on": _lights_on,
		"route_ai": _ai.size(),
		"pool_vehicles_max": _pool_vehicles.size(),
		"active_pool_vehicles": _active_pool_vehicles,
		"pool_walkers_max": _pool_walkers.size(),
		"active_pool_walkers": _active_pool_walkers,
		"visible_sidewalk_walkers": _sidewalk_walkers_mm.multimesh.visible_instance_count if _sidewalk_walkers_mm != null else 0,
		"visible_seated_patrons": _seated_patrons_mm.multimesh.visible_instance_count if _seated_patrons_mm != null else 0,
		"pool_recycles": _pool_recycles,
	}

