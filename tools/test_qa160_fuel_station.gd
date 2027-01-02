extends SceneTree
const FuelStation = preload("res://scripts/fuel_station_visual.gd")
func _initialize()->void: run.call_deferred()
func run()->void:
	var cfg=root.get_node("Config")
	var graph=load("res://scripts/road_graph.gd").new()
	assert(graph.load_data("res://assets/zones/osm_city_v2/road_graph.tres"))
	var original_stops:int=graph.stops.size()
	var original_edges:int=graph.edges.size()
	cfg.active_road_graph=graph
	var p:Vector3=cfg.service_position("gas")
	var services=load("res://scripts/services.gd").new()
	root.add_child(services)
	var station=services.get_node_or_null("UrbanFuelStation")
	var ok:bool=station!=null
	if station!=null:
		ok=ok and station.position.distance_to(p)<.001
		ok=ok and station.find_children("*","CollisionObject3D",true,false).size()==0
		ok=ok and station.has_node("TexturedCanopyAndPumps") and station.has_node("PriceBoard") and station.has_node("StationName")
		ok=ok and station.get_node("FuelGradePrice").text.contains(str(root.get_node("RpgData").fuel_price_per_liter()))
		ok=ok and services.service_at(p)=="gas"
		var anchor:Vector3=graph.stop_anchor(8)
		ok=ok and p.distance_to(anchor)<3.0
		# Preserve the full approach, bay, and central aisle. All new geometry
		# is visual; verify sampled ground clearance against actual graph.
		for dz:float in [-.6,0.0,.6,1.2,1.8,2.2]:
			var probe:Vector3=station.transform*Vector3(0,0,dz)
			ok=ok and not graph.district_blocked(probe,.30)
		for side:int in [-1,1]:
			var probe:Vector3=station.transform*Vector3(side*1.67,0,1.61)
			ok=ok and not graph.district_blocked(probe,.30)
		services.refresh_layout()
		ok=ok and services.get_node_or_null("UrbanFuelStation")!=null
		ok=ok and services.get_child_count()==4
	var invalid=FuelStation.new()
	ok=ok and not invalid.build(p+Vector3(10,0,0),23000)
	invalid.free()
	ok=ok and original_stops==graph.stops.size() and original_edges==graph.edges.size()
	print("QA160 fuel station ", "PASS" if ok else "FAIL", " stops=",original_stops," edges=",original_edges," site=",p," station=",station!=null)
	quit(0 if ok else 1)
