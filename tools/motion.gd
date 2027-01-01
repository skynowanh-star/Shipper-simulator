extends SceneTree
func _initialize()->void:
	_run.call_deferred()
func _run()->void:
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	var world=current_scene
	var state=root.get_node("GameState")
	state.create_character("Hua","Xanh ngọc","59-SH 2026","Sài Gòn")
	state.resume_game()
	state.start_shift_now()
	state.set_process(false)
	state.minute=1050
	state.rain=false
	root.get_node("GameSettings").set_preference("quality",2)
	world._sync_environment(true)
	for j in 4:await physics_frame
	for layer in world.find_children("*","CanvasLayer",true,false):layer.visible=false
	var adapter=world.player.get_node("Visual/VisualBikeAdapter")
	print("Sleeves ",adapter._sleeves.size()," Forearms ",adapter._forearms.size()," shirt ",adapter._profile_applied)
	print("Street lots ",world.city.get_node("VisualCityV2").extra_lots.size())
	var prefix=OS.get_cmdline_user_args()[0]
	world.set_process(false)
	world.player.set_physics_process(false)
	var cam=world.camera
	var b=world.player.basis
	var p=world.player.position
	cam.position=p+b*Vector3(1.49,1.23,-2.32)
	cam.look_at(p+Vector3.UP*.896)
	cam.fov=46
	for j in 8:
		adapter.animate(.1,3.5,sin(j*TAU/8.),.16,0)
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(prefix+str(j)+".png")
	quit()
