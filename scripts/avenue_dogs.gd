extends Node3D
## Fictional small neighborhood dogs. Routes are swept-footprint validated offline
## against actual rendered road geometry. No animal physics/collision or traffic AI.
signal bitten
const SOURCE:="res://assets/vendor/quaternius_dogs/shiba.glb"
const ROUTES:="res://data/qa160_dog_routes.json"
const CONTACT_RADIUS:=.64
const RESET_RADIUS:=1.30
const COOLDOWN:=45.0
const ACTIVE_RADIUS:=56.0
var dogs:Array[Dictionary]=[]
var player:Node3D
var _previous:=Vector3.ZERO
var _has_previous:=false
var contact_events:=0

func build(rider:Node3D)->void:
	player=rider
	var raw:Variant=JSON.parse_string(FileAccess.get_file_as_string(ROUTES))
	if not raw is Dictionary:return
	if not ResourceLoader.exists(SOURCE):return
	var packed:PackedScene=load(SOURCE)
	if packed==null:return
	for row in raw.get("routes",[]):
		var a:=Vector3(float(row[0]),.025,float(row[1]))
		var b:=Vector3(float(row[2]),.025,float(row[3]))
		var anchor:=Node3D.new()
		add_child(anchor)
		anchor.position=a.lerp(b,.16+float(dogs.size()%4)*.20)
		var mesh:=packed.instantiate() as Node3D
		if mesh==null:anchor.queue_free();continue
		anchor.add_child(mesh)
		var actors:=mesh.find_children("*","AnimationPlayer",true,false)
		if actors.is_empty():anchor.queue_free();continue
		var anim:AnimationPlayer=actors[0]
		if not anim.has_animation("Walk") or not anim.has_animation("Idle") or not anim.has_animation("Attack"):anchor.queue_free();continue
		_fit(mesh)
		anchor.rotation.y=atan2(b.x-a.x,b.z-a.z)
		anim.play("Idle")
		dogs.append({"anchor":anchor,"body":mesh,"anim":anim,"a":a,"b":b,"t":.16+float(dogs.size()%4)*.20,"direction":1.0,"idle":float(dogs.size()%3)*.9,"cooldown":0.0,"attack":0.0,"latched":false,"active":true})
	set_physics_process(true)

func _fit(body:Node3D)->void:
	var bounds:=AABB()
	var first:=true
	for n in body.find_children("*","MeshInstance3D",true,false):
		var mi:=n as MeshInstance3D
		if mi.mesh==null:continue
		var b:AABB=(body.global_transform.affine_inverse()*mi.global_transform)*mi.mesh.get_aabb()
		bounds=b if first else bounds.merge(b)
		first=false
		mi.visibility_range_end=58.0
		mi.visibility_range_end_margin=7.0
	if first:return
	var scale_factor:=minf(.49/maxf(.01,bounds.size.y),minf(.48/maxf(.01,bounds.size.x),.76/maxf(.01,bounds.size.z)))
	body.scale=Vector3.ONE*scale_factor
	var center:=bounds.position+bounds.size*.5
	body.position=-Vector3(center.x,bounds.position.y,center.z)*scale_factor

func _play(d:Dictionary,clip:String)->void:
	var anim:AnimationPlayer=d.anim
	if anim.current_animation!=clip or not anim.is_playing():anim.play(clip,.13)

func _physics_process(delta:float)->void:
	if not is_instance_valid(player) or not is_visible_in_tree():return
	var p:=player.global_position
	p.y=0.0
	var moved:=_has_previous and p.distance_to(_previous)>.012
	_previous=p
	_has_previous=true
	tick(p,delta,moved)

# Separate deterministic update for the world integration test.
func tick(p:Vector3,dt:float,moving:bool)->void:
	for d in dogs:
		var anchor:Node3D=d.anchor
		var dist:=Vector2(p.x-anchor.position.x,p.z-anchor.position.z).length()
		d.cooldown=maxf(0.0,float(d.cooldown)-dt)
		if dist>RESET_RADIUS:d.latched=false
		if dist>ACTIVE_RADIUS:
			if d.active:
				d.active=false
				(d.anim as AnimationPlayer).pause()
			continue
		if not d.active:d.active=true
		# Bump only if rider moves into the small dog's actual body area.
		# No general radius fine; standing nearby and normal passing are safe.
		if moving and dist<CONTACT_RADIUS and not d.latched and d.cooldown<=0.0:
			d.latched=true
			d.cooldown=COOLDOWN
			d.attack=1.15
			contact_events+=1
			bitten.emit()
		if d.attack>0.0:
			d.attack=maxf(0.0,float(d.attack)-dt)
			var rel:=p-anchor.position
			if rel.length_squared()>.01:anchor.rotation.y=atan2(rel.x,rel.z)
			_play(d,"Attack")
			continue
		if d.idle>0.0:
			d.idle=maxf(0.0,float(d.idle)-dt)
			_play(d,"Idle")
			continue
		var a:Vector3=d.a
		var b:Vector3=d.b
		var direction:float=d.direction
		# Retreat or pursue briefly only along the baked, safe segment.
		# Thus even the bump response never enters a traffic lane.
		var speed:=.65
		if d.latched and dist<1.5:
			var projected:=clampf((p-a).dot(b-a)/(b-a).length_squared(),0.0,1.0)
			direction=1.0 if projected>float(d.t) else -1.0
			speed=.92
		d.t=clampf(float(d.t)+direction*speed*dt/maxf(.1,a.distance_to(b)),0.0,1.0)
		anchor.position=a.lerp(b,float(d.t))
		var f:Vector3=(b-a)*direction
		anchor.rotation.y=atan2(f.x,f.z)
		_play(d,"Walk")
		if d.t<=.001 or d.t>=.999:
			d.direction=1.0 if d.t<=.001 else -1.0
			d.idle=1.1+float(dogs.find(d)%3)*.6
