extends Node
var checks:=0
var failures:=0
func check(ok:bool,msg:String)->void:
	checks+=1
	if not ok:
		failures+=1
		push_error("FAIL: "+msg)
func _ready()->void:
	_run.call_deferred()
func _run()->void:
	GameState.set_process(false)
	var world:=preload("res://scenes/main.tscn").instantiate()
	add_child(world)
	await get_tree().process_frame
	check(world.load_zone("osm_city"),"load real expanded city")
	await get_tree().physics_frame
	await get_tree().physics_frame
	var graph=Config.active_road_graph
	var pickups:=Config.delivery_stop_ids("pickup")
	var drops:=Config.delivery_stop_ids("dropoff")
	check(pickups.size()==16 and drops.size()==20 and graph.stops.size()==40,"16 pickup + 20 customer sites; four reserved services/spawn")
	var buildings:Dictionary={}
	for id in Config.delivery_stop_ids():
		var stop:Dictionary=graph.stops[id]
		var park:Vector3=graph.stop_at(id)
		var anchor:Vector3=graph.stop_anchor(id)
		var front:Vector3=Config.stop_frontage(id)
		var outward:Vector3=graph.point_xz(stop.frontage_outward_xz)
		var road:Dictionary=graph.edge_by_id[int(stop.road_id)]
		check(stop.has("frontage_xz") and park.distance_to(front)>=1.44 and park.distance_to(front)<=3.501 and outward.dot(park-front)>1.3,"door-adjacent bay %d"%id)
		check(not buildings.has(int(stop.frontage_building)),"one dedicated entrance per footprint %d"%id)
		buildings[int(stop.frontage_building)]=true
		var ring:Array=graph.footprints[int(stop.frontage_building)]
		var edge:=int(stop.frontage_edge)
		var a:Vector3=graph.point_xz(ring[edge])
		var b:Vector3=graph.point_xz(ring[(edge+1)%ring.size()])
		check(front.distance_to(Geometry3D.get_closest_point_to_segment(front,a,b))<.003,"frontage on source wall %d"%id)
		check(park.distance_to(anchor)>=float(road.width_m)*.5+.95 and float(stop.junction_clearance_m)>=12.0,"pad off carriageway and junction %d"%id)
		check(Config.is_at_delivery_stop(id,park) and not Config.is_at_delivery_stop(id,anchor),"cannot accept from road %d"%id)
		var facade:Node3D=world.city.get_node_or_null("DeliveryFrontage_%d"%id)
		check(facade!=null and facade.position.distance_to(front)<.003 and facade.has_node("DoorName") and facade.get_node("DoorName").text==Config.stop_name(id),"visual door and correct shop/address sign %d"%id)
	check(GameState.create_character("QA COD","Xanh ngọc","59-QA","Sài Gòn"),"create profile")
	GameState.resume_game()
	GameState.advance_clock(30)
	GameState.job="cod_courier"
	var orders=world.orders
	orders.rng.seed=991337
	var seen_p:Dictionary={}
	var seen_d:Dictionary={}
	var seen_names:Dictionary={}
	var all_valid:=true
	for i in 160:
		GameState.order.clear()
		orders.generate_offer()
		if GameState.order.is_empty():
			all_valid=false
			continue
		var order:=GameState.order
		all_valid=all_valid and Config.valid_delivery_pair(int(order.from),int(order.to)) and not str(order.customer_name).is_empty()
		seen_p[int(order.from)]=true
		seen_d[int(order.to)]=true
		seen_names[str(order.customer_name)]=true
	check(all_valid and seen_p.size()>=14 and seen_d.size()>=18 and seen_names.size()>=90,"160 seeded randomized offers use varied named customers and legal stop kinds")
	# Force new appended IDs for explicit save/pickup/COD delivery verification.
	GameState.order.from=12
	GameState.order.to=24
	GameState.order.km=Config.route_km(12,24)
	GameState.order.boom=false
	GameState.order.change_address=false
	var customer:=str(GameState.order.customer_name)
	orders.interact_at(world.player.position)
	check(GameState.order.stage=="pickup","accept appended COD order")
	orders.interact_at(graph.stop_anchor(12))
	check(GameState.order.stage=="pickup","road-centre pickup rejected")
	orders.interact_at(Config.stop_position(12))
	check(GameState.order.stage=="delivery","door-bay pickup accepted")
	check(GameState.save_game(),"save active appended order")
	Config.deactivate_osm_city()
	GameState.order.clear()
	check(GameState.load_game() and int(GameState.order.from)==12 and int(GameState.order.to)==24 and str(GameState.order.customer_name)==customer,"pre-zone startup validates appended IDs and saved customer name")
	check(Config.activate_osm_city(),"reactivate graph")
	orders.interact_at(graph.stop_anchor(24))
	check(GameState.order.stage=="delivery","road-centre COD delivery rejected")
	orders.interact_at(Config.stop_position(24))
	check(GameState.order.is_empty() and not GameState.delivery_history.is_empty() and str(GameState.delivery_history[-1].customer_name)==customer,"door-bay COD delivery and named history")
	print("OSM frontage/named COD: %d/%d PASS; %d/%d/%d unique pickups/customers/names"%[checks-failures,checks,seen_p.size(),seen_d.size(),seen_names.size()])
	get_tree().quit(0 if failures==0 else 1)
