extends Node
var total := 0
var failed := 0
func check(ok: bool,msg: String) -> void:
	total += 1
	if ok:print("PASS: ",msg)
	else:
		failed+=1
		push_error("FAIL: "+msg)
func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	GameState.set_process(false)
	var world := preload("res://scenes/main.tscn").instantiate()
	add_child(world)
	await get_tree().process_frame
	check(world.load_zone("osm_city"),"load experimental OSM zone")
	await get_tree().physics_frame
	await get_tree().physics_frame
	var city = world.get_node("City")
	var player = world.get_node("Player")
	check(Config.active_road_graph != null and city.get_extent()>180.0,"actual map extent and graph active")
	check(city.get_stop_positions().size()==36,"36 delivery bays")
	check(player.position.distance_to(city.get_spawn().origin)<0.2,"graph spawn matches player")
	var query := PhysicsShapeQueryParameters3D.new()
	var shape := BoxShape3D.new()
	shape.size=Vector3(1.05,1.2,2.15)
	query.shape=shape
	query.exclude=[player.get_rid()]
	for i in Config.active_road_graph.stops.size():
		var p: Vector3 = Config.active_road_graph.stop_at(i)
		var d: Vector3 = Config.active_road_graph.point_xz(Config.active_road_graph.stops[i].approach_xz)
		query.transform=Transform3D(Basis(Vector3.UP,atan2(-d.x,-d.z)),p+Vector3.UP*0.65)
		check(world.get_world_3d().direct_space_state.intersect_shape(query,8).is_empty(),"clear OSM bay %d" % i)
	check(GameState.create_character("QA","Xanh ngọc","59-QA","Sài Gòn"),"profile")
	GameState.resume_game()
	GameState.advance_clock(30)
	var orders=world.get_node("OrderManager")
	orders.generate_offer()
	GameState.order.boom=false
	GameState.order.change_address=false
	orders.interact_at(player.position)
	var pickup := int(GameState.order.from)
	var drop := int(GameState.order.to)
	check(Config.route_km(pickup,drop)>0,"route distance from graph")
	orders.interact_at(Config.stop_position(pickup))
	check(str(GameState.order.stage)=="delivery","pickup using real bay")
	orders.interact_at(Config.stop_position(drop))
	check(GameState.order.is_empty(),"delivery using real bay")
	check(world.load_zone("city") and Config.active_road_graph==null,"return to original map")
	print("OSM city runtime pilot: %d/%d PASS" % [total-failed,total])
	get_tree().quit(0 if failed==0 else 1)
