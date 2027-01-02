extends Node
var failed:=0
func verify(value:bool,description:String)->void:
	print("PASS: " if value else "FAIL: ",description)
	if not value:failed+=1
func _ready()->void:
	run.call_deferred()
func run()->void:
	GameState.set_process(false)
	var world=preload("res://scenes/main.tscn").instantiate()
	add_child(world)
	await get_tree().process_frame
	verify(world.load_zone("osm_city"),"real OSM zone")
	var g=Config.active_road_graph
	var t=world.get_node("GraphTraffic")
	var v=world.get_node("City/VisualCityV2")
	var hud=world.get_node("HUD")
	GameState.create_character("Feedback QA","Xanh ngọc","59-QA","Sài Gòn")
	GameState.resume_game()
	await get_tree().process_frame
	verify(hud.start_shift_button.visible and GameState.phase=="morning","Start shift button visible before 07:00")
	hud.start_shift_button.pressed.emit()
	await get_tree().process_frame
	verify(world.is_on_foot() and GameState.phase=="morning","start button walks to bike without consuming shift")
	Input.action_press("gas")
	for frame in 120:
		await get_tree().physics_frame
		if world.can_mount():break
	Input.action_release("gas")
	verify(world.can_mount(),"walked to parked motorcycle")
	world.toggle_mount()
	verify(GameState.phase=="work" and GameState.minute==420 and not GameState.order.is_empty(),"mount starts 07:00 with immediate order")
	verify(not hud.start_shift_button.visible and not GameState.start_shift_now(),"cannot skip work/deadline")
	verify(v.extra_lots.size()>=800 and v._walking_sites.size()>=1000,"offline scenery and sidewalk routes loaded")
	verify(v._pedestrians.size()<=24 and t.vehicles.size()<=20,"bounded NPC and vehicle pools")
	# Sample districts including spawn, pickup and dropoff. Allow the bounded
	# pool time to redistribute after a test-only relocation.
	var worst_vehicles:=100
	var worst_walkers:=100
	for id in [11,0,4,16,24,33,39]:
		world.player.position=g.stop_at(id)
		for i in 240:
			await get_tree().physics_frame
		var car_count:=0
		var walker_count:=0
		for vehicle in t.vehicles:
			if vehicle.started and vehicle.body.position.distance_to(world.player.position)<125:car_count+=1
		for ped in v._pedestrians:
			if int(ped.site)>=0 and ped.node.visible and ped.node.position.distance_to(world.player.position)<75:walker_count+=1
		print("District ",id," near moving fleet ",car_count," pedestrians ",walker_count)
		worst_vehicles=mini(worst_vehicles,car_count)
		worst_walkers=mini(worst_walkers,walker_count)
	verify(worst_vehicles>=4,"all sampled districts have local vehicle population")
	verify(worst_walkers>=4,"all sampled districts have nearby pedestrians")
	print("Feedback test failures: ",failed)
	get_tree().quit(0 if failed==0 else 1)
