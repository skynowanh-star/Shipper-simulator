extends Node3D
## Hợp đồng Zone: mọi địa hình (city/rural/mountain) dùng chung bộ lái xe + giao đơn.
## Zone chỉ cung cấp hình học + metadata; không chứa logic đơn/kinh tế (do GameState/OrderManager giữ).
##
## Contract (main.gd và test chỉ phụ thuộc các hàm/thuộc tính này):
##   zone_id: String            id khớp khóa trong Config.ZONES
##   get_extent() -> float      nửa cạnh vùng chơi vuông (m); rào chắn nằm ở đây
##   get_spawn() -> Transform3D điểm xuất phát xe (mặc định gốc tọa độ, hướng -Z)
##   get_stop_positions() -> PackedVector3Array  điểm nhận/giao (rỗng với placeholder)
##   has_traffic() -> bool      zone có đèn/AI/CSGT hay không
##   set_rain_wetness(bool)     tùy chọn, an toàn nếu không làm gì
## Zone phải có StaticBody3D mặt đất (y <= 0) và rào biên bao quanh `get_extent()`.

@export var zone_id := "placeholder"
@export var extent := 120.0
@export var ground_color := Color("#7d8c7c")

func _ready() -> void:
	_build_zone()

func _build_zone() -> void:
	build_placeholder()

func get_extent() -> float:
	return extent

func get_spawn() -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3.ZERO)

func get_stop_positions() -> PackedVector3Array:
	return PackedVector3Array()

func has_traffic() -> bool:
	return false

func set_rain_wetness(_wet: bool) -> void:
	pass

## Placeholder phẳng: mặt đất + rào biên. Zone thật override và không gọi hàm này.
func build_placeholder() -> void:
	_solid("Ground", Vector3(0, -0.5, 0), Vector3(extent * 2.0 + 24.0, 1.0, extent * 2.0 + 24.0), ground_color)
	for s in [-1.0, 1.0]:
		_solid("Edge", Vector3(s * extent, 1.2, 0), Vector3(0.7, 2.4, extent * 2.0), Color("#cbd2c9"))
		_solid("Edge", Vector3(0, 1.2, s * extent), Vector3(extent * 2.0, 2.4, 0.7), Color("#cbd2c9"))

func _solid(title: String, pos: Vector3, dims: Vector3, color: Color) -> void:
	var body := StaticBody3D.new()
	body.name = title
	body.position = pos
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = dims
	shape.shape = box
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = dims
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	bm.material = mat
	mesh.mesh = bm
	body.add_child(mesh)
	add_child(body)
