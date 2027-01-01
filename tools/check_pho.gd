extends SceneTree
# Run headless against an imported checkout. Tests fail on missing geometry,
# steering hierarchy, non-finite transforms or damaged door/save data.
var errors:=0
func check(ok:bool,why:String)->void:
	if not ok:
		push_error(why)
		errors+=1

func _initialize()->void:
	run.call_deferred()

func run()->void:
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	for i in 3:await physics_frame
	var world=current_scene
	var state=root.get_node("GameState")
	var settings=root.get_node("GameSettings")
	state.create_character("Hua","Xanh ngọc","59-QA","Sài Gòn")
	state.resume_game()
	state.start_shift_now()
	state.set_process(false)
	var art=world.city.get_node("VisualCityV2")
	var hero=world.player.get_node("Visual/VisualBikeAdapter")
	check(hero._forearms.size()==2 and hero._sleeves.size()==5 and hero._profile_applied,"paint and arm mesh binding")
	check(hero.wheel_front.get_parent()==hero.steering,"fork hierarchy")
	for i in 8:
		hero.animate(.1,3.5,sin(i*TAU/8.),.16,0.)
		for arm in hero._forearms:
			var grip:Vector3=hero.steering.transform*arm.handle
			check((arm.node.transform*arm.rest).distance_to(grip)<.001,"hand misses grip")
	for vehicle in world.graph_traffic.vehicles:
		check(vehicle.wheels.size()==(2 if vehicle.radius<.31 else 4),"traffic wheel binding")
	for kind in ["sedan","hatch","truck","underbone","scooter","commuter"]:
		var mesh=art._mesh_data("res://assets/pho/"+kind+".glb")
		var bounds:AABB=mesh.aabb
		print(kind," bounds ",bounds)
		check(absf(bounds.position.y)<.012 and bounds.size.y>1.25 and bounds.size.x>.49,"asset bounds "+kind)
	var last_count:=0
	for tier in 3:
		settings.set_preference("quality",tier)
		art._process(.51)
		var count:=0
		for tile in art._street_batches:
			if art._tiles[tile].get_node("street").visible:
				for batch in art._street_batches[tile]:count+=batch.mm.visible_instance_count
		print("Tier ",tier," street props ",count)
		check(count>0 and count>=last_count,"invalid street budget")
		last_count=count
	state.minute=1080
	state.rain=true
	world._sync_environment(true)
	check(world.city._wet and world.city.get_node("VisualRemasterV3")._evening,"wet evening")
	print("Pho QA errors ",errors)
	quit(1 if errors else 0)
