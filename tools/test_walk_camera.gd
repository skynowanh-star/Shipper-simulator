extends SceneTree
var count:=0
var failed:=0
func check(ok:bool,label:String)->void:
	count+=1
	if ok:print("PASS ",label)
	else:failed+=1;push_error("FAIL "+label)
func _initialize()->void:run.call_deferred()
func run()->void:
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	for i in range(6):await physics_frame
	var world=current_scene
	var state=root.get_node("GameState")
	var settings=root.get_node("GameSettings")
	state.set_process(false)
	state.create_character("Avatar QA","Xanh ngọc","59-QA","Sài Gòn")
	state.resume_game()
	check(state.phase=="morning","new career morning before shift")
	world.hud.start_shift_button.pressed.emit()
	check(world.is_on_foot() and state.phase=="morning" and not world.player.is_physics_processing(),"start button spawns actual avatar and parks bike")
	if not world.is_on_foot():quit(1);return
	var foot=world.foot_actor
	var bike_pos:Vector3=world.player.position
	var start:Vector3=foot.position
	var minute:float=state.minute
	check(foot.actor.visible and foot.animator.has_animation("walk"),"primary V2 character visible with actual walk clip")
	check(not world.can_mount(),"must walk closer to bike")
	world.toggle_mount()
	check(world.is_on_foot() and state.phase=="morning","cannot mount from far")
	settings.set_preference("camera_view",1)
	world._snap_camera()
	check(world.camera_is_first() and not foot.actor.visible and world.camera.position.distance_to(foot.position)<2.1,"first-person on foot uses eye camera")
	world.toggle_camera()
	check(not world.camera_is_first() and foot.actor.visible and world.camera.position.distance_to(foot.position)>2.2,"third-person shows complete avatar")
	Input.action_press("gas")
	for i in range(90):
		await physics_frame
		if world.can_mount():break
	Input.action_release("gas")
	check(start.distance_to(foot.position)>.5 and world.can_mount(),"actual player input walks toward parked bike")
	check(bike_pos.distance_to(world.player.position)<.05 and is_equal_approx(state.minute,minute),"parked bike motionless and morning clock not advanced")
	world.toggle_mount()
	check(not world.is_on_foot() and state.phase=="work" and world.player.is_physics_processing(),"mount starts work shift")
	check(not state.order.is_empty(),"new order generated only after mounting")
	var adapter=world.player.get_node("Visual/VisualBikeAdapter")
	world.toggle_camera()
	check(world.camera_is_first() and world.camera.position.distance_to(world.player.position)<2.2 and not adapter.rider.visible,"first-person aboard bike hides own head")
	world.toggle_camera()
	check(not world.camera_is_first() and adapter.rider.visible,"third-person restores rider")
	world.player.speed=5
	world.toggle_mount()
	check(not world.is_on_foot(),"cannot dismount moving bike")
	world.player.speed=0
	world.toggle_mount()
	check(world.is_on_foot() and not adapter.rider.visible,"dismount leaves parked bike without ghost rider")
	# User may leave the bike and walk up to a named recipient. Prove the
	# actual Main interaction entry point, not OrderManager helper only.
	world.foot_actor.position=world.player.position+world.player.transform.basis.z*1.5
	world.toggle_mount()
	state.order.clear()
	world.orders.generate_offer()
	state.order.from=12
	state.order.to=24
	state.order.boom=false
	state.order.change_address=false
	world._interact()
	world.player.position=config_position(world,12)
	world.player.speed=0.0
	world.toggle_mount()
	check(world.is_on_foot(),"dismount at pickup")
	var npc:Node3D=world.city.delivery_people[12]
	var facing:Vector3=-npc.get_parent().global_transform.basis.z
	world.foot_actor.position=npc.global_position+facing*1.1
	world.foot_actor.speed=0.0
	check(world.at_order_door(12),"walking actor reaches actual pickup person, parked bike nearby")
	world._interact()
	check(state.order.stage=="pickup" and world.city.delivery_spoken(12,"pickup"),"on-foot talk starts at door")
	world._interact()
	check(state.order.stage=="delivery","on-foot parcel handoff completes")
	check(settings.save_preferences(),"camera choice persists")
	print("WALK/CAMERA QA ",count-failed,"/",count)
	quit(1 if failed else 0)

func config_position(world:Node,id:int)->Vector3:
	return world.city.graph.stop_at(id)+Vector3.UP*.03
