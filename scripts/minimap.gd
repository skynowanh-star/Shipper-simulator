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
var route_distance := 0.0
var maneuver_distance := 0.0
var upcoming_turn := ""
var upcoming_distance := 0.0
var nav_ready := false
signal destination_chosen(world: Vector3, label: String)
var expanded := false
var zoom := 1.0
var pan_world := Vector2.ZERO
var has_destination := false
var destination := Vector3.ZERO
var destination_label := ""
var _touches: Dictionary = {}
var _initial_touch := Vector2.ZERO
var _dragged := false
var _mouse_down := false
var _refresh_delay := 0.0
var _route_cache: Dictionary = {}
var _last_graph: RefCounted


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(180, 156)
	clip_contents = true
	_card_style = StyleBoxFlat.new()
	_card_style.bg_color = Color("#142a35")
	_card_style.border_color = Color(0.20, 0.42, 0.49, 0.95)
	_card_style.set_border_width_all(2)
	_card_style.set_corner_radius_all(12)
	resized.connect(queue_redraw)

func _process(delta: float) -> void:
	if not is_visible_in_tree() or expanded:
		return
	_pulse += delta * 4.0
	_refresh_delay += delta
	if _refresh_delay < 0.12: return
	if _last_graph != Config.active_road_graph or _route_cache.size() > 32:
		_route_cache.clear()
		_last_graph = Config.active_road_graph
	_update_nav(_refresh_delay)
	_refresh_delay = 0.0
	queue_redraw()

func _update_nav(delta: float) -> void:
	route_valid = true
	nav_ready = false
	route_distance = 0.0
	maneuver_distance = 0.0
	upcoming_turn = ""
	upcoming_distance = 0.0
	var idx: int = int(orders.target_index()) if is_instance_valid(orders) else -1
	var manual := idx < 0 and has_destination and GameState.order.is_empty()
	if (idx < 0 and not manual) or not is_instance_valid(player):
		nav.reset()
		_nav_key = -1
		return
	var key := 100000 if manual else idx * 4 + (1 if str(GameState.order.get("stage", "")) == "pickup" else 2)
	var new_goal := key != _nav_key
	if new_goal:
		nav.reset()
		_nav_key = key
	var target := destination if manual else Config.stop_position(idx)
	var diff: Vector3 = target - player.global_position
	var distance := Vector2(diff.x, diff.z).length()
	var goal := target
	route_distance = distance
	maneuver_distance = distance
	if distance > 5.0:
		var path := _cached_route(player.global_position, goal)
		if Config.active_road_graph != null:
			var edge: Dictionary = Config.active_road_graph.nearest_edge(player.global_position)
			# An off-road snap is not a permission to drive across a building or fence.
			if edge.is_empty() or float(edge.distance) > maxf(7.0,float(edge.edge.width_m)*.5+3.0) or path.size() < 2:
				route_valid = false
				nav.reset()
				_nav_key = -1
				return
		if path.size() >= 2:
			route_distance = 0.0
			for i in range(1,path.size()):
				route_distance += path[i-1].distance_to(path[i])
			# First useful point along the legal route. At a junction use a look-ahead
			# on the outgoing edge, not bearing straight across toward the destination.
			for point in path:
				if Vector2(point.x - player.global_position.x, point.z - player.global_position.z).length() > 6.0:
					goal = point
					break
			maneuver_distance = Vector2(goal.x-player.global_position.x,goal.z-player.global_position.z).length()
			var turn := next_turn(path)
			upcoming_turn = str(turn.get("hint",""))
			upcoming_distance = float(turn.get("distance",0.0))
	var rel: Vector3 = player.global_transform.basis.inverse() * (goal - player.global_position)
	var raw := rad_to_deg(atan2(rel.x,-rel.z))
	if new_goal:
		nav.bearing = raw
		nav.hint = NavHintScript.classify(raw,"")
	nav.update(raw,distance,delta)
	nav_ready = true

# In x/z map coordinates (+x right, +z down), a positive cross product
# corresponds to a right turn when navigating north/up. Ignore tiny snap segments.
static func next_turn(path: PackedVector3Array) -> Dictionary:
	var walked := 0.0
	var last := Vector2.ZERO
	for i in range(1,path.size()):
		var edge := Vector2(path[i].x-path[i-1].x,path[i].z-path[i-1].z)
		var length := edge.length()
		if length < 2.0:
			walked += length
			continue
		var dir := edge/length
		if last != Vector2.ZERO:
			var angle := rad_to_deg(last.angle_to(dir))
			if absf(angle)>34.0:
				return {"hint":"↩ QUAY ĐẦU" if absf(angle)>=145.0 else ("↱ RẼ PHẢI" if angle>0.0 else "↰ RẼ TRÁI"),"distance":walked}
		last = dir
		walked += length
	return {}

func guidance_text() -> String:
	if not route_valid: return "VỀ ĐƯỜNG ĐƯỢC PHÉP"
	if not nav_ready: return "ĐANG TÌM ĐƯỜNG"
	if nav.hint == "straight" and not upcoming_turn.is_empty():
		return "%s SAU %.0f m" % [upcoming_turn,upcoming_distance]
	return nav.label()+" • CÒN %.0f m" % route_distance

func fit_active_route() -> bool:
	var a := player.global_position if is_instance_valid(player) else Vector3.ZERO
	var b := destination
	var idx := int(orders.target_index()) if is_instance_valid(orders) else -1
	if idx >= 0:
		b = Config.stop_position(idx)
	elif not GameState.order.is_empty() and str(GameState.order.get("stage",""))=="offer":
		a = Config.stop_position(int(GameState.order.from))
		b = Config.stop_position(int(GameState.order.to))
	elif not has_destination:
		return false
	var route := _cached_route(a,b)
	if route.size() < 2 or size.x <= 0.0 or size.y <= 0.0: return false
	var extent := Rect2(Vector2(route[0].x,route[0].z),Vector2.ZERO)
	for point in route:
		extent = extent.expand(Vector2(point.x,point.z))
	extent = extent.grow(55.0)
	var fit_scale := minf(size.x/maxf(1.0,extent.size.x),size.y/maxf(1.0,extent.size.y))*.91
	zoom = 1.0
	var baseline := _scale_px()
	zoom = clampf(fit_scale/maxf(.001,baseline),1.0,8.0)
	pan_world = extent.get_center()-_bounds().get_center()
	_clamp_pan()
	queue_redraw()
	return true

func set_destination(world: Vector3, label: String) -> void:
	destination = world
	destination_label = label
	has_destination = true
	_nav_key = -1
	nav_ready = false
	queue_redraw()

func clear_destination() -> void:
	has_destination = false
	destination_label = ""
	_nav_key = -1
	nav_ready = false
	queue_redraw()

# Cache path computation over ~2 m cells, not every drawn frame. Update the first
# point to the precise player pose; computing a fresh graph path occurs on cell change.
func _cached_route(from_pos: Vector3, to_pos: Vector3) -> PackedVector3Array:
	if _last_graph != Config.active_road_graph or _route_cache.size()>48:
		_route_cache.clear()
		_last_graph=Config.active_road_graph
	var key := Vector4i(roundi(from_pos.x / 2.0), roundi(from_pos.z / 2.0), roundi(to_pos.x * 10), roundi(to_pos.z * 10))
	if not _route_cache.has(key):
		_route_cache[key] = Config.road_route_points(from_pos, to_pos)
	var path: PackedVector3Array = _route_cache[key]
	if not path.is_empty():
		path = path.duplicate()
		path[0] = from_pos
	return path

func _bounds() -> Rect2:
	if Config.active_road_graph != null:
		return Config.active_road_graph.bounds
	var extent := Config.world_extent()
	return Rect2(Vector2.ONE * -extent, Vector2.ONE * extent * 2.0)

func zoom_by(factor: float, focus: Vector2 = Vector2(-1, -1)) -> void:
	var origin := _center() if focus.x < 0.0 else focus
	var old_world := _world_at(origin)
	zoom = clampf(zoom * factor, 1.0, 8.0)
	pan_world += old_world - _world_at(origin)
	_clamp_pan()
	queue_redraw()

func recenter() -> void:
	zoom = 1.0
	pan_world = Vector2.ZERO
	queue_redraw()

func _clamp_pan() -> void:
	var half := _bounds().size * 0.5
	pan_world = pan_world.clamp(-half, half)

func _world_at(local: Vector2) -> Vector2:
	var origin := _origin_world()
	return Vector2(origin.x, origin.z) + (local - _center()) / maxf(_scale_px(), 0.001)

func select_near(local: Vector2) -> bool:
	# Manual waypoints don't supersede an ongoing order.
	if not GameState.order.is_empty():
		return false
	var best := 30.0
	var chosen := Vector3.ZERO
	var chosen_label := ""
	for i in Config.delivery_stop_ids():
		var pos := Config.stop_position(i)
		var dist := local.distance_to(_to_map(pos.x, pos.z))
		if dist < best:
			best = dist
			chosen = pos
			chosen_label = Config.stop_name(i)
	for id: String in ["gas", "repair", "room"]:
		var pos := Config.service_position(id)
		var dist := local.distance_to(_to_map(pos.x, pos.z))
		if dist < best:
			best = dist
			chosen = pos
			chosen_label = str(Config.SERVICES[id].get("label", id))
			if GameState.has_method("facility_position"):
				if id == "repair": chosen_label += " / cửa hàng xe"
				elif id == "room": chosen_label += " / ATM"
	if chosen_label.is_empty():
		return false
	set_destination(chosen, chosen_label)
	destination_chosen.emit(chosen, chosen_label)
	return true

func _gui_input(event: InputEvent) -> void:
	if not expanded:
		return
	if event is InputEventScreenTouch:
		# Use native touch first; ignore emulated mouse below.
		if event.pressed and not event.canceled:
			_touches[event.index] = event.position
			if _touches.size() == 1:
				_initial_touch = event.position
				_dragged = false
			else:
				_dragged = true
		elif _touches.has(event.index):
			_touches.erase(event.index)
			if _touches.is_empty() and not _dragged and not event.canceled:
				select_near(event.position)
		accept_event()
	elif event is InputEventScreenDrag and _touches.has(event.index):
		var old: Vector2 = _touches[event.index]
		_touches[event.index] = event.position
		if _touches.size() == 1:
			_dragged = _dragged or event.position.distance_to(_initial_touch) > 8.0
			if _dragged:
				pan_world -= (event.position - old) / maxf(_scale_px(), 0.001)
		elif _touches.size() == 2:
			var other: Vector2
			for id in _touches:
				if id != event.index:
					other = _touches[id]
			var factor: float = event.position.distance_to(other) / maxf(old.distance_to(other), 2.0)
			zoom_by(factor, (old + other) * 0.5)
			pan_world -= (event.position - old) * 0.5 / maxf(_scale_px(), 0.001)
			_dragged = true
		_clamp_pan()
		queue_redraw()
		accept_event()
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_mouse_down = event.pressed
			if event.pressed:
				_initial_touch = event.position
				_dragged = false
			elif not _dragged:
				select_near(event.position)
			accept_event()
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			zoom_by(1.2 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.2, event.position)
			accept_event()
	elif event is InputEventMouseMotion and _mouse_down and event.device != InputEvent.DEVICE_ID_EMULATION:
		_dragged = _dragged or event.position.distance_to(_initial_touch) > 5.0
		if _dragged:
			pan_world -= event.relative / maxf(_scale_px(), 0.001)
			_clamp_pan()
			queue_redraw()
		accept_event()

## Vector offset (mét, trục x/z) từ xe → toạ độ màn hình tương đối tâm, xe hướng lên.
## Forward của xe là (-sin y, -cos y); right là (cos y, -sin y).
static func rotate_offset(dx: float, dz: float, yaw: float) -> Vector2:
	var s := sin(yaw)
	var c := cos(yaw)
	return Vector2(dx * c - dz * s, dx * s + dz * c)

func _yaw() -> float:
	return 0.0 if expanded else (player.rotation.y if is_instance_valid(player) else 0.0)

func _center() -> Vector2:
	return size * 0.5

func _scale_px() -> float:
	if expanded:
		var bounds := _bounds()
		return minf(size.x / maxf(1.0, bounds.size.x), size.y / maxf(1.0, bounds.size.y)) * 0.92 * zoom
	return size.x / VIEW_SPAN

func _origin_world() -> Vector3:
	if expanded:
		var center := _bounds().get_center() + pan_world
		return Vector3(center.x, 0, center.y)
	return player.global_position if is_instance_valid(player) else Vector3.ZERO

func _to_map(world_x: float, world_z: float) -> Vector2:
	var o := _origin_world()
	return _center() + rotate_offset(world_x - o.x, world_z - o.z, _yaw()) * _scale_px()

func _road_route_points(from_pos: Vector3, to_pos: Vector3) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for point in _cached_route(from_pos, to_pos):
		pts.append(_to_map(point.x, point.z))
	return pts

func _draw() -> void:
	draw_style_box(_card_style, Rect2(Vector2.ZERO, size))
	var step := float(Config.CITY.grid_step)
	var radius := int(Config.CITY.grid_radius)

	if Config.active_road_graph != null:
		var graph = Config.active_road_graph
		var radius_m := size.length() / maxf(_scale_px(), 0.001) * 0.5 + 24.0
		var visible_footprints: Array = graph.footprints_near(_origin_world(), radius_m) if graph.has_method("footprints_near") else graph.footprints
		var visible_edges: Array = graph.edges_near(_origin_world(), radius_m) if graph.has_method("edges_near") else graph.edges
		for footprint in visible_footprints:
			var poly := PackedVector2Array()
			for v in footprint:
				poly.append(_to_map(float(v[0]),float(v[1])))
			if poly.size() >= 3:
				draw_colored_polygon(poly, Color("#25404b"))
		for road in visible_edges:
			var a: Vector3 = graph.positions[int(road.a)]
			var b: Vector3 = graph.positions[int(road.b)]
			var aa := _to_map(a.x,a.z)
			var bb := _to_map(b.x,b.z)
			var road_px := maxf(1.25,float(road.width_m)*_scale_px())
			draw_line(aa,bb,Color("#15232d"),road_px+1.2,true)
			draw_line(aa,bb,Color("#8c9ca6") if road.width_m>=8.0 else Color("#657c87"),road_px,true)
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
	for i in Config.delivery_stop_ids():
		var sp := Config.stop_position(i)
		var dot_col := Color(0.95, 0.65, 0.20, 0.32) if Config.stop_kind(i)=="pickup" else Color(0.18, 0.78, 0.72, 0.32)
		var stop_px := _to_map(sp.x, sp.z)
		draw_circle(stop_px, 3.0 if expanded else 2.2, dot_col.lightened(0.25) if expanded else dot_col)
		if expanded and zoom >= 3.0 and Rect2(Vector2(8, 8), size - Vector2(16, 16)).has_point(stop_px):
			draw_string(ThemeDB.fallback_font, stop_px + Vector2(6, -5), Config.stop_name(i), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("#d0e5ea"))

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
			var offered := _road_route_points(p_from, p_to)
			if offered.size() >= 2: draw_polyline(offered, Color(0.96, 0.73, 0.22, 0.65), 2.4, true)
			_draw_pin(p_from, Color("#f59e0b"), pulse_r)
			_draw_pin(p_to, Color("#14b8a6"), 5.0)
		elif stage == "pickup" and from_idx >= 0 and is_instance_valid(player):
			var p_pickup := Config.stop_position(from_idx)
			if to_idx >= 0:
				var p_drop := Config.stop_position(to_idx)
				var planned := _road_route_points(p_pickup, p_drop)
				if planned.size() >= 2: draw_polyline(planned, Color(0.15, 0.80, 0.74, 0.38), 2.0, true)
				_draw_pin(p_drop, Color("#2dd4bf"), 3.6, false)
			_draw_active_route(_road_route_points(player.global_position, p_pickup), Color("#fbbf24"))
			_draw_pin(p_pickup, Color("#f59e0b"), pulse_r)
		elif stage == "delivery" and to_idx >= 0 and is_instance_valid(player):
			var p_target := Config.stop_position(to_idx)
			_draw_active_route(_road_route_points(player.global_position, p_target), Color("#2dd4bf"))
			_draw_pin(p_target, Color("#14b8a6"), pulse_r)

	if has_destination and order.is_empty() and is_instance_valid(player):
		_draw_active_route(_road_route_points(player.global_position, destination), Color("#7dd3fc"))
		_draw_pin(destination, Color("#38bdf8"), 8.0)
	# Dịch vụ ven đường (xăng / sửa xe / phòng trọ).
	for id: String in ["gas", "repair", "room"]:
		var service_world := Config.service_position(id)
		var sv: Array = [service_world.x, service_world.z]
		var sp2 := _to_map(float(sv[0]), float(sv[1]))
		if Rect2(Vector2(6, 6), size - Vector2(12, 12)).has_point(sp2):
			draw_rect(Rect2(sp2 - Vector2(4, 4), Vector2(8, 8)) if expanded else Rect2(sp2 - Vector2(3, 3), Vector2(6, 6)), Color(str(Config.SERVICES[id]["color"])))
			if expanded:
				var label: String = {"gas":"Xăng", "repair":"Sửa xe", "room":"Trọ"}[id]
				if GameState.has_method("facility_position"):
					if id == "repair": label = "Sửa xe / XE"
					elif id == "room": label = "Trọ / ATM"
				draw_string(ThemeDB.fallback_font, sp2 + Vector2(7, -5), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("#e4f4f5"))

	# Mũi tên xe: luôn ở tâm, hướng lên (bản đồ xoay theo xe).
	var p_map := _to_map(player.global_position.x, player.global_position.z) if expanded and is_instance_valid(player) else _center()
	var player_yaw := -player.rotation.y if expanded and is_instance_valid(player) else 0.0
	var tip := p_map + Vector2(0, -10.5).rotated(player_yaw)
	var left_wing := p_map + Vector2(-7.0, 7.0).rotated(player_yaw)
	var back_notch := p_map + Vector2(0, 3.0).rotated(player_yaw)
	var right_wing := p_map + Vector2(7.0, 7.0).rotated(player_yaw)
	draw_circle(p_map, 10.5, Color(0.04, 0.10, 0.14, 0.7))
	draw_colored_polygon(PackedVector2Array([tip, left_wing, back_notch, right_wing]), Color("#ffffff"))
	draw_polyline(PackedVector2Array([tip, left_wing, back_notch, right_wing, tip]), Color("#0ea5e9"), 2.0, true)
	# Mũi tên dẫn hướng tới đích dùng chung bearing đã làm mượt với nhãn HUD.
	if not expanded and _nav_key >= 0 and route_valid and nav_ready:
		var b := deg_to_rad(float(nav.bearing))
		var dir := Vector2(sin(b), -cos(b))
		var col := Color("#fbbf24") if nav.hint == "uturn" else Color("#7dd3fc")
		_draw_chevron(p_map + dir * 24.0, dir, col)
	# Chỉ báo Bắc nhỏ ở mép để người chơi biết bản đồ đang xoay.
	if Config.active_road_graph != null:
		draw_string(ThemeDB.fallback_font, Vector2(4,size.y-4), "© OSM", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("#d0e5ea"))
	var north := _center() + rotate_offset(0.0, -1.0, _yaw()) * (minf(size.x, size.y) * 0.5 - 9.0)
	draw_circle(north, 7.0, Color(0.05, 0.12, 0.16, 0.85))
	draw_string(ThemeDB.fallback_font, north + Vector2(-4.0, 4.5), "B", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#fca5a5"))

func _draw_active_route(pts: PackedVector2Array, col: Color) -> void:
	if not expanded and not route_valid: return
	if pts.size() < 2:
		return
	draw_polyline(pts, Color("#101b23"), 8.0 if expanded else 6.0, true)
	draw_polyline(pts, col, 4.5 if expanded else 3.0, true)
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
	# In the overview a panned-away pin must not falsely point to the player.
	if expanded: return
	# Ngoài tầm nhìn: kẹp vào mép và vẽ mũi tên chỉ hướng.
	var c := _center()
	var dir := (raw - c).normalized()
	var edge := c + dir * (minf(size.x, size.y) * 0.5 - 9.0)
	draw_circle(edge, 6.5, Color(0.03, 0.09, 0.12, 0.9))
	draw_circle(edge, 4.2, col)
	_draw_chevron(edge + dir * 1.0, dir, Color.WHITE)
