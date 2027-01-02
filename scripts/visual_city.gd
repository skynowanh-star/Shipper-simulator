extends Node3D
## Tile-batched visual city; solid building bodies and graph remain authoritative.
## Decorative street objects may not block delivery bays.
const ROOT := "res://assets/runtime_visuals/"
const BUILDINGS := [
	"kho_nho_giao_hang_1f","nha_ong_dan_cu_3f","shophouse_banh_mi_2f",
	"shophouse_cafe_hem_3f","shophouse_com_tam_3f","shophouse_nha_thuoc_3f",
	"shophouse_pho_bo_4f","shophouse_sua_xe_2f","shophouse_tap_hoa_3f","shophouse_tra_sua_4f",
]
const VARIETY_BUILDINGS := [
	"facade_cho_truyen_thong_1f","facade_hem_quan_an_nho_2f","facade_kho_hang_logistics_1f",
	"facade_nha_cu_phap_2f","facade_nha_moi_hien_dai_4f","facade_nha_ong_ban_cong_3f",
	"facade_nha_ong_gac_lung_2f","facade_nha_pho_tiem_banh_3f","facade_tap_hoa_goc_2f",
]
const VARIETY_PEOPLE := [
	"npc_ba_ngoai_cho","npc_chu_tho_xay_kho","npc_co_ban_hang_rong","npc_nam_cong_so",
	"npc_nam_thanh_nien_the_thao","npc_nu_sinh_vien","npc_nu_van_phong","npc_ong_chu_huu_tri",
]
const PROPS := ["prop_power_pole_saigon","prop_street_tree_saigon","prop_banh_mi_cart","prop_signboard_vertical","prop_kaykit_delivery_crates_cc0","prop_kaykit_bench_cc0","prop_kaykit_dumpster_cc0"]
const ROAD_PROPS := ["utility_pole_wires_vn","street_lamp_modern_vn","prop_trash_bin_vn","prop_street_vendor_cart","prop_eatery_table_stools","prop_parked_motorbike_curved","prop_urban_tree_bush","prop_terracotta_planter","prop_street_fence_railing","drain_manhole_grate"]
const PEOPLE := ["npc_pedestrian_office","npc_pedestrian_student","npc_pedestrian_non_la"]
# Reviewed Antigravity pack is a local visual candidate. Existing geometry,
# collision footprints, delivery addresses and graph stay authoritative.
const ANTI_ROOT:="res://assets/antigravity_v1/models/"
const V2_ROOT:="res://assets/visual_antigravity/"
const V2_HOUSES:=[
	"bldg_tubehouse_old_4f","bldg_tubehouse_modern_4f","bldg_tubehouse_colonial_3f",
	"bldg_tubehouse_mint_3f","bldg_tubehouse_narrow_5f","bldg_shop_comtam",
	"bldg_shop_cafe","bldg_shop_milktea","bldg_shop_convenience_24h",
	"bldg_shop_motorbike_repair","bldg_shop_pho","bldg_boarding_alley",
]
const ANTI_HOUSES:=[
	"bld_grocery_taphoa_11","bld_pho_restaurant_06","bld_shophouse_modern_03",
	"bld_shophouse_old_colonial_01","bld_shophouse_modern_04","bld_shophouse_old_tube_02",
	"bld_alley_house_15","bld_banh_mi_shop_08","bld_minimart_12",
	"bld_com_tam_eatery_07","bld_cafe_vintage_09","bld_cafe_modern_10",
	"bld_tube_narrow_05","bld_guesthouse_nhanghi_13","bld_pharmacy_clinic_14",
]
var _style_catalog:Dictionary={}
func _anti_house(style:int,pos:Vector3)->String:
	# District-specific deterministic seed: houses don't repeat as cloned streets.
	var seed:=posmod(int(hash(Vector2i(floori(pos.x*2),floori(pos.z*2))))+style*73,2147483647)
	var edge:Dictionary=graph.nearest_edge(pos)
	var width:float=float(edge.edge.width_m) if not edge.is_empty() else 4.0
	var district:="commercial" if width>5.6 else ("alley" if width<3.4 else "residential")
	var v2:=seed%2==0
	var key:="v2" if v2 else "v1"
	var names:Array=_style_catalog.get(key,V2_HOUSES if v2 else ANTI_HOUSES)
	var pools:Dictionary=_style_catalog.get("districts",{})
	var pool:Array=pools.get(district,{}).get(key,[])
	var index:=posmod(floori(float(seed)/2.0),names.size())
	if not pool.is_empty():index=clampi(int(pool[posmod(seed,pool.size())]),0,names.size()-1)
	var path:=V2_ROOT+"lod/buildings/"+str(names[index])+"_lod1.glb" if v2 else ANTI_ROOT+"buildings_shophouse/"+str(names[index])+".glb"
	return path if ResourceLoader.exists(path) else ANTI_ROOT+"buildings_shophouse/"+ANTI_HOUSES[style%ANTI_HOUSES.size()]+".glb"
func _lod_path(path:String)->String:
	if path.begins_with(ANTI_ROOT):return path.replace("/models/","/lod/").replace(".glb","_lod2.glb")
	if path.begins_with(V2_ROOT):return path.replace("_lod1.glb","_lod2.glb")
	return path.replace("/buildings/","/lod/").replace(".glb","_lod1.glb")
const TILE_SIZE := 110.0
const DETAIL_DISTANCE := 140.0
var graph: RefCounted
var player: Node3D
var _mesh_cache: Dictionary = {}
var _batches: Dictionary = {}
var _tiles: Dictionary = {}
var _pedestrians: Array[Dictionary] = []
var _walking_sites: Array = []
var extra_lots: Array[Dictionary] = []
var real_infill_lots: Array[Dictionary] = []
var context_infill_lots: Array[Dictionary] = []
var _pedestrian_timer := 0.0
const PopulationProfile := preload("res://scripts/population_profile.gd")
const DistrictArchitecture := preload("res://scripts/district_architecture.gd")
const DistrictAvenue := preload("res://scripts/district_avenue.gd")
var district_avenue:=DistrictAvenue.new()
var district_architecture:RefCounted
var _district_batches:Dictionary={}
var _canopy_batches:Dictionary={}
var _walk_safety:Dictionary={}
var _pedestrian_goal:=0
var _ticks := .25
var _street_batches: Dictionary={}
var _last_view:=Vector3.INF
var _last_tier:=-1
var placed_facades := 0
var placed_props := 0
var planted_greenery := 0
var planted_trunks := 0
var facade_types_used: Dictionary = {}
var people_types_used: Dictionary = {}
var facility_facades: Dictionary = {}
var _lamp_positions: Array[Vector3] = []
var _night := false
var _lights: Array[OmniLight3D] = []

func setup(g: RefCounted, cooperative:bool=false) -> void:
	set_process(false)
	graph = g
	var cfg:Variant=JSON.parse_string(FileAccess.get_file_as_string("res://data/city_asset_catalog.json"))
	if cfg is Dictionary:_style_catalog=cfg
	if cooperative:await _make_frontage(true)
	else:_make_frontage()
	district_architecture=DistrictArchitecture.new()
	if cooperative:await district_architecture.build(self,true)
	else:district_architecture.build(self)
	# Share the real geometry coverage with the nearby pane decorator so
	# it does not duplicate the existing GLB balcony and window railings.
	var facade_details=get_parent().get_node_or_null("DistrictScenery/DistrictFacadeDetails")
	if facade_details!=null:facade_details.start_with_coverage(district_architecture)
	if cooperative:await _make_street_props(true)
	else:_make_street_props()
	if cooperative:await _make_lane_markings(true)
	else:_make_lane_markings()
	if cooperative:await _load_population(true)
	else:_load_population()
	if cooperative:await _load_real_infill(true)
	else:_load_real_infill()
	if cooperative:await _load_frontage_fences(true)
	else:_load_frontage_fences()
	if cooperative:await _load_district_greenery(true)
	else:_load_district_greenery()
	if cooperative:await _load_qa150_greenery(true)
	else:_load_qa150_greenery()
	# Antigravity full houses already contain their own balconies and shops.
	if cooperative:await _finish_batches(true)
	else:_finish_batches()
	_make_pedestrians()
	for i in 3:
		var light := OmniLight3D.new()
		light.light_color=Color("#ffd6a2")
		light.light_energy=2.3
		light.omni_range=8.5
		light.shadow_enabled=false
		light.visible=false
		add_child(light)
		_lights.append(light)
	set_process(true)

## Bake the scene's relative transforms once. Materials/mesh resources are shared.
func _mesh_data(path: String) -> Dictionary:
	if _mesh_cache.has(path):
		return _mesh_cache[path]
	var packed := load(path) as PackedScene
	if packed == null:
		return {}
	var root := packed.instantiate() as Node3D
	var meshes: Array[Dictionary] = []
	var bounds := AABB()
	var first := true
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		var xform := mi.transform
		var ancestor := mi.get_parent()
		while ancestor is Node3D and ancestor != root:
			xform = ancestor.transform * xform
			ancestor = ancestor.get_parent()
		xform = root.transform * xform
		var box := xform * mi.mesh.get_aabb()
		bounds = box if first else bounds.merge(box)
		first = false
		meshes.append({"mesh":mi.mesh,"xform":xform,"material":mi.material_override})
	root.free()
	var result := {"meshes":meshes,"aabb":bounds}
	_mesh_cache[path] = result
	return result

func _tile_id(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x/TILE_SIZE),floori(p.z/TILE_SIZE))

func _queue(path: String, xf: Transform3D, lod_group: String = "shared") -> void:
	var data := _mesh_data(path)
	if data.is_empty():return
	var tile := _tile_id(xf.origin)
	for idx in data.meshes.size():
		var entry: Dictionary = data.meshes[idx]
		var key := "%d:%d:%s:%s:%d" % [tile.x,tile.y,lod_group,path,idx]
		if not _batches.has(key):
			_batches[key] = {"tile":tile,"group":lod_group,"path":path,"mesh":entry.mesh,"shade":"/buildings/" in path or "/buildings_shophouse/" in path or "/buildings_service/" in path or "/props/tree_" in path or "/vegetation/" in path or "/pho/" in path,"material":entry.material,"transforms":[]}
		_batches[key].transforms.append(xf*entry.xform)

func _finish_batches(cooperative:bool=false) -> void:
	var deadline:=Time.get_ticks_usec()+8000
	for batch in _batches.values():
		if cooperative and Time.get_ticks_usec()>deadline:
			await get_tree().process_frame
			deadline=Time.get_ticks_usec()+8000
		var tile_id: Vector2i = batch.tile
		if not _tiles.has(tile_id):
			var holder := Node3D.new()
			holder.name = "VisualTile_%d_%d" % [tile_id.x,tile_id.y]
			holder.visible=false
			add_child(holder)
			_tiles[tile_id] = holder
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = batch.mesh
		mm.instance_count = batch.transforms.size()
		for i in batch.transforms.size():
			mm.set_instance_transform(i,batch.transforms[i])
		var inst := MultiMeshInstance3D.new()
		inst.multimesh = mm
		inst.material_override = batch.material
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if batch.shade and not str(batch.group).ends_with("far") and not str(batch.group).begins_with("canopy_far") else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var group_name: String=str(batch.group)
		if group_name.begins_with("foliage") and ("/veg_sidewalk_planter_" in str(batch.path) or "/veg_bougainvillea_" in str(batch.path)):
			inst.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if group_name.begins_with("district_"):
			if not _district_batches.has(tile_id):_district_batches[tile_id]=[]
			_district_batches[tile_id].append({"mm":mm,"placements":batch.transforms,"group":group_name})
			mm.visible_instance_count=0
		if group_name.begins_with("canopy_"):
			if not _canopy_batches.has(tile_id):_canopy_batches[tile_id]=[]
			_canopy_batches[tile_id].append({"mm":mm,"inst":inst,"placements":batch.transforms,"near":group_name.begins_with("canopy_near")})
			mm.visible_instance_count=0
		if group_name=="street":
			if not _street_batches.has(tile_id):_street_batches[tile_id]=[]
			_street_batches[tile_id].append({"mm":mm,"placements":batch.transforms})
			mm.visible_instance_count=0
		var group:Node3D=_tiles[tile_id].get_node_or_null(group_name)
		if group==null:
			group=Node3D.new()
			group.name=group_name
			group.visible=not group_name.ends_with("far")
			_tiles[tile_id].add_child(group)
		group.add_child(inst)
	_batches.clear()

func _make_frontage(cooperative:bool=false) -> void:
	var deadline:=Time.get_ticks_usec()+8000
	var modules_to_place: Array[Dictionary]=[]
	var reserved_buildings:Dictionary={}
	for stop in graph.stops:
		if stop.has("frontage_building"):reserved_buildings[int(stop.frontage_building)]=stop
	# Use a stable hash for facade choice; fit to the real footprint width/height.
	# Existing OSM walls and roofs remain the backing mass, so only the front
	# 0.5–0.8 m of each model extends from the wall into verified clearance.
	for i in graph.footprints.size():
		if cooperative and Time.get_ticks_usec()>deadline:
			await get_tree().process_frame
			deadline=Time.get_ticks_usec()+8000
		var poly: Array = graph.footprints[i]
		if poly.size()<3:continue
		var height := float(graph.building_heights[i]) if i<graph.building_heights.size() else 7.0
		var area := 0.0
		for j in poly.size():
			var a: Vector3 = graph.point_xz(poly[j])
			var b: Vector3 = graph.point_xz(poly[(j+1)%poly.size()])
			area+=a.x*b.z-b.x*a.z
		var best: Dictionary = {}
		for j in poly.size():
			var a: Vector3 = graph.point_xz(poly[j])
			var b: Vector3 = graph.point_xz(poly[(j+1)%poly.size()])
			var length := a.distance_to(b)
			if length<3.4:continue
			var d := (b-a).normalized()
			var outward := Vector3(d.z,0,-d.x)*signf(area)
			var center := a.lerp(b,.5)
			var road: Dictionary = graph.nearest_edge(center)
			if road.is_empty() or float(road.distance)>15.0:continue
			if outward.dot((road.anchor as Vector3)-center)<.6:continue
			var gap := float(road.distance)-float(road.edge.width_m)*.5
			if gap<1.6:continue
			if best.is_empty() or float(road.distance)<float(best.distance):
				best={"center":center,"outward":outward,"length":length,"distance":road.distance,"gap":gap,"edge":j}
		if best.is_empty():continue
		var outward: Vector3 = best.outward
		var center: Vector3 = best.center
		var yaw := atan2(-outward.x,-outward.z)
		var tangent := Vector3(cos(yaw),0,-sin(yaw))
		# Long shopfronts are divided into varied, appropriately narrow modules.
		var modules := clampi(roundi(float(best.length)/5.0),1,5)
		var width := float(best.length)/modules
		for k in modules:
			var outward_offset:=minf(float(best.gap)-.75,1.10)
			var front:=center+tangent*((k+.5)*width-float(best.length)*.5)+outward*outward_offset
			var clear:=true
			# Keep attractive modules on the other real frontage or beside a reserved
			# door. Suppress only a module whose width would obscure that doorway.
			if reserved_buildings.has(i):
				var reserved_stop:Dictionary=reserved_buildings[i]
				if int(best.edge)==int(reserved_stop.frontage_edge):
					var door:Vector3=graph.point_xz(reserved_stop.frontage_xz)
					if absf((front-door).dot(tangent))<width*.5+float(reserved_stop.frontage_width_m)*.5+.45:
						clear=false
			for stop in graph.stops:
				if graph.point_xz(stop.position_xz).distance_to(front)<2.7:
					clear=false
					break
			if clear:
				modules_to_place.append({"front":front,"width":width,"height":height,"yaw":yaw,"offset":outward_offset,"seed":i*13+k*7})
	var reserved:Dictionary={}
	for facility in ["bank","shop"]:
		var spot:Vector3=GameState.facility_position(facility)
		var index:=-1
		var distance:=40.0
		for i in modules_to_place.size():
			if reserved.has(i):continue
			var entry:Dictionary=modules_to_place[i]
			var d:float=spot.distance_to(entry.front)
			if d<distance:
				index=i
				distance=d
		if index>=0:
			reserved[index]=facility
			facility_facades[facility]=distance
	for i in modules_to_place.size():
		if cooperative and Time.get_ticks_usec()>deadline:
			await get_tree().process_frame
			deadline=Time.get_ticks_usec()+8000
		var entry:Dictionary=modules_to_place[i]
		var path:String
		if reserved.has(i):
			path=ROOT+"variety/buildings/"+("facade_ngan_hang_3f" if reserved[i]=="bank" else "facade_cua_hang_xe_may_2f")+".glb"
		elif posmod(int(entry.seed),4)!=0:
			var name:String=VARIETY_BUILDINGS[posmod(floori(float(entry.seed)/3.0),VARIETY_BUILDINGS.size())]
			# Warehouse and market are wide-format facades; reserve them for wide lots.
			if float(entry.width)<5.5 and name in [VARIETY_BUILDINGS[0],VARIETY_BUILDINGS[2]]:
				name=VARIETY_BUILDINGS[5]
			path=ROOT+"variety/buildings/"+name+".glb"
		else:
			var name:String=BUILDINGS[posmod(floori(float(entry.seed)/4.0),BUILDINGS.size())]
			if float(entry.width)<6.5 and name==BUILDINGS[0]:name=BUILDINGS[1]
			path=ROOT+"street/buildings/"+name+".glb"
		if not reserved.has(i):
			path=_anti_house(int(entry.seed),entry.front)
		var data:=_mesh_data(path)
		if data.is_empty():continue
		var box:AABB=data.aabb
		if box.size.x<.1 or box.size.y<.1 or box.size.z<.1:continue
		var sx:=minf(float(entry.width)*.94/box.size.x,1.4)
		var sy:=clampf(float(entry.height)*.98/box.size.y,.5,1.25)
		var sz:=clampf((float(entry.offset)+.30)/box.size.z,.1,.20)
		var front:Vector3=entry.front
		if path.begins_with(ANTI_ROOT) or path.begins_with(V2_ROOT):
			# Existing OSM wall is solid: fit the modeled facade directly on
			# that wall, not metres into sidewalk where it would be ghost geometry.
			var out:Vector3=Basis(Vector3.UP,float(entry.yaw))*Vector3.FORWARD
			front=front-out*maxf(0.0,float(entry.offset)-.26)
			sz=.65/box.size.z
		var basis:=Basis(Vector3.UP,float(entry.yaw)).scaled_local(Vector3(sx,sy,sz))
		var pivot:=front-basis*Vector3(box.get_center().x,box.position.y,box.position.z)
		var lod_path:=_lod_path(path)
		if ResourceLoader.exists(lod_path):
			_queue(path,Transform3D(basis,pivot),"near")
			var lod_data:=_mesh_data(lod_path)
			if not lod_data.is_empty():
				var lod_box:AABB=lod_data.aabb
				var lod_pivot:=front-basis*Vector3(lod_box.get_center().x,lod_box.position.y,lod_box.position.z)
				_queue(lod_path,Transform3D(basis,lod_pivot),"far")
		else:
			_queue(path,Transform3D(basis,pivot))
		facade_types_used[path]=int(facade_types_used.get(path,0))+1
		placed_facades+=1

func _make_street_props(cooperative:bool=false) -> void:
	var deadline:=Time.get_ticks_usec()+8000
	for i in graph.street_furniture.size():
		if cooperative and Time.get_ticks_usec()>deadline:
			await get_tree().process_frame
			deadline=Time.get_ticks_usec()+8000
		var site: Dictionary = graph.street_furniture[i]
		var p: Vector3 = graph.point_xz(site.position_xz)
		var d: Vector3 = graph.point_xz(site.approach_xz)
		var path := ROOT+"street/props/"+str(PROPS[posmod(i*5,PROPS.size())])+".glb"
		if i%3==0:
			path=ROOT+"road_details/street_details/prop_urban_tree_bush.glb"
		elif i%4!=0:
			var road_path:=ROOT+"road_details/street_details/"+str(ROAD_PROPS[posmod(i*7,ROAD_PROPS.size())])+".glb"
			if ResourceLoader.exists(road_path):path=road_path
		if "tree" in path:
			path=V2_ROOT+"props/tree_saigon_tamarind.glb" if i%2==0 else ANTI_ROOT+"vegetation/veg_street_tree_phuong_vy_02.glb"
		elif i%11==2:path="res://assets/muse_selected/street_prop_20_nap_cong_thoat_nuoc_LOD0.glb"
		elif i%11==4:path=V2_ROOT+"props/prop_cart_banhmi_vn.glb"
		elif i%11==5:path="res://assets/muse_selected/street_prop_08_xe_day_hang_LOD0.glb"
		elif i%11==7:path=ANTI_ROOT+"props_street/prop_trash_bin_public_16.glb"
		var data := _mesh_data(path)
		if data.is_empty():continue
		var box: AABB = data.aabb
		# Existing street furniture anchor only guarantees a small safety footprint.
		# Keep decorative prop max width/depth 1.25m (tree canopy can hang overhead).
		var sc := minf(1.0,1.25/maxf(box.size.x,box.size.z))
		if "tree" in path:sc=minf(1.0,2.8/maxf(box.size.x,box.size.z))
		var yaw := atan2(-d.x,-d.z)+PI*.5
		var basis := Basis(Vector3.UP,yaw).scaled_local(Vector3.ONE*sc)
		var pivot := p - basis*Vector3(box.get_center().x,box.position.y,box.get_center().z)
		_queue(path,Transform3D(basis,pivot))
		if "power_pole" in path or "street_lamp" in path or "utility_pole" in path:
			_lamp_positions.append(p+Vector3.UP*(box.size.y*sc*.85))
		placed_props+=1


func _make_lane_markings(cooperative:bool=false)->void:
	var deadline:=Time.get_ticks_usec()+8000
	var path:=ROOT+"road_details/traffic/road_marking_lane_strip.glb"
	if not ResourceLoader.exists(path):return
	# Broken center stripes on wide two-way road segments only; keep junctions clear.
	for e in graph.edges:
		if cooperative and Time.get_ticks_usec()>deadline:
			await get_tree().process_frame
			deadline=Time.get_ticks_usec()+8000
		if float(e.width_m)<6.5 or not bool(e.allow_ab) or not bool(e.allow_ba):continue
		var a:Vector3=graph.positions[int(e.a)]
		var b:Vector3=graph.positions[int(e.b)]
		var length:=a.distance_to(b)
		if length<20.0:continue
		var d:Vector3=(b-a).normalized()
		var basis:=Basis(Vector3.UP,atan2(-d.x,-d.z))
		for k in range(8, floori(length)-8,8):
			var pos:=a+d*float(k)
			_queue(path,Transform3D(basis,pos+Vector3.UP*.075))

func _outside_buildings(p: Vector3) -> bool:
	for polygon in graph.footprints:
		var poly := PackedVector2Array()
		for v in polygon:
			poly.append(Vector2(float(v[0]),float(v[1])))
		if Geometry2D.is_point_in_polygon(Vector2(p.x,p.z),poly):return false
	return true

func _load_population(cooperative:bool=false) -> void:
	var deadline:=Time.get_ticks_usec()+8000
	var resource:=load("res://assets/zones/osm_city_v2/city_population.tres") as Resource
	if resource==null:return
	var data:Variant=JSON.parse_string(str(resource.get("json_data")))
	if not data is Dictionary:return
	_walking_sites=data.get("walks",[])
	var tile_bodies:Dictionary={}
	for v in data.get("lots",[]):
		if cooperative and Time.get_ticks_usec()>deadline:
			await get_tree().process_frame
			deadline=Time.get_ticks_usec()+8000
		var p:=Vector3(float(v[0]),0,float(v[1]))
		var yaw:=float(v[2])
		var old_path:=ROOT+"variety/buildings/"+str(VARIETY_BUILDINGS[int(v[3])])+".glb"
		var old_data:=_mesh_data(old_path)
		var path:=_anti_house(int(v[3]),p)
		var mesh_data:=_mesh_data(path)
		if mesh_data.is_empty():continue
		var box:AABB=mesh_data.aabb
		if box.size.x<.1 or box.size.z<.1 or box.size.y<.1:continue
		var original:AABB=old_data.aabb
		var sc:=Vector3(5.0/box.size.x,original.size.y/box.size.y,7.0/box.size.z)
		var basis:=Basis(Vector3.UP,yaw).scaled_local(sc)
		var pivot:=p-basis*Vector3(box.get_center().x,box.position.y,box.get_center().z)
		var lod_path:=_lod_path(path)
		if ResourceLoader.exists(lod_path):
			_queue(path,Transform3D(basis,pivot),"near")
			var low:=_mesh_data(lod_path)
			if not low.is_empty():
				var low_box:AABB=low.aabb
				var low_basis:=Basis(Vector3.UP,yaw).scaled_local(Vector3(5.0/maxf(.1,low_box.size.x),original.size.y/maxf(.1,low_box.size.y),7.0/maxf(.1,low_box.size.z)))
				_queue(lod_path,Transform3D(low_basis,p-low_basis*Vector3(low_box.get_center().x,low_box.position.y,low_box.get_center().z)),"far")
		else:
			_queue(path,Transform3D(basis,pivot))
		var tile:=_tile_id(p)
		if not tile_bodies.has(tile):
			var tile_body:=StaticBody3D.new()
			tile_body.name="FictionalStreetTile_%d_%d"%[tile.x,tile.y]
			add_child(tile_body)
			tile_bodies[tile]=tile_body
		var body:StaticBody3D=tile_bodies[tile]
		var collision:=CollisionShape3D.new()
		var shape:=BoxShape3D.new()
		shape.size=Vector3(5.0,box.size.y*sc.y,7.0)
		collision.shape=shape
		collision.position=p+Vector3.UP*shape.size.y*.5
		collision.rotation.y=yaw
		body.add_child(collision)
		extra_lots.append({"pos":p,"body":body,"yaw":yaw,"height":box.size.y*sc.y,"type":int(v[3])})
		graph.fictional_lot_centers.append(p)

## Separately licensed footprint-derived infill. Model heights are approximate.
## Shape is a checked rectangle entirely inside the detected footprint, not new roads.
func _load_real_infill(cooperative:bool=false) -> void:
	var deadline:=Time.get_ticks_usec()+8000
	var resource:=load("res://assets/zones/osm_city_v2/real_infill.tres") as Resource
	if resource==null:return
	var data:Variant=JSON.parse_string(str(resource.get("json_data")))
	if not data is Dictionary:return
	var tile_bodies:Dictionary={}
	for v in data.get("lots",[])+data.get("context_lots",[]):
		if cooperative and Time.get_ticks_usec()>deadline:
			await get_tree().process_frame
			deadline=Time.get_ticks_usec()+8000
		if not v is Array or v.size()!=8:continue
		var p:=Vector3(float(v[0]),0,float(v[1]))
		var yaw:=float(v[2])
		var w:=float(v[3])
		var d:=float(v[4])
		var h:=float(v[5])
		if not is_finite(w) or not is_finite(d) or not is_finite(h) or w<2.6 or d<3.4 or h<3:continue
		var style:=clampi(int(v[6]),0,VARIETY_BUILDINGS.size()-1)
		var path:=_anti_house(style,p)
		var mesh_data:=_mesh_data(path)
		if mesh_data.is_empty():continue
		var bounds:AABB=mesh_data.aabb
		if bounds.size.x<.1 or bounds.size.y<.1 or bounds.size.z<.1:continue
		var rotation:=Basis(Vector3.UP,yaw)
		var sc:=Vector3(w/bounds.size.x,h/bounds.size.y,d/bounds.size.z)
		var basis:=rotation.scaled_local(sc)
		var pivot:=p-basis*Vector3(bounds.get_center().x,bounds.position.y,bounds.get_center().z)
		var lod_path:=_lod_path(path)
		var lod_data:=_mesh_data(lod_path) if ResourceLoader.exists(lod_path) else {}
		if not lod_data.is_empty():
			_queue(path,Transform3D(basis,pivot),"near")
			var low:AABB=lod_data.aabb
			var low_basis:=rotation.scaled_local(Vector3(w/maxf(.1,low.size.x),h/maxf(.1,low.size.y),d/maxf(.1,low.size.z)))
			_queue(lod_path,Transform3D(low_basis,p-low_basis*Vector3(low.get_center().x,low.position.y,low.get_center().z)),"far")
		else:
			_queue(path,Transform3D(basis,pivot))
		var tile:=_tile_id(p)
		if not tile_bodies.has(tile):
			var body:=StaticBody3D.new()
			body.name="RealInfillTile_%d_%d"%[tile.x,tile.y]
			add_child(body)
			tile_bodies[tile]=body
		var body:StaticBody3D=tile_bodies[tile]
		var collision:=CollisionShape3D.new()
		var shape:=BoxShape3D.new()
		shape.size=Vector3(w,h,d)
		collision.shape=shape
		collision.position=p+Vector3.UP*h*.5
		collision.rotation.y=yaw
		body.add_child(collision)
		var entry:={"pos":p,"width":w,"depth":d,"height":h,"yaw":yaw,"basis":rotation,"type":style,"source_index":int(v[7])}
		if int(v[7])>=0:
			real_infill_lots.append(entry)
			graph.real_infill_rects.append(entry.duplicate())
		else:
			context_infill_lots.append(entry)
			graph.context_infill_rects.append(entry.duplicate())

## Low walls along otherwise empty land, visible and physically solid.
## Source positions screened against every road, bay, walkway and structure.
func _load_frontage_fences(cooperative:bool=false)->void:
	var deadline:=Time.get_ticks_usec()+8000
	var resource:=load("res://assets/zones/osm_city_v2/real_infill.tres") as Resource
	if resource==null:return
	var data:Variant=JSON.parse_string(str(resource.get("json_data")))
	if not data is Dictionary:return
	var bodies:Dictionary={}
	var batches:Dictionary={}
	var material:=StandardMaterial3D.new()
	material.albedo_color=Color("#b8b0a0")
	material.albedo_texture=preload("res://assets/visual_v3/plaster.png")
	material.uv1_triplanar=true
	material.uv1_scale=Vector3.ONE*.65
	material.roughness=.92
	for entry in data.get("frontage_fences",[]):
		if cooperative and Time.get_ticks_usec()>deadline:
			await get_tree().process_frame
			deadline=Time.get_ticks_usec()+8000
		var p:=Vector3(float(entry[0]),0,float(entry[1]))
		var basis:=Basis(Vector3.UP,float(entry[2]))
		var w:=float(entry[3]);var h:=float(entry[4])
		var tile:=_tile_id(p)
		if not bodies.has(tile):
			var body:=StaticBody3D.new()
			body.name="FrontageFenceTile_%d_%d"%[tile.x,tile.y]
			add_child(body)
			bodies[tile]=body
			batches[tile]=[]
		var box:=BoxShape3D.new()
		box.size=Vector3(w,h,.18)
		var collider:=CollisionShape3D.new()
		collider.shape=box
		collider.transform=Transform3D(basis,p+Vector3.UP*h*.5)
		bodies[tile].add_child(collider)
		batches[tile].append(Transform3D(basis.scaled_local(box.size),collider.position))
		for edge in [-1.,1.]:
			batches[tile].append(Transform3D(basis.scaled_local(Vector3(.28,h+.12,.28)),p+basis.x*float(edge)*(w*.5-.14)+Vector3.UP*(h+.12)*.5))
		batches[tile].append(Transform3D(basis.scaled_local(Vector3(w,.09,.25)),p+Vector3.UP*(h+.04)))
	for tile in batches:
		if cooperative and Time.get_ticks_usec()>deadline:
			await get_tree().process_frame
			deadline=Time.get_ticks_usec()+8000
		var mesh:=BoxMesh.new()
		mesh.size=Vector3.ONE
		mesh.material=material
		var mm:=MultiMesh.new()
		mm.transform_format=MultiMesh.TRANSFORM_3D
		mm.mesh=mesh
		mm.instance_count=batches[tile].size()
		for i in mm.instance_count:mm.set_instance_transform(i,batches[tile][i])
		var inst:=MultiMeshInstance3D.new()
		inst.multimesh=mm
		inst.visibility_range_end=125.0
		inst.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(inst)
	# Realistic-height trees from V2 / V1, physically solid small trunks.
	var tree_names:=["tree_saigon_tamarind","tree_saigon_broadleaf","tree_street_small"]
	var tree_bodies:Dictionary={}
	for entry in data.get("street_trees",[]):
		if cooperative and Time.get_ticks_usec()>deadline:
			await get_tree().process_frame
			deadline=Time.get_ticks_usec()+8000
		var p:=Vector3(float(entry[0]),0,float(entry[1]))
		var variant:=int(entry[2])
		var path:=V2_ROOT+"props/"+str(tree_names[variant%3])+".glb"
		var far_path:=V2_ROOT+"lod/props/"+str(tree_names[variant%3])+"_lod2.glb"
		if variant==2:
			path=ANTI_ROOT+"vegetation/veg_street_tree_phuong_vy_02.glb"
			far_path=_lod_path(path)
		var md:=_mesh_data(path)
		if md.is_empty():continue
		var bbox:AABB=md.aabb
		var scale:=float(entry[3])/maxf(.1,bbox.size.y)
		var basis:=Basis(Vector3.UP,float(variant)*1.51).scaled(Vector3.ONE*scale)
		if not district_avenue.queue_tree(self,p):
			_queue(path,Transform3D(basis,p-basis*Vector3(bbox.get_center().x,bbox.position.y,bbox.get_center().z)),"near")
			var far:=_mesh_data(far_path)
			if not far.is_empty():
				var low:AABB=far.aabb
				var low_basis:=Basis(Vector3.UP,float(variant)*1.51).scaled(Vector3.ONE*(float(entry[3])/maxf(.1,low.size.y)))
				_queue(far_path,Transform3D(low_basis,p-low_basis*Vector3(low.get_center().x,low.position.y,low.get_center().z)),"far")
		var tile:=_tile_id(p)
		if not tree_bodies.has(tile):
			var body:=StaticBody3D.new()
			body.name="TreeTrunkTile_%d_%d"%[tile.x,tile.y]
			add_child(body)
			tree_bodies[tile]=body
		var cs:=CollisionShape3D.new()
		var shape:=CylinderShape3D.new()
		shape.radius=.23
		shape.height=2.0
		cs.shape=shape
		cs.position=p+Vector3.UP
		tree_bodies[tile].add_child(cs)

func _load_district_greenery(cooperative:bool=false)->void:
	var res:=load("res://assets/zones/osm_city_v2/district_expansion.tres") as Resource
	if res==null:return
	var data:Variant=JSON.parse_string(str(res.get("json_data")))
	if not data is Dictionary:return
	# Keep old walking sites byte-for-byte as the prefix. Outer districts now
	# have their own valid pedestrian paths and the same bounded NPC pool.
	_walking_sites.append_array(data.get("walks",[]))
	var deadline:=Time.get_ticks_usec()+8000
	var names:=["tree_saigon_tamarind","tree_saigon_broadleaf","tree_street_small"]
	for entry in data.get("trees",[]):
		if cooperative and Time.get_ticks_usec()>deadline:
			await get_tree().process_frame
			deadline=Time.get_ticks_usec()+8000
		var pos:=Vector3(float(entry[0]),0,float(entry[1]))
		var variant:=int(entry[3])
		var path:=V2_ROOT+"props/"+str(names[variant%3])+".glb"
		var low_path:=V2_ROOT+"lod/props/"+str(names[variant%3])+"_lod2.glb"
		if variant==2:
			path=ANTI_ROOT+"vegetation/veg_sidewalk_planter_shrub_06.glb"
			low_path=_lod_path(path)
		var data0:=_mesh_data(path)
		if data0.is_empty():continue
		var bounds:AABB=data0.aabb
		var scale_y:=float(entry[2])/maxf(.1,bounds.size.y)
		if variant==2:scale_y=minf(scale_y,1.35)
		var basis:=Basis(Vector3.UP,float(variant)*1.51).scaled(Vector3.ONE*scale_y)
		_queue(path,Transform3D(basis,pos-basis*Vector3(bounds.get_center().x,bounds.position.y,bounds.get_center().z)),"near")
		var low:=_mesh_data(low_path) if ResourceLoader.exists(low_path) else {}
		if not low.is_empty():
			var lb:AABB=low.aabb
			var lsc:=bounds.size.y*scale_y/maxf(.1,lb.size.y)
			var lbas:=Basis(Vector3.UP,float(variant)*1.51).scaled(Vector3.ONE*lsc)
			_queue(low_path,Transform3D(lbas,pos-lbas*Vector3(lb.get_center().x,lb.position.y,lb.get_center().z)),"far")
## QA1.5: deterministic planting beside the already validated streets.
## Core JSON only: all LOD meshes are in the unchanged downloadable art pack.
## Near trees are LOD1 and share one batch per model/tile; LOD2 casts no
## shadows. Low shrubs/trellises never block driving or walking.
func _load_qa150_greenery(cooperative:bool=false)->void:
	var content:Variant=JSON.parse_string(FileAccess.get_file_as_string("res://data/qa150_greenery.json"))
	if not content is Dictionary:return
	var deadline:=Time.get_ticks_usec()+8000
	var v2_names:=["tree_saigon_tamarind","tree_saigon_broadleaf","tree_street_small"]
	var v1_names:=["veg_street_tree_phuong_vy_02","veg_banyan_ficus_03","veg_royal_palm_04","veg_sidewalk_planter_shrub_06","veg_bougainvillea_trellis_05"]
	var bodies:Dictionary={}
	for entry in content.get("sites",[]):
		if cooperative and Time.get_ticks_usec()>deadline:
			await get_tree().process_frame
			deadline=Time.get_ticks_usec()+8000
		var pos:=Vector3(float(entry[0]),0,float(entry[1]))
		var kind:=int(entry[2])
		if kind<0 or kind>7:continue
		var h:=float(entry[3])
		var yaw:=float(entry[4])
		var base:=V2_ROOT+"lod/props/"+str(v2_names[kind]) if kind<3 else ANTI_ROOT.replace("/models/","/lod/")+"vegetation/"+str(v1_names[kind-3])
		var high_path:=base+"_lod1.glb"
		var low_path:=base+"_lod2.glb"
		var high:=_mesh_data(high_path)
		var low:=_mesh_data(low_path)
		if high.is_empty() or low.is_empty():continue
		var promoted:=kind<6 and district_avenue.queue_tree(self,pos,"foliage_near","foliage_far")
		for item in ([] if promoted else [[high,high_path,"foliage_near"],[low,low_path,"foliage_far"]]):
			var bounds:AABB=item[0].aabb
			# Shrub ground footprint stays inside its checked 1.5m diameter.
			# Keep tall canopy proportionate even in dense narrow rowhouse lots.
			var max_width:=.98 if kind>=6 else (3.0 if kind==5 else 3.9)
			var sy:=h/maxf(.1,bounds.size.y)
			var sx:=minf(sy,max_width/maxf(.1,maxf(bounds.size.x,bounds.size.z)))
			var b:=Basis(Vector3.UP,yaw).scaled_local(Vector3(sx,sy,sx))
			var xf:=Transform3D(b,pos-b*Vector3(bounds.get_center().x,bounds.position.y,bounds.get_center().z))
			_queue(str(item[1]),xf,str(item[2]))
		planted_greenery+=1
		if kind>=6:continue
		# Only safe tree trunks are physically solid; foliage is never
		# an invisible barrier. Same .23m radius as existing street trees.
		var tile:=_tile_id(pos)
		if not bodies.has(tile):
			var body:=StaticBody3D.new()
			body.name="GreenTrunkTile_%d_%d"%[tile.x,tile.y]
			add_child(body)
			bodies[tile]=body
		var cs:=CollisionShape3D.new()
		var cyl:=CylinderShape3D.new()
		cyl.radius=.21
		cyl.height=2.0
		cs.shape=cyl
		cs.position=pos+Vector3.UP
		bodies[tile].add_child(cs)
		planted_trunks+=1

func _make_pedestrians() -> void:
	# Bounded local pool; route eligibility is checked against all road
	# carriageways and marked delivery doors before any NPC can appear.
	if _walking_sites.is_empty():return
	for i in mini(40,_walking_sites.size()):
		var path:="res://assets/pho/walker%d.glb" % (i%8)
		var packed:=load(path) as PackedScene
		if packed==null:continue
		var node:=packed.instantiate() as Node3D
		people_types_used[path]=int(people_types_used.get(path,0))+1
		add_child(node)
		node.visible=false
		var sc:=.91+float(i%5)*.045
		node.scale=Vector3(sc*(.93+float(i%3)*.07),sc,sc)
		for mi in node.find_children("*","MeshInstance3D",true,false):
			mi.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var limbs:Array[Node3D]=[]
		for part in ["ArmLeft","ArmRight","LegLeft","LegRight"]:
			var limb:=node.find_child(part,true,false) as Node3D
			if limb!=null:limbs.append(limb)
		_pedestrians.append({"node":node,"a":Vector3.ZERO,"b":Vector3.ZERO,"phase":float(i%7)*.17,"limbs":limbs,"site":-1,"shadow":false,"pace":.9+float(i%5)*.13})

func _refresh_pedestrian_population(pos:Vector3)->void:
	if _pedestrians.is_empty():return
	_pedestrian_goal=int(PopulationProfile.at(graph,pos).walkers)
	var avenue:=PopulationProfile.avenue_active(graph,pos)
	if avenue and not _walk_safety.has(-2):
		_walking_sites.append_array(PopulationProfile.avenue_walks(graph))
		_walk_safety[-2]=true
	var claimed:Dictionary={}
	var unassigned:Array[Dictionary]=[]
	var retained:=0
	for ped in _pedestrians:
		if int(ped.site)>=0 and (ped.node.position as Vector3).distance_to(pos)<78.0 and (retained<_pedestrian_goal or (ped.node.position as Vector3).distance_to(pos)<24.0):
			claimed[ped.site]=true
			retained+=1
		else:
			ped.site=-1
			ped.node.visible=false
			unassigned.append(ped)
	if unassigned.is_empty() or retained>=_pedestrian_goal:return
	var candidates:Array[Vector2]=[]
	for i in _walking_sites.size():
		if claimed.has(i) or _walk_safety.get(i,true)==false:continue
		var w:Array=_walking_sites[i]
		var a:=Vector3(float(w[0]),0,float(w[1]))
		var b:=Vector3(float(w[2]),0,float(w[3]))
		var d:=a.lerp(b,.5).distance_to(pos)
		if d>18.0 and d<71.0:
			var score:=d+(PopulationProfile.avenue_walk_score(pos,a.lerp(b,.5)) if avenue else 0.0)
			candidates.append(Vector2(score,float(i)))
	candidates.sort_custom(func(a:Vector2,b:Vector2):return a.x<b.x)
	var filled:=0
	var budget:=160
	for candidate in candidates:
		if filled>=mini(_pedestrian_goal-retained,unassigned.size()) or budget<=0:break
		var index:=int(candidate.y)
		var w:Array=_walking_sites[index]
		var a:=Vector3(float(w[0]),0,float(w[1]))
		var b:=Vector3(float(w[2]),0,float(w[3]))
		if not _walk_safety.has(index):
			budget-=1
			_walk_safety[index]=PopulationProfile.safe_walk(graph,a,b)
		if not _walk_safety[index]:continue
		var duplicate:=false
		for existing in _pedestrians:
			if int(existing.site)>=0 and PopulationProfile.distance_to_segment(a,b,existing.a,existing.b)<.75:
				duplicate=true
				break
		if duplicate:continue
		var ped:Dictionary=unassigned[filled]
		ped.site=index
		ped.a=a
		ped.b=b
		var t:float=ped.phase
		ped.node.position=a.lerp(b,t if t<=1.0 else 2.0-t)
		# Staggered update prevents a whole street appearing simultaneously.
		filled+=1
		if filled>=12:break

func _process(dt: float) -> void:
	if not is_instance_valid(player):
		player=get_tree().get_first_node_in_group("shipper_player") as Node3D
	if not is_instance_valid(player):
		var main := get_tree().current_scene
		if main!=null:player=main.get_node_or_null("Player") as Node3D
	if not is_instance_valid(player):return
	var viewer:Node3D=player
	if player.get_parent().has_method("active_actor"):
		var actor:Node3D=player.get_parent().active_actor()
		if is_instance_valid(actor):viewer=actor
	_ticks+=dt
	if _ticks>=.25:
		_ticks=0.0
		var pos:=viewer.global_position
		_update_lamps(pos)
		var tier:=int(GameSettings.values.quality)
		var refresh:=tier!=_last_tier or _last_view.distance_squared_to(pos)>4.0
		if refresh:
			_last_tier=tier
			_last_view=pos
		for id in _tiles:
			var center:=Vector3((id.x+.5)*TILE_SIZE,0,(id.y+.5)*TILE_SIZE)
			var distance:=center.distance_to(pos)
			var holder:Node3D=_tiles[id]
			var visible_radius:float=[105.,125.,DETAIL_DISTANCE][tier]
			# Preserve the city skyline with distant low-detail houses. High
			# detail and props still use their existing small mobile budgets.
			var far_radius:float=[195.,235.,270.][tier]
			holder.visible=distance<far_radius+TILE_SIZE*.72
			var shared:Node3D=holder.get_node_or_null("shared")
			if shared!=null:shared.visible=distance<visible_radius+TILE_SIZE*.72
			var street:=holder.get_node_or_null("street") as Node3D
			if street!=null and refresh:
				var radius:float=[29.,43.,58.][tier]
				street.visible=distance<radius+TILE_SIZE*.72
				if street.visible:
					for batch in _street_batches[id]:
						var mm:MultiMesh=batch.mm
						var count:=0
						for xf:Transform3D in batch.placements:
							if xf.origin.distance_squared_to(pos)>radius*radius:continue
							mm.set_instance_transform(count,xf)
							count+=1
						mm.visible_instance_count=count
			if refresh and _district_batches.has(id):
				var near_radius:float=[45.,65.,86.][tier]
				var district_far_radius:float=[105.,150.,185.][tier]
				for grp in ["district_near","district_far"]:
					var group:Node3D=holder.get_node_or_null(grp)
					if group==null:continue
					group.visible=distance<district_far_radius+TILE_SIZE*.72
					if not group.visible:continue
					for batch in _district_batches[id]:
						if batch.group!=grp:continue
						var mm:MultiMesh=batch.mm
						var qty:=0
						for xf:Transform3D in batch.placements:
							var d2:=xf.origin.distance_squared_to(pos)
							var nearest:=d2<=near_radius*near_radius
							if grp=="district_near" and not nearest:continue
							if grp=="district_far" and (nearest or d2>district_far_radius*district_far_radius):continue
							mm.set_instance_transform(qty,xf)
							qty+=1
						mm.visible_instance_count=qty
			if refresh and _canopy_batches.has(id):
				var tree_near:float=[42.,64.,84.][tier]
				var tree_far:float=[125.,170.,200.][tier]
				var shadow_count:int=[2,4,6][tier]
				for batch in _canopy_batches[id]:
					var group:Node3D=batch.inst.get_parent()
					group.visible=distance<tree_far+TILE_SIZE*.72
					var mm:MultiMesh=batch.mm
					var qty:=0
					var nearest:float=INF
					for xf:Transform3D in batch.placements:
						var d2:=xf.origin.distance_squared_to(pos)
						var close:=d2<=tree_near*tree_near
						if batch.near and not close:continue
						if not batch.near and (close or d2>tree_far*tree_far):continue
						mm.set_instance_transform(qty,xf)
						nearest=minf(nearest,d2)
						qty+=1
					mm.visible_instance_count=qty
					var shadow_radius:float=[24.,37.,48.][tier]
					# Far trees never cast shadows; only nearby detailed batches.
					batch.inst.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON if batch.near and nearest<shadow_radius*shadow_radius and qty<=shadow_count else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var near:Node3D=holder.get_node_or_null("near")
			var far:Node3D=holder.get_node_or_null("far")
			if near!=null and far!=null:
				# Tile-level hysteresis: no high/low toggling from tiny camera movement.
				var quality:=int(GameSettings.values.quality)
				var threshold:float=[83.,113.,148.][quality]
				var use_near:=distance<threshold+(12.0 if near.visible else -12.0)
				near.visible=use_near
				far.visible=not use_near
			elif near!=null:near.visible=distance<visible_radius+TILE_SIZE*.72
			var foliage_near:=holder.get_node_or_null("foliage_near") as Node3D
			var foliage_far:=holder.get_node_or_null("foliage_far") as Node3D
			if foliage_near!=null and foliage_far!=null:
				# LOD1 only within a short tile-centre budget; LOD2 silhouettes
				# extend beyond the street, without a second shadow pass.
				var tree_detail:float=[74.,96.,113.][tier]
				var use_detail:=distance<tree_detail+(12.0 if foliage_near.visible else -12.0)
				foliage_near.visible=use_detail
				foliage_far.visible=not use_detail and distance<[140.,170.,195.][tier]+TILE_SIZE*.72
	_pedestrian_timer+=dt
	if _pedestrian_timer>=.5:
		_pedestrian_timer=0.0
		_refresh_pedestrian_population(viewer.global_position)
	for ped in _pedestrians:
		if int(ped.site)<0:continue
		var node:Node3D=ped.node
		node.visible=node.position.distance_to(viewer.global_position)<75.0
		if not node.visible and (ped.a as Vector3).distance_to(viewer.global_position)>76.0:continue
		var shadow:=node.position.distance_squared_to(viewer.global_position)<24.*24.
		if shadow!=bool(ped.shadow):
			ped.shadow=shadow
			for mi in node.find_children("*","MeshInstance3D",true,false):
				mi.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ped.phase=fposmod(float(ped.phase)+dt*float(ped.pace)/maxf(1.5,(ped.a as Vector3).distance_to(ped.b)),2.0)
		var t:=float(ped.phase)
		var a:Vector3=ped.a
		var b:Vector3=ped.b
		var d:Vector3=(b-a).normalized()*(1.0 if t<=1.0 else -1.0)
		node.position=a.lerp(b,t if t<=1.0 else 2.0-t)+Vector3.UP*.03
		node.rotation.y=atan2(-d.x,-d.z)
		if node.position.distance_squared_to(viewer.global_position)>42.0*42.0:continue
		for j in ped.limbs.size():
			var limb:Node3D=ped.limbs[j]
			limb.rotation.x=sin(t*TAU*roundf(a.distance_to(b)/1.34)+PI*float(j%2))*(.33 if j>=2 else -.24)

func set_night_lights(enabled:bool)->void:
	_night=enabled
	if not enabled:
		for light in _lights:light.visible=false

func _update_lamps(pos:Vector3)->void:
	if not _night:return
	var nearby:Array[Vector3]=[]
	for lamp in _lamp_positions:
		if pos.distance_squared_to(lamp)<1225.:nearby.append(lamp)
	nearby.sort_custom(func(a:Vector3,b:Vector3): return a.distance_squared_to(pos)<b.distance_squared_to(pos))
	for i in _lights.size():
		_lights[i].visible=i<=int(GameSettings.values.quality) and i<nearby.size() and nearby[i].distance_to(pos)<35.0
		if _lights[i].visible:_lights[i].position=nearby[i]

# Local +Z faces the viewer. Keep storefront bases inside the clear lot
# radius. Only awnings / balconies project at head height.
func _street_layers() -> void:
	var connections:Dictionary={}
	for i in extra_lots.size():
		var lot:=extra_lots[i]
		var p:Vector3=lot.pos
		var b:=Basis(Vector3.UP,float(lot.yaw))
		var h:float=lot.height
		var tile:=_tile_id(p)
		if not connections.has(tile):connections[tile]=[]
		var choice:=i*31+int(lot.type)*7
		var left:float=-1. if choice%2 else 1.
		var road:Dictionary=graph.nearest_edge(p)
		if not road.is_empty():
			left=signf(((road.anchor as Vector3)-p).dot(b.x))
		if is_zero_approx(left):left=1.
		var normal:=b.x*left
		var anchor:=p+normal*2.66
		var basis:=Basis(Vector3.UP.cross(normal),Vector3.UP,normal)
		if h>4.9:
			var rear_basis:=Basis(b.x,Vector3.UP,b.z)
			var rear:=p+b.z*3.66
			for floor_idx in range(1,4):
				var height:=3.34+(floor_idx-1)*2.61
				if height+1.22<h and (floor_idx+choice)%3!=0:
					_queue("res://assets/pho/balcony%d.glb"%((floor_idx+choice+1)%3),Transform3D(rear_basis.scaled_local(Vector3(.88,1.,.83)),rear+Vector3.UP*height),"street")
		if h>3.9:
			_queue("res://assets/pho/shop%d.glb"%(1+choice%9),Transform3D(basis,anchor),"street")
			_lamp_positions.append(anchor+normal*1.33+Vector3.UP*2.71)
			var point:=anchor+normal*.34+Vector3.UP*3.66
			for other:Vector3 in connections[tile]:
				var delta:=point-other
				var length:=delta.length()
				if length<5 or length>19:continue
				var axis:=delta/length
				_queue("res://assets/pho/wire.glb",Transform3D(Basis(delta,Vector3.UP,axis.cross(Vector3.UP)),point.lerp(other,.5)),"street")
				break
			connections[tile].append(point)
		for j in range(1,4):
			var y:=3.45+(j-1)*2.65
			if y+1.25>h:break
			if j==1 or (choice+j)%3!=0:
				_queue("res://assets/pho/balcony%d.glb"%((choice+j)%3),Transform3D(basis,anchor+Vector3.UP*y),"street")
		for offset in [1.,-1.]:
			if offset<0 and choice%3!=0:continue
			var site:=p+b.z*3.91*float(offset)-normal*1.95
			var near:Dictionary=graph.nearest_edge(site)
			if not near.is_empty() and float(near.distance)>float(near.edge.width_m)*.5+.45:
				var clear:=true
				for stop in graph.stops:
					if graph.point_xz(stop.position_xz).distance_to(site)<2.7:
						clear=false
						break
				if clear:_queue("res://assets/pho/tree.glb",Transform3D(Basis(Vector3.UP,float(choice)).scaled(Vector3.ONE*(.73+.065*(choice%6))),site),"street")
