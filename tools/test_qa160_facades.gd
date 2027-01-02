extends SceneTree
## Core-only test: verify the exact shipped district pane topology can be textured
## without touching structural mesh/physical collision or remapping the art pack.
func _initialize()->void:run.call_deferred()
func run()->void:
	var district=load("res://scripts/district_scenery.gd").new()
	root.add_child(district)
	district.build()
	var details=district.facade_details
	var pane_tiles=details._tiles.size()
	assert(pane_tiles>=90,"Missing window tiles")
	var original_walls=district.wall_count
	var original_fences=district.fence_count
	var counts:=0
	var doors:=0
	var strips:=0
	var failures:=0
	var start:=Time.get_ticks_msec()
	for tile in details._tiles:
		details._prepare(tile)
		if tile.detail==null:failures+=1;continue
		var arrays:Array=tile.node.mesh.surface_get_arrays(0)
		var original:Array=tile.mesh.surface_get_arrays(0)
		if arrays[Mesh.ARRAY_TEX_UV].size()!=original[Mesh.ARRAY_VERTEX].size():failures+=1
		if arrays[Mesh.ARRAY_INDEX]!=original[Mesh.ARRAY_INDEX]:failures+=1
		if tile.node.material_override!=details._pane:failures+=1
		if tile.detail.multimesh.instance_count!=tile.strips:failures+=1
		if tile.detail.get_child_count()!=0:failures+=1
		counts+=tile.count
		doors+=tile.doors
		strips+=tile.strips
		details._release(tile)
		if tile.node.mesh!=tile.mesh or tile.node.material_override!=tile.material:failures+=1
		await process_frame
	var duration:=Time.get_ticks_msec()-start
	details.prepare_near(Vector3.ZERO,true)
	var prepared_near:int=details._prepared_count
	var live_count:=0
	for tile in details._tiles:
		if tile.detail!=null:live_count+=1
	if live_count!=prepared_near or prepared_near==0:failures+=1
	details.prepare_near(Vector3(2000,0,2000),false)
	if details._prepared_count!=0:failures+=1
	if district.wall_count!=original_walls or district.fence_count!=original_fences:failures+=1
	print("QA160 facades tiles=",pane_tiles," panels=",counts," entrances=",doors," physical-look trim strips=",strips," failures=",failures," ms=",duration," nearby=",prepared_near," walls=",original_walls," fences=",original_fences)
	# Exercise the actual cooperative runtime path; original mesh must be
	# retained until complete and then exact quality ranges respond.
	var sample:Dictionary=details._tiles[0]
	var old_mesh:Mesh=sample.node.mesh
	await details._prepare_async(sample)
	if sample.detail==null or sample.node.mesh==old_mesh:failures+=1
	root.get_node("GameSettings").set_preference("quality",0)
	if sample.node.visibility_range_end!=140.0 or sample.detail.visibility_range_end!=80.0:failures+=1
	root.get_node("GameSettings").set_preference("quality",2)
	if sample.node.visibility_range_end!=200.0 or sample.detail.visibility_range_end!=125.0:failures+=1
	details._release(sample)
	if sample.node.mesh!=old_mesh:failures+=1
	var ok:bool=failures==0 and counts>120000 and doors>10000 and strips>50000
	print("QA160 facades ","PASS" if ok else "FAIL")
	quit(0 if ok else 1)
