extends Node
const Profile:=preload("res://scripts/population_profile.gd")
const LegacyTraffic:=preload("res://scripts/traffic.gd")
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
	verify(v._pedestrians.size()<=40 and t.vehicles.size()<=32,"bounded NPC and vehicle pools")
	# Actual runtime snapshots at stable pickup/customer doors and one narrow
	# peripheral alley; quality estimates are not device benchmarks.
	var worst_vehicles:=100
	var worst_walkers:=100
	var bad_walks:=0
	var overlaps:=0
	var districts:Dictionary={}
	var samples:Array[Vector3]=[]
	for id in [11,0,4,16,24,33,39]:samples.append(g.stop_at(id))
	var alley_found:=false
	for e in g.edges:
		if str(e.get("service",""))!="alley":continue
		var p:Vector3=(g.positions[int(e.a)] as Vector3).lerp(g.positions[int(e.b)],.5)
		if Profile.at(g,p).district=="alley" and p.distance_to(samples[0])>250.0 and g.bounds.grow(-80.0).has_point(Vector2(p.x,p.z)):
			samples.append(p)
			alley_found=true
			break
	verify(alley_found,"found a true peripheral alley profile")
	for idx in samples.size():
		world.player.position=samples[idx]
		for i in 330:
			await get_tree().physics_frame
		var fleet:=0
		var moving:=0
		var walkers:=0
		var profile:Dictionary=Profile.at(g,samples[idx])
		districts[profile.district]=true
		for vehicle in t.vehicles:
			if not vehicle.started:continue
			if vehicle.body.position.distance_to(world.player.position)<125:
				fleet+=1
				if float(vehicle.speed)>.2:moving+=1
			for other in t.vehicles:
				if other==vehicle or not other.started:continue
				if LegacyTraffic.footprints_overlap(vehicle.body.position,vehicle.body.rotation.y,vehicle.half,other.body.position,other.body.rotation.y,other.half):overlaps+=1
		for ped in v._pedestrians:
			if int(ped.site)>=0 and ped.node.visible and ped.node.position.distance_to(world.player.position)<75:
				walkers+=1
				if not Profile.safe_walk(g,ped.a,ped.b):bad_walks+=1
		print("District ",idx," ",profile.district," fleet=",fleet," moving=",moving," pedestrians=",walkers," targets=",profile.vehicles,"/",profile.walkers)
		worst_vehicles=mini(worst_vehicles,fleet)
		worst_walkers=mini(worst_walkers,walkers)
		verify(fleet>=int(profile.vehicles)-3,"local fleet near density goal")
		verify(walkers>=int(profile.walkers)-5,"local walkers near density goal")
	verify(districts.has("arterial") and districts.has("residential") and districts.has("alley"),"actual arterial, residential and alley snapshots")
	verify(bad_walks==0,"all sampled NPC routes clear of every carriageway, blocked district and all 60 delivery doors")
	verify(overlaps==0,"no active traffic footprint overlaps in sampled districts")
	verify(g.stops.size()==60,"unchanged 60 pickup/delivery/service/spawn points")
	verify(worst_vehicles>=4,"all sampled districts have local vehicle population")
	verify(worst_walkers>=4,"all sampled districts have nearby pedestrians")
	print("Feedback test failures: ",failed)
	get_tree().quit(0 if failed==0 else 1)
