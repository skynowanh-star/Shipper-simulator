extends Node
var tests:=0
var failures:=0
func check(ok:bool,label:String)->void:
	tests+=1
	if ok:print("PASS: ",label)
	else:
		failures+=1
		push_error("FAIL: "+label)
func _ready()->void:
	run.call_deferred()
func run()->void:
	GameState.set_process(false)
	var world=preload("res://scenes/main.tscn").instantiate()
	add_child(world)
	await get_tree().process_frame
	check(world.load_zone("osm_city"),"load unchanged OSM city")
	var city=world.city
	var scenery=city.get_node("VisualCityV2")
	var g=Config.active_road_graph
	check(scenery.extra_lots.size()==1304 and scenery._walking_sites.size()>3040,"old synthetic lots and expanded walks")
	check(scenery.real_infill_lots.size()==465 and city.graph.real_infill_rects.size()==465 and g.real_infill_rects.size()==465,"real derived supplemental buildings visible/collision data copied")
	var shapes:=0
	for child in scenery.get_children():
		if str(child.name).begins_with("RealInfillTile_"):
			shapes+=child.get_child_count()
	check(scenery.context_infill_lots.size()==620 and city.graph.context_infill_rects.size()==620 and g.context_infill_rects.size()==620,"fictional context infill is separate")
	check(shapes==1085,"one fitted collider for each infill")
	var safe:=true
	var ids:Dictionary={}
	for entry in g.real_infill_rects+g.context_infill_rects:
		var p:Vector3=entry.pos
		var basis:Basis=entry.basis
		var w:float=entry.width
		var d:float=entry.depth
		var footprint:=PackedVector2Array()
		for corner in [Vector3(-w*.5,0,-d*.5),Vector3(w*.5,0,-d*.5),Vector3(w*.5,0,d*.5),Vector3(-w*.5,0,d*.5)]:
			var cp:Vector3=p+basis*corner
			footprint.append(Vector2(cp.x,cp.z))
			var road:Dictionary=g.nearest_edge(cp)
			if not road.is_empty() and float(road.distance)<float(road.edge.width_m)*.5+.2:safe=false
		for stop in g.stops:
			for key in ["position_xz","anchor_xz"]:
				var xy:Vector3=g.point_xz(stop[key])
				if Geometry2D.is_point_in_polygon(Vector2(xy.x,xy.z),footprint):safe=false
		if ids.has(entry.source_index):safe=false
		ids[entry.source_index]=true
	check(safe,"all infill avoids road corners and all 60 stop anchors")
	check(g.stops.size()==60,"delivery/service IDs retained with outer additions")
	world.get_node("HUD")._open_settings()
	var credit=world.get_node("HUD").pause_overlay.find_child("MapDataCredits",true,false)
	check(is_instance_valid(credit) and "Microsoft" in credit.text and "OpenStreetMap" in credit.text,"settings map credit")
	var terms=world.get_node("HUD").pause_overlay.find_child("MapDataLicenseText",true,false)
	check(is_instance_valid(terms) and "Community Data License Agreement" in terms.text,"offline CDLA full license is bundled")
	world.get_node("HUD").pause_overlay.close()
	print("Real infill QA %d/%d" % [tests-failures,tests])
	get_tree().quit(1 if failures else 0)
