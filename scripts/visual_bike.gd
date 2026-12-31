extends Node3D
## Visual adapter. Existing controller owns physics/lean, this adapter owns
## wheel and steer transforms. Do not play glTF clips against those transforms.
const UNDERBONE := "res://assets/runtime_visuals/vehicles/player/player_underbone_bike.glb"
const SCOOTER := "res://assets/runtime_visuals/vehicles/player/player_delivery_scooter.glb"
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
var _original_meshes: Array[MeshInstance3D] = []

func setup(visual: Node3D) -> void:
	for part in visual.find_children("*","MeshInstance3D",true,false):
		if part is MeshInstance3D and not str(part.name).begins_with("Headlight") and not str(part.name).begins_with("Puff"):
			_original_meshes.append(part)
	refresh()

func refresh() -> void:
	var choice := "starter"
	if "selected_vehicle" in GameState:choice=str(GameState.selected_vehicle)
	# Starter retains its original rider customization and physical appearance.
	if choice==_selected:return
	_selected=choice
	if model!=null:
		remove_child(model)
		model.queue_free()
		model=null
	for part in _original_meshes:part.visible=true
	if choice=="starter":return
	var path:=SCOOTER if choice=="scooter" else UNDERBONE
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
	if cargo!=null:_cargo_height=cargo.position.y
	for player in model.find_children("*","AnimationPlayer",true,false):
		player.stop()
		player.active=false
	for part in _original_meshes:part.visible=false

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
