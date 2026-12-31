extends Node
## Exercise the real Godot digital mixer even in headless QA (Dummy driver).
## This verifies decoded samples/loops/bus mute, not sound through phone speakers.
var failures:=0
var checks:=0
func check(ok:bool,msg:String)->void:
	checks+=1
	if not ok:failures+=1;push_error("FAIL: "+msg)
	else:print("PASS: ",msg)
func _ready()->void:
	run.call_deferred()
func sample(cap:AudioEffectCapture,duration:float)->Dictionary:
	cap.clear_buffer()
	var frames:=0
	var peak:=0.0
	var count:=ceili(duration*10.0)
	for i in count:
		await get_tree().create_timer(.1).timeout
		var n:=cap.get_frames_available()
		if n>0:
			for value in cap.get_buffer(n):
				peak=maxf(peak,maxf(absf(value.x),absf(value.y)))
			frames+=n
	return {"frames":frames,"peak":peak}
func run()->void:
	GameState.set_process(false)
	var world=preload("res://scenes/main.tscn").instantiate()
	add_child(world)
	await get_tree().process_frame
	GameState.create_character("Mixer QA","Xanh ngọc","59-QA","Sài Gòn")
	GameState.resume_game()
	GameState.advance_clock(30)
	GameSettings.reset_preferences()
	var audio=world.get_node("VehicleAudio")
	audio._headless=false
	audio.set_process(false)
	audio._update_mix(.3)
	var cap:=AudioEffectCapture.new()
	cap.buffer_length=1.0
	var bus:=AudioServer.get_bus_index("Master")
	var effect_slot:=AudioServer.get_bus_effect_count(bus)
	AudioServer.add_bus_effect(bus,cap)
	var p:AudioStreamPlayer=audio._engines[0]
	var wraps:=0
	var previous:=0.0
	var peak:=0.0
	var frames:=0
	for i in 110:
		await get_tree().create_timer(.1).timeout
		var pos:=p.get_playback_position()
		if pos<previous-.3:wraps+=1
		previous=pos
		var n:=cap.get_frames_available()
		if n>0:
			for value in cap.get_buffer(n):
				peak=maxf(peak,maxf(absf(value.x),absf(value.y)))
			frames+=n
	check(p.playing and wraps>=3,"actual idle OGG playback wraps at least three times")
	check(frames>100000 and peak>.001 and peak<.99,"audible digital engine/ambience samples without clipping")
	audio._speed_kmh=55.0
	for i in 15:
		audio._update_mix(.1)
		await get_tree().create_timer(.1).timeout
	check(audio._engines[2].playing and not audio._engines[0].playing,"actual speed crossfade transfers playback to fast loop")
	GameSettings.set_preference("engine",0.0)
	GameSettings.set_preference("ambience",0.0)
	await get_tree().create_timer(.3).timeout
	var muted:=await sample(cap,.4)
	check(float(muted.peak)<.001,"engine and street mute actually silence master mix")
	GameState.order.clear()
	GameState.changed.emit()
	world.orders.generate_offer()
	var cue:=await sample(cap,.4)
	check(float(cue.peak)>.001 and float(cue.peak)<.99,"new order still mixed while engine and street are muted")
	audio._stop_all()
	AudioServer.remove_bus_effect(bus,effect_slot)
	p=null
	cap=null
	await get_tree().create_timer(.25).timeout
	world.queue_free()
	await get_tree().create_timer(.5).timeout
	GameSettings.reset_preferences()
	print("Audio mixer capture: %d/%d PASS, wraps=%d, peak=%f, samples=%d"%[checks-failures,checks,wraps,peak,frames])
	get_tree().quit(0 if failures==0 else 1)
