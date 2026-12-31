extends "res://scripts/zone.gd"
## Thành phố Sài Gòn Phase 3A: nạp bản đồ tĩnh bake sẵn từ pipeline OSM/DEM (`res://assets/zones/city_sample.glb`,
## scale 1:1, offset (0, 0, 0)) kèm va chạm tĩnh gọn (`BoxShape3D`) cho mặt đất, dãy nhà ống, rào biên `±72 m`
## và nhãn 3D cho biển cảnh báo / 8 điểm nhận-giao đơn đồng bộ `Config.STOPS` & minimap.

const STATIC_GLB_PATH := "res://assets/zones/city_sample.glb"
const STATIC_GLB_SCALE := Vector3.ONE
const STATIC_GLB_OFFSET := Vector3.ZERO

var _road_material: StandardMaterial3D
var _stop_entries: Array[Dictionary] = []
var _street_lights_group: Node3D
const ASPHALT_ALBEDO := preload("res://assets/vendor/polyhaven/asphalt_02/albedo.png")
const ASPHALT_NORMAL := preload("res://assets/vendor/polyhaven/asphalt_02/normal.png")
const ASPHALT_ROUGHNESS := preload("res://assets/vendor/polyhaven/asphalt_02/roughness.png")
const BENCH_SCENE := preload("res://assets/vendor/kaykit_citybits/bench.gltf")
const DUMPSTER_SCENE := preload("res://assets/vendor/kaykit_citybits/dumpster.gltf")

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
	var step := float(Config.CITY.grid_step)
	var radius := int(Config.CITY.grid_radius)
	extent = step * radius + 8.0
	var span := extent * 2.0

	_ensure_static_glb()
	_configure_glb_materials()
	_build_static_collisions(step, radius, span)
	_build_edge_warning_labels(step, radius, extent)
	_build_street_lights(step, radius)
	_build_sidewalk_props()
	for i in Config.STOPS.size():
		_build_stop_label(i)

func _ensure_static_glb() -> void:
	var glb := get_node_or_null("CityGLB") as Node3D
	if glb == null:
		var packed := load(STATIC_GLB_PATH) as PackedScene
		if packed != null:
			glb = packed.instantiate() as Node3D
			if glb != null:
				glb.name = "CityGLB"
				add_child(glb)
	if glb != null:
		glb.position = STATIC_GLB_OFFSET
		glb.scale = STATIC_GLB_SCALE

func _configure_glb_materials() -> void:
	var glb := get_node_or_null("CityGLB")
	if glb == null:
		return
	var stack: Array[Node] = [glb]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for child in cur.get_children():
			stack.append(child)
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var mat := StandardMaterial3D.new()
			mat.vertex_color_use_as_albedo = true
			mat.vertex_color_is_srgb = false
			if mi.name == "RoadSurface":
				mat.roughness = 0.92
				# UVs baked in meters; use a single sample per texture on Mobile.
				mat.vertex_color_use_as_albedo = false
				mat.albedo_texture = ASPHALT_ALBEDO
				mat.normal_enabled = true
				mat.normal_texture = ASPHALT_NORMAL
				mat.normal_scale = 0.65
				mat.roughness_texture = ASPHALT_ROUGHNESS
				mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
				mat.texture_repeat = true
				_road_material = mat
			else:
				mat.roughness = 0.93
			mi.material_override = mat

## Small CC0 street furniture stays outside road lanes and parking bays.
func _build_sidewalk_props() -> void:
	var group := Node3D.new()
	group.name = "SidewalkProps"
	add_child(group)
	var specs := [
		{"scene": BENCH_SCENE, "position": Vector3(-58.5, 0.19, -8.8), "scale": 4.0, "half": Vector3(0.32, 0.45, 0.82)},
		{"scene": BENCH_SCENE, "position": Vector3(-26.5, 0.19, -24.0), "scale": 4.0, "half": Vector3(0.32, 0.45, 0.82)},
		{"scene": BENCH_SCENE, "position": Vector3(37.5, 0.19, 7.5), "scale": 4.0, "half": Vector3(0.32, 0.45, 0.82)},
		{"scene": DUMPSTER_SCENE, "position": Vector3(5.5, 0.19, -24.0), "scale": 2.5, "half": Vector3(0.45, 0.40, 0.72)},
		{"scene": DUMPSTER_SCENE, "position": Vector3(58.5, 0.19, -24.0), "scale": 2.5, "half": Vector3(0.45, 0.40, 0.72)},
		{"scene": DUMPSTER_SCENE, "position": Vector3(-26.5, 0.19, 8.0), "scale": 2.5, "half": Vector3(0.45, 0.40, 0.72)}
	]
	for i in specs.size():
		var entry: Dictionary = specs[i]
		var prop := (entry.scene as PackedScene).instantiate() as Node3D
		if prop == null:
			continue
		group.add_child(prop)
		prop.position = entry.position
		prop.rotation.y = PI * 0.5
		prop.scale = Vector3.ONE * float(entry.scale)
		var half: Vector3 = entry.half
		_collider_box("StreetProp_%d" % i, (entry.position as Vector3) + Vector3.UP * half.y, half * 2.0)

## Gắn va chạm tĩnh đơn giản (`BoxShape3D`) cho mặt đất, 2 dãy nhà mỗi ô phố (giữ hẻm giữa thông thoáng) và rào biên 2,4 m.
func _build_static_collisions(step: float, radius: int, span: float) -> void:
	# Mặt đất phẳng tại y <= 0 để CharacterBody3D luôn is_on_floor() ổn định.
	_collider_box("GroundCollider", Vector3(0.0, -0.5, 0.0), Vector3(span + 24.0, 1.0, span + 24.0))

	# Khối va chạm gọn cho từng dãy nhà ống Sài Gòn (chừa hẻm 2,5 m ở giữa mỗi ô phố).
	for gx in range(-radius, radius):
		for gz in range(-radius, radius):
			var center := Vector3((gx + 0.5) * step, 0.0, (gz + 0.5) * step)
			for row_side: int in [-1, 1]:
				var row_x: float = center.x + row_side * 5.35
				_collider_box("BlockCollider_%d_%d_%d" % [gx, gz, row_side], Vector3(row_x, 5.0, center.z), Vector3(8.2, 10.0, 18.2))

	# 4 bức rào biên cao 2,4 m bao quanh ±extent (±72 m).
	for sign_value: int in [-1, 1]:
		_collider_box("EdgeColliderX_%d" % sign_value, Vector3(sign_value * extent, 1.2, 0.0), Vector3(0.7, 2.4, span))
		_collider_box("EdgeColliderZ_%d" % sign_value, Vector3(0.0, 1.2, sign_value * extent), Vector3(span, 2.4, 0.7))

	# Jersey blocks in the GLB are centered 1.85m inside the edge; 0.4m gaps
	# are narrower than the bike. One box per road end covers blocks + support posts.
	for i in range(-radius, radius + 1):
		for side: int in [-1, 1]:
			var c := float(i) * step
			var inner := float(side) * (extent - 1.85)
			_collider_box("RoadEndX_%d_%d" % [i, side], Vector3(inner, 0.45, c), Vector3(0.65, 0.9, 6.9))
			_collider_box("RoadEndZ_%d_%d" % [i, side], Vector3(c, 0.45, inner), Vector3(6.9, 0.9, 0.65))

func _collider_box(title: String, pos: Vector3, dimensions: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = title
	body.position = pos
	var shape := BoxShape3D.new()
	shape.size = dimensions
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	add_child(body)
	return body

## Biển chữ cảnh báo `⚠ HẾT ĐƯỜNG / KHÔNG ĐI` gắn phẳng mặt trước bảng đỏ ở cuối mỗi trục phố trong `.glb`.
func _build_edge_warning_labels(step: float, radius: int, ext: float) -> void:
	var inner := ext - 0.7
	for i in range(-radius, radius + 1):
		var c := i * step
		for side: int in [-1, 1]:
			for axis: int in [0, 1]:
				var pos := Vector3(c, 0.0, side * inner) if axis == 0 else Vector3(side * inner, 0.0, c)
				var inward := -float(side) * (Vector3(0, 0, 1) if axis == 0 else Vector3(1, 0, 0))
				var board_pos := pos + inward * 1.25 + Vector3(0, 2.85, 0)
				var label := Label3D.new()
				label.name = "EdgeWarning"
				label.text = "⚠ HẾT ĐƯỜNG\nKHÔNG ĐI"
				label.font_size = 42
				label.pixel_size = 0.011
				label.line_spacing = 4.0
				label.outline_size = 8
				label.outline_modulate = Color("#1e1b18")
				label.modulate = Color("#fffbeb")
				label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
				label.double_sided = false
				label.rotation.y = atan2(inward.x, inward.z)
				label.position = board_pos + inward * 0.16
				add_child(label)

func _build_street_lights(step: float, radius: int) -> void:
	var group := Node3D.new()
	group.name = "StreetLights"
	group.visible = false
	add_child(group)
	_street_lights_group = group

	var lamp_positions: Array[Vector3] = []
	for gx in range(-radius, radius):
		for gz in range(-radius, radius):
			var cx := (float(gx) + 0.5) * step
			var cz := (float(gz) + 0.5) * step
			lamp_positions.append(Vector3(cx - 9.8 + 1.05, 4.56, cz + 9.8))

	var bulb_mesh := CylinderMesh.new()
	bulb_mesh.top_radius = 0.24
	bulb_mesh.bottom_radius = 0.16
	bulb_mesh.height = 0.18
	bulb_mesh.radial_segments = 6
	bulb_mesh.rings = 0
	var bulb_mat := StandardMaterial3D.new()
	bulb_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bulb_mat.albedo_color = Color("#fef08a")

	var bulb_mm := MultiMesh.new()
	bulb_mm.transform_format = MultiMesh.TRANSFORM_3D
	bulb_mm.mesh = bulb_mesh
	bulb_mm.instance_count = lamp_positions.size()

	var pool_mesh := CylinderMesh.new()
	pool_mesh.top_radius = 2.4
	pool_mesh.bottom_radius = 2.4
	pool_mesh.height = 0.02
	pool_mesh.radial_segments = 8
	pool_mesh.rings = 0
	pool_mesh.cap_bottom = false
	var pool_mat := StandardMaterial3D.new()
	pool_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pool_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pool_mat.albedo_color = Color(1.0, 0.90, 0.58, 0.22)

	var pool_mm := MultiMesh.new()
	pool_mm.transform_format = MultiMesh.TRANSFORM_3D
	pool_mm.mesh = pool_mesh
	pool_mm.instance_count = lamp_positions.size()

	for i in lamp_positions.size():
		var lp: Vector3 = lamp_positions[i]
		bulb_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, lp))
		pool_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(lp.x, 0.055, lp.z)))

	var bulb_mmi := MultiMeshInstance3D.new()
	bulb_mmi.name = "LampBulbsMM"
	bulb_mmi.multimesh = bulb_mm
	bulb_mmi.material_override = bulb_mat
	bulb_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	group.add_child(bulb_mmi)

	var pool_mmi := MultiMeshInstance3D.new()
	pool_mmi.name = "LampPoolsMM"
	pool_mmi.multimesh = pool_mm
	pool_mmi.material_override = pool_mat
	pool_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	group.add_child(pool_mmi)

func set_night_lights(enabled: bool) -> void:
	if _street_lights_group != null:
		_street_lights_group.visible = enabled

func are_night_lights_on() -> bool:
	return _street_lights_group != null and _street_lights_group.visible

func set_rain_wetness(is_raining: bool) -> void:
	if _road_material != null:
		_road_material.roughness = 0.34 if is_raining else 0.88
		_road_material.albedo_color = Color(0.78, 0.82, 0.88) if is_raining else Color.WHITE

func _build_stop_label(index: int) -> void:
	var is_pickup := index < 4
	var p := Config.stop_position(index)
	var label := Label3D.new()
	label.name = "StopLabel_%d" % index
	label.text = ("%s\n%s" % ["QUÁN" if is_pickup else "ĐIỂM GIAO", Config.STOPS[index].name])
	var frontage := Config.stop_frontage(index)
	label.position = frontage + Vector3(0.0, 3.3, 0.0)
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
