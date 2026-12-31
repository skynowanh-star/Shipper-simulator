extends Node
## Non-musical road soundscape. Loop layers crossfade with bounded voices;
## event sounds use separate buses and never retrigger from a generic UI refresh.
const ROOT := "res://assets/audio_v2/"
var _bike: CharacterBody3D
var _engines: Array[AudioStreamPlayer] = []
var _ambience: Array[AudioStreamPlayer] = []
var _rain: AudioStreamPlayer
var _effect: AudioStreamPlayer
var _motor_effect: AudioStreamPlayer
var _cache: Dictionary = {}
var _gain: Dictionary = {}
var _last_stage := ""
var _last_day := 1
var _last_success := 0
var _last_failed := 0
var _engine_on := false
var _suspended := false
var _last_effect_id := ""
var _last_motor_id := ""
var _effect_count := 0
var _crash_cooldown := 0.0
var _elapsed := 0.0
var _alley := false
var _speed_kmh := 0.0
var _headless := false

func configure(bike: CharacterBody3D) -> void:
	_bike = bike
	_headless = DisplayServer.get_name() == "headless"
	for id in ["idle","slow","fast"]:
		_engines.append(_make_player("motorbike/bike_engine_"+id,"engine","Engine",true))
	for id in ["street_city","alley_hem","night_saigon"]:
		_ambience.append(_make_player("ambience/amb_"+id,"city","Ambience",true))
	_rain = _make_player("ambience/amb_rain_tropical","rain","Ambience",true)
	_effect = _make_player("gameplay/sfx_ui_notify","notification","Effects",false)
	_motor_effect = _make_player("motorbike/bike_starter","notification","Engine",false)
	_last_stage = str(GameState.order.get("stage", ""))
	_last_day = GameState.day
	_last_success = GameState.career_deliveries
	_last_failed = GameState.career_failed
	GameState.changed.connect(_order_changed)
	GameState.phase_changed.connect(_phase_changed)
	GameState.npc_dialogue.connect(_dialogue)
	_bike.hard_brake.connect(_hard_brake)
	_bike.collision_impact.connect(_collision)
	_update_mix(0.0)

func _sound(file: String, fallback: String, loop: bool) -> AudioStream:
	var key := "%s:%s:%s" % [file,fallback,loop]
	if _cache.has(key): return _cache[key] as AudioStream
	var path := ROOT+file+".ogg"
	var stream:AudioStream = load(path) as AudioStream if ResourceLoader.exists(path) else null
	if stream==null:
		path="res://assets/sfx/"+fallback+".wav"
		if ResourceLoader.exists(path):stream=load(path) as AudioStream
	if stream!=null:
		stream=stream.duplicate() as AudioStream
		if stream is AudioStreamOggVorbis:
			stream.loop=loop
			stream.loop_offset=0.0
		elif stream is AudioStreamWAV:
			stream.loop_mode=AudioStreamWAV.LOOP_FORWARD if loop else AudioStreamWAV.LOOP_DISABLED
			stream.loop_end=roundi(stream.get_length()*stream.mix_rate)
	_cache[key]=stream
	return stream

func _make_player(file: String, fallback: String, bus_name: String, loop: bool) -> AudioStreamPlayer:
	var sound:=AudioStreamPlayer.new()
	sound.stream=_sound(file,fallback,loop)
	sound.bus=bus_name
	sound.volume_db=-80.0
	sound.max_polyphony=1
	add_child(sound)
	_gain[sound]=0.0
	return sound

func _fade(audio:AudioStreamPlayer,target:float,delta:float)->void:
	var current:=float(_gain.get(audio,0.0))
	# Stable, frame-independent smoothing with ~0.2s response.
	current=lerpf(current,target,1.0-exp(-maxf(delta,0.0)*12.0))
	_gain[audio]=current
	audio.volume_db=linear_to_db(maxf(current,0.0001))
	if _headless or audio.stream==null:return
	if target>.001 and not audio.playing:audio.play()
	elif target<=.001 and current<.002 and audio.playing:audio.stop()

## Linear adjacent blend: no stacking three equally loud motors.
func engine_weights(kmh:float)->Vector3:
	var low:=smoothstep(6.0,24.0,kmh)
	var high:=smoothstep(32.0,54.0,kmh)
	return Vector3(1.0-low,low*(1.0-high),high)

func _update_mix(delta:float)->void:
	if _engines.is_empty():return
	var outside:=GameState.running and GameState.phase in ["morning","work","summary"] and not _suspended
	var active:=outside and GameState.phase=="work" and GameState.fuel>0.0
	if active and not _engine_on:_cue("motorbike/bike_starter",true,-11.0)
	_engine_on=active
	var weights:=engine_weights(_speed_kmh)
	# Use only one fallback loop when optional v2 engines are missing.
	if not (_engines[1].stream is AudioStreamOggVorbis) or not (_engines[2].stream is AudioStreamOggVorbis):
		weights=Vector3(1,0,0)
	var tone:=clampf(_speed_kmh/64.0,0.0,1.0)
	for i in _engines.size():
		var a:=_engines[i]
		a.pitch_scale=lerpf(0.92,1.22,tone) if a.stream is AudioStreamOggVorbis else lerpf(.80,2.05,tone)
		_fade(a,weights[i]*lerpf(.31,.54,tone) if active else 0.0,delta)
	var evening:=GameState.minute>=1000.0
	var selected:=2 if evening else 1 if _alley else 0
	for i in _ambience.size():
		var a:=_ambience[i]
		_fade(a,(.47 if not GameState.rain else .28) if outside and i==selected else 0.0,delta)
	_fade(_rain,.49 if outside and GameState.rain else 0.0,delta)

func _process(delta: float) -> void:
	if not is_instance_valid(_bike):return
	_crash_cooldown=maxf(0.0,_crash_cooldown-delta)
	_speed_kmh=lerpf(_speed_kmh,absf(float(_bike.get("speed")))*3.6,1.0-exp(-delta*8.0))
	_elapsed+=delta
	if _elapsed>=.40:
		_elapsed=0.0
		_alley=false
		if Config.active_road_graph!=null:
			var e:Dictionary=Config.active_road_graph.nearest_edge(_bike.position)
			_alley=not e.is_empty() and float(e.edge.width_m)<4.5
	_update_mix(delta)

func _cue(path:String,motor:bool=false,db:float=-8.0)->void:
	if _suspended:return
	var p:=_motor_effect if motor else _effect
	if not is_instance_valid(p):return
	if motor:_last_motor_id=path
	else:
		_last_effect_id=path
		_effect_count+=1
	p.stream=_sound(path,"notification",false)
	p.volume_db=db
	if not _headless and p.stream!=null:p.play()

func _phase_changed(_phase:String)->void:
	_update_mix(.10)

func _order_changed()->void:
	var stage:=str(GameState.order.get("stage",""))
	var completed:=GameState.career_deliveries
	var failed:=GameState.career_failed
	if GameState.running and GameState.day==_last_day:
		# Counters are incremented before the order is cleared; cues survive a
		# failed/late order, distinguish success and failure, and play once.
		if completed>_last_success:
			_cue("gameplay/sfx_payment_cash" if GameState.job=="cod_courier" else "gameplay/sfx_delivery_success")
		elif failed>_last_failed:
			_cue("gameplay/sfx_delivery_fail")
		elif GameState.phase=="work" and stage!=_last_stage:
			if stage=="offer":_cue("gameplay/sfx_order_new")
			elif stage=="pickup":_cue("gameplay/sfx_ui_click")
			elif stage=="delivery":_cue("gameplay/sfx_pickup_package")
	_last_stage=stage
	_last_day=GameState.day
	_last_success=completed
	_last_failed=failed

func _dialogue(payload:Dictionary)->void:
	if GameState.running and GameState.phase=="work" and str(payload.get("event_id","")).begins_with("police_"):
		_cue("gameplay/sfx_traffic_warning")

func _hard_brake(strength:float)->void:
	if GameState.running and GameState.phase=="work":
		_cue("motorbike/bike_brake_skid" if strength>.70 else "motorbike/bike_brake",true,-12.0)

func _collision(speed:float,_collider:Object,_is_ai:bool)->void:
	if _crash_cooldown>0.0 or not GameState.running or GameState.phase!="work":return
	_crash_cooldown=.8
	_cue("motorbike/bike_crash_heavy" if speed>=8.0 else "motorbike/bike_crash_light",false,-10.0)

func _stop_all()->void:
	for audio in get_children():
		if audio is AudioStreamPlayer:
			audio.stop()
			_gain[audio]=0.0
			audio.volume_db=-80.0

func _notification(what:int)->void:
	if what in [NOTIFICATION_APPLICATION_PAUSED,NOTIFICATION_APPLICATION_FOCUS_OUT]:
		_suspended=true
		_stop_all()
	elif what in [NOTIFICATION_APPLICATION_RESUMED,NOTIFICATION_APPLICATION_FOCUS_IN]:
		_suspended=false
		_update_mix(.05)

func _exit_tree()->void:
	_stop_all()
	for audio in get_children():
		if audio is AudioStreamPlayer:audio.stream=null
	_cache.clear()
	_gain.clear()
