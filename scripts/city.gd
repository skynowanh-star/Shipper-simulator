extends "res://scripts/zone.gd"
## Thành phố Sài Gòn low-poly procedural: dùng MultiMesh cho vạch đường/prop lặp và chia sẻ Mesh/Material.

var _materials: Dictionary = {}
var _meshes: Dictionary = {}
var _road_material: StandardMaterial3D
var _stop_entries: Array[Dictionary] = []

func get_extent() -> float:
	return Config.world_extent()

func get_stop_positions() -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in Config.STOPS.size():
		out.append(Config.stop_position(i))
	return out

func has_traffic() -> bool:
	return true

func _build_zone() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	var step := float(Config.CITY.grid_step)
	var radius := int(Config.CITY.grid_radius)
	var road_w := float(Config.CITY.road_width)
	extent = step * radius + 8.0
	var span := extent * 2.0

	# Nền đất và mặt nhựa đường chính (giữ mặt phẳng va chạm tại y <= 0).
	_box("Ground", Vector3(0.0, -0.5, 0.0), Vector3(span + 24.0, 1.0, span + 24.0), Color("#7d8c7c"), true)
	_road_material = _mat(Color("#39424c"), 0.88)
	_box_with_mat("AsphaltBase", Vector3(0.0, 0.01, 0.0), Vector3(span, 0.02, span), _road_material)

	for i in range(-radius, radius + 1):
		var coord := i * step
		_box_with_mat("RoadNS", Vector3(coord, 0.018, 0.0), Vector3(road_w, 0.024, span), _road_material)
		_box_with_mat("RoadEW", Vector3(0.0, 0.020, coord), Vector3(span, 0.026, road_w), _road_material)

	_build_road_markings(step, radius, road_w)

	# Các ô phố: vỉa hè, dãy nhà ống Sài Gòn, mái hiên, ban công, bồn nước, cây xanh & đèn đường.
	var facade_palette := [
		Color("#f3c995"), Color("#9fd0c4"), Color("#e9dfbe"),
		Color("#e5a596"), Color("#b8cbe0"), Color("#f0b887"), Color("#c8d7b8")
	]
	var awning_palette := [
		Color("#167c70"), Color("#d9653b"), Color("#2c6fb2"), Color("#d48b28"), Color("#b84444")
	]

	for gx in range(-radius, radius):
		for gz in range(-radius, radius):
			var center := Vector3((gx + 0.5) * step, 0.0, (gz + 0.5) * step)
			_build_city_block(center, gx, gz, rng, facade_palette, awning_palette)

	# Rào chắn biên bản đồ cao 2,4 m (xe không lọt ra ngoài) + vạch cảnh báo + biển "HẾT ĐƯỜNG" cuối mỗi tuyến phố.
	for sign_value in [-1, 1]:
		_box("Edge", Vector3(sign_value * extent, 1.2, 0.0), Vector3(0.7, 2.4, span), Color("#cbd2c9"), true)
		_box("Edge", Vector3(0.0, 1.2, sign_value * extent), Vector3(span, 2.4, 0.7), Color("#cbd2c9"), true)
		_box("EdgeStripe", Vector3(sign_value * extent, 1.9, 0.0), Vector3(0.78, 0.36, span), Color("#e08a2e"))
		_box("EdgeStripe", Vector3(0.0, 1.9, sign_value * extent), Vector3(span, 0.36, 0.78), Color("#e08a2e"))
	_build_edge_warnings(step, radius, extent)

	# 8 điểm nhận / giao hàng: vùng sơn mặt đường rõ nét + quầy/biển hiệu bên lề vỉa hè (không cản đường).
	for i in Config.STOPS.size():
		_build_stop_zone(i, radius)

## Cuối mỗi đường lưới: dải chéo vàng-đen, 2 trụ, biển cảnh báo (Label3D) để người chơi biết hết vùng chơi.
func _build_edge_warnings(step: float, radius: int, extent: float) -> void:
	var road_w := float(Config.CITY.road_width)
	var inner := extent - 0.7
	for i in range(-radius, radius + 1):
		var c := i * step
		for side: int in [-1, 1]:
			for axis: int in [0, 1]:
				# axis 0: đường chạy dọc Z kết thúc ở z = ±inner; axis 1: dọc X.
				var pos := Vector3(c, 0.0, side * inner) if axis == 0 else Vector3(side * inner, 0.0, c)
				var across := Vector3(1, 0, 0) if axis == 0 else Vector3(0, 0, 1)
				var inward := -float(side) * (Vector3(0, 0, 1) if axis == 0 else Vector3(1, 0, 0))
				for k in range(-2, 3):
					var tone := Color("#facc15") if k % 2 == 0 else Color("#1f2937")
					_box_unshaded("EdgeHazard", pos + across * (k * road_w / 5.0) + Vector3(0, 0.05, 0) + inward * 0.5, Vector3(road_w / 5.0 if axis == 0 else 0.9, 0.05, 0.9 if axis == 0 else road_w / 5.0), tone)
				for post_side: float in [-1.0, 1.0]:
					_box("EdgePost", pos + across * post_side * (road_w * 0.5 + 0.4) + inward * 1.2 + Vector3(0, 1.1, 0), Vector3(0.18, 2.2, 0.18), Color("#334155"))
				var board_pos := pos + inward * 1.2 + Vector3(0, 2.6, 0)
				_box_unshaded("EdgeSignBoard", board_pos, Vector3(road_w * 0.8, 0.9, 0.12) if axis == 0 else Vector3(0.12, 0.9, road_w * 0.8), Color("#dc2626"))
				var label := Label3D.new()
				label.name = "EdgeWarning"
				label.text = "⚠ HẾT ĐƯỜNG\nKHÔNG ĐƯỢC VÀO"
				label.font_size = 30
				label.pixel_size = 0.012
				label.outline_size = 6
				label.modulate = Color("#fff7ed")
				label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				label.position = board_pos + inward * 0.2
				add_child(label)

func set_rain_wetness(is_raining: bool) -> void:
	if _road_material != null:
		_road_material.roughness = 0.34 if is_raining else 0.88
		_road_material.albedo_color = Color("#2b343e") if is_raining else Color("#39424c")

func _build_road_markings(step: float, radius: int, road_w: float) -> void:
	var transforms: Array[Transform3D] = []
	var half_road := road_w * 0.5
	# Vạch đứt tim đường giữa các ngã tư.
	for line_i in range(-radius, radius + 1):
		var line_coord := line_i * step
		for seg_i in range(-radius, radius):
			var seg_center := (seg_i + 0.5) * step
			for d: float in [-6.5, -2.2, 2.2, 6.5]:
				transforms.append(Transform3D(Basis.from_scale(Vector3(0.24, 0.02, 2.2)), Vector3(line_coord, 0.036, seg_center + d)))
				transforms.append(Transform3D(Basis.from_scale(Vector3(2.2, 0.02, 0.24)), Vector3(seg_center + d, 0.036, line_coord)))
	# Vạch qua đường (zebra) ở các ngã tư chính.
	for ix in range(-radius, radius + 1):
		for iz in range(-radius, radius + 1):
			var inter := Vector3(ix * step, 0.036, iz * step)
			for s: float in [-2.6, -1.3, 0.0, 1.3, 2.6]:
				for dir_sign: float in [-1.0, 1.0]:
					var offset: float = dir_sign * (half_road + 1.35)
					if absf(inter.z + offset) < step * radius + 4.0:
						transforms.append(Transform3D(Basis.from_scale(Vector3(0.55, 0.02, 2.1)), inter + Vector3(s, 0.0, offset)))
					if absf(inter.x + offset) < step * radius + 4.0:
						transforms.append(Transform3D(Basis.from_scale(Vector3(2.1, 0.02, 0.55)), inter + Vector3(offset, 0.0, s)))

	var dash_mat := _mat(Color("#ece5cf"), 0.92)
	var dash_mesh := BoxMesh.new()
	dash_mesh.size = Vector3.ONE
	dash_mesh.material = dash_mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = dash_mesh
	mm.instance_count = transforms.size()
	for idx in transforms.size():
		mm.set_instance_transform(idx, transforms[idx])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "RoadMarkings"
	mmi.multimesh = mm
	mmi.material_override = dash_mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)

func _build_city_block(center: Vector3, gx: int, gz: int, rng: RandomNumberGenerator, facades: Array, awnings: Array) -> void:
	# Bó vỉa và lát gạch vỉa hè (22.6m nằm gọn trong khoảng 23.0m giữa hai mép đường).
	_box("Sidewalk", center + Vector3(0.0, 0.09, 0.0), Vector3(22.5, 0.18, 22.5), Color("#bfbba9"))
	_box("SidewalkTile", center + Vector3(0.0, 0.185, 0.0), Vector3(21.4, 0.03, 21.4), Color("#dcd6c3"))
	# Lối hẻm nhỏ lát gạch giữa hai dãy nhà ống.
	_box("AlleyFloor", center + Vector3(0.0, 0.195, 0.0), Vector3(2.4, 0.03, 21.0), Color("#b4afa0"))

	# Khối va chạm gộp gọn cho mỗi dãy nhà (giảm số StaticBody3D nhưng giữ va chạm chuẩn xác).
	for row_side: int in [-1, 1]:
		var row_x: float = center.x + row_side * 5.35
		_collider_only(Vector3(row_x, 5.0, center.z), Vector3(8.2, 10.0, 18.2))
		# 3 căn nhà ống Sài Gòn mỗi mặt phố.
		for slot: int in [-1, 0, 1]:
			var lot_z: float = center.z + slot * 5.95
			var h := float(rng.randi_range(6, 11)) + rng.randf_range(-0.3, 0.4)
			var w := 5.75
			var d := 7.9
			var facade: Color = facades[rng.randi_range(0, facades.size() - 1)]
			var awning_col: Color = awnings[rng.randi_range(0, awnings.size() - 1)]
			var house_pos := Vector3(row_x, h * 0.5 + 0.19, lot_z)
			_box("Townhouse", house_pos, Vector3(d, h, w), facade)
			_box("Roof", house_pos + Vector3(0.0, h * 0.5 + 0.18, 0.0), Vector3(d + 0.35, 0.36, w + 0.25), Color("#756860"))

			# Mặt tiền hướng ra đường lớn (row_side = -1 hướng -X, row_side = +1 hướng +X).
			var front_x: float = row_x + row_side * (d * 0.5 + 0.04)
			_box("ShopDoor", Vector3(front_x, 1.45, lot_z), Vector3(0.12, 2.45, 3.3), Color("#2c3c46"))
			_box("Signboard", Vector3(front_x + row_side * 0.05, 3.05, lot_z), Vector3(0.16, 0.68, 4.4), awning_col.darkened(0.12))
			_box("Awning", Vector3(front_x + row_side * 0.85, 2.62, lot_z), Vector3(1.75, 0.14, 4.9), awning_col)

			# Ban công & cửa sổ tầng lầu.
			if h >= 6.5:
				_box("Balcony", Vector3(front_x + row_side * 0.45, 4.55, lot_z), Vector3(0.95, 0.16, 4.3), Color("#d9d4c7"))
				_box("Railing", Vector3(front_x + row_side * 0.86, 4.98, lot_z), Vector3(0.1, 0.72, 4.3), Color("#46555f"))
				var win_col := Color("#ffe39f") if rng.randf() < 0.45 else Color("#4a6675")
				_box("Window", Vector3(front_x, 5.45, lot_z), Vector3(0.1, 1.35, 2.2), win_col)
			if h >= 9.2:
				var win_top := Color("#ffe39f") if rng.randf() < 0.35 else Color("#425c6b")
				_box("WindowTop", Vector3(front_x, 8.1, lot_z), Vector3(0.1, 1.25, 2.2), win_top)

			# Bồn nước sân thượng đặc trưng nhà phố Sài Gòn.
			if rng.randf() < 0.45:
				_water_tank(Vector3(row_x - row_side * 1.1, h + 0.55, lot_z + rng.randf_range(-1.2, 1.2)))

	# Cây xanh 2 góc vỉa hè + cột đèn đường & đèn giao thông tại góc ngã tư.
	_tree(center + Vector3(-9.3, 0.19, -9.3))
	_tree(center + Vector3(9.3, 0.19, 9.3))
	_street_lamp(center + Vector3(-9.8, 0.19, 9.8), 1.0)
	# Đèn giao thông thật do traffic.gd dựng tại các ngã tư (có đếm giờ).

func _build_stop_zone(index: int, radius: int) -> void:
	var is_pickup := index < 4
	var p := Config.stop_position(index)
	var main_col := Color("#f59e0b") if is_pickup else Color("#14b8a6")
	var inner_col := Color("#fef3c7") if is_pickup else Color("#ccfbf1")

	# Đế điểm dừng mỏng sát mặt đường (không gây cản trở xe).
	_box_unshaded("StopPad", p + Vector3(0.0, 0.038, 0.0), Vector3(4.4, 0.025, 4.4), main_col)
	_box_unshaded("StopPadCore", p + Vector3(0.0, 0.044, 0.0), Vector3(2.8, 0.02, 2.8), inner_col)

	# Quầy/bảng hiệu đặt gọn trên góc vỉa hè gần nhất để dễ nhận diện từ xa.
	var grid: Array = Config.STOPS[index]["grid"]
	var side_x := -6.1 if int(grid[0]) >= radius else 6.1
	var side_z := -6.1 if int(grid[1]) >= radius else 6.1
	var kiosk_pos := p + Vector3(side_x, 0.19, side_z)
	_box("StopKioskPost", kiosk_pos + Vector3(0.0, 1.15, 0.0), Vector3(0.22, 2.3, 0.22), Color("#334155"))
	_box_unshaded("StopKioskBoard", kiosk_pos + Vector3(0.0, 2.35, 0.0), Vector3(1.55, 0.72, 0.24), main_col)

	var label := Label3D.new()
	label.name = "StopLabel_%d" % index
	label.text = ("%s\n%s" % ["QUÁN" if is_pickup else "ĐIỂM GIAO", Config.STOPS[index].name])
	label.position = p + Vector3(0.0, 2.75, 0.0)
	label.font_size = 36
	label.pixel_size = 0.0135
	label.width = 440.0
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var base_mod := Color("#fff7ed") if is_pickup else Color("#ecfeff")
	label.modulate = base_mod
	label.outline_modulate = Color("#1c2833")
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.outline_size = 8
	add_child(label)
	_stop_entries.append({
		"index": index,
		"pos": p,
		"label": label,
		"base_color": base_mod,
	})

static func compute_label_lod(stop_pos: Vector3, label_world_pos: Vector3, player_pos: Vector3, camera_pos: Vector3, is_primary_marker: bool) -> Dictionary:
	var bike_dist := Vector2(stop_pos.x - player_pos.x, stop_pos.z - player_pos.z).length()
	var cam_dist := camera_pos.distance_to(label_world_pos)
	var hide_near_bike := 7.2
	var shrink_start_bike := 18.5
	var hide_near_cam := 8.8
	var max_far_bike := 165.0 if is_primary_marker else 64.0
	var fade_far_start := 132.0 if is_primary_marker else 48.0
	if bike_dist <= hide_near_bike or cam_dist <= hide_near_cam or bike_dist >= max_far_bike:
		return {"visible": false, "scale": 0.35, "alpha": 0.0}
	var near_t := clampf((bike_dist - hide_near_bike) / (shrink_start_bike - hide_near_bike), 0.0, 1.0)
	var near_smooth := near_t * near_t * (3.0 - 2.0 * near_t)
	var far_t := 1.0 - clampf((bike_dist - fade_far_start) / maxf(1.0, max_far_bike - fade_far_start), 0.0, 1.0)
	var far_smooth := far_t * far_t * (3.0 - 2.0 * far_t)
	# Clamp world scale proportionally to camera distance so screen angular size never balloons near the camera.
	var ref_dist := 26.0 if is_primary_marker else 28.0
	var max_scale := 1.06 if is_primary_marker else 0.96
	var dist_scale := clampf(cam_dist / ref_dist, 0.34, max_scale)
	var final_scale := dist_scale * lerpf(0.42, 1.0, near_smooth)
	var alpha := clampf(near_smooth * far_smooth, 0.0, 1.0)
	return {"visible": alpha > 0.03, "scale": final_scale, "alpha": alpha}

func update_stop_labels(player_pos: Vector3, camera_pos: Vector3, active_target: int) -> void:
	for entry: Dictionary in _stop_entries:
		var lbl: Label3D = entry["label"]
		if not is_instance_valid(lbl):
			continue
		var idx := int(entry["index"])
		# TargetMarker renders the active stop's highlighted badge; avoid stacking two 3D labels on the same spot.
		if idx == active_target:
			lbl.visible = false
			continue
		var stop_pos: Vector3 = entry["pos"]
		var lod := compute_label_lod(stop_pos, lbl.global_position, player_pos, camera_pos, false)
		lbl.visible = bool(lod["visible"])
		if lbl.visible:
			lbl.scale = Vector3.ONE * float(lod["scale"])
			var base_col: Color = entry["base_color"]
			var a := float(lod["alpha"])
			lbl.modulate = Color(base_col.r, base_col.g, base_col.b, a)
			lbl.outline_modulate = Color(0.11, 0.16, 0.20, a)

func _water_tank(pos: Vector3) -> void:
	_box("TankStand", pos + Vector3(0.0, 0.12, 0.0), Vector3(1.1, 0.24, 0.8), Color("#475569"))
	var key := "water_tank_cyl"
	if not _meshes.has(key):
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.42
		cyl.bottom_radius = 0.42
		cyl.height = 1.25
		cyl.radial_segments = 10
		cyl.rings = 1
		cyl.material = _mat(Color("#cbd5e1"), 0.35)
		_meshes[key] = cyl
	var inst := MeshInstance3D.new()
	inst.mesh = _meshes[key]
	inst.position = pos + Vector3(0.0, 0.62, 0.0)
	inst.rotation.z = PI * 0.5
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(inst)

func _tree(pos: Vector3) -> void:
	_box("TreePlanter", pos + Vector3(0.0, 0.14, 0.0), Vector3(1.5, 0.28, 1.5), Color("#8c877a"))
	if not _meshes.has("tree_trunk"):
		var trunk := CylinderMesh.new()
		trunk.radial_segments = 7
		trunk.rings = 1
		trunk.top_radius = 0.18
		trunk.bottom_radius = 0.26
		trunk.height = 2.3
		trunk.material = _mat(Color("#7c5e42"))
		_meshes["tree_trunk"] = trunk
	if not _meshes.has("tree_crown_low"):
		var low := SphereMesh.new()
		low.radius = 1.35
		low.height = 2.1
		low.radial_segments = 9
		low.rings = 5
		low.material = _mat(Color("#478f5b"))
		_meshes["tree_crown_low"] = low
	if not _meshes.has("tree_crown_top"):
		var top := SphereMesh.new()
		top.radius = 0.95
		top.height = 1.55
		top.radial_segments = 8
		top.rings = 4
		top.material = _mat(Color("#61ab6e"))
		_meshes["tree_crown_top"] = top
	_mesh_inst("TreeTrunk", _meshes["tree_trunk"], pos + Vector3(0.0, 1.25, 0.0))
	_mesh_inst("TreeCrownA", _meshes["tree_crown_low"], pos + Vector3(0.0, 2.85, 0.0))
	_mesh_inst("TreeCrownB", _meshes["tree_crown_top"], pos + Vector3(0.25, 3.85, -0.15))

func _street_lamp(pos: Vector3, arm_dir: float) -> void:
	_box("LampPole", pos + Vector3(0.0, 2.3, 0.0), Vector3(0.16, 4.6, 0.16), Color("#475569"))
	_box("LampArm", pos + Vector3(arm_dir * 0.55, 4.52, 0.0), Vector3(1.2, 0.12, 0.14), Color("#475569"))
	_box_unshaded("LampBulb", pos + Vector3(arm_dir * 1.0, 4.42, 0.0), Vector3(0.36, 0.12, 0.24), Color("#fde68a"))

func _traffic_light(pos: Vector3) -> void:
	_box("SignalPole", pos + Vector3(0.0, 1.9, 0.0), Vector3(0.16, 3.8, 0.16), Color("#334155"))
	_box("SignalBox", pos + Vector3(0.0, 3.55, 0.0), Vector3(0.38, 1.05, 0.38), Color("#1e293b"))
	_box_unshaded("RedDot", pos + Vector3(0.0, 3.85, 0.2), Vector3(0.18, 0.18, 0.06), Color("#ef4444"))
	_box_unshaded("AmberDot", pos + Vector3(0.0, 3.55, 0.2), Vector3(0.18, 0.18, 0.06), Color("#f59e0b"))
	_box_unshaded("GreenDot", pos + Vector3(0.0, 3.25, 0.2), Vector3(0.18, 0.18, 0.06), Color("#22c55e"))

func _mat(color: Color, rough: float = 0.95, unshaded: bool = false) -> StandardMaterial3D:
	var key := "%s_%.2f_%s" % [color.to_html(), rough, unshaded]
	if not _materials.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = rough
		if unshaded:
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_materials[key] = m
	return _materials[key]

func _mesh_inst(title: String, mesh: Mesh, pos: Vector3) -> MeshInstance3D:
	var inst := MeshInstance3D.new()
	inst.name = title
	inst.mesh = mesh
	inst.position = pos
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(inst)
	return inst

func _box_with_mat(title: String, pos: Vector3, dimensions: Vector3, material: StandardMaterial3D) -> MeshInstance3D:
	var key := "mat_%s_%s" % [dimensions, material.get_instance_id()]
	if not _meshes.has(key):
		var mesh := BoxMesh.new()
		mesh.size = dimensions
		mesh.material = material
		_meshes[key] = mesh
	return _mesh_inst(title, _meshes[key], pos)

func _box_unshaded(title: String, pos: Vector3, dimensions: Vector3, color: Color) -> MeshInstance3D:
	return _box_with_mat(title, pos, dimensions, _mat(color, 1.0, true))

func _box(title: String, pos: Vector3, dimensions: Vector3, color: Color, solid: bool = false) -> MeshInstance3D:
	var inst := _box_with_mat(title, pos, dimensions, _mat(color))
	if solid:
		_collider_only(pos, dimensions)
	return inst

func _collider_only(pos: Vector3, dimensions: Vector3) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	var shape := BoxShape3D.new()
	shape.size = dimensions
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	add_child(body)
