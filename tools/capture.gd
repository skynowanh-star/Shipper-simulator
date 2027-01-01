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
	for i in 8:
		if i==1 or i==6:
			cam.position=p+b*Vector3(1.48,1.19,1.94)
			cam.look_at(p+Vector3.UP*.91)
			cam.fov=48
		if i==2:
			cam.position=p+b*Vector3(-3,7,10)
			cam.look_at(p-b.z*6)
			cam.fov=60
		if i==3 or i==4:
			cam.position=p+b*Vector3(-2.1,1.25,0) if i==3 else p+b*Vector3(.7,1.48,-2.7)
			cam.look_at(p+Vector3.UP*.92)
			cam.fov=53
		if i==5:
			state.minute=1090
			state.rain=true
			world._sync_environment(true)
			world._snap_camera()
		if i==7:
			state.rain=false
			world._sync_environment(true)
			world._snap_camera()
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(prefix+str(i)+".png")
		print(i,cam.transform)
	quit()
