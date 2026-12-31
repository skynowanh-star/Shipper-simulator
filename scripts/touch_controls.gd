extends Control
## Raw screen events use viewport coordinates; the pad's visible rect is its hitbox.
## Touch state is separate from the InputMap so releasing a finger cannot cancel a key.
signal action_changed(action: StringName, pressed: bool)
signal interact_requested

var _pads: Dictionary = {}
var _fingers: Dictionary = {} # ScreenTouch.index -> action (one owner per finger)
var enabled := false

func register_pad(action: StringName, pad: Control) -> void:
	_pads[action] = pad

func action_strength(action: StringName) -> float:
	return 1.0 if enabled and _fingers.values().has(action) else 0.0

func set_enabled(value: bool) -> void:
	if not value:
		release_all()
	enabled = value
	visible = value

func release_all() -> void:
	var actions := _fingers.values()
	_fingers.clear()
	for action in _pads:
		if actions.has(action):
			action_changed.emit(action, false)

func _set_finger(index: int, action: StringName) -> void:
	var previous: StringName = _fingers.get(index, &"")
	if previous == action:
		return
	var already_pressed := action_strength(action) > 0.0
	_fingers.erase(index)
	if action != &"":
		_fingers[index] = action
	if previous != &"" and action_strength(previous) == 0.0:
		action_changed.emit(previous, false)
	if action != &"" and not already_pressed:
		action_changed.emit(action, true)
		if action == &"interact":
			interact_requested.emit()

func _action_at(point: Vector2) -> StringName:
	for action: StringName in _pads:
		var pad: Control = _pads[action]
		if pad.is_visible_in_tree() and Rect2(Vector2.ZERO, pad.size).has_point(pad.get_global_transform_with_canvas().affine_inverse() * point):
			return action
	return &""

func _input(event: InputEvent) -> void:
	if not enabled or not is_visible_in_tree():
		return
	if event is InputEventScreenTouch:
		if event.canceled or not event.pressed:
			if _fingers.has(event.index):
				_set_finger(event.index, &"")
				get_viewport().set_input_as_handled()
		else:
			var action := _action_at(event.position)
			if action != &"":
				_set_finger(event.index, action)
				get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and _fingers.has(event.index):
		# Slide from left to right (or back) with the steering thumb.
		# Pedals keep their original owner until release/cancel, avoiding accidental reverse.
		var previous: StringName = _fingers[event.index]
		if previous in [&"steer_left", &"steer_right"]:
			var next := _action_at(event.position)
			if next in [&"steer_left", &"steer_right"]:
				_set_finger(event.index, next)
		get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_EXIT_TREE]:
		release_all()
	elif what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		release_all()
