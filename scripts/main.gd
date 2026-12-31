extends Node3D

@onready var city = $City
@onready var room = $Room
@onready var player = $Player
@onready var camera: Camera3D = $Camera3D
@onready var rain_fx: Node3D = $Camera3D/RainFX
@onready var orders = $OrderManager
@onready var marker: Node3D = $TargetMarker
@onready var marker_beam: MeshInstance3D = $TargetMarker/Beam
@onready var marker_ring: MeshInstance3D = $TargetMarker/GroundRing
@onready var marker_label: Label3D = $TargetMarker/Label3D
@onready var hud = $HUD

var _was_raining := false
var _in_room_view := false
var _pulse_time := 0.0
var _rain_layer_a: Node3D
var _rain_layer_b: Node3D

func _ready() -> void:
	_build_rain_layers()
	orders.target_changed.connect(_update_target)
	orders.message_received.connect(hud.show_message)
	player.hard_brake.connect(orders.cargo_shock)
	player.strong_impact.connect(orders.cargo_shock)
	GameState.day_started.connect(player.restore_pose)
	GameState.phase_changed.connect(_on_phase_changed)
	if OS.has_feature("mobile"):
		DisplayServer.screen_set_orientation(DisplayServer.SCREEN_LANDSCAPE)
	hud.configure(player, orders)
	hud.touch_controls.interact_requested.connect(_interact)
	_update_target(orders.target_index())
	_apply_profile()
	_sync_environment(true)
	_snap_camera()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED and OS.has_feature("mobile"):
		DisplayServer.screen_set_orientation(DisplayServer.SCREEN_LANDSCAPE)

func _build_rain_layers() -> void:
	var drop_mat := StandardMaterial3D.new()
	drop_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	drop_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	drop_mat.albedo_color = Color(0.84, 0.92, 0.99, 0.44)
	var drop_mesh := BoxMesh.new()
	drop_mesh.size = Vector3(0.026, 0.56, 0.026)
	drop_mesh.material = drop_mat

	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	_rain_layer_a = _make_rain_multimesh(drop_mesh, rng, 48)
	_rain_layer_b = _make_rain_multimesh(drop_mesh, rng, 48)
	_rain_layer_b.position.y = 4.5
	rain_fx.add_child(_rain_layer_a)
	rain_fx.add_child(_rain_layer_b)

func _make_rain_multimesh(drop_mesh: BoxMesh, rng: RandomNumberGenerator, count: int) -> Node3D:
	var holder := Node3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = drop_mesh
	mm.instance_count = count
	var tilt := Basis().rotated(Vector3.FORWARD, 0.14)
	for i in count:
		var p := Vector3(rng.randf_range(-9.5, 9.5), rng.randf_range(-4.5, 4.5), rng.randf_range(-13.0, -2.2))
		mm.set_instance_transform(i, Transform3D(tilt, p))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = drop_mesh.material
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(mmi)
	return holder

func _on_phase_changed(_phase: String) -> void:
	_apply_profile()
	_sync_environment(false)
	var want_room := GameState.running and GameState.phase == "room"
	if want_room != _in_room_view:
		_in_room_view = want_room
		_snap_camera()

func _apply_profile() -> void:
	var profile := GameState.profile
	if profile.is_empty():
		return
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(Config.SHIRT_COLORS.get(str(profile.get("shirt", "")), "#169b89"))
	mat.roughness = 0.85
	if player.has_method("apply_shirt_material"):
		player.apply_shirt_material(mat)
	else:
		var rider: MeshInstance3D = player.get_node("Visual/Rider")
		rider.material_override = mat
	player.get_node("Visual/Plate").text = str(profile.get("plate", ""))
	if room != null and room.has_method("refresh_visuals"):
		room.refresh_visuals()

func _update_target(index: int) -> void:
	marker.visible = index >= 0 and not (GameState.running and GameState.phase == "room")
	if index >= 0:
		marker.position = Config.stop_position(index)
		var is_pickup := str(GameState.order.get("stage", "")) == "pickup"
		marker_label.text = "NHẬN MÓN" if is_pickup else "GIAO HÀNG"
		var tint := Color(1.0, 0.72, 0.18, 0.56) if is_pickup else Color(0.12, 0.86, 0.76, 0.56)
		var ring_tint := Color(1.0, 0.80, 0.25, 0.86) if is_pickup else Color(0.20, 0.94, 0.82, 0.86)
		marker_label.modulate = Color("#fff3c4") if is_pickup else Color("#ccfbf1")
		var beam_mat := marker_beam.get_active_material(0) as StandardMaterial3D
		if beam_mat != null:
			beam_mat.albedo_color = tint
		var ring_mat := marker_ring.get_active_material(0) as StandardMaterial3D
		if ring_mat != null:
			ring_mat.albedo_color = ring_tint
	if player.has_method("trigger_interact_anim") and GameState.running and GameState.phase == "work":
		player.trigger_interact_anim()

func _sync_environment(force: bool) -> void:
	var in_room := GameState.running and GameState.phase == "room"
	room.visible = in_room
	city.visible = not in_room
	player.visible = not in_room
	if in_room:
		rain_fx.visible = false
		$Sun.light_energy = 0.18
		$WorldEnvironment.environment.background_color = Color("#121e2b")
		$WorldEnvironment.environment.ambient_light_energy = 0.48
		return
	if force or GameState.rain != _was_raining or not city.visible:
		_was_raining = GameState.rain
	rain_fx.visible = _was_raining and GameState.running
	if city.has_method("set_rain_wetness"):
		city.set_rain_wetness(_was_raining)
	var is_evening := GameState.running and GameState.phase == "summary"
	if is_evening:
		$Sun.light_energy = 0.78
		$Sun.light_color = Color("#ffd5a6")
		$WorldEnvironment.environment.background_color = Color("#d19c7e")
		$WorldEnvironment.environment.ambient_light_energy = 0.68
	else:
		$Sun.light_energy = 0.68 if _was_raining else 1.18
		$Sun.light_color = Color("#dce6f2") if _was_raining else Color("#fff8e8")
		$WorldEnvironment.environment.background_color = Color("#748899") if _was_raining else Color("#9ec8dc")
		$WorldEnvironment.environment.ambient_light_energy = 0.65 if _was_raining else 0.78

func _snap_camera() -> void:
	if GameState.running and GameState.phase == "room":
		camera.fov = 52.0
		camera.position = room.get_camera_position()
		camera.look_at(room.get_camera_target())
	else:
		camera.fov = 66.0
		camera.position = player.position + player.transform.basis.z * 8.8 + Vector3.UP * 6.2
		camera.look_at(player.position + Vector3.UP * 1.05)

func _process(delta: float) -> void:
	_pulse_time += delta
	if GameState.rain != _was_raining:
		_sync_environment(true)

	var in_room := GameState.running and GameState.phase == "room"
	if in_room != _in_room_view:
		_in_room_view = in_room
		_sync_environment(true)
		_snap_camera()

	if in_room:
		camera.position = room.get_camera_position() + Vector3(sin(_pulse_time * 0.45) * 0.08, 0.0, cos(_pulse_time * 0.45) * 0.06)
		camera.look_at(room.get_camera_target())
	else:
		var speed_pull := clampf(absf(float(player.speed)) / 17.0, 0.0, 1.0)
		var desired: Vector3 = player.position + player.transform.basis.z * (8.6 + speed_pull * 1.3) + Vector3.UP * (6.1 + speed_pull * 0.5)
		camera.position = camera.position.lerp(desired, 1.0 - exp(-delta * 8.0))
		camera.look_at(player.position + Vector3.UP * 1.05 - player.transform.basis.z * (0.8 + speed_pull * 1.1))

	if rain_fx.visible and _rain_layer_a != null and _rain_layer_b != null:
		for layer: Node3D in [_rain_layer_a, _rain_layer_b]:
			layer.position.y -= delta * 15.5
			if layer.position.y < -4.5:
				layer.position.y += 9.0

	if marker.visible:
		var s := 1.0 + sin(_pulse_time * 4.2) * 0.10
		marker_ring.scale = Vector3(s, 1.0, s)
		marker_label.position.y = 6.65 + sin(_pulse_time * 3.2) * 0.22

	if GameState.running and GameState.phase == "work" and Input.is_action_just_pressed("interact"):
		_interact()

func _interact() -> void:
	if not GameState.running or GameState.phase != "work":
		return
	orders.interact_at(player.position)
	if player.has_method("trigger_interact_anim"):
		player.trigger_interact_anim()
