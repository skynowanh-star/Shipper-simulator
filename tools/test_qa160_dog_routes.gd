extends SceneTree
const Dogs=preload("res://scripts/avenue_dogs.gd")
var events:=0
func _initialize()->void:run.call_deferred()
func run()->void:
	var world=load("res://scenes/main.tscn").instantiate()
	root.add_child(world)
	await process_frame
	if not world.load_zone("osm_city"):quit(1);return
	world.set_process(false)
	world.player.set_physics_process(false)
	var dogs=world.city.get_node_or_null("AvenueDogs")
	if dogs==null:quit(1);return
	dogs.bitten.connect(func():events+=1)
	dogs.set_physics_process(false)
	var ok:bool=dogs.dogs.size()==5 and dogs.find_children("*","CollisionObject3D",true,false).is_empty()
	if not ok:print("QA160 dog import FAIL, count=",dogs.dogs.size());quit(1);return
	var first:Dictionary=dogs.dogs[0]
	var p:Vector3=first.anchor.position
	dogs.tick(p,.1,false)
	ok=ok and events==0
	dogs.tick(p,.1,true)
	ok=ok and events==1 and first.anim.current_animation=="Attack"
	for k in 70:dogs.tick(p,.05,true)
	ok=ok and events==1
	# Leave contact and return within cooldown; no double incident.
	dogs.tick(p+Vector3(0,0,2.0),.1,true)
	dogs.tick(first.anchor.position,.1,true)
	ok=ok and events==1
	# Documented path bound and no roaming off the prevalidated segment.
	for d in dogs.dogs:
		var anchor:Node3D=d.anchor
		for i in 40:
			dogs.tick(anchor.position+Vector3(0,0,4.0),.1,false)
			var nearest:=Geometry3D.get_closest_point_to_segment(anchor.position,d.a,d.b)
			ok=ok and nearest.distance_to(anchor.position)<.002
		ok=ok and d.anim.has_animation("Walk") and d.anim.has_animation("Idle") and d.anim.has_animation("Attack")
	print("QA160 dog routes ", "PASS" if ok else "FAIL", " count=",dogs.dogs.size()," events=",events," motion clip=",first.anim.current_animation)
	quit(0 if ok else 1)
