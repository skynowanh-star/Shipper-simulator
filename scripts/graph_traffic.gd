extends Node3D
## OSM pilot traffic. Graph-directed paths, no legacy grid crossing or decorative pool.
## Signals here are gameplay simulations at explicitly selected graph junctions.
const LegacyTraffic := preload("res://scripts/traffic.gd")
const PopulationProfile := preload("res://scripts/population_profile.gd")
const PropAssets := preload("res://scripts/prop_assets.gd")
var graph: RefCounted
var player: CharacterBody3D
var vehicles: Array[Dictionary] = []
var approaches: Array[Dictionary] = []
var time := 0.0
var _last_pos := Vector3.ZERO
var _has_last := false
var _last_day := -1
var _last_violation := -INF
var _latched_node := -1
var violations := 0
var _mat: StandardMaterial3D
var _pole_mesh: Mesh
var _signal_mats: Dictionary = {}
const FLEET := {"ai_sedan_vietnam":"sedan","ai_hatchback_kaykit_cc0":"hatch",
	"ai_delivery_truck_small":"truck","ai_motorbike_commuter":"commuter"}
var _wide_adj: Dictionary = {}
const ROAD_ROOT := "res://assets/runtime_visuals/road_details/"
var officers: Array[Dictionary] = []
var _officer_nodes: Dictionary = {}
var _visual_scenes: Dictionary = {}
var _population_timer := .5
var _edge_widths:Dictionary={}
var population_goal:=0
var population_car_goal:=0
var population_district:="alley"
var _junctions:Dictionary={}
var _junction_cells:Dictionary={}
var _junction_owner:Dictionary={}
var _junction_timer:=0.0
const JUNCTION_CELL:=24.0
var _avenue_paths:Dictionary={}

func _visual_model(name: String) -> Node3D:
	var path := ROAD_ROOT+name+".glb"
	if not _visual_scenes.has(path):
		if not ResourceLoader.exists(path):return null
		_visual_scenes[path]=load(path)
	var scene:PackedScene=_visual_scenes[path]
	return scene.instantiate() as Node3D if scene!=null else null

func _outside_footprint(p:Vector3)->bool:
	if graph.district_blocked(p,.45):return false
	# Only officer shoulders are checked; road graph coordinates stay unchanged.
	for entry in graph.real_infill_rects+graph.context_infill_rects:
		var offset:Vector3=p-entry.pos
		if offset.length_squared()>100.0:continue
		var local:Vector3=entry.basis.inverse()*offset
		if absf(local.x)<float(entry.width)*.5+.45 and absf(local.z)<float(entry.depth)*.5+.45:return false
	for center in graph.fictional_lot_centers:
		if p.distance_squared_to(center)<4.65*4.65:return false
	for polygon in graph.footprints_near(p,1.0):
		var poly:=PackedVector2Array()
		for v in polygon:poly.append(Vector2(float(v[0]),float(v[1])))
		if Geometry2D.is_point_in_polygon(Vector2(p.x,p.z),poly):return false
	return true

func _safe_shoulder(p:Vector3,half:float)->bool:
	for off in [Vector3.ZERO,Vector3(half,0,half),Vector3(-half,0,half),Vector3(half,0,-half),Vector3(-half,0,-half)]:
		var q:Vector3=p+off
		var road:Dictionary=graph.nearest_edge(q)
		if road.is_empty() or float(road.distance)<float(road.edge.width_m)*.5+.16 or not _outside_footprint(q):return false
	for stop in graph.stops:
		if p.distance_to(graph.point_xz(stop.position_xz))<5.0 or p.distance_to(graph.point_xz(stop.anchor_xz))<5.0:return false
	return true

func _place_officer(plan:Dictionary)->void:
	var id:int=int(plan.node)
	if _officer_nodes.has(id):return
	var line:Vector3=plan.line
	var dir:Vector3=plan.direction
	var right:Vector3=plan.right
	for back in [4.0,6.0,8.0]:
		for side in [1.0,-1.0]:
			for margin in [1.25,2.25,3.25]:
				var pos:Vector3=line-dir*float(back)+right*float(side)*(float(plan.half)+float(margin))
				if not _safe_shoulder(pos,.45):continue
				var variants:=["csgt_officer_male_directing","csgt_officer_female_directing","csgt_officer_male_clipboard","csgt_officer_female_standing"]
				var npc:=_visual_model("csgt/"+variants[officers.size()%variants.size()])
				if npc==null:return
				add_child(npc)
				npc.position=pos+Vector3.UP*.04
				npc.rotation.y=atan2(right.x*float(side),right.z*float(side))
				for mi in npc.find_children("*","MeshInstance3D",true,false):mi.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				officers.append({"node":npc,"junction":id,"pos":pos})
				_officer_nodes[id]=true
				return

func police_witness_at(pos:Vector3)->bool:
	if not is_visible_in_tree():return false
	for o in officers:
		var npc:Node3D=o.node
		var p:Vector3=o.pos
		if not is_instance_valid(npc) or not npc.is_visible_in_tree() or p.distance_to(pos)>22.0:continue
		var clear:=true
		for i in range(1,ceili(p.distance_to(pos)*2.0)):
			if not _outside_footprint(p.lerp(pos,float(i)/maxf(1.0,ceilf(p.distance_to(pos)*2.0)))):
				clear=false
				break
		if clear:return true
	return false

func configure(data: RefCounted, rider: CharacterBody3D) -> void:
	graph=data
	player=rider
	_mat=PropAssets.vertex_color_material(0.72,0.05)
	var street_meshes:=PropAssets.load_meshes("res://assets/props/street_props.glb")
	_pole_mesh=street_meshes.get("TrafficSignalPole") as Mesh
	for key in ["red","yellow","green","off"]:
		var signal_mat:=StandardMaterial3D.new()
		signal_mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
		signal_mat.albedo_color=Color({"red":"#ef4444","yellow":"#f59e0b","green":"#22c55e","off":"#26323b"}[key])
		_signal_mats[key]=signal_mat
	_build_signals()
	_build_junctions()
	_build_vehicles()

func _incoming_edges() -> Dictionary:
	var result: Dictionary = {}
	for r in graph.edges:
		var a := int(r.a)
		var b := int(r.b)
		if bool(r.allow_ab):
			if not result.has(b): result[b]=[]
			result[b].append({"node":b,"from":a,"width":float(r.width_m)})
		if bool(r.allow_ba):
			if not result.has(a): result[a]=[]
			result[a].append({"node":a,"from":b,"width":float(r.width_m)})
	return result

func _build_signals() -> void:
	var incoming := _incoming_edges()
	var candidates:Array[Dictionary]=[]
	for key in incoming:
		var node:=int(key)
		var branches:Array=incoming[key]
		if branches.size()<3:continue
		var center:Vector3=graph.positions[node]
		var primary:Vector3=(graph.positions[int(branches[0].from)] as Vector3-center).normalized()
		var plans:Array[Dictionary]=[]
		var axes:Dictionary={}
		for branch in branches:
			if float(branch.width)<4.0:continue
			var source:Vector3=graph.positions[int(branch.from)]
			var delta:=center-source
			if delta.length()<13.0:continue
			var forward:=delta.normalized()
			var axis:=0 if absf(forward.dot(primary))>=.70 else 1
			var line:=center-forward*5.5
			var clear:=true
			for stop in graph.stops:
				var bay:Vector3=graph.point_xz(stop.position_xz)
				var anchor:Vector3=graph.point_xz(stop.anchor_xz)
				if minf(line.distance_to(bay),line.distance_to(anchor))<7.0:
					clear=false
					break
			if not clear:continue
			axes[axis]=true
			plans.append({"node":node,"axis":axis,"center":center,"direction":forward,"line":line,"half":float(branch.width)*.48,"right":Vector3(-forward.z,0,forward.x)})
		if plans.size()>=3 and axes.size()>=2:
			candidates.append({"center":center,"plans":plans})
	var desired:=8 if graph.bounds.size.x>500.0 else 3
	var accepted:Array[Vector3]=[]
	# Farthest-point sampling distributes signals across the actual city instead of clustering first sorted nodes.
	for k in desired:
		var best_idx:=-1
		var best_score:=-INF
		for i in candidates.size():
			var center:Vector3=candidates[i].center
			var nearest:=INF
			for p in accepted:nearest=minf(nearest,center.distance_to(p))
			if not accepted.is_empty() and nearest<(95.0 if desired>3 else 65.0):continue
			var score:float=nearest if not accepted.is_empty() else -center.length()
			if score>best_score:best_score=score;best_idx=i
		if best_idx<0:break
		var chosen:Dictionary=candidates.pop_at(best_idx)
		accepted.append(chosen.center)
		for plan in chosen.plans:_make_signal(plan)

func _make_signal(plan: Dictionary) -> void:
	var line: Vector3=plan.line
	var dir: Vector3=plan.direction
	var right: Vector3=plan.right
	var marker:=MeshInstance3D.new()
	var mesh:=BoxMesh.new()
	mesh.size=Vector3(float(plan.half)*2.0,0.025,0.20)
	var mat:=StandardMaterial3D.new()
	mat.albedo_color=Color("#f6efdc")
	mesh.material=mat
	marker.mesh=mesh
	marker.position=line+Vector3.UP*0.08
	marker.rotation.y=atan2(-dir.x,-dir.z)
	add_child(marker)
	var stop_model:=_visual_model("traffic/road_marking_stop_line")
	if stop_model!=null:
		marker.hide()
		add_child(stop_model)
		stop_model.position=marker.position
		stop_model.rotation=marker.rotation
		stop_model.scale=Vector3(float(plan.half)*2.0/3.6,1,.48)
	if float(plan.half)>=2.7:
		var crossing:=_visual_model("traffic/road_marking_crosswalk")
		if crossing!=null:
			add_child(crossing)
			crossing.position=line+dir*1.9+Vector3.UP*.085
			crossing.rotation=marker.rotation
			crossing.scale=Vector3(float(plan.half)*1.85/4.42,1,.7)
	var pole:=Node3D.new()
	pole.position=line+right*(float(plan.half)+.25)
	pole.rotation.y=atan2(-dir.x,-dir.z)
	add_child(pole)
	var modern:=_visual_model("traffic/traffic_light_pole_vertical")
	if modern!=null:
		pole.add_child(modern)
		modern.rotation.y=PI # exported face -Z, must face oncoming rider
	if modern==null and _pole_mesh != null:
		var post:=MeshInstance3D.new()
		post.mesh=_pole_mesh
		post.material_override=_mat
		pole.add_child(post)
	var bulb_mesh:=SphereMesh.new()
	bulb_mesh.radius=.1
	bulb_mesh.height=.2
	bulb_mesh.radial_segments=8
	bulb_mesh.rings=4
	var bulbs:Array[MeshInstance3D]=[]
	for k in 3:
		var bulb:MeshInstance3D=null
		if modern!=null:bulb=modern.find_child(["LampRed","LampYellow","LampGreen"][k],true,false) as MeshInstance3D
		if bulb==null:
			bulb=MeshInstance3D.new()
			bulb.mesh=bulb_mesh
			bulb.position=Vector3(0,3.85-float(k)*.3,.23)
			pole.add_child(bulb)
		bulbs.append(bulb)
	plan["bulbs"]=bulbs
	var label:=Label3D.new()
	label.name="GraphSignal_%d_%d" %[int(plan.node),approaches.size()]
	label.position=line+right*(float(plan.half)+0.25)+Vector3.UP*4.28
	if modern!=null:
		var countdown:=modern.find_child("Countdown",true,false) as MeshInstance3D
		if countdown!=null:
			# Replace the preview's baked static digits with the simulated timer.
			label.position=to_local(countdown.global_position)+(-dir)*.025
			countdown.hide()
	label.font_size=26
	label.pixel_size=0.007
	label.billboard=BaseMaterial3D.BILLBOARD_ENABLED
	label.outline_size=10
	label.text="●"
	add_child(label)
	plan["label"]=label
	approaches.append(plan)
	_place_officer(plan)

func signal_state_for(a: Dictionary) -> Dictionary:
	return LegacyTraffic.signal_state(int(a.axis),time+float(posmod(int(a.node),7))*2.3)

func _refresh_signals() -> void:
	for a in approaches:
		var st:=signal_state_for(a)
		var label:Label3D=a.label
		label.modulate=Color("#22c55e") if st.color=="green" else Color("#f59e0b") if st.color=="yellow" else Color("#ef4444")
		label.text="%d" % ceili(float(st.remaining))
		var colors:=["red","yellow","green"]
		for k in 3:
			var bulb:MeshInstance3D=a.bulbs[k]
			bulb.material_override=_signal_mats[colors[k] if st.color==colors[k] else "off"]
		label.visible=player == null or player.position.distance_to(label.position)<55.0

## Only a marked approach with a forward plane crossing can generate a violation.
func signal_crossing(prev: Vector3,cur: Vector3) -> Dictionary:
	var motion:=cur-prev
	for a in approaches:
		var forward: Vector3=a.direction
		var right: Vector3=a.right
		var line: Vector3=a.line
		if motion.dot(forward)<=0.01: continue
		var before:float=(prev-line).dot(forward)
		var after:float=(cur-line).dot(forward)
		if before>=0 or after<0:continue
		var hit:=prev.lerp(cur,-before/maxf(0.001,after-before))
		if absf((hit-line).dot(right))>float(a.half):continue
		var result:Dictionary=a.duplicate()
		result["color"]=signal_state_for(a).color
		return result
	return {}

func _check_player(prev:Vector3,cur:Vector3,speed:float)->void:
	if _latched_node>=0 and (graph.positions[_latched_node] as Vector3).distance_to(cur)>float(Config.TRAFFIC.violation_release_radius):
		_latched_node=-1
	if speed<float(Config.TRAFFIC.violation_min_speed) or time-_last_violation<float(Config.TRAFFIC.violation_cooldown): return
	var hit:=signal_crossing(prev,cur)
	if not hit.is_empty() and str(hit.color)=="red" and _latched_node!=int(hit.node):
		_latched_node=int(hit.node)
		_last_violation=time
		violations+=1
		GameState.traffic_violation(police_witness_at(cur))

func _walk_cycle(a:int,b:int)->PackedInt32Array:
	var first:PackedInt32Array=graph.shortest(a,b)
	var second:PackedInt32Array=graph.shortest(b,a)
	if first.size()<3 or second.size()<3: return PackedInt32Array()
	var ids:=first.duplicate()
	for i in range(1,second.size()-1):
		ids.append(second[i])
	return ids

func _lane_path(ids:PackedInt32Array,wide:bool=false)->PackedVector3Array:
	var pts:=PackedVector3Array()
	for i in ids.size():
		var a:int=ids[i]
		var b:int=ids[(i+1)%ids.size()]
		var p:Vector3=graph.positions[a]
		var next:Vector3=graph.positions[b]
		var direction:Vector3=(next-p).normalized()
		var width:float=_edge_widths.get(Vector2i(a,b),3.0)
		var offset:=clampf(width*.25,.52,1.6 if wide else 1.25)
		var right:=Vector3(-direction.z,0,direction.x)*offset
		var margin:=minf(p.distance_to(next)*.22,1.3 if wide else .8)
		for q in [p+direction*margin+right,next-direction*margin+right]:
			if pts.is_empty() or (q as Vector3).distance_to(pts[-1])>.12:pts.append(q)
	return pts

## Direction-preserving wide-road routes for cars and trucks. Narrow alleys
## remain motorbike-only; no vehicle is teleported along a decorative shortcut.
func _wide_route(a:int,b:int)->PackedInt32Array:
	var queue:Array[int]=[a]
	var parents:Dictionary={a:-1}
	var qidx:=0
	while qidx<queue.size():
		var current:int=queue[qidx]
		qidx+=1
		if current==b:
			var result:=PackedInt32Array([b])
			while int(parents[current])>=0:
				current=int(parents[current])
				result.insert(0,current)
			return result
		for n in _wide_adj.get(current,[]):
			if not parents.has(n):
				parents[n]=current
				queue.append(n)
	return PackedInt32Array()

func _wide_cycles()->Array[PackedInt32Array]:
	var result:Array[PackedInt32Array]=[]
	for r in graph.edges:
		if float(r.width_m)<6.8:continue
		var a:=int(r.a);var b:=int(r.b)
		if bool(r.allow_ab):
			if not _wide_adj.has(a):_wide_adj[a]=[]
			_wide_adj[a].append(b)
		if bool(r.allow_ba):
			if not _wide_adj.has(b):_wide_adj[b]=[]
			_wide_adj[b].append(a)
	var keys:=_wide_adj.keys()
	if keys.size()<7:return result
	# Spread endpoint pairs across the network, use actual paths both ways.
	for i in mini(keys.size(),60):
		if result.size()>=4:break
		var a:=int(keys[posmod(i*37,keys.size())])
		var b:=int(keys[posmod(i*61+floori(float(keys.size())/3.0),keys.size())])
		var forward:=_wide_route(a,b)
		var back:=_wide_route(b,a)
		if forward.size()<4 or back.size()<4:continue
		var ids:=forward.duplicate()
		for j in range(1,back.size()-1):ids.append(back[j])
		if ids.size()>=8:result.append(ids)
	return result

func _build_vehicles()->void:
	var meshes:=PropAssets.load_meshes("res://assets/props/traffic_vehicles.glb")
	var fallback:=meshes.get("AiBike") as Mesh
	if fallback==null:return
	# A wider city gets a modest moving population, not an unlimited spawn pool.
	for e in graph.edges:
		_edge_widths[Vector2i(int(e.a),int(e.b))]=float(e.width_m)
		_edge_widths[Vector2i(int(e.b),int(e.a))]=float(e.width_m)
	var bike_count:=24 if graph.bounds.size.x>500.0 else 6
	for i in bike_count:
		var stops: int = graph.stops.size()
		var a:=int(graph.stops[posmod(i*7,stops)].exit_node)
		var b:=int(graph.stops[posmod(i*7+5,stops)].entry_node)
		var ids:=_walk_cycle(a,b)
		if ids.size()<5:continue
		_add_graph_vehicle(ids,"ai_motorbike_commuter",Vector3(.8,1.55,1.9),i,fallback)
	var cars:=_wide_cycles()
	var roles:=["ai_sedan_vietnam","ai_hatchback_kaykit_cc0","ai_delivery_truck_small","ai_sedan_vietnam"]
	var dims:=[Vector3(1.96,1.42,4.39),Vector3(2.03,1.79,3.92),Vector3(2.1,2.35,4.83),Vector3(1.96,1.42,4.39)]
	if not cars.is_empty():
		for i in (8 if graph.bounds.size.x>500.0 else cars.size()):
			_add_graph_vehicle(cars[i%cars.size()],roles[i%roles.size()],dims[i%dims.size()],bike_count+i,null)

func _add_graph_vehicle(ids:PackedInt32Array,kind:String,dims:Vector3,i:int,fallback:Mesh)->void:
	var path:=_lane_path(ids,dims.x>=1.)
	if path.size()<5:return
	var body:=AnimatableBody3D.new()
	body.sync_to_physics=false
	body.name=("bike_" if dims.x<1 else "car_")+"AI_Graph_%d"%i
	var shape:=BoxShape3D.new()
	shape.size=dims
	var collider:=CollisionShape3D.new()
	collider.shape=shape
	collider.disabled=true
	collider.position=Vector3.UP*(dims.y*.5+.025)
	body.add_child(collider)
	var anti2:={"ai_sedan_vietnam":"car_sedan_vios","ai_hatchback_kaykit_cc0":"car_hatch_i10","ai_delivery_truck_small":"truck_delivery_vn"}
	var path_visual:="res://assets/pho/%s.glb"%FLEET[kind]
	if anti2.has(kind):
		var selected:String=str(anti2[kind])
		if kind=="ai_sedan_vietnam" and i%2==0:selected="car_taxi_saigon"
		path_visual="res://assets/visual_antigravity/lod/vehicles/"+selected+"_lod1.glb"
	var packed:=load(path_visual) as PackedScene
	if packed!=null:
		var visual:=packed.instantiate() as Node3D
		body.add_child(visual)
		if anti2.has(kind):
			var bounds:=AABB()
			var first:=true
			for part in visual.find_children("*","MeshInstance3D",true,false):
				var mi:=part as MeshInstance3D
				var xform:Transform3D=visual.transform.affine_inverse()*mi.transform
				# Descendant transform chain, no global transform until parent enters tree.
				xform=mi.transform
				var ancestor:=mi.get_parent()
				while ancestor is Node3D and ancestor!=visual:
					xform=ancestor.transform*xform
					ancestor=ancestor.get_parent()
				var box:=xform*mi.mesh.get_aabb()
				bounds=box if first else bounds.merge(box)
				first=false
			if not first:
				visual.scale=Vector3(dims.x/bounds.size.x,dims.y/bounds.size.y,dims.z/bounds.size.z)
				visual.position=-Vector3(bounds.get_center().x,bounds.position.y,bounds.get_center().z)*visual.scale
		for node in visual.find_children("*","MeshInstance3D",true,false):
			node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.visibility_range_end=106.0
	elif fallback!=null:
		var visual:=MeshInstance3D.new()
		visual.mesh=fallback
		visual.material_override=_mat
		body.add_child(visual)
	else:
		body.free()
		return
	var start_idx:=i%path.size()
	body.position=path[start_idx]
	var dir:Vector3=(path[(start_idx+1)%path.size()]-body.position).normalized()
	body.rotation.y=atan2(-dir.x,-dir.z)
	body.visible=false
	add_child(body)
	var wheels:=body.find_children("Wheel*","Node3D",true,false)
	if anti2.has(kind):
		wheels=[]
		for name in ["wheel_fl","wheel_fr","wheel_rl","wheel_rr"]:
			var wheel:=body.find_child(name,true,false)
			if wheel!=null:wheels.append(wheel)
	vehicles.append({"wheels":wheels,"radius":.29 if dims.x<1 else .34,"body":body,"shape":shape,"collider":collider,"half":Vector2(dims.x*.5+.08,dims.z*.5+.09),"path":path,"target":(start_idx+1)%path.size(),"speed":0.0,"started":false,"ordinal":i,"shadow":false,"gate":-1,"wait_since":-1.0})

func _clear(veh:Dictionary,p:Vector3,yaw:float)->bool:
	var body:Node3D=veh.body
	for other in vehicles:
		if other==veh or not bool(other.started):continue
		var o:Node3D=other.body
		if p.distance_squared_to(o.position)>64.0:continue
		if LegacyTraffic.footprints_overlap(p,yaw,veh.half,o.position,o.rotation.y,other.half):return false
	if is_instance_valid(player) and LegacyTraffic.footprints_overlap(p,yaw,veh.half,player.position,player.rotation.y,Vector2(.62,1.17)):return false
	var q:=PhysicsShapeQueryParameters3D.new()
	q.shape=veh.shape
	q.transform=Transform3D(Basis(Vector3.UP,yaw),p+Vector3.UP*(veh.shape.size.y*.5+.025))
	q.exclude=[body.get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(q,4).is_empty()

# Intersection reservation is separate from the signal law. Do not enter
# the conflict area unless the exit has room for the entire vehicle.
func _build_junctions()->void:
	var neighbors:Dictionary={}
	var widths:Dictionary={}
	for e in graph.edges:
		var a:int=e.a
		var b:int=e.b
		for pair in [Vector2i(a,b),Vector2i(b,a)]:
			if not neighbors.has(pair.x):neighbors[pair.x]={}
			neighbors[pair.x][pair.y]=true
			widths[pair.x]=maxf(float(widths.get(pair.x,0.0)),float(e.width_m))
	for id in neighbors:
		if neighbors[id].size()<3:continue
		var center:Vector3=graph.positions[id]
		var radius:=clampf(float(widths[id])*.5+1.1,3.4,6.5)
		_junctions[id]={"center":center,"radius":radius}
		var cell:=Vector2i(floori(center.x/JUNCTION_CELL),floori(center.z/JUNCTION_CELL))
		if not _junction_cells.has(cell):_junction_cells[cell]=[]
		_junction_cells[cell].append(id)

func _junction_near(p:Vector3)->int:
	var cell:=Vector2i(floori(p.x/JUNCTION_CELL),floori(p.z/JUNCTION_CELL))
	var best:=-1
	var distance:=INF
	for x in range(-1,2):
		for z in range(-1,2):
			for id in _junction_cells.get(cell+Vector2i(x,z),[]):
				var j:Dictionary=_junctions[id]
				var d:float=p.distance_to(j.center)
				if d<float(j.radius) and d<distance:
					distance=d
					best=id
	return best

# Follow the actual assigned route. Looking ahead on the body's straight
# heading misses a blocked exit when a truck is about to turn.
func _route_samples(v:Dictionary,length:float=28.0)->Array[Vector3]:
	var out:Array[Vector3]=[]
	var path:PackedVector3Array=v.path
	var current:Vector3=v.body.position
	var idx:int=v.target
	var left:=length
	var step_count:=0
	while left>0.01 and step_count<80 and not path.is_empty():
		step_count+=1
		var target:Vector3=path[idx]
		var d:=current.distance_to(target)
		if d<.05:
			idx=(idx+1)%path.size()
			continue
		var amount:=minf(minf(1.25,d),left)
		current=current.move_toward(target,amount)
		out.append(current)
		left-=amount
	return out

func _entry_signal(v:Dictionary,id:int)->Dictionary:
	var p:Vector3=v.body.position
	var dir:Vector3=((v.path[int(v.target)] as Vector3)-p).normalized()
	for a in approaches:
		if int(a.node)!=id:continue
		var before:float=(a.line-p).dot(a.direction)
		if before>=-.12 and before<19.0 and dir.dot(a.direction)>.65 and absf((p-a.line).dot(a.right))<float(a.half)+.5:
			return signal_state_for(a)
	return {}

func _exit_available(v:Dictionary,id:int,samples:Array[Vector3])->bool:
	var j:Dictionary=_junctions[id]
	var center:Vector3=j.center
	var seen:=false
	var checks:=0
	for i in samples.size()-1:
		var p:=samples[i]
		var d:=p.distance_to(center)
		if d<float(j.radius):seen=true
		if not seen or d<float(j.radius)+float(v.half.y)+.5:continue
		var tangent:Vector3=samples[i+1]-p
		if tangent.length_squared()<.01:continue
		var yaw:=atan2(-tangent.x,-tangent.z)
		if not _clear(v,p,yaw):return false
		checks+=1
		if checks>=3:return true
	return false

# Only the head of a lane can claim a crossing. Equal arrival times from
# a following scooter must never reserve the junction against its truck.
func _head_of_lane(v:Dictionary)->bool:
	var p:Vector3=v.body.position
	var direction:Vector3=((v.path[int(v.target)] as Vector3)-p).normalized()
	var side:=Vector3(-direction.z,0,direction.x)
	for other in vehicles:
		if other==v or not other.started:continue
		var delta:Vector3=other.body.position-p
		var along:=delta.dot(direction)
		if along<=0.0 or along>12.0:continue
		if absf(delta.dot(side))<float(v.half.x)+float(other.half.x)+.35 and (-other.body.basis.z).dot(direction)>.65:return false
	return true

func _refresh_junctions()->void:
	var waiting:Dictionary={}
	var valid:Dictionary={}
	for v in vehicles:
		if not v.started:
			v.gate=-1
			v.wait_since=-1.0
			continue
		var p:Vector3=v.body.position
		var old:int=v.get("gate",-1)
		var samples:=_route_samples(v)
		var id:=-1
		if old>=0 and _junction_owner.get(old,-1)==int(v.ordinal) and p.distance_to(_junctions[old].center)<float(_junctions[old].radius)+float(v.half.y)+1.0:
			# Already committed; clear the crossing before releasing ownership.
			id=old
		else:
			for q in samples:
				id=_junction_near(q)
				if id>=0:break
		if id<0:
			v.gate=-1
			v.wait_since=-1.0
			continue
		if old!=id or float(v.get("wait_since",-1.0))<0.0:v.wait_since=time
		v.gate=id
		var j:Dictionary=_junctions[id]
		var dist:=p.distance_to(j.center)
		var state:=_entry_signal(v,id)
		var committed:bool=state.is_empty() and dist<float(j.radius)+float(v.half.y)+.15 and (old==id or dist<float(j.radius))
		if _junction_owner.get(id,-1)==int(v.ordinal):
			if committed or ((state.is_empty() or state.color=="green") and _head_of_lane(v) and _exit_available(v,id,samples)):
				valid[id]=int(v.ordinal)
				continue
		if dist>float(j.radius)+float(v.half.y)+7.0:continue
		if not state.is_empty() and (state.color!="green" or float(state.remaining)<2.5):continue
		if not committed and not _head_of_lane(v):continue
		if not waiting.has(id):waiting[id]=[]
		waiting[id].append({"v":v,"samples":samples,"inside":committed})
	_junction_owner=valid
	for id in waiting:
		if _junction_owner.has(id):continue
		var queue:Array=waiting[id]
		queue.sort_custom(func(a:Dictionary,b:Dictionary):
			if a.inside!=b.inside:return a.inside
			if absf(float(a.v.wait_since)-float(b.v.wait_since))>.001:return float(a.v.wait_since)<float(b.v.wait_since)
			return int(a.v.ordinal)<int(b.v.ordinal))
		for item in queue:
			if item.inside or _exit_available(item.v,id,item.samples):
				_junction_owner[id]=int(item.v.ordinal)
				break

func _junction_speed(v:Dictionary)->float:
	var id:int=v.get("gate",-1)
	if id<0 or not _junctions.has(id) or _junction_owner.get(id,-1)==int(v.ordinal):return 4.8
	var j:Dictionary=_junctions[id]
	var p:Vector3=v.body.position
	# Keep the front bumper outside the conflict zone; acceleration may
	# approach only the remaining distance and cannot overrun this gate.
	return clampf((p.distance_to(j.center)-float(j.radius)-float(v.half.y)-.35)*1.6,0.0,4.8)

func _yield_back(v:Dictionary,dt:float)->bool:
	var id:int=v.get("gate",-1)
	if id<0 or not _junctions.has(id) or _junction_owner.get(id,-1)==int(v.ordinal) or time-float(v.get("wait_since",time))<6.0:return false
	var body:Node3D=v.body
	var center:Vector3=_junctions[id].center
	var distance:=body.position.distance_to(center)
	if distance>float(_junctions[id].radius)+float(v.half.y)+.25:return false
	# Rare recovery for two already-committed vehicles. Only reverse if the
	# motion retreats from the conflict, the road is still clear and the
	# actual collision shape and signal law allow the small physical step.
	var next:=body.position+body.basis.z*minf(dt*.65,.08)
	if next.distance_to(center)<=distance:return false
	var road:Dictionary=graph.nearest_edge(next)
	if road.is_empty() or float(road.distance)>float(road.edge.width_m)*.5-.45:return false
	var crossing:=signal_crossing(body.position,next)
	if not crossing.is_empty() and crossing.color!="green":return false
	if not _clear(v,next,body.rotation.y):return false
	body.position=next
	v.speed=0.0
	return true

func _legal_speed(p:Vector3,direction:Vector3,half_length:float=1.04)->float:
	for a in approaches:
		var forward:Vector3=a.direction
		var line:Vector3=a.line
		var right:Vector3=a.right
		var along:float=(line-p).dot(forward)
		if direction.dot(forward)>.74 and along>=0 and along<7 and absf((line-p).dot(right))<float(a.half) and signal_state_for(a).color!="green":
			return minf(4.8,maxf(0.,(along-half_length-.12)*1.2))
	return 4.8

# When walking around town, local ambience follows the controllable avatar,
# while the parked bike remains a physical obstacle and the signal check
# still concerns scooter riding only.
func _active_actor()->CharacterBody3D:
	if not is_instance_valid(player):return null
	var world:=player.get_parent()
	if world!=null and world.has_method("active_actor"):
		var actor:CharacterBody3D=world.active_actor()
		if is_instance_valid(actor):return actor
	return player

## Spawn outside the rider's immediate approach and outside parking bays.
## Off-screen candidates are preferred; behind/side candidates can be recycled
## at closer range, never in the path of a moving rider.
func _spawn_safe(v:Dictionary,p:Vector3,yaw:float)->bool:
	var actor:=_active_actor()
	if actor==null:return true
	var delta:=p-actor.position
	var d:=delta.length()
	if d<52.0 or d>124.0:return false
	var forward:Vector3=-actor.basis.z
	if d<114.0 and forward.dot(delta.normalized())>.10:return false
	for s in graph.stops:
		if p.distance_to(graph.point_xz(s.position_xz))<4.0 or p.distance_to(graph.point_xz(s.anchor_xz))<4.0:return false
	return _clear(v,p,yaw)

func _spawn_on_path(v:Dictionary,path:PackedVector3Array)->bool:
	# Test the middle of each actual lane run, not the junction itself.
	for j in mini(path.size(),150):
		var i:int=posmod(j*13+int(v.ordinal)*7+floori(time),path.size())
		var n:int=(i+1)%path.size()
		var dir:Vector3=path[n]-path[i]
		if dir.length()<6.0:continue
		var p:=path[i].lerp(path[n],.5)
		var yaw:=atan2(-dir.x,-dir.z)
		if _junction_near(p)>=0 or not _spawn_safe(v,p,yaw):continue
		v.body.position=p
		v.body.rotation.y=yaw
		v.body.visible=true
		v.path=path
		v.target=n
		v.speed=0.0
		v.gate=-1
		v.wait_since=-1.0
		v.started=true
		v.avenue=false
		return true
	return false

# An authored route choice, not scripted moving scenery. Every node is
# an actual directed graph connection on the approved 7 m avenue or
# its legal continuation. The distant return route uses the wide graph.
func _avenue_cycle(wide:bool)->PackedVector3Array:
	if _avenue_paths.has(wide):return _avenue_paths[wide]
	var ids:=PackedInt32Array([827,874,882,924,967,1004,1007,1074,1091,1149])
	if graph.positions.size()<=1149:return PackedVector3Array()
	if (graph.positions[924] as Vector3).distance_to(Vector3(-228.24033,0,286.773922))>.2:return PackedVector3Array()
	for i in ids.size()-1:
		if not graph.adjacency.get(ids[i],[]).has(ids[i+1]) or float(_edge_widths.get(Vector2i(ids[i],ids[i+1]),0.))<6.8:return PackedVector3Array()
	var return_path:=_wide_route(ids[-1],ids[0])
	if return_path.size()<3:return PackedVector3Array()
	for i in range(1,return_path.size()-1):ids.append(return_path[i])
	var path:=_lane_path(ids,wide)
	_avenue_paths[wide]=path
	return path

func _spawn_avenue(v:Dictionary,actor:Node3D,want_front:bool)->bool:
	var wide:bool=float(v.half.x)>.7
	var path:=_avenue_cycle(wide)
	if path.size()<8:return false
	var p:Vector3=actor.position
	var options:Array[Dictionary]=[]
	for i in path.size():
		var n:=(i+1)%path.size()
		var segment:Vector3=path[n]-path[i]
		if segment.length()<9.0:continue
		var direction:=segment.normalized()
		# Spread vehicles over legal lane segments; never a junction spawn.
		for m in range(3,floori(segment.length())-2,4):
			var q:=path[i]+direction*float(m)
			var d:=q.distance_to(p)
			if d<52.0 or d>124.0:continue
			if direction.dot((p-q).normalized())<.45:continue
			var rel:=q-PopulationProfile.AVENUE_ORIGIN
			if absf(rel.dot(PopulationProfile.AVENUE_SIDE))>12.0:continue
			if _junction_near(q)>=0:continue
			var front:=((q-p).dot(PopulationProfile.AVENUE_FORWARD)>0.)
			if front!=want_front:continue
			var score:=d
			options.append({"pos":q,"yaw":atan2(-direction.x,-direction.z),"target":n,"score":score})
	options.sort_custom(func(a:Dictionary,b:Dictionary):return float(a.score)<float(b.score))
	for option in options:
		var q:Vector3=option.pos
		var separated:=true
		for other in vehicles:
			if other.started and other!=v and other.body.position.distance_to(q)<8.0:
				separated=false
				break
		if not separated or not _spawn_safe(v,q,float(option.yaw)):continue
		v.body.position=q
		v.body.rotation.y=float(option.yaw)
		v.body.visible=true
		v.path=path
		v.target=int(option.target)
		v.speed=0.0
		v.gate=-1
		v.wait_since=-1.0
		v.started=true
		v.avenue=true
		v.avenue_front=want_front
		return true
	return false

func _populate_near_player() -> void:
	var actor:=_active_actor()
	if actor==null:return
	var p:Vector3=actor.position
	var profile:=PopulationProfile.at(graph,p)
	population_goal=int(profile.vehicles)
	population_car_goal=int(profile.cars)
	population_district=profile.district
	var nearby:=0
	var nearby_cars:=0
	var nearby_avenue:=0
	var nearby_avenue_cars:=0
	var nearby_avenue_front:=0
	var avenue:=PopulationProfile.avenue_active(graph,p) and (p-PopulationProfile.AVENUE_ORIGIN).dot(PopulationProfile.AVENUE_FORWARD)<40.0
	var distant:Array[Dictionary]=[]
	for v in vehicles:
		var pos:Vector3=v.body.position
		var d:=pos.distance_to(p)
		var shadow:bool=v.started and d<36.0
		if shadow!=bool(v.shadow):
			v.shadow=shadow
			for mi in v.body.find_children("*","MeshInstance3D",true,false):
				mi.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if v.started and d<125.0:
			nearby+=1
			if float(v.half.x)>.7:nearby_cars+=1
			if bool(v.get("avenue",false)):
				nearby_avenue+=1
				if bool(v.get("avenue_front",false)):nearby_avenue_front+=1
				if float(v.half.x)>.7:nearby_avenue_cars+=1
		elif not v.started or d>160.0:
			v.started=false
			v.body.visible=false
			v.collider.set_deferred("disabled",true)
			distant.append(v)
	if nearby>=population_goal:return
	var local:Array=graph.edges_near(p,125.0)
	if local.is_empty():return
	var recycled:=0
	var route_budget:=20
	distant.sort_custom(func(a:Dictionary,b:Dictionary):return float(a.half.x)>float(b.half.x))
	for v in distant:
		if recycled>=5 or nearby>=population_goal:break
		var wide:bool=float(v.half.x)>.7
		if wide and nearby_cars>=population_car_goal:continue
		if avenue and nearby_avenue<9 and (not wide or nearby_avenue_cars<3):
			# Keep an oncoming stream instead of exhausting the pool with
			# followers queued behind a stopped rider. Spawn slots open
			# naturally as preceding road users move onward from the ring.
			var oncoming:=false
			var placed:=false
			if nearby_avenue_front<5:
				placed=_spawn_avenue(v,actor,true)
				oncoming=placed
			if not placed and nearby_avenue-nearby_avenue_front<4:
				placed=_spawn_avenue(v,actor,false)
			if placed:
				recycled+=1;nearby+=1;nearby_avenue+=1
				if oncoming:nearby_avenue_front+=1
				if wide:nearby_cars+=1;nearby_avenue_cars+=1
				continue
		# Preserve unused local slots for the next safe avenue spawn, rather
		# than filling all 16 on unrelated parallel roads immediately.
		if avenue and nearby-nearby_avenue>=population_goal-9 and nearby_avenue<9:continue
		# Existing legal cycle first, then bounded, freshly chosen local cycle.
		if _spawn_on_path(v,v.path):
			recycled+=1;nearby+=1
			if wide:nearby_cars+=1
			continue
		for k in mini(local.size(),36):
			if route_budget<=0:break
			var e:Dictionary=local[posmod(k*17+int(v.ordinal)*13+floori(time*2.0),local.size())]
			if wide and float(e.width_m)<6.8:continue
			var a:int=int(e.a)
			var anchor:Vector3=graph.positions[a]
			if anchor.distance_to(p)<40.0 or anchor.distance_to(p)>145.0:continue
			var ids:PackedInt32Array
			var other:Dictionary=local[posmod(k*23+int(v.ordinal)*5+9,local.size())]
			var b:=int(other.b)
			if anchor.distance_to(graph.positions[b])<30.0:continue
			if wide:
				if float(other.width_m)<6.8:continue
				route_budget-=1
				var forward:=_wide_route(a,b)
				var back:=_wide_route(b,a)
				if forward.size()<3 or back.size()<3:continue
				ids=forward.duplicate()
				for j in range(1,back.size()-1):ids.append(back[j])
			else:
				route_budget-=1
				ids=_walk_cycle(a,b)
			if ids.size()<5:continue
			if not _spawn_on_path(v,_lane_path(ids,wide)):continue
			recycled+=1;nearby+=1
			if wide:nearby_cars+=1
			break

func _physics_process(dt:float)->void:
	if graph==null:return
	var visible_now:=is_visible_in_tree()
	for veh in vehicles:
		var collider:CollisionShape3D=veh.collider
		collider.set_deferred("disabled",not visible_now or not bool(veh.started))
	if not visible_now:
		_has_last=false
		return
	time+=dt
	_population_timer+=dt
	if _population_timer>=.5:
		_population_timer=0.0
		_populate_near_player()
	_junction_timer+=dt
	if _junction_timer>=.20:
		_junction_timer=0.0
		_refresh_junctions()
	_refresh_signals()
	var actor:=_active_actor()
	for o in officers:
		var npc:Node3D=o.node
		npc.visible=actor==null or npc.position.distance_to(actor.position)<90.0
	for veh in vehicles:
		var body:Node3D=veh.body
		var path:PackedVector3Array=veh.path
		if not bool(veh.started):
			body.visible=false
			continue
		if actor!=null and body.position.distance_to(actor.position)>160.0:
			veh.started=false
			body.visible=false
			veh.collider.set_deferred("disabled",true)
			continue
		var target:Vector3=path[int(veh.target)]
		var diff:=target-body.position
		if diff.length()<.45:
			veh.target=(int(veh.target)+1)%path.size()
			target=path[int(veh.target)]
			diff=target-body.position
		var direction:=diff.normalized()
		if direction.length_squared()<.01:continue
		if _yield_back(veh,dt):continue
		var want:=minf(_legal_speed(body.position,direction,float(veh.half.y)),_junction_speed(veh))
		veh.speed=move_toward(float(veh.speed),want,dt*(6.0 if want<float(veh.speed) else 2.5))
		var yaw:=lerp_angle(body.rotation.y,atan2(-direction.x,-direction.z),minf(dt*8.0,1.0))
		var next:=body.position+direction*minf(minf(float(veh.speed),want)*dt,diff.length())
		# Enforce the same visual signal and physical footprints on AI.
		var crossing:=signal_crossing(body.position,next)
		if (not crossing.is_empty() and crossing.color!="green") or not _clear(veh,next,yaw):
			veh.speed=0.0
		else:
			var travel:=body.position.distance_to(next)
			if actor==null or body.position.distance_squared_to(actor.position)<65.0*65.0:
				for wheel in veh.wheels:
					wheel.rotate_x(-travel/float(veh.radius))
			body.position=next
			body.rotation.y=yaw
	if not GameState.running or GameState.phase!="work" or player==null:
		_has_last=false
		return
	if GameState.day!=_last_day:
		_last_day=GameState.day
		_has_last=false
		_last_violation=-INF
		_latched_node=-1
	var current:=player.position
	if _has_last and current.distance_to(_last_pos)<=maxf(3.0,float(Config.VEHICLE.max_speed)*dt+1.0):
		_check_player(_last_pos,current,absf(float(player.speed)))
	_last_pos=current
	_has_last=true
