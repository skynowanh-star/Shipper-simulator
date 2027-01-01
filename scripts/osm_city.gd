extends "res://scripts/zone.gd"
## Graph-backed city pilot. Real geometry from OpenStreetMap data (ODbL).
## Separate from the shipping grid: no legacy signal logic operates here.
const GraphScript := preload("res://scripts/road_graph.gd")
const VisualCity := preload("res://scripts/visual_city.gd")
const MAP_PATH := "res://assets/zones/osm_city_v2/road_graph.tres"
var graph = GraphScript.new()
var _road: ShaderMaterial
var _ground: ShaderMaterial
var _wet := false

func _street_material(road:bool)->ShaderMaterial:
	var mat:=ShaderMaterial.new()
	mat.shader=preload("res://assets/pho/street.gdshader")
	mat.set_shader_parameter("asphalt",road)
	mat.set_shader_parameter("surface_map",ASPHALT_ALBEDO if road else CONCRETE)
	mat.set_shader_parameter("rough_map",ASPHALT_ROUGHNESS)
	mat.set_shader_parameter("bump_map",ASPHALT_NORMAL)
	if not road:
		mat.set_shader_parameter("ground_mask",preload("res://assets/zones/osm_city_v2/ground_mask.png"))
		mat.set_shader_parameter("earth_map",EARTH)
		mat.set_shader_parameter("ground_bounds",Vector4(graph.bounds.position.x,graph.bounds.position.y,graph.bounds.end.x,graph.bounds.end.y))
	return mat

var _bay_labels: Array[Label3D] = []
var _attribution_label: Label3D
var _frontage_materials: Dictionary = {}
const PLASTER := preload("res://assets/visual_v3/plaster.png")
const CONCRETE := preload("res://assets/visual_v3/concrete.png")
const ROOF := preload("res://assets/visual_v3/roof.png")
const EARTH := preload("res://assets/visual_v3/earth.png")
const Remaster := preload("res://scripts/visual_remaster.gd")
const WallMaterials := preload("res://scripts/wall_materials.gd")
const ASPHALT_ALBEDO := preload("res://assets/vendor/polyhaven/asphalt_02/albedo.png")
const ASPHALT_NORMAL := preload("res://assets/vendor/polyhaven/asphalt_02/normal.png")
const ASPHALT_ROUGHNESS := preload("res://assets/vendor/polyhaven/asphalt_02/roughness.png")
const BENCH_SCENE := preload("res://assets/vendor/kaykit_citybits/bench.gltf")
const DUMPSTER_SCENE := preload("res://assets/vendor/kaykit_citybits/dumpster.gltf")

func _build_zone() -> void:
	if not graph.load_data(MAP_PATH):
		push_error("OSM city graph missing or invalid")
		return
	extent = minf(graph.bounds.size.x,graph.bounds.size.y) * 0.5 - 1.0
	var span := extent*2.0
	# Flat ground collision. Road mesh is decoration; buildings have mesh-exact wall collisions.
	_collider_box("GroundCollision",Vector3(0,-0.5,0),Vector3(span+24,1,span+24))
	for sign_value in [-1.0,1.0]:
		_solid("MapBoundary",Vector3(sign_value*extent,0.7,0),Vector3(0.5,1.4,span),Color("#d6bca0"))
		_solid("MapBoundary",Vector3(0,0.7,sign_value*extent),Vector3(span,1.4,0.5),Color("#d6bca0"))
	var root := get_node("OSMGeometry")
	for mesh in root.find_children("*","MeshInstance3D",true,false):
		var mi := mesh as MeshInstance3D
		if "Terrain" in mi.name:
			if _ground==null:_ground=_street_material(false)
			mi.material_override=_ground
		if "Building" in mi.name:
			var key := "roof" if "Roof" in mi.name else "wall"
			if not _frontage_materials.has(key):
				var material := StandardMaterial3D.new()
				material.albedo_texture = ROOF if key=="roof" else PLASTER
				material.albedo_color = Color("#b1ada2") if key=="roof" else Color("#d5cec0")
				material.uv1_triplanar = true
				material.uv1_world_triplanar = true
				material.uv1_scale = Vector3.ONE*.55
				material.roughness = .91
				if key=="wall":WallMaterials.apply(material)
				_frontage_materials[key] = material
			mi.material_override = _frontage_materials[key]
			if "Tile" in mi.name:
				mi.visibility_range_end = 280.0
				mi.visibility_range_end_margin = 25.0
			var shape := mi.mesh.create_trimesh_shape()
			shape.backface_collision = true
			var body := StaticBody3D.new()
			body.name = "OSMBuildingCollision_%s" % mi.name
			mi.add_child(body)
			var cs := CollisionShape3D.new()
			cs.shape = shape
			body.add_child(cs)
		if "Roads" in mi.name:
			if _road == null:
				_road = _street_material(true)
			mi.material_override = _road
			if "Tile" in mi.name:
				mi.visibility_range_end = 300.0
				mi.visibility_range_end_margin = 25.0
	var remaster := Remaster.new()
	remaster.name = "VisualRemasterV3"
	add_child(remaster)
	var detail := VisualCity.new()
	detail.name = "VisualCityV2"
	add_child(detail)
	detail.setup(graph)
	remaster.build(graph,detail.extra_lots,detail.real_infill_lots+detail.context_infill_lots)
	for i in graph.stops.size():
		_build_bay(i)
	# Attribution visible in scene; must also be accessible from any shipped map UI.
	var l := Label3D.new()
	l.name = "MapAttribution"
	l.text = "© OpenStreetMap contributors • ODbL"
	l.font_size = 20
	l.pixel_size = 0.003
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.position = graph.stop_at(11) + Vector3.UP*3.3
	add_child(l)
	_attribution_label = l

func _build_furniture() -> void:
	for i in mini(graph.street_furniture.size(),18):
		var site: Dictionary=graph.street_furniture[i]
		var p: Vector3=graph.point_xz(site.position_xz)
		var d: Vector3=graph.point_xz(site.approach_xz)
		var bench:=i%3 != 0
		var prop := (BENCH_SCENE if bench else DUMPSTER_SCENE).instantiate() as Node3D
		add_child(prop)
		prop.position=p+Vector3.UP*.05
		prop.rotation.y=atan2(-d.x,-d.z)+PI*.5
		prop.scale=Vector3.ONE*(4.0 if bench else 2.5)
		var shape := BoxShape3D.new()
		shape.size=Vector3(.65,.45,1.6) if bench else Vector3(.9,.8,1.45)
		var body:=StaticBody3D.new()
		body.position=p+Vector3.UP*(shape.size.y*.5+.05)
		body.rotation.y=atan2(-d.x,-d.z)
		var cs:=CollisionShape3D.new()
		cs.shape=shape
		body.add_child(cs)
		add_child(body)

func _collider_box(title: String,pos: Vector3,dims: Vector3) -> void:
	var body := StaticBody3D.new()
	body.name = title
	body.position = pos
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = dims
	cs.shape = box
	body.add_child(cs)
	add_child(body)

func _build_bay(index: int) -> void:
	var stop: Dictionary = graph.stops[index]
	var p: Vector3 = graph.stop_at(index)
	var dir: Vector3 = graph.point_xz(stop.approach_xz)
	var pickup:=str(stop.kind)=="pickup"
	var color := Color("#f59e0b") if pickup else Color("#14b8a6") if str(stop.kind)=="dropoff" else Color("#735db3")
	# Real front-door apron from the known road approach; paint only, not a new
	# shortcut or collision. Keeps the path legible in grassy/earthen gaps.
	var anchor:Vector3=graph.point_xz(stop.anchor_xz)
	var span:=Vector2(p.x-anchor.x,p.z-anchor.z).length()
	if span>1.0 and span<18.0:
		var apron:=MeshInstance3D.new()
		var apron_mesh:=BoxMesh.new()
		apron_mesh.size=Vector3(1.6,.025,span+1.1)
		var apron_mat:=StandardMaterial3D.new()
		apron_mat.albedo_texture=CONCRETE
		apron_mat.albedo_color=Color("#c6c0b2")
		apron_mat.uv1_triplanar=true
		apron_mat.uv1_world_triplanar=true
		apron_mat.uv1_scale=Vector3.ONE*.65
		apron_mat.roughness=.9
		apron_mesh.material=apron_mat
		apron.mesh=apron_mesh
		apron.position=p.lerp(anchor,.5)+Vector3.UP*.018
		apron.rotation.y=atan2(-(anchor-p).x,-(anchor-p).z)
		apron.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(apron)
	var bay := MeshInstance3D.new()
	bay.name = "Bay_%d" % index
	var mesh := BoxMesh.new()
	mesh.size = Vector3(1.25,0.012,3.3)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("#888176")
	material.albedo_texture = CONCRETE
	bay.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for side in [-1.,1.]:
		var stripe:=MeshInstance3D.new()
		var line:=BoxMesh.new()
		line.size=Vector3(.045,.003,3.22)
		var paint:=StandardMaterial3D.new()
		paint.albedo_color=color.lerp(Color("#ede2c2"),.38)
		line.material=paint
		stripe.mesh=line
		stripe.position=Vector3(.592*side,.008,0)
		stripe.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bay.add_child(stripe)
	material.roughness = .92
	mesh.material = material
	bay.mesh = mesh
	bay.position = p+Vector3.UP*0.055
	bay.rotation.y = atan2(-dir.x,-dir.z)
	add_child(bay)
	var label := Label3D.new()
	label.name = "StopLabel_%d" % index
	label.text = str(stop.name)
	label.position = p + Vector3.UP * 2.7
	label.pixel_size = 0.0075
	label.font_size = 28
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.outline_size = 8
	label.modulate = color.lightened(0.18)
	if stop.has("frontage_xz"):
		# The permanent name belongs on the real façade; bay itself remains a
		# subtle parking marker, not a floating shop in the road.
		label.text = "LẤY HÀNG" if pickup else "GIAO HÀNG"
		_build_delivery_frontage(stop,color,pickup)
	add_child(label)
	_bay_labels.append(label)

## Small wall-attached doorway/awning/sign fitted to the chosen building side.
## Existing OSM wall remains the physical collider; no new obstruction at curb.
func _frontage_mat(color: Color) -> StandardMaterial3D:
	if not _frontage_materials.has(color):
		var m:=StandardMaterial3D.new()
		m.albedo_color=color
		m.roughness=.78
		_frontage_materials[color]=m
	return _frontage_materials[color]

func _frontage_box(parent: Node3D, title: String, p: Vector3, dims: Vector3, color:Color) -> void:
	var mi:=MeshInstance3D.new()
	mi.name=title
	var mesh:=BoxMesh.new()
	mesh.size=dims
	mi.mesh=mesh
	mi.material_override=_frontage_mat(color)
	mi.position=p
	mi.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end=70.0
	parent.add_child(mi)

func _build_delivery_frontage(stop: Dictionary,color:Color,pickup:bool) -> void:
	var facade:=Node3D.new()
	facade.name="DeliveryFrontage_%d"%int(stop.id)
	var outward:Vector3=graph.point_xz(stop.frontage_outward_xz)
	facade.position=graph.point_xz(stop.frontage_xz)
	# Local -Z faces street, all decor extrudes only 0.1–0.35m from wall.
	facade.rotation.y=atan2(-outward.x,-outward.z)
	add_child(facade)
	var width:=minf(float(stop.frontage_width_m),2.7)
	var dark:=Color("#233b42")
	var frame:=Color("#d6c3a2")
	var house_palette := [Color("#d4b093"),Color("#a5b9af"),Color("#c9a67a"),Color("#b3baca"),Color("#d5c1a0"),Color("#a5b8ca")]
	var house_color:Color=house_palette[int(stop.id)%house_palette.size()]
	var height:=float(graph.building_heights[int(stop.frontage_building)])
	# A fitted ground-level façade strip and upper window modules add visual
	# identity without extruding into the actual parking/entrance clearance.
	_frontage_box(facade,"FacadeTrim",Vector3(0,minf(height,3.0)*.5,-.015),Vector3(width,minf(height,3.0),.035),house_color)
	_frontage_box(facade,"DoorFrame",Vector3(0,1.13,-.035),Vector3(width,2.26,.09),frame)
	_frontage_box(facade,"DoorPanel",Vector3(0,1.06,-.09),Vector3(width-.16,2.12,.07),Color("#36535b") if pickup else Color("#71544a"))
	_frontage_box(facade,"DoorDivider",Vector3(0,1.06,-.145),Vector3(.065,2.12,.035),dark)
	_frontage_box(facade,"DoorHandle",Vector3(.2,1.03,-.16),Vector3(.07,.19,.04),Color("#d6c3a2"))
	_frontage_box(facade,"SignBoard",Vector3(0,2.55,-.095),Vector3(width,.48,.14),color.darkened(.45))
	if pickup:
		_frontage_box(facade,"Awning",Vector3(0,2.23,-.18),Vector3(width,.09,.34),color)
		for i in 5:
			if i%2==0:_frontage_box(facade,"AwningStripe%d"%i,Vector3((i+.5)*width/5-width*.5,2.18,-.355),Vector3(width/5,.14,.025),Color("#faf2d8"))
	for floor_idx in 2:
		var y:=3.75+float(floor_idx)*2.45
		if y+.62>height:break
		_frontage_box(facade,"UpperTrim%d"%floor_idx,Vector3(0,y,-.025),Vector3(width,1.48,.05),house_color)
		_frontage_box(facade,"UpperWindow%d"%floor_idx,Vector3(0,y,-.07),Vector3(width*.78,1.18,.09),frame)
		_frontage_box(facade,"UpperGlass%d"%floor_idx,Vector3(0,y,-.13),Vector3(width*.69,1.03,.04),Color("#476778"))
		_frontage_box(facade,"WindowMullion%d"%floor_idx,Vector3(0,y,-.16),Vector3(.055,1.03,.02),frame)
		_frontage_box(facade,"WindowSill%d"%floor_idx,Vector3(0,y-.63,-.12),Vector3(width*.84,.10,.22),frame)
	var sign:=Label3D.new()
	sign.name="DoorName"
	sign.text=str(stop.name)
	sign.font_size=32
	sign.pixel_size=minf(.0034,(width-.10)/maxf(1.0,float(sign.text.length())*18.0))
	sign.position=Vector3(0,2.55,-.178)
	# Godot Label3D front normal +Z; rotate to face the storefront outward -Z.
	sign.rotation.y=PI
	sign.modulate=Color.WHITE
	sign.outline_size=3
	sign.visibility_range_end=65.0
	facade.add_child(sign)

func get_stop_positions() -> PackedVector3Array:
	var pts := PackedVector3Array()
	for stop in graph.stops:
		if str(stop.kind) in ["pickup","dropoff"]:pts.append(graph.stop_at(int(stop.id)))
	return pts

func get_spawn() -> Transform3D:
	var d: Vector3 = graph.point_xz(graph.stops[11].approach_xz)
	return Transform3D(Basis(Vector3.UP,atan2(-d.x,-d.z)),graph.stop_at(11))

func has_traffic() -> bool:
	# Intentional pilot gate; never apply imaginary grid signals to OSM intersections.
	return false

func set_rain_wetness(wet: bool) -> void:
	if wet==_wet:return
	_wet=wet
	for mat in [_road,_ground]:
		if mat!=null:mat.set_shader_parameter("wet",1.0 if wet else 0.0)

func update_stop_labels(player_pos: Vector3, camera_pos: Vector3, active_idx: int) -> void:
	for i in _bay_labels.size():
		var label := _bay_labels[i]
		var distance := player_pos.distance_to(label.global_position)
		label.visible = distance < (45.0 if i==active_idx else 22.0) and camera_pos.distance_to(label.global_position)>2.3
		if label.visible:
			label.scale=Vector3.ONE*clampf((distance-2.3)/9.0,.45,1.0)
	if is_instance_valid(_attribution_label):
		_attribution_label.visible=player_pos.distance_to(_attribution_label.global_position)<14.0 and camera_pos.distance_to(_attribution_label.global_position)>2.5

func set_night_lights(enabled:bool)->void:
	var detail:=get_node_or_null("VisualCityV2")
	if detail!=null:detail.set_night_lights(enabled)
	var remaster:=get_node_or_null("VisualRemasterV3")
	if remaster!=null:remaster.set_evening(enabled)
