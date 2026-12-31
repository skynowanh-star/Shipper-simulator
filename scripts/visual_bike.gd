extends Node3D
## Visual adapter. Existing controller owns physics/lean, this adapter owns
## wheel and steer transforms. Do not play glTF clips against those transforms.
const UNDERBONE := "res://assets/runtime_visuals/variety/player/player_underbone_hero_v2.glb"
const OLD_UNDERBONE := "res://assets/runtime_visuals/vehicles/player/player_underbone_bike.glb"
const SCOOTER := "res://assets/runtime_visuals/variety/player/player_scooter_hero_v2.glb"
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
	for part in _original_meshes:part.visible=true
	var path:=SCOOTER if choice=="scooter" else UNDERBONE
	_new_asset=ResourceLoader.exists(path)
	if not _new_asset:path=OLD_SCOOTER if choice=="scooter" else OLD_UNDERBONE
	if not ResourceLoader.exists(path):return
	var scene:=load(path) as PackedScene
	if scene==null:return
	var next:=scene.instantiate() as Node3D
	var front:=next.find_child("WheelFront",true,false) as Node3D
	var rear:=next.find_child("WheelRear",true,false) as Node3D
	var turn:=next.find_child("SteeringAssembly",true,false) as Node3D
	if front==null or rear==null or turn==null:
		next.free();return
	add_child(next)
	model=next
	model.scale=Vector3.ONE*1.10
	wheel_front=front
	wheel_rear=rear
	steering=turn
	rider=next.find_child("RiderShipper",true,false) as Node3D
	cargo=next.find_child("CargoBox",true,false) as Node3D
	if rider!=null:_rider_height=rider.position.y
	_rider_base=null
	_profile_applied=false
	if rider is MeshInstance3D:_rider_base=rider.get_active_material(0) as StandardMaterial3D
	if cargo!=null:_cargo_height=cargo.position.y
	for player in model.find_children("*","AnimationPlayer",true,false):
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

func animate(dt:float,speed:float,steer:float,shock:float,brake:float) -> void:
	if not is_instance_valid(model):
		return
	_time+=dt
	_wheel_angle=wrapf(_wheel_angle-speed*dt/.30,-TAU,TAU)
	wheel_front.rotation.x=_wheel_angle
	wheel_rear.rotation.x=_wheel_angle
	_steer_yaw=lerp_angle(_steer_yaw,-steer*.34,minf(dt*12.0,1.0))
	steering.rotation.y=_steer_yaw
	if rider!=null:rider.position.y=_rider_height+sin(_time*3.0)*.005
	if cargo!=null:
		cargo.position.y=_cargo_height+absf(sin(_time*12.0))*shock*.025
		cargo.rotation.z=sin(_time*16.0)*shock*.065

## The verified new rider atlas uses a dedicated 1/8×1/8 cloth tile:
## underbone (5,4), scooter (4,4). Only recolor those texels, not face,
## trousers, helmet or brand signage. Work is done once per chosen shirt/vehicle.
func set_profile_color(color:Color)->void:
	if _profile_applied and color.is_equal_approx(_profile_color):return
	_profile_color=color
	_apply_profile_color()

func _apply_profile_color()->void:
	if not _new_asset or not is_instance_valid(rider) or _rider_base==null or _rider_base.albedo_texture==null:return
	var img:=_rider_base.albedo_texture.get_image()
	if img==null or img.is_empty():return
	if img.is_compressed() and img.decompress()!=OK:return
	img.convert(Image.FORMAT_RGBA8)
	var w:=img.get_width()/8
	var h:=img.get_height()/8
	var tx:=4 if _selected=="scooter" else 5
	var x0:=int(tx*w)
	var y0:=int(4*h)
	var center:=img.get_pixel(x0+int(w/2),y0+int(h/2))
	var base_lum:=maxf(.05,center.get_luminance())
	for y in range(y0,y0+int(h)):
		for x in range(x0,x0+int(w)):
			var old:=img.get_pixel(x,y)
			var shade:=clampf(old.get_luminance()/base_lum,.64,1.36)
			img.set_pixel(x,y,Color(clampf(_profile_color.r*shade,0,1),clampf(_profile_color.g*shade,0,1),clampf(_profile_color.b*shade,0,1),old.a))
	img.generate_mipmaps()
	var mat:=_rider_base.duplicate() as StandardMaterial3D
	mat.albedo_texture=ImageTexture.create_from_image(img)
	(rider as MeshInstance3D).set_surface_override_material(0,mat)
	_profile_applied=true
