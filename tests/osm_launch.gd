extends SceneTree
func _initialize()->void:
	_run.call_deferred()
func _run()->void:
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	for i in 8: await physics_frame
	var main=current_scene
	var state=root.get_node("GameState")
	var config=root.get_node("Config")
	var success:bool=is_instance_valid(main) and main.city.zone_id=="osm_city" and config.active_road_graph!=null
	success=success and state.SAVE_PATH=="user://city_v2_qa_save.json"
	var spawn:Vector3=main.city.get_spawn().origin if success else Vector3.ZERO
	success=success and main.player.position.distance_to(spawn)<0.4
	print("OSM launch: ",success,"**, map ",main.city.zone_id,", profile path ",state.SAVE_PATH)
	quit(0 if success else 1)
