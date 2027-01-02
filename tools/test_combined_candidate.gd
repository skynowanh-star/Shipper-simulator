extends SceneTree
var total:=0
var failures:=0
func check(ok:bool,description:String)->void:
	total+=1
	if ok:print("PASS ",description)
	else:failures+=1;push_error("FAIL "+description)
func _initialize()->void:run.call_deferred()
func run()->void:
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	for i in range(5):await physics_frame
	var world=current_scene
	var cfg=root.get_node("Config")
	var state=root.get_node("GameState")
	state.set_process(false)
	world.player.set_physics_process(false)
	var scenery=world.city.get_node("VisualCityV2")
	var space=world.get_world_3d().direct_space_state
	var fence_total:=0
	var fence_hit:=0
	for node in scenery.get_children():
		if not str(node.name).begins_with("FrontageFenceTile_"):continue
		for col in node.get_children():
			fence_total+=1
			var side:Vector3=col.global_transform.basis.z
			var point:Vector3=col.global_position
			var ray:=PhysicsRayQueryParameters3D.create(point+side*.3,point-side*.3)
			ray.exclude=[world.player.get_rid()]
			if not space.intersect_ray(ray).is_empty():fence_hit+=1
	check(fence_total==250 and fence_hit==250,"250 visible frontage walls have physical collisions")
	var check_shape:=BoxShape3D.new()
	check_shape.size=Vector3(1.05,1.20,2.15)
	var query:=PhysicsShapeQueryParameters3D.new()
	query.shape=check_shape
	query.exclude=[world.player.get_rid()]
	var clear:=0
	for id in cfg.active_road_graph.stops.size():
		var p:Vector3=cfg.active_road_graph.stop_at(id)
		var d:Vector3=cfg.active_road_graph.point_xz(cfg.active_road_graph.stops[id].approach_xz)
		query.transform=Transform3D(Basis(Vector3.UP,atan2(-d.x,-d.z)),p+Vector3.UP*.65)
		if space.intersect_shape(query,8).is_empty():clear+=1
	check(clear==40,"all 40 existing delivery/service bays remain physically accessible")
	var model=world.player.get_node("Visual/VisualBikeAdapter")
	check(model._anti2 and model._hero!=null and model.rider==model._hero,"same rigged V2 hero on motorcycle")
	if model._hero!=null:
		for steer in [-1.0,0.0,1.0]:
			for i in range(12):model.animate(.1,3,steer,0.,0.)
			check(model._hero.grip_error<.04,"hands contact handlebar at steer %.0f: %.3fm"%[steer,model._hero.grip_error])
		check(model._hero.actor.scene_file_path.ends_with("char_shipper_main.glb"),"seated character is identical V2 avatar as on-foot")
	check(cfg.stop_name(2).contains("Lamino") and cfg.stop_name(19).contains("Hylan"),"fictional named coffee shops from data catalog")
	check(world.city.get_node("DeliveryFrontage_2/DoorName").text==cfg.stop_name(2),"physical shop sign matches order/GPS name")
	print("COMBINED QA ",total-failures,"/",total)
	quit(1 if failures else 0)
