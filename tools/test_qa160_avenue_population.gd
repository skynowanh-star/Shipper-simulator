extends SceneTree
const ORIGIN:=Vector3(-203.4855,0,319.7159)
const FORWARD:=Vector3(-.60075015,0,-.79943684)
const SIDE:=Vector3(.79943684,0,-.60075015)
func _initialize()->void:run.call_deferred()
func run()->void:
	var state=root.get_node("GameState")
	state.set_process(false)
	var world=load("res://scenes/main.tscn").instantiate()
	root.add_child(world)
	await process_frame
	if not world.load_zone("osm_city"):quit(1);return
	world.set_process(false)
	world.player.set_physics_process(false)
	world.player.position=ORIGIN+FORWARD.cross(Vector3.UP)*1.4+Vector3.UP*.03
	world.player.rotation.y=atan2(-FORWARD.x,-FORWARD.z)
	var visual=world.city.get_node("VisualCityV2")
	var t=world.graph_traffic
	var legacy=load("res://scripts/traffic.gd")
	var profile=load("res://scripts/population_profile.gd")
	var totals:=Vector3.ZERO
	var visible_max:=Vector3.ZERO
	var samples:=0
	var overlaps:=0
	for frame in range(2100):
		await physics_frame
		if frame%30==0:
			for v in t.vehicles:
				if not v.started:continue
				for o in t.vehicles:
					if o==v or not o.started:continue
					if legacy.footprints_overlap(v.body.position,v.body.rotation.y,v.half,o.body.position,o.body.rotation.y,o.half):overlaps+=1
		if frame<600 or frame%120!=0:continue
		var moving:=0;var stopped:=0;var people:=0;var local:=0;var local_walkers:=0
		var assigned:=0
		var details:Array=[]
		for v in t.vehicles:
			if not v.started:continue
			var p:Vector3=v.body.position-ORIGIN
			if p.length()<125.0:local+=1
			if bool(v.get("avenue",false)) and p.length()<125.0:assigned+=1
			if frame==1200 or frame==1920:
				if bool(v.get("avenue",false)) or (p.dot(FORWARD)>-5.0 and p.dot(FORWARD)<95.0 and absf(p.dot(SIDE))<3.55):details.append([v.ordinal,snappedf(p.dot(FORWARD),.1),snappedf(p.dot(SIDE),.1),snappedf(float(v.speed),.1),v.gate,t._junction_owner.get(v.gate,-1)])
			if p.dot(FORWARD)<-5.0 or p.dot(FORWARD)>95.0 or absf(p.dot(SIDE))>3.55:continue
			if float(v.speed)>.4:moving+=1
			else:stopped+=1
		for ped in visual._pedestrians:
			if not ped.node.visible or int(ped.site)<0:continue
			var p:Vector3=ped.node.position-ORIGIN
			if p.length()<75.0:local_walkers+=1
			if p.dot(FORWARD)<-5.0 or p.dot(FORWARD)>72.0 or absf(p.dot(SIDE))<3.8 or absf(p.dot(SIDE))>12.0:continue
			people+=1
		print("t=",frame/60.0," avenue moving=",moving," stopped=",stopped," sidewalk=",people," local fleet/walkers=",local,"/",local_walkers," assigned avenue=",assigned," debug=",details)
		var now:=Vector3(moving,stopped,people)
		totals+=now
		visible_max=visible_max.max(now)
		samples+=1
	var unsafe_walks:=0
	var routes_checked:=0
	for ped in visual._pedestrians:
		if int(ped.site)<0:continue
		routes_checked+=1
		if not profile.safe_walk(t.graph,ped.a,ped.b):unsafe_walks+=1
	print("Active sidewalk routes checked=",routes_checked," unsafe=",unsafe_walks)
	var mean:=totals/maxi(1,samples)
	print("AVENUE mean moving/stopped/walkers=",mean," peak=",visible_max," overlap frames=",overlaps," fleet pool=",t.vehicles.size()," walker pool=",visual._pedestrians.size()," stops=",t.graph.stops.size())
	var ok:bool=overlaps==0 and unsafe_walks==0 and routes_checked>=12 and t.vehicles.size()<=32 and visual._pedestrians.size()<=40 and t.graph.stops.size()==60 and mean.x>=2.0 and mean.z>=8.0
	print("AVENUE RUNTIME ","PASS" if ok else "FAIL")
	quit(0 if ok else 1)
