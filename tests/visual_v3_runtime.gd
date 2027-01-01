extends Node
var count:=0
var failures:=0
func check(ok:bool, label:String)->void:
	count+=1
	if ok: print("PASS: ",label)
	else:
		failures+=1
		push_error("FAIL: "+label)
func _ready()->void:
	_run.call_deferred()
func _run()->void:
	GameState.set_process(false)
	var world:=preload("res://scenes/main.tscn").instantiate()
	add_child(world)
	await get_tree().process_frame
	check(world.load_zone("osm_city"),"load real city")
	var city:=world.get_node("City")
	var scenery=city.get_node("VisualCityV2")
	var art=city.get_node("VisualRemasterV3")
	check(scenery.extra_lots.size()==1304,"existing fictional lot locations preserved")
	check(art.counts.glass>5000 and art.counts.frame>5000,"complete side architecture")
	check(art.counts.paving>1304 and art.counts.curb>0,"paved lots and street edges")
	check(art.find_children("*","CollisionObject3D",true,false).is_empty(),"remaster introduces zero collision bodies")
	var instances:=0
	var batches:=0
	var all_batched:=true
	for node in art.get_children():
		if not node is MultiMeshInstance3D:
			all_batched=false
			continue
		batches+=1
		instances+=node.multimesh.instance_count
		all_batched=all_batched and node.visibility_range_end>0 and node.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	check(all_batched and instances>10000 and batches<1600,"bounded tiled instancing / no extra shadow draw")
	check(city.graph.stops.size()==40,"all delivery and service bays retained")
	check(world.get_node("WorldEnvironment").environment.sky!=null,"procedural sky resource")
	print("Visual V3 %d/%d PASS • %d mesh instances in %d batches" % [count-failures,count,instances,batches])
	get_tree().quit(0 if failures==0 else 1)
