extends SceneTree
const Avenue:=preload("res://scripts/district_avenue.gd")
func _initialize()->void:run.call_deferred()
func run()->void:
	var world=load("res://scenes/main.tscn").instantiate()
	root.add_child(world)
	await process_frame
	if not world.load_zone("osm_city"):quit(1);return
	world.set_process(false);world.player.set_physics_process(false)
	var visual=world.city.get_node("VisualCityV2")
	var avenue=visual.district_avenue
	var existing:=0
	var left:=0
	var right:=0
	var material_count:=0
	for pos in avenue.placements:
		if avenue.qualifies(pos):existing+=1
		if avenue.prototype_qualifies(pos):
			if (pos-Avenue.ORIGIN).dot(Avenue.SIDE)>0.0:right+=1
			else:left+=1
	for key in avenue._cache.keys():
		for entry in visual._mesh_cache[key].meshes:
			for si in entry.mesh.get_surface_count():
				var material:Material=entry.mesh.surface_get_material(si)
				if material is BaseMaterial3D and material.backlight_enabled:
					material_count+=1
					assert(material.albedo_texture!=null)
					assert(material.transparency==BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR)
	await physics_frame
	await physics_frame
	var hits:=0
	var space:PhysicsDirectSpaceState3D=world.get_world_3d().direct_space_state
	for p in avenue.placements:
		var ray:=PhysicsRayQueryParameters3D.create(p+Vector3(.45,1.0,0),p+Vector3(-.45,1.0,0))
		var hit:=space.intersect_ray(ray)
		if not hit.is_empty() and ("TrunkTile_" in str(hit.collider.name)):hits+=1
	print("QA160 avenue replaced=%d left=%d right=%d original trunk hits=%d variants=%d leaf backlight/cutout materials=%d min foliage %.2fm max ground radius %.3fm"%[avenue.replaced,left,right,hits,avenue.geometry_variants,material_count,avenue.minimum_leaf_height,avenue.max_trunk_radius])
	var valid:bool=avenue.replaced==existing and avenue.replaced==390 and left==7 and right==7 and hits==avenue.replaced and avenue.geometry_variants==8 and material_count==8 and avenue.minimum_leaf_height>=4.2 and avenue.minimum_leaf_height<9.0 and avenue.max_trunk_radius<=.211
	# Check the actual new per-instance near/far culling and shadow limit
	# from two streets (not just the small pilot avenue).
	var settings=root.get_node("GameSettings")
	for camera_pos in [Avenue.ORIGIN,Vector3(-258.55517,0,600.53508)]:
		world.player.position=camera_pos
		visual.player=world.player
		settings.set_preference("quality",1)
		visual._process(.6)
		var near_count:=0
		var far_count:=0
		var shadow_count:=0
		var bad:=0
		for batches in visual._canopy_batches.values():
			for batch in batches:
				var mm:MultiMesh=batch.mm
				var active:=mm.visible_instance_count
				if batch.near:near_count+=active
				else:far_count+=active
				if batch.inst.cast_shadow!=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
					if not batch.near:bad+=1
					shadow_count+=active
				# The headless dummy renderer does not return stored instance
				# transforms. Compare visibility count against authoritative
				# source transforms, not its identity-matrix placeholder.
				var expected:=0
				for xf:Transform3D in batch.placements:
					var d:=xf.origin.distance_to(camera_pos)
					if batch.near and d<=64.0 or not batch.near and d>64.0 and d<=170.0:expected+=1
				if expected!=active:bad+=1
		print("QA160 canopy runtime camera=%s near=%d far=%d shadows=%d out-of-budget=%d"%[camera_pos,near_count,far_count,shadow_count,bad])
		valid=valid and near_count>0 and far_count>0 and shadow_count>0 and near_count+far_count<80 and bad==0
	print("QA160 AVENUE PASS" if valid else "QA160 AVENUE FAIL")
	quit(0 if valid else 1)
