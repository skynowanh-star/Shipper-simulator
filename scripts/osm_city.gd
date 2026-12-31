extends "res://scripts/zone.gd"
## Graph-backed city pilot. Real geometry from OpenStreetMap data (ODbL).
## Separate from the shipping grid: no legacy signal logic operates here.
const GraphScript := preload("res://scripts/road_graph.gd")
const VisualCity := preload("res://scripts/visual_city.gd")
const MAP_PATH := "res://assets/zones/osm_city_v2/road_graph.tres"
var graph = GraphScript.new()
var _road: StandardMaterial3D
var _bay_labels: Array[Label3D] = []
var _attribution_label: Label3D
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
		if "Building" in mi.name:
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
				_road = StandardMaterial3D.new()
				_road.albedo_texture = ASPHALT_ALBEDO
				_road.normal_enabled = true
				_road.normal_texture = ASPHALT_NORMAL
				_road.normal_scale = 0.55
				_road.roughness = 0.9
				_road.roughness_texture = ASPHALT_ROUGHNESS
				_road.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
			mi.material_override = _road
			if "Tile" in mi.name:
				mi.visibility_range_end = 300.0
				mi.visibility_range_end_margin = 25.0
	_build_facades()
	var detail := VisualCity.new()
	detail.name = "VisualCityV2"
	add_child(detail)
	detail.setup(graph)
	for i in graph.stops.size():
		_build_bay(i)
	# Attribution visible in scene; must also be accessible from any shipped map UI.
	var l := Label3D.new()
	l.name = "MapAttribution"
	l.text = "© OpenStreetMap contributors • ODbL"
	l.font_size = 28
	l.pixel_size = 0.008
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

## Temporary lightweight facade detail until modular Vietnamese street assets are ready.
## Single instanced mesh per detail group, no new colliders or high-res textures.
func _build_facades() -> void:
	var windows: Array[Dictionary] = []
	var trim: Array[Dictionary] = []
	var palette := [Color("#167c70"),Color("#d9653b"),Color("#b84444"),Color("#d48b28"),Color("#2c6fb2")]
	for i in graph.footprints.size():
		var poly: Array=graph.footprints[i]
		var h := float(graph.building_heights[i]) if i<graph.building_heights.size() else 6.0
		var area := 0.0
		for j in poly.size():
			var a:Vector3=graph.point_xz(poly[j])
			var b:Vector3=graph.point_xz(poly[(j+1)%poly.size()])
			area+=a.x*b.z-b.x*a.z
		for j in poly.size():
			var a:Vector3=graph.point_xz(poly[j])
			var b:Vector3=graph.point_xz(poly[(j+1)%poly.size()])
			var length:=a.distance_to(b)
			if length<4.0:continue
			var d:Vector3=(b-a).normalized()
			var outward:=Vector3(d.z,0,-d.x)*signf(area)
			var center:Vector3=a.lerp(b,.5)
			var road:Dictionary=graph.nearest_edge(center)
			var frontage:=not road.is_empty() and float(road.distance)<14.0 and outward.dot((road.anchor as Vector3)-center)>0.0
			var yaw:=atan2(-d.z,d.x)
			var cut:=mini(4,maxi(1,int(length/3.6)))
			var floors:=mini(4,maxi(0,int(h/3.0)-1))
			for floor_idx in floors:
				for k in cut:
					if windows.size()>=650:break
					var q:=a.lerp(b,float(k+1)/float(cut+1))+outward*.075+Vector3.UP*(4.2+float(floor_idx)*3.0)
					if q.y+0.6>=h:continue
					var basis:=Basis(Vector3.UP,yaw).scaled(Vector3(1.25,1.25,.06))
					windows.append({"transform":Transform3D(basis,q),"color":Color("#435c67").lightened(float((i+j+k)%4)*.06)})
			if frontage and trim.size()<110:
				# Neutral Vietnamese-style storefront stripe and shallow awning.
				var q:=center+outward*.28+Vector3.UP*2.65
				var basis:=Basis(Vector3.UP,yaw).scaled(Vector3(minf(length-.7,4.5),.45,.55))
				trim.append({"transform":Transform3D(basis,q),"color":palette[(i+j)%palette.size()]})
	_make_details("FacadeWindows",windows)
	_make_details("FacadeAwnings",trim)

func _make_details(title:String,items:Array[Dictionary])->void:
	if items.is_empty():return
	var mesh:=BoxMesh.new()
	mesh.size=Vector3.ONE
	var mat:=StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo=true
	mat.roughness=.8
	var mm:=MultiMesh.new()
	mm.transform_format=MultiMesh.TRANSFORM_3D
	mm.use_colors=true
	mm.mesh=mesh
	mm.instance_count=items.size()
	for i in items.size():
		mm.set_instance_transform(i,items[i].transform)
		mm.set_instance_color(i,items[i].color)
	var mi:=MultiMeshInstance3D.new()
	mi.name=title
	mi.multimesh=mm
	mi.material_override=mat
	mi.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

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
	var color := Color("#f59e0b") if index < 4 else Color("#14b8a6") if index < 8 else Color("#735db3")
	var bay := MeshInstance3D.new()
	bay.name = "Bay_%d" % index
	var mesh := BoxMesh.new()
	mesh.size = Vector3(1.45,0.05,3.6)
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	mesh.material = material
	bay.mesh = mesh
	bay.position = p+Vector3.UP*0.06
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
	add_child(label)
	_bay_labels.append(label)

func get_stop_positions() -> PackedVector3Array:
	var pts := PackedVector3Array()
	for i in 8:
		pts.append(graph.stop_at(i))
	return pts

func get_spawn() -> Transform3D:
	var d: Vector3 = graph.point_xz(graph.stops[11].approach_xz)
	return Transform3D(Basis(Vector3.UP,atan2(-d.x,-d.z)),graph.stop_at(11))

func has_traffic() -> bool:
	# Intentional pilot gate; never apply imaginary grid signals to OSM intersections.
	return false

func set_rain_wetness(wet: bool) -> void:
	if _road != null:
		_road.roughness = 0.42 if wet else 0.9
		_road.albedo_color = Color("#cad0d5") if wet else Color.WHITE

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
