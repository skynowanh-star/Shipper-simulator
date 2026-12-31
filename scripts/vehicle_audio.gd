extends Node
## Compact non-musical audio layers; actual volume controlled by GameSettings buses.
var _bike: CharacterBody3D
var _engine: AudioStreamPlayer
var _city: AudioStreamPlayer
var _rain: AudioStreamPlayer
var _effect: AudioStreamPlayer
var _last_stage := ""
var _last_day := 1
var _elapsed := 0.0

func configure(bike: CharacterBody3D) -> void:
	_bike = bike
	_engine = _make_player("engine", "Engine", true)
	_city = _make_player("city", "Ambience", true)
	_rain = _make_player("rain", "Ambience", true)
	_effect = _make_player("notification", "Effects", false)
	_last_stage = str(GameState.order.get("stage", ""))
	_last_day = GameState.day
	GameState.changed.connect(_order_changed)
	GameState.phase_changed.connect(func(_phase: String): _update_playback())
	_update_playback()

func _make_player(file: String, audio_bus: String, loop: bool) -> AudioStreamPlayer:
	var sound := AudioStreamPlayer.new()
	var stream := load("res://assets/sfx/" + file + ".wav") as AudioStreamWAV
	if loop and stream != null:
		stream = stream.duplicate() as AudioStreamWAV
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_end = roundi(stream.get_length() * stream.mix_rate)
	sound.stream = stream
	sound.bus = audio_bus
	sound.volume_db = -10.0
	add_child(sound)
	return sound

func _play_if(audio: AudioStreamPlayer, active: bool) -> void:
	if DisplayServer.get_name() == "headless": return
	if active and not audio.playing: audio.play()
	elif not active and audio.playing: audio.stop()

func _update_playback() -> void:
	if not is_instance_valid(_engine): return
	var outside := GameState.running and GameState.phase in ["morning", "work", "summary"]
	_play_if(_engine, outside and GameState.phase == "work" and GameState.fuel > 0.0)
	_play_if(_city, outside)
	_play_if(_rain, outside and GameState.rain)

func _process(delta: float) -> void:
	if not is_instance_valid(_bike): return
	_elapsed += delta
	if _elapsed < 0.10: return
	_elapsed = 0.0
	_update_playback()
	var ratio := clampf(absf(float(_bike.get("speed"))) / float(Config.VEHICLE.max_speed), 0.0, 1.0)
	_engine.pitch_scale = lerpf(0.8, 2.15, ratio)
	_engine.volume_db = lerpf(-19.0, -9.0, ratio)
	_city.volume_db = -20.0
	_rain.volume_db = -13.0

func _order_changed() -> void:
	var stage := str(GameState.order.get("stage", ""))
	if GameState.running and GameState.phase == "work" and GameState.day == _last_day and stage != _last_stage and (not stage.is_empty() or _last_stage == "delivery"):
		if is_instance_valid(_effect) and DisplayServer.get_name() != "headless":
			_effect.play()
	_last_stage = stage
	_last_day = GameState.day

func _exit_tree() -> void:
	for audio in [_engine, _city, _rain, _effect]:
		if is_instance_valid(audio):
			audio.stop()
			audio.stream = null
