extends Node3D
## Dịch vụ ven đường (trạm xăng, tiệm sửa xe, phòng trọ). Tương tác bằng nút `interact` khi đứng trong
## Config.SERVICES.radius. Chỉ gọi API GameState (UI/Service không tự cộng trừ tiền).

func _ready() -> void:
	for id: String in ["gas", "repair", "room"]:
		_build_pad(id)

## Trả về id dịch vụ gần nhất trong tầm, hoặc "".
static func service_at(pos: Vector3) -> String:
	var best := ""
	var best_d := float(Config.SERVICES.radius)
	for id: String in ["gas", "repair", "room"]:
		var p: Array = Config.SERVICES[id].pos
		var d := Vector2(pos.x - float(p[0]), pos.z - float(p[1])).length()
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

func _build_pad(id: String) -> void:
	var cfg: Dictionary = Config.SERVICES[id]
	var p := Vector3(float(cfg.pos[0]), 0.0, float(cfg.pos[1]))
	var col := Color(str(cfg.color))
	var pad := _mesh("Pad_%s" % id, p + Vector3(0, 0.04, 0), Vector3(5.0, 0.03, 5.0), col, true)
	pad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh("PadCore_%s" % id, p + Vector3(0, 0.05, 0), Vector3(3.2, 0.02, 3.2), col.lightened(0.55), true)
	# Cột biển hiệu ở mép đường (không cản làn).
	var post := p + Vector3(5.2, 0, 0)
	_mesh("Post_%s" % id, post + Vector3(0, 1.4, 0), Vector3(0.2, 2.8, 0.2), Color("#334155"), false)
	_mesh("Board_%s" % id, post + Vector3(0, 3.0, 0), Vector3(1.9, 0.9, 0.2), col, true)
	var label := Label3D.new()
	label.name = "Label_%s" % id
	label.text = str(cfg.label)
	label.font_size = 36
	label.pixel_size = 0.0135
	label.outline_size = 8
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = p + Vector3(0, 3.4, 0)
	add_child(label)

func _mesh(title: String, pos: Vector3, dims: Vector3, color: Color, unshaded: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = title
	var bm := BoxMesh.new()
	bm.size = dims
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	if unshaded:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	add_child(mi)
	return mi
