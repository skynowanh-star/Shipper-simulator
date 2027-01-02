extends Node3D
## A physical shopkeeper/recipient at the actual delivery door, not a random pedestrian.
var person:Node3D
var hand:Node3D
var tag:Label3D
var parcel:MeshInstance3D
var greeting:=0.0
var active:=false
var handover:=0.0
var facing:=0.0
var place_name:=""
var customer_name:=""
var pickup:=false
var animator:AnimationPlayer
var _playing:=""
var _v2:=false
static var _clip_cache:AnimationLibrary

func setup(stop:Dictionary, local_position:Vector3)->void:
	pickup=str(stop.kind)=="pickup"
	place_name=str(stop.name)
	position=local_position
	# Art is provisional; the model can be swapped for a reviewed rigged asset.
	var id:=int(stop.id)
	var models:=["npc_customer_office_male_05","npc_customer_office_female_06","npc_student_male_07","npc_student_female_08","npc_elder_male_09","npc_elder_female_10"]
	var model:String=("npc_shop_owner_male_03" if id%2==0 else "npc_shop_owner_female_04") if pickup else models[id%models.size()]
	_v2=pickup or id%2==0
	if _v2:
		var v2_model:String="npc_shopkeeper_f" if pickup else ["npc_customer_m","npc_customer_f","npc_vendor_m","npc_elder_nonla"][id%4]
		person=load("res://assets/visual_antigravity/characters/"+v2_model+".glb").instantiate() as Node3D
		add_child(person)
		animator=person.find_children("*","AnimationPlayer",true,false)[0] as AnimationPlayer
		animator.play("idle")
		_playing="idle"
	else:
		person=load("res://assets/antigravity_v1/models/characters_npc/"+model+".glb").instantiate() as Node3D
		add_child(person)
		# Shared rig uses identical bone orientation but varying dimensions; copy
		# only rotation tracks so each character retains its own bind pose/lengths.
		if _clip_cache==null:
			_clip_cache=AnimationLibrary.new()
			var source:=load("res://assets/antigravity_v1/animations/shared_humanoid_rig.glb").instantiate() as Node3D
			var ap:=source.find_children("*","AnimationPlayer",true,false)[0] as AnimationPlayer
			for clip in ["anim_idle","anim_talk","anim_deliver_package"]:
				var animation:=ap.get_animation(clip).duplicate() as Animation
				for ti in range(animation.get_track_count()-1,-1,-1):
					if animation.track_get_type(ti)!=Animation.TYPE_ROTATION_3D:animation.remove_track(ti)
				animation.loop_mode=Animation.LOOP_LINEAR if clip!="anim_deliver_package" else Animation.LOOP_NONE
				_clip_cache.add_animation(clip,animation)
			source.free()
		animator=AnimationPlayer.new()
		animator.root_node=NodePath("..")
		person.add_child(animator)
		animator.add_animation_library("",_clip_cache)
		animator.play("anim_idle")
		_playing="anim_idle"
	# Do not animate distant hidden characters.
	animator.active=false
	var body:=StaticBody3D.new()
	body.name="DeliveryPersonCollision"
	var shape:=CapsuleShape3D.new()
	shape.radius=.20
	shape.height=1.65
	var collider:=CollisionShape3D.new()
	collider.shape=shape
	collider.position=Vector3.UP*.83
	body.add_child(collider)
	add_child(body)
	tag=Label3D.new()
	tag.name="PersonName"
	tag.text="Nhân viên" if pickup else "Khách nhận"
	tag.font_size=30
	tag.pixel_size=.005
	tag.outline_size=5
	tag.position=Vector3.UP*2.1
	tag.billboard=BaseMaterial3D.BILLBOARD_ENABLED
	add_child(tag)
	parcel=MeshInstance3D.new()
	var box:=BoxMesh.new()
	box.size=Vector3(.29,.21,.23)
	var mat:=StandardMaterial3D.new()
	mat.albedo_color=Color("#b99464")
	box.material=mat
	parcel.mesh=box
	parcel.position=Vector3(.19,.93,-.30)
	person.add_child(parcel)
	parcel.visible=pickup
	visible=false

func update_person(p:Vector3,is_active:bool,name_text:String,delta:float)->void:
	var dist:=global_position.distance_to(p)
	active=is_active
	visible=dist<45.0
	if is_instance_valid(animator):animator.active=visible
	tag.visible=visible and dist<14 and is_active
	if pickup:tag.text="Nhân viên • "+place_name
	else:tag.text=name_text if not name_text.is_empty() else "Khách nhận"
	if not visible:return
	var dir:=p-global_position
	dir.y=0
	var parent_yaw:float=(get_parent() as Node3D).global_rotation.y
	var desired:=atan2(-dir.x,-dir.z)-parent_yaw if dist<8 and dir.length()>.3 else 0.0
	person.rotation.y=lerp_angle(person.rotation.y,desired,minf(1.0,delta*8.0))
	greeting=maxf(0.0,greeting-delta)
	handover=maxf(0.0,handover-delta)
	if animator!=null:
		var clip:="anim_talk" if greeting>0 else ("anim_deliver_package" if handover>0 else "anim_idle")
		if _v2:clip=("give_parcel" if pickup else "receive_parcel") if greeting>0 or handover>0 else "idle"
		if clip!=_playing:
			animator.play(clip,.15)
			_playing=clip
	parcel.visible=(pickup and handover<=0 and is_active) or (not pickup and handover>0)

func say_hello()->void:
	greeting=1.6

func exchange_parcel()->void:
	handover=2.5
	greeting=0.0
