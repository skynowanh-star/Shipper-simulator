extends Control
## Minimap radar 2D vẽ đường phố Sài Gòn, vị trí xe, điểm nhận/giao và lộ trình chỉ đường theo lưới phố.

var player: Node3D
var orders: Node
var _pulse := 0.0
var _card_style: StyleBoxFlat

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(156, 156)
	_card_style = StyleBoxFlat.new()
	_card_style.bg_color = Color(0.05, 0.12, 0.16, 0.92)
	_card_style.border_color = Color(0.20, 0.42, 0.49, 0.95)
	_card_style.set_border_width_all(2)
	_card_style.set_corner_radius_all(12)

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_pulse += delta * 4.0
	queue_redraw()

func _to_map(world_x: float, world_z: float, pad: float, inner: Vector2) -> Vector2:
	var span := 148.0
	var nx := clampf((world_x + span * 0.5) / span, 0.0, 1.0)
	var nz := clampf((world_z + span * 0.5) / span, 0.0, 1.0)
	return Vector2(pad + nx * inner.x, pad + nz * inner.y)

func _road_route_points(from_pos: Vector3, to_pos: Vector3, pad: float, inner: Vector2) -> PackedVector2Array:
	var step := float(Config.CITY.grid_step)
	var max_c := step * float(Config.CITY.grid_radius)
	var snap_x := clampf(roundf(from_pos.x / step) * step, -max_c, max_c)
	var snap_z := clampf(roundf(from_pos.z / step) * step, -max_c, max_c)
	var pts := PackedVector2Array()
	pts.append(_to_map(from_pos.x, from_pos.z, pad, inner))
	if absf(from_pos.x - snap_x) <= absf(from_pos.z - snap_z):
		pts.append(_to_map(snap_x, from_pos.z, pad, inner))
		pts.append(_to_map(snap_x, to_pos.z, pad, inner))
	else:
		pts.append(_to_map(from_pos.x, snap_z, pad, inner))
		pts.append(_to_map(to_pos.x, snap_z, pad, inner))
	pts.append(_to_map(to_pos.x, to_pos.z, pad, inner))
	return pts

func _draw() -> void:
	draw_style_box(_card_style, Rect2(Vector2.ZERO, size))
	var pad := 11.0
	var inner := Vector2(maxf(40.0, size.x - pad * 2.0), maxf(40.0, size.y - pad * 2.0))
	var step := float(Config.CITY.grid_step)
	var radius := int(Config.CITY.grid_radius)

	# Vẽ các ô nhà phố nền chìm.
	for gx in range(-radius, radius):
		for gz in range(-radius, radius):
			var c_min := _to_map(gx * step + 4.8, gz * step + 4.8, pad, inner)
			var c_max := _to_map((gx + 1) * step - 4.8, (gz + 1) * step - 4.8, pad, inner)
			draw_rect(Rect2(c_min, c_max - c_min), Color(0.12, 0.23, 0.28, 0.85), true)

	# Vẽ mạng lưới đường phố 5x5.
	var road_col := Color(0.24, 0.35, 0.41, 0.95)
	var road_px := maxf(4.5, inner.x * (float(Config.CITY.road_width) / 148.0))
	for i in range(-radius, radius + 1):
		var c := i * step
		var v_a := _to_map(c, -70.0, pad, inner)
		var v_b := _to_map(c, 70.0, pad, inner)
		draw_line(v_a, v_b, road_col, road_px)
		var h_a := _to_map(-70.0, c, pad, inner)
		var h_b := _to_map(70.0, c, pad, inner)
		draw_line(h_a, h_b, road_col, road_px)

	# Các điểm dừng phụ (mờ nhẹ để định vị).
	for i in Config.STOPS.size():
		var sp := Config.stop_position(i)
		var mp := _to_map(sp.x, sp.z, pad, inner)
		var dot_col := Color(0.95, 0.65, 0.20, 0.32) if i < 4 else Color(0.18, 0.78, 0.72, 0.32)
		draw_circle(mp, 2.2, dot_col)

	# Lộ trình chỉ đường & ghim điểm nhận / điểm giao.
	var order := GameState.order
	if GameState.phase == "work" and not order.is_empty():
		var stage := str(order.get("stage", ""))
		var from_idx := int(order.get("from", -1))
		var to_idx := int(order.get("to", -1))
		var pulse_r := 6.2 + sin(_pulse) * 1.8

		if stage == "offer" and from_idx >= 0 and to_idx >= 0:
			var p_from := Config.stop_position(from_idx)
			var p_to := Config.stop_position(to_idx)
			var preview := _road_route_points(p_from, p_to, pad, inner)
			draw_polyline(preview, Color(0.96, 0.73, 0.22, 0.65), 2.4, true)
			_draw_pin(_to_map(p_from.x, p_from.z, pad, inner), Color("#f59e0b"), pulse_r)
			_draw_pin(_to_map(p_to.x, p_to.z, pad, inner), Color("#14b8a6"), 5.0)
		elif stage == "pickup" and from_idx >= 0 and is_instance_valid(player):
			var p_pickup := Config.stop_position(from_idx)
			if to_idx >= 0:
				var p_drop := Config.stop_position(to_idx)
				var next_leg := _road_route_points(p_pickup, p_drop, pad, inner)
				draw_polyline(next_leg, Color(0.15, 0.80, 0.74, 0.38), 2.0, true)
				draw_circle(_to_map(p_drop.x, p_drop.z, pad, inner), 3.6, Color("#2dd4bf"))
			var active_pts := _road_route_points(player.global_position, p_pickup, pad, inner)
			_draw_active_route(active_pts, Color("#fbbf24"))
			_draw_pin(_to_map(p_pickup.x, p_pickup.z, pad, inner), Color("#f59e0b"), pulse_r)
		elif stage == "delivery" and to_idx >= 0 and is_instance_valid(player):
			var p_target := Config.stop_position(to_idx)
			var active_pts := _road_route_points(player.global_position, p_target, pad, inner)
			_draw_active_route(active_pts, Color("#2dd4bf"))
			_draw_pin(_to_map(p_target.x, p_target.z, pad, inner), Color("#14b8a6"), pulse_r)

	# Mũi tên vị trí và hướng đầu xe người chơi.
	if is_instance_valid(player):
		var p_map := _to_map(player.global_position.x, player.global_position.z, pad, inner)
		var fwd3 := -player.global_transform.basis.z
		var dir2 := Vector2(fwd3.x, fwd3.z)
		if dir2.length_squared() < 0.001:
			dir2 = Vector2.UP
		else:
			dir2 = dir2.normalized()
		var side := Vector2(-dir2.y, dir2.x)
		var tip := p_map + dir2 * 7.2
		var left_wing := p_map - dir2 * 4.8 - side * 4.6
		var back_notch := p_map - dir2 * 2.4
		var right_wing := p_map - dir2 * 4.8 + side * 4.6
		var arrow := PackedVector2Array([tip, left_wing, back_notch, right_wing])
		draw_circle(p_map, 7.8, Color(0.04, 0.10, 0.14, 0.65))
		draw_colored_polygon(arrow, Color("#ffffff"))
		var outline := PackedVector2Array([tip, left_wing, back_notch, right_wing, tip])
		draw_polyline(outline, Color("#0ea5e9"), 1.5, true)

func _draw_active_route(pts: PackedVector2Array, col: Color) -> void:
	if pts.size() < 2:
		return
	draw_polyline(pts, Color(col.r, col.g, col.b, 0.28), 5.4, true)
	draw_polyline(pts, col, 2.8, true)

func _draw_pin(pos: Vector2, col: Color, ring_r: float) -> void:
	draw_arc(pos, ring_r, 0.0, TAU, 20, Color(col.r, col.g, col.b, 0.72), 1.8, true)
	draw_circle(pos, 4.4, col)
	draw_circle(pos, 1.9, Color.WHITE)
