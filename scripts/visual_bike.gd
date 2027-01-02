extends Node3D
## Visual adapter. Existing controller owns physics/lean, this adapter owns
## wheel and steer transforms. Do not play glTF clips against those transforms.
const UNDERBONE := "res://assets/pho/underbone.glb"
const OLD_UNDERBONE := "res://assets/runtime_visuals/vehicles/player/player_underbone_bike.glb"
const SCOOTER := "res://assets/pho/scooter.glb"
const OLD_SCOOTER := "res://assets/runtime_visuals/vehicles/player/player_delivery_scooter.glb"
var model: Node3D
var wheel_front: Node3D
var wheel_rear: Node3D
var steering: Node3D
var rider: Node3D
var cargo: Node3D
var _wheel_angle := .0
var _steer_yaw := .0
var _rider_height := .0
var _cargo_height := .0
var _selected := ""
var _time := .0
var _profile_color:=Color("#169b89")
var _profile_applied:=false
var _rider_base:StandardMaterial3D
var _new_asset:=false
var _anti2:=false
var _wheel_radius:=.29
var _grip_targets:Dictionary={}
var _rider_on_bike:=true
var _first_person:=false
const HeroRig:=preload("res://scripts/hero_rider.gd")
var _hero:Node3D
var _original_meshes: Array[MeshInstance3D] = []

func setup(visual: Node3D) -> void:
	for part in visual.find_children("*","MeshInstance3D",true,false):
		if part is MeshInstance3D and not str(part.name).begins_with("Headlight") and not str(part.name).begins_with("Puff"):
			_original_meshes.append(part)
	refresh()

func refresh() -> void:
	var choice := "starter"
	if "selected_vehicle" in GameState:choice=str(GameState.selected_vehicle)
	# All new-game vehicles use the upgraded rounded visual, even the starter.
	if choice==_selected:return
	_selected=choice
	if model!=null:
		remove_child(model)
		model.queue_free()
		model=null
	_hero=null
	for part in _original_meshes:part.visible=true
	var path:=SCOOTER if choice=="scooter" else UNDERBONE
	_new_asset=ResourceLoader.exists(path)
	if not _new_asset:path=OLD_SCOOTER if choice=="scooter" else OLD_UNDERBONE
	if not ResourceLoader.exists(path):return
	var scene:=load(path) as PackedScene
	if scene==null:return
	var next:=scene.instantiate() as Node3D
	_anti2=false
	_wheel_radius=.29
	_grip_targets.clear()
	# New rounded vehicle mesh, but retain previously validated seated rider
	# and precise arm adapter; the V2 rig has incorrect embedded grip anchors.
	var v2_path:="res://assets/visual_antigravity/vehicles/"+("moto_scooter_sh" if choice=="scooter" else "moto_wave_underbone")+".glb"
	if ResourceLoader.exists(v2_path):
		var v2:=load(v2_path).instantiate() as Node3D
		var v2turn:=v2.find_child("steering",true,false) as Node3D
		var gl:=v2.find_child("grip_l",true,false) as Node3D
		var gr:=v2.find_child("grip_r",true,false) as Node3D
		var vf:=v2.find_child("wheel_front",true,false) as Node3D
		var vr:=v2.find_child("wheel_rear",true,false) as Node3D
		if v2turn!=null and gl!=null and gr!=null and vf!=null and vr!=null and next.find_child("RiderShipper",true,false)!=null:
			# Export authored grip as body/world position then parented under steering.
			# Undo double translation. Validate exact positions in local unit space.
			gl.position-=v2turn.position
			gr.position-=v2turn.position
			_grip_targets["Left"]=gl.position
			_grip_targets["Right"]=gr.position
			for name in ["RiderShipper","ArmLeft","ForearmLeft","DenimLeft","ArmRight","ForearmRight","DenimRight","CargoBox"]:
				var part:=next.find_child(name,true,false) as Node3D
				if part==null:continue
				var tf:=part.transform
				var parent:=part.get_parent()
				while parent is Node3D and parent!=next:
					tf=parent.transform*tf
					parent=parent.get_parent()
				part.owner=null
				part.get_parent().remove_child(part)
				v2.add_child(part)
				part.transform=tf
			next.free()
			next=v2
			next.name="ScooterV2" if choice=="scooter" else "UnderboneV2"
			_anti2=true
			_wheel_radius=absf(v2turn.position.y+vf.position.y)
		else:v2.free()
	var front:=next.find_child("wheel_front" if _anti2 else "WheelFront",true,false) as Node3D
	var rear:=next.find_child("wheel_rear" if _anti2 else "WheelRear",true,false) as Node3D
	var turn:=next.find_child("steering" if _anti2 else "SteeringAssembly",true,false) as Node3D
	if front==null or rear==null or turn==null:
		next.free();return
	add_child(next)
	model=next
	model.scale=Vector3.ONE if _new_asset else Vector3.ONE*1.10
	wheel_front=front
	wheel_rear=rear
	steering=turn
	rider=next.find_child("RiderShipper",true,false) as Node3D
	cargo=next.find_child("CargoBox",true,false) as Node3D
	if rider!=null:_rider_height=rider.position.y
	_rider_base=null
	_profile_applied=false
	_lens=null
	_sleeves.clear()
	_forearms.clear()
	for part in model.find_children("*","MeshInstance3D",true,false):
		for i in part.mesh.get_surface_count():
			var mat:Material=part.get_active_material(i)
			if mat is StandardMaterial3D and mat.resource_name=="lamps":
				_lens=mat.duplicate()
				part.set_surface_override_material(i,_lens)
			if mat is StandardMaterial3D and mat.resource_name=="cloth":
				_sleeves.append({"part":part,"index":i})
				_rider_base=mat
		if part.name.begins_with("Forearm"):
			var side:=1.0 if part.name.ends_with("Right") else -1.0
			var grip:=Vector3(.284*side,1.014,-.442)
			var handle:Vector3=_grip_targets.get("Right" if side>0 else "Left",grip-turn.position)
			_forearms.append({"node":part,"rest":grip-part.position,"handle":handle})
	if _anti2:
		var candidate:=HeroRig.new()
		candidate.name="SameMainShipper"
		model.add_child(candidate)
		if candidate.configure(model,model.find_child("grip_l",true,false),model.find_child("grip_r",true,false)):
			_hero=candidate
			rider=candidate
			_rider_height=rider.position.y
		else:
			model.remove_child(candidate)
			candidate.free()
	if cargo!=null:_cargo_height=cargo.position.y
	for player in model.find_children("*","AnimationPlayer",true,false):
		if _hero!=null and _hero.is_ancestor_of(player):continue
		player.stop()
		player.active=false
	for part in _original_meshes:part.visible=false
	if choice=="starter":
		var frame:=model.find_child("BodyFrame",true,false) as MeshInstance3D
		if frame!=null:
			var base:=frame.get_active_material(0) as StandardMaterial3D
			if base!=null:
				var muted:=base.duplicate() as StandardMaterial3D
				muted.albedo_color=Color("#b6bcbf")
				frame.set_surface_override_material(0,muted)
	_apply_profile_color()
	_apply_rider_visibility()

func set_rider_view(on_bike:bool,first_person:bool)->void:
	_rider_on_bike=on_bike
	_first_person=first_person
	_apply_rider_visibility()

func _apply_rider_visibility()->void:
	if not is_instance_valid(model):return
	for name in ["RiderShipper","ArmLeft","ForearmLeft","DenimLeft","ArmRight","ForearmRight","DenimRight"]:
		var part:=model.find_child(name,true,false) as Node3D
		if part==null:continue
		# Hide the head/body in first person, leaving real hands and handlebars.
		part.visible=_rider_on_bike and (not _first_person or "Arm" in name or "Forearm" in name)
		if _hero!=null and not _first_person:part.visible=false
	if _hero!=null:_hero.visible=_rider_on_bike and not _first_person

func animate(dt:float,speed:float,steer:float,shock:float,brake:float) -> void:
	if not is_instance_valid(model):
		return
	if _lens!=null:_lens.emission_energy_multiplier=.24+brake*1.2
	_time+=dt
	_wheel_angle=wrapf(_wheel_angle-speed*dt/maxf(_wheel_radius,.18),-TAU,TAU)
	wheel_front.rotation.x=_wheel_angle
	wheel_rear.rotation.x=_wheel_angle
	_steer_yaw=lerp_angle(_steer_yaw,-steer*.34,minf(dt*12.0,1.0))
	steering.rotation.y=_steer_yaw
	for arm in _forearms:
		var bone:Node3D=arm.node
		var rest:Vector3=arm.rest
		var target:Vector3=steering.transform*arm.handle-bone.position
		var axis:=rest.normalized()
		var change:=axis*(target.length()/rest.length()-1.)
		var stretch:=Basis(Vector3.RIGHT+change*axis.x,Vector3.UP+change*axis.y,Vector3.BACK+change*axis.z)
		bone.basis=Basis(Quaternion(axis,target.normalized()))*stretch
	if rider!=null and _hero==null:rider.position.y=_rider_height+sin(_time*3.0)*.005
	if _hero!=null and _hero.visible:_hero.apply_grips()
	if cargo!=null:
		cargo.position.y=_cargo_height+absf(sin(_time*12.0))*shock*.025
		cargo.rotation.z=sin(_time*16.0)*shock*.065

var _lens:StandardMaterial3D
var _sleeves:Array[Dictionary]=[]
var _forearms:Array[Dictionary]=[]
func set_profile_color(color:Color)->void:
	if _profile_applied and color.is_equal_approx(_profile_color):return
	_profile_color=color
	_apply_profile_color()

func _apply_profile_color()->void:
	if _hero!=null:_hero.color_outfit(_profile_color)
	if not is_instance_valid(rider) or _rider_base==null:return
	var mat:=_rider_base.duplicate() as StandardMaterial3D
	mat.albedo_color=_profile_color
	for sleeve in _sleeves:sleeve.part.set_surface_override_material(sleeve.index,mat)
	_profile_applied=true
