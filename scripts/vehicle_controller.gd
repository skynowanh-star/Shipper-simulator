extends CharacterBody3D
## -Z là hướng tiến. CollisionShape không nghiêng, chỉ nghiêng Visual.
signal hard_brake(strength: float)
signal strong_impact(strength: float)
@onready var visual: Node3D = $Visual
var speed := 0.0
var _braking := false
var _impact_cooldown := 0.0

func _ready() -> void:
	restore_pose()

func restore_pose() -> void:
	var pose: Array = GameState.bike_pose
	position = Vector3(float(pose[0]), 0.05, float(pose[1]))
	rotation.y = float(pose[2])
	speed = 0.0
	velocity = Vector3.ZERO

func _physics_process(delta: float) -> void:
	var active := GameState.running and GameState.phase == "work"
	var gas := Input.get_action_strength("gas") if active else 0.0
	var brake_input := Input.get_action_strength("brake") if active else 0.0
	var steer := Input.get_axis("steer_left", "steer_right") if active else 0.0
	var v := Config.VEHICLE
	var dry_max := float(v.max_speed)
	var grip := int(GameState.upgrades.grip_tires) * float(Config.UPGRADES.grip_tires.effect_per_level)
	var rain_factor := minf(1.0, float(v.rain_speed_factor) + grip) if GameState.rain else 1.0
	var condition_factor := lerpf(0.6, 1.0, GameState.stamina / 100.0)
	var max_forward := dry_max * rain_factor * condition_factor
	if not active:
		speed = 0.0
	elif brake_input > 0.0:
		if not _braking and speed >= float(v.hard_brake_threshold):
			hard_brake.emit(speed / dry_max)
		if speed > 0.05:
			speed = move_toward(speed, 0.0, float(v.brake) * brake_input * delta)
		elif gas <= 0.0 and GameState.fuel > 0.0:
			speed = move_toward(speed, -float(v.reverse_speed), float(v.accel) * brake_input * delta)
	elif gas > 0.0 and GameState.fuel > 0.0:
		speed = move_toward(speed, max_forward, float(v.accel) * gas * delta)
	else:
		speed = move_toward(speed, 0.0, float(v.drag) * delta)
	_braking = brake_input > 0.0
	var speed_ratio := clampf(absf(speed) / dry_max, 0.0, 1.0)
	var turn_scale := lerpf(1.0, 0.52, speed_ratio) * minf(absf(speed) / 1.5, 1.0)
	rotation.y -= steer * float(v.turn_rate) * turn_scale * signf(speed) * delta
	visual.rotation.z = lerp_angle(visual.rotation.z, -steer * deg_to_rad(float(v.lean_degrees)) * speed_ratio, minf(delta * 8.0, 1.0))
	var direction := -transform.basis.z
	velocity.x = direction.x * speed
	velocity.z = direction.z * speed
	velocity.y = 0.0 if is_on_floor() else velocity.y - float(v.gravity) * delta
	var before := velocity
	var start := position
	move_and_slide()
	_impact_cooldown = maxf(0.0, _impact_cooldown - delta)
	for i in get_slide_collision_count():
		var normal := get_slide_collision(i).get_normal()
		if absf(normal.y) > 0.5: continue
		var impact := maxf(0.0, -before.dot(normal))
		if active and impact >= float(v.impact_threshold) and _impact_cooldown <= 0.0:
			strong_impact.emit(impact / float(v.impact_threshold))
			_impact_cooldown = 0.7
		var horizontal := Vector3(velocity.x, 0, velocity.z)
		speed = signf(speed) * minf(absf(speed), horizontal.length())
	if active:
		var distance := Vector2(position.x - start.x, position.z - start.z).length()
		GameState.fuel = maxf(0.0, GameState.fuel - distance * float(v.fuel_burn_rate))
		GameState.bike_pose = [position.x, position.z, rotation.y]
