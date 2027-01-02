extends SceneTree
## Actual expanded game: confirm all new plants have both LOD batches, and
## every tall tree has a tiny collision shape while shrubs remain visual-only.
func _initialize()->void:run.call_deferred()
func run()->void:
	var world=load("res://scenes/main.tscn").instantiate()
	root.add_child(world)
	await process_frame
	if not world.load_zone("osm_city"):quit(1);return
	world.set_process(false)
	world.player.set_physics_process(false)
	var visual=world.city.get_node("VisualCityV2")
	var data:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://data/qa150_greenery.json"))
	var tree_count:=0
	for row in data.sites:
		if int(row[2])<6:tree_count+=1
	var near_count:=0
	var far_count:=0
	var shape_count:=0
	var far_shadows:=0
	var near_shadows:=0
	for node in visual.get_children():
		if str(node.name).begins_with("GreenTrunkTile_"):shape_count+=node.get_child_count()
		for name0 in ["foliage_near","foliage_far","canopy_near_foliage","canopy_far_foliage"]:
			var holder=node.get_node_or_null(name0)
			if holder==null:continue
			for inst in holder.get_children():
				if name0=="foliage_near" or name0=="canopy_near_foliage":
					near_count+=inst.multimesh.instance_count
					if inst.cast_shadow!=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:near_shadows+=1
				else:
					far_count+=inst.multimesh.instance_count
					if inst.cast_shadow!=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:far_shadows+=1
	print("QA150 GREENERY near=%d far=%d sites=%d trunks=%d/%d far shadow batches=%d near shade batches=%d"%[near_count,far_count,data.sites.size(),shape_count,tree_count,far_shadows,near_shadows])
	var ok:bool=visual.planted_greenery==data.sites.size() and visual.planted_trunks==tree_count and shape_count==tree_count and near_count==data.sites.size() and far_count==data.sites.size() and far_shadows==0 and near_shadows>0
	# Actual physics rays from the ground upward through the checked solid trunk.
	await physics_frame
	await physics_frame
	var misses:=0
	var space:PhysicsDirectSpaceState3D=world.get_world_3d().direct_space_state
	for row in data.sites:
		if int(row[2])>=6:continue
		var p:=Vector3(float(row[0]),.95,float(row[1]))
		var ray:=PhysicsRayQueryParameters3D.create(p+Vector3.RIGHT*.42,p-Vector3.RIGHT*.42)
		var hit:=space.intersect_ray(ray)
		if hit.is_empty() or not str(hit.collider.name).begins_with("GreenTrunkTile_"):misses+=1
	print("QA150 GREENERY trunk physics %d/%d"%[tree_count-misses,tree_count])
	ok=ok and misses==0
	print("QA150 GREENERY PASS" if ok else "QA150 GREENERY FAIL")
	quit(0 if ok else 1)
