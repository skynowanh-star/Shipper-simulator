extends Node
const Graph := preload("res://scripts/road_graph.gd")
func _ready() -> void:
	var graph := Graph.new()
	if not graph.load_data("res://assets/zones/osm_city_v2/road_graph.tres"):
		push_error("OSM graph did not load")
		get_tree().quit(1)
		return
	var checks := 0
	var fail := 0
	for a in graph.stops.size():
		for b in graph.stops.size():
			if a==b: continue
			var x: Vector3 = graph.stop_at(a)
			var y: Vector3 = graph.stop_at(b)
			var path: PackedVector3Array = graph.route(x,y)
			checks += 1
			if path.size()<2 or not path[0].is_equal_approx(x) or not path[-1].is_equal_approx(y):
				fail += 1
				push_error("No route %d -> %d" % [a,b])
	print("OSM graph: %d/%d PASS" % [checks-fail,checks])
	get_tree().quit(0 if fail==0 else 1)
