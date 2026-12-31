extends Node
const TrafficScript := preload("res://scripts/traffic.gd")
var failures := 0
var total := 0

func check(ok: bool, msg: String) -> void:
	total += 1
	if ok:
		print("PASS: " + msg)
	else:
		failures += 1
		push_error("FAIL: " + msg)

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	GameState.set_process(false)
	var world := preload("res://scenes/main.tscn").instantiate()
	add_child(world)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var player: CharacterBody3D = world.get_node("Player")
	var step := float(Config.CITY.grid_step)
	var stop_line := float(Config.TRAFFIC.stop_line)
	var half := float(Config.CITY.road_width) * 0.5
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.05, 1.2, 2.15)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.exclude = [player.get_rid()]
	for i in Config.STOPS.size():
		var p := Config.stop_position(i)
		var cross := Vector3(roundf(p.x / step) * step, 0, roundf(p.z / step) * step)
		var dist_along := absf(p.z - cross.z)
		var dist_side := absf(p.x - cross.x)
		check(dist_along > stop_line + float(Config.ORDER.interaction_radius) and dist_side > half, "stop %d is at frontage and outside signal interaction radius" % i)
		var side := signf(p.x - cross.x)
		var travel := Vector3(cross.x + side * 2.2, 0, p.z)
		check(TrafficScript.crossing(travel, p, 12.5).is_empty(), "stop %d can be approached without crossing a red-light stop line" % i)
		q.transform = Transform3D(Basis.IDENTITY, p + Vector3.UP * 0.65)
		check(world.get_world_3d().direct_space_state.intersect_shape(q, 8).is_empty(), "stop %d has a clear bike-sized parking spot" % i)
	for start in Config.STOPS.size():
		for finish in Config.STOPS.size():
			if start == finish:
				continue
			var a := Config.stop_position(start)
			var b := Config.stop_position(finish)
			var route := Config.road_route_points(a, b)
			var legal := route.size() >= 2 and route[0].is_equal_approx(a) and route[-1].is_equal_approx(b)
			for j in range(1, route.size() - 2):
				var p := route[j]
				var next := route[j + 1]
				var midpoint := p.lerp(next, 0.5)
				var on_road := absf(midpoint.x - roundf(midpoint.x / step) * step) < 0.02 or absf(midpoint.z - roundf(midpoint.z / step) * step) < 0.02
				legal = legal and on_road and (is_equal_approx(p.x, next.x) or is_equal_approx(p.z, next.z))
			check(legal, "route %d→%d follows centerlines with curb endpoints" % [start, finish])
	print("Curbside map: %d/%d PASS; failures: %d" % [total - failures, total, failures])
	get_tree().quit(0 if failures == 0 else 1)
