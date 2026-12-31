extends Node
## Separate regression suite; preserves the original 24 smoke assertions.
const HUD := preload("res://scripts/hud.gd")
var failures := 0
var checks := 0

func check(ok: bool, message: String) -> void:
	checks += 1
	if ok:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)

func _ready() -> void:
	call_deferred("_run")

func _point(pad: Control, fraction := Vector2(0.5, 0.5)) -> Vector2:
	return pad.get_global_transform_with_canvas() * (pad.size * fraction)

func _touch(index: int, point: Vector2, pressed: bool, canceled := false) -> void:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.position = point
	e.pressed = pressed
	e.canceled = canceled
	get_viewport().push_input(e, true)

func _drag(index: int, point: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = index
	e.position = point
	get_viewport().push_input(e, true)

func _frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame

func _run() -> void:
	if GameState.has_character():
		push_error("Use a fresh isolated XDG_DATA_HOME.")
		get_tree().quit(2)
		return
	GameState.set_process(false)
	var world := preload("res://scenes/main.tscn").instantiate()
	add_child(world)
	await get_tree().process_frame
	var hud = world.get_node("HUD")
	var bike = world.get_node("Player")
	var orders = world.get_node("OrderManager")
	var touch: Control = hud.touch_controls
	var gas: Control = touch.get_node("gas")
	var brake: Control = touch.get_node("brake")
	var reverse: Control = touch.get_node("reverse")
	var left: Control = touch.get_node("steer_left")
	var right: Control = touch.get_node("steer_right")
	var interact: Control = touch.get_node("interact")

	# Raw touch while Start/Morning are visible must never drive.
	_touch(0, _point(gas), true)
	check(touch.action_strength(&"gas") == 0.0, "start menu ignores driving touch")
	_touch(0, _point(gas), false)
	GameState.create_character("Touch QA", "Xanh ngọc", "59-QA", "Sài Gòn")
	GameState.resume_game()
	GameState.advance_clock(30)
	await get_tree().process_frame
	var yaw: float = bike.rotation.y
	# Hit the far edges to catch a half-offset hit shape.
	_touch(0, _point(gas, Vector2(0.95, 0.95)), true)
	_touch(1, _point(left, Vector2(0.05, 0.05)), true)
	check(touch.action_strength(&"gas") == 1.0 and touch.action_strength(&"steer_left") == 1.0, "gas + left touch simultaneously, including pad edges")
	await _frames(18)
	check(bike.speed > 0.0 and bike.rotation.y > yaw, "gas + steering drives and turns")
	_drag(1, _point(right))
	check(touch.action_strength(&"steer_left") == 0.0 and touch.action_strength(&"steer_right") == 1.0 and touch.action_strength(&"gas") == 1.0, "steering thumb slides without releasing gas")
	_touch(2, _point(gas), true)
	_touch(0, _point(gas), false)
	check(touch.action_strength(&"gas") == 1.0, "releasing one of two gas fingers preserves the other")
	_touch(2, _point(gas), false)
	check(touch.action_strength(&"gas") == 0.0 and touch.action_strength(&"steer_right") == 1.0, "release gas does not release steering")
	_touch(1, Vector2(-100, -100), false, true)
	check(touch.action_strength(&"steer_right") == 0.0, "cancel outside the pad releases steering")
	# Separate physical and touch sources.
	Input.action_press("gas")
	_touch(0, _point(gas), true)
	_touch(0, _point(gas), false)
	check(Input.is_action_pressed("gas"), "touch release does not cancel keyboard gas")
	Input.action_release("gas")
	_touch(3, _point(brake), true)
	_touch(4, _point(left), true)
	await _frames(90)
	check(is_zero_approx(bike.speed) and touch.action_strength(&"steer_left") == 1.0, "brake + steering stops, holding brake never reverses")
	_touch(5, _point(gas), true)
	await _frames(10)
	check(is_zero_approx(bike.speed), "brake overrides gas")
	_touch(5, _point(gas), false)
	_touch(3, _point(brake), false)
	_touch(4, _point(left), false)
	_touch(0, _point(reverse), true)
	await _frames(30)
	check(bike.speed < -0.5, "reverse pedal alone drives backwards")
	_touch(1, _point(brake), true)
	await _frames(35)
	check(is_zero_approx(bike.speed), "brake stops reverse as well")
	_touch(1, _point(brake), false)
	_touch(0, _point(reverse), false)
	_touch(0, _point(gas), true)
	_touch(1, _point(reverse), true)
	await _frames(10)
	check(is_zero_approx(bike.speed), "conflicting gas and reverse stay stopped")
	_touch(1, _point(reverse), false)
	await _frames(25)
	_touch(1, _point(reverse), true)
	_touch(0, _point(gas), false)
	await _frames(1)
	check(bike.speed >= 0.0, "direction change brakes before reversing")
	await _frames(40)
	check(bike.speed < 0.0, "reverse starts after forward speed reaches zero")
	_touch(1, _point(reverse), false)
	# A temporary collision fixture on a real street: steering must not be locked by zero speed.
	var wall := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(6, 3, 0.5)
	collision.shape = shape
	wall.add_child(collision)
	world.add_child(wall)
	wall.position = Vector3(0, 1.5, -3)
	bike.position = Vector3(0, 0.05, 0)
	bike.rotation.y = 0.0
	bike.speed = 0.0
	bike.velocity = Vector3.ZERO
	_touch(0, _point(gas), true)
	await _frames(65)
	check(absf(bike.speed) < 0.2, "vehicle stops against a solid wall")
	var blocked_yaw: float = bike.rotation.y
	_touch(1, _point(right), true)
	await _frames(18)
	check(bike.rotation.y < blocked_yaw - 0.1, "throttle + steering turns even when collision cancels speed")
	_touch(0, _point(gas), false)
	_touch(1, _point(right), false)
	var blocked_z: float = bike.position.z
	_touch(0, _point(reverse), true)
	await _frames(35)
	check(bike.speed < 0.0 and bike.position.z > blocked_z + 0.3, "reverse escapes wall without teleport")
	_touch(0, _point(reverse), false)
	wall.queue_free()
	# Near a stop pad, no automatic collision with marker and slow turn remains responsive.
	bike.position = Config.stop_position(1) + Vector3(0, 0.05, 0)
	bike.rotation.y = PI
	bike.speed = 0.0
	bike.velocity = Vector3.ZERO
	_touch(0, _point(gas), true)
	_touch(1, _point(right), true)
	await _frames(10)
	check(bike.speed > 0.0 and bike.rotation.y < PI, "low-speed exit from delivery stop")
	touch.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(touch.action_strength(&"gas") == 0.0 and touch.action_strength(&"steer_right") == 0.0, "focus loss clears all fingers")
	# An interaction press is delivered once, even while gas is held.
	GameState.order.clear()
	orders.generate_offer()
	GameState.order.boom = false
	GameState.order.change_address = false
	_touch(0, _point(gas), true)
	_touch(1, _point(interact), true)
	check(GameState.order.stage == "pickup" and touch.action_strength(&"gas") == 1.0, "interact delivered while gas is held")
	_touch(1, _point(interact), false)
	var view := Rect2(Vector2.ZERO, Vector2(1560, 720))
	var transform := Transform2D(0.0, Vector2(2, 2), 0.0, Vector2(200, 100))
	var platform_safe: Rect2 = transform * Rect2(100, 20, 1340, 660)
	var safe_rect := HUD.safe_rect_for(view, platform_safe, transform, true)
	check(safe_rect.position.is_equal_approx(Vector2(100, 20)) and safe_rect.end.is_equal_approx(Vector2(1440, 680)), "screen safe area transformed with scale and origin")
	var stale := HUD.safe_rect_for(view, Rect2(0, 0, 720, 1560), Transform2D.IDENTITY, true)
	check(stale.position.x >= 88.0 and is_equal_approx(stale.size.x, 1384.0) and stale.end.y <= 680.0, "portrait safe rect rejected; conservative landscape fallback")
	var host_inset := HUD.safe_rect_for(view, transform * Rect2(-40, -30, 1640, 780), transform, true)
	check(host_inset.is_equal_approx(stale), "already-inset host does not double subtract its screen origin")
	# Simulate notch in current viewport and exercise live HUD positions/hitboxes.
	var actual_view := get_viewport().get_visible_rect()
	var hw := get_viewport().get_screen_transform() * Rect2(actual_view.position + Vector2(94, 20), actual_view.size - Vector2(180, 64))
	hud.safe_area_override = Rect2i(hw)
	hud._layout_safe()
	await get_tree().process_frame
	await get_tree().process_frame
	check(touch.action_strength(&"gas") == 0.0, "safe-area relayout clears old touch ownership")
	var safe: Control = hud.safe
	var all_inside := true
	for pad: Control in [left, right, gas, brake, reverse, interact]:
		all_inside = all_inside and Rect2(Vector2.ZERO, safe.size).encloses(Rect2(pad.position, pad.size))
	check(all_inside, "all six rendered pads stay within safe area")
	_touch(0, _point(gas), true)
	_touch(1, _point(right), true)
	check(touch.action_strength(&"gas") == 1.0 and touch.action_strength(&"steer_right") == 1.0, "multi-touch still works after safe-area relayout")
	GameState.minute = 1019
	GameState.advance_clock(1)
	check(touch.action_strength(&"gas") == 0.0 and touch.action_strength(&"steer_right") == 0.0 and not touch.visible, "phase transition cancels touch and hides controls")
	print("Mobile controls: ", checks - failures, "/", checks, " PASS; failures: ", failures)
	get_tree().quit(0 if failures == 0 else 1)
