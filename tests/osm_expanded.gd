extends Node
## Validate expanded source graph + indexed routing + old order migration through actual main.
var checks := 0
var failures := 0
func check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL: " + msg)
func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	GameState.set_process(false)
	var world := preload("res://scenes/main.tscn").instantiate()
	add_child(world)
	await get_tree().process_frame
	check(world.load_zone("osm_city"),"expanded city load")
	await get_tree().physics_frame
	await get_tree().physics_frame
	var graph = Config.active_road_graph
	check(graph.bounds.size.x>1410 and graph.bounds.size.y>1410 and graph.bounds.get_area()>1990000. and graph.bounds.get_area()<2010000.,"2.00 km² projected area")
	check(graph.edges.size()>1000 and graph.footprints.size()>900,"actual OSM road and building density")
	var nearby: Array=graph.edges_near(Vector3.ZERO,50.0)
	check(nearby.size()<graph.edges.size()/4 and not nearby.is_empty(),"spatial road query culls most city")
	check(graph.footprints_near(Vector3.ZERO,50.0).size()<graph.footprints.size()/4,"spatial footprint query culls most city")
	check(graph.street_furniture.size()>=100,"distributed shoulder sites")
	var rng := RandomNumberGenerator.new()
	rng.seed=20261231
	for i in 100:
		var p:=Vector3(rng.randf_range(-590,590),0,rng.randf_range(-590,590))
		var nearest: Dictionary=graph.nearest_edge(p)
		var best:=INF
		for e in graph.edges:
			var a:Vector3=graph.positions[int(e.a)]
			var b:Vector3=graph.positions[int(e.b)]
			best=minf(best,p.distance_to(Geometry3D.get_closest_point_to_segment(p,a,b)))
		check(not nearest.is_empty() and absf(float(nearest.distance)-best)<0.001,"indexed nearest edge equals brute force %d"%i)
	var dead_end_count:=0
	var narrow_count:=0
	for e in graph.edges:
		if float(e.width_m)<=4.0: narrow_count+=1
	for n in graph.adjacency:
		if graph.adjacency[n].size()==1 and graph.reverse_adjacency.get(n,[]).size()==1 and graph.adjacency[n][0]==graph.reverse_adjacency[n][0]:
			dead_end_count+=1
	check(narrow_count>600 and dead_end_count>100,"driveable narrow lanes and bidirectional dead ends")
	# Collision query representative narrow/cul-de-sac segments; exclude the player.
	var q:=PhysicsShapeQueryParameters3D.new()
	var capsule:=CapsuleShape3D.new()
	capsule.radius=.56
	capsule.height=1.5
	q.shape=capsule
	q.exclude=[world.player.get_rid()]
	var sampled:=0
	for e in graph.edges:
		if float(e.width_m)>4.0 or sampled>=40: continue
		var a:Vector3=graph.positions[int(e.a)]
		var b:Vector3=graph.positions[int(e.b)]
		if a.distance_to(b)<3.0 or maxf(absf(a.x),absf(a.z))>590 or maxf(absf(b.x),absf(b.z))>590: continue
		var safe:=true
		for t in [0.25,0.5,0.75]:
			q.transform=Transform3D(Basis.IDENTITY,a.lerp(b,t)+Vector3.UP*.78)
			if not world.get_world_3d().direct_space_state.intersect_shape(q,4).is_empty():safe=false
		check(safe,"physical narrow lane sample %d"%sampled)
		sampled+=1
	check(sampled==40,"sampled 40 narrow lanes")
	check(GameState.create_character("Expanded QA","Xanh ngọc","59-QA","Sài Gòn"),"create test profile")
	GameState.resume_game()
	GameState.advance_clock(30)
	var orders=world.get_node("OrderManager")
	# Simulate a valid old save with stable moved destination ID and old 50m/km
	# distance field. The order may be mid-delivery with preserved cargo state.
	GameState.order={"stage":"delivery","from":2,"to":6,"map_revision":2,"km":8.0,"pay":54321,"tip":1234,"deadline":GameState.minute+10,"hot":73.0,"integrity":85.0,"boom":false,"change_address":false,"address_changed":false,"event_at":0.0,"spill_reported":false}
	var saved: Dictionary=GameState.order.duplicate(true)
	var pose: Array=GameState.bike_pose.duplicate()
	check(GameState.save_game(),"write stale active-order save")
	GameState.order.clear()
	check(GameState.load_game(),"read stale active-order save")
	check(Vector3(float(GameState.bike_pose[0]),float(GameState.bike_pose[1]),float(GameState.bike_pose[2])).is_equal_approx(Vector3(float(pose[0]),float(pose[1]),float(pose[2]))),"old projection/pose retained")
	orders._migrate_expanded_order(GameState.order)
	check(GameState.order.map_revision==3,"map revision tagged")
	check(float(GameState.order.deadline)>float(saved.deadline),"stale short deadline extended")
	check(int(GameState.order.pay)==int(saved.pay) and int(GameState.order.tip)==int(saved.tip) and float(GameState.order.hot)==float(saved.hot) and float(GameState.order.integrity)==float(saved.integrity) and GameState.order.stage==saved.stage and int(GameState.order.from)==int(saved.from) and int(GameState.order.to)==int(saved.to),"old payout, cargo, destination IDs preserved")
	check(float(GameState.order.km)<3.0 and float(GameState.order.km)>0.1,"old inflated distance remapped to actual kilometers")
	var deadline:float=GameState.order.deadline
	check(GameState.save_game() and GameState.load_game(),"persist migrated active order")
	orders._migrate_expanded_order(GameState.order)
	check(is_equal_approx(float(GameState.order.deadline),deadline),"migration idempotent after reload")
	GameState.order.clear()
	orders.generate_offer()
	check(not GameState.order.is_empty() and int(GameState.order.get("map_revision",0))==3,"new offers use expanded revision")
	check(float(GameState.order.km)>0 and float(GameState.order.km)<3.0 and float(GameState.order.deadline)>GameState.minute,"new offers real distance and feasible timing")
	print("Expanded OSM: %d/%d PASS; sampled %d lanes"%[checks-failures,checks,sampled])
	get_tree().quit(0 if failures==0 else 1)
