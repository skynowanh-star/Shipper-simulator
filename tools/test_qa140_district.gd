extends SceneTree
## Exercise actual expanded scene, district mesh collision, both player bodies
## and every legal delivery bay (not just a geometry count).
var total:=0
var failed:=0
func check(ok:bool, label:String)->void:
	total+=1
	print("PASS " if ok else "FAIL ",label)
	if not ok:failed+=1

func _initialize()->void:run.call_deferred()

func run()->void:
	var config=root.get_node("Config")
	var state=root.get_node("GameState")
	state.set_process(false)
	var world=load("res://scenes/main.tscn").instantiate()
	root.add_child(world)
	await process_frame
	check(world.load_zone("osm_city"),"real expanded zone load")
	if world.city.zone_id!="osm_city":quit(1);return
	world.set_process(false)
	var bike:CharacterBody3D=world.player
	bike.set_physics_process(false)
	if is_instance_valid(world.graph_traffic):
		world.remove_child(world.graph_traffic)
		world.graph_traffic.queue_free()
		world.graph_traffic=null
	var foot:CharacterBody3D=load("res://scripts/on_foot.gd").new()
	world.add_child(foot)
	foot.set_enabled(true)
	foot.set_physics_process(false)
	foot.position=Vector3(0,100.,0)
	await physics_frame
	await physics_frame
	var g=config.active_road_graph
	var res=load("res://assets/zones/osm_city_v2/district_expansion.tres")
	var d:Dictionary=JSON.parse_string(str(res.get("json_data")))
	check(g.bounds.size.x>1410. and g.bounds.size.y>1410. and g.bounds.get_area()>1990000. and g.bounds.get_area()<2010000. and world.city.get_extent()>704.,"2.00 km² real-scale graph and physical limits")
	check(float(g.district_coverage.buildable_coverage_percent)>=70. and float(g.district_coverage.whole_map_coverage_percent)>40.,"checked geometric 70% buildable / separately measured whole-map density")
	check(g.stops.size()==60 and config.delivery_stop_ids("pickup").size()==24 and config.delivery_stop_ids("dropoff").size()==32,"60 stable/expanded real door sites")
	var district=world.city.get_node("DistrictScenery")
	check(district.mesh_count>0 and district.wall_count>0 and district.fence_count>0 and district.wall_count<=200 and district.fence_count<=400,"tiled structural physics bodies: %d building + %d fence meshes, no per-house/per-fence nodes"%[district.wall_count,district.fence_count])
	var space:PhysicsDirectSpaceState3D=world.get_world_3d().direct_space_state
	var misses:=0
	var fence_count:=0
	var hedge_count:=0
	var construction_count:=0
	var ex:Array[RID]=[bike.get_rid(),foot.get_rid()]
	for v in d.fences:
		var pos:=Vector3(float(v[0]),.65,float(v[1]))
		var normal:=Basis(Vector3.UP,float(v[2])).z
		var ray:=PhysicsRayQueryParameters3D.create(pos+normal*.26,pos-normal*.26)
		ray.exclude=ex
		var hit:=space.intersect_ray(ray)
		if hit.is_empty() or not str(hit.collider.name).begins_with("DistrictFenceCollision"):
			# A nearby solid house may occlude the outer ray. Reverse from
			# the opposite side of the actual 20cm panel, not from the house.
			var back:=PhysicsRayQueryParameters3D.create(pos-normal*.16,pos+normal*.16)
			back.exclude=ex
			hit=space.intersect_ray(back)
			if hit.is_empty() or not str(hit.collider.name).begins_with("DistrictFenceCollision"):
				misses+=1
				print("Fence ray miss ",fence_count," data=",v," hit=",hit.get("collider",null))
		fence_count+=1
		if int(v[5])==2:hedge_count+=1
		if int(v[5])==1:construction_count+=1
	check(misses==0 and fence_count==int(d.meta.fence_count) and hedge_count>1000 and construction_count>0,"all %d/%d visible walls, hedges and construction panels collide"%[fence_count-misses,fence_count])
	var house_count:=0
	var house_miss:=0
	var poses:Array[Dictionary]=[]
	# sample one exterior wall per building, including irregular silhouettes;
	# test against physical mesh, not metadata or invisible barriers.
	for v in d.lots:
		var center:=Vector3(float(v[0]),0,float(v[1]))
		var normal:=Basis(Vector3.UP,float(v[2])).x
		var p:=center+normal*float(v[3])*.5
		var ray:=PhysicsRayQueryParameters3D.create(p+Vector3.UP*.7+normal*.24,p+Vector3.UP*.7-normal*.24)
		ray.exclude=ex
		var hit:=space.intersect_ray(ray)
		if hit.is_empty() or not str(hit.collider.name).begins_with("DistrictBuildingCollision"):house_miss+=1
		house_count+=1
		if house_count%12==0:poses.append({"p":p,"n":normal})
	for row in d.polygons:
		var ring:Array=row[0]
		var a:=Vector3.ZERO
		var b:=Vector3.ZERO
		for i in ring.size():
			var v:=Vector3(float(ring[i][0]),0,float(ring[i][1]))
			var w:=Vector3(float(ring[(i+1)%ring.size()][0]),0,float(ring[(i+1)%ring.size()][1]))
			if v.distance_to(w)>a.distance_to(b):a=v;b=w
		var p:=a.lerp(b,.5)
		var normal:Vector3=Vector3.UP.cross((b-a).normalized())
		var ray:=PhysicsRayQueryParameters3D.create(p+Vector3.UP*.7+normal*.23,p+Vector3.UP*.7-normal*.23)
		ray.exclude=ex
		var hit:=space.intersect_ray(ray)
		if hit.is_empty() or not str(hit.collider.name).begins_with("DistrictBuildingCollision"):house_miss+=1
		house_count+=1
		if house_count%31==0:poses.append({"p":p,"n":normal})
	check(house_miss==0 and house_count==int(d.meta.lot_count),"all %d/%d new actual building walls solid"%[house_count-house_miss,house_count])
	# Representative open-approach body motions into house walls and fences.
	# Each start is physically clear; sweeping a real bike / on-foot movement
	# cannot pass through visible geometry.
	var bike_box:=BoxShape3D.new()
	bike_box.size=Vector3(1.05,1.20,2.15)
	var foot_cap:=CapsuleShape3D.new()
	foot_cap.radius=.28;foot_cap.height=1.75
	var q:=PhysicsShapeQueryParameters3D.new()
	q.exclude=ex
	var bike_house:=0
	var foot_house:=0
	var sample_house:=0
	for e in poses:
		if sample_house>=70:break
		var p:Vector3=e.p;var n:Vector3=e.n
		var start:=p+n*2.2+Vector3.UP*.04
		var basis:=Basis(Vector3.UP,atan2(n.x,n.z))
		q.shape=bike_box;q.transform=Transform3D(basis,start+Vector3.UP*.65)
		if not space.intersect_shape(q,4).is_empty() or g.district_blocked(start,.5):continue
		bike_house+=int(bike.test_move(Transform3D(basis,start),-n*3.0))
		foot_house+=int(foot.test_move(Transform3D(basis,start),-n*3.0))
		sample_house+=1
	check(sample_house>=30 and bike_house==sample_house and foot_house==sample_house,"real bike+foot blocked by %d accessible house-wall samples"%sample_house)
	var sample_fence:=0
	var bike_fence:=0
	var foot_fence:=0
	var fence_types:Dictionary={}
	for i in range(0,d.fences.size(),13):
		if sample_fence>=100:break
		var v:Array=d.fences[i]
		var p:=Vector3(float(v[0]),0,float(v[1]))
		var normal:=Basis(Vector3.UP,float(v[2])).z
		for sign_value in [-1.,1.]:
			var n:=normal*float(sign_value)
			var start:=p+n*2.2+Vector3.UP*.04
			var basis:=Basis(Vector3.UP,atan2(n.x,n.z))
			q.shape=bike_box;q.transform=Transform3D(basis,start+Vector3.UP*.65)
			if not space.intersect_shape(q,4).is_empty() or g.district_blocked(start,.5):continue
			bike_fence+=int(bike.test_move(Transform3D(basis,start),-n*3.0))
			foot_fence+=int(foot.test_move(Transform3D(basis,start),-n*3.0))
			sample_fence+=1
			fence_types[int(v[5])]=true
			break
	check(sample_fence>=50 and bike_fence==sample_fence and foot_fence==sample_fence and fence_types.size()==3,"real bike+foot blocked by %d open-approach panels covering all 3 fence types"%sample_fence)
	var clear:=0
	q.shape=bike_box
	for s in g.stops:
		var p:Vector3=g.point_xz(s.position_xz)
		var dir:Vector3=g.point_xz(s.approach_xz)
		q.transform=Transform3D(Basis(Vector3.UP,atan2(-dir.x,-dir.z)),p+Vector3.UP*.65)
		if space.intersect_shape(q,8).is_empty() and not g.district_blocked(p,.6):clear+=1
	check(clear==60,"all 60 service/door parking spaces remain physically clear")
	var boundaries:=0
	var extent:float=world.city.get_extent()
	for dir in [Vector3.LEFT,Vector3.RIGHT,Vector3.FORWARD,Vector3.BACK]:
		var ray:=PhysicsRayQueryParameters3D.create((dir as Vector3)*(extent-2.)+Vector3.UP*.7,(dir as Vector3)*(extent+2.)+Vector3.UP*.7)
		ray.exclude=ex
		if not space.intersect_ray(ray).is_empty():boundaries+=1
	check(boundaries==4,"all four expanded outer boundaries have visible physical barriers")
	var wr:=load("res://assets/zones/osm_city_v2/district_water.tres") as Resource
	var wd:Dictionary=JSON.parse_string(str(wr.get("json_data")))
	var bank_hits:=0
	for v in wd.rails:
		var p:=Vector3(float(v[0]),.65,float(v[1]))
		var n:=Basis(Vector3.UP,float(v[2])).z
		var ray:=PhysicsRayQueryParameters3D.create(p+n*.16,p-n*.16)
		ray.exclude=ex
		var hit:=space.intersect_ray(ray)
		if hit.is_empty() or not str(hit.collider.name).begins_with("DistrictFenceCollision"):
			ray=PhysicsRayQueryParameters3D.create(p-n*.16,p+n*.16)
			ray.exclude=ex
			hit=space.intersect_ray(ray)
		if not hit.is_empty() and str(hit.collider.name).begins_with("DistrictFenceCollision"):bank_hits+=1
	check(bank_hits==int(wd.meta.bank_panels) and bank_hits>200 and float(g.district_coverage.water_area_m2)>50000.,"all %d/%d real canal bank screens collide; mapped water visible"%[bank_hits,wd.meta.bank_panels])
	var water_safe:=0
	for tri in wd.triangles:
		var center:=Vector3((float(tri[0][0])+float(tri[1][0])+float(tri[2][0]))/3.,0.,(float(tri[0][1])+float(tri[1][1])+float(tri[2][1]))/3.)
		if g.district_blocked(center):water_safe+=1
	check(water_safe==wd.triangles.size(),"old saved positions inside canal are correctly rejected")
	var walks:Array=world.city.get_node("VisualCityV2")._walking_sites
	var walk_clear:=0
	for w in walks:
		var a:=Vector3(float(w[0]),0,float(w[1]));var b:=Vector3(float(w[2]),0,float(w[3]))
		if not g.district_blocked(a,.28) and not g.district_blocked(a.lerp(b,.5),.28) and not g.district_blocked(b,.28):walk_clear+=1
	check(walk_clear==walks.size() and walks.size()>3040,"all %d existing/outer sidewalk walks clear of new structures"%walks.size())
	print("QA140 DISTRICT ",total-failed,"/",total," failures=",failed)
	quit(1 if failed else 0)
