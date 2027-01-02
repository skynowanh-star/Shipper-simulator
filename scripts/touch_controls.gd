extends Control
## Raw screen events use viewport coordinates; each finger owns one control until release.
## Steering uses a continuous horizontal axis across the two pads: their centers represent
## full lock, the center seam is neutral. Pedals remain independent digital inputs.
signal action_changed(action: StringName, pressed: bool)
signal interact_requested
signal steering_changed(strength: float)

var _pads: Dictionary = {}
var _fingers: Dictionary = {}
var _steer_fingers: Dictionary = {}
var enabled := false
var walking := false
var _steering_visual := 0.0

func set_walking(value: bool) -> void:
	if value == walking: return
	release_all()
	walking = value
	queue_redraw()

func _ready() -> void:
	steering_changed.connect(func(axis: float):
		_steering_visual = axis
		queue_redraw())

func _draw() -> void:
	if not _pads.has(&"steer_left") or not _pads.has(&"steer_right"): return
	var left: Control = _pads[&"steer_left"]
	var right: Control = _pads[&"steer_right"]
	var rect := left.get_rect().merge(right.get_rect())
	if not rect.has_area(): return
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.038, .085, .10, .58)
	style.border_color = Color(.76, .90, .94, .52)
	style.set_border_width_all(1)
	style.set_corner_radius_all(roundi(rect.size.y*.45))
	draw_style_box(style,rect)
	var mid := rect.get_center()
	var lc := left.get_rect().get_center()
	var rc := right.get_rect().get_center()
	draw_line(Vector2(lc.x,mid.y),Vector2(rc.x,mid.y),Color(.76,.9,.94,.48),3,true)
	for pt: Vector2 in [lc, rc]:
		draw_circle(pt, 3.5,Color(.9,.96,.99,.85))
	var thumb := mid + Vector2(_steering_visual*(rc.x-lc.x)*.5,0)
	var r := rect.size.y*.32
	draw_circle(thumb,r+2,Color(.78,.95,.96,.86),true,-1,true)
	draw_circle(thumb,r,Color(.10,.20,.24,.92),true,-1,true)
	var chevron := r*.35
	for d: float in [-1.0,1.0]:
		var pos := thumb+Vector2(d*r*.40,0)
		draw_polyline(PackedVector2Array([pos+Vector2(-d*chevron,-chevron),pos,pos+Vector2(-d*chevron,chevron)]),Color.WHITE,2.4,true)


func register_pad(action: StringName, pad: Control) -> void:
	_pads[action] = pad

func action_strength(action: StringName) -> float:
	if not enabled:
		return 0.0
	if action in [&"steer_left", &"steer_right"]:
		var best := 0.0
		for axis: float in _steer_fingers.values():
			best = maxf(best, axis if action == &"steer_right" else -axis)
		return best
	return 1.0 if _fingers.values().has(action) else 0.0

func set_enabled(value: bool) -> void:
	if not value:
		release_all()
	enabled = value
	visible = value

func release_all() -> void:
	var actions := _fingers.values()
	var before_l := action_strength(&"steer_left") > 0.0
	var before_r := action_strength(&"steer_right") > 0.0
	_fingers.clear()
	_steer_fingers.clear()
	for action in _pads:
		if actions.has(action):
			action_changed.emit(action, false)
	if before_l: action_changed.emit(&"steer_left", false)
	if before_r: action_changed.emit(&"steer_right", false)
	steering_changed.emit(0.0)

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

func _set_steering(index: int, point: Vector2, released: bool = false) -> void:
	var before_l := action_strength(&"steer_left") > 0.0
	var before_r := action_strength(&"steer_right") > 0.0
	if released:
		_steer_fingers.erase(index)
	else:
		var left: Control = _pads[&"steer_left"]
		var right: Control = _pads[&"steer_right"]
		var lx: float = (left.get_global_transform_with_canvas() * (left.size * 0.5)).x
		var rx: float = (right.get_global_transform_with_canvas() * (right.size * 0.5)).x
		var axis := clampf((point.x - (lx + rx) * 0.5) / maxf(1.0, (rx - lx) * 0.5), -1.0, 1.0)
		# Dead zone + adjustable curve, while the outer lock always remains accessible.
		const DEAD := 0.09
		var v := clampf((absf(axis) - DEAD) / (1.0 - DEAD), 0.0, 1.0)
		_steer_fingers[index] = signf(axis) * pow(v, 1.0 / float(GameSettings.values.steering))
	var after_l := action_strength(&"steer_left") > 0.0
	var after_r := action_strength(&"steer_right") > 0.0
	if before_l != after_l: action_changed.emit(&"steer_left", after_l)
	if before_r != after_r: action_changed.emit(&"steer_right", after_r)
	steering_changed.emit(action_strength(&"steer_right") - action_strength(&"steer_left"))

func _action_at(point: Vector2) -> StringName:
	for action: StringName in _pads:
		var pad: Control = _pads[action]
		if pad.is_visible_in_tree() and Rect2(Vector2.ZERO, pad.size).has_point(pad.get_global_transform_with_canvas().affine_inverse() * point):
			return action
	# The narrow seam between the pads is an actual neutral touch target.
	if _pads.has(&"steer_left") and _pads.has(&"steer_right"):
		var left: Control = _pads[&"steer_left"]
		var right: Control = _pads[&"steer_right"]
		if left.is_visible_in_tree() and right.is_visible_in_tree() and (left.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, left.size)).merge(right.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, right.size)).has_point(point):
			return &"steer_left"
	return &""

func _input(event: InputEvent) -> void:
	if not enabled or not is_visible_in_tree():
		return
	if event is InputEventScreenTouch:
		if event.canceled or not event.pressed:
			if _steer_fingers.has(event.index):
				_set_steering(event.index, event.position, true)
				get_viewport().set_input_as_handled()
			elif _fingers.has(event.index):
				_set_finger(event.index, &"")
				get_viewport().set_input_as_handled()
		else:
			var action := _action_at(event.position)
			if action in [&"steer_left", &"steer_right"]:
				_set_steering(event.index, event.position)
				get_viewport().set_input_as_handled()
			elif action != &"":
				_set_finger(event.index, action)
				get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		if _steer_fingers.has(event.index):
			_set_steering(event.index, event.position)
			get_viewport().set_input_as_handled()
		elif _fingers.has(event.index):
			get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_EXIT_TREE]:
		release_all()
	elif what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		release_all()
