extends SceneTree
func _initialize()->void:
	_run.call_deferred()
func _run()->void:
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	for i in 2: await physics_frame
	var world = current_scene
	var state = root.get_node("GameState")
	var settings = root.get_node("GameSettings")
	if not state.has_character():
		state.create_character("Hua", "Xanh ngọc", "59-SH 2026", "Sài Gòn")
	state.resume_game()
	state.start_shift_now()
	state.set_process(false)
	settings.set_preference("quality",2)
	var args=OS.get_cmdline_user_args()
	var prefix= args[0] if args.size()>0 else "preview"
	state.rain=false
	state.minute=510
	world._sync_environment(true)
	for i in 4:await physics_frame
	world._snap_camera()
	world.set_process(false)
	world.player.set_physics_process(false)
	var cam=world.camera
	var p=world.player.position
	var b=world.player.basis
	print("spawn ",p,b," cam ",cam.transform)
	for layer in world.find_children("*","CanvasLayer",true,false):layer.visible=false
	var times=[]
	for i in 205:
		var t=Time.get_ticks_usec()
		await process_frame
		await RenderingServer.frame_post_draw
		var c=root.get_texture().get_image().get_pixel(5,5)
		if i>=5:times.append(Time.get_ticks_usec()-t)
	times.sort()
	print("Median usec ",times[100]," FPS ",1e6/times[100]," draws ",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	quit()
