extends SceneTree
## Captures real normal gameplay after live 22-second engine simulation.
## No scripted traffic/NPC placement; only player/camera and chosen weather.
const ORIGIN:=Vector3(-203.4855,0,319.7159)
const FORWARD:=Vector3(-.60075015,0,-.79943684)
func _initialize()->void:run.call_deferred()
func run()->void:
	var args:=OS.get_cmdline_user_args()
	var prefix:String=args[0]
	var rainy:bool=args.size()>1 and args[1]=="rain"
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
	world.player.set_physics_process(false);world.set_process(false)
	world.visible=true;world.hud.visible=true
	settings.set_preference("quality",1 if not rainy else 2)
	settings.set_preference("camera_view",3)
	state.minute=525;state.rain=rainy
	world._sync_environment(true);world._sync_avatar_view()
	world.player.position=ORIGIN+FORWARD.cross(Vector3.UP)*1.4+Vector3.UP*.03
	world.player.rotation.y=atan2(-FORWARD.x,-FORWARD.z)
	for i in 1320:await physics_frame
	print("Normal game physics warmup 22 simulated seconds")
	RenderingServer.set_render_loop_enabled(true)
	world._snap_camera()
	var details=world.city.get_node_or_null("DistrictScenery/DistrictFacadeDetails")
	if details!=null:details.prepare_near(world.camera.global_position,true)
	world.city.get_node("VisualCityV2")._process(.01)
	if rainy:
		var probe=load("res://scripts/avenue_reflection.gd").new()
		world.add_child(probe)
		probe.update_for(world.city,world.player.global_position,true,2)
	print("Actual view initialized ",world.camera.position," weather ",rainy)
	for i in 3:await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(prefix+("rain.png" if rainy else "dry.png"))
	print("Actual game capture saved")
	quit()
