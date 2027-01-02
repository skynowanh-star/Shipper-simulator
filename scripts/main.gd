extends Node3D
const BoundaryHint:=preload("res://scripts/boundary_hint.gd")
const RoadSurfaceFeedback:=preload("res://scripts/road_surface_feedback.gd")
const AvenueReflection:=preload("res://scripts/avenue_reflection.gd")
const AvenueStreetLife:=preload("res://scripts/avenue_street_life.gd")
const AvenueDogs:=preload("res://scripts/avenue_dogs.gd")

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
@onready var traffic = $Traffic
@onready var services = $Services

const CityScript := preload("res://scripts/city.gd")
const TrafficScript := preload("res://scripts/traffic.gd")
const GraphTrafficScript := preload("res://scripts/graph_traffic.gd")
const VehicleAudioScript := preload("res://scripts/vehicle_audio.gd")
var graph_traffic: Node3D

var _was_raining := false
var _was_night_lights := false
var _in_room_view := false
var _pulse_time := 0.0
var _rain_layer_a: Node3D
var _rain_layer_b: Node3D
var _marker_base_color := Color("#ccfbf1")
var _marker_beam_alpha := 0.56
var _startup_build_in_progress:=false
var _startup_map_loading:=false
var _last_startup_progress:=-1.0
var _edge_cooldown := 0.0
var _orientation_retry_timer := 0.0
var _orientation_retries := 0
var _camera_yaw := 0.0
var _camera_touch := -1
var _camera_mouse := false
var _camera_hold := 0.0
var _road_feel:=RoadSurfaceFeedback.new()
var _road_feel_ready:=false
var _road_feel_attempted:=false
var _road_feel_tracking:=false
var _road_feel_prev:=Vector3.ZERO
var _road_jolt_strength:=0.0
var _road_jolt_time:=0.0
var _avenue_reflection:Node3D
var _avenue_reflection_timer:=0.0
const FootScript:=preload("res://scripts/on_foot.gd")
var foot_actor:CharacterBody3D
var _foot_active:=false

func is_on_foot()->bool:return _foot_active
func camera_is_first()->bool:return int(GameSettings.values.get("camera_view",3))==1
func active_actor()->CharacterBody3D:return foot_actor if _foot_active and is_instance_valid(foot_actor) else player
func toggle_camera()->void:
	GameSettings.set_preference("camera_view",3 if camera_is_first() else 1)
	GameSettings.save_preferences()
	_snap_camera()
	_sync_avatar_view()
func _sync_avatar_view()->void:
	if is_instance_valid(foot_actor):foot_actor.set_first_person(camera_is_first())
	if is_instance_valid(player):
		var adapter=player.get_node_or_null("Visual/VisualBikeAdapter")
		if adapter!=null:adapter.set_rider_view(not _foot_active,camera_is_first() and not _foot_active)

func _foot_clear_position()->Variant:
	var q:=PhysicsShapeQueryParameters3D.new()
	var shape:=CapsuleShape3D.new()
	shape.radius=.28
	shape.height=1.75
	q.shape=shape
	if is_instance_valid(foot_actor):q.exclude=[foot_actor.get_rid()]
	for distance in [2.8,3.4,4.2,2.0]:
		for offset in [Vector3.BACK,Vector3.RIGHT,Vector3.LEFT,Vector3.FORWARD,Vector3(1,0,1).normalized(),Vector3(-1,0,1).normalized()]:
			var p:Vector3=player.position+player.transform.basis*offset*float(distance)
			p.y=.03
			var extent:=_camera_extent()
			if absf(p.x)>extent-2.0 or absf(p.z)>extent-2.0:continue
			q.transform=Transform3D(Basis.IDENTITY,p+Vector3.UP*.875)
			if not get_world_3d().direct_space_state.intersect_shape(q,5).is_empty():continue
			var ray:=PhysicsRayQueryParameters3D.create(p+Vector3.UP*.9,player.position+Vector3.UP*.9)
			var excluded:Array[RID]=[player.get_rid()]
			if is_instance_valid(foot_actor):excluded.append(foot_actor.get_rid())
			ray.exclude=excluded
			if get_world_3d().direct_space_state.intersect_ray(ray).is_empty():return p
	return null

func begin_walk_to_bike()->bool:
	if not GameState.running or GameState.phase not in ["morning","work"] or _foot_active or absf(player.speed)>.8:return false
	if not is_instance_valid(foot_actor):
		foot_actor=FootScript.new()
		foot_actor.name="MainShipper"
		add_child(foot_actor)
		foot_actor.touch_controls=hud.touch_controls
	var start:Variant=_foot_clear_position()
	if start==null:
		hud.show_message("Hãy đỗ xe chỗ trống trước khi xuống.")
		return false
	foot_actor.position=start
	var d:Vector3=player.position-foot_actor.position
	foot_actor.rotation.y=atan2(-d.x,-d.z)
	_foot_active=true
	player.speed=0.0
	player.velocity=Vector3.ZERO
	player.set_physics_process(false)
	foot_actor.set_enabled(true)
	hud.minimap_ctrl.set("player",foot_actor)
	hud.touch_controls.release_all()
	hud.touch_controls.set_enabled(true)
	_sync_avatar_view()
	_snap_camera()
	hud._refresh()
	return true

func can_mount()->bool:
	return _foot_active and is_instance_valid(foot_actor) and foot_actor.global_position.distance_to(player.global_position)<=2.0

func _end_walk()->void:
	_foot_active=false
	if is_instance_valid(foot_actor):foot_actor.set_enabled(false)
	player.set_physics_process(true)
	hud.minimap_ctrl.set("player",player)
	hud.touch_controls.release_all()
	_sync_avatar_view()

func toggle_mount()->void:
	if not GameState.running or GameState.phase not in ["morning","work"]:return
	if not _foot_active:
		begin_walk_to_bike()
		return
	if not can_mount():
		hud.show_message("Đi lại gần xe để lên xe.")
		return
	_end_walk()
	if GameState.phase=="morning":
		if GameState.start_shift_now() and GameState.order.is_empty():orders.generate_offer()
	_snap_camera()
	hud._refresh()

func at_order_door(index:int)->bool:
	if index<0:return false
	if not _foot_active:return Config.is_at_delivery_stop(index,player.position)
	if not city.has_method("delivery_spoken") or not city.delivery_people.has(index):return false
	var npc:Node3D=city.delivery_people[index]
	if foot_actor.global_position.distance_to(npc.global_position)>=1.65 or player.global_position.distance_to(Config.stop_position(index))>=15.0:return false
	# A courier on foot must have parked at the door or on a legal shoulder.
	if not Config.is_at_delivery_stop(index,player.position):
		var road:Dictionary=Config.active_road_graph.nearest_edge(player.position)
		if road.is_empty() or float(road.distance)<float(road.edge.width_m)*.5+.35:return false
	var query:=PhysicsRayQueryParameters3D.create(foot_actor.global_position+Vector3.UP*.85,npc.global_position+Vector3.UP*.85)
	var excluded:Array[RID]=[foot_actor.get_rid(),player.get_rid()]
	var body:=npc.get_node_or_null("DeliveryPersonCollision") as StaticBody3D
	if body!=null:excluded.append(body.get_rid())
	query.exclude=excluded
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


static func preferred_landscape_orientation(os_name: String = OS.get_name()) -> DisplayServer.ScreenOrientation:
	# On iPhone, Godot maps SCREEN_REVERSE_LANDSCAPE to UIInterfaceOrientationLandscapeRight
	# (Dynamic Island on left), matching both natural left-cutout grip and LiveContainer's Landscape lock.
	return DisplayServer.SCREEN_REVERSE_LANDSCAPE if os_name == "iOS" else DisplayServer.SCREEN_LANDSCAPE

static func compute_impact_score(impact_speed: float, is_ai_vehicle: bool) -> float:
	if impact_speed <= 0.0:
		return 0.0
	var max_v := maxf(4.0, float(Config.VEHICLE.max_speed))
	var base := clampf((impact_speed - 1.5) / (max_v - 1.5) * 85.0, 1.0, 95.0)
	return clampf(base + (15.0 if is_ai_vehicle else 0.0), 1.0, 100.0)

func _enter_tree() -> void:
	# Project setting is applied by the native app before splash; don't repeatedly recreate
	# the surface after startup when orientation is already correct.
	if _boot_gate()==null:_enforce_landscape()

func _boot_gate()->Node:
	return get_tree().root.get_node_or_null("StartupGate")

func _enforce_landscape(retry_portrait: bool = false) -> void:
	if OS.has_feature("mobile"):
		var target := preferred_landscape_orientation()
		if DisplayServer.screen_get_orientation() != target or retry_portrait:
			DisplayServer.screen_set_orientation(target)

func _update_mobile_orientation(delta: float) -> void:
	if _boot_gate()!=null or not OS.has_feature("mobile"):
		return
	var window_size := get_window().size
	var landscape := window_size.x > window_size.y and window_size.y > 0
	if landscape:
		_orientation_retry_timer = 0.0
		_orientation_retries = 0
	elif _orientation_retries < 3:
		_orientation_retry_timer += delta
		# One retry per second only when the host is actually portrait; not per rendered frame.
		if _orientation_retry_timer >= 1.0:
			_orientation_retry_timer = 0.0
			_orientation_retries += 1
			_enforce_landscape(true)

func _ready() -> void:
	if _boot_gate()!=null:
		# Never render a half-built city behind an opaque loading screen.
		# Show the completed world for a few warm-up frames before dismissing it.
		visible=false
		hud.visible=false
	_build_rain_layers()
	orders.target_changed.connect(_update_target)
	orders.message_received.connect(hud.show_message)
	player.hard_brake.connect(orders.cargo_shock)
	player.collision_impact.connect(_on_collision_impact)
	GameState.day_started.connect(player.restore_pose)
	GameState.phase_changed.connect(_on_phase_changed)
	hud.configure(player, orders)
	preload("res://scripts/career_phone.gd").new().configure(hud, player, orders)
	GameSettings.changed.connect(_apply_visual_preferences)
	var audio := VehicleAudioScript.new()
	audio.name = "VehicleAudio"
	add_child(audio)
	audio.configure(player)
	hud.touch_controls.interact_requested.connect(_interact)
	hud.pause_overlay.closed.connect(func():
		_camera_touch = -1
		_camera_mouse = false
		_camera_hold = 0.0)
	_apply_zone_contract()
	_update_target(orders.target_index())
	_apply_profile()
	_sync_environment(true)
	_snap_camera()
	_update_3d_labels()
	if bool(ProjectSettings.get_setting("shipper/qa/osm_city_default", false)):
		_startup_build_in_progress=_boot_gate()!=null
		_maybe_start_osm_qa.call_deferred()
	elif _boot_gate()!=null:
		visible=true
		hud.visible=true
		_boot_gate().main_ready()

func _maybe_start_osm_qa() -> void:
	if get_tree().current_scene == self:
		_start_osm_qa()

## The pilot uses a separate QA save filename; resume that map's saved pose
## and active order instead of resetting progress each app start.
func _start_osm_qa() -> void:
	var saved_pose: Array = GameState.bike_pose.duplicate()
	var gate:=_boot_gate()
	var ok:=false
	if gate!=null:
		ok=await _load_osm_startup()
	else:
		ok=load_zone("osm_city", true)
	if not ok:
		hud.show_message("Không mở được bản đồ.")
		if gate!=null:gate.map_failed()
		return
	if GameState.has_character():
		GameState.bike_pose = saved_pose
		player.restore_pose()
	else:
		GameState.bike_pose = Config.default_bike_pose()
		player.restore_pose()
	await get_tree().physics_frame
	await get_tree().physics_frame
	var q := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.05,1.20,2.15)
	q.shape = box
	q.transform = Transform3D(player.global_transform.basis,player.position + Vector3.UP*0.65)
	q.exclude = [player.get_rid()]
	# Expanded districts can enclose a legacy saved pose inside a newly
	# restricted lot even when it does not intersect a visible wall shell.
	var blocked:=false
	if Config.active_road_graph!=null and Config.active_road_graph.has_method("district_blocked"):
		blocked=bool(Config.active_road_graph.district_blocked(player.position,.6))
	if blocked or not get_world_3d().direct_space_state.intersect_shape(q,8).is_empty():
		GameState.bike_pose = Config.default_bike_pose()
		player.restore_pose()
	_snap_camera()
	_sync_environment(true)
	_update_target(orders.target_index())
	_startup_build_in_progress=false
	if gate!=null:
		gate.update_map_progress("Đang chuẩn bị hình ảnh cuối cùng…")
		visible=true
		hud.visible=true
		await get_tree().process_frame
		await get_tree().process_frame
		gate.main_ready()

## Startup load is asynchronous only via the real boot gate. Legacy direct
## scene/test callers preserve the synchronous load_zone contract.
func _load_osm_startup()->bool:
	var gate:=_boot_gate()
	var scene_path:=str(Config.ZONES["osm_city"].scene)
	gate.update_map_progress("Đang đọc bản đồ…",0.0)
	if ResourceLoader.load_threaded_request(scene_path,"PackedScene",true)!=OK:
		return false
	while true:
		var load_progress:Array=[]
		var status:=ResourceLoader.load_threaded_get_status(scene_path,load_progress)
		if status==ResourceLoader.THREAD_LOAD_LOADED:break
		if status in [ResourceLoader.THREAD_LOAD_FAILED,ResourceLoader.THREAD_LOAD_INVALID_RESOURCE]:return false
		if not load_progress.is_empty():gate.update_map_progress("Đang đọc bản đồ…",float(load_progress[0]))
		await get_tree().process_frame
	var packed:=ResourceLoader.load_threaded_get(scene_path) as PackedScene
	if packed==null or not Config.activate_osm_city():return false
	var next_zone:=packed.instantiate() as Node3D
	if next_zone==null:return false
	next_zone.set("defer_startup_build",true)
	# Disable the bike until all collision shapes and door bays exist.
	player.set_physics_process(false)
	_attach_zone(next_zone)
	gate.update_map_progress("Đang chuẩn bị khu phố…",0.0)
	_startup_map_loading=true
	await city.build_startup_async()
	_startup_map_loading=false
	if not bool(city.get("startup_ready")):return false
	_finish_zone()
	player.set_physics_process(true)
	return true

func _apply_zone_contract() -> void:
	var ext := float(city.get_extent()) if city != null and city.has_method("get_extent") else Config.world_extent()
	player.play_limit = maxf(8.0, ext - float(Config.BOUNDS.margin))

## Chuyển Zone runtime (city / rural / mountain) mà giữ nguyên Player, OrderManager và HUD.
func load_zone(zone_id: String, restoring_qa: bool = false) -> bool:
	if not Config.ZONES.has(zone_id):
		return false
	var packed := load(str(Config.ZONES[zone_id].scene)) as PackedScene
	if packed == null:
		return false
	if zone_id == "osm_city":
		if (GameState.has_active_order() and not restoring_qa) or not Config.activate_osm_city():
			return false
	else:
		if Config.active_road_graph != null and GameState.has_active_order():
			return false
		Config.deactivate_osm_city()
	var next_zone := packed.instantiate() as Node3D
	if next_zone == null:
		return false
	_attach_zone(next_zone)
	_finish_zone()
	return true

func _attach_zone(next_zone:Node3D)->void:
	var idx := city.get_index() if is_instance_valid(city) else 2
	if is_instance_valid(city):
		remove_child(city)
		city.queue_free()
	next_zone.name = "City"
	add_child(next_zone)
	move_child(next_zone, idx)
	city = next_zone

func _finish_zone()->void:
	if is_instance_valid(graph_traffic):
		remove_child(graph_traffic)
		graph_traffic.queue_free()
		graph_traffic = null
	if Config.active_road_graph != null:
		# Decorative lot collision is also respected by the separate traffic graph.
		Config.active_road_graph.fictional_lot_centers = city.graph.fictional_lot_centers.duplicate()
		Config.active_road_graph.real_infill_rects = city.graph.real_infill_rects.duplicate(true)
		Config.active_road_graph.context_infill_rects = city.graph.context_infill_rects.duplicate(true)
		graph_traffic = GraphTrafficScript.new()
		graph_traffic.name = "GraphTraffic"
		add_child(graph_traffic)
		graph_traffic.configure(Config.active_road_graph,player)
		var street_life:=AvenueStreetLife.new()
		street_life.name="AvenueStreetLife"
		city.add_child(street_life)
		street_life.build(Config.active_road_graph)
		street_life.add_signal_vendors(graph_traffic)
		var dogs:=AvenueDogs.new()
		dogs.name="AvenueDogs"
		city.add_child(dogs)
		dogs.build(player)
		dogs.bitten.connect(func(): GameState.handle_dog_bite())
	services.refresh_layout()
	_apply_zone_contract()
	if city.has_method("get_spawn"):
		var sp: Transform3D = city.get_spawn()
		player.global_transform = Transform3D(sp.basis, Vector3(sp.origin.x, 0.05, sp.origin.z))
		player.speed = 0.0
		player.velocity = Vector3.ZERO
	_sync_environment(true)
	_snap_camera()
	_update_3d_labels()

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT]:
		_camera_touch = -1
		_camera_mouse = false
		_camera_hold = 0.0
	if what in [NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_WM_WINDOW_FOCUS_IN]:
		if is_inside_tree() and _boot_gate()==null:_enforce_landscape()
		_orientation_retry_timer = 0.0
		_orientation_retries = 0

func _on_collision_impact(impact_speed: float, _collider: Object, is_ai_vehicle: bool) -> void:
	var score := compute_impact_score(impact_speed, is_ai_vehicle)
	var witnessed: bool = traffic != null and bool(traffic.visible) and TrafficScript.police_witness(player.global_position, GameState.traffic_warnings)
	if is_instance_valid(graph_traffic):
		witnessed=graph_traffic.police_witness_at(player.global_position)
	GameState.handle_collision(score, is_ai_vehicle, witnessed)

func _check_boundary(delta: float) -> void:
	_edge_cooldown = maxf(0.0, _edge_cooldown - delta)
	if _edge_cooldown > 0.0 or not (GameState.running and GameState.phase == "work"):
		return
	var extent := float(city.get_extent()) if city != null and city.has_method("get_extent") else Config.world_extent()
	var bounds:=Rect2(-extent,-extent,extent*2.0,extent*2.0)
	if Config.active_road_graph!=null:
		bounds=Config.active_road_graph.bounds
	var actor:=active_actor()
	if not is_instance_valid(actor):return
	var pos:=Vector2(actor.position.x,actor.position.z)
	var vel:=Vector2(actor.velocity.x,actor.velocity.z)
	if BoundaryHint.approaching(bounds,pos,vel,float(Config.BOUNDS.warn_distance)):
		_edge_cooldown = float(Config.BOUNDS.warn_cooldown)
		hud.show_message("⚠ Sắp hết vùng chơi — đi chậm, theo đường và GPS.")

func _build_rain_layers() -> void:
	var drop_mat := StandardMaterial3D.new()
	drop_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	drop_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	drop_mat.albedo_color = Color(0.76, 0.84, 0.91, 0.28)
	var drop_mesh := BoxMesh.new()
	drop_mesh.size = Vector3(0.010, 0.42, 0.010)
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
		var varied_tilt := tilt.scaled_local(Vector3(1.0, rng.randf_range(.55, 1.45), 1.0))
		mm.set_instance_transform(i, Transform3D(varied_tilt, p))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = drop_mesh.material
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(mmi)
	return holder

func _on_phase_changed(_phase: String) -> void:
	if _foot_active and _phase not in ["morning","work"]:_end_walk()
	_apply_profile()
	_sync_environment(false)
	var want_room := GameState.running and GameState.phase == "room"
	if want_room != _in_room_view:
		_in_room_view = want_room
		_snap_camera()
	_update_3d_labels()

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
		var stop_name := Config.stop_name(index) if is_pickup else Config.order_destination_label(GameState.order)
		marker_label.text = "%s\n%s" % ["QUÁN NHẬN" if is_pickup else "ĐIỂM GIAO", stop_name]
		_marker_beam_alpha = 0.56
		var tint := Color(1.0, 0.72, 0.18, _marker_beam_alpha) if is_pickup else Color(0.12, 0.86, 0.76, _marker_beam_alpha)
		var ring_tint := Color(1.0, 0.80, 0.25, 0.86) if is_pickup else Color(0.20, 0.94, 0.82, 0.86)
		_marker_base_color = Color("#fff3c4") if is_pickup else Color("#ccfbf1")
		marker_label.modulate = _marker_base_color
		marker_label.outline_modulate = Color("#102027")
		var beam_mat := marker_beam.get_active_material(0) as StandardMaterial3D
		if beam_mat != null:
			beam_mat.albedo_color = tint
		var ring_mat := marker_ring.get_active_material(0) as StandardMaterial3D
		if ring_mat != null:
			ring_mat.albedo_color = ring_tint
	_update_3d_labels()
	if player.has_method("trigger_interact_anim") and GameState.running and GameState.phase == "work":
		player.trigger_interact_anim()

func _update_3d_labels() -> void:
	var in_room := GameState.running and GameState.phase == "room"
	if in_room:
		return
	var active_idx: int = orders.target_index() if marker.visible else -1
	if city != null and city.has_method("update_stop_labels"):
		city.update_stop_labels(active_actor().global_position, camera.global_position, active_idx)
	if marker.visible:
		var lod := CityScript.compute_label_lod(marker.global_position, marker_label.global_position, player.global_position, camera.global_position, true)
		marker_label.visible = bool(lod["visible"])
		if marker_label.visible:
			marker_label.scale = Vector3.ONE * float(lod["scale"])
			var a := float(lod["alpha"])
			marker_label.modulate = Color(_marker_base_color.r, _marker_base_color.g, _marker_base_color.b, a)
			marker_label.outline_modulate = Color(0.06, 0.13, 0.16, a)
		var viewer:=active_actor()
		var bike_dist := Vector2(marker.global_position.x - viewer.global_position.x, marker.global_position.z - viewer.global_position.z).length()
		# A navigation beam is helpful at a distance, but should not cover
		# the rider, customer or shop when actually parked at the destination.
		marker_beam.visible=bike_dist>12.0
		if bike_dist<5.0:marker_label.visible=false
		var beam_mat := marker_beam.get_active_material(0) as StandardMaterial3D
		if beam_mat != null:
			var near_beam := clampf((bike_dist - 2.5) / 8.0, 0.32, 1.0)
			beam_mat.albedo_color.a = _marker_beam_alpha * near_beam

var _city_sky: Sky
var _city_sky_material: ProceduralSkyMaterial
var _city_solar_bucket := -1

func _apply_visual_v3_sky(in_city: bool, rainy: bool, evening: bool) -> void:
	var env: Environment = $WorldEnvironment.environment
	if not in_city:
		env.background_mode = Environment.BG_COLOR
		return
	if _city_sky == null:
		_city_sky_material = ProceduralSkyMaterial.new()
		_city_sky_material.sky_curve = .21
		_city_sky_material.ground_curve = .16
		_city_sky_material.sun_angle_max = 12.0
		_city_sky = Sky.new()
		_city_sky.sky_material = _city_sky_material
		_city_sky.radiance_size = Sky.RADIANCE_SIZE_64
		_city_sky.process_mode = Sky.PROCESS_MODE_QUALITY
		env.sky = _city_sky
	env.background_mode = Environment.BG_SKY
	_city_sky_material.sky_top_color = Color("#7c9ab2") if rainy else Color("#425e81") if evening else Color("#326ea7")
	_city_sky_material.sky_horizon_color = Color("#adb8bb") if rainy else Color("#e4b797") if evening else Color("#accce2")
	_city_sky_material.ground_bottom_color = Color("#565a58")
	_city_sky_material.ground_horizon_color = _city_sky_material.sky_horizon_color

func _sync_environment(force: bool) -> void:
	var in_room := GameState.running and GameState.phase == "room"
	var zone_traffic := bool(city.has_traffic()) if city != null and city.has_method("has_traffic") else true
	# Short-distance sun shadows & light haze for the OSM pilot, no Forward+ effects.
	var visual_city_v2 := Config.active_road_graph != null and not in_room
	GameSettings.apply_city_quality($Sun, $WorldEnvironment.environment, visual_city_v2)
	$WorldEnvironment.environment.fog_density = 0.0032
	$WorldEnvironment.environment.fog_light_color = Color("#aabdcf")
	room.visible = in_room
	traffic.visible = not in_room and zone_traffic
	if is_instance_valid(graph_traffic):
		graph_traffic.visible = not in_room and Config.active_road_graph != null
	services.visible = not in_room and (zone_traffic or Config.active_road_graph != null)
	city.visible = not in_room
	player.visible = not in_room
	if in_room:
		_apply_visual_v3_sky(false, false, false)
		rain_fx.visible = false
		$Sun.light_energy = 0.18
		$WorldEnvironment.environment.background_color = Color("#121e2b")
		$WorldEnvironment.environment.ambient_light_energy = 0.48
		return
	if force or GameState.rain != _was_raining or not city.visible:
		_was_raining = GameState.rain
	var tod := Config.time_of_day_profile(GameState.minute)
	var night_lights := GameState.running and (bool(tod.lights_on) or GameState.phase == "summary")
	_was_night_lights = night_lights
	rain_fx.visible = _was_raining and GameState.running
	if city.has_method("set_rain_wetness"):
		city.set_rain_wetness(_was_raining)
	if city.has_method("set_night_lights"):
		city.set_night_lights(night_lights)
	if player.has_method("set_headlight_enabled"):
		player.set_headlight_enabled(night_lights)
	if traffic != null and traffic.has_method("apply_time_of_day"):
		traffic.apply_time_of_day(GameState.minute)
	var is_evening := GameState.running and (GameState.phase == "summary" or night_lights)
	_apply_visual_v3_sky(visual_city_v2, _was_raining, is_evening)
	if is_evening:
		$Sun.light_energy = 0.60 if GameState.phase == "summary" else 0.70
		$Sun.light_color = Color("#ffcb94") if GameState.phase == "summary" else Color("#ffd5a6")
		$WorldEnvironment.environment.background_color = Color("#4a5d78") if GameState.phase == "summary" else Color("#c99882")
		$WorldEnvironment.environment.ambient_light_energy = 0.38 if GameState.phase == "summary" else 0.48
	else:
		$Sun.light_energy = 0.65 if _was_raining else 0.94
		$Sun.light_color = Color("#dce6f2") if _was_raining else Color("#fff8e8")
		$WorldEnvironment.environment.background_color = Color("#748899") if _was_raining else Color("#9ec8dc")
		$WorldEnvironment.environment.ambient_light_energy = 0.48 if _was_raining else 0.53

	var env: Environment = $WorldEnvironment.environment
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC if visual_city_v2 else Environment.TONE_MAPPER_LINEAR
	env.tonemap_exposure = .98 if visual_city_v2 else 1.0
	env.ambient_light_color = Color("#d2e2f5") if visual_city_v2 else Color(.88,.92,.98)
	$Sun.rotation = Vector3(-.9,-.5,0)
	if visual_city_v2:
		_city_solar_bucket = floori(GameState.minute / 5.)
		# Keep clear-day visibility crisp. Maintain damp haze for real rain.
		# Only one directional shadow pass; no Mobile-incompatible screen effects.
		var sun_profile := _daylight_profile(GameState.minute, _was_raining, is_evening)
		$Sun.rotation = sun_profile.rotation
		$Sun.light_color = sun_profile.color
		$Sun.light_energy = sun_profile.energy
		env.ambient_light_energy = sun_profile.ambient
		env.fog_light_color = Color("#505470") if is_evening else Color("#a9cadf")
		env.fog_density = .0045 if _was_raining else (.0015 if is_evening else .0008)
		if is_evening:
			_city_sky_material.sky_top_color = Color("#182347")
			_city_sky_material.sky_horizon_color = Color("#855f76") if _was_raining else Color("#ffab72")
			_city_sky_material.ground_horizon_color = _city_sky_material.sky_horizon_color


# A tropical day changes shadows as a shift progresses. This analytic
# approximation is artistic, not astronomical; axes follow the fictional map.
static func _daylight_profile(minute:float,rainy:bool,evening:bool)->Dictionary:
	var daylight:=clampf((minute-390.)/720.,0.,1.)
	var height:=.28+1.10*sin(daylight*PI)
	var azimuth:=1.9-2.7*daylight
	var warm:=1.-smoothstep(.30,.72,height)
	var sun_color:=Color("#fff8ed").lerp(Color("#ffd5aa"),warm*.74)
	var energy:=1.05+.17*sin(daylight*PI)
	var ambient:=.43+.04*sin(daylight*PI)
	if evening:
		height=maxf(.18,minf(height,.42))
		sun_color=Color("#ffd2a0")
		energy=.85
		ambient=.32
	if rainy:
		sun_color=Color("#dce7f0")
		energy=.61 if not evening else .36
		ambient=.50 if not evening else .36
	return {"rotation":Vector3(-height,azimuth,0.),"color":sun_color,"energy":energy,"ambient":ambient}

func _refresh_city_sun()->void:
	if Config.active_road_graph==null or _in_room_view:return
	var bucket:=floori(GameState.minute/5.)
	if bucket==_city_solar_bucket:return
	_city_solar_bucket=bucket
	var profile:=_daylight_profile(GameState.minute,_was_raining,_was_night_lights)
	$Sun.rotation=profile.rotation
	$Sun.light_color=profile.color
	$Sun.light_energy=profile.energy
	$WorldEnvironment.environment.ambient_light_energy=profile.ambient


func _apply_visual_preferences() -> void:
	GameSettings.apply_city_quality($Sun, $WorldEnvironment.environment, Config.active_road_graph != null and not (GameState.running and GameState.phase == "room"))
	_sync_avatar_view()

func _camera_can_drag() -> bool:
	return is_instance_valid(hud) and is_instance_valid(hud.job_popup) and GameState.running and (GameState.phase == "work" or _foot_active) and not get_tree().paused and not hud.job_popup.visible

# New camera gestures begin only on free scene space after HUD has handled controls.
# Once a finger starts an orbit, it owns that gesture until release/cancel.
func _unhandled_input(event: InputEvent) -> void:
	if not _camera_can_drag():
		return
	if event is InputEventScreenTouch and event.pressed and not event.canceled and _camera_touch < 0:
		_camera_touch = event.index
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_camera_mouse = true
		get_viewport().set_input_as_handled()

func _input(event: InputEvent) -> void:
	if not _camera_can_drag():
		_camera_touch = -1
		_camera_mouse = false
		return
	if event is InputEventScreenTouch and event.index == _camera_touch and (not event.pressed or event.canceled):
		_camera_touch = -1
		_camera_hold = 0.65
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and event.index == _camera_touch:
		_camera_yaw = clampf(_camera_yaw - event.relative.x * 0.006 * float(GameSettings.values.camera), -PI * 0.8, PI * 0.8)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed and _camera_mouse:
		_camera_mouse = false
		_camera_hold = 0.65
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION and _camera_mouse:
		_camera_yaw = clampf(_camera_yaw - event.relative.x * 0.006 * float(GameSettings.values.camera), -PI * 0.8, PI * 0.8)
		get_viewport().set_input_as_handled()

static func constrain_camera(desired: Vector3, extent: float) -> Vector3:
	# No camera outside the map looking through the opaque perimeter gate.
	var limit := maxf(1.0, extent - 0.9)
	return Vector3(clampf(desired.x, -limit, limit), desired.y, clampf(desired.z, -limit, limit))

func _camera_extent() -> float:
	return float(city.get_extent()) if is_instance_valid(city) and city.has_method("get_extent") else Config.world_extent()

func _safe_follow_camera(desired: Vector3) -> Vector3:
	var candidate := constrain_camera(desired, _camera_extent())
	var actor:=active_actor()
	var origin: Vector3 = actor.position + Vector3.UP * 1.55
	if origin.distance_to(candidate) < 0.2:
		return candidate
	var query := PhysicsRayQueryParameters3D.create(origin, candidate)
	query.exclude = [player.get_rid(),actor.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		var direction := (candidate - origin).normalized()
		var hit_pos: Vector3 = hit["position"]
		return constrain_camera(hit_pos - direction * 0.40, _camera_extent())
	return candidate

func _snap_camera() -> void:
	_camera_yaw = 0.0
	_camera_hold = 0.0
	_camera_touch = -1
	_camera_mouse = false
	if GameState.running and GameState.phase == "room":
		camera.fov = 52.0
		camera.position = room.get_camera_position()
		camera.look_at(room.get_camera_target())
	else:
		_set_travel_camera(1.0)
	_sync_avatar_view()

func _set_travel_camera(alpha:float)->void:
	var actor:=active_actor()
	var back:Vector3=actor.transform.basis.z.rotated(Vector3.UP,_camera_yaw)
	if camera_is_first():
		_camera_yaw=clampf(_camera_yaw,-PI*.40,PI*.40)
		back=actor.transform.basis.z.rotated(Vector3.UP,_camera_yaw)
		camera.fov=80.0 if _foot_active else 85.0
		var eye:Vector3=actor.position+Vector3.UP*(1.65 if _foot_active else 1.58)+actor.transform.basis.z*(-.11 if _foot_active else .24)
		camera.position=_safe_follow_camera(eye)
		# Look slightly down on a bike, enough to see the actual handlebars.
		camera.look_at(camera.position-back*5.0-Vector3.UP*(.60 if _foot_active else 1.65))
	else:
		camera.fov=65.0
		var pull:=clampf(absf(float(actor.speed))/17.0,0.0,1.0)
		var desired:Vector3=actor.position+back*(3.7 if _foot_active else 6.0+pull*1.1)+Vector3.UP*(2.6 if _foot_active else 3.5+pull*.4)
		camera.position=_safe_follow_camera(camera.position.lerp(_safe_follow_camera(desired),alpha))
		camera.look_at(actor.position+Vector3.UP*1.35-back*(.6 if _foot_active else 1.15+pull*.8))


func _update_road_feel(delta:float)->void:
	if Config.active_road_graph==null or not GameState.running or GameState.phase!="work" or _foot_active or get_tree().paused:
		_road_feel_tracking=false
		_road_feel.reset()
		_road_jolt_time=0.
		camera.v_offset=0.
		return
	if not _road_feel_attempted:
		_road_feel_attempted=true
		_road_feel_ready=_road_feel.load_data()
	if not _road_feel_ready:return
	var point:Vector3=player.global_position
	if not _road_feel_tracking:
		_road_feel_prev=point
		_road_feel_tracking=true
		return
	var hit:float=_road_feel.advance(_road_feel_prev,point,float(player.speed),delta)
	_road_feel_prev=point
	if hit>0.:
		# A tiny rolling resistance and short suspension-like bounce. No
		# collision event, licence points, fine, delivery damage, or AI changes.
		player.speed*=1.-.055*hit
		_road_jolt_strength=hit
		_road_jolt_time=.36
	if _road_jolt_time>0.:
		_road_jolt_time=maxf(0.,_road_jolt_time-delta)
		var fade:=_road_jolt_time/.36
		camera.v_offset=sin((1.-fade)*TAU*1.35)*fade*.14*_road_jolt_strength
	else:camera.v_offset=0.

func _process(delta: float) -> void:
	if _startup_build_in_progress:
		if _startup_map_loading and is_instance_valid(city):
			var progress:=float(city.get("startup_progress"))
			if progress!=_last_startup_progress:
				_last_startup_progress=progress
				var gate:=_boot_gate()
				if gate!=null:gate.update_map_progress("Đang chuẩn bị khu phố…",progress)
		return
	_pulse_time += delta
	_update_mobile_orientation(delta)

	var want_night_lights := GameState.running and (bool(Config.time_of_day_profile(GameState.minute).lights_on) or GameState.phase == "summary")
	if GameState.rain != _was_raining or want_night_lights != _was_night_lights:
		_sync_environment(true)

	var in_room := GameState.running and GameState.phase == "room"
	if in_room != _in_room_view:
		_in_room_view = in_room
		_sync_environment(true)
		_snap_camera()

	if not in_room: _refresh_city_sun()
	if in_room:
		camera.position = room.get_camera_position() + Vector3(sin(_pulse_time * 0.45) * 0.08, 0.0, cos(_pulse_time * 0.45) * 0.06)
		camera.look_at(room.get_camera_target())
	else:
		if _camera_touch < 0 and not _camera_mouse:
			_camera_hold = maxf(0.0, _camera_hold - delta)
			if _camera_hold <= 0.0:
				_camera_yaw = lerp_angle(_camera_yaw, 0.0, 1.0 - exp(-delta * 4.0))
		_set_travel_camera(1.0-exp(-delta*8.0))
	_update_road_feel(delta)
	if Config.active_road_graph!=null:
		var dogs:=city.get_node_or_null("AvenueDogs")
		if dogs!=null:dogs.set("player",active_actor())
		var life:=city.get_node_or_null("AvenueStreetLife")
		if life!=null:life.set("observer",active_actor())
	_avenue_reflection_timer-=delta
	if _avenue_reflection_timer<=0.:
		_avenue_reflection_timer=.5
		if not is_instance_valid(_avenue_reflection):
			_avenue_reflection=AvenueReflection.new()
			add_child(_avenue_reflection)
		_avenue_reflection.update_for(city,active_actor().global_position,_was_raining and not in_room,int(GameSettings.values.quality))
	if rain_fx.visible and _rain_layer_a != null and _rain_layer_b != null:
		for layer: Node3D in [_rain_layer_a, _rain_layer_b]:
			layer.position.y -= delta * 15.5
			if layer.position.y < -4.5:
				layer.position.y += 9.0

	if marker.visible:
		var s := 1.0 + sin(_pulse_time * 4.2) * 0.10
		marker_ring.scale = Vector3(s, 1.0, s)
		marker_label.position.y = 4.85 + sin(_pulse_time * 3.2) * 0.16

	_update_3d_labels()
	if city.has_method("refresh_delivery_people"):
		city.refresh_delivery_people(active_actor().global_position,orders.target_index(),str(GameState.order.get("stage","")),str(GameState.order.get("customer_name","")),delta)
	_check_boundary(delta)

	if GameState.running and (GameState.phase == "work" or _foot_active) and Input.is_action_just_pressed("interact"):
		_interact()

func _interact() -> void:
	if not GameState.running:return
	if _foot_active and GameState.phase=="morning":
		toggle_mount()
		return
	if GameState.phase!="work":return
	# In the real city, arrival is not a handoff by proximity alone. Talk to
	# the physical person at the door, then confirm the parcel exchange.
	var index:int=orders.target_index()
	var stage:=str(GameState.order.get("stage",""))
	if city.has_method("begin_delivery_chat") and index>=0 and at_order_door(index):
		if absf(active_actor().speed)>.8:
			hud.show_message("Dừng lại trước khi nhận hoặc giao hàng.")
			return
		if not city.delivery_spoken(index,stage):
			if not city.begin_delivery_chat(index,stage):return
			var pickup:=stage=="pickup"
			var speaker:=Config.stop_name(index) if pickup else str(GameState.order.get("customer_name","Khách nhận"))
			hud.show_npc_dialogue({"context":"restaurant" if pickup else "customer","speaker":speaker,"line":"Chào em, đơn hàng chuẩn bị xong rồi. Nhận hàng nhé!" if pickup else "Chào bạn! Đúng đơn của tôi rồi, giao hàng giúp nhé.","duration":5.0})
			return
		city.end_delivery_chat(index)
		orders.interact_at(Config.stop_position(index) if _foot_active else player.position)
		if not _foot_active:player.trigger_interact_anim()
		return
	if _foot_active:
		if can_mount():toggle_mount()
		elif stage=="offer":orders.interact_at(foot_actor.position)
		else:hud.show_message("Đến người nhận hoặc quay lại xe.")
		return
	# Đơn đề nghị luôn ưu tiên (NHẬN ĐƠN không phụ thuộc vị trí); còn lại ưu tiên dịch vụ nếu đang đứng trong tầm.
	if str(GameState.order.get("stage", "")) != "offer" and services.try_interact(player.position):
		if player.has_method("trigger_interact_anim"):
			player.trigger_interact_anim()
		return
	orders.interact_at(player.position)
	if player.has_method("trigger_interact_anim"):
		player.trigger_interact_anim()
