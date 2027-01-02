extends RefCounted
## Offline directed road graph for the experimental OSM city.
## Geometry and curb anchors are baked together. No map API / network at runtime.
var positions := PackedVector3Array()
var edges: Array = []
var stops: Array = []
var footprints: Array = []
var building_heights: Array = []
var street_furniture: Array = []
var fictional_lot_centers:=PackedVector3Array()
# Non-routing collision-safe scenery derived from independently licensed building footprints.
var real_infill_rects: Array[Dictionary] = []
var context_infill_rects: Array[Dictionary] = []
var bounds := Rect2()
var reverse_adjacency: Dictionary = {}
var adjacency: Dictionary = {}
var edge_by_id: Dictionary = {}
var active := false

const CELL_SIZE := 48.0
const ROUTE_CACHE_LIMIT := 192
var _edge_cells: Dictionary = {}
var _footprint_cells: Dictionary = {}
var _path_cache: Dictionary = {}
# Fictional district collision metadata stays separate from authoritative OSM
# roads and buildings. Used for safe shoulder selection and saved-pose recovery.
var district_polygons:Array[PackedVector2Array]=[]
var district_coverage:Dictionary={}
var _district_cells:Dictionary={}


func _cell(x: float, z: float) -> Vector2i:
	return Vector2i(floori(x/CELL_SIZE),floori(z/CELL_SIZE))

func _insert_cells(index: Dictionary, id: int, lo: Vector2, hi: Vector2) -> void:
	var a := _cell(lo.x, lo.y)
	var b := _cell(hi.x, hi.y)
	for x in range(a.x,b.x+1):
		for z in range(a.y,b.y+1):
			var key := Vector2i(x,z)
			if not index.has(key): index[key] = []
			index[key].append(id)

func _near_ids(index: Dictionary, position: Vector3, radius: float) -> Array:
	var a := _cell(position.x-radius,position.z-radius)
	var b := _cell(position.x+radius,position.z+radius)
	var seen: Dictionary = {}
	for x in range(a.x,b.x+1):
		for z in range(a.y,b.y+1):
			for id in index.get(Vector2i(x,z),[]):
				seen[id] = true
	return seen.keys()

## Conservative AABB bucket query for minimap/visual culling.
func edges_near(position: Vector3, radius: float) -> Array:
	var result: Array=[]
	for id in _near_ids(_edge_cells,position,maxf(0.0,radius)):
		result.append(edges[int(id)])
	return result

func footprints_near(position: Vector3, radius: float) -> Array:
	var result: Array=[]
	for id in _near_ids(_footprint_cells,position,maxf(0.0,radius)):
		result.append(footprints[int(id)])
	return result

func load_data(path: String) -> bool:
	var raw: Variant
	if path.ends_with(".tres"):
		var resource := load(path) as Resource
		if resource == null:return false
		raw = JSON.parse_string(str(resource.get("json_data")))
	else:
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null:return false
		raw = JSON.parse_string(file.get_as_text())
	if not raw is Dictionary or int(raw.get("schema_version", 0)) != 1:
		return false
	positions.clear()
	edges.clear()
	stops.clear()
	footprints.clear()
	building_heights.clear()
	street_furniture.clear()
	fictional_lot_centers.clear()
	real_infill_rects.clear()
	context_infill_rects.clear()
	adjacency.clear()
	reverse_adjacency.clear()
	edge_by_id.clear()
	_edge_cells.clear()
	_footprint_cells.clear()
	_path_cache.clear()
	district_polygons.clear()
	_district_cells.clear()
	district_coverage.clear()
	active = false
	for p in raw.get("node_positions_xz", []):
		if not p is Array or p.size() != 2: return false
		positions.append(Vector3(float(p[0]), 0, float(p[1])))
	var b: Array = raw.get("bounds_xz", [])
	if b.size() != 4: return false
	bounds = Rect2(float(b[0]), float(b[1]), float(b[2])-float(b[0]), float(b[3])-float(b[1]))
	for r in raw.get("roads", []):
		var a := int(r.get("a", -1))
		var c := int(r.get("b", -1))
		if mini(a, c) < 0 or maxi(a, c) >= positions.size() or a == c: return false
		var width := float(r.get("width_m", 0.0))
		if width < 2.5 or width > 16.0: return false
		var p0 := positions[a]
		var p1 := positions[c]
		var half := Vector2.ONE * width * 0.5
		_insert_cells(_edge_cells,edges.size(),Vector2(minf(p0.x,p1.x),minf(p0.z,p1.z))-half,Vector2(maxf(p0.x,p1.x),maxf(p0.z,p1.z))+half)
		edges.append(r)
		edge_by_id[int(r.id)] = r
		if bool(r.allow_ab): _directed(a,c)
		if bool(r.allow_ba): _directed(c,a)
	for stop in raw.get("stops", []):
		if not edge_by_id.has(int(stop.road_id)): return false
		if int(stop.id) != stops.size(): return false
		var id:=int(stop.id)
		var kind:=str(stop.get("kind",""))
		if id<4 and kind!="pickup" or id>=4 and id<8 and kind!="dropoff" or id>=8 and id<11 and kind!="service" or id==11 and kind!="spawn" or id>11 and kind not in ["pickup","dropoff"]: return false
		stops.append(stop)
	# Optional editable fictional shop catalog keyed by stable stop IDs.
	if path.ends_with("osm_city_v2/road_graph.tres"):
		var catalog:Variant=JSON.parse_string(FileAccess.get_file_as_string("res://data/shop_catalog.json"))
		if catalog is Dictionary:
			for stop in stops:
				if str(stop.kind)!="pickup":continue
				var entry:Variant=catalog.get("shops",{}).get(str(int(stop.id)),{})
				if entry is Dictionary and not entry.is_empty():
					stop["name"]=str(entry.get("name",stop.name))
					stop["shop_category"]=str(entry.get("category","food"))
					stop["products"]=entry.get("products",[])
					stop["shop_color"]=str(entry.get("color","#a36c35"))
					stop["shop_facade"]=str(entry.get("facade",""))
	for polygon in raw.get("building_footprints_xz", []):
		if not polygon is Array or polygon.size()<3: return false
		var lo := Vector2(INF,INF)
		var hi := Vector2(-INF,-INF)
		for p in polygon:
			lo=Vector2(minf(lo.x,float(p[0])),minf(lo.y,float(p[1])))
			hi=Vector2(maxf(hi.x,float(p[0])),maxf(hi.y,float(p[1])))
		_insert_cells(_footprint_cells,footprints.size(),lo,hi)
		footprints.append(polygon)
	building_heights = raw.get("building_heights_m", [])
	street_furniture = raw.get("street_furniture", [])
	if path.ends_with("osm_city_v2/road_graph.tres"):_load_district_metadata()
	active = stops.size() >= 12 and edges.size() > 5
	return active

func _district_add(poly:PackedVector2Array)->void:
	if poly.size()<3:return
	var lo:=Vector2(INF,INF)
	var hi:=Vector2(-INF,-INF)
	for p in poly:
		lo=Vector2(minf(lo.x,p.x),minf(lo.y,p.y))
		hi=Vector2(maxf(hi.x,p.x),maxf(hi.y,p.y))
	_insert_cells(_district_cells,district_polygons.size(),lo,hi)
	district_polygons.append(poly)

func _district_rect(v:Array,depth:float)->void:
	var center:=Vector2(float(v[0]),float(v[1]))
	var yaw:=float(v[2])
	var w:=float(v[3])
	var poly:=PackedVector2Array()
	for corner in [Vector2(-w*.5,-depth*.5),Vector2(w*.5,-depth*.5),Vector2(w*.5,depth*.5),Vector2(-w*.5,depth*.5)]:
		poly.append(center+(corner as Vector2).rotated(-yaw))
	_district_add(poly)

func _load_district_metadata()->void:
	var res:=load("res://assets/zones/osm_city_v2/district_expansion.tres") as Resource
	if res==null:return
	var data:Variant=JSON.parse_string(str(res.get("json_data")))
	if not data is Dictionary:return
	district_coverage=data.get("meta",{})
	for row in data.get("lots",[]):_district_rect(row,float(row[4]))
	for row in data.get("polygons",[]):
		var poly:=PackedVector2Array()
		for p in row[0]:poly.append(Vector2(float(p[0]),float(p[1])))
		_district_add(poly)
	for row in data.get("fences",[]):_district_rect(row,.20)
	# Waterway is rendered and screened by real bank walls. The indexed
	# polygons also reject an old save accidentally parked in the canal.
	var water:=load("res://assets/zones/osm_city_v2/district_water.tres") as Resource
	if water!=null:
		var wd:Variant=JSON.parse_string(str(water.get("json_data")))
		if wd is Dictionary:
			district_coverage["water_area_m2"]=wd.get("meta",{}).get("water_area_m2",0.)
			district_coverage["water_bank_panels"]=wd.get("meta",{}).get("bank_panels",0)
			for row in wd.get("triangles",[]):
				var poly:=PackedVector2Array()
				for p in row:poly.append(Vector2(float(p[0]),float(p[1])))
				_district_add(poly)
			for row in wd.get("rails",[]):_district_rect(row,.20)

## Query exact baked fictional walls/footprints with a small optional margin;
## catches an old save located inside a new closed building even when a
## physics overlap on the hollow triangle shell alone would miss it.
func district_blocked(pos:Vector3,margin:float=.0)->bool:
	var p:=Vector2(pos.x,pos.z)
	for id in _near_ids(_district_cells,pos,maxf(.1,margin)):
		var poly:PackedVector2Array=district_polygons[int(id)]
		if Geometry2D.is_point_in_polygon(p,poly):return true
		if margin>0:
			for j in poly.size():
				if p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p,poly[j],poly[(j+1)%poly.size()]))<margin*margin:return true
	return false

func _directed(a: int,b: int) -> void:
	if not adjacency.has(a): adjacency[a] = []
	if not reverse_adjacency.has(b): reverse_adjacency[b] = []
	adjacency[a].append(b)
	reverse_adjacency[b].append(a)

func point_xz(v: Array) -> Vector3:
	return Vector3(float(v[0]),0,float(v[1]))

func stop_at(index: int) -> Vector3:
	return point_xz(stops[index].position_xz)

func stop_anchor(index: int) -> Vector3:
	return point_xz(stops[index].anchor_xz)

## A* with a binary heap and bounded endpoint cache. Same optimal metric as Dijkstra,
## but city-scale routes avoid full scans as the minimap updates every frame.
func _heap_less(a: Vector2, b: Vector2) -> bool:
	return a.x<b.x or (is_equal_approx(a.x,b.x) and a.y<b.y)

func _heap_push(heap: Array[Vector2], value: Vector2) -> void:
	heap.append(value)
	var i := heap.size()-1
	while i>0:
		var p := (i-1) >> 1
		if not _heap_less(heap[i],heap[p]): break
		var old := heap[p]
		heap[p]=heap[i]
		heap[i]=old
		i=p

func _heap_pop(heap: Array[Vector2]) -> Vector2:
	var value := heap[0]
	var last: Vector2 = heap.pop_back()
	if heap.is_empty(): return value
	heap[0]=last
	var i := 0
	while i*2+1 < heap.size():
		var c := i*2+1
		if c+1<heap.size() and _heap_less(heap[c+1],heap[c]): c+=1
		if not _heap_less(heap[c],heap[i]): break
		var old := heap[c]
		heap[c]=heap[i]
		heap[i]=old
		i=c
	return value

func shortest(start: int, target: int) -> PackedInt32Array:
	var key := Vector2i(start,target)
	if _path_cache.has(key): return _path_cache[key]
	var costs: Dictionary = {start:0.0}
	var parent: Dictionary = {}
	var queue: Array[Vector2] = [Vector2(positions[start].distance_to(positions[target]),float(start))]
	var visited: Dictionary = {}
	var out := PackedInt32Array()
	while not queue.is_empty():
		var node := int(_heap_pop(queue).y)
		if visited.has(node): continue
		visited[node]=true
		if node == target:
			out.append(node)
			while node != start:
				node = int(parent[node])
				out.insert(0,node)
			break
		for neighbor in adjacency.get(node,[]):
			var nxt := int(neighbor)
			if visited.has(nxt): continue
			var cost := float(costs[node])+positions[node].distance_to(positions[nxt])
			if cost < float(costs.get(nxt,INF)):
				costs[nxt]=cost
				parent[nxt]=node
				_heap_push(queue,Vector2(cost+positions[nxt].distance_to(positions[target]),float(nxt)))
	if _path_cache.size()>=ROUTE_CACHE_LIMIT:
		_path_cache.erase(_path_cache.keys()[0])
	_path_cache[key]=out
	return out

func nearest_edge(position: Vector3) -> Dictionary:
	var p := Vector3(position.x,0,position.z)
	var best := INF
	var result: Dictionary = {}
	# Radius is an exact stopping condition: any unqueried AABB is farther away.
	var radius := 12.0
	while radius<maxf(bounds.size.x,bounds.size.y)*2.0:
		for r in edges_near(p,radius):
			var a: Vector3 = positions[int(r.a)]
			var b: Vector3 = positions[int(r.b)]
			var anchor := Geometry3D.get_closest_point_to_segment(p,a,b)
			var distance := p.distance_squared_to(anchor)
			if distance<best or (is_equal_approx(distance,best) and not result.is_empty() and int(r.id)<int(result.edge.id)):
				best=distance
				result={"edge":r,"anchor":anchor,"distance":sqrt(best)}
		if best<=radius*radius: return result
		radius*=2.0
	return result

func _unique(points: PackedVector3Array) -> PackedVector3Array:
	var result := PackedVector3Array()
	for p in points:
		if result.is_empty() or p.distance_to(result[-1]) > 0.015: result.append(p)
	return result

func _length(path: PackedVector3Array) -> float:
	var s := 0.0
	for i in range(1,path.size()):
		s += path[i].distance_to(path[i-1])
	return s

## Snap start and finish to graph. Try all permitted direction choices; no diagonal
## shortcuts through buildings. A same-edge legal direct path is also considered.
func route(from: Vector3,to: Vector3) -> PackedVector3Array:
	var src := nearest_edge(from)
	var dst := nearest_edge(to)
	if src.is_empty() or dst.is_empty(): return PackedVector3Array()
	var a: Dictionary = src.edge
	var b: Dictionary = dst.edge
	var sa: Vector3 = src.anchor
	var da: Vector3 = dst.anchor
	var starts: Array[int] = []
	var targets: Array[int] = []
	if bool(a.allow_ab): starts.append(int(a.b))
	if bool(a.allow_ba): starts.append(int(a.a))
	if bool(b.allow_ab): targets.append(int(b.a))
	if bool(b.allow_ba): targets.append(int(b.b))
	var prefix := PackedVector3Array([Vector3(from.x,0,from.z),sa])
	var tail := PackedVector3Array([da,Vector3(to.x,0,to.z)])
	var best := PackedVector3Array()
	var cost := INF
	if int(a.id)==int(b.id):
		var direction := positions[int(a.b)] - positions[int(a.a)]
		var along := (da-sa).dot(direction)
		if (along >= 0 and bool(a.allow_ab)) or (along <= 0 and bool(a.allow_ba)):
			best = _unique(prefix+tail)
			cost = _length(best)
	for s in starts:
		for t in targets:
			var ids := shortest(s,t)
			if ids.is_empty(): continue
			var p := prefix.duplicate()
			for id in ids:
				p.append(positions[id])
			p.append_array(tail)
			p = _unique(p)
			var c := _length(p)
			if c < cost:
				cost = c
				best = p
	return best
