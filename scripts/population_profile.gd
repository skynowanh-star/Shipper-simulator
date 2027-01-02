extends RefCounted
## Local density is derived from physical road class, not a city-wide spawn multiplier.
# One approved prototype avenue; global density targets stay unchanged.
# Reuse actual graph road classes and exact prototype geography.
const AVENUE_ORIGIN:=Vector3(-203.4855,0,319.7159)
const AVENUE_FORWARD:=Vector3(-.60075015,0,-.79943684)
const AVENUE_SIDE:=Vector3(.79943684,0,-.60075015)
static func avenue_active(graph:RefCounted,pos:Vector3)->bool:
	var r:=pos-AVENUE_ORIGIN
	if r.dot(AVENUE_FORWARD)<-25.0 or r.dot(AVENUE_FORWARD)>105.0 or absf(r.dot(AVENUE_SIDE))>24.0:return false
	var e:Dictionary=graph.nearest_edge(pos)
	return not e.is_empty() and float(e.edge.width_m)>=6.8

static func avenue_walk_score(viewer:Vector3,p:Vector3)->float:
	var r:=p-AVENUE_ORIGIN
	var along:=r.dot(AVENUE_FORWARD)
	var side:=absf(r.dot(AVENUE_SIDE))
	if side<3.8 or side>12.0 or along< -15.0 or along>105.0:return 0.0
	# Prefer sidewalks ahead and beside the rider, not hidden parallel alleys.
	return -84.0 if (p-viewer).dot(AVENUE_FORWARD)>=-6.0 else -28.0

# The old walking dataset had only four usable forward paths here. The
# newly baked actual sidewalk spans were verified against every road,
# solid footprint, tree, fence and all 60 door corridors. Split their
# paved tops into disjoint short routes; apply the existing safe_walk
# gate again. No route is invented through the carriageway or building.
static func avenue_walks(graph:RefCounted)->Array:
	var output:Array=[]
	var data:Variant=JSON.parse_string(FileAccess.get_file_as_string("res://data/qa160_road_details.json"))
	if not data is Dictionary:return output
	for row in data.get("edges",[]):
		if int(row[7])!=0 or float(row[6])<.90:continue
		var a:=Vector3(float(row[0]),0,float(row[1]))
		var b:=Vector3(float(row[2]),0,float(row[3]))
		var tangent:Vector3=(b-a).normalized()
		var out:=Vector3(-tangent.z,0,tangent.x)*float(row[4])
		var offset:=float(row[5])+.065+lerpf(.39,float(row[6])-.08,.55)
		a+=out*offset;b+=out*offset
		var length:=a.distance_to(b)
		var count:=floori(length/4.8)
		for i in count:
			var p:=a+tangent*(float(i)*4.8+.45)
			var q:=p+tangent*3.35
			var rel:=p.lerp(q,.5)-AVENUE_ORIGIN
			var along:=rel.dot(AVENUE_FORWARD)
			var side:=absf(rel.dot(AVENUE_SIDE))
			if along< -16.0 or along>104.0 or side<4.0 or side>9.0:continue
			if absf(tangent.dot(AVENUE_FORWARD))<.92:continue
			if safe_walk(graph,p,q):
				output.append([p.x,p.z,q.x,q.z])
	return output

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
