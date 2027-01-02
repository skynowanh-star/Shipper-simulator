extends SceneTree
## Actual gameplay screenshots of HUD modes, using the game scene and camera.
func _initialize()->void: run.call_deferred()

func snap(path: String)->void:
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)
	print("Captured ",path)

func run()->void:
	var state=root.get_node("GameState")
	var settings=root.get_node("GameSettings")
	var cfg=root.get_node("Config")
	var world=load("res://scenes/main.tscn").instantiate()
	root.add_child(world)
	current_scene=world
	await process_frame
	print("Main instantiated")
	if not world.load_zone("osm_city"):quit(1);return
	print("City loaded")
	if not state.has_character(): state.create_character("Hua QA","Xanh ngọc","59-QA","Sài Gòn")
	state.resume_game()
	state.set_process(false)
	settings.set_preference("quality",0)
	settings.set_preference("camera_view",3)
	state.rain=false
	world._sync_environment(true)
	world.hud.start_shift_button.pressed.emit()
	if not world.is_on_foot():
		push_error("Walking unavailable");quit(1);return
	world.foot_actor.set_physics_process(false)
	print("Walking entered")
	world._snap_camera()
	var prefix:=OS.get_cmdline_user_args()[0]
	await snap(prefix+"foot.png")
	var toward:Vector3=(world.player.position-world.foot_actor.position).normalized()
	world.foot_actor.position=world.player.position-toward*1.6
	world.toggle_mount()
	if state.phase!="work": push_error("Shift did not enter work");quit(1);return
	state.minute=525
	world._sync_environment(true)
	world.player.set_physics_process(false)
	state.order.clear()
	world.orders.generate_offer()
	state.order.from=12
	state.order.to=24
	world._interact()
	world.hud._refresh()
	print("Active order stage ",state.order.get("stage",""))
	world.player.position=cfg.stop_position(11)
	world._snap_camera()
	await snap(prefix+"ride.png")
	world.hud._open_map()
	await process_frame
	world.hud.pause_overlay._map.fit_active_route()
	await snap(prefix+"map.png")
	world.hud.pause_overlay.close()
	quit()
