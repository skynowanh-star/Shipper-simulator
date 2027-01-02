extends SceneTree
const Life=preload("res://scripts/avenue_street_life.gd")
func _initialize()->void:run.call_deferred()
func run()->void:
	var world=load("res://scenes/main.tscn").instantiate()
	root.add_child(world)
	await process_frame
	if not world.load_zone("osm_city"):quit(1);return
	world.set_process(false)
	world.player.set_physics_process(false)
	var life=world.city.get_node_or_null("AvenueStreetLife")
	if life==null:quit(1);return
	await process_frame
	var ok:bool=life.counts.get("sign",0)==13 and life.counts.get("bench",0)==5 and life.counts.get("bike",0)==7 and life.counts.get("planter",0)==7 and life.counts.get("chair",0)==4 and life.counts.get("seated",0)==7 and life.conversations.size()==2 and life.counts.get("vendor",0)==3
	for seat in life.seats:
		var rig:Skeleton3D=seat.rig
		var a:Node3D=seat.parent
		var hip:=a.to_local(rig.to_global(rig.get_bone_global_pose(int(seat.hip)).origin))
		var left:int=rig.find_bone("Foot_L")
		var right:int=rig.find_bone("Foot_R")
		var l:=a.to_local(rig.to_global(rig.get_bone_global_pose(left).origin))
		var r:=a.to_local(rig.to_global(rig.get_bone_global_pose(right).origin))
		print("seated pelvis=",hip," feet=",l," ",r)
		ok=ok and absf(hip.y-.52)<.035 and l.y<hip.y-.1 and r.y<hip.y-.1 and minf(l.y,r.y)>-.1
	for vendor in life.vendors:
		ok=ok and vendor.hand is BoneAttachment3D and vendor.hand.get_child_count()==3 and world.graph_traffic._safe_shoulder(vendor.pos,.42)
	ok=ok and life.find_children("*","CollisionObject3D",true,false).is_empty()
	print("QA160 street life ", "PASS" if ok else "FAIL", " ",life.counts)
	quit(0 if ok else 1)
