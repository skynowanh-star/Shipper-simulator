extends Node
const HUD := preload("res://scripts/hud.gd")
var failures := 0
var checks := 0

func check(ok: bool, label: String) -> void:
	checks += 1
	if ok: print("PASS: ", label)
	else:
		failures += 1
		push_error("FAIL: " + label)

func _ready() -> void:
	call_deferred("_run")

func _touch(index: int, pos: Vector2, down: bool, cancel := false) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = index
	ev.position = pos
	ev.pressed = down
	ev.canceled = cancel
	get_viewport().push_input(ev, true)

func _drag(index: int, pos: Vector2, relative: Vector2) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = index
	ev.position = pos
	ev.relative = relative
	get_viewport().push_input(ev, true)

func _center(pad: Control) -> Vector2:
	return pad.get_global_transform_with_canvas() * (pad.size * 0.5)

func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame

func _run() -> void:
	if GameState.has_character():
		push_error("Use fresh isolated XDG_DATA_HOME")
		get_tree().quit(2)
		return
	GameSettings.set_preference("steering", 0.55)
	GameSettings.set_preference("quality", 2)
	GameSettings.set_preference("fps", 30)
	GameSettings.set_preference("engine", 0.0)
	check(GameSettings.save_preferences(), "settings file saves atomically")
	GameSettings.reset_preferences()
	GameSettings.set_preference("steering", 0.55)
	GameSettings.set_preference("fps", 30)
	GameSettings.set_preference("engine", 0.0)
	check(GameSettings.save_preferences(), "save succeeds after existing file")
	GameSettings.values = GameSettings.DEFAULTS.duplicate()
	GameSettings.load_preferences()
	check(is_equal_approx(float(GameSettings.values.steering), 0.55) and Engine.max_fps == 30, "saved controls and FPS reloaded")
	check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Engine")), "engine volume zero mutes actual audio bus")
	GameSettings.set_preference("camera", -15)
	GameSettings.set_preference("quality", 99)
	GameSettings.set_preference("master", "bad")
	check(float(GameSettings.values.camera) == 0.5 and int(GameSettings.values.quality) == 2 and is_equal_approx(float(GameSettings.values.master), 0.85), "invalid settings clamp or fallback")
	GameSettings.reset_preferences()
	check(not AudioServer.is_bus_mute(AudioServer.get_bus_index("Engine")) and Engine.max_fps == 60, "reset applies settings to engine and audio")
	var world := preload("res://scenes/main.tscn").instantiate()
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)
	await _frames(4)
	var hud = world.get_node("HUD")
	var bike: CharacterBody3D = world.get_node("Player")
	var orders = world.get_node("OrderManager")
	var audio = world.get_node("VehicleAudio")
	check(audio._engines.size() == 3 and audio._ambience.size() == 3, "main integrates layered engine and ambience")
	check(audio._engines[0].stream is AudioStreamOggVorbis and audio._engines[0].stream.loop and audio._engines[0].bus == "Engine", "actual looping OGG engine")
	check(audio._ambience[0].stream is AudioStreamOggVorbis and audio._ambience[0].stream.loop and audio._ambience[0].bus == "Ambience", "actual looping OGG street")
	check(audio._effect.stream is AudioStreamOggVorbis and not audio._effect.stream.loop and audio._effect.bus == "Effects", "actual nonloop OGG effects")
	check(audio._sound("missing/loop", "engine", true) is AudioStreamWAV, "missing optional stream has safe WAV fallback")
	var weights:Vector3=audio.engine_weights(20.0)
	check(is_equal_approx(weights.x+weights.y+weights.z,1.0) and weights.x>0.0 and weights.y>0.0 and weights.z==0.0,"engine smooth adjacent crossfade")
	check(GameState.create_character("QA settings", "Xanh ngọc", "59-QA", "Sài Gòn"), "created normal profile")
	GameState.resume_game()
	GameState.advance_clock(30)
	await _frames(3)
	check(GameState.phase == "work", "work phase started")
	GameState.order.clear()
	GameState.next_offer = 99999
	GameState.changed.emit()
	bike.position = Vector3.ZERO
	await _frames(2)
	var controls = hud.touch_controls
	var left: Control = controls.get_node("steer_left")
	var right: Control = controls.get_node("steer_right")
	var gas: Control = controls.get_node("gas")
	var l := _center(left)
	var r := _center(right)
	var middle := (l + r) * 0.5
	_touch(0, l, true)
	_touch(1, _center(gas), true)
	check(controls.action_strength(&"steer_left") == 1.0 and controls.action_strength(&"gas") == 1.0, "full analog lock and independent gas")
	_drag(0, l.lerp(middle, 0.5), Vector2.ZERO)
	var partial: float = controls.action_strength(&"steer_left")
	check(partial > 0.1 and partial < 0.9, "half displacement yields partial turn strength")
	_drag(0, middle, Vector2.ZERO)
	check(controls.action_strength(&"steer_left") == 0.0 and controls.action_strength(&"steer_right") == 0.0, "center dead zone returns steering neutral")
	_drag(0, r, Vector2.ZERO)
	check(controls.action_strength(&"steer_right") == 1.0 and controls.action_strength(&"gas") == 1.0, "slide across neutral to right full lock")
	_touch(0, r, false, true)
	_touch(1, _center(gas), false)
	check(controls.action_strength(&"steer_right") == 0.0 and controls.action_strength(&"gas") == 0.0, "touch cancel and release clear strengths")
	GameSettings.set_preference("steering", 1.5)
	await _frames(3)
	_touch(0, l, true)
	_drag(0, l.lerp(middle, 0.5), Vector2.ZERO)
	check(controls.action_strength(&"steer_left") > partial, "steering preference changes analog strength")
	_touch(0, l, false)
	GameSettings.set_preference("button_size", 1.15)
	GameSettings.set_preference("control_opacity",0.75)
	GameSettings.set_preference("control_lift",24.0)
	await _frames(4)
	check(gas.size.x > 160 and Rect2(Vector2.ZERO, hud.safe.size).encloses(Rect2(gas.position, gas.size)), "larger buttons stay in safe area")
	check(is_equal_approx(controls.modulate.a,.75) and gas.position.y < hud.safe.size.y-gas.size.y-25.0,"control opacity and lift apply to real controls")
	check(GameSettings.save_preferences(),"premium controls settings save")
	GameSettings.values=GameSettings.DEFAULTS.duplicate()
	GameSettings.load_preferences()
	check(is_equal_approx(float(GameSettings.values.control_lift),24.0) and is_equal_approx(float(GameSettings.values.control_opacity),.75),"premium control positions and opacity persist")
	_touch(3,_center(gas),true)
	controls.set_walking(true)
	check(controls.action_strength(&"gas")==0.0,"ride to foot transition clears gas finger")
	controls.set_walking(false)
	_touch(3,_center(gas),false)
	check(controls.action_strength(&"gas")==0.0,"release from old mode cannot move actor")
	var middle2 := (_center(left)+_center(right))*.5
	_touch(9,middle2,true)
	check(controls.action_strength(&"steer_left")==0.0 and controls.action_strength(&"steer_right")==0.0,"visible steering track seam is neutral")
	_drag(9,_center(right),Vector2.ZERO)
	check(controls.action_strength(&"steer_right")==1.0,"track seam captures thumb sliding to full lock")
	_touch(9,_center(right),false)
	GameSettings.reset_preferences()
	await _frames(4)
	# Camera begins in open center scene, not the left or right driving pads.
	var pos := get_viewport().get_visible_rect().size * Vector2(0.53, 0.50)
	_touch(2, pos, true)
	_drag(2, pos + Vector2(85, 0), Vector2(85, 0))
	check(absf(float(world._camera_yaw)) > 0.1, "free scene drag orbits camera")
	_touch(2, pos, false)
	# The expanded map pauses simulation but continues processing map controls.
	var map_pos := _center(hud.minimap_ctrl)
	_touch(7, map_pos, true)
	_touch(7, map_pos, false)
	await _frames(4)
	var overlay = hud.pause_overlay
	check(overlay.visible and get_tree().paused and not controls.enabled, "expanded map truly pauses game and releases controls")
	var minute := GameState.minute
	var pose := bike.position
	await _frames(10)
	check(GameState.minute == minute and bike.position == pose, "clock and vehicle frozen while map open")
	var expanded = overlay._map
	var old_scale: float = expanded._scale_px()
	var map_center: Vector2 = _center(expanded)
	_touch(6, map_center - Vector2(50,0), true)
	_touch(8, map_center + Vector2(50,0), true)
	_drag(8, map_center + Vector2(120,0), Vector2(70,0))
	_touch(6, map_center - Vector2(50,0), false)
	_touch(8, map_center + Vector2(120,0), false)
	check(expanded._scale_px() > old_scale and expanded.zoom > 1.0, "two-finger map pinch changes world scale")
	_touch(6, map_center, true)
	_drag(6, map_center + Vector2(80,30), Vector2(80,30))
	_touch(6, map_center + Vector2(80,30), false)
	check(expanded.pan_world.length() > 0, "one-finger map drag pans in world units")
	expanded.recenter()
	check(expanded.zoom == 1.0 and expanded.pan_world == Vector2.ZERO, "map whole-area recenter")
	var sp := Config.stop_position(2)
	check(expanded.select_near(expanded._to_map(sp.x, sp.z)), "select real pickup waypoint in overview")
	check(hud.minimap_ctrl.has_destination and hud.minimap_ctrl.destination.is_equal_approx(sp), "manual destination transfers to driving GPS")
	check(expanded.fit_active_route() and expanded.zoom>=1.0,"route-fit derives view from actual graph path")
	var Minimap=preload("res://scripts/minimap.gd")
	var right_turn:Dictionary=Minimap.next_turn(PackedVector3Array([Vector3.ZERO,Vector3(0,0,-20),Vector3(20,0,-20)]))
	var left_turn:Dictionary=Minimap.next_turn(PackedVector3Array([Vector3.ZERO,Vector3(0,0,-20),Vector3(-20,0,-20)]))
	check(str(right_turn.hint).contains("PHẢI") and str(left_turn.hint).contains("TRÁI") and float(right_turn.distance)==20.0,"next-turn directions match route geometry, not destination bearing")
	overlay.close()
	await _frames(3)
	check(not get_tree().paused and controls.enabled, "resume re-enables controls")
	GameState.order.clear()
	orders.generate_offer()
	hud._open_map()
	await _frames(2)
	check(not overlay._map.select_near(overlay._map._to_map(sp.x, sp.z)), "active order cannot be overridden by manual waypoint")
	overlay.close()
	hud._open_settings()
	await _frames(4)
	check(get_tree().paused and overlay.visible and overlay._settings_controls.size() == 12 and overlay._settings_controls.has("camera_view") and overlay._settings_controls.has("control_opacity") and overlay._settings_controls.has("control_lift"), "settings accessible and all controls populated")
	var camera_entry:Dictionary=overlay._settings_controls.camera_view
	camera_entry.choice.select(0)
	camera_entry.choice.item_selected.emit(0)
	check(int(GameSettings.values.camera_view)==1,"camera selector applies first person")
	camera_entry.choice.select(1)
	camera_entry.choice.item_selected.emit(1)
	check(int(GameSettings.values.camera_view)==3,"camera selector restores third person")
	var entry: Dictionary = overlay._settings_controls.fps
	entry.choice.select(0)
	entry.choice.item_selected.emit(0)
	check(Engine.max_fps == 30, "FPS selector controls real engine")
	overlay._settings_controls.engine.slider.value = 0.0
	check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Engine")), "settings slider controls engine sound bus")
	overlay.close()
	check(not get_tree().paused and GameSettings.save_preferences(), "settings close resumes and persists")
	print("Controls settings V2: ", checks - failures, "/", checks, " PASS; failures: ", failures)
	get_tree().quit(0 if failures == 0 else 1)
