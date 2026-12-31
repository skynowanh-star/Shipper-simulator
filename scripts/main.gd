extends Node3D
@onready var player = $Player
@onready var camera: Camera3D = $Camera3D
@onready var orders = $OrderManager
@onready var marker: Node3D = $TargetMarker
@onready var hud = $HUD
var _was_raining := false

func _ready() -> void:
	orders.target_changed.connect(_update_target)
	orders.message_received.connect(hud.show_message)
	player.hard_brake.connect(orders.cargo_shock)
	player.strong_impact.connect(orders.cargo_shock)
	GameState.day_started.connect(player.restore_pose)
	GameState.phase_changed.connect(_apply_profile)
	hud.configure(player, orders)
	_update_target(orders.target_index())
	_apply_profile(GameState.phase)
	_snap_camera()

func _apply_profile(_phase: String) -> void:
	var profile := GameState.profile
	if profile.is_empty(): return
	var rider: MeshInstance3D = player.get_node("Visual/Rider")
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(Config.SHIRT_COLORS.get(str(profile.get("shirt", "")), "#169b89"))
	rider.material_override = mat
	player.get_node("Visual/Plate").text = str(profile.get("plate", ""))

func _update_target(index: int) -> void:
	marker.visible = index >= 0
	if index >= 0:
		marker.position = Config.stop_position(index)
		$TargetMarker/Label3D.text = "NHẬN" if GameState.order.stage == "pickup" else "GIAO"

func _snap_camera() -> void:
	camera.position = player.position + player.transform.basis.z * 9.0 + Vector3.UP * 6.5
	camera.look_at(player.position + Vector3.UP * 1.0)

func _process(delta: float) -> void:
	if GameState.rain != _was_raining:
		_was_raining = GameState.rain
		$Sun.light_energy = 0.65 if _was_raining else 1.15
		$WorldEnvironment.environment.background_color = Color("#8393a4") if _was_raining else Color("#a6c9db")
	var desired: Vector3 = player.position + player.transform.basis.z * 9.0 + Vector3.UP * 6.5
	camera.position = camera.position.lerp(desired, 1.0 - exp(-delta * 7.5))
	camera.look_at(player.position + Vector3.UP * 1.0)
	if GameState.running and GameState.phase == "work" and Input.is_action_just_pressed("interact"):
		orders.interact_at(player.position)
