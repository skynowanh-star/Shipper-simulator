extends RefCounted
## Local density is derived from physical road class, not a city-wide spawn multiplier.
static func at(graph:RefCounted,pos:Vector3)->Dictionary:
	var edge:Dictionary=graph.nearest_edge(pos)
	var road:Dictionary=edge.get("edge",{})
	var width:=float(road.get("width_m",3.0))
	# QA14 road geometry deliberately widens all alleys to 4 m. Keep their
	# actual OSM class rather than misclassifying by width alone.
	if str(road.get("service",""))=="alley" or (str(road.get("highway",""))=="service" and width<=4.0) or width<3.6:
		return {"district":"alley","vehicles":7,"cars":0,"walkers":16}
	var arterial_length:=0.0
	for r in graph.edges_near(pos,60.0):
		if float(r.width_m)<6.8:continue
		var a:Vector3=graph.positions[int(r.a)]
		var b:Vector3=graph.positions[int(r.b)]
		if Geometry3D.get_closest_point_to_segment(pos,a,b).distance_to(pos)<60.0:
			arterial_length+=minf(a.distance_to(b),120.0)
	if width>=6.8:
		return {"district":"arterial","vehicles":16,"cars":4,"walkers":38}
	if width>=3.6:
		return {"district":"residential","vehicles":12,"cars":2 if arterial_length>=80.0 else 0,"walkers":32}
	return {"district":"alley","vehicles":7,"cars":0,"walkers":16}

static func distance_to_segment(a:Vector3,b:Vector3,c:Vector3,d:Vector3)->float:
	# Straight sidewalk segment versus the whole carriageway segment. Testing
	# endpoints alone misses diagonal paths across an adjacent street.
	if Geometry2D.segment_intersects_segment(Vector2(a.x,a.z),Vector2(b.x,b.z),Vector2(c.x,c.z),Vector2(d.x,d.z))!=null:return 0.0
	return minf(minf(a.distance_to(Geometry3D.get_closest_point_to_segment(a,c,d)),b.distance_to(Geometry3D.get_closest_point_to_segment(b,c,d))),minf(c.distance_to(Geometry3D.get_closest_point_to_segment(c,a,b)),d.distance_to(Geometry3D.get_closest_point_to_segment(d,a,b))))

static func safe_walk(graph:RefCounted,a:Vector3,b:Vector3)->bool:
	if a.distance_to(b)<1.5:return false
	for e in graph.edges_near(a.lerp(b,.5),a.distance_to(b)*.5+9.0):
		var c:Vector3=graph.positions[int(e.a)]
		var d:Vector3=graph.positions[int(e.b)]
		if distance_to_segment(a,b,c,d)<float(e.width_m)*.5+.30:return false
	for s in graph.stops:
		if distance_to_segment(a,b,graph.point_xz(s.position_xz),graph.point_xz(s.anchor_xz))<2.4:return false
	for i in range(ceili(a.distance_to(b)*2.0)+1):
		var p:=a.lerp(b,float(i)/maxf(1.,ceilf(a.distance_to(b)*2.0)))
		if graph.district_blocked(p,.28):return false
	return true
