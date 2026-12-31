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
var violations := 0

var _poles: Array[Dictionary] = []
var _bulb_mats: Dictionary = {}
var _ai: Array[Dictionary] = []
var _prev_player := Vector3.ZERO
var _have_prev := false
var _cooldown := 0.0
var _paint_mats: Dictionary = {}
var _street_meshes: Dictionary = {}
var _vehicle_meshes: Dictionary = {}
var _vcol_street_mat: StandardMaterial3D
var _vcol_vehicle_mat: StandardMaterial3D

func _ready() -> void:
	player = get_parent().get_node_or_null("Player") as Node3D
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
	_refresh_signals(true)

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
			if (along_prev - stop_at) * (along_cur - stop_at) <= 0.0 and not is_equal_approx(along_prev, along_cur):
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
	_refresh_signals(false)
	_move_ai(dt)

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
	if GameState.running and GameState.phase == "work" and _have_prev:
		if _cooldown <= 0.0 and absf(float(player.get("speed"))) >= float(Config.TRAFFIC.violation_min_speed):
			var hit := crossing(_prev_player, cur, time)
			if not hit.is_empty() and hit.color == "red":
				_register_violation(cur)
	_prev_player = cur
	_have_prev = true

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
				label.position = Vector3(0, 4.65, 0)
				label.font_size = 40
				label.pixel_size = 0.012
				label.outline_size = 8
				label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				pole.add_child(label)
				_poles.append({"ix": ix, "iz": iz, "axis": axis, "node": pole, "bulbs": bulbs, "label": label, "color": "", "sec": -1})

func _refresh_signals(force: bool) -> void:
	var ppos := player.global_position if player != null and is_instance_valid(player) else Vector3.ZERO
	for p in _poles:
		var st := signal_state(int(p.axis), time + intersection_offset(int(p.ix), int(p.iz)))
		var label: Label3D = p.label
		var node: Node3D = p.node
		var near := Vector2(node.global_position.x - ppos.x, node.global_position.z - ppos.z).length() < 48.0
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
			_build_ai_visual(body, is_car, n + _ai.size())
			var ai := {"node": body, "shape": shape, "wps": wps, "seg": 0, "speed": 0.0, "car": is_car,
				"max": float(Config.TRAFFIC.ai_speed_car if is_car else Config.TRAFFIC.ai_speed_bike)}
			# Rải đều dọc tuyến trước khi add_child để không bao giờ quét collider qua gốc (0,0,0).
			var dist := length * float(n) / float(route.count) + 6.0
			_place_on_route(ai, dist)
			add_child(body)
			_ai.append(ai)

func _build_ai_visual(body: Node3D, is_car: bool, seed_i: int) -> void:
	var palette := [Color("#e11d48"), Color("#0ea5e9"), Color("#f59e0b"), Color("#8b5cf6"), Color("#10b981"), Color("#f8fafc")]
	var col: Color = palette[seed_i % palette.size()]
	var mesh_name := "AiCar" if is_car else "AiBike"
	var veh_mesh := _vehicle_meshes.get(mesh_name, null) as Mesh
	if veh_mesh == null:
		return
	var mi := MeshInstance3D.new()
	mi.name = "VehicleMesh"
	mi.mesh = veh_mesh
	mi.set_surface_override_material(0, _paint_material(col))
	if veh_mesh.get_surface_count() > 1:
		mi.set_surface_override_material(1, _vcol_vehicle_mat)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(mi)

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
			ai.seg = (seg + 1) % wps.size()
			return
		d -= l
		seg = (seg + 1) % wps.size()

func _face(ai: Dictionary, dir: Vector3) -> void:
	(ai.node as Node3D).rotation.y = atan2(-dir.x, -dir.z)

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
		var want := 0.0 if _ai_should_stop(ai, node.global_position, dir) else float(ai.max)
		ai.speed = move_toward(float(ai.speed), want, (6.0 if want == 0.0 else 3.0) * dt)
		node.global_position += dir * minf(float(ai.speed) * dt, to.length())
		_face(ai, dir)
