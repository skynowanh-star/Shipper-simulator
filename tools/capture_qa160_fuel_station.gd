extends SceneTree
## Real game scene with fixed street-level camera; identical camera each frame.
## before/after toggles ONLY the new station visual node, not geometry or world.
func _initialize()->void: run.call_deferred()
func run()->void:
	var world=load("res://scenes/main.tscn").instantiate()
	root.add_child(world)
	await process_frame
	if not world.load_zone("osm_city"): quit(1);return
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
	var site=world.services.get_node("UrbanFuelStation")
	var prefix:String=OS.get_cmdline_user_args()[0]
	var position:Vector3=site.position
	var road_direction:Vector3=-site.transform.basis.z
	var across:Vector3=site.transform.basis.x
	world.player.position=position+road_direction*2.7+across*3.0
	world.player.rotation.y=site.rotation.y
	world.city.get_node("VisualCityV2")._process(.6)
	var camera=world.camera
	camera.current=true
	camera.fov=60.
	camera.position=position+road_direction*8.2-across*3.7+Vector3.UP*2.20
	camera.look_at(position+Vector3.UP*2.0)
	for j in range(4):await process_frame
	for enabled in [false,true]:
		site.visible=enabled
		for j in range(3):await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(prefix+("after.png" if enabled else "before.png"))
		print("Captured station ",enabled," actual city")
	camera.position=position+road_direction*5.9+across*3.4+Vector3.UP*1.85
	camera.look_at(position+Vector3.UP*1.55)
	for j in range(3):await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(prefix+"detail.png")
	quit()
