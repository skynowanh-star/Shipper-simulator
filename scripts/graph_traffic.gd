extends Node3D
## OSM pilot traffic. Graph-directed paths, no legacy grid crossing or decorative pool.
## Signals here are gameplay simulations at explicitly selected graph junctions.
const LegacyTraffic := preload("res://scripts/traffic.gd")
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
	var keys := incoming.keys()
	keys.sort()
	var accepted: Array[int] = []
	for key in keys:
		var node := int(key)
		var branches: Array = incoming[key]
		if branches.size() < 3: continue
		var center: Vector3 = graph.positions[node]
		if accepted.any(func(id): return (graph.positions[int(id)] as Vector3).distance_to(center)<65.0):
			continue
		var primary : Vector3 = (graph.positions[int(branches[0].from)] as Vector3 - center).normalized()
		var plans: Array[Dictionary] = []
		var axes: Dictionary={}
		for branch in branches:
			var source: Vector3 = graph.positions[int(branch.from)]
			var delta := center-source
			if delta.length()<13.0: continue
			var forward := delta.normalized()
			var axis := 0 if absf(forward.dot(primary))>=0.70 else 1
			axes[axis]=true
			var stop_line := center-forward*5.5
			var right := Vector3(-forward.z,0,forward.x)
			plans.append({"node":node,"axis":axis,"center":center,"direction":forward,"line":stop_line,"half":float(branch.width)*0.48,"right":right})
		if plans.size()<3 or axes.size()<2: continue
		accepted.append(node)
		for plan in plans:
			_make_signal(plan)
		if accepted.size()>=3: break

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
	var pole:=Node3D.new()
	pole.position=line+right*(float(plan.half)+.25)
	pole.rotation.y=atan2(-dir.x,-dir.z)
	add_child(pole)
	if _pole_mesh != null:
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
		var bulb:=MeshInstance3D.new()
		bulb.mesh=bulb_mesh
		bulb.position=Vector3(0,3.85-float(k)*.3,.23)
		pole.add_child(bulb)
		bulbs.append(bulb)
	plan["bulbs"]=bulbs
	var label:=Label3D.new()
	label.name="GraphSignal_%d_%d" %[int(plan.node),approaches.size()]
	label.position=line+right*(float(plan.half)+0.25)+Vector3.UP*4.28
	label.font_size=26
	label.pixel_size=0.007
	label.billboard=BaseMaterial3D.BILLBOARD_ENABLED
	label.outline_size=10
	label.text="●"
	add_child(label)
	plan["label"]=label
	approaches.append(plan)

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
		# Pilot has no invisible police witness. Existing warning logic still applies.
		GameState.traffic_violation(false)

func _walk_cycle(a:int,b:int)->PackedInt32Array:
	var first:PackedInt32Array=graph.shortest(a,b)
	var second:PackedInt32Array=graph.shortest(b,a)
	if first.size()<3 or second.size()<3: return PackedInt32Array()
	var ids:=first.duplicate()
	for i in range(1,second.size()-1):
		ids.append(second[i])
	return ids

func _lane_path(ids:PackedInt32Array)->PackedVector3Array:
	var pts:=PackedVector3Array()
	for i in ids.size():
		var p:Vector3=graph.positions[ids[i]]
		var prev:Vector3=graph.positions[ids[(i+ids.size()-1)%ids.size()]]
		var nxt:Vector3=graph.positions[ids[(i+1)%ids.size()]]
		var d1:Vector3=(p-prev).normalized()
		var d2:Vector3=(nxt-p).normalized()
		var right:Vector3=(Vector3(-d1.z,0,d1.x)+Vector3(-d2.z,0,d2.x))*0.45
		pts.append(p+right)
	return pts

func _build_vehicles()->void:
	var meshes:=PropAssets.load_meshes("res://assets/props/traffic_vehicles.glb")
	var mesh:=meshes.get("AiBike") as Mesh
	if mesh==null:return
	# Disjoint/different long graph loops, deterministic and low load.
	for i in 6:
		var a:=int(graph.stops[i].exit_node)
		var b:=int(graph.stops[(i+5)%8].entry_node)
		var ids:=_walk_cycle(a,b)
		if ids.size()<5:continue
		var path:=_lane_path(ids)
		if path.size()<5:continue
		var body:=AnimatableBody3D.new()
		body.sync_to_physics=false
		body.name="bike_GraphAI_%d"%i
		var shape:=BoxShape3D.new()
		shape.size=Vector3(0.8,1.55,1.9)
		var collider:=CollisionShape3D.new()
		collider.shape=shape
		collider.position=Vector3.UP*0.8
		body.add_child(collider)
		var visual:=MeshInstance3D.new()
		visual.mesh=mesh
		visual.material_override=_mat
		body.add_child(visual)
		var start_idx:=i%path.size()
		body.position=path[start_idx]
		var dir:Vector3=(path[(start_idx+1)%path.size()]-body.position).normalized()
		body.rotation.y=atan2(-dir.x,-dir.z)
		add_child(body)
		vehicles.append({"body":body,"shape":shape,"collider":collider,"path":path,"target":(start_idx+1)%path.size(),"speed":0.0,"started":false,"ordinal":i})

func _clear(veh:Dictionary,p:Vector3,yaw:float)->bool:
	var body:Node3D=veh.body
	for other in vehicles:
		if other==veh or not bool(other.started):continue
		var o:Node3D=other.body
		if LegacyTraffic.footprints_overlap(p,yaw,Vector2(.48,1.04),o.position,o.rotation.y,Vector2(.48,1.04)):return false
	if is_instance_valid(player) and LegacyTraffic.footprints_overlap(p,yaw,Vector2(.48,1.04),player.position,player.rotation.y,Vector2(.62,1.17)):return false
	var q:=PhysicsShapeQueryParameters3D.new()
	q.shape=veh.shape
	q.transform=Transform3D(Basis(Vector3.UP,yaw),p+Vector3.UP*.82)
	q.exclude=[body.get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(q,4).is_empty()

func _legal_speed(p:Vector3,direction:Vector3)->float:
	for a in approaches:
		var forward:Vector3=a.direction
		var line:Vector3=a.line
		var right:Vector3=a.right
		var along:float=(line-p).dot(forward)
		if direction.dot(forward)>.74 and along>=0 and along<7 and absf((line-p).dot(right))<float(a.half) and signal_state_for(a).color!="green":
			return minf(4.8,maxf(0.,(along-1.05)*1.2))
	return 4.8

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
	_refresh_signals()
	for veh in vehicles:
		var body:Node3D=veh.body
		var path:PackedVector3Array=veh.path
		if not bool(veh.started):
			body.visible=false
			for attempt in path.size():
				var idx: int=(int(veh.ordinal)+attempt)%path.size()
				var p:Vector3=path[idx]
				var direction:Vector3=(path[(idx+1)%path.size()]-p).normalized()
				var yaw:=atan2(-direction.x,-direction.z)
				if not _clear(veh,p,yaw):continue
				body.position=p
				body.rotation.y=yaw
				body.visible=true
				veh.started=true
				veh.target=(idx+1)%path.size()
				break
			continue
		var target:Vector3=path[int(veh.target)]
		var diff:=target-body.position
		if diff.length()<.45:
			veh.target=(int(veh.target)+1)%path.size()
			target=path[int(veh.target)]
			diff=target-body.position
		var direction:=diff.normalized()
		if direction.length_squared()<.01:continue
		var want:=_legal_speed(body.position,direction)
		veh.speed=move_toward(float(veh.speed),want,dt*(6.0 if want<float(veh.speed) else 2.5))
		var yaw:=lerp_angle(body.rotation.y,atan2(-direction.x,-direction.z),minf(dt*8.0,1.0))
		var next:=body.position+direction*minf(float(veh.speed)*dt,diff.length())
		# Enforce the same visual signal and physical footprints on AI.
		var crossing:=signal_crossing(body.position,next)
		if (not crossing.is_empty() and crossing.color!="green") or not _clear(veh,next,yaw):
			veh.speed=0.0
		else:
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
