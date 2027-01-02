extends Node3D
## Visual-only prototype furniture/people. Baked footprints leave road, access
## corridors and existing geometry untouched; no additional physics blockers.
const CHAR := "res://assets/visual_antigravity/characters/"
const VEH := "res://assets/visual_antigravity/vehicles/"
const PROP := "res://assets/antigravity_v1/lod/"
const DATA := "res://data/qa160_street_life.json"
var _data:Dictionary={}
var _models:Dictionary={}
var _stone:StandardMaterial3D
var counts:Dictionary={}
var seats:Array[Dictionary]=[]
var vendors:Array[Dictionary]=[]
var graph:RefCounted
var observer:Node3D
var conversations:Array[Dictionary]=[]
var _speech_clock:=0.0
var _speech_cooldown:=8.0
var _speech_cursor:=0

func _mat(c:Color,rough:float=.86)->StandardMaterial3D:
	var m:=StandardMaterial3D.new()
	m.albedo_color=c
	m.roughness=rough
	return m

func _count(key:String)->void:
	counts[key]=int(counts.get(key,0))+1

func _range(g:GeometryInstance3D,dist:float=65.0)->void:
	g.visibility_range_end=dist
	g.visibility_range_end_margin=10.0
	g.visibility_range_fade_mode=GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED

func _box(parent:Node3D,p:Vector3,size:Vector3,m:Material,dist:float=65.0)->MeshInstance3D:
	var mesh:=BoxMesh.new()
	mesh.size=size
	var node:=MeshInstance3D.new()
	node.mesh=mesh
	node.material_override=m
	parent.add_child(node)
	node.position=p
	_range(node,dist)
	return node

func _text(parent:Node3D,p:Vector3,s:String,size:int,pixel:float,c:Color)->Label3D:
	var node:=Label3D.new()
	node.text=s
	node.font_size=size
	node.pixel_size=pixel
	node.modulate=c
	node.outline_size=0
	node.double_sided=false
	node.no_depth_test=false
	parent.add_child(node)
	node.position=p
	node.rotation.y=PI
	_range(node,58.0)
	return node

func _anchor(p:Vector3,yaw:float)->Node3D:
	var n:=Node3D.new()
	add_child(n)
	n.position=p
	n.rotation.y=yaw
	return n

func _scene(path:String,parent:Node3D)->Node3D:
	if not _models.has(path):
		if not ResourceLoader.exists(path):return null
		_models[path]=load(path)
	var ps:PackedScene=_models[path]
	if ps==null:return null
	var body:=ps.instantiate() as Node3D
	if body==null:return null
	parent.add_child(body)
	for node in body.find_children("*","MeshInstance3D",true,false):
		_range(node as MeshInstance3D)
	return body

func _fit(body:Node3D,limit:Vector3)->void:
	var bounds:=AABB()
	var first:=true
	for node in body.find_children("*","MeshInstance3D",true,false):
		var mi:=node as MeshInstance3D
		if mi.mesh==null:continue
		var b:AABB=(body.global_transform.affine_inverse()*mi.global_transform)*mi.mesh.get_aabb()
		bounds=b if first else bounds.merge(b)
		first=false
	if first:return
	var factor:=minf(limit.x/maxf(.01,bounds.size.x),minf(limit.y/maxf(.01,bounds.size.y),limit.z/maxf(.01,bounds.size.z)))
	body.scale=Vector3.ONE*factor
	var c:=bounds.position+bounds.size*.5
	body.position=-Vector3(c.x,bounds.position.y,c.z)*factor

func build(data:RefCounted,_cooperative:bool=false)->void:
	graph=data
	var parsed:Variant=JSON.parse_string(FileAccess.get_file_as_string(DATA))
	if not parsed is Dictionary:return
	_data=parsed
	_stone=_mat(Color("#b4b4a8"))
	_stone.albedo_texture=load("res://assets/vendor/polyhaven/concrete_wall_008/albedo.jpg")
	_stone.normal_texture=load("res://assets/vendor/polyhaven/concrete_wall_008/normal.png")
	_stone.normal_enabled=true
	_stone.normal_scale=.34
	_stone.uv1_triplanar=true
	_stone.uv1_scale=Vector3.ONE*.75
	_stone.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	for row in _data.get("signs",[]):_sign(row)
	for row in _data.get("props",[]):
		var parent:=_anchor(Vector3(float(row[1]),.015,float(row[2])),float(row[3]))
		match str(row[0]):
			"bench":_bench(parent)
			"bike":
				var names:=["moto_classic_cub","moto_scooter_sh","moto_wave_underbone"]
				var body:=_scene(VEH+names[int(counts.get("bike",0))%3]+".glb",parent)
				if body!=null:
					_fit(body,Vector3(.82,1.25,2.12))
					_count("bike")
			"planter":
				var plant:=_scene(PROP+"vegetation/veg_sidewalk_planter_shrub_06_lod1.glb",parent)
				if plant!=null:
					_fit(plant,Vector3(.68,.84,.68))
					_count("planter")
			"chair":
				var chair:=_scene(PROP+"props_street/prop_plastic_chair_back_06_lod1.glb",parent)
				if chair!=null:
					_fit(chair,Vector3(.55,.88,.55))
					_count("chair")

func _sign(row:Array)->void:
	var parent:=_anchor(Vector3(float(row[1]),float(row[5]),float(row[2])),float(row[3]))
	var style:=int(row[6])
	var colors:=[Color("#26473b"),Color("#9f3227"),Color("#234c68"),Color("#f4e6c2"),Color("#783f29"),Color("#2c555f")]
	var ink:=Color("#eee4c9") if style%6!=3 else Color("#753b22")
	var bg:=_mat(colors[style%6])
	var w:=float(row[4])
	_box(parent,Vector3(0,0,-.61),Vector3(w,.61,.07),bg)
	_box(parent,Vector3(0,.263,-.653),Vector3(w*.95,.018,.013),_mat(ink))
	_box(parent,Vector3(0,-.263,-.653),Vector3(w*.95,.018,.013),_mat(ink))
	var lines:Array=_data.names[style]
	var px:=minf(.006,w/maxf(1.0,float(str(lines[0]).length())*21.0))
	_text(parent,Vector3(0,.103,-.656),str(lines[0]),42,px,ink)
	_text(parent,Vector3(0,-.145,-.656),str(lines[1]),26,minf(.0045,w/maxf(1.0,float(str(lines[1]).length())*15.0)),ink)
	_count("sign")

func _bench(parent:Node3D)->void:
	# Concrete seat/back has modest bevel-like rounded corners via capsule-less
	# thick slabs plus recessed inset seat support, shadowing from real lights.
	_box(parent,Vector3(0,.43,0),Vector3(1.66,.115,.47),_stone)
	_box(parent,Vector3(0,.745,.196),Vector3(1.62,.37,.09),_stone)
	for x in [-.60,.60]:
		_box(parent,Vector3(x,.19,0),Vector3(.20,.38,.43),_stone)
		_box(parent,Vector3(x,.53,.19),Vector3(.13,.39,.11),_stone)
	_count("bench")
	var idx:=int(counts.bench)-1
	var names:=["npc_elder_nonla","npc_customer_m","npc_customer_f","npc_vendor_m","npc_customer_m"]
	var group:=idx==0 or idx==3
	var a:=_seat_person(parent,names[idx%names.size()],-.36 if group else -.22)
	if group:
		var b:=_seat_person(parent,"npc_customer_f" if idx==0 else "npc_elder_nonla",.36)
		if a!=null and b!=null:
			var bubble:=Label3D.new()
			bubble.font_size=25
			bubble.pixel_size=.0045
			bubble.modulate=Color("#fff6de")
			bubble.outline_modulate=Color("#29362d")
			bubble.outline_size=5
			bubble.billboard=BaseMaterial3D.BILLBOARD_ENABLED
			bubble.no_depth_test=false
			parent.add_child(bubble)
			bubble.position=Vector3(0,1.62,-.15)
			bubble.hide()
			_range(bubble,11.0)
			var lines:=["Sáng nay đường đông ghê.", "Ừ, nhớ đi chậm nghen."] if idx==0 else ["Mới nghỉ trưa hả chị?", "Ừ, ngồi hóng mát chút."]
			conversations.append({"parent":parent,"people":[a,b],"label":bubble,"lines":lines,"next":0,"show":0.0})

func _seat_person(parent:Node3D,model:String,x:float)->Node3D:
	var actor:=_scene(CHAR+model+".glb",parent)
	if actor==null:return null
	actor.rotation.y=0
	var rigs:=actor.find_children("*","Skeleton3D",true,false)
	var players:=actor.find_children("*","AnimationPlayer",true,false)
	if rigs.is_empty() or players.is_empty():return null
	var skeleton:Skeleton3D=rigs[0]
	var animation:AnimationPlayer=players[0]
	if not animation.has_animation("sit_drive_car"):return null
	animation.play("sit_drive_car")
	animation.advance(0.0)
	animation.pause()
	skeleton.force_update_all_bone_transforms()
	var hip_id:=skeleton.find_bone("Hips")
	if hip_id<0:return null
	var hip:=skeleton.to_global(skeleton.get_bone_global_pose(hip_id).origin)
	var target:=parent.to_global(Vector3(x,.52,.04))
	actor.global_position+=target-hip
	skeleton.force_update_all_bone_transforms()
	seats.append({"actor":actor,"rig":skeleton,"parent":parent,"hip":hip_id})
	_count("seated")
	return actor

func _process(delta:float)->void:
	if not is_visible_in_tree() or conversations.is_empty():return
	_speech_clock+=delta
	if _speech_clock<.25:return
	var elapsed:=_speech_clock
	_speech_clock=0.0
	_speech_cooldown=maxf(0.0,_speech_cooldown-elapsed)
	var camera:=get_viewport().get_camera_3d()
	var p:=observer.global_position if is_instance_valid(observer) else (camera.global_position if camera!=null else Vector3.INF)
	for group in conversations:
		var parent:Node3D=group.parent
		var bubble:Label3D=group.label
		if float(group.show)>0.0:
			group.show=maxf(0.0,float(group.show)-elapsed)
			if parent.global_position.distance_to(p)>8.0 or group.show<=0.0:bubble.hide()
		if _speech_cooldown<=0.0 and parent.global_position.distance_to(p)<7.0:
			var next:=int(group.next)
			bubble.text=group.lines[next]
			bubble.show()
			group.show=2.6
			group.next=(next+1)%group.lines.size()
			# At most one utterance in the whole scene every 15 seconds.
			_speech_cooldown=15.0

func add_signal_vendors(traffic:Node)->void:
	if traffic==null or _data.is_empty():return
	var visited:Dictionary={}
	for plan in traffic.approaches:
		if vendors.size()>=3:return
		var id:=int(plan.node)
		if visited.has(id):continue
		for row in _data.get("vendor_candidates",[]):
			if int(row[0])!=id:continue
			var p:=Vector3(float(row[1]),.015,float(row[2]))
			if not traffic._safe_shoulder(p,.42):continue
			var clear:=true
			for officer in traffic.officers:
				if p.distance_to(officer.pos)<3.1:clear=false;break
			for other in traffic.approaches:
				if p.distance_to(other.line+other.right*(float(other.half)+.25))<2.3:clear=false;break
			if not clear:continue
			var n:=_anchor(p,float(row[3]))
			var npc:=_scene(CHAR+"npc_vendor_m.glb",n)
			if npc==null:continue
			var players:=npc.find_children("*","AnimationPlayer",true,false)
			var rigs:=npc.find_children("*","Skeleton3D",true,false)
			if players.is_empty() or rigs.is_empty():n.queue_free();continue
			var anim:AnimationPlayer=players[0]
			var skeleton:Skeleton3D=rigs[0]
			if anim.has_animation("give_parcel"):
				anim.play("give_parcel")
				anim.advance(.4)
				anim.pause()
			skeleton.force_update_all_bone_transforms()
			var h:=skeleton.find_bone("Hand_R")
			if h<0:n.queue_free();continue
			var attach:=BoneAttachment3D.new()
			attach.bone_name="Hand_R"
			skeleton.add_child(attach)
			var paper:=_mat(Color("#f5e3b9"))
			var border:=_mat(Color("#b95047"))
			for i in 3:
				var ticket:=_box(attach,Vector3(.02+i*.012,-.015,-.035),Vector3(.066,.003,.12),paper,36.0)
				ticket.rotation.y=-.3+float(i)*.3
				_box(ticket,Vector3(0,.002,-.036),Vector3(.056,.001,.016),border,36.0)
				_box(ticket,Vector3(0,.002,.018),Vector3(.044,.001,.004),border,36.0)
			vendors.append({"actor":npc,"pos":p,"node":id,"hand":attach})
			_count("vendor")
			visited[id]=true
			break
