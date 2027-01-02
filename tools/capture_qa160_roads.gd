extends SceneTree
## Actual game first/third-person camera, at two real baked lane-details.
func _initialize()->void:run.call_deferred()
func run()->void:
	var world=load("res://scenes/main.tscn").instantiate()
	root.add_child(world)
	await process_frame
	if not world.load_zone("osm_city"):quit(1);return
	var state=root.get_node("GameState")
	var settings=root.get_node("GameSettings")
	if not state.has_character():state.create_character("QA","Xanh ngọc","59-QA","Sài Gòn")
	state.resume_game()
	state.start_shift_now()
	state.set_process(false)
	world.player.set_physics_process(false)
	world.set_process(false)
	world.visible=true
	settings.set_preference("quality",2)
	state.minute=535
	state.rain=false
	world._sync_environment(true)
	var prefix=OS.get_cmdline_user_args()[0]
	# The same exact positions are captured across build variants.
	var positions:=[Vector3(-510.7835,0,-187.4703),Vector3(-198.7973,0,-421.1988)]
	var yaws:=[2.47248,-2.86348]
	for i in positions.size():
		var direction:=Vector3(sin(yaws[i]),0,cos(yaws[i]))
		world.player.position=positions[i]-direction*4.5+Vector3.UP*.03
		world.player.rotation.y=float(yaws[i])+PI
		for view in [3,1]:
			settings.set_preference("camera_view",view)
			world._sync_avatar_view()
			world._snap_camera()
			world.city.get_node("VisualCityV2")._process(.6)
			for j in range(4):await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(prefix+str(i)+"_"+str(view)+".png")
			print("Captured ",i," camera ",view)
	quit()
