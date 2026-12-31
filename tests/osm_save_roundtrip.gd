extends SceneTree
func _initialize()->void:
	_run.call_deferred()
func _run()->void:
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	for i in 8: await physics_frame
	var main=current_scene
	var game=root.get_node("GameState")
	var config=root.get_node("Config")
	var is_resume:bool=OS.get_cmdline_user_args().has("resume")
	var ok:bool=main.city.zone_id=="osm_city" and config.active_road_graph!=null
	if not is_resume:
		var old:=FileAccess.open("user://save.json",FileAccess.WRITE)
		old.store_string("legacy-save-must-not-change")
		old.close()
		ok=ok and not game.has_character() and game.create_character("OSM QA","Xanh ngọc","59-QA","Sài Gòn")
		game.resume_game()
		game.set_process(false)
		game.advance_clock(30)
		main.orders.generate_offer()
		game.order.from=12
		game.order.to=24
		game.order.km=config.route_km(12,24)
		game.order.customer_name="Nguyễn Minh An"
		game.order.boom=false
		game.order.change_address=false
		main.orders.interact_at(main.player.position)
		main.orders.interact_at(config.stop_position(int(game.order.from)))
		ok=ok and game.order.stage=="delivery"
		var p:Vector3=config.stop_position(int(game.order.to))
		game.bike_pose=[p.x,p.z,0.0]
		ok=ok and game.save_game()
	else:
		ok=ok and game.has_character() and str(game.order.stage)=="delivery" and int(game.order.from)==12 and int(game.order.to)==24 and str(game.order.customer_name)=="Nguyễn Minh An"
		var p:Vector3=config.stop_position(int(game.order.to))
		ok=ok and main.player.position.distance_to(p)<0.5
		game.resume_game()
		game.set_process(false)
		main.orders.interact_at(p)
		ok=ok and game.order.is_empty()
		var old:=FileAccess.open("user://save.json",FileAccess.READ)
		ok=ok and old!=null and old.get_as_text()=="legacy-save-must-not-change"
		if old!=null:old.close()
	print("OSM separate save %s: %s" % ["relaunch+deliver" if is_resume else "create+pickup","PASS" if ok else "FAIL"])
	quit(0 if ok else 1)
