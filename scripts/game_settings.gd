extends Node
## User preferences are not part of career progress. All values are validated on load.
signal changed
signal write_failed
const PATH := "user://settings.cfg"
const DEFAULTS := {"steering": 1.0, "button_size": 1.0, "control_opacity": 1.0, "control_lift": 0.0, "camera": 1.0,
	"camera_view": 3, "quality": 1, "fps": 60, "master": 0.85, "engine": 0.65, "ambience": 0.55, "effects": 0.8}
const BUSES := {"master": "Master", "engine": "Engine", "ambience": "Ambience", "effects": "Effects"}
var values: Dictionary = DEFAULTS.duplicate()

func _ready() -> void:
	for bus in ["Engine", "Ambience", "Effects"]:
		if AudioServer.get_bus_index(bus) < 0:
			AudioServer.add_bus()
			var idx := AudioServer.get_bus_count() - 1
			AudioServer.set_bus_name(idx, bus)
			AudioServer.set_bus_send(idx, "Master")
	load_preferences()

func _validated(key: String, raw: Variant) -> Variant:
	if not (raw is float or raw is int) or not is_finite(float(raw)):
		return DEFAULTS[key]
	match key:
		"camera_view": return 1 if int(raw)==1 else 3
		"quality": return clampi(int(raw), 0, 2)
		"fps": return 30 if float(raw) < 45.0 else 60
		"steering", "camera": return clampf(float(raw), 0.5, 1.5)
		"button_size": return clampf(float(raw), 0.8, 1.15)
		"control_opacity": return clampf(float(raw), 0.65, 1.0)
		"control_lift": return clampf(float(raw), 0.0, 28.0)
		_: return clampf(float(raw), 0.0, 1.0)

func load_preferences() -> void:
	values = DEFAULTS.duplicate()
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		for key: String in DEFAULTS:
			values[key] = _validated(key, cfg.get_value("preferences", key, DEFAULTS[key]))
	apply()
	changed.emit()

func set_preference(key: String, raw: Variant) -> void:
	if not DEFAULTS.has(key):
		return
	var next: Variant = _validated(key, raw)
	if values[key] == next:
		return
	values[key] = next
	apply()
	changed.emit()

func reset_preferences() -> void:
	values = DEFAULTS.duplicate()
	apply()
	changed.emit()
	save_preferences()

func save_preferences() -> bool:
	var cfg := ConfigFile.new()
	for key: String in DEFAULTS:
		cfg.set_value("preferences", key, values[key])
	var ok := cfg.save(PATH + ".tmp") == OK
	if ok:
		ok = DirAccess.rename_absolute(PATH + ".tmp", PATH) == OK
	if not ok:
		write_failed.emit()
	return ok

func apply() -> void:
	Engine.max_fps = int(values.fps)
	get_viewport().scaling_3d_scale = [0.65, 0.85, 1.0][int(values.quality)]
	for key: String in BUSES:
		var bus_idx := AudioServer.get_bus_index(BUSES[key])
		if bus_idx < 0: continue
		var v := float(values[key])
		AudioServer.set_bus_mute(bus_idx, v < 0.001)
		AudioServer.set_bus_volume_db(bus_idx, linear_to_db(maxf(v, 0.001)))

## Apply effects supported by the Mobile renderer; legacy zone appearance unchanged.
func apply_city_quality(sun: DirectionalLight3D, env: Environment, in_city: bool) -> void:
	var tier := int(values.quality)
	get_viewport().msaa_3d = Viewport.MSAA_2X if in_city and tier==2 else Viewport.MSAA_DISABLED
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	# Avoid directional self-shadow stripes on shallow road and character
	# surfaces, while keeping the same split count and shadow range.
	sun.shadow_bias = .11
	sun.shadow_normal_bias = 1.20
	sun.shadow_enabled = in_city and tier > 0
	sun.directional_shadow_max_distance = 30.0 if tier < 2 else 44.0
	env.fog_enabled = in_city and tier > 0

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_preferences()
