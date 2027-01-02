extends Node3D
## Compact urban two-pump filling station at the existing OSM service bay.
## Decoration only: no changes to the road graph, stop location, interactions or collision.
const CANOPY = preload("res://assets/runtime_visuals/road_details/street_details/prop_gas_station_canopy.glb")
const OSM_SITE := Vector3(7.428818778, 0.0, 25.075906695)
const SITE_YAW := 2.346363
const BRAND := "XĂNG DẦU NAM VIỆT"
const WIDTH := 5.4

func build(site: Vector3, fuel_price: int) -> bool:
	# This layout is measured for stop #8 only. Never spawn at an unvalidated site.
	if site.distance_to(OSM_SITE) > 0.12:
		return false
	name = "UrbanFuelStation"
	position = site
	rotation.y = SITE_YAW
	var canopy := CANOPY.instantiate() as Node3D
	canopy.name = "TexturedCanopyAndPumps"
	canopy.position = Vector3(0, 0.035, 1.61)
	canopy.scale = Vector3(0.58, 0.76, 0.48)
	add_child(canopy)
	# Concrete apron begins behind the road edge. No raised collision or road lip.
	_box("ConcreteApron", Vector3(0, 0.007, 1.37), Vector3(WIDTH, 0.014, 3.28), Color("#a9a9a3"))
	_box("ApronEntrance", Vector3(0, 0.024, -0.23), Vector3(5.1, 0.008, 0.075), Color("#d3c37a"))
	for side: int in [-1, 1]:
		_box("PumpIsland%d" % side, Vector3(side * 1.67, 0.045, 1.61), Vector3(0.78, 0.09, 0.83), Color("#c8c6bb"))
		_box("IslandStripe%d" % side, Vector3(side * 1.67, 0.096, 1.18), Vector3(0.76, 0.012, 0.09), Color("#eac54e"))
	# Small glazed cashier cabin behind central clear motorcycle bay.
	_box("KioskBody", Vector3(0.05, 1.18, 3.49), Vector3(1.45, 2.36, 0.78), Color("#e3dec8"))
	_box("KioskRoof", Vector3(0.05, 2.43, 3.49), Vector3(1.53, 0.15, 0.87), Color("#19456d"))
	_box("KioskWindow", Vector3(0.05, 1.48, 3.096), Vector3(1.15, 0.72, 0.035), Color("#496a76"))
	_box("KioskCounter", Vector3(0.05, 1.08, 3.02), Vector3(1.18, 0.07, 0.26), Color("#bbb7a7"))
	_sign("CashierSign", "THU NGÂN", Vector3(0.05, 2.13, 3.088), 0.0035, Color("#ffffff"))
	# Roof-level name is larger than labels and uses existing Vietnamese font.
	_box("BrandFascia", Vector3(0, 3.94, 0.348), Vector3(5.27, 0.32, 0.055), Color("#123f68"))
	_sign("StationName", BRAND, Vector3(0, 3.94, 0.312), 0.010, Color("#ffffff"))
	# Price column off the central approach. No false real-world price or trademark.
	_box("PriceBoardPole", Vector3(-2.34, 0.72, 0.9), Vector3(0.11, 1.44, 0.11), Color("#414849"))
	_box("PriceBoard", Vector3(-2.34, 1.73, 0.9), Vector3(0.69, 0.75, 0.085), Color("#16436e"))
	_sign("FuelGradePrice", "XĂNG\n%d đ/L" % fuel_price, Vector3(-2.34, 1.74, 0.85), 0.0036, Color("#fff7bd"))
	return true

func _box(node_name: String, p: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.84
	mi.material_override = mat
	mi.position = p
	add_child(mi)
	return mi

func _sign(node_name: String, title: String, p: Vector3, pixels: float, color: Color) -> void:
	var label := Label3D.new()
	label.name = node_name
	label.text = title
	label.font_size = 36
	label.pixel_size = pixels
	label.outline_size = 0
	label.modulate = color
	label.position = p
	label.rotation.y = PI
	# Station signage adheres to the front, never floats toward the camera.
	label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	add_child(label)
