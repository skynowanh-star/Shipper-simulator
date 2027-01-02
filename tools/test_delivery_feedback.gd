extends SceneTree
var total:=0
var failed:=0
func check(ok:bool,label:String)->void:
	total+=1
	if ok:print("PASS ",label)
	else:
		failed+=1
		push_error("FAIL "+label)
func _initialize()->void:run.call_deferred()
func run()->void:
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	for i in range(6):await physics_frame
	var world=current_scene
	var config=root.get_node("Config")
	var graph=config.active_road_graph
	var state=root.get_node("GameState")
	var space=world.get_world_3d().direct_space_state
	world.player.set_physics_process(false)
	state.set_process(false)
	world.set_process(false)
	var misses:=0
	var tested:=0
	for poly in graph.footprints:
		for i in poly.size():
			var a:Vector3=graph.point_xz(poly[i])
			var b:Vector3=graph.point_xz(poly[(i+1)%poly.size()])
			if a.distance_to(b)<.8:continue
			var mid:=a.lerp(b,.5)+Vector3.UP*.7
			var side:=Vector3.UP.cross((b-a).normalized())
			var ray:=PhysicsRayQueryParameters3D.create(mid+side*.3,mid-side*.3)
			ray.exclude=[world.player.get_rid()]
			if space.intersect_ray(ray).is_empty():misses+=1
			tested+=1
	check(misses==0,"solid original walls %d/%d"%[tested-misses,tested])
	var scenery=world.city.get_node("VisualCityV2")
	var extra_misses:=0
	var extra_tested:=0
	for e in scenery.extra_lots+scenery.real_infill_lots+scenery.context_infill_lots:
		var p:Vector3=e.pos
		var width:float=float(e.get("width",5.0))
		var side:=Basis(Vector3.UP,float(e.yaw)).x
		var center:=p+side*width*.5+Vector3.UP*.7
		var ray:=PhysicsRayQueryParameters3D.create(center+side*.5,center-side*.5)
		ray.exclude=[world.player.get_rid()]
		if space.intersect_ray(ray).is_empty():extra_misses+=1
		extra_tested+=1
	check(extra_misses==0,"solid supplemental houses %d/%d"%[extra_tested-extra_misses,extra_tested])
	# Sweep the actual bike collider into one original wall, plus one
	# supplemental house. Ray tests alone do not exercise the vehicle body.
	var bike=world.player
	var blocked:=0
	var sweeps:=0
	for e in scenery.extra_lots.slice(0,20)+scenery.real_infill_lots.slice(0,20)+scenery.context_infill_lots.slice(0,20):
		var center:Vector3=e.pos
		var side:=Basis(Vector3.UP,float(e.yaw)).x
		var w:float=float(e.get("width",5.0))
		var from:=center+side*(w*.5+2.2)+Vector3.UP*.04
		var yaw:=atan2(side.x,side.z)
		var hit:bool=bike.test_move(Transform3D(Basis(Vector3.UP,yaw),from),-side*3.5)
		if hit:blocked+=1
		sweeps+=1
	check(blocked==sweeps,"player shape cannot drive through %d/%d supplemental houses"%[blocked,sweeps])
	var road:Dictionary=graph.edges[0]
	var road_center:Vector3=graph.positions[int(road.a)].lerp(graph.positions[int(road.b)],.5)
	bike.position=road_center+Vector3.UP*.03
	bike._surface_timer=0
	bike._physics_process(.02)
	check(bike._surface_factor>.95,"full road speed factor")
	var field:=Vector3.ZERO
	var gap:=0.0
	for x in range(-560,561,20):
		for z in range(-560,561,20):
			var point:=Vector3(x,0,z)
			var nearest:Dictionary=graph.nearest_edge(point)
			if nearest.is_empty():continue
			var distance:float=nearest.distance-float(nearest.edge.width_m)*.5
			if distance>gap:
				gap=distance
				field=point
		if gap>20:break
	bike.position=field+Vector3.UP*.03
	bike._surface_timer=0
	bike._physics_process(.02)
	check(bike._surface_factor<.35,"off-road field no longer gives full-speed shortcut")
	var people:Dictionary=world.city.delivery_people
	check(people.size()==36,"all 36 staffed storefronts/doorstep NPCs")
	var shop_count:=0
	var npc_count:=0
	for id in config.delivery_stop_ids():
		var f=world.city.get_node("DeliveryFrontage_%d"%id)
		if config.stop_kind(id)=="pickup" and f.has_node("WindowDisplay") and f.has_node("Product2_6"):shop_count+=1
		if f.has_node("DeliveryPerson/DeliveryPersonCollision") and f.get_node("DeliveryPerson").global_position.distance_to(config.stop_frontage(id))<1.2:npc_count+=1
	check(shop_count==16,"all 16 pickups have displayed products storefront")
	check(npc_count==36,"all NPCs physical, close to actual doorway")
	if not state.has_character():state.create_character("QA delivery","Xanh ngọc","59-QA","Sài Gòn")
	state.resume_game()
	state.start_shift_now()
	state.order.clear()
	world.orders.generate_offer()
	state.order.from=12
	state.order.to=24
	state.order.boom=false
	state.order.change_address=false
	var customer:=str(state.order.customer_name)
	world._interact()
	check(state.order.stage=="pickup","actual main interact accepts job")
	world.player.position=graph.stop_anchor(12)+Vector3.UP*.03
	world._interact()
	check(state.order.stage=="pickup" and not world.city.delivery_spoken(12,"pickup"),"road centre pickup cannot chat or receive")
	world.player.position=graph.stop_at(12)+Vector3.UP*.03
	world.player.speed=5
	world._interact()
	check(state.order.stage=="pickup" and not world.city.delivery_spoken(12,"pickup"),"moving player cannot collect")
	world.player.speed=0
	world.city.refresh_delivery_people(world.player.position,12,"pickup",customer,.2)
	check(people[12].visible and people[12].tag.visible and people[12].parcel.visible,"active pickup NPC visible at real door with parcel")
	world._interact()
	check(state.order.stage=="pickup" and world.city.delivery_spoken(12,"pickup") and world.hud.dialogue_panel.visible and people[12].greeting>0,"first tap greets physical shopkeeper, no pickup yet")
	world._interact()
	check(state.order.stage=="delivery" and people[12].handover>0,"next tap exchanges parcel, starts delivery")
	world.player.position=graph.stop_at(24)+Vector3.UP*.03
	world.city.refresh_delivery_people(world.player.position,24,"delivery",customer,.2)
	check(people[24].visible and people[24].tag.text==customer,"customer name and physical model match order")
	var money:int=state.money
	world._interact()
	check(state.order.stage=="delivery" and world.city.delivery_spoken(24,"delivery") and state.money==money,"first tap talks with customer, no payment")
	world._interact()
	check(state.order.is_empty() and state.money>money and people[24].handover>0,"second tap handoff completes and pays exactly once")
	var payment:int=state.money
	world._interact()
	check(state.money==payment,"third tap no duplicate payout")
	print("FEEDBACK QA ",total-failed,"/",total)
	quit(1 if failed else 0)
