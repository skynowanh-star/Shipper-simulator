extends SceneTree
## Seed an actual signed OSM junction: opposing flows share one exit; long
## truck followed by a scooter, car from the crossing approach. Block exit.
var failed:=0
func check(ok:bool,label:String)->void:
	print("PASS " if ok else "FAIL ",label)
	if not ok:failed+=1
func _initialize()->void:run.call_deferred()
func seed_vehicle(v:Dictionary,center:Vector3,from:Vector3,to:Vector3,start:float,offset:float)->void:
	var incoming:Vector3=(center-from).normalized()
	var outgoing:Vector3=(to-center).normalized()
	var r1:=Vector3(-incoming.z,0,incoming.x)*offset
	var r2:=Vector3(-outgoing.z,0,outgoing.x)*offset
	var p:=center-incoming*start+r1
	v.body.position=p
	v.body.rotation.y=atan2(-incoming.x,-incoming.z)
	v.path=PackedVector3Array([p,center-incoming*1.3+r1,center+outgoing*1.3+r2,center+outgoing*16.0+r2,center+outgoing*40.0+r2])
	v.target=1
	v.speed=0.
	v.started=true
	v.gate=-1
	v.wait_since=-1.
	v.body.visible=true
	v.collider.disabled=false
func run()->void:
	var Legacy=load("res://scripts/traffic.gd")
	var state=root.get_node("GameState")
	state.set_process(false)
	var world=load("res://scenes/main.tscn").instantiate()
	root.add_child(world)
	await process_frame
	check(world.load_zone("osm_city"),"real OSM world")
	var t=world.graph_traffic
	var g=t.graph
	var center:Vector3=g.positions[2858]
	var east:Vector3=g.positions[2978]
	var west:Vector3=g.positions[2816]
	var south:Vector3=g.positions[2878]
	world.player.set_physics_process(false)
	world.player.position=east+Vector3.UP*20.
	t._population_timer=-10000.
	for v in t.vehicles:
		v.started=false
		v.body.hide()
		v.collider.disabled=true
	var truck:Dictionary={}
	var car:Dictionary={}
	var scooter:Dictionary={}
	for v in t.vehicles:
		if float(v.half.y)>2.4:truck=v
		elif float(v.half.x)>.7:car=v
		else:scooter=v
	check(not truck.is_empty() and not car.is_empty() and not scooter.is_empty(),"actual truck/car/scooter pool")
	seed_vehicle(truck,center,east,west,14.,1.6)
	seed_vehicle(scooter,center,east,west,22.,1.25)
	seed_vehicle(car,center,south,west,14.,1.6)
	var out:Vector3=(west-center).normalized()
	var right:=Vector3(-out.z,0,out.x)*1.6
	var blocker:=StaticBody3D.new()
	var cs:=CollisionShape3D.new()
	var shape:=BoxShape3D.new()
	shape.size=Vector3(2.0,1.7,4.5)
	cs.shape=shape
	cs.position.y=.89
	blocker.add_child(cs)
	blocker.position=center+out*10.9+right
	blocker.rotation.y=atan2(-out.x,-out.z)
	world.add_child(blocker)
	t.time=0.
	await physics_frame
	var entered_blocked:=false
	var center_cross_red:=0
	var collisions:=0
	var exited:Dictionary={}
	var prev:Dictionary={}
	for frame in range(3700):
		await physics_frame
		if frame==650:
			blocker.queue_free()
		for v in [truck,car,scooter]:
			if not v.started:continue
			var pos:Vector3=v.body.position
			var id:int=v.ordinal
			if prev.has(id):
				var hit:Dictionary=t.signal_crossing(prev[id],pos)
				if not hit.is_empty() and hit.color!="green":center_cross_red+=1
			prev[id]=pos
			if frame<650 and pos.distance_to(center)<4.0:entered_blocked=true
			for o in [truck,car,scooter]:
				if o!=v and o.started and Legacy.footprints_overlap(pos,v.body.rotation.y,v.half,o.body.position,o.body.rotation.y,o.half):collisions+=1
			if frame>650 and (pos-center).dot(out)>13.:
				exited[id]=frame-650
				# End-of-fixture removal only, after driving clear; production
				# cars retain their cycle and are never teleported here.
				v.started=false
				v.body.hide()
				v.collider.set_deferred("disabled",true)
		if exited.size()==3:break
	print("blocked entry=",entered_blocked," exits in frames=",exited," collisions=",collisions," red/yellow crossings=",center_cross_red)
	for v in [truck,car,scooter]:
		print("ordinal=",v.ordinal," position=",v.body.position-center," gate=",v.gate," speed=",v.speed," target=",v.target)
		if t.has_method("_exit_available") and v.started:print("DIAG time=",t.time," owner=",t._junction_owner," state=",t._entry_signal(v,int(v.gate))," exit=",t._exit_available(v,int(v.gate),t._route_samples(v)))
	check(not entered_blocked,"blocked exit: no entry into crossing")
	check(exited.size()==3,"all three clear after blocker release within two 25s signal cycles")
	check(collisions==0,"no footprint overlap")
	check(center_cross_red==0,"no red/yellow crossing")
	quit(1 if failed else 0)
