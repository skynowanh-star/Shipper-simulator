extends CharacterBody3D
## Actual controllable main avatar when away from the motorbike.
var actor:Node3D
var animator:AnimationPlayer
var touch_controls:Node
var speed:=0.0
var enabled:=false
var first_person:=false
var _clip:=""
var _collider:CollisionShape3D

func _ready()->void:
	actor=load("res://assets/visual_antigravity/characters/char_shipper_main.glb").instantiate() as Node3D
	add_child(actor)
	var outfit:=Color(Config.SHIRT_COLORS.get(str(GameState.profile.get("shirt","Xanh ngọc")),"#169b89"))
	for part in actor.find_children("*","MeshInstance3D",true,false):
		var mesh:=part as MeshInstance3D
		for i in mesh.mesh.get_surface_count():
			var mat=mesh.get_active_material(i)
			if mat is StandardMaterial3D and mat.resource_name.begins_with("fabric:#2b3038"):
				var colored:=mat.duplicate() as StandardMaterial3D
				colored.albedo_color=outfit
				mesh.set_surface_override_material(i,colored)
	animator=actor.find_children("*","AnimationPlayer",true,false)[0] as AnimationPlayer
	for clip in ["idle","walk"]:
		if animator.has_animation(clip):animator.get_animation(clip).loop_mode=Animation.LOOP_LINEAR
	_collider=CollisionShape3D.new()
	var cap:=CapsuleShape3D.new()
	cap.radius=.28
	cap.height=1.75
	_collider.shape=cap
	_collider.position=Vector3.UP*.875
	add_child(_collider)
	floor_snap_length=.25
	set_enabled(false)

func set_enabled(value:bool)->void:
	enabled=value
	visible=value
	collision_layer=1 if value else 0
	collision_mask=1 if value else 0
	_collider.disabled=not value
	set_physics_process(value)
	velocity=Vector3.ZERO
	speed=0.0
	animator.active=value
	_show_actor()

func set_first_person(value:bool)->void:
	first_person=value
	_show_actor()

func _show_actor()->void:
	if actor!=null:actor.visible=enabled and not first_person

func _strength(action:StringName)->float:
	return maxf(Input.get_action_strength(action),float(touch_controls.action_strength(action)) if is_instance_valid(touch_controls) else 0.0)

func _physics_process(delta:float)->void:
	if not enabled:return
	var steer:=_strength("steer_right")-_strength("steer_left")
	rotation.y-=steer*2.4*delta
	var input:=_strength("gas")-_strength("reverse")
	if _strength("brake")>0:input=0
	speed=move_toward(speed,2.4*input,9.0*delta)
	var heading:Vector3=-transform.basis.z
	velocity.x=heading.x*speed
	velocity.z=heading.z*speed
	velocity.y=0.0 if is_on_floor() else velocity.y-18.0*delta
	move_and_slide()
	var clip:="walk" if Vector2(velocity.x,velocity.z).length()>.2 else "idle"
	if clip!=_clip:
		animator.play(clip,.12)
		_clip=clip
