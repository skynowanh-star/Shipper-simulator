extends SceneTree
func _initialize()->void:
	_run.call_deferred()
func _run()->void:
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	for i in 16: await physics_frame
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
	for i in 90: await physics_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(prefix+"_spawn.png")
	var graph=root.get_node("Config").active_road_graph
	if graph!=null:
		for location in [0,24]:
			world.player.position=graph.stop_at(location)
			world._snap_camera()
			for i in 90:await physics_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(prefix+"_stop"+str(location)+".png")
	print("Rendered actual scene")
	quit()
