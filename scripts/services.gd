extends Node3D
## Dịch vụ ven đường (trạm xăng, tiệm sửa xe, phòng trọ). Tương tác bằng nút `interact` khi đứng trong
## Config.SERVICES.radius. Chỉ gọi API GameState (UI/Service không tự cộng trừ tiền).

const FuelStationVisual := preload("res://scripts/fuel_station_visual.gd")
const PropAssets := preload("res://scripts/prop_assets.gd")
const SERVICE_GLB := "res://assets/props/service_stations.glb"
const SERVICE_MESH_NAMES := {"gas": "ServiceGas", "repair": "ServiceRepair", "room": "ServiceRoom"}

func _ready() -> void:
	refresh_layout()

func refresh_layout() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	var meshes := PropAssets.load_meshes(SERVICE_GLB)
	var mat := PropAssets.vertex_color_material(0.76, 0.05)
	for id: String in ["gas", "repair", "room"]:
		_build_pad(id, meshes.get(SERVICE_MESH_NAMES[id], null) as Mesh, mat)

## Trả về id dịch vụ gần nhất trong tầm, hoặc "".
static func service_at(pos: Vector3) -> String:
	var best := ""
	var best_d := float(Config.SERVICES.radius)
	for id: String in ["gas", "repair", "room"]:
		var p := Config.service_position(id)
		var d := Vector2(pos.x-p.x,pos.z-p.z).length()
		if d <= best_d:
			best = id
			best_d = d
	return best

## Thực hiện dịch vụ; true nếu có dịch vụ trong tầm (đã xử lý, kể cả khi từ chối vì thiếu tiền).
func try_interact(pos: Vector3) -> bool:
	if not GameState.running or GameState.phase != "work":
		return false
	match service_at(pos):
		"gas":
			var before := GameState.fuel
			var money := GameState.money
			GameState.refuel()
			if GameState.fuel > before:
				GameState.notice.emit("Đổ xăng +%.1fL • -%s." % [GameState.fuel - before, Config.money_text(money - GameState.money)])
			return true
		"repair":
			GameState.repair_bike()
			return true
		"room":
			GameState.rest_at_room()
			return true
	return false

func _build_pad(id: String, station_mesh: Mesh, mat: StandardMaterial3D) -> void:
	var cfg: Dictionary = Config.SERVICES[id]
	var p := Config.service_position(id)
	if station_mesh != null and Config.active_road_graph == null:
		var mi := MeshInstance3D.new()
		mi.name = "Station_%s" % id
		mi.mesh = station_mesh
		mi.material_override = mat
		mi.position = p
		# `room` nằm trên trục đường Đông-Tây (z = 0): xoay -90° để hiên phòng trọ nằm gọn trên vỉa hè phía Nam (+Z).
		if id == "room":
			mi.rotation.y = -PI * 0.5
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	if id == "gas" and Config.active_road_graph != null:
		var station := FuelStationVisual.new()
		if station.build(p, RpgData.fuel_price_per_liter()):
			add_child(station)
		else:
			station.free()
	var label := Label3D.new()
	label.name = "Label_%s" % id
	label.text = str(cfg.label)
	if Config.active_road_graph != null:
		if id=="room":label.text="PHÒNG TRỌ • ATM"
		elif id=="repair":label.text="SỬA XE • CỬA HÀNG XE"
	label.font_size = 28
	label.pixel_size = 0.008
	label.outline_size = 8
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = p + Vector3(0, 3.8, 0)
	add_child(label)

func _process(_dt:float)->void:
	var player := get_tree().get_first_node_in_group("shipper_player") as Node3D
	if player==null:return
	for child in get_children():
		if child is Label3D:
			var d:float=player.global_position.distance_to(child.global_position)
			child.visible=d<24.0
			child.scale=Vector3.ONE*clampf((d-1.8)/8.0,.42,1.0)
