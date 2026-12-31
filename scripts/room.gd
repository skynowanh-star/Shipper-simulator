extends Node3D
## Cảnh phòng trọ Sài Gòn 3D (diorama cutaway) hiển thị lúc 18:00 kèm hoạt ảnh nhân vật nghỉ ngơi & quạt máy.

var _materials: Dictionary = {}
var _fan_blades: Node3D
var _rider_root: Node3D
var _rider_torso: MeshInstance3D
var _rider_left_arm: MeshInstance3D
var _rider_right_arm: MeshInstance3D
var _rider_head: Node3D
var _hanging_shirt: MeshInstance3D
var _bag_badge: MeshInstance3D
var _fuel_can: Node3D
var _tire_prop: MeshInstance3D
var _spring_prop: MeshInstance3D
var _anim_time := 0.0

func _ready() -> void:
	_build_room_structure()
	_build_furniture()
	_build_gear_and_character()
	GameState.changed.connect(refresh_visuals)
	refresh_visuals()

func get_camera_position() -> Vector3:
	return global_position + Vector3(3.75, 3.15, 5.15)

func get_camera_target() -> Vector3:
	# Dịch điểm nhìn sang phải để toàn bộ căn phòng diorama (kể cả cửa sổ đêm & góc đồ nghề) lộ rõ bên trái màn hình.
	return global_position + Vector3(1.82, 0.96, -0.52)

func refresh_visuals() -> void:
	var shirt_key := str(GameState.profile.get("shirt", "Xanh ngọc"))
	var shirt_col := Color(Config.SHIRT_COLORS.get(shirt_key, "#169b89"))
	var shirt_mat := _mat(shirt_col, 0.85)
	if _rider_torso != null:
		_rider_torso.material_override = shirt_mat
		_rider_left_arm.material_override = shirt_mat
		_rider_right_arm.material_override = shirt_mat
	if _hanging_shirt != null:
		_hanging_shirt.material_override = shirt_mat
	if _bag_badge != null:
		_bag_badge.visible = int(GameState.upgrades.get("thermal_bag", 0)) > 0
	if _fuel_can != null:
		_fuel_can.visible = int(GameState.upgrades.get("fuel_tank", 0)) > 0
	if _tire_prop != null:
		_tire_prop.visible = int(GameState.upgrades.get("grip_tires", 0)) > 0
	if _spring_prop != null:
		_spring_prop.visible = int(GameState.upgrades.get("suspension", 0)) > 0

func _process(delta: float) -> void:
	if not visible:
		return
	_anim_time += delta
	if _fan_blades != null:
		_fan_blades.rotation.z += delta * 11.5
	if _rider_root != null:
		var breath := sin(_anim_time * 2.3) * 0.018
		_rider_torso.position.y = 0.72 + breath
		_rider_left_arm.position.y = 0.70 + breath * 0.8
		_rider_right_arm.position.y = 0.70 + breath * 0.8
		_rider_head.position.y = 1.08 + breath * 1.1
		_rider_head.rotation.y = sin(_anim_time * 0.95) * 0.16
		_rider_head.rotation.x = sin(_anim_time * 1.4) * 0.05

func _build_room_structure() -> void:
	# Sàn phòng trọ lát gạch men xen ô nhẹ.
	_box("FloorBase", Vector3(0.0, -0.08, 0.0), Vector3(4.8, 0.16, 4.4), Color("#cfc8b8"))
	for tx in range(-3, 4):
		for tz in range(-3, 3):
			var tile_col := Color("#e7e0d0") if (tx + tz) % 2 == 0 else Color("#d8d1c0")
			_box("Tile", Vector3(tx * 0.64, 0.008, tz * 0.66 + 0.2), Vector3(0.60, 0.016, 0.62), tile_col)

	# Tường sau (z = -2.2) và tường trái (x = -2.4) sơn 2 màu kiểu nhà trọ Sài Gòn.
	_box("BackWallUpper", Vector3(0.0, 1.85, -2.18), Vector3(4.8, 1.9, 0.14), Color("#f2e8d5"))
	_box("BackWallLower", Vector3(0.0, 0.48, -2.16), Vector3(4.8, 0.96, 0.16), Color("#b9cfc5"))
	_box("BackWallTrim", Vector3(0.0, 0.97, -2.14), Vector3(4.8, 0.06, 0.18), Color("#2c726b"))

	_box("LeftWallUpper", Vector3(-2.38, 1.85, 0.0), Vector3(0.14, 1.9, 4.4), Color("#ece2cf"))
	_box("LeftWallLower", Vector3(-2.36, 0.48, 0.0), Vector3(0.16, 0.96, 4.4), Color("#afc6bc"))
	_box("LeftWallTrim", Vector3(-2.34, 0.97, 0.0), Vector3(0.18, 0.06, 4.4), Color("#2c726b"))

	# Khung cửa sổ buổi tối nhìn ra phố đêm Sài Gòn.
	_box_unshaded("NightSky", Vector3(0.35, 1.75, -2.09), Vector3(1.55, 1.05, 0.04), Color("#172636"))
	_box_unshaded("CityGlowA", Vector3(0.05, 1.58, -2.06), Vector3(0.26, 0.34, 0.04), Color("#fbbf24"))
	_box_unshaded("CityGlowB", Vector3(0.55, 1.72, -2.06), Vector3(0.32, 0.44, 0.04), Color("#f59e0b"))
	_box("WinFrameTop", Vector3(0.35, 2.29, -2.05), Vector3(1.7, 0.08, 0.1), Color("#5c4938"))
	_box("WinFrameBot", Vector3(0.35, 1.21, -2.05), Vector3(1.7, 0.08, 0.1), Color("#5c4938"))
	_box("WinFrameL", Vector3(-0.46, 1.75, -2.05), Vector3(0.08, 1.12, 0.1), Color("#5c4938"))
	_box("WinFrameR", Vector3(1.16, 1.75, -2.05), Vector3(0.08, 1.12, 0.1), Color("#5c4938"))
	for bar_x in [-0.15, 0.18, 0.52, 0.85]:
		_box("WinBar", Vector3(bar_x, 1.75, -2.05), Vector3(0.03, 1.02, 0.04), Color("#64748b"))

	# Đèn tuýp ấm trên tường & ánh sáng phòng.
	_box_unshaded("TubeLamp", Vector3(-0.1, 2.58, -2.06), Vector3(1.25, 0.07, 0.08), Color("#fff4d2"))
	var main_light := OmniLight3D.new()
	main_light.position = Vector3(0.1, 2.45, 0.15)
	main_light.light_color = Color("#ffe5b4")
	main_light.light_energy = 1.45
	main_light.omni_range = 9.0
	add_child(main_light)

	var fill_light := OmniLight3D.new()
	fill_light.position = Vector3(1.8, 1.6, 2.1)
	fill_light.light_color = Color("#ffd59e")
	fill_light.light_energy = 0.65
	fill_light.omni_range = 7.0
	add_child(fill_light)

func _build_furniture() -> void:
	# Giường đơn góc trái: khung gỗ, nệm sáng, gối và chăn gấp gọn.
	_box("BedFrame", Vector3(-1.55, 0.20, -0.75), Vector3(1.38, 0.26, 2.35), Color("#7c583a"))
	_box("Headboard", Vector3(-1.55, 0.52, -1.88), Vector3(1.38, 0.52, 0.10), Color("#69492f"))
	_box("Mattress", Vector3(-1.55, 0.38, -0.72), Vector3(1.28, 0.16, 2.22), Color("#f4f1ea"))
	_box("Pillow", Vector3(-1.55, 0.51, -1.52), Vector3(0.82, 0.12, 0.42), Color("#7dd3fc"))
	_box("Blanket", Vector3(-1.55, 0.48, -0.10), Vector3(1.30, 0.10, 0.95), Color("#14967f"))

	# Bàn gỗ thấp giữa phòng + tô cơm tấm + ly cà phê sữa đá.
	_box("TableTop", Vector3(0.18, 0.46, -0.45), Vector3(1.15, 0.07, 0.74), Color("#8f633e"))
	for lx in [-0.48, 0.48]:
		for lz in [-0.28, 0.28]:
			_box("TableLeg", Vector3(0.18 + lx, 0.22, -0.45 + lz), Vector3(0.07, 0.44, 0.07), Color("#6e4b2e"))
	_cyl("MealBowl", Vector3(-0.04, 0.55, -0.42), 0.16, 0.11, 0.11, Color("#f8fafc"))
	_cyl("RiceTop", Vector3(-0.04, 0.59, -0.42), 0.13, 0.13, 0.04, Color("#fde68a"))
	_cyl("CoffeeCup", Vector3(0.36, 0.57, -0.50), 0.065, 0.05, 0.16, Color("#78350f"))
	_box("PhoneOnTable", Vector3(0.46, 0.51, -0.28), Vector3(0.13, 0.02, 0.23), Color("#1e293b"))

	# Kệ gỗ treo tường + nón bảo hiểm nghỉ ca.
	_box("WallShelf", Vector3(-1.45, 1.58, -2.02), Vector3(1.15, 0.06, 0.30), Color("#7c583a"))
	_sphere("ShelfHelmet", Vector3(-1.62, 1.73, -1.98), 0.17, 0.30, Color("#0f5257"))
	_cyl("PlantPot", Vector3(-1.12, 1.68, -1.98), 0.09, 0.07, 0.15, Color("#d97706"))
	_sphere("PlantLeaf", Vector3(-1.12, 1.84, -1.98), 0.13, 0.24, Color("#4ade80"))

	# Quạt máy đứng xoay cánh mượt.
	var fan_pos := Vector3(-0.72, 0.0, 0.85)
	_cyl("FanBase", fan_pos + Vector3(0.0, 0.04, 0.0), 0.22, 0.24, 0.07, Color("#38bdf8"))
	_cyl("FanPole", fan_pos + Vector3(0.0, 0.52, 0.0), 0.035, 0.035, 0.95, Color("#cbd5e1"))
	_box("FanMotor", fan_pos + Vector3(0.0, 1.02, -0.04), Vector3(0.16, 0.16, 0.20), Color("#0284c7"))
	_fan_blades = Node3D.new()
	_fan_blades.name = "FanBlades"
	_fan_blades.position = fan_pos + Vector3(0.0, 1.02, 0.08)
	_fan_blades.rotation.y = -0.35
	add_child(_fan_blades)
	for angle in [0.0, 2.094, 4.188]:
		var blade := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.08, 0.28, 0.02)
		bm.material = _mat(Color("#e0f2fe"), 0.5)
		blade.mesh = bm
		blade.position = Vector3(sin(angle) * 0.13, cos(angle) * 0.13, 0.0)
		blade.rotation.z = -angle
		_fan_blades.add_child(blade)

func _build_gear_and_character() -> void:
	# Góc đồ nghề shipper: áo khoác treo tường, thùng giữ nhiệt cam & phụ tùng nâng cấp.
	_hanging_shirt = _box("HangingShirt", Vector3(-2.24, 1.48, 0.95), Vector3(0.10, 0.62, 0.44), Color("#169b89"))
	_box("Crate", Vector3(1.55, 0.18, -1.62), Vector3(0.76, 0.34, 0.72), Color("#8c6b4f"))
	_box("RoomThermalBag", Vector3(1.55, 0.62, -1.62), Vector3(0.66, 0.56, 0.62), Color("#f97316"))
	_box("BagLid", Vector3(1.55, 0.91, -1.62), Vector3(0.68, 0.06, 0.64), Color("#ea580c"))
	_bag_badge = _box_unshaded("BagUpgradeStripe", Vector3(1.55, 0.64, -1.29), Vector3(0.56, 0.12, 0.03), Color("#fde047"))

	# Phụ tùng xuất hiện khi người chơi mua nâng cấp.
	_fuel_can = Node3D.new()
	_fuel_can.position = Vector3(1.42, 0.0, -0.82)
	add_child(_fuel_can)
	var can_body := MeshInstance3D.new()
	var can_mesh := BoxMesh.new()
	can_mesh.size = Vector3(0.28, 0.38, 0.20)
	can_mesh.material = _mat(Color("#dc2626"), 0.6)
	can_body.mesh = can_mesh
	can_body.position = Vector3(0.0, 0.20, 0.0)
	_fuel_can.add_child(can_body)

	_tire_prop = _cyl("UpgradeTire", Vector3(1.85, 0.32, -0.92), 0.30, 0.30, 0.16, Color("#1e293b"))
	_tire_prop.rotation.z = PI * 0.42
	_spring_prop = _cyl("UpgradeSpring", Vector3(1.12, 0.22, -1.55), 0.08, 0.08, 0.42, Color("#f59e0b"))

	# Ghế nhựa Sài Gòn & nhân vật shipper ngồi nghỉ ngơi cạnh bàn.
	_box("PlasticStool", Vector3(0.18, 0.21, 0.32), Vector3(0.36, 0.40, 0.36), Color("#dc2626"))
	_rider_root = Node3D.new()
	_rider_root.name = "RiderInRoom"
	_rider_root.position = Vector3(0.18, 0.0, 0.30)
	_rider_root.rotation.y = PI # Ngồi quay hướng vào bàn / hơi chếch về camera
	add_child(_rider_root)
	_rider_root.rotation.y = 2.65

	_rider_torso = _child_box(_rider_root, "Torso", Vector3(0.0, 0.72, 0.0), Vector3(0.42, 0.52, 0.26), Color("#169b89"))
	_rider_left_arm = _child_box(_rider_root, "LeftArm", Vector3(-0.27, 0.70, 0.08), Vector3(0.13, 0.42, 0.15), Color("#169b89"))
	_rider_left_arm.rotation.x = -0.45
	_rider_right_arm = _child_box(_rider_root, "RightArm", Vector3(0.27, 0.70, 0.08), Vector3(0.13, 0.42, 0.15), Color("#169b89"))
	_rider_right_arm.rotation.x = -0.45
	_child_box(_rider_root, "LeftLeg", Vector3(-0.12, 0.32, 0.18), Vector3(0.15, 0.42, 0.18), Color("#1e293b"))
	_child_box(_rider_root, "RightLeg", Vector3(0.12, 0.32, 0.18), Vector3(0.15, 0.42, 0.18), Color("#1e293b"))

	_rider_head = Node3D.new()
	_rider_head.position = Vector3(0.0, 1.08, 0.0)
	_rider_root.add_child(_rider_head)
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.16
	head_mesh.height = 0.33
	head_mesh.radial_segments = 12
	head_mesh.rings = 6
	head_mesh.material = _mat(Color("#f0c29c"), 0.85)
	var head_inst := MeshInstance3D.new()
	head_inst.mesh = head_mesh
	_rider_head.add_child(head_inst)
	_child_box(_rider_head, "Hair", Vector3(0.0, 0.09, -0.02), Vector3(0.30, 0.14, 0.30), Color("#1e242b"))

func _mat(color: Color, rough: float = 0.9, unshaded: bool = false) -> StandardMaterial3D:
	var key := "%s_%.2f_%s" % [color.to_html(), rough, unshaded]
	if not _materials.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = rough
		if unshaded:
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_materials[key] = m
	return _materials[key]

func _box(title: String, pos: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	return _child_box(self, title, pos, size, color)

func _box_unshaded(title: String, pos: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var inst := MeshInstance3D.new()
	inst.name = title
	var m := BoxMesh.new()
	m.size = size
	m.material = _mat(color, 1.0, true)
	inst.mesh = m
	inst.position = pos
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(inst)
	return inst

func _child_box(parent: Node3D, title: String, pos: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var inst := MeshInstance3D.new()
	inst.name = title
	var m := BoxMesh.new()
	m.size = size
	m.material = _mat(color)
	inst.mesh = m
	inst.position = pos
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(inst)
	return inst

func _cyl(title: String, pos: Vector3, r_top: float, r_bot: float, h: float, color: Color) -> MeshInstance3D:
	var inst := MeshInstance3D.new()
	inst.name = title
	var m := CylinderMesh.new()
	m.top_radius = r_top
	m.bottom_radius = r_bot
	m.height = h
	m.radial_segments = 12
	m.rings = 1
	m.material = _mat(color)
	inst.mesh = m
	inst.position = pos
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(inst)
	return inst

func _sphere(title: String, pos: Vector3, radius: float, height: float, color: Color) -> MeshInstance3D:
	var inst := MeshInstance3D.new()
	inst.name = title
	var m := SphereMesh.new()
	m.radius = radius
	m.height = height
	m.radial_segments = 12
	m.rings = 6
	m.material = _mat(color)
	inst.mesh = m
	inst.position = pos
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(inst)
	return inst
