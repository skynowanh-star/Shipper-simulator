extends SceneTree
## Actual entry point, same 2km² city. Check that decorative clipped models
## use bounded external projection and genuine imported material/LOD resources.
func _initialize()->void:run.call_deferred()
func run()->void:
	var failures:=0
	var cfg=root.get_node("Config")
	var state=root.get_node("GameState")
	state.set_process(false)
	var world=load("res://scenes/main.tscn").instantiate()
	root.add_child(world)
	current_scene=world
	await process_frame
	if not world.load_zone("osm_city"):quit(1);return
	var city=world.city
	var visual=city.get_node("VisualCityV2")
	var art=visual.district_architecture
	var d:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://data/qa160_frontage_layers.json"))
	if art==null or art.count!=d.rows.size() or art.models.size()<12 or art.parapets!=art.count or art.awnings<100:failures+=1
	if cfg.active_road_graph.stops.size()!=60:failures+=1
	# Imported textured mesh slices have only bounded exterior depth. Keep
	# materials and indexed actual faces; no placeholder boxes for frontage.
	var checked:=0
	var tris:=0
	var surfaced:=0
	var bad_projection:=0
	for key in visual._mesh_cache:
		if not "#DistrictFront_" in str(key):continue
		var item:Dictionary=visual._mesh_cache[key]
		if int(item.triangles)<6:failures+=1
		checked+=1
		tris+=int(item.triangles)
		for entry in item.meshes:
			var m:Mesh=entry.mesh
			for i in m.get_surface_count():
				if m.surface_get_material(i)==null:failures+=1
				surfaced+=1
				var arrays:Array=m.surface_get_arrays(i)
				var points:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
				for p in points:
					if p.z<-.6655 or p.z>-.0775:bad_projection+=1
	if bad_projection>0 or checked<25 or surfaced<100:failures+=1
	# Actual player location on road 2371 used in visual preview.
	world.player.position=Vector3(-254.09098,.03,158.95928)
	visual._process(.51)
	var visible_near:=0
	var visible_far:=0
	for tile in visual._district_batches:
		for batch in visual._district_batches[tile]:
			var mm:MultiMesh=batch.mm
			if mm.visible_instance_count>mm.instance_count:failures+=1
			if batch.group=="district_near":visible_near+=mm.visible_instance_count
			else:visible_far+=mm.visible_instance_count
	if visible_near<10 or visible_far<10:failures+=1
	var max_per_tile:=0
	for tile in visual._tiles:
		var holder:Node3D=visual._tiles[tile]
		for grp in ["district_near","district_far"]:
			var node:=holder.get_node_or_null(grp)
			if node!=null and not node.find_children("*","CollisionObject3D",true,false).is_empty():failures+=1
		if visual._district_batches.has(tile):max_per_tile=maxi(max_per_tile,visual._district_batches[tile].size())
	var details=city.get_node("DistrictScenery/DistrictFacadeDetails")
	if details.coverage!=art:failures+=1
	print("QA160 street layers: ",art.count," fitted GLB fronts, ",art.models.size()," styles, ",art.awnings," awnings, ",art.parapets," roof copings; clipped mesh variants ",checked,", genuine surfaces ",surfaced,", tris ",tris,", unsafe depth ",bad_projection,", cached tile groups ",visual._district_batches.size(),", visible near/far instances ",visible_near,"/",visible_far,", max batch per tile ",max_per_tile)
	print("QA160 street layers ","PASS" if failures==0 else "FAIL", " failures=",failures)
	quit(0 if failures==0 else 1)
