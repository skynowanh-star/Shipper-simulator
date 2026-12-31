extends CanvasLayer
## UI prototype: safe area, đa chạm, toàn bộ text/Control; replace scene later.
var player: CharacterBody3D
var orders: Node
var safe: Control
var work_ui: Control
var status: Label
var order_label: Label
var notification: Label
var action_label: Label
var menu: CenterContainer
var menu_box: VBoxContainer
var _notice_seconds := 0.0
var _last_refresh := 0.0
var _touch_buttons: Array[TouchScreenButton] = []

func configure(bike: CharacterBody3D, manager: Node) -> void:
	player = bike
	orders = manager
	safe = Control.new()
	safe.name = "SafeArea"
	safe.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	safe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(safe)
	work_ui = Control.new()
	work_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	work_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	safe.add_child(work_ui)
	status = _hud_label(work_ui, 22)
	status.position = Vector2(20,15)
	order_label = _hud_label(work_ui, 24)
	order_label.position = Vector2(20,110)
	notification = _hud_label(safe, 23)
	notification.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	notification.offset_left = -380
	notification.offset_right = 380
	notification.offset_top = 210
	notification.offset_bottom = 285
	notification.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	notification.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notification.hide()
	_make_touch("steer_left", "TRÁI")
	_make_touch("steer_right", "PHẢI")
	_make_touch("brake", "PHANH / LÙI")
	_make_touch("gas", "GA")
	action_label = _make_touch("interact", "NHẬN / GIAO")
	var fuel_button := Button.new()
	fuel_button.text = "ĐỔ XĂNG"
	fuel_button.position = Vector2(20,220)
	fuel_button.custom_minimum_size = Vector2(135,48)
	fuel_button.pressed.connect(GameState.refuel)
	work_ui.add_child(fuel_button)
	menu = CenterContainer.new()
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	safe.add_child(menu)
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#18343c")
	style.set_corner_radius_all(16)
	style.content_margin_left = 24
	style.content_margin_right = 24
	style.content_margin_top = 16
	style.content_margin_bottom = 16
	panel.add_theme_stylebox_override("panel",style)
	menu.add_child(panel)
	menu_box = VBoxContainer.new()
	menu_box.custom_minimum_size = Vector2(410,0)
	menu_box.add_theme_constant_override("separation",7)
	panel.add_child(menu_box)
	GameState.phase_changed.connect(_show_phase)
	GameState.notice.connect(show_message)
	GameState.save_failed.connect(show_message)
	GameState.changed.connect(_refresh)
	get_viewport().size_changed.connect(_layout_safe)
	_layout_safe()
	_start_screen()

func _hud_label(parent: Node, size: int) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size",size)
	label.add_theme_color_override("font_color",Color.WHITE)
	label.add_theme_color_override("font_outline_color",Color("#13262d"))
	label.add_theme_constant_override("outline_size",7)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label

func _make_touch(action: String, caption: String) -> Label:
	var b := TouchScreenButton.new()
	b.name = action
	b.action = action
	b.passby_press = false
	var shape := RectangleShape2D.new()
	shape.size = Vector2(126,82)
	b.shape = shape
	b.shape_centered = false
	work_ui.add_child(b)
	var rect := ColorRect.new()
	rect.size = shape.size
	rect.color = Color(0.08,0.22,0.28,0.87)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(rect)
	var label := _hud_label(rect,19)
	label.size = rect.size
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text = caption
	b.pressed.connect(func(): rect.color = Color(0.15,0.55,0.5,0.95))
	b.released.connect(func(): rect.color = Color(0.08,0.22,0.28,0.87))
	_touch_buttons.append(b)
	return label

func _layout_safe() -> void:
	var screen := DisplayServer.get_display_safe_area()
	var window_size := Vector2(get_window().size)
	var viewport_size := get_viewport().get_visible_rect().size
	var offset_min := Vector2.ZERO
	var offset_max := Vector2.ZERO
	if OS.has_feature("mobile") and screen.size.x > 0 and screen.size.y > 0 and window_size.x > 0 and window_size.y > 0:
		var scale_factor := viewport_size / window_size
		offset_min = Vector2(screen.position) * scale_factor
		offset_max = (window_size - Vector2(screen.end)) * scale_factor
	safe.offset_left = maxf(16,offset_min.x)
	safe.offset_top = maxf(8,offset_min.y)
	safe.offset_right = -maxf(16,offset_max.x)
	safe.offset_bottom = -maxf(8,offset_max.y)
	_position_controls.call_deferred()

func _position_controls() -> void:
	var s := safe.size
	if _touch_buttons.size() != 5: return
	var y := maxf(0,s.y - 105)
	_touch_buttons[0].position = Vector2(18,y)
	_touch_buttons[1].position = Vector2(158,y)
	_touch_buttons[2].position = Vector2(s.x-282,y)
	_touch_buttons[3].position = Vector2(s.x-142,y)
	_touch_buttons[4].position = Vector2(s.x-142,y-96)

func _clear_menu() -> void:
	for node in menu_box.get_children():
		menu_box.remove_child(node)
		node.queue_free()

func _menu_label(message: String, font_size: int = 22) -> Label:
	var label := Label.new()
	label.text = message
	label.add_theme_font_size_override("font_size",font_size)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	menu_box.add_child(label)
	return label

func _button(text: String, callback: Callable, disabled: bool = false) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 40
	button.disabled = disabled
	button.pressed.connect(callback)
	menu_box.add_child(button)
	return button

func _line(hint: String, value: String, limit: int) -> LineEdit:
	var field := LineEdit.new()
	field.placeholder_text = hint
	field.text = value
	field.max_length = limit
	menu_box.add_child(field)
	return field

func _choice(items: Array) -> OptionButton:
	var field := OptionButton.new()
	for item in items: field.add_item(str(item))
	menu_box.add_child(field)
	return field

func _start_screen() -> void:
	work_ui.hide()
	menu.show()
	_clear_menu()
	_menu_label("1 NGÀY LÀM SHIPPER SÀI GÒN",28)
	_menu_label("Game offline • Giao đồ ăn")
	_button("TIẾP TỤC" if GameState.has_character() else "BẮT ĐẦU",func():
		if GameState.has_character(): GameState.resume_game()
		else: _character_screen())

func _character_screen() -> void:
	_clear_menu()
	_menu_label("TẠO NHÂN VẬT",28)
	var name_field := _line("Tên shipper","",24)
	var shirt := _choice(Config.SHIRT_COLORS.keys())
	var plate := _line("Biển số","59-X1 12345",16)
	var origin := _choice(Config.ORIGINS)
	_menu_label("Nghề: giao đồ ăn (các nghề khác chưa mở)")
	_button("VÀO GAME",func():
		if GameState.create_character(name_field.text, shirt.get_item_text(shirt.selected),plate.text,origin.get_item_text(origin.selected)):
			GameState.resume_game()
		else: show_message("Nhập tên và biển số hợp lệ."))
	_button("QUAY LẠI",_start_screen)

func _show_phase(phase: String) -> void:
	_release_touch()
	work_ui.visible = phase in ["morning","work"]
	menu.visible = phase in ["summary","room"]
	for button in _touch_buttons: button.visible = phase == "work"
	_refresh()
	if phase == "summary": _summary()
	elif phase == "room": _room()

func _release_touch() -> void:
	for button in _touch_buttons:
		if button.is_pressed(): Input.action_release(button.action)

func _summary() -> void:
	_clear_menu()
	var ledger := GameState.ledger
	_menu_label("CHỐT SỔ • NGÀY %d" % GameState.day,28)
	_menu_label("Lương: %s | Công: %s\nTip: %s | Phạt: %s\nGiao %d • Hủy/trễ %d\nVí: %s" % [Config.money_text(ledger.salary), Config.money_text(ledger.delivery), Config.money_text(ledger.tips),Config.money_text(ledger.penalty),ledger.completed,ledger.failed,Config.money_text(GameState.money)])
	_menu_label("18:00 về phòng trọ. Chờ đồng hồ hoặc nhấn về trọ.")
	_button("VỀ PHÒNG TRỌ",func(): GameState.advance_clock(Config.HOME_MINUTE-GameState.minute))

func _room() -> void:
	_clear_menu()
	_menu_label("PHÒNG TRỌ • NGÀY %d" % GameState.day,28)
	_menu_label("Ví %s | Nợ trọ %s\nThể lực %d%% • Tinh thần %d%% • Xăng %.1fL" % [Config.money_text(GameState.money),Config.money_text(GameState.rent_debt),GameState.stamina,GameState.morale,GameState.fuel])
	var row := HBoxContainer.new()
	menu_box.add_child(row)
	for action in ["meal","coffee","hangout"]:
		var b := Button.new()
		var label: String = {"meal":"Ăn","coffee":"Cà phê","hangout":"Nhậu"}[action]
		b.text = "%s • %dk" % [label,int(Config.LIVING[action])/1000]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 42
		b.pressed.connect(GameState.living_action.bind(action))
		row.add_child(b)
	_button("Đổ xăng (%s/L)" % Config.money_text(Config.LIVING.fuel_per_liter),GameState.refuel)
	for id in Config.UPGRADES:
		var level := int(GameState.upgrades[id])
		var price := Config.upgrade_price(id,level)
		_button("%s • L%d • %s" % [Config.UPGRADES[id].label,level,"Tối đa" if price < 0 else Config.money_text(price)],GameState.buy_upgrade.bind(id),price < 0)
	_button("Trả nợ tiền trọ",GameState.living_action.bind("rent"),GameState.rent_debt <= 0)
	_button("NGỦ • SANG NGÀY MỚI",GameState.sleep_next_day)

func _refresh() -> void:
	if not is_instance_valid(status): return
	if GameState.running and GameState.phase == "room": _room()
	_update_work()

func _update_work() -> void:
	if not is_instance_valid(player) or not work_ui.visible: return
	status.text = "NGÀY %d   %s   ★ %.1f   %s\nThể lực %d%%  |  Tinh thần %d%%  |  Xăng %.2fL  |  %d km/h%s" % [
		GameState.day,Config.clock_text(GameState.minute),GameState.stars,Config.money_text(GameState.money),
		GameState.stamina,GameState.morale,GameState.fuel,absf(float(player.get("speed")))*3.6,"  |  MƯA" if GameState.rain else ""]
	var order := GameState.order
	if GameState.phase == "morning":
		order_label.text = "Chuẩn bị đi làm • 07:00 bắt đầu"
	elif order.is_empty():
		order_label.text = "Đang chờ đơn..."
		action_label.text = "TÌM ĐƠN"
	elif order.stage == "offer":
		order_label.text = "%s → %s\n%.1f km • %s • Hẹn %s" % [Config.STOPS[int(order.from)].name,Config.STOPS[int(order.to)].name,order.km,Config.money_text(int(order.pay)),Config.clock_text(float(order.deadline))]
		action_label.text = "NHẬN ĐƠN"
	else:
		var index: int = orders.target_index()
		if index < 0: return
		var target := Config.stop_position(index)
		var difference := target - player.position
		var dist := Vector2(difference.x,difference.z).length()
		var relative := player.global_transform.basis.inverse() * difference
		var bearing := rad_to_deg(atan2(relative.x,-relative.z))
		var direction := "THẲNG" if absf(bearing) < 20 else ("QUAY LẠI" if absf(bearing) > 145 else ("PHẢI" if bearing > 0 else "TRÁI"))
		order_label.text = "%s: %s • %.0fm • %s\nHẹn %s | Nóng %d%% • Nguyên vẹn %d%%" % ["Nhận món" if order.stage == "pickup" else "Giao",Config.STOPS[index].name,dist,direction,Config.clock_text(float(order.deadline)),order.hot,order.integrity]
		action_label.text = "LẤY MÓN" if order.stage == "pickup" else "GIAO MÓN"

func show_message(message: String) -> void:
	if not is_instance_valid(notification): return
	notification.text = message
	notification.show()
	# Tin nhắn luôn trên menu và không chặn thao tác.
	safe.move_child(notification,safe.get_child_count()-1)
	_notice_seconds = 4.5

func _process(delta: float) -> void:
	if not is_instance_valid(status): return
	_last_refresh += delta
	if _last_refresh > 0.15:
		_last_refresh = 0
		_update_work()
	if _notice_seconds > 0:
		_notice_seconds -= delta
		if _notice_seconds <= 0: notification.hide()

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT]:
		_release_touch()
