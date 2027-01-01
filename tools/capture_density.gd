extends SceneTree
## Deterministic actual-game comparisons at existing delivery bays.
## Run only with a fresh isolated user data directory. Does not change production map.
func _initialize()->void:
	run.call_deferred()
func run()->void:
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	for i in 4:await physics_frame
	var world=current_scene
	var state=root.get_node("GameState")
	var settings=root.get_node("GameSettings")
	if not state.has_character():state.create_character("Demo QA","Xanh ngọc","59-QA","Sài Gòn")
	state.resume_game()
	state.start_shift_now()
	state.set_process(false)
	settings.set_preference("quality",2)
	state.minute=510
	state.rain=false
	world._sync_environment(true)
	world.player.set_physics_process(false)
	world.set_process(false)
	var graph=root.get_node("Config").active_road_graph
	var args=OS.get_cmdline_user_args()
	var prefix=args[0] if args.size()>0 else "/tmp/density"
	for id in [11,12,5,16,24,10]:
		var s:Dictionary=graph.stops[id]
		var pos:Vector3=graph.stop_at(id)
		var approach:Vector3=graph.point_xz(s.approach_xz)
		# Use an existing real parking bay, oriented parallel to its road tangent.
		var direction:=Vector3(approach.x,0,approach.z).normalized()
		if direction.length()<.1:direction=Vector3.FORWARD
		world.player.position=pos+Vector3.UP*.03
		world.player.rotation.y=atan2(-direction.x,-direction.z)
		world._snap_camera()
		world.city.get_node("VisualCityV2")._process(.51)
		for i in 3:await physics_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(prefix+str(id)+".png")
		print("View ",id," ",s.name," player=",world.player.position," cam=",world.camera.transform)
	quit()
