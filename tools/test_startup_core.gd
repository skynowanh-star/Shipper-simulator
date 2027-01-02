extends SceneTree
## External test harness for an exported thin PCK with localhost test manifest.
## Run in an isolated HOME/XDG_DATA_HOME only. Creates a QA profile fixture.
const HERO="res://assets/visual_antigravity/characters/char_shipper_main.glb"
func _initialize()->void:
	_run.call_deferred()
func _art_has_texture()->bool:
	var model:=load("res://assets/visual_antigravity/buildings/bldg_tubehouse_modern_4f.glb") as PackedScene
	if model==null:return false
	var inst:=model.instantiate()
	var found:=false
	for n in inst.find_children("*","MeshInstance3D",true,false):
		for i in n.mesh.get_surface_count():
			var mat=n.get_active_material(i)
			if mat is StandardMaterial3D and mat.albedo_texture!=null:found=true
	inst.free()
	return found
func _seed_ci_cache()->bool:
	var seed:=""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed-pack="):seed=arg.trim_prefix("--seed-pack=")
	if seed.is_empty():return true
	var manifest:Variant=JSON.parse_string(FileAccess.get_file_as_string("res://data/asset_pack_manifest.json"))
	if not manifest is Dictionary or not FileAccess.file_exists(seed):return false
	if FileAccess.get_sha256(seed)!=str(manifest.sha256):return false
	var directory:="user://asset_cache"
	if DirAccess.make_dir_recursive_absolute(directory)!=OK and not DirAccess.dir_exists_absolute(directory):return false
	var destination:="%s/art-%s-%s.pck"%[directory,manifest.version,str(manifest.sha256).substr(0,16)]
	return DirAccess.copy_absolute(seed,destination)==OK
func _run()->void:
	var t=Time.get_ticks_msec()
	if not OS.get_cmdline_user_args().has("--asset-local-test") or ResourceLoader.exists(HERO) or not FileAccess.file_exists("res://data/asset_pack_manifest.json"):
		push_error("Not an isolated localhost thin PCK; refusing test.")
		quit(1)
		return
	if not _seed_ci_cache():
		push_error("Cannot seed isolated CI art cache.")
		quit(1)
		return
	# Reset profiling timestamp after the optional test-fixture file copy.
	t=Time.get_ticks_msec()
	var state=root.get_node("GameState")
	var settings=root.get_node("GameSettings")
	if not state.has_character():
		if not state.create_character("Loader QA","Xanh ngọc","59-QA","Sài Gòn"):push_error("fixture create failed")
		settings.set_preference("camera_view",1)
		settings.save_preferences()
	var save_path:String=state.SAVE_PATH
	var save_digest:=FileAccess.get_sha256(save_path)
	var settings_before:int=int(settings.values.camera_view)
	var expect_failure:=OS.get_cmdline_user_args().has("--expect-failure")
	var expect_hash_error:=OS.get_cmdline_user_args().has("--expect-hash-error")
	var expect_no_network:=OS.get_cmdline_user_args().has("--expect-no-network")
	var expect_invalid_pack:=OS.get_cmdline_user_args().has("--expect-invalid-pack")

	print("CORE before mount hero=",ResourceLoader.exists(HERO)," save=",save_digest," settings=",settings_before)
	change_scene_to_file(str(ProjectSettings.get_setting("application/run/main_scene")))
	await scene_changed
	print("CORE first scene ms=",Time.get_ticks_msec()-t)
	var last=Time.get_ticks_msec()
	var worst=0
	var last_stage=""
	while Time.get_ticks_msec()-t<180000:
		await process_frame
		var now=Time.get_ticks_msec()
		worst=maxi(worst,now-last)
		last=now
		var gate=root.get_node_or_null("StartupGate")
		if gate==null and current_scene!=null:gate=current_scene.get_node_or_null("StartupGate")
		if gate!=null and gate.stage!=last_stage:
			last_stage=gate.stage
			print("CORE stage ",last_stage," @ ",now-t,"ms worst frame=",worst)
		if gate!=null and gate.stage=="error":
			var partial:int=gate.manager.downloaded
			print("CORE error ",gate.detail_label.text," partial=",partial)
			var preserved:=FileAccess.get_sha256(save_path)==save_digest and int(settings.values.camera_view)==settings_before
			var integrity_ok:bool=expect_hash_error and "mã kiểm tra" in gate.detail_label.text and partial==0
			var offline_ok:bool=expect_no_network and partial==0
			var invalid_ok:bool=expect_invalid_pack and "cấu trúc" in gate.detail_label.text and not ResourceLoader.exists(HERO)
			quit(0 if preserved and ((expect_failure and partial>0) or integrity_ok or offline_ok or invalid_ok) else 1)
			return
		if gate==null and current_scene!=null and current_scene.name=="Main":
			var model=current_scene.player.get_node("Visual/VisualBikeAdapter")
			var texture_ok:=_art_has_texture()
			var scenery=current_scene.city.get_node_or_null("VisualCityV2")
			var district=current_scene.city.get_node_or_null("DistrictScenery")
			var district_ok:bool=district!=null and int(district.mesh_count)>0 and int(district.wall_count)>0 and int(district.fence_count)>0 and not district.find_children("DistrictWater_Tile_*","MeshInstance3D",true,false).is_empty()
			# QA1.6 skin details use textures from the mounted (unchanged) art pack.
			# Verify they can resolve at the real startup entry point, not just editor.
			var facade_ok:=true
			if str(ProjectSettings.get_setting("application/config/version",""))=="1.6.0":
				var details:Node3D=district.get_node_or_null("DistrictFacadeDetails") if district!=null else null
				facade_ok=details!=null and bool(details.get("_running")) and details.get("_pane")!=null and (details.get("_tiles") as Array).size()>90
				for tex_name in ["window_modern","win_wood_glass","door_iron_fold","shutter_metal","tile_ceramic"]:
					facade_ok=facade_ok and ResourceLoader.exists("res://assets/antigravity_v1/materials/"+tex_name+"/albedo.png")
				var architecture= scenery.get("district_architecture") if scenery!=null else null
				var road=current_scene.city.get_node_or_null("RoadDetail3D")
				facade_ok=facade_ok and architecture!=null and int(architecture.get("count"))==2493 and road!=null and (road.get("edge_rows") as Array).size()==2318 and (road.get("lane_rows") as Array).size()==800
				var life=current_scene.city.get_node_or_null("AvenueStreetLife")
				var dogs=current_scene.city.get_node_or_null("AvenueDogs")
				var fuel=current_scene.services.get_node_or_null("UrbanFuelStation")
				facade_ok=facade_ok and life!=null and int(life.get("counts").get("sign",0))>=13 and dogs!=null and (dogs.get("dogs") as Array).size()==5 and fuel!=null and FileAccess.file_exists("res://assets/vendor/quaternius_dogs/LICENSE.txt")
				print("CORE facade/road/life/animals/fuel mounted=",facade_ok)
			var ok:bool=not (expect_failure or expect_hash_error or expect_no_network or expect_invalid_pack) and current_scene.city.zone_id=="osm_city" and ResourceLoader.exists(HERO) and model._anti2 and model._hero!=null and texture_ok and scenery!=null and int(scenery.placed_facades)>0 and district_ok and facade_ok
			var preserved:=FileAccess.get_sha256(save_path)==save_digest and int(settings.values.camera_view)==settings_before
			print("CORE READY ms=",now-t," worst frame=",worst," fullhero=",model._anti2," PBR texture=",texture_ok," district=",district_ok," preserved=",preserved)
			quit(0 if ok and preserved else 1)
			return
	print("TIMEOUT")
	quit(1)
