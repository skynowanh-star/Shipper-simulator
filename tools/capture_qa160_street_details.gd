extends SceneTree
## Close-up real scene photos, no NPC/props repositioning. Camera is placed
## at their actual street position, not an external artistic render.
func _initialize()->void:run.call_deferred()
func run()->void:
	var prefix:String=OS.get_cmdline_user_args()[0]
	var state=root.get_node("GameState")
	var settings=root.get_node("GameSettings")
	settings.set_preference("quality",0)
	RenderingServer.set_render_loop_enabled(false)
	var world=load("res://scenes/main.tscn").instantiate()
	root.add_child(world)
	current_scene=world
	await process_frame
	if not world.load_zone("osm_city"):quit(1);return
	if not state.has_character():state.create_character("QA","Xanh ngọc","59-QA","Sài Gòn")
	state.resume_game();state.start_shift_now();state.set_process(false)
	world.set_process(false);world.player.set_physics_process(false)
	settings.set_preference("quality",1)
	state.minute=525;state.rain=false;world._sync_environment(true)
	var life=world.city.get_node("AvenueStreetLife")
	var bench:Node3D=life.conversations[0].parent
	var p:=bench.position
	var front:= -bench.transform.basis.z
	var camera=world.camera
	camera.position=p+front*3.15+bench.transform.basis.x*1.0+Vector3.UP*1.53
	camera.look_at(p+Vector3.UP*.82)
	world.player.position=p+front*2.7
	life.observer=world.player
	life._process(.3)
	# Keep an uncluttered scenic view of the real nearby people.
	world.hud.hide()
	var detail=world.city.get_node("DistrictScenery/DistrictFacadeDetails")
	detail.prepare_near(camera.global_position,true)
	world.city.get_node("VisualCityV2")._process(.6)
	RenderingServer.set_render_loop_enabled(true)
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(prefix+"bench.png")
	print("Captured actual seated NPCs")
	var dogs=world.city.get_node("AvenueDogs")
	var dog:Node3D=dogs.dogs[1].anchor
	var target:=dog.global_position
	var right:Vector3=dog.basis.x
	camera.position=target+right*1.9+dog.basis.z*1.4+Vector3.UP*.83
	camera.look_at(target+Vector3.UP*.27)
	world.player.position=target+right*3.5
	detail.prepare_near(camera.global_position,true)
	world.city.get_node("VisualCityV2")._process(.6)
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(prefix+"dog.png")
	print("Captured actual dog model")
	quit()
