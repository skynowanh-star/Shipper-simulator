extends SceneTree
const ORIGIN:=Vector3(-203.4855,0,319.7159)
const FORWARD:=Vector3(-.60075015,0,-.79943684)
func _initialize()->void:run.call_deferred()
func run()->void:
	var state=root.get_node("GameState")
	var settings=root.get_node("GameSettings")
	settings.set_preference("quality",0)
	# Rendering disabled only during actual engine warmup to avoid software
	# GPU overhead; the same physics and walkers tick at 60Hz.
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
	settings.set_preference("quality",1);settings.set_preference("camera_view",3)
	state.minute=525;state.rain=false;world._sync_environment(true);world._sync_avatar_view()
	world.player.position=ORIGIN+FORWARD.cross(Vector3.UP)*1.4+Vector3.UP*.03
	world.player.rotation.y=atan2(-FORWARD.x,-FORWARD.z)
	for i in 1320:await physics_frame
	print("Actual warmup 22 simulated sec; fleet and pedestrians are live")
	RenderingServer.set_render_loop_enabled(true)
	world._snap_camera()
	var details=world.city.get_node_or_null("DistrictScenery/DistrictFacadeDetails")
	if details!=null:details.prepare_near(world.camera.global_position,true)
	world.city.get_node("VisualCityV2")._process(.01)
	await process_frame
	await RenderingServer.frame_post_draw
	var prefix=OS.get_cmdline_user_args()[0]
	root.get_texture().get_image().save_png(prefix+"dry.png")
	print("Captured live avenue")
	# Close camera inspection of the same real sidewalk meshes, not an
	# isolated artist mockup. The snapshot above remains normal gameplay.
	var road=world.city.get_node("RoadDetail3D")
	var chosen:Array=[]
	var best:=INF
	for row in road.edge_rows:
		if int(row[7])!=0 or float(row[6])<.95:continue
		var a:=Vector3(float(row[0]),0,float(row[1]))
		var b:=Vector3(float(row[2]),0,float(row[3]))
		if a.distance_to(b)<9.0:continue
		var d:=a.lerp(b,.5).distance_to(ORIGIN+FORWARD*12.)
		if d<best:best=d;chosen=row
	if not chosen.is_empty():
		var a:=Vector3(float(chosen[0]),0,float(chosen[1]))
		var b:=Vector3(float(chosen[2]),0,float(chosen[3]))
		var d:Vector3=(b-a).normalized()
		var out:=Vector3(-d.z,0,d.x)*float(chosen[4])
		if d.dot(FORWARD)<0:
			var tmp:=a;a=b;b=tmp;d=-d
		var p:=a.lerp(b,.5)+out*(float(chosen[5])+.065+float(chosen[6])*.63)
		world.camera.global_position=p-d*2.7+Vector3.UP*1.42
		world.camera.look_at(p+d*3.+Vector3.UP*.18)
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(prefix+"close.png")
		print("Captured real sidewalk close-up")
	quit()
