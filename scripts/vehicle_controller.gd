extends CharacterBody3D
## -Z là hướng tiến. CollisionShape không nghiêng, chỉ nghiêng và diễn hoạt Visual.
signal hard_brake(strength: float)
signal strong_impact(strength: float)
signal collision_impact(impact_speed: float, collider: Object, is_ai_vehicle: bool)

const PropAssets := preload("res://scripts/prop_assets.gd")
const VisualBike := preload("res://scripts/visual_bike.gd")
const PLAYER_BIKE_GLB := "res://assets/props/player_bike.glb"

@onready var visual: Node3D = $Visual
@onready var body_mesh: MeshInstance3D = $Visual/Body
@onready var steering_pivot: Node3D = $Visual/Body/Steering
@onready var steering_visual: MeshInstance3D = $Visual/Body/Steering/SteeringVisual
@onready var taillight_mesh: MeshInstance3D = $Visual/Body/Taillight
@onready var front_wheel: MeshInstance3D = $Visual/FrontWheel
@onready var rear_wheel: MeshInstance3D = $Visual/RearWheel
@onready var cargo_mesh: MeshInstance3D = $Visual/Cargo
@onready var rider_mesh: MeshInstance3D = $Visual/Rider
@onready var left_arm: MeshInstance3D = $Visual/Rider/LeftArm
@onready var right_arm: MeshInstance3D = $Visual/Rider/RightArm
@onready var hips_mesh: MeshInstance3D = $Visual/Rider/Hips
@onready var left_leg: MeshInstance3D = $Visual/Rider/LeftLeg
@onready var right_leg: MeshInstance3D = $Visual/Rider/RightLeg
@onready var helmet_mesh: MeshInstance3D = $Visual/Helmet

var touch_controls: Node # HUD/ SafeArea/ WorkUI/ TouchControls (optional)
var speed := 0.0
var play_limit := 0.0
var _braking := false
var _impact_cooldown := 0.0
var _collision_cooldown := 0.0
var _contact_ages: Dictionary = {}
var _wear_km_accum := 0.0
var _anim_time := 0.0
var _wheel_spin := 0.0
var _jolt := 0.0
var _interact_wave := 0.0
var _brake_dive := 0.0
var _headlight_fx: Node3D
var _smoke_fx: Node3D
var _smoke_puffs: Array[MeshInstance3D] = []
var _smoke_mat: StandardMaterial3D
var _visual_bike: Node3D
var _surface_timer:=0.0
var _surface_factor:=1.0

func _ready() -> void:
	add_to_group("shipper_player")
	_apply_lowpoly_meshes()
	_build_headlight_fx()
	_build_exhaust_smoke_fx()
	_visual_bike=VisualBike.new()
	_visual_bike.name="VisualBikeAdapter"
	visual.add_child(_visual_bike)
	_visual_bike.setup(visual)
	if GameState.has_signal("vehicle_changed"):
		GameState.connect("vehicle_changed",_refresh_visual_bike)
	restore_pose()
	hard_brake.connect(_on_shock)
	strong_impact.connect(_on_shock)

func _apply_lowpoly_meshes() -> void:
	var meshes := PropAssets.load_meshes(PLAYER_BIKE_GLB)
	if meshes.is_empty():
		return
	var bike_mat := PropAssets.vertex_color_material(0.58, 0.1)
	var rider_mat := PropAssets.vertex_color_material(0.82, 0.0)
	_assign_mesh(body_mesh, meshes.get("BikeBody") as Mesh, bike_mat)
	_assign_mesh(steering_visual, meshes.get("BikeSteering") as Mesh, bike_mat)
	_assign_mesh(front_wheel, meshes.get("BikeWheel") as Mesh, bike_mat)
	_assign_mesh(rear_wheel, meshes.get("BikeWheel") as Mesh, bike_mat)
	_assign_mesh(cargo_mesh, meshes.get("BikeCargo") as Mesh, bike_mat)
	_assign_mesh(hips_mesh, meshes.get("RiderHips") as Mesh, rider_mat)
	_assign_mesh(left_leg, meshes.get("RiderLeg") as Mesh, rider_mat)
	_assign_mesh(right_leg, meshes.get("RiderLeg") as Mesh, rider_mat)
	_assign_mesh(helmet_mesh, meshes.get("RiderHelmet") as Mesh, bike_mat)
	# Giữ nguyên material riêng cho đèn hậu (đổi sáng khi phanh) và áo shipper (đổi màu theo hồ sơ).
	if taillight_mesh != null and meshes.has("BikeTaillight"):
		taillight_mesh.mesh = meshes["BikeTaillight"] as Mesh
	if rider_mesh != null and meshes.has("RiderTorso"):
		rider_mesh.mesh = meshes["RiderTorso"] as Mesh
	if left_arm != null and meshes.has("RiderArm"):
		left_arm.mesh = meshes["RiderArm"] as Mesh
	if right_arm != null and meshes.has("RiderArm"):
		right_arm.mesh = meshes["RiderArm"] as Mesh

func _refresh_visual_bike(_id: String = "") -> void:
	if is_instance_valid(_visual_bike):_visual_bike.refresh()

func _assign_mesh(target: MeshInstance3D, m: Mesh, mat: StandardMaterial3D) -> void:
	if target != null and m != null:
		target.mesh = m
		target.material_override = mat

func _build_headlight_fx() -> void:
	if steering_pivot == null:
		return
	var fx := Node3D.new()
	fx.name = "HeadlightFX"
	fx.visible = false
	var glow_mat := StandardMaterial3D.new()
	glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow_mat.albedo_color = Color(1.0, 0.95, 0.72, 0.34)
	glow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var cone := CylinderMesh.new()
	cone.top_radius = 0.08
	cone.bottom_radius = 0.85
	cone.height = 4.6
	cone.radial_segments = 6
	cone.rings = 0
	cone.cap_top = false
	cone.cap_bottom = false
	var beam := MeshInstance3D.new()
	beam.name = "HeadlightBeam"
	beam.mesh = cone
	beam.material_override = glow_mat
	beam.position = Vector3(0.0, -0.35, -2.55)
	beam.rotation = Vector3(-1.38, 0.0, 0.0)
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fx.add_child(beam)
	steering_pivot.add_child(fx)
	_headlight_fx = fx

func set_headlight_enabled(enabled: bool) -> void:
	if _headlight_fx != null:
		_headlight_fx.visible = enabled

func _build_exhaust_smoke_fx() -> void:
	if visual == null:
		return
	var fx := Node3D.new()
	fx.name = "ExhaustSmoke"
	fx.position = Vector3(0.24, 0.34, 0.92)
	fx.visible = false
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.62, 0.64, 0.68, 0.42)
	_smoke_mat = mat
	var puff_mesh := SphereMesh.new()
	puff_mesh.radius = 0.11
	puff_mesh.height = 0.22
	puff_mesh.radial_segments = 6
	puff_mesh.rings = 3
	_smoke_puffs.clear()
	for i in 3:
		var p := MeshInstance3D.new()
		p.name = "Puff_%d" % i
		p.mesh = puff_mesh
		p.material_override = mat
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fx.add_child(p)
		_smoke_puffs.append(p)
	visual.add_child(fx)
	_smoke_fx = fx

func restore_pose() -> void:
	var pose: Array = GameState.bike_pose
	var limit := play_limit if play_limit > 0.0 else Config.world_limit()
	# Old saves could be inside the newly-collidable road-end blocks.
	var safe_limit := minf(limit, Config.world_extent() - 3.3) if is_equal_approx(limit, Config.world_limit()) else limit
	position = Vector3(clampf(float(pose[0]), -safe_limit, safe_limit), 0.05, clampf(float(pose[1]), -safe_limit, safe_limit))
	rotation.y = float(pose[2])
	speed = 0.0
	velocity = Vector3.ZERO
	_jolt = 0.0
	_brake_dive = 0.0
	_braking = false
	_contact_ages.clear()
	_collision_cooldown = 0.0

func trigger_interact_anim() -> void:
	_interact_wave = 1.0

func apply_shirt_material(mat: StandardMaterial3D) -> void:
	if is_instance_valid(_visual_bike):_visual_bike.set_profile_color(mat.albedo_color)
	if rider_mesh != null:
		rider_mesh.material_override = mat
	if left_arm != null:
		left_arm.set_surface_override_material(0, mat)
	if right_arm != null:
		right_arm.set_surface_override_material(0, mat)

func _on_shock(strength: float) -> void:
	_jolt = clampf(strength, 0.25, 1.4)

func _action_strength(action: StringName) -> float:
	# Separate sources: releasing a finger never releases a held physical key.
	var touch := float(touch_controls.action_strength(action)) if is_instance_valid(touch_controls) else 0.0
	return maxf(Input.get_action_strength(action), touch)

func _physics_process(delta: float) -> void:
	var active := GameState.running and GameState.phase == "work"
	var gas := _action_strength("gas") if active else 0.0
	var brake_input := _action_strength("brake") if active else 0.0
	var reverse_input := _action_strength("reverse") if active else 0.0
	var steer := _action_strength("steer_right") - _action_strength("steer_left") if active else 0.0
	# Conflicting directions stop; a requested direction change first brakes to zero.
	if gas > 0.0 and reverse_input > 0.0:
		brake_input = maxf(brake_input, maxf(gas, reverse_input))
	elif speed > 0.0 and reverse_input > 0.0:
		brake_input = maxf(brake_input, reverse_input)
	elif speed < 0.0 and gas > 0.0:
		brake_input = maxf(brake_input, gas)
	var v := Config.VEHICLE
	var vehicle_spec: Dictionary = GameState.VEHICLE_CATALOG.get(GameState.selected_vehicle,GameState.VEHICLE_CATALOG.starter)
	var dry_max := float(v.max_speed)*float(vehicle_spec.speed)
	var tire_mult := lerpf(1.0, GameState.part_multiplier("tires"), 0.45)*float(vehicle_spec.grip)
	var brake_mult := lerpf(1.0, GameState.part_multiplier("brake_pads"), 0.55)*float(vehicle_spec.brake)
	var engine_mult := lerpf(1.0, GameState.part_multiplier("engine"), 0.55)*float(vehicle_spec.accel)
	var grip := int(GameState.upgrades.grip_tires) * float(Config.UPGRADES.grip_tires.effect_per_level)
	var rain_factor := minf(1.0, (float(v.rain_speed_factor) + grip) * tire_mult) if GameState.rain else 1.0
	var condition_factor := lerpf(0.6, 1.0, GameState.stamina / 100.0)
	_surface_timer-=delta
	if _surface_timer<=0.0:
		_surface_timer=.15
		_surface_factor=1.0
		if Config.active_road_graph!=null:
			var edge:Dictionary=Config.active_road_graph.nearest_edge(position)
			if not edge.is_empty():
				var margin:=float(edge.distance)-float(edge.edge.width_m)*.5
				# Pavement/entrances remain accessible. Riding through undeveloped
				# terrain has realistic dirt speed, rather than a free shortcut.
				_surface_factor=lerpf(1.0,.30,smoothstep(1.5,6.0,margin))
	var max_forward := dry_max * rain_factor * condition_factor * _surface_factor
	if not active:
		speed = 0.0
	elif brake_input > 0.0:
		if not _braking and absf(speed) >= float(v.hard_brake_threshold):
			hard_brake.emit(absf(speed) / dry_max)
		speed = move_toward(speed, 0.0, float(v.brake) * brake_mult * brake_input * delta)
	elif gas > 0.0 and GameState.fuel > 0.0:
		speed = move_toward(speed, max_forward, float(v.accel) * engine_mult * gas * delta)
	elif reverse_input > 0.0 and GameState.fuel > 0.0:
		speed = move_toward(speed, -float(v.reverse_speed), float(v.accel) * engine_mult * reverse_input * delta)
	else:
		speed = move_toward(speed, 0.0, float(v.drag) * delta)
	_braking = brake_input > 0.0
	var speed_ratio := clampf(absf(speed) / dry_max, 0.0, 1.0)
	var turn_scale := minf(absf(speed) / 1.5, 1.0)
	# Low-speed steering remains useful even if a wall cancels movement each tick.
	if active and brake_input == 0.0 and GameState.fuel > 0.0 and (gas > 0.0 or reverse_input > 0.0):
		turn_scale = maxf(turn_scale, float(v.low_speed_turn_scale))
	var direction_sign := signf(speed)
	if is_zero_approx(speed) and brake_input == 0.0 and GameState.fuel > 0.0:
		direction_sign = signf(gas - reverse_input)
	rotation.y -= steer * float(v.turn_rate) * tire_mult * lerpf(1.0, 0.52, speed_ratio) * turn_scale * direction_sign * delta
	visual.rotation.z = lerp_angle(visual.rotation.z, -steer * deg_to_rad(float(v.lean_degrees)) * speed_ratio, minf(delta * 8.0, 1.0))
	var direction := -transform.basis.z
	velocity.x = direction.x * speed
	velocity.z = direction.z * speed
	velocity.y = 0.0 if is_on_floor() else velocity.y - float(v.gravity) * delta
	var before := velocity
	var start := position
	move_and_slide()
	_impact_cooldown = maxf(0.0, _impact_cooldown - delta)
	_collision_cooldown = maxf(0.0, _collision_cooldown - delta)
	for id in _contact_ages.keys():
		_contact_ages[id] = float(_contact_ages[id]) + delta
		if float(_contact_ages[id]) >= float(Config.ROAD_BALANCE.contact_release_seconds):
			_contact_ages.erase(id)
	for i in get_slide_collision_count():
		var col := get_slide_collision(i)
		var normal := col.get_normal()
		if absf(normal.y) > 0.5: continue
		var impact := maxf(0.0, -before.dot(normal))
		var collider := col.get_collider()
		var is_ai := collider is AnimatableBody3D and String(collider.name).contains("_AI_")
		var id := col.get_collider_id()
		var already_reported := _contact_ages.has(id)
		if already_reported:
			_contact_ages[id] = 0.0
		if active and impact >= 2.2 and not already_reported and _collision_cooldown <= 0.0:
			_contact_ages[id] = 0.0
			collision_impact.emit(impact, collider, is_ai)
			_collision_cooldown = 0.9
		if active and impact >= float(v.impact_threshold) and _impact_cooldown <= 0.0:
			strong_impact.emit(impact / float(v.impact_threshold))
			_impact_cooldown = 0.7
		var horizontal := Vector3(velocity.x, 0, velocity.z)
		speed = signf(speed) * minf(absf(speed), horizontal.length())
	# Failsafe: rào biên đã có collider, kẹp thêm để không bao giờ lọt ra ngoài vùng chơi (không đổi tốc độ).
	var lim := play_limit if play_limit > 0.0 else Config.world_limit()
	position.x = clampf(position.x, -lim, lim)
	position.z = clampf(position.z, -lim, lim)
	if active:
		var distance := Vector2(position.x - start.x, position.z - start.z).length()
		var unit_burn := .000035 if Config.active_road_graph != null else float(v.fuel_burn_rate)
		var burn := unit_burn * float(vehicle_spec.fuel) * float(Config.job_value(GameState.job, "fuel_mult", 1.0))
		if GameState.bike_is_worn():
			burn *= float(Config.SERVICES.repair.worn_fuel_mult)
		GameState.fuel = maxf(0.0, GameState.fuel - distance * burn)
		_wear_km_accum += distance / (1000.0 if Config.active_road_graph != null else float(Config.CITY.world_meters_per_km))
		if _wear_km_accum >= 0.05:
			GameState.apply_distance_wear(_wear_km_accum)
			_wear_km_accum = 0.0
		GameState.bike_pose = [position.x, position.z, rotation.y]

	_animate_visuals(delta, gas, brake_input, steer, speed_ratio)

func _animate_visuals(delta: float, gas: float, brake_input: float, steer: float, speed_ratio: float) -> void:
	if is_instance_valid(_visual_bike):_visual_bike.animate(delta,speed,steer,_jolt,brake_input)
	_anim_time += delta * (1.0 + speed_ratio * 2.2)
	_jolt = move_toward(_jolt, 0.0, delta * 3.4)
	_interact_wave = move_toward(_interact_wave, 0.0, delta * 2.5)
	var blend := minf(delta * 10.0, 1.0)

	# Quay bánh xe & bẻ lái cổ phốt / ghi đông.
	_wheel_spin = wrapf(_wheel_spin - (speed * delta) / 0.36, -TAU, TAU)
	var target_steer_yaw := -steer * 0.42
	if front_wheel != null:
		front_wheel.rotation.y = lerp_angle(front_wheel.rotation.y, target_steer_yaw, blend)
		front_wheel.rotation.x = _wheel_spin
	if rear_wheel != null:
		rear_wheel.rotation.x = _wheel_spin
	if steering_pivot != null:
		steering_pivot.rotation.y = lerp_angle(steering_pivot.rotation.y, target_steer_yaw, blend)

	# Nhún giảm xóc thân xe + chúi mũi nhẹ khi phanh gấp + đèn phanh sáng đỏ.
	var hard_braking := brake_input * clampf(absf(speed) / 6.0, 0.0, 1.0)
	_brake_dive = lerpf(_brake_dive, hard_braking, minf(delta * 12.0, 1.0))
	var target_pitch := -0.085 * _brake_dive + 0.032 * gas * (1.0 - _brake_dive)
	visual.rotation.x = lerp_angle(visual.rotation.x, target_pitch - sin(_jolt * 14.0) * _jolt * 0.07, blend)
	visual.position.y = lerpf(visual.position.y, -0.035 * _brake_dive - absf(sin(_jolt * 12.0)) * _jolt * 0.025, blend)
	if taillight_mesh != null and taillight_mesh.mesh != null:
		var tail_mat := taillight_mesh.get_active_material(0) as StandardMaterial3D
		if tail_mat != null:
			tail_mat.albedo_color = Color(1.0, 0.24, 0.20) if brake_input > 0.05 else Color(0.68, 0.12, 0.12)

	# Khói pô nhẹ khi máy mòn (<40%), tối màu hơn khi <15% (0 draw call khi xe khỏe).
	if _smoke_fx != null:
		var eng_cond := GameState.part_condition("engine")
		var show_smoke := eng_cond < 40.0
		_smoke_fx.visible = show_smoke
		if show_smoke:
			var heavy := eng_cond < 15.0
			if _smoke_mat != null:
				_smoke_mat.albedo_color = Color(0.32, 0.34, 0.38, 0.56) if heavy else Color(0.62, 0.64, 0.68, 0.40)
			for idx in _smoke_puffs.size():
				var phase := fposmod(_anim_time * (1.6 if heavy else 1.1) + float(idx) * 0.33, 1.0)
				var p := _smoke_puffs[idx]
				p.position = Vector3(sin(phase * TAU + float(idx)) * 0.05, phase * 0.48, phase * (0.65 + speed_ratio * 0.5))
				var sc := lerpf(0.55, 1.35 if heavy else 1.05, phase)
				p.scale = Vector3.ONE * sc

	# Rung nhẹ thùng hàng giữ nhiệt khi qua ổ gà / phanh gấp (lắc hơn khi thùng mòn <40%).
	if cargo_mesh != null:
		var has_delivery := str(GameState.order.get("stage", "")) == "delivery"
		var box_worn := GameState.part_condition("cargo_box") < 40.0
		var road_hum := sin(_anim_time * 9.0) * (0.015 if box_worn else 0.008) * speed_ratio
		var shock_bob := absf(sin(_jolt * 18.0)) * _jolt * 0.09
		var worn_tilt := (0.055 if box_worn else 0.0)
		cargo_mesh.position.y = 1.05 + road_hum + shock_bob
		cargo_mesh.rotation.z = sin(_jolt * 16.0) * _jolt * 0.14 + worn_tilt
		cargo_mesh.scale = Vector3.ONE * (1.04 if has_delivery else 0.98)

	# Hoạt ảnh nhân vật shipper: thở nhịp idle, chống chân trái khi dừng, cúi người & nghiêng đầu khi ôm cua, gật chào khi nhận/giao.
	var stopped := 1.0 if absf(speed) < 0.45 else 0.0
	var breath := sin(_anim_time * 2.5) * 0.015 * (0.4 + 0.6 * stopped)
	var wave_nod := sin(_interact_wave * PI)
	if rider_mesh != null:
		var lean_fwd := -0.15 * speed_ratio - 0.18 * wave_nod
		rider_mesh.position.y = lerpf(rider_mesh.position.y, 1.25 + breath, blend)
		rider_mesh.position.x = lerpf(rider_mesh.position.x, steer * 0.05 * speed_ratio, blend)
		rider_mesh.rotation.x = lerp_angle(rider_mesh.rotation.x, lean_fwd, blend)
		rider_mesh.rotation.y = lerp_angle(rider_mesh.rotation.y, -steer * 0.14, blend)
	if left_arm != null and right_arm != null:
		left_arm.rotation.x = lerp_angle(left_arm.rotation.x, 0.88 + steer * 0.18, blend)
		right_arm.rotation.x = lerp_angle(right_arm.rotation.x, 0.88 - steer * 0.18 + wave_nod * 0.65, blend)
	if left_leg != null:
		# Chống chân trái xuống mặt đường khi xe dừng hẳn, co lên gác chân khi chạy.
		var leg_y := -0.65 if stopped > 0.5 else -0.56
		var leg_x := -0.30 if stopped > 0.5 else -0.24
		var leg_rot_z := 0.22 if stopped > 0.5 else 0.0
		left_leg.position.y = lerpf(left_leg.position.y, leg_y, blend)
		left_leg.position.x = lerpf(left_leg.position.x, leg_x, blend)
		left_leg.rotation.z = lerp_angle(left_leg.rotation.z, leg_rot_z, blend)
	if helmet_mesh != null:
		var idle_look := sin(_anim_time * 1.15) * 0.14 * stopped
		helmet_mesh.position.y = lerpf(helmet_mesh.position.y, 1.78 + breath * 1.1 - 0.04 * speed_ratio, blend)
		helmet_mesh.position.z = lerpf(helmet_mesh.position.z, -0.16 - 0.06 * speed_ratio, blend)
		helmet_mesh.rotation.y = lerp_angle(helmet_mesh.rotation.y, -steer * 0.24 + idle_look, blend)
		helmet_mesh.rotation.x = lerp_angle(helmet_mesh.rotation.x, -0.22 * wave_nod + 0.06 * speed_ratio, blend)
		# Giữ tầm mắt hơi cân bằng với mặt đường khi xe nghiêng.
		helmet_mesh.rotation.z = lerp_angle(helmet_mesh.rotation.z, -visual.rotation.z * 0.35, blend)
