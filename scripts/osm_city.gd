extends "res://scripts/zone.gd"
## Graph-backed city pilot. Real geometry from OpenStreetMap data (ODbL).
## Separate from the shipping grid: no legacy signal logic operates here.
const GraphScript := preload("res://scripts/road_graph.gd")
const VisualCity := preload("res://scripts/visual_city.gd")
const DistrictScenery := preload("res://scripts/district_scenery.gd")
const RoadDetail3D := preload("res://scripts/road_detail_3d.gd")
const MAP_PATH := "res://assets/zones/osm_city_v2/road_graph.tres"
var graph = GraphScript.new()
var _road: ShaderMaterial
var _ground: ShaderMaterial
var _wet := false

const StreetTextureCache := preload("res://scripts/street_texture_cache.gd")

func _street_material(road:bool)->ShaderMaterial:
	var mat:=ShaderMaterial.new()
	mat.shader=preload("res://assets/pho/street.gdshader")
	mat.set_shader_parameter("asphalt",road)
	mat.set_shader_parameter("surface_map",StreetTextureCache.get_texture(ASPHALT_ALBEDO if road else WallMaterials.CONCRETE_ALBEDO))
	mat.set_shader_parameter("rough_map",StreetTextureCache.get_texture(ASPHALT_ROUGHNESS))
	mat.set_shader_parameter("bump_map",StreetTextureCache.get_texture(ASPHALT_NORMAL, true))
	if not road:
		mat.set_shader_parameter("ground_mask",preload("res://assets/zones/osm_city_v2/ground_mask.png"))
		mat.set_shader_parameter("earth_map",StreetTextureCache.get_texture(EARTH))
		mat.set_shader_parameter("ground_bounds",Vector4(graph.bounds.position.x,graph.bounds.position.y,graph.bounds.end.x,graph.bounds.end.y))
	return mat

var _bay_labels: Array[Label3D] = []
const DeliveryPerson := preload("res://scripts/delivery_person.gd")
var delivery_people:Dictionary={}
var _spoken_stop:=-1
var _spoken_stage:=""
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

# Cold boot can opt into cooperative scene setup so the loading UI remains
# responsive. The ordinary zone/test entry point remains synchronous.
var defer_startup_build:=false
var startup_progress:=0.0
var startup_ready:=false
func _ready()->void:
	if not defer_startup_build:_build_zone()

func _build_zone()->void:
	_build_impl(false)

func build_startup_async()->void:
	if not startup_ready:await _build_impl(true)

func _build_impl(cooperative:bool)->void:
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
	startup_progress=.08
	var deadline:=Time.get_ticks_usec()+8000
	var root := get_node("OSMGeometry")
	for mesh in root.find_children("*","MeshInstance3D",true,false):
		if cooperative and Time.get_ticks_usec()>deadline:
			await get_tree().process_frame
			deadline=Time.get_ticks_usec()+8000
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
	startup_progress=.25
	var district:=DistrictScenery.new()
	district.name="DistrictScenery"
	add_child(district)
	if cooperative:await district.build(true)
	else:district.build()
	startup_progress=.52
	var remaster := Remaster.new()
	remaster.name = "VisualRemasterV3"
	add_child(remaster)
	var detail := VisualCity.new()
	detail.name = "VisualCityV2"
	add_child(detail)
	if cooperative:await detail.setup(graph,true)
	else:detail.setup(graph)
	var road_finish:=RoadDetail3D.new()
	road_finish.name="RoadDetail3D"
	add_child(road_finish)
	if cooperative:await road_finish.build(true)
	else:road_finish.build()
	startup_progress=.76
	if cooperative:await remaster.build(graph,detail.extra_lots,detail.real_infill_lots+detail.context_infill_lots,true,true)
	else:remaster.build(graph,detail.extra_lots,detail.real_infill_lots+detail.context_infill_lots,true)
	startup_progress=.90
	for i in graph.stops.size():
		if cooperative and Time.get_ticks_usec()>deadline:
			await get_tree().process_frame
			deadline=Time.get_ticks_usec()+8000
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
	startup_ready=true
	startup_progress=1.0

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
	var color := Color(str(stop.get("shop_color","#f59e0b"))) if pickup else Color("#14b8a6") if str(stop.kind)=="dropoff" else Color("#735db3")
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
	if pickup and stop.has("frontage_building"):
		var ring:Array=graph.footprints[int(stop.frontage_building)]
		var i:=int(stop.frontage_edge)
		var a:Vector3=graph.point_xz(ring[i])
		var b:Vector3=graph.point_xz(ring[(i+1)%ring.size()])
		var avail:=minf(facade.position.distance_to(a),facade.position.distance_to(b))*2.0-.25
		width=maxf(width,minf(4.6,avail))
	var dark:=Color("#233b42")
	var frame:=Color("#d6c3a2")
	var house_palette := [Color("#d4b093"),Color("#a5b9af"),Color("#c9a67a"),Color("#b3baca"),Color("#d5c1a0"),Color("#a5b8ca")]
	var house_color:Color=house_palette[int(stop.id)%house_palette.size()]
	var height:=float(graph.building_heights[int(stop.frontage_building)])
	var sign_pos:=Vector3(0,2.55,-.375)
	var board_dims:=Vector3(width,.48,.045)
	var sign_y:=2.55
	if str(stop.kind) in ["pickup","dropoff"]:
		var model_id:="bld_shophouse_old_colonial_01"
		var name:=str(stop.name).to_lower()
		if pickup:
			model_id="bld_grocery_taphoa_11"
			if "phở" in name or "bún" in name:model_id="bld_pho_restaurant_06"
			elif "cơm" in name:model_id="bld_com_tam_eatery_07"
			elif "bánh" in name:model_id="bld_banh_mi_shop_08"
			elif "cà phê" in name:model_id="bld_cafe_vintage_09"
		else:
			model_id=["bld_shophouse_old_colonial_01","bld_shophouse_old_tube_02","bld_shophouse_modern_03","bld_alley_house_15"][int(stop.id)%4]
		var path:="res://assets/antigravity_v1/models/buildings_shophouse/"+model_id+".glb"
		if pickup:
			var v2:="bldg_shop_convenience_24h"
			if "phở" in name or "bún" in name:v2="bldg_shop_pho"
			elif "cơm" in name:v2="bldg_shop_comtam"
			elif "cà phê" in name:v2="bldg_shop_cafe"
			elif "trà" in name:v2="bldg_shop_milktea"
			path="res://assets/visual_antigravity/buildings/"+str(stop.get("shop_facade",v2))+".glb"
		var model:=load(path).instantiate() as Node3D
		model.name="AntiFrontage"
		facade.add_child(model)
		var bounds:=AABB()
		var first:=true
		for m in model.find_children("*","MeshInstance3D",true,false):
			var mi:=m as MeshInstance3D
			var local:=model.global_transform.affine_inverse()*mi.global_transform
			var box:=local*mi.mesh.get_aabb()
			bounds=box if first else bounds.merge(box)
			first=false
		if not first:
			# Clip the building body into the real OSM wall, not into sidewalk:
			# use only the visible street facade. All dressing stays <= .34m.
			var scale_to:=Vector3(width/bounds.size.x,minf(height,6.4)/bounds.size.y,.65/bounds.size.z)
			model.scale=scale_to
			model.position=Vector3(-bounds.get_center().x*scale_to.x,-bounds.position.y*scale_to.y,-.33-bounds.position.z*scale_to.z)
			# Generic printed signs might imply another business name. In
			# the delivery shop replace that material and put the real named
			# fascia at the actual sign surface instead of floating another.
			var sb:=AABB()
			var found_sign:=false
			for n in model.find_children("*","MeshInstance3D",true,false):
				var mi:=n as MeshInstance3D
				for k in mi.mesh.get_surface_count():
					var mat=mi.get_active_material(k)
					if mat!=null and "sign" in mat.resource_name.to_lower():
						var arrays:=mi.mesh.surface_get_arrays(k)
						var vv:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
						if vv.is_empty():continue
						for vertex in vv:
							var p:Vector3=facade.global_transform.affine_inverse()*(mi.global_transform*vertex)
							sb=AABB(p,Vector3.ZERO) if not found_sign else sb.expand(p)
							found_sign=true
						mi.set_surface_override_material(k,_frontage_mat(color.darkened(.40)))
			if found_sign:
				sign_y=clampf(sb.end.y-.28,1.95,minf(height-.14,3.1))
				sign_pos=Vector3(0,sign_y,minf(-.375,sb.position.z-.027))
				board_dims=Vector3(minf(width,maxf(width*.88,sb.size.x)),.52,.045)


	# Keep one readable exact business/address title over model fascia;
	# no misleading generic storefront name for a named delivery destination.
	_frontage_box(facade,"SignBoard",sign_pos+Vector3(0,0,.025),board_dims,color.darkened(.45))
	# Keep a real small package shelf near the pickup entrance.
	if pickup:
		var shelf:=load("res://assets/muse_selected/street_prop_18_ke_hang_tap_hoa_LOD0.glb").instantiate() as Node3D
		shelf.name="WindowDisplay"
		facade.add_child(shelf)
		var bounds:=AABB()
		var first:=true
		for n in shelf.find_children("*","MeshInstance3D",true,false):
			var mi:=n as MeshInstance3D
			var box: AABB=(shelf.global_transform.affine_inverse()*mi.global_transform)*mi.mesh.get_aabb()
			bounds=box if first else bounds.merge(box)
			first=false
		if not first:
			var sc:=Vector3(.55/maxf(.01,bounds.size.x),.82/maxf(.01,bounds.size.y),.18/maxf(.01,bounds.size.z))
			shelf.scale=sc
			shelf.position=Vector3(.65-bounds.get_center().x*sc.x,-bounds.position.y*sc.y,-.26-bounds.get_center().z*sc.z)
		_frontage_box(facade,"Product2_6",Vector3(.6,.95,-.28),Vector3(.25,.20,.14),Color("#c1a176"))
	var sign:=Label3D.new()
	sign.name="DoorName"
	sign.text=str(stop.name)
	sign.font_size=52
	sign.pixel_size=minf(.0065,(width-.12)/maxf(1.0,ThemeDB.fallback_font.get_string_size(sign.text,HORIZONTAL_ALIGNMENT_LEFT,-1,52).x))
	sign.position=sign_pos-Vector3(0,0,.005)
	# Godot Label3D front normal +Z; rotate to face the storefront outward -Z.
	sign.rotation.y=PI
	sign.modulate=Color.WHITE
	sign.outline_size=3
	sign.visibility_range_end=65.0
	facade.add_child(sign)
	if str(stop.kind) in ["pickup","dropoff"]:
		var npc:=DeliveryPerson.new()
		npc.name="DeliveryPerson"
		facade.add_child(npc)
		# The bay is at least 1.44m out from wall. Keep the person to one
		# side of its entrance, off the travel lane, at the actual address.
		npc.setup(stop,Vector3(-.8,0,-.70))
		delivery_people[int(stop.id)]=npc

func delivery_spoken(index:int,stage:String)->bool:
	return _spoken_stop==index and _spoken_stage==stage

func begin_delivery_chat(index:int,stage:String)->bool:
	if not delivery_people.has(index):return false
	_spoken_stop=index
	_spoken_stage=stage
	delivery_people[index].say_hello()
	return true

func end_delivery_chat(index:int)->void:
	if delivery_people.has(index):delivery_people[index].exchange_parcel()
	_spoken_stop=-1
	_spoken_stage=""

func refresh_delivery_people(player_pos:Vector3,index:int,stage:String,customer:String,delta:float)->void:
	if _spoken_stop!=index or _spoken_stage!=stage:
		_spoken_stop=-1
		_spoken_stage=""
	for id in delivery_people:
		delivery_people[id].update_person(player_pos,id==index,customer if id==index else "",delta)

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
