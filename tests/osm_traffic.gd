extends Node
const LegacyTraffic := preload("res://scripts/traffic.gd")
func _ready()->void:
	_run.call_deferred()
func _run()->void:
	GameState.set_process(false)
	var world=preload("res://scenes/main.tscn").instantiate()
	add_child(world)
	await get_tree().process_frame
	if not world.load_zone("osm_city"):
		get_tree().quit(1);return
	var traffic=world.get_node("GraphTraffic")
	var player=world.player
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	for i in 360:await get_tree().physics_frame
	print("Graph approaches: ",traffic.approaches.size(),", vehicles: ",traffic.vehicles.size())
	var starts:Dictionary={}
	for vehicle in traffic.vehicles:
		if vehicle.started:starts[vehicle.body]=vehicle.body.position
	var overlaps:=0
	var lane_checks:=0
	var unsafe_lanes:=0
	for i in range(900):
		await get_tree().physics_frame
		for a in traffic.vehicles:
			if not a.started:continue
			if i%30==0:
				lane_checks+=1
				var g=Config.active_road_graph
				var legal:=false
				var p:Vector3=a.body.position
				for e in g.edges_near(p,11.0):
					if a.half.x>.7 and float(e.width_m)<6.8:continue
					if p.distance_to(Geometry3D.get_closest_point_to_segment(p,g.positions[int(e.a)],g.positions[int(e.b)]))<=float(e.width_m)*.5+.1:
						legal=true;break
				if not legal:unsafe_lanes+=1
			for b in traffic.vehicles:
				if a==b or not b.started:continue
				if LegacyTraffic.footprints_overlap(a.body.position,a.body.rotation.y,a.half,b.body.position,b.body.rotation.y,b.half):overlaps+=1
	var moving:=0
	for body in starts:
		if body.position.distance_to(starts[body])>5:moving+=1
	print("Started: ",starts.size(),", moving: ",moving,", overlapping pairs: ",overlaps,", road lane samples: ",lane_checks-unsafe_lanes,"/",lane_checks)
	var check_signals:=0
	for a in traffic.approaches:
		traffic.time=0
		var line: Vector3=a.line
		var direction:Vector3=a.direction
		var hit:Dictionary=traffic.signal_crossing(line-direction*1.5,line+direction*.5)
		if not hit.is_empty() and int(hit.node)==int(a.node):check_signals+=1
		print("Signal ",a.node," axis ",a.axis," hit ",not hit.is_empty())
	print("Signal crossings: ",check_signals,"/",traffic.approaches.size())
	var safe_bays:=true
	for stop in Config.active_road_graph.stops:
		var anchor:Vector3=Config.active_road_graph.point_xz(stop.anchor_xz)
		var park:Vector3=Config.active_road_graph.point_xz(stop.position_xz)
		safe_bays=safe_bays and traffic.signal_crossing(anchor,park).is_empty() and traffic.signal_crossing(park,anchor).is_empty()
	print("All 60 curb bays away from signals: ",safe_bays)
	var police_safe:bool=traffic.officers.size()>=3
	var models_live:=true
	for a in traffic.approaches:
		for k in 3:
			var bulb:MeshInstance3D=a.bulbs[k]
			models_live=models_live and str(bulb.name)==["LampRed","LampYellow","LampGreen"][k]
	traffic._refresh_signals()
	for a in traffic.approaches:
		var state:Dictionary=traffic.signal_state_for(a)
		for k in 3:
			var lamp:MeshInstance3D=a.bulbs[k]
			var expected:String=["red","yellow","green"][k] if state.color==["red","yellow","green"][k] else "off"
			models_live=models_live and lamp.material_override==traffic._signal_mats[expected]
	for o in traffic.officers:
		o.node.show()
	for o in traffic.officers:
		police_safe=police_safe and traffic._safe_shoulder(o.pos,.45) and traffic.police_witness_at(o.pos)
	for o in traffic.officers:o.node.hide()
	for o in traffic.officers:police_safe=police_safe and not traffic.police_witness_at(o.pos)
	print("Visible safe CSGT: ",traffic.officers.size()," clearance/visibility: ",police_safe," actual lamp state: ",models_live)
	var ok:bool=police_safe and models_live and safe_bays and starts.size()>=4 and moving>=4 and overlaps==0 and lane_checks>100 and unsafe_lanes==0 and traffic.approaches.size()>=3 and check_signals==traffic.approaches.size()
	print("OSM traffic pilot ", "PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)
