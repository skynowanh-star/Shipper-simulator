extends Node
var failures:=0
var checks:=0
func check(ok:bool, msg:String)->void:
	checks+=1
	if not ok:failures+=1;push_error("FAIL: "+msg)
	else:print("PASS: ",msg)
func _ready()->void:
	run.call_deferred()
func run()->void:
	GameState.set_process(false)
	var world=preload("res://scenes/main.tscn").instantiate()
	add_child(world)
	await get_tree().process_frame
	var audio=world.get_node("VehicleAudio")
	check(GameState.create_character("Audio QA","Xanh ngọc","59-QA","Sài Gòn"),"create character")
	GameState.resume_game()
	GameState.advance_clock(30)
	var orders=world.get_node("OrderManager")
	check(GameState.phase=="work","work phase")
	GameState.order.clear()
	GameState.changed.emit()
	orders.generate_offer()
	check(audio._last_effect_id=="gameplay/sfx_order_new","real offer selects order sound")
	var calls:int=audio._effect_count
	GameState.changed.emit()
	GameState.changed.emit()
	check(audio._effect_count==calls,"UI refresh does not repeat order sound")
	orders.interact_at(Vector3.ZERO)
	check(audio._last_effect_id=="gameplay/sfx_ui_click","accept cue")
	orders.interact_at(Config.stop_position(int(GameState.order.from)))
	check(audio._last_effect_id=="gameplay/sfx_pickup_package","pickup cue at actual bay")
	GameState.order.boom=false
	orders.interact_at(Config.stop_position(int(GameState.order.to)))
	check(audio._last_effect_id=="gameplay/sfx_delivery_success","success cue")
	calls=audio._effect_count
	GameState.changed.emit()
	check(audio._effect_count==calls,"delivery cue never repeats")
	orders.generate_offer()
	orders.interact_at(Vector3.ZERO)
	GameState.fail_order("QA")
	check(audio._last_effect_id=="gameplay/sfx_delivery_fail","failure has its own cue")
	GameState.emit_npc_dialogue("police_warning","QA")
	check(audio._last_effect_id=="gameplay/sfx_traffic_warning","police warning cue")
	world.player.hard_brake.emit(.85)
	check(audio._last_motor_id=="motorbike/bike_brake_skid","hard brake cue on engine bus")
	world.player.collision_impact.emit(9.0,null,true)
	check(audio._last_effect_id=="motorbike/bike_crash_heavy","collision cue")
	var engine_idx:=AudioServer.get_bus_index("Engine")
	var effects_idx:=AudioServer.get_bus_index("Effects")
	var amb_idx:=AudioServer.get_bus_index("Ambience")
	GameSettings.set_preference("engine",0)
	GameSettings.set_preference("ambience",0)
	check(AudioServer.is_bus_mute(engine_idx) and AudioServer.is_bus_mute(amb_idx) and not AudioServer.is_bus_mute(effects_idx),"independent engine, street and effect gain")
	GameSettings.reset_preferences()
	for k in [0.0,10.0,20.0,35.0,42.0,60.0]:
		var w:Vector3=audio.engine_weights(k)
		check(is_equal_approx(w.x+w.y+w.z,1.0) and w.x>=0 and w.y>=0 and w.z>=0,"bounded adjacent crossfade at %.0f km/h"%k)
	audio._notification(NOTIFICATION_APPLICATION_PAUSED)
	check(audio._suspended,"background suspend")
	audio._notification(NOTIFICATION_APPLICATION_RESUMED)
	check(not audio._suspended,"foreground resumes")
	print("Audio V2: %d/%d PASS"%[checks-failures,checks])
	get_tree().quit(0 if failures==0 else 1)
