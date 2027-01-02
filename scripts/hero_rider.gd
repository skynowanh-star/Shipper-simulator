extends Node3D
## Same V2 main avatar as walking mode. Fit the supplied seated animation to
## actual corrected motorcycle grips with two-bone arm IK, retaining proportions.
var actor:Node3D
var skeleton:Skeleton3D
var left:Node3D
var right:Node3D
var original:Dictionary={}
var grip_error:=INF
var _materials:Array[Dictionary]=[]

func configure(bike:Node3D,grip_left:Node3D,grip_right:Node3D)->bool:
	left=grip_left
	right=grip_right
	var seat:=bike.find_child("seat_anchor",true,false) as Node3D
	if seat==null or left==null or right==null:return false
	actor=load("res://assets/visual_antigravity/characters/char_shipper_main.glb").instantiate() as Node3D
	add_child(actor)
	var animator:=actor.find_children("*","AnimationPlayer",true,false)[0] as AnimationPlayer
	skeleton=actor.find_children("*","Skeleton3D",true,false)[0] as Skeleton3D
	if not animator.has_animation("sit_drive_bike"):return false
	animator.play("sit_drive_bike")
	animator.advance(0.0)
	animator.pause()
	animator.active=false
	skeleton.force_update_all_bone_transforms()
	var hips:=skeleton.find_bone("Hips")
	if hips<0:return false
	var inv:=global_transform.affine_inverse()
	var h:Vector3=skeleton.global_transform*skeleton.get_bone_global_pose(hips).origin
	actor.position+=inv*seat.global_position-inv*h
	skeleton.force_update_all_bone_transforms()
	var l:=skeleton.find_bone("Hand_L");var r:=skeleton.find_bone("Hand_R")
	if l<0 or r<0:return false
	var a:Vector3=skeleton.global_transform*skeleton.get_bone_global_pose(l).origin
	var b:Vector3=skeleton.global_transform*skeleton.get_bone_global_pose(r).origin
	actor.position+=inv*((left.global_position+right.global_position)*.5)-inv*((a+b)*.5)
	# The seat spans ~0.95 m. Lean slightly forward for full handlebar turns,
	# leaving hips over the actual seat and eliminating stretched forearms.
	actor.position.z-=.085
	skeleton.force_update_all_bone_transforms()
	for side in ["L","R"]:
		for name in ["UpperArm_","LowerArm_","Hand_"]:
			var id:=skeleton.find_bone(name+side)
			if id<0:return false
			original[id]=skeleton.get_bone_global_pose(id)
	for n in actor.find_children("*","MeshInstance3D",true,false):
		var mesh:=n as MeshInstance3D
		for i in mesh.mesh.get_surface_count():
			var mat=mesh.get_active_material(i)
			if mat is StandardMaterial3D and mat.resource_name.begins_with("fabric:#2b3038"):
				var copy:=mat.duplicate() as StandardMaterial3D
				mesh.set_surface_override_material(i,copy)
				_materials.append({"material":copy})
	apply_grips()
	return grip_error<.04

func color_outfit(value:Color)->void:
	for entry in _materials:entry.material.albedo_color=value

func apply_grips()->void:
	if skeleton==null:return
	grip_error=0.0
	for side in ["L","R"]:
		var upper:=skeleton.find_bone("UpperArm_"+side)
		var lower:=skeleton.find_bone("LowerArm_"+side)
		var hand:=skeleton.find_bone("Hand_"+side)
		var up:Transform3D=original[upper];var lo:Transform3D=original[lower];var ha:Transform3D=original[hand]
		var s:=up.origin;var e:=lo.origin;var h:=ha.origin
		var target:Vector3=left.global_position if side=="L" else right.global_position
		var desired:=skeleton.global_transform.affine_inverse()*target
		var direction:Vector3=(desired-s).normalized()
		var len1:=s.distance_to(e);var len2:=e.distance_to(h)
		var dist:=clampf(desired.distance_to(s),absf(len1-len2)+.001,len1+len2-.001)
		var along:float=(len1*len1+dist*dist-len2*len2)/(2*dist)
		var perpendicular:Vector3=(e-s).slide(direction).normalized()
		var elbow:=s+direction*along+perpendicular*sqrt(maxf(0,len1*len1-along*along))
		var goal:=s+direction*dist
		up.basis=Basis(Quaternion((e-s).normalized(),(elbow-s).normalized()))*up.basis
		lo.basis=Basis(Quaternion((h-e).normalized(),(goal-elbow).normalized()))*lo.basis
		lo.origin=elbow
		ha.origin=goal
		skeleton.set_bone_global_pose_override(upper,up,1.0,true)
		skeleton.set_bone_global_pose_override(lower,lo,1.0,true)
		skeleton.set_bone_global_pose_override(hand,ha,1.0,true)
		skeleton.force_update_all_bone_transforms()
		grip_error=maxf(grip_error,(skeleton.global_transform*skeleton.get_bone_global_pose(hand).origin).distance_to(target))
