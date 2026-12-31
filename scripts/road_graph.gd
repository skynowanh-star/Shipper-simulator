extends RefCounted
## Offline directed road graph for the experimental OSM city.
## Geometry and curb anchors are baked together. No map API / network at runtime.
var positions := PackedVector3Array()
var edges: Array = []
var stops: Array = []
var footprints: Array = []
var building_heights: Array = []
var street_furniture: Array = []
var bounds := Rect2()
var reverse_adjacency: Dictionary = {}
var adjacency: Dictionary = {}
var edge_by_id: Dictionary = {}
var active := false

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
	adjacency.clear()
	reverse_adjacency.clear()
	edge_by_id.clear()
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
		edges.append(r)
		edge_by_id[int(r.id)] = r
		if bool(r.allow_ab): _directed(a,c)
		if bool(r.allow_ba): _directed(c,a)
	for stop in raw.get("stops", []):
		if not edge_by_id.has(int(stop.road_id)): return false
		if int(stop.id) != stops.size(): return false
		stops.append(stop)
	for polygon in raw.get("building_footprints_xz", []):
		footprints.append(polygon)
	building_heights = raw.get("building_heights_m", [])
	street_furniture = raw.get("street_furniture", [])
	active = stops.size() == 12 and edges.size() > 5
	return active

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

## Dijkstra over a small graph. Deterministic tie-breaking by node ID.
func shortest(start: int, target: int) -> PackedInt32Array:
	var costs: Dictionary = {start:0.0}
	var parent: Dictionary = {}
	var queue: Array[int] = [start]
	var visited: Dictionary = {}
	while not queue.is_empty():
		var best := 0
		for i in range(1,queue.size()):
			if float(costs[queue[i]]) < float(costs[queue[best]]):
				best = i
		var node: int = queue[best]
		queue.remove_at(best)
		if visited.has(node): continue
		visited[node] = true
		if node == target:
			var out := PackedInt32Array([node])
			while node != start:
				node = int(parent[node])
				out.insert(0,node)
			return out
		for neighbor in adjacency.get(node,[]):
			var nxt := int(neighbor)
			var cost := float(costs[node])+positions[node].distance_to(positions[nxt])
			if cost < float(costs.get(nxt,INF)):
				costs[nxt] = cost
				parent[nxt] = node
				if not visited.has(nxt): queue.append(nxt)
	return PackedInt32Array()

func nearest_edge(position: Vector3) -> Dictionary:
	var p := Vector3(position.x,0,position.z)
	var best := INF
	var result: Dictionary = {}
	for r in edges:
		var a: Vector3 = positions[int(r.a)]
		var b: Vector3 = positions[int(r.b)]
		var anchor := Geometry3D.get_closest_point_to_segment(p,a,b)
		var distance := p.distance_squared_to(anchor)
		if distance < best:
			best = distance
			result = {"edge":r,"anchor":anchor,"distance":sqrt(best)}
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
