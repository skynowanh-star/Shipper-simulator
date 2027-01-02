extends SceneTree
## Verifies actual built tiled meshes, bounded render nodes and lack of
## collision bodies; offline Python bake separately checks exact polygons.
var failures:=0
func check(ok:bool,label:String)->void:
	print("PASS " if ok else "FAIL ",label)
	if not ok:failures+=1
func _initialize()->void:run.call_deferred()
func run()->void:
	var world=load("res://scenes/main.tscn").instantiate()
	root.add_child(world)
	await process_frame
	check(world.load_zone("osm_city"),"real OSM scene loads")
	var g=world.city.graph
	var detail=world.city.get_node_or_null("RoadDetail3D")
	if detail==null:quit(1);return
	var st:Dictionary=detail.stats
	check(detail.edge_rows.size()==int(st.edge_spans) and detail.edge_rows.size()>2000,"baked modeled curb and shallow alley drainage rows")
	check(detail.lane_rows.size()==int(st.lane_details) and detail.lane_rows.size()>650,"actual road-integrated lane detail rows")
	check(detail.mesh_count>0 and detail.mesh_count<=400 and detail.triangle_count<240000,"bounded tiled render meshes=%d triangles=%d"%[detail.mesh_count,detail.triangle_count])
	check(detail.find_children("*","CollisionObject3D",true,false).is_empty() and detail.find_children("*","CollisionShape3D",true,false).is_empty(),"no new collision/hazard bodies")
	var wide:=0
	var alley:=0
	var potholes:=0
	var covers:=0
	var patches:=0
	var bad:=0
	for row in detail.edge_rows:
		var a:=Vector3(float(row[0]),0,float(row[1]))
		var b:=Vector3(float(row[2]),0,float(row[3]))
		var normal:=Vector3(-(b-a).normalized().z,0,(b-a).normalized().x)*float(row[4])
		var p:=a.lerp(b,.5)+normal*(float(row[5])+.10)
		for stop in g.stops:
			if p.distance_to(g.point_xz(stop.position_xz))<3.0 or p.distance_to(g.point_xz(stop.anchor_xz))<2.4:bad+=1
		if int(row[7])==0:wide+=1
		if int(row[7])==2:alley+=1
	for row in detail.lane_rows:
		var p:=Vector3(float(row[0]),0,float(row[1]))
		var near:Dictionary=g.nearest_edge(p)
		if near.is_empty() or float(near.distance)>float(near.edge.width_m)*.5:bad+=1
		if int(row[3])==0:covers+=1
		if int(row[3])==1:patches+=1
		if int(row[3])==2:potholes+=1
	check(bad==0 and g.stops.size()==60,"60 stop locations preserved; lane centers and sampled edge finishes safe")
	var mesh_ok:=true
	var ymin:=INF
	var ymax:=-INF
	for m in detail.get_children():
		if not m is MeshInstance3D:mesh_ok=false;continue
		var bounds:AABB=m.mesh.get_aabb()
		ymin=minf(ymin,bounds.position.y)
		ymax=maxf(ymax,bounds.end.y)
		mesh_ok=mesh_ok and m.mesh.get_surface_count()>0 and m.visibility_range_end<=150.0
	check(mesh_ok and ymin<.025 and ymax>.12 and ymax<.14,"actual beveled terrain relief %.3f–%.3fm, close-range culling"%[ymin,ymax])
	print("Wide sidewalk spans ",wide," alley gutters ",alley," manholes ",covers," repairs ",patches," potholes ",potholes)
	quit(1 if failures else 0)
