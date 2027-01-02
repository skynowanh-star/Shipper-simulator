extends SceneTree
## Capture actual game with standard player camera, not concept art.
func _initialize()->void:run.call_deferred()
func snap(world,filename:String)->void:
	world._snap_camera()
	world.city.get_node("VisualCityV2")._process(.6)
	for i in range(2):await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(filename)
	print("Captured ",filename)
func run()->void:
	var state=root.get_node("GameState")
	var settings=root.get_node("GameSettings")
	var cfg=root.get_node("Config")
	var world=load("res://scenes/main.tscn").instantiate()
	root.add_child(world)
	await process_frame
	if not world.load_zone("osm_city"):quit(1);return
	if not state.has_character():state.create_character("Hua QA","Xanh ngọc","59-QA","Sài Gòn")
	state.resume_game()
	state.start_shift_now()
	state.set_process(false)
	world.player.set_physics_process(false)
	world.set_process(false)
	world.visible=true
	world.hud.visible=true
	settings.set_preference("quality",1)
	settings.set_preference("camera_view",3)
	state.minute=525
	state.rain=false
	world._sync_environment(true)
	world._sync_avatar_view()
	var g=cfg.active_road_graph
	var prefix=OS.get_cmdline_user_args()[0]
	for id in [11,16,40,57]:
		var stop:Dictionary=g.stops[id]
		var dir:Vector3=g.point_xz(stop.approach_xz)
		world.player.position=g.stop_at(id)+Vector3.UP*.03
		world.player.rotation.y=atan2(-dir.x,-dir.z)
		settings.set_preference("camera_view",3)
		world._sync_avatar_view()
		await snap(world,prefix+"street_"+str(id)+"_third.png")
		if id in [11,40]:
			settings.set_preference("camera_view",1)
			world._sync_avatar_view()
			await snap(world,prefix+"street_"+str(id)+"_first.png")
	# Roadside canal panorama from standard third-person riding camera.
	var wd:Dictionary=JSON.parse_string(str(load("res://assets/zones/osm_city_v2/district_water.tres").get("json_data")))
	var best:Dictionary={}
	var best_dist:=INF
	for tri in wd.triangles:
		var w:=Vector3((float(tri[0][0])+float(tri[1][0])+float(tri[2][0]))/3.,0.,(float(tri[0][1])+float(tri[1][1])+float(tri[2][1]))/3.)
		var near:Dictionary=g.nearest_edge(w)
		if near.is_empty():continue
		var p:Vector3=near.anchor
		if absf(p.x)>690 or absf(p.z)>690:continue
		if float(near.distance)>9 and float(near.distance)<best_dist:
			best=near
			best_dist=float(near.distance)
	if not best.is_empty():
		var edge:Dictionary=best.edge
		var dir:Vector3=(g.positions[int(edge.b)]-g.positions[int(edge.a)]).normalized()
		world.player.position=(best.anchor as Vector3)+Vector3.UP*.03
		world.player.rotation.y=atan2(-dir.x,-dir.z)
		settings.set_preference("camera_view",3)
		world._sync_avatar_view()
		await snap(world,prefix+"canal_third.png")
	quit(0)
