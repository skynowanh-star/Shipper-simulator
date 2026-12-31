extends Control
## Minimap radar 2D (heading-up): bản đồ xoay theo rotation.y của xe, mũi tên xe luôn hướng lên,
## vẽ lộ trình theo lưới phố kèm mũi tên rẽ tới điểm nhận/giao kế tiếp.

const NavHintScript := preload("res://scripts/nav_hint.gd")
const VIEW_SPAN := 100.0 # mét hiển thị theo chiều ngang của minimap

var player: Node3D
var orders: Node
var _pulse := 0.0
var _card_style: StyleBoxFlat
## Nguồn duy nhất cho chỉ dẫn hướng (nhãn HUD + mũi tên minimap), đã debounce.
var nav = NavHintScript.new()
var _nav_key := -1
var route_valid := true

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(156, 156)
	clip_contents = true
	_card_style = StyleBoxFlat.new()
	_card_style.bg_color = Color(0.05, 0.12, 0.16, 0.92)
	_card_style.border_color = Color(0.20, 0.42, 0.49, 0.95)
	_card_style.set_border_width_all(2)
	_card_style.set_corner_radius_all(12)

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_update_nav(delta)
	_pulse += delta * 4.0
	queue_redraw()

func _update_nav(delta: float) -> void:
	route_valid = true
	var idx: int = int(orders.target_index()) if is_instance_valid(orders) else -1
	if idx < 0 or not is_instance_valid(player):
		nav.reset()
		_nav_key = -1
		return
	var key := idx * 4 + (1 if str(GameState.order.get("stage", "")) == "pickup" else 2)
	if key != _nav_key:
		nav.reset()
		_nav_key = key
	var diff: Vector3 = Config.stop_position(idx) - player.global_position
	var distance := Vector2(diff.x, diff.z).length()
	var goal := Config.stop_position(idx)
	if distance > 11.0:
		var path := Config.road_route_points(player.global_position, goal)
		if Config.active_road_graph != null and path.is_empty():
			route_valid = false
			return
		for point in path:
			if Vector2(point.x - player.global_position.x, point.z - player.global_position.z).length() > 6.0:
				goal = point
				break
	var rel: Vector3 = player.global_transform.basis.inverse() * (goal - player.global_position)
	nav.update(rad_to_deg(atan2(rel.x, -rel.z)), distance, delta)

## Vector offset (mét, trục x/z) từ xe → toạ độ màn hình tương đối tâm, xe hướng lên.
## Forward của xe là (-sin y, -cos y); right là (cos y, -sin y).
static func rotate_offset(dx: float, dz: float, yaw: float) -> Vector2:
	var s := sin(yaw)
	var c := cos(yaw)
	return Vector2(dx * c - dz * s, dx * s + dz * c)

func _yaw() -> float:
	return player.rotation.y if is_instance_valid(player) else 0.0

func _center() -> Vector2:
	return size * 0.5

func _scale_px() -> float:
	return size.x / VIEW_SPAN

func _origin_world() -> Vector3:
	return player.global_position if is_instance_valid(player) else Vector3.ZERO

func _to_map(world_x: float, world_z: float) -> Vector2:
	var o := _origin_world()
	return _center() + rotate_offset(world_x - o.x, world_z - o.z, _yaw()) * _scale_px()

func _road_route_points(from_pos: Vector3, to_pos: Vector3) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for point in Config.road_route_points(from_pos, to_pos):
		pts.append(_to_map(point.x, point.z))
	return pts

func _draw() -> void:
	draw_style_box(_card_style, Rect2(Vector2.ZERO, size))
	var step := float(Config.CITY.grid_step)
	var radius := int(Config.CITY.grid_radius)

	if Config.active_road_graph != null:
		var graph = Config.active_road_graph
		for footprint in graph.footprints:
			var poly := PackedVector2Array()
			for v in footprint:
				poly.append(_to_map(float(v[0]),float(v[1])))
			if poly.size() >= 3:
				draw_colored_polygon(poly, Color(0.12,0.23,0.28,0.85))
		for road in graph.edges:
			var a: Vector3 = graph.positions[int(road.a)]
			var b: Vector3 = graph.positions[int(road.b)]
			draw_line(_to_map(a.x,a.z),_to_map(b.x,b.z),Color(0.24,0.35,0.41,0.95), maxf(1.5,float(road.width_m)*_scale_px()))
	else:
		# Các ô nhà phố (đa giác xoay) + lối hẻm Sài Gòn giữa hai dãy nhà.
		var alley_col := Color(0.18, 0.30, 0.36, 0.9)
		var alley_px := maxf(1.5, 2.5 * _scale_px())
		for gx in range(-radius, radius):
			for gz in range(-radius, radius):
				var x0 := gx * step + 4.8
				var z0 := gz * step + 4.8
				var x1 := (gx + 1) * step - 4.8
				var z1 := (gz + 1) * step - 4.8
				var quad := PackedVector2Array([_to_map(x0, z0), _to_map(x1, z0), _to_map(x1, z1), _to_map(x0, z1)])
				draw_colored_polygon(quad, Color(0.12, 0.23, 0.28, 0.85))
				var mid_x := (gx + 0.5) * step
				draw_line(_to_map(mid_x, z0), _to_map(mid_x, z1), alley_col, alley_px)

		# Lưới đường.
		var road_col := Color(0.24, 0.35, 0.41, 0.95)
		var road_px := maxf(4.0, float(Config.CITY.road_width) * _scale_px())
		for i in range(-radius, radius + 1):
			var c := i * step
			draw_line(_to_map(c, -70.0), _to_map(c, 70.0), road_col, road_px)
			draw_line(_to_map(-70.0, c), _to_map(70.0, c), road_col, road_px)

	# Điểm dừng mờ.
	for i in Config.STOPS.size():
		var sp := Config.stop_position(i)
		var dot_col := Color(0.95, 0.65, 0.20, 0.32) if i < 4 else Color(0.18, 0.78, 0.72, 0.32)
		draw_circle(_to_map(sp.x, sp.z), 2.2, dot_col)

	# Lộ trình & ghim.
	var order := GameState.order
	if GameState.phase == "work" and not order.is_empty():
		var stage := str(order.get("stage", ""))
		var from_idx := int(order.get("from", -1))
		var to_idx := int(order.get("to", -1))
		var pulse_r := 6.2 + sin(_pulse) * 1.8
		if stage == "offer" and from_idx >= 0 and to_idx >= 0:
			var p_from := Config.stop_position(from_idx)
			var p_to := Config.stop_position(to_idx)
			draw_polyline(_road_route_points(p_from, p_to), Color(0.96, 0.73, 0.22, 0.65), 2.4, true)
			_draw_pin(p_from, Color("#f59e0b"), pulse_r)
			_draw_pin(p_to, Color("#14b8a6"), 5.0)
		elif stage == "pickup" and from_idx >= 0 and is_instance_valid(player):
			var p_pickup := Config.stop_position(from_idx)
			if to_idx >= 0:
				var p_drop := Config.stop_position(to_idx)
				draw_polyline(_road_route_points(p_pickup, p_drop), Color(0.15, 0.80, 0.74, 0.38), 2.0, true)
				_draw_pin(p_drop, Color("#2dd4bf"), 3.6, false)
			_draw_active_route(_road_route_points(player.global_position, p_pickup), Color("#fbbf24"))
			_draw_pin(p_pickup, Color("#f59e0b"), pulse_r)
		elif stage == "delivery" and to_idx >= 0 and is_instance_valid(player):
			var p_target := Config.stop_position(to_idx)
			_draw_active_route(_road_route_points(player.global_position, p_target), Color("#2dd4bf"))
			_draw_pin(p_target, Color("#14b8a6"), pulse_r)

	# Dịch vụ ven đường (xăng / sửa xe / phòng trọ).
	for id: String in ["gas", "repair", "room"]:
		var service_world := Config.service_position(id)
		var sv: Array = [service_world.x, service_world.z]
		var sp2 := _to_map(float(sv[0]), float(sv[1]))
		if Rect2(Vector2(6, 6), size - Vector2(12, 12)).has_point(sp2):
			draw_rect(Rect2(sp2 - Vector2(3, 3), Vector2(6, 6)), Color(str(Config.SERVICES[id]["color"])))

	# Mũi tên xe: luôn ở tâm, hướng lên (bản đồ xoay theo xe).
	var p_map := _center()
	var tip := p_map + Vector2(0, -10.5)
	var left_wing := p_map + Vector2(-7.0, 7.0)
	var back_notch := p_map + Vector2(0, 3.0)
	var right_wing := p_map + Vector2(7.0, 7.0)
	draw_circle(p_map, 10.5, Color(0.04, 0.10, 0.14, 0.7))
	draw_colored_polygon(PackedVector2Array([tip, left_wing, back_notch, right_wing]), Color("#ffffff"))
	draw_polyline(PackedVector2Array([tip, left_wing, back_notch, right_wing, tip]), Color("#0ea5e9"), 2.0, true)
	# Mũi tên dẫn hướng tới đích dùng chung bearing đã làm mượt với nhãn HUD.
	if _nav_key >= 0 and route_valid:
		var b := deg_to_rad(float(nav.bearing))
		var dir := Vector2(sin(b), -cos(b))
		var col := Color("#fbbf24") if nav.hint == "uturn" else Color("#7dd3fc")
		_draw_chevron(p_map + dir * 24.0, dir, col)
	# Chỉ báo Bắc nhỏ ở mép để người chơi biết bản đồ đang xoay.
	if Config.active_road_graph != null:
		draw_string(ThemeDB.fallback_font, Vector2(4,size.y-4), "© OSM", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("#d0e5ea"))
	var north := _center() + rotate_offset(0.0, -1.0, _yaw()) * (size.x * 0.5 - 9.0)
	draw_circle(north, 7.0, Color(0.05, 0.12, 0.16, 0.85))
	draw_string(ThemeDB.fallback_font, north + Vector2(-4.0, 4.5), "B", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#fca5a5"))

func _draw_active_route(pts: PackedVector2Array, col: Color) -> void:
	if pts.size() < 2:
		return
	draw_polyline(pts, Color(col.r, col.g, col.b, 0.30), 6.0, true)
	draw_polyline(pts, col, 3.0, true)
	# Mũi tên rẽ ở ngã rẽ kế tiếp (đoạn 1 → 2), và mũi tên tới đích.
	if pts.size() >= 3 and pts[0].distance_to(pts[1]) > 3.0 and pts[1].distance_to(pts[2]) > 6.0:
		_draw_chevron(pts[1], (pts[2] - pts[1]).normalized(), col)
	if pts.size() >= 4 and pts[2].distance_to(pts[3]) > 12.0:
		_draw_chevron(pts[2].lerp(pts[3], 0.5), (pts[3] - pts[2]).normalized(), col)

func _draw_chevron(at: Vector2, dir: Vector2, col: Color) -> void:
	var side := Vector2(-dir.y, dir.x)
	var tip := at + dir * 6.0
	var poly := PackedVector2Array([tip, at - dir * 3.0 + side * 5.0, at - dir * 0.5, at - dir * 3.0 - side * 5.0])
	draw_colored_polygon(poly, Color(0.03, 0.09, 0.12, 0.9))
	draw_polyline(PackedVector2Array([at - dir * 3.0 + side * 4.0, tip, at - dir * 3.0 - side * 4.0]), col.lightened(0.25), 2.4, true)

func _draw_pin(world_pos: Vector3, col: Color, ring_r: float, with_ring: bool = true) -> void:
	var raw := _to_map(world_pos.x, world_pos.z)
	var inner := Rect2(Vector2(8, 8), size - Vector2(16, 16))
	if inner.has_point(raw):
		if with_ring:
			draw_arc(raw, ring_r, 0.0, TAU, 20, Color(col.r, col.g, col.b, 0.72), 1.8, true)
		draw_circle(raw, 4.4, col)
		draw_circle(raw, 1.9, Color.WHITE)
		return
	# Ngoài tầm nhìn: kẹp vào mép và vẽ mũi tên chỉ hướng.
	var c := _center()
	var dir := (raw - c).normalized()
	var edge := c + dir * (minf(size.x, size.y) * 0.5 - 9.0)
	draw_circle(edge, 6.5, Color(0.03, 0.09, 0.12, 0.9))
	draw_circle(edge, 4.2, col)
	_draw_chevron(edge + dir * 1.0, dir, Color.WHITE)
