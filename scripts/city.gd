extends Node3D
## Thành phố nguyên bản, procedural, dùng mesh/material chia sẻ cho mỗi nhóm.
var _materials: Dictionary = {}
var _meshes: Dictionary = {}

func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	var step := float(Config.CITY.grid_step)
	var radius := int(Config.CITY.grid_radius)
	var extent := step * radius + 8.0
	var span := extent * 2.0
	_box("Ground", Vector3(0,-0.5,0), Vector3(span,1,span), Color("#a5a99c"), true)
	for i in range(-radius, radius + 1):
		var coord := i * step
		_box("Road", Vector3(coord,0.015,0), Vector3(Config.CITY.road_width,0.03,span), Color("#54616b"))
		_box("Road", Vector3(0,0.022,coord), Vector3(span,0.04,Config.CITY.road_width), Color("#54616b"))
	for x in range(-radius, radius):
		for z in range(-radius, radius):
			var center := Vector3((x+0.5)*step,0,(z+0.5)*step)
			_box("Sidewalk", center + Vector3(0,0.09,0), Vector3(22,0.18,22), Color("#d7d4be"))
			var palette := [Color("#f2c38e"), Color("#a9cfc5"), Color("#c3b5dd"), Color("#ede0b8"), Color("#e59b90")]
			for side in [-1,1]:
				var h := float(rng.randi_range(5,10))
				var pos := center + Vector3(side*5.4,h/2+0.18,0)
				_box("Townhouse", pos, Vector3(9.0,h,15.0), palette[rng.randi_range(0,palette.size()-1)], true)
				_box("Roof", pos + Vector3(0,h/2+0.23,0), Vector3(9.5,0.46,15.5), Color("#8a786f"))
				_box("Awning", pos + Vector3(0,1.4-h/2,-8), Vector3(7.8,0.2,2.1), Color("#2a8277"))
			_tree(center + Vector3(0,0,9.2))
	# Va chạm bao quanh bản đồ, tránh rơi khỏi sàn.
	for sign_value in [-1,1]:
		_box("Edge", Vector3(sign_value*extent,1,0), Vector3(0.6,2,span), Color("#9da99c"), true)
		_box("Edge", Vector3(0,1,sign_value*extent), Vector3(span,2,0.6), Color("#9da99c"), true)
	for i in Config.STOPS.size():
		var p := Config.stop_position(i)
		_box("StopPad", p + Vector3(0,0.055,0), Vector3(4,0.06,4), Color("#edb65d") if i < 4 else Color("#58b4ba"))
		var label := Label3D.new()
		label.text = Config.STOPS[i].name
		label.position = p + Vector3(0,2.6,0)
		label.font_size = 42
		label.pixel_size = 0.023
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.outline_size = 8
		add_child(label)

func _mat(color: Color) -> StandardMaterial3D:
	if not _materials.has(color):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = 1.0
		_materials[color] = m
	return _materials[color]

func _box(title: String, pos: Vector3, dimensions: Vector3, color: Color, solid: bool = false) -> void:
	var key := str(dimensions) + str(color)
	if not _meshes.has(key):
		var mesh := BoxMesh.new()
		mesh.size = dimensions
		mesh.material = _mat(color)
		_meshes[key] = mesh
	var instance := MeshInstance3D.new()
	instance.name = title
	instance.mesh = _meshes[key]
	instance.position = pos
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)
	if solid:
		var body := StaticBody3D.new()
		body.position = pos
		var shape := BoxShape3D.new()
		shape.size = dimensions
		var collider := CollisionShape3D.new()
		collider.shape = shape
		body.add_child(collider)
		add_child(body)

func _tree(pos: Vector3) -> void:
	for part in [0,1]:
		var key := "tree_%s" % part
		if not _meshes.has(key):
			var mesh := CylinderMesh.new()
			mesh.radial_segments = 7
			mesh.rings = 1
			mesh.top_radius = 0.23 if part == 0 else 0.1
			mesh.bottom_radius = 0.32 if part == 0 else 1.7
			mesh.height = 2.5 if part == 0 else 3.2
			mesh.material = _mat(Color("#96785a") if part == 0 else Color("#539968"))
			_meshes[key] = mesh
		var instance := MeshInstance3D.new()
		instance.mesh = _meshes[key]
		instance.position = pos + Vector3(0,1.25 if part == 0 else 3.5,0)
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(instance)
