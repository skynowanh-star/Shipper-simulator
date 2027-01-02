extends CanvasLayer
## Giao diện di động landscape gọn đẹp: né safe-area/notch, tích hợp minimap chỉ đường, đa chạm và bảng phòng trọ cạnh cảnh 3D.

const MinimapScript := preload("res://scripts/minimap.gd")
const TouchControlsScript := preload("res://scripts/touch_controls.gd")
const TouchGlyphScript := preload("res://scripts/touch_glyph.gd")
const PauseOverlayScript := preload("res://scripts/pause_overlay.gd")

const COL_BG_DARK := Color(0.06, 0.13, 0.17, 0.92)
const COL_BG_CARD := Color(0.09, 0.18, 0.23, 0.94)
const COL_BG_ELEV := Color(0.12, 0.24, 0.30, 0.96)
const COL_BORDER := Color(0.22, 0.42, 0.49, 0.85)
const COL_PRIMARY := Color("#12947f")
const COL_PRIMARY_HI := Color("#17b39a")
const COL_AMBER := Color("#e68a1e")
const COL_AMBER_HI := Color("#f59e0b")
const COL_CORAL := Color("#c84b31")
const COL_TEXT := Color("#f3f7f8")
const COL_MUTED := Color("#9cb4bf")

var player: CharacterBody3D
var orders: Node
var safe: Control
var work_ui: Control

# Top-left status bar
var day_clock_label: Label
var weather_label: Label
var stars_label: Label
var money_label: Label
var job_button: Button
var stamina_bar: ProgressBar
var stamina_val: Label
var morale_bar: ProgressBar
var morale_val: Label
var fuel_bar: ProgressBar
var fuel_val: Label
var fuel_fill_style: StyleBoxFlat
var vehicle_status_label: Label

# Career selection popup inside SafeArea
var job_popup: Control
var job_popup_box: VBoxContainer

# Mid-left order phone card
var start_shift_button: Button
var order_card: PanelContainer
var order_card_style: StyleBoxFlat
var order_stage_badge: Label
var order_deadline_label: Label
var order_title_label: Label
var order_detail_label: Label
var quality_row: HBoxContainer
var hot_bar: ProgressBar
var hot_val: Label
var integrity_bar: ProgressBar
var integrity_val: Label

# Top-right minimap card
var minimap_card: PanelContainer
var camera_view_btn:Button
var vehicle_mount_btn:Button
var minimap_ctrl: Control
var nav_direction_label: Label

# Speedometer, toast message & NPC dialogue box
var speed_label: Label
var notification_panel: PanelContainer
var notification: Label
var dialogue_panel: PanelContainer
var dialogue_style: StyleBoxFlat
var dialogue_speaker_label: Label
var dialogue_line_label: Label

# Touch controls
var action_label: Label
var _action_rect_style: StyleBoxFlat
var touch_controls: Control
var pause_overlay: Control
var _settings_btn: Button
var _menu_settings_btn: Button
var _steering_meter: Label
var _phone_btn: Button
var _last_phone_stage := ""
var _touch_buttons: Array[Control] = []
var _safe_poll := 0.0
var _last_safe_rect := Rect2()

# Menus (Start / Character / Summary / Room)
var menu: Control
var menu_align_box: HBoxContainer
var menu_left_spacer: Control
var menu_panel: PanelContainer
var menu_box: VBoxContainer

# Optional test hook for simulating device notch/cutout safe-area insets
var safe_area_override := Rect2i() # screen coordinates, for regression tests

var _notice_seconds := 0.0
var _pending_notice := ""
var _dialogue_seconds := 0.0
var _last_refresh := 0.0

func configure(bike: CharacterBody3D, manager: Node) -> void:
	player = bike
	orders = manager

	safe = Control.new()
	safe.name = "SafeArea"
	safe.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	safe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	safe.resized.connect(_position_controls)
	add_child(safe)

	work_ui = Control.new()
	work_ui.name = "WorkUI"
	work_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	work_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	safe.add_child(work_ui)

	_build_top_left_status()
	_build_order_card()
	_build_minimap_card()
	_build_speed_pill()
	_build_touch_controls()
	_build_menu_layer()
	_build_job_popup()
	_build_dialogue_box()
	_build_notification_toast()
	_menu_settings_btn = Button.new()
	_menu_settings_btn.name = "MenuSettingsButton"
	_menu_settings_btn.text = "CÀI ĐẶT"
	_apply_button_theme(_menu_settings_btn, COL_BG_ELEV, Color("#1f5a68"), 14)
	_menu_settings_btn.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_menu_settings_btn.offset_left = -138
	_menu_settings_btn.offset_top = 0
	_menu_settings_btn.offset_bottom = 44
	_menu_settings_btn.pressed.connect(_open_settings)
	safe.add_child(_menu_settings_btn)
	pause_overlay = PauseOverlayScript.new()
	safe.add_child(pause_overlay)
	pause_overlay.configure(self)
	GameSettings.changed.connect(_on_controls_settings_changed)

	GameState.phase_changed.connect(_show_phase)
	GameState.notice.connect(show_message)
	GameState.save_failed.connect(show_message)
	GameState.npc_dialogue.connect(show_npc_dialogue)
	GameState.changed.connect(_refresh)
	get_viewport().size_changed.connect(_on_viewport_resized)
	_layout_safe()
	_start_screen()

func _style_box(bg: Color, radius: int = 12, border_w: int = 1, border_col: Color = COL_BORDER, pad_x: int = 14, pad_y: int = 10) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.set_border_width_all(border_w)
	s.border_color = border_col
	s.content_margin_left = pad_x
	s.content_margin_right = pad_x
	s.content_margin_top = pad_y
	s.content_margin_bottom = pad_y
	return s

func _apply_button_theme(btn: Button, bg: Color, hover_bg: Color, font_sz: int = 17) -> void:
	btn.add_theme_font_size_override("font_size", font_sz)
	btn.add_theme_color_override("font_color", COL_TEXT)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", Color.WHITE)
	btn.add_theme_color_override("font_disabled_color", Color(0.55, 0.65, 0.70, 0.65))
	btn.add_theme_stylebox_override("normal", _style_box(bg, 10, 1, bg.lightened(0.22), 14, 8))
	btn.add_theme_stylebox_override("hover", _style_box(hover_bg, 10, 1, hover_bg.lightened(0.25), 14, 8))
	btn.add_theme_stylebox_override("pressed", _style_box(bg.darkened(0.18), 10, 1, hover_bg, 14, 8))
	btn.add_theme_stylebox_override("disabled", _style_box(Color(0.10, 0.17, 0.21, 0.65), 10, 1, Color(0.2, 0.3, 0.35, 0.4), 14, 8))
	btn.add_theme_stylebox_override("focus", _style_box(hover_bg, 10, 2, Color("#5eead4"), 14, 8))

func _make_label(parent: Node, text_val: String, size: int = 17, color: Color = COL_TEXT, bold_outline: bool = false) -> Label:
	var l := Label.new()
	l.text = text_val
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if bold_outline:
		l.add_theme_color_override("font_outline_color", Color("#0b181e"))
		l.add_theme_constant_override("outline_size", 4)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l

func _make_meter(parent: Node, caption: String, fill_col: Color) -> Array:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(box)
	_make_label(box, caption, 13, COL_MUTED)
	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(56, 11)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg_s := _style_box(Color(0.04, 0.09, 0.12, 0.9), 5, 0, Color.TRANSPARENT, 0, 0)
	var fg_s := _style_box(fill_col, 5, 0, Color.TRANSPARENT, 0, 0)
	bar.add_theme_stylebox_override("background", bg_s)
	bar.add_theme_stylebox_override("fill", fg_s)
	box.add_child(bar)
	var val := _make_label(box, "100%", 13, COL_TEXT)
	val.custom_minimum_size.x = 38
	return [bar, val, fg_s]

func _build_top_left_status() -> void:
	var card := PanelContainer.new()
	card.name = "StatusCard"
	card.position = Vector2(0, 0)
	card.custom_minimum_size = Vector2(512, 0)
	card.add_theme_stylebox_override("panel", _style_box(COL_BG_DARK, 13, 1, COL_BORDER, 12, 9))
	work_ui.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.name = "VBoxContainer"
	vbox.add_theme_constant_override("separation", 6)
	card.add_child(vbox)

	var top_row := HBoxContainer.new()
	top_row.name = "TopRow"
	top_row.add_theme_constant_override("separation", 8)
	vbox.add_child(top_row)

	day_clock_label = _make_label(top_row, "NGÀY 1 • 06:30", 16, Color("#ffffff"), true)
	weather_label = _make_label(top_row, "☀ NẮNG", 14, Color("#fde68a"))
	stars_label = _make_label(top_row, "★ 4.5", 15, Color("#fbbf24"))

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(spacer)

	money_label = _make_label(top_row, "150.000 đ", 16, Color("#5eead4"), true)

	job_button = Button.new()
	job_button.name = "JobButton"
	job_button.text = "NGHỀ"
	job_button.custom_minimum_size = Vector2(68, 32)
	_apply_button_theme(job_button, Color("#184f5c"), Color("#20697a"), 13)
	job_button.pressed.connect(open_job_popup)
	top_row.add_child(job_button)

	var fuel_btn := Button.new()
	fuel_btn.name = "FuelButton"
	fuel_btn.text = "+ XĂNG"
	fuel_btn.custom_minimum_size = Vector2(78, 32)
	_apply_button_theme(fuel_btn, Color("#1f4e59"), Color("#296675"), 13)
	fuel_btn.pressed.connect(GameState.refuel)
	top_row.add_child(fuel_btn)

	var bars_row := HBoxContainer.new()
	bars_row.add_theme_constant_override("separation", 10)
	vbox.add_child(bars_row)

	var m_stam := _make_meter(bars_row, "Sức", Color("#22c55e"))
	stamina_bar = m_stam[0]
	stamina_val = m_stam[1]

	var m_mor := _make_meter(bars_row, "Tinh thần", Color("#38bdf8"))
	morale_bar = m_mor[0]
	morale_val = m_mor[1]

	var m_fuel := _make_meter(bars_row, "Xăng", Color("#f59e0b"))
	fuel_bar = m_fuel[0]
	fuel_val = m_fuel[1]
	fuel_fill_style = m_fuel[2]

	vehicle_status_label = _make_label(vbox, "Xe 100% (Lốp 100 • Phanh 100 • Máy 100 • Thùng 100)  •  GPLX 12/12", 11, COL_MUTED)
	vehicle_status_label.name = "VehicleStatusLabel"

func _build_order_card() -> void:
	order_card = PanelContainer.new()
	order_card.name = "OrderCard"
	order_card.position = Vector2(0, 104)
	order_card.custom_minimum_size = Vector2(348, 0)
	order_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	order_card_style = _style_box(COL_BG_CARD, 13, 1, COL_BORDER, 13, 10)
	order_card.add_theme_stylebox_override("panel", order_card_style)
	work_ui.add_child(order_card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	order_card.add_child(vbox)

	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(head)
	order_stage_badge = _make_label(head, "CA SÁNG", 13, Color("#fbbf24"), true)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(sp)
	order_deadline_label = _make_label(head, "", 13, COL_MUTED)

	order_title_label = _make_label(vbox, "Chuẩn bị vào ca • 07:00", 17, COL_TEXT, true)
	order_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	order_detail_label = _make_label(vbox, "Kiểm tra xăng và sẵn sàng nhận đơn.", 14, COL_MUTED)
	order_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	start_shift_button = _button_in(vbox, "ĐI LẤY XE • 07:00", _start_shift_now, true)
	start_shift_button.hide()
	quality_row = HBoxContainer.new()
	quality_row.add_theme_constant_override("separation", 10)
	quality_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	quality_row.hide()
	vbox.add_child(quality_row)
	var m_hot := _make_meter(quality_row, "Nóng", Color("#fb923c"))
	hot_bar = m_hot[0]
	hot_val = m_hot[1]
	var m_int := _make_meter(quality_row, "Nguyên", Color("#2dd4bf"))
	integrity_bar = m_int[0]
	integrity_val = m_int[1]

func _start_shift_now() -> void:
	var world:=player.get_parent()
	if Config.active_road_graph!=null and world.has_method("begin_walk_to_bike"):
		world.begin_walk_to_bike()
		return
	if GameState.start_shift_now() and GameState.order.is_empty():
		orders.generate_offer()

# Native rasterized SVG path icons are authored here, independent of platform fonts.
func _hud_icon(kind: String) -> Texture2D:
	var fragments := {
		"map": '<path d="M4 5l5-2 6 2 5-2v16l-5 2-6-2-5 2zM9 3v16M15 5v16"/>',
		"settings": '<circle cx="12" cy="12" r="3.5"/><path d="M12 2v3m0 14v3M2 12h3m14 0h3M5 5l2 2m10 10l2 2M5 19l2-2m10-10l2-2"/><circle cx="12" cy="12" r="7.3"/>',
		"camera": '<rect x="3" y="6" width="13" height="12" rx="2"/><circle cx="9.5" cy="12" r="3"/><path d="M16 10l5-3v10l-5-3"/>',
		"phone": '<rect x="7" y="2" width="10" height="20" rx="2.5"/><path d="M10 5h4m-3 14h2"/>',
		"mount": '<circle cx="5" cy="17" r="3"/><circle cx="19" cy="17" r="3"/><path d="M5 17l5-7h4l5 7m-9-7L8 17h7l-1-7 2-4h3"/>'
	}
	var data := '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><g fill="none" stroke="#f5fbfb" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">'+str(fragments.get(kind,""))+'</g></svg>'
	var img := Image.new()
	if img.load_svg_from_string(data)!=OK: return null
	return ImageTexture.create_from_image(img)

func _apply_hud_icon(button: Button,kind: String) -> void:
	button.icon=_hud_icon(kind)
	button.add_theme_constant_override("icon_max_width",17)
	button.add_theme_constant_override("h_separation",6)

func _build_minimap_card() -> void:
	minimap_card = PanelContainer.new()
	minimap_card.name = "MinimapCard"
	minimap_card.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	minimap_card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	minimap_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	minimap_card.add_theme_stylebox_override("panel", _style_box(COL_BG_DARK, 13, 1, COL_BORDER, 9, 8))
	work_ui.add_child(minimap_card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	minimap_card.add_child(vbox)

	var header := HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(header)
	var map_btn := Button.new()
	map_btn.name = "ExpandMapButton"
	map_btn.text = "BẢN ĐỒ"
	_apply_hud_icon(map_btn,"map")
	_apply_button_theme(map_btn, COL_BG_ELEV, Color("#1f5a68"), 12)
	map_btn.custom_minimum_size.y = 32
	map_btn.pressed.connect(_open_map)
	header.add_child(map_btn)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(sp)
	_make_label(header, "●", 13, Color("#f59e0b"))
	_make_label(header, "●", 13, Color("#2dd4bf"))

	minimap_ctrl = MinimapScript.new()
	minimap_ctrl.name = "Minimap"
	minimap_ctrl.set("player", player)
	minimap_ctrl.set("orders", orders)
	vbox.add_child(minimap_ctrl)
	minimap_ctrl.gui_input.connect(func(event: InputEvent):
		if (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed) or (event is InputEventScreenTouch and not event.pressed and not event.canceled):
			_open_map())

	nav_direction_label = _make_label(vbox, "Chờ đơn mới", 15, Color("#fde68a"), true)
	nav_direction_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nav_direction_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nav_direction_label.custom_minimum_size.y = 36
	_settings_btn = Button.new()
	_settings_btn.name = "PauseSettingsButton"
	_settings_btn.text = "CÀI ĐẶT"
	_apply_hud_icon(_settings_btn,"settings")
	_settings_btn.custom_minimum_size.y = 44
	_apply_button_theme(_settings_btn, COL_BG_ELEV, Color("#1f5a68"), 14)
	_settings_btn.pressed.connect(_open_settings)
	vbox.add_child(_settings_btn)
	var view_actions:=HBoxContainer.new()
	vbox.add_child(view_actions)
	camera_view_btn=Button.new()
	camera_view_btn.name="CameraViewButton"
	camera_view_btn.text="GÓC 3"
	_apply_hud_icon(camera_view_btn,"camera")
	camera_view_btn.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	_apply_button_theme(camera_view_btn,COL_BG_ELEV,Color("#1f5a68"),12)
	camera_view_btn.pressed.connect(func():
		if player.get_parent().has_method("toggle_camera"):player.get_parent().toggle_camera())
	view_actions.add_child(camera_view_btn)
	vehicle_mount_btn=Button.new()
	vehicle_mount_btn.name="MountBikeButton"
	vehicle_mount_btn.text="XUỐNG"
	_apply_hud_icon(vehicle_mount_btn,"mount")
	vehicle_mount_btn.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	_apply_button_theme(vehicle_mount_btn,COL_BG_ELEV,Color("#1f5a68"),12)
	vehicle_mount_btn.pressed.connect(func():
		if player.get_parent().has_method("toggle_mount"):player.get_parent().toggle_mount())
	view_actions.add_child(vehicle_mount_btn)
	_phone_btn = Button.new()
	_phone_btn.name = "PhoneOrdersButton"
	_phone_btn.text = "ẨN ĐƠN"
	_phone_btn.custom_minimum_size.y = 34
	_apply_button_theme(_phone_btn,COL_BG_ELEV,Color("#1f5a68"),12)
	_phone_btn.pressed.connect(func():
		order_card.visible = not order_card.visible
		_phone_btn.text = "ẨN ĐƠN" if order_card.visible else "HIỆN ĐƠN")
	vbox.add_child(_phone_btn)

func _open_map() -> void:
	if is_instance_valid(pause_overlay) and work_ui.visible and not job_popup.visible:
		pause_overlay.open_map()

func _open_settings() -> void:
	if is_instance_valid(pause_overlay) and not job_popup.visible:
		pause_overlay.open_settings()

func _on_controls_settings_changed() -> void:
	_release_touch()
	if is_instance_valid(touch_controls): touch_controls.modulate.a = float(GameSettings.values.control_opacity)
	_position_controls()

func _build_speed_pill() -> void:
	var pill := PanelContainer.new()
	pill.name = "SpeedPill"
	pill.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	pill.grow_horizontal = Control.GROW_DIRECTION_BOTH
	pill.grow_vertical = Control.GROW_DIRECTION_BEGIN
	pill.offset_bottom = -6
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_theme_stylebox_override("panel", _style_box(Color(0.05, 0.12, 0.15, 0.85), 18, 1, COL_BORDER, 16, 5))
	work_ui.add_child(pill)
	speed_label = _make_label(pill, "0 km/h", 17, COL_TEXT, true)
	speed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _build_touch_controls() -> void:
	touch_controls = TouchControlsScript.new()
	touch_controls.name = "TouchControls"
	touch_controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	work_ui.add_child(touch_controls)
	touch_controls.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	touch_controls.modulate.a = float(GameSettings.values.control_opacity)
	_make_touch("steer_left", "", Vector2(134, 88), COL_BG_ELEV, Color("#1f5a68"))
	_make_touch("steer_right", "", Vector2(134, 88), COL_BG_ELEV, Color("#1f5a68"))
	_make_touch("brake", "PHANH", Vector2(144, 82), Color(0.24, 0.14, 0.14, 0.92), COL_CORAL)
	_make_touch("gas", "GA", Vector2(144, 82), Color(0.07, 0.38, 0.33, 0.94), COL_PRIMARY_HI)
	_make_touch("reverse", "LÙI", Vector2(144, 60), COL_BG_ELEV, Color("#1f5a68"))
	action_label = _make_touch("interact", "TÌM ĐƠN", Vector2(144, 60), COL_AMBER, COL_AMBER_HI, true)
	_steering_meter = _make_label(touch_controls, "VUỐT ĐỂ LÁI", 12, Color("#c4e7e7"), true)
	_steering_meter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	touch_controls.steering_changed.connect(func(value: float):
		_steering_meter.text = ("TRÁI %d%%" % roundi(-value * 100.0)) if value < -0.001 else (("PHẢI %d%%" % roundi(value * 100.0)) if value > 0.001 else "VUỐT ĐỂ LÁI"))
	touch_controls.set_enabled(false)
	player.touch_controls = touch_controls

func _make_touch(action: String, caption: String, btn_size: Vector2, idle_col: Color, active_col: Color, is_action: bool = false) -> Label:
	var card := PanelContainer.new()
	card.name = action
	card.size = btn_size
	card.custom_minimum_size = btn_size
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var steering_pad := action in ["steer_left","steer_right"]
	var normal_style := _style_box(Color(idle_col.r,idle_col.g,idle_col.b,.58), 24, 1, Color(.76,.9,.94,.54), 8, 5)
	var pressed_style := _style_box(Color(active_col.r,active_col.g,active_col.b,.88), 24, 2, Color.WHITE, 8, 5)
	if steering_pad:
		normal_style = _style_box(Color.TRANSPARENT, 0, 0, Color.TRANSPARENT, 0, 0)
		pressed_style = normal_style
	if is_action:
		_action_rect_style = normal_style
	card.add_theme_stylebox_override("panel", normal_style)
	touch_controls.add_child(card)
	var label := _make_label(card, caption, 14 if not is_action else 16, Color.WHITE, true)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM if action in ["gas","brake","reverse"] else VERTICAL_ALIGNMENT_CENTER
	var glyph: Control
	if action in ["gas","brake","reverse"]:
		glyph = TouchGlyphScript.new()
		glyph.name = "Glyph"
		glyph.kind = action
		card.add_child(glyph)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	touch_controls.register_pad(StringName(action), card)
	touch_controls.action_changed.connect(func(changed: StringName, pressed: bool):
		if changed == StringName(action):
			card.add_theme_stylebox_override("panel", pressed_style if pressed else normal_style)
			if is_instance_valid(glyph):
				glyph.pressed = pressed
				glyph.queue_redraw())
	_touch_buttons.append(card)
	return label

func _build_menu_layer() -> void:
	menu = Control.new()
	menu.name = "MenuLayer"
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu.mouse_filter = Control.MOUSE_FILTER_IGNORE
	safe.add_child(menu)

	menu_align_box = HBoxContainer.new()
	menu_align_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu_align_box.alignment = BoxContainer.ALIGNMENT_CENTER
	menu_align_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu.add_child(menu_align_box)

	menu_left_spacer = Control.new()
	menu_left_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu_left_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu_left_spacer.hide()
	menu_align_box.add_child(menu_left_spacer)

	var v_center := CenterContainer.new()
	v_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu_align_box.add_child(v_center)

	menu_panel = PanelContainer.new()
	menu_panel.add_theme_stylebox_override("panel", _style_box(COL_BG_DARK, 16, 2, COL_BORDER, 22, 16))
	v_center.add_child(menu_panel)

	menu_box = VBoxContainer.new()
	menu_box.custom_minimum_size = Vector2(480, 0)
	menu_box.add_theme_constant_override("separation", 10)
	menu_panel.add_child(menu_box)

func _build_job_popup() -> void:
	job_popup = Control.new()
	job_popup.name = "JobPopup"
	job_popup.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	job_popup.hide()
	safe.add_child(job_popup)

	var backdrop := Button.new()
	backdrop.name = "Backdrop"
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.flat = true
	var dim := StyleBoxFlat.new()
	dim.bg_color = Color(0.02, 0.06, 0.08, 0.62)
	backdrop.add_theme_stylebox_override("normal", dim)
	backdrop.add_theme_stylebox_override("hover", dim)
	backdrop.add_theme_stylebox_override("pressed", dim)
	backdrop.add_theme_stylebox_override("focus", dim)
	backdrop.pressed.connect(close_job_popup)
	job_popup.add_child(backdrop)

	var center := CenterContainer.new()
	center.name = "CenterContainer"
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	job_popup.add_child(center)

	var card := PanelContainer.new()
	card.name = "JobPopupCard"
	card.add_theme_stylebox_override("panel", _style_box(COL_BG_DARK, 16, 2, COL_BORDER, 20, 14))
	center.add_child(card)

	job_popup_box = VBoxContainer.new()
	job_popup_box.name = "JobPopupBox"
	job_popup_box.custom_minimum_size = Vector2(560, 0)
	job_popup_box.add_theme_constant_override("separation", 8)
	card.add_child(job_popup_box)

func open_job_popup() -> void:
	if GameState.has_active_order():
		show_message("Đang có đơn dở — giao xong đơn hiện tại rồi mới đổi nghề.")
		return
	if not GameState.can_switch_job():
		show_message("Đang trong ca làm — chỉ đổi nghề ở đầu ngày mới (06:30) hoặc tại Phòng trọ (18:00).")
		return
	if not is_instance_valid(job_popup):
		return
	_release_touch()
	if is_instance_valid(touch_controls):
		touch_controls.set_enabled(false)
	_rebuild_job_popup()
	job_popup.show()

func close_job_popup() -> void:
	if is_instance_valid(job_popup) and job_popup.visible:
		job_popup.hide()
	if is_instance_valid(touch_controls):
		touch_controls.set_enabled(GameState.running and (GameState.phase == "work" or (player.get_parent().has_method("is_on_foot") and player.get_parent().is_on_foot())))

func _job_summary_text(job_id: String) -> String:
	var cfg: Dictionary = Config.JOBS.get(job_id, {})
	var salary := int(cfg.get("salary", 0))
	var period := str(cfg.get("pay_period", "day"))
	var pay_txt := ""
	match period:
		"day": pay_txt = "Lương ngày %s" % _vnd(salary)
		"week": pay_txt = "Lương tuần %s (ngày 7, 14...)" % _vnd(salary)
		"gig": pay_txt = "+%s / chuyến • Hao xăng %.1f×" % [_vnd(salary), float(Config.job_value(job_id, "fuel_mult", 1.0))]
		"month_contract": pay_txt = "Hợp đồng tháng %s (ngày 30...)" % _vnd(salary)
	var need := float(Config.job_value(job_id, "min_stars", 0.0))
	var star_txt := "Mở sẵn" if need <= 0.0 else ("Yêu cầu %.1f★" % need)
	return "%s • %s" % [pay_txt, star_txt]

func _rebuild_job_popup() -> void:
	if not is_instance_valid(job_popup_box):
		return
	for node in job_popup_box.get_children():
		job_popup_box.remove_child(node)
		node.queue_free()

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	job_popup_box.add_child(head)
	_make_label(head, "CHỌN NHÁNH NGHỀ SHIPPER", 19, Color.WHITE, true)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	_make_label(head, "Uy tín ★ %.1f" % GameState.stars, 15, Color("#fbbf24"), true)

	var locked_order := GameState.has_active_order()
	var locked_shift := not GameState.can_switch_job()
	var sub_txt := "🔒 Đang có đơn dở — khóa đổi nghề để tránh lệch tiền/cọc." if locked_order else ("🔒 Đã vào ca — chỉ đổi nghề ở đầu ngày mới hoặc tại Phòng trọ." if locked_shift else "Chọn 1 trong 4 nhánh nghề trước khi vào ca (hoặc đổi tại Phòng trọ).")
	_make_label(job_popup_box, sub_txt, 13, Color("#fca5a5") if locked_shift else COL_MUTED)

	var grid := GridContainer.new()
	grid.name = "JobGrid"
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 8)
	job_popup_box.add_child(grid)

	for job_id: String in Config.JOBS:
		var cfg: Dictionary = Config.JOBS[job_id]
		if not bool(cfg.get("enabled", false)):
			continue
		var is_current := GameState.job == job_id
		var need := float(Config.job_value(job_id, "min_stars", 0.0))
		var enough_stars := GameState.stars >= need
		var item := PanelContainer.new()
		item.name = "JobCard_%s" % job_id
		item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var border_col := COL_PRIMARY_HI if is_current else COL_BORDER
		item.add_theme_stylebox_override("panel", _style_box(COL_BG_CARD, 11, 2 if is_current else 1, border_col, 12, 9))
		grid.add_child(item)

		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 5)
		item.add_child(box)
		_make_label(box, str(cfg.get("label", job_id)), 15, Color("#5eead4") if is_current else COL_TEXT, true)
		var desc := _make_label(box, _job_summary_text(job_id), 12, COL_MUTED)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

		var btn_caption := "✓ ĐANG CHẠY NGHỀ NÀY" if is_current else ("🔒 ĐANG CÓ ĐƠN DỞ" if locked_order else ("🔒 ĐANG TRONG CA" if locked_shift else ("CẦN %.1f★" % need if not enough_stars else "CHỌN NGHỀ NÀY")))
		var btn := _button_in(box, btn_caption, func():
			if GameState.set_job(job_id, true):
				close_job_popup()
			else:
				_rebuild_job_popup(), is_current, is_current or locked_shift or not enough_stars)
		btn.name = "Select_%s" % job_id
		btn.custom_minimum_size.y = 34
		btn.add_theme_font_size_override("font_size", 13)

	var close_btn := _button_in(job_popup_box, "ĐÓNG", close_job_popup, false)
	close_btn.name = "CloseJobPopup"
	close_btn.custom_minimum_size.y = 38

func _build_dialogue_box() -> void:
	dialogue_panel = PanelContainer.new()
	dialogue_panel.name = "DialogueBox"
	dialogue_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	dialogue_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	dialogue_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	dialogue_panel.offset_left = -210
	dialogue_panel.offset_right = 210
	dialogue_panel.offset_bottom = -48
	dialogue_panel.custom_minimum_size = Vector2(320, 0)
	dialogue_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dialogue_style = _style_box(Color(0.06, 0.14, 0.19, 0.94), 12, 2, Color("#2dd4bf"), 14, 8)
	dialogue_panel.add_theme_stylebox_override("panel", dialogue_style)
	dialogue_panel.hide()
	safe.add_child(dialogue_panel)

	var vbox := VBoxContainer.new()
	vbox.name = "VBoxContainer"
	vbox.add_theme_constant_override("separation", 3)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dialogue_panel.add_child(vbox)

	dialogue_speaker_label = _make_label(vbox, "", 13, Color("#fde68a"), true)
	dialogue_speaker_label.name = "SpeakerLabel"
	dialogue_speaker_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dialogue_line_label = _make_label(vbox, "", 14, COL_TEXT)
	dialogue_line_label.name = "LineLabel"
	dialogue_line_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dialogue_line_label.custom_minimum_size.x = 260

func show_npc_dialogue(payload: Dictionary) -> void:
	if not is_instance_valid(dialogue_panel) or payload.is_empty():
		return
	var line := str(payload.get("line", ""))
	if line.is_empty():
		return
	var ctx := str(payload.get("context", "customer"))
	var speaker := str(payload.get("speaker", RpgData.dialogue_speaker(ctx)))
	var rep_delta := int(payload.get("rep_delta", 0))
	var accent := Color("#2dd4bf")
	var icon := "💬"
	match ctx:
		"restaurant":
			accent = Color("#f59e0b")
			icon = "🍜"
		"customer":
			accent = Color("#2dd4bf")
			icon = "📦"
		"road_user":
			accent = Color("#fb923c")
			icon = "🛵"
		"police":
			accent = Color("#60a5fa")
			icon = "👮"
		"mechanic":
			accent = Color("#38bdf8")
			icon = "🔧"
		"environment":
			accent = Color("#94a3b8")
			icon = "🌧"
	var rep_txt := ""
	if rep_delta > 0:
		rep_txt = "  •  +%d quan hệ" % rep_delta
	elif rep_delta < 0:
		rep_txt = "  •  %d quan hệ" % rep_delta
	dialogue_speaker_label.text = "%s %s%s" % [icon, speaker, rep_txt]
	dialogue_speaker_label.add_theme_color_override("font_color", accent)
	var extra := str(payload.get("extra_note", ""))
	dialogue_line_label.text = "“%s”" % line + ("\n" + extra if not extra.is_empty() else "")
	# One shared banner slot: no stacked dialogue and toast over the road.
	if notification_panel.visible and _notice_seconds > 0.0:
		_pending_notice = notification.text
	notification_panel.hide()
	_notice_seconds = 0.0
	if dialogue_style != null:
		dialogue_style.border_color = accent
	dialogue_panel.modulate.a = 1.0
	dialogue_panel.show()
	_dialogue_seconds = maxf(2.0, float(payload.get("duration", 4.8)))

func _build_notification_toast() -> void:
	notification_panel = PanelContainer.new()
	notification_panel.name = "Message"
	notification_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	notification_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	notification_panel.offset_left = -200
	notification_panel.offset_right = 200
	notification_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	notification_panel.offset_bottom = -48
	notification_panel.custom_minimum_size = Vector2(240, 0)
	notification_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	notification_panel.add_theme_stylebox_override("panel", _style_box(Color(0.08, 0.20, 0.25, 0.95), 18, 2, Color("#fbbf24"), 16, 7))
	notification_panel.hide()
	safe.add_child(notification_panel)

	notification = _make_label(notification_panel, "", 15, Color("#fffbeb"), true)
	notification.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	notification.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notification.custom_minimum_size.x = 260

# Project the platform safe rectangle into the same logical canvas as the HUD.
# Intersect before applying insets: a host may already inset/letterbox the game window.
static func safe_rect_for(view: Rect2, screen_safe: Rect2, canvas_to_screen: Transform2D, mobile: bool) -> Rect2:
	var aspect := view.size.x / maxf(1.0, view.size.y)
	# Reliable even when a LiveContainer host reports no cutout, or a stale portrait rect.
	var wide := clampf((aspect - 1.78) / 0.34, 0.0, 1.0) if mobile else 0.0
	var horizontal := lerpf(20.0, 88.0, wide)
	var bottom := lerpf(16.0, 40.0, wide) if mobile else 12.0
	var padded := Rect2(view.position + Vector2(horizontal, 12.0), view.size - Vector2(horizontal * 2.0, 12.0 + bottom))
	if screen_safe.has_area() and not is_zero_approx(canvas_to_screen.determinant()):
		var projected: Rect2 = canvas_to_screen.affine_inverse() * screen_safe
		var clipped := view.intersection(projected)
		# Reject portrait/point-vs-pixel/stale coordinates that crop most of the game.
		if clipped.size.x >= view.size.x * 0.65 and clipped.size.y >= view.size.y * 0.65:
			return padded.intersection(clipped)
	return padded

func _on_viewport_resized() -> void:
	_release_touch()
	_layout_safe()

func _layout_safe() -> void:
	if not is_instance_valid(safe):
		return
	var mobile := OS.has_feature("mobile") or safe_area_override.has_area()
	# Keep the project's canvas scaling constant through startup/resume. Switching
	# aspect policy while the iOS drawable is resizing causes extra resize cycles.
	var view := get_viewport().get_visible_rect()
	if not view.has_area():
		return
	var screen_safe := safe_area_override if safe_area_override.has_area() else DisplayServer.get_display_safe_area()
	var rect := safe_rect_for(view, Rect2(screen_safe) if mobile else Rect2(), get_viewport().get_screen_transform(), mobile)
	if rect == _last_safe_rect:
		return
	_last_safe_rect = rect
	_release_touch()
	safe.offset_left = rect.position.x - view.position.x
	safe.offset_top = rect.position.y - view.position.y
	safe.offset_right = rect.end.x - view.end.x
	safe.offset_bottom = rect.end.y - view.end.y
	_position_controls.call_deferred()

func _position_controls() -> void:
	if not is_instance_valid(safe) or _touch_buttons.size() != 6:
		return
	var s := safe.size
	if s.x <= 0.0 or s.y <= 0.0:
		return
	# Additional inward grip margin after the projected OS safe rectangle (or fallback).
	var inset := 12.0
	var scale := float(GameSettings.values.button_size)
	# Respect real screen bounds even at largest preference and narrower safe rect.
	scale = minf(scale, maxf(0.6, (s.x - 2.0 * inset - 110.0) / 620.0))
	var sizes := [Vector2(134, 88),Vector2(134, 88),Vector2(144, 82),Vector2(144, 82),Vector2(144, 60),Vector2(144, 60)]
	for i in _touch_buttons.size():
		var pad := _touch_buttons[i]
		pad.custom_minimum_size = sizes[i] * scale
		pad.size = sizes[i] * scale
		pad.get_child(0).add_theme_font_size_override("font_size",roundi((16.0 if i==5 else 14.0)*scale))
	var bottom_y := maxf(0.0, s.y - (108.0 + float(GameSettings.values.control_lift)) * scale)
	_touch_buttons[0].position = Vector2(inset, bottom_y)
	_touch_buttons[1].position = Vector2(inset + 146.0 * scale, bottom_y)
	_touch_buttons[2].position = Vector2(s.x - 300.0 * scale - inset, bottom_y)
	_touch_buttons[3].position = Vector2(s.x - 144.0 * scale - inset, bottom_y)
	_touch_buttons[4].position = Vector2(s.x - 300.0 * scale - inset, bottom_y - 72.0 * scale)
	_touch_buttons[5].position = Vector2(s.x - 144.0 * scale - inset, bottom_y - 72.0 * scale)
	if is_instance_valid(_steering_meter):
		_steering_meter.position = Vector2(inset, bottom_y - 28.0)
		_steering_meter.size = Vector2(280.0 * scale, 24.0)
	# On a narrow safe rect, dock both banners above the pads. Otherwise use the
	# center lane between pads and above the speed pill.
	var available := s.x - 2.0 * (300.0 * scale + inset + 8.0)
	var wide := available >= 320.0
	var width := minf(420.0, available) if wide else minf(420.0, s.x - 24.0)
	var dock := -48.0 if wide else -(194.0+float(GameSettings.values.control_lift)) * scale
	for panel: PanelContainer in [dialogue_panel, notification_panel]:
		if not is_instance_valid(panel):
			continue
		panel.offset_left = -width * 0.5
		panel.offset_right = width * 0.5
		panel.offset_top = dock
		panel.offset_bottom = dock
	if is_instance_valid(minimap_card):
		minimap_card.offset_left = -204
		minimap_card.offset_right = 0
		minimap_card.offset_top = 0
	touch_controls.queue_redraw()

func _set_menu_dock_right(dock_right: bool, min_width: float = 480.0) -> void:
	menu_left_spacer.visible = dock_right
	menu_align_box.alignment = BoxContainer.ALIGNMENT_END if dock_right else BoxContainer.ALIGNMENT_CENTER
	menu_box.custom_minimum_size.x = min_width

func _clear_menu() -> void:
	for node in menu_box.get_children():
		menu_box.remove_child(node)
		node.queue_free()

func _menu_header(title: String, subtitle: String = "") -> void:
	var t := _make_label(menu_box, title, 24, Color.WHITE, true)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if not subtitle.is_empty():
		var sub := _make_label(menu_box, subtitle, 14, COL_MUTED)
		sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func _button_in(parent: Node, text_val: String, callback: Callable, primary: bool = false, disabled: bool = false) -> Button:
	var button := Button.new()
	button.text = text_val
	button.custom_minimum_size.y = 42
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.disabled = disabled
	var bg := COL_PRIMARY if primary else COL_BG_ELEV
	var hi := COL_PRIMARY_HI if primary else Color("#244b59")
	_apply_button_theme(button, bg, hi, 16)
	button.pressed.connect(callback)
	parent.add_child(button)
	return button

func _line_in(parent: Node, hint: String, value: String, limit: int) -> LineEdit:
	var field := LineEdit.new()
	field.placeholder_text = hint
	field.text = value
	field.max_length = limit
	field.custom_minimum_size.y = 40
	field.add_theme_font_size_override("font_size", 16)
	field.add_theme_color_override("font_color", COL_TEXT)
	field.add_theme_stylebox_override("normal", _style_box(Color(0.05, 0.11, 0.15, 0.95), 9, 1, COL_BORDER, 12, 7))
	field.add_theme_stylebox_override("focus", _style_box(Color(0.07, 0.15, 0.20, 0.98), 9, 2, Color("#5eead4"), 12, 7))
	parent.add_child(field)
	return field

func _choice_in(parent: Node, items: Array) -> OptionButton:
	var field := OptionButton.new()
	field.custom_minimum_size.y = 40
	_apply_button_theme(field, Color(0.06, 0.14, 0.19, 0.95), Color("#1b3a46"), 16)
	for item in items:
		field.add_item(str(item))
	parent.add_child(field)
	return field

func _vnd(amount: int) -> String:
	var neg := amount < 0
	var s := str(absi(amount))
	var out := ""
	var count := 0
	for i in range(s.length() - 1, -1, -1):
		if count > 0 and count % 3 == 0:
			out = "." + out
		out = s[i] + out
		count += 1
	return ("-" if neg else "") + out + " đ"

func _start_screen() -> void:
	touch_controls.set_enabled(false)
	work_ui.hide()
	menu.show()
	_menu_settings_btn.show()
	_set_menu_dock_right(false, 470.0)
	_clear_menu()
	_menu_header("1 NGÀY LÀM SHIPPER SÀI GÒN", "Mô phỏng giao hàng offline • Sài Gòn 3D")

	if GameState.has_character():
		var p := GameState.profile
		var info := PanelContainer.new()
		info.add_theme_stylebox_override("panel", _style_box(COL_BG_CARD, 11, 1, COL_BORDER, 14, 10))
		menu_box.add_child(info)
		var lbl := _make_label(info, "%s • Biển số %s\nNgày %d • Ví %s • ★ %.1f" % [
			str(p.get("name", "")), str(p.get("plate", "")), GameState.day, _vnd(GameState.money), GameState.stars
		], 15, COL_TEXT)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	else:
		var intro_tip := "Vuốt tay lái bên trái • Ga / phanh / lùi bên phải.\nChạm nút tương tác khi đến nơi; ca kết thúc lúc 17:00."
		if not OS.has_feature("mobile"): intro_tip += "\nBàn phím tùy chọn: W/A/S/D, R lùi, E tương tác."
		var tip := _make_label(menu_box, intro_tip, 14, COL_MUTED)
		tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	if bool(ProjectSettings.get_setting("shipper/qa/osm_city_default",false)):
		var credit := _make_label(menu_box,"ĐƯỜNG PHỐ SÀI GÒN • © OpenStreetMap contributors (ODbL)\nopenstreetmap.org/copyright",12,COL_MUTED)
		credit.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_button_in(menu_box, "TIẾP TỤC CA LÀM" if GameState.has_character() else "BẮT ĐẦU TẠO HỒ SƠ", func():
		if GameState.has_character():
			GameState.resume_game()
		else:
			_character_screen(), true)

func _character_screen() -> void:
	_set_menu_dock_right(false, 560.0)
	_clear_menu()
	_menu_header("HỒ SƠ SHIPPER MỚI", "Chọn hồ sơ & nhánh nghề trước khi vào ca (chỉ đổi lại ở Phòng trọ hoặc đầu ngày mới)")

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 8)
	menu_box.add_child(grid)

	var col_a := VBoxContainer.new()
	col_a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col_a.add_theme_constant_override("separation", 4)
	grid.add_child(col_a)
	_make_label(col_a, "Tên tài xế", 13, COL_MUTED)
	var name_field := _line_in(col_a, "VD: Minh Khôi", "", 24)

	var col_b := VBoxContainer.new()
	col_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col_b.add_theme_constant_override("separation", 4)
	grid.add_child(col_b)
	_make_label(col_b, "Biển số xe", 13, COL_MUTED)
	var plate := _line_in(col_b, "59-X1 12345", "59-X1 12345", 16)

	var col_c := VBoxContainer.new()
	col_c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col_c.add_theme_constant_override("separation", 4)
	grid.add_child(col_c)
	_make_label(col_c, "Màu áo khoác", 13, COL_MUTED)
	var shirt := _choice_in(col_c, Config.SHIRT_COLORS.keys())

	var col_d := VBoxContainer.new()
	col_d.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col_d.add_theme_constant_override("separation", 4)
	grid.add_child(col_d)
	_make_label(col_d, "Quê quán / Xuất thân", 13, COL_MUTED)
	var origin := _choice_in(col_d, Config.ORIGINS)

	var job_ids: Array[String] = []
	var job_labels: Array[String] = []
	for job_id: String in Config.JOBS:
		if not bool(Config.JOBS[job_id].enabled):
			continue
		job_ids.append(job_id)
		var need := float(Config.job_value(job_id, "min_stars", 0.0))
		job_labels.append("%s%s" % [str(Config.JOBS[job_id].label), "" if need <= 0.0 else " (%.1f★)" % need])
	var job_col := VBoxContainer.new()
	job_col.add_theme_constant_override("separation", 4)
	menu_box.add_child(job_col)
	_make_label(job_col, "Nhánh nghề khởi điểm trước khi vào ca (4 nhánh)", 13, Color("#fde68a"))
	var job_choice := _choice_in(job_col, job_labels)
	job_choice.name = "InitialJobChoice"
	var job_desc := _make_label(job_col, _job_summary_text(job_ids[0]) if not job_ids.is_empty() else "", 12, COL_MUTED)
	job_desc.name = "InitialJobSummary"
	job_choice.item_selected.connect(func(idx: int):
		if idx >= 0 and idx < job_ids.size():
			job_desc.text = _job_summary_text(job_ids[idx]))

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	menu_box.add_child(actions)
	_button_in(actions, "QUAY LẠI", _start_screen, false)
	_button_in(actions, "NHẬN XE • VÀO CA", func():
		var picked_job := job_ids[job_choice.selected] if job_choice.selected >= 0 and job_choice.selected < job_ids.size() else "food_shipper"
		if GameState.create_character(name_field.text, shirt.get_item_text(shirt.selected), plate.text, origin.get_item_text(origin.selected), picked_job):
			GameState.resume_game()
		else:
			show_message("Vui lòng nhập tên và biển số hợp lệ."), true)

func _show_phase(phase: String) -> void:
	_release_touch()
	if is_instance_valid(job_popup) and job_popup.visible:
		job_popup.hide()
	if is_instance_valid(dialogue_panel) and phase not in ["morning", "work"]:
		dialogue_panel.hide()
		_dialogue_seconds = 0.0
		_flush_pending_notice()
	work_ui.visible = phase in ["morning", "work"]
	_menu_settings_btn.visible = not work_ui.visible
	menu.visible = phase in ["summary", "room"]
	touch_controls.set_enabled(phase == "work")
	_refresh()
	if phase == "summary":
		_summary()
	elif phase == "room":
		_room()

func _release_touch() -> void:
	if is_instance_valid(touch_controls):
		touch_controls.release_all()

func _summary() -> void:
	_set_menu_dock_right(false, 520.0)
	_clear_menu()
	var ledger := GameState.ledger
	_menu_header("CHỐT SỔ CUỐI CA • NGÀY %d" % GameState.day, "17:00 khóa đơn • 18:00 tự động về phòng trọ")

	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _style_box(COL_BG_CARD, 12, 1, COL_BORDER, 16, 12))
	menu_box.add_child(card)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 20)
	grid.add_theme_constant_override("v_separation", 6)
	card.add_child(grid)

	_stat_pair(grid, "Đơn hoàn thành", "%d đơn" % int(ledger.completed), Color("#4ade80"))
	_stat_pair(grid, "Đơn trễ / hủy", "%d đơn" % int(ledger.failed), Color("#f87171") if int(ledger.failed) > 0 else COL_MUTED)
	_stat_pair(grid, "Lương cứng ngày", _vnd(int(ledger.salary)), COL_TEXT)
	_stat_pair(grid, "Công chạy đơn", _vnd(int(ledger.delivery)), COL_TEXT)
	_stat_pair(grid, "Tiền tip khách", _vnd(int(ledger.tips)), Color("#fbbf24"))
	_stat_pair(grid, "Tiền phạt", "-%s" % _vnd(int(ledger.penalty)) if int(ledger.penalty) > 0 else "0 đ", Color("#f87171") if int(ledger.penalty) > 0 else COL_MUTED)

	var story := GameState.daily_story
	var story_done := bool(story.get("completed", false))
	var story_lbl := _make_label(menu_box, "Sự kiện ngày: %s (%s)  •  Chuỗi ca sạch: %d ngày" % [
		str(story.get("title", "Ca thường")),
		"✓ Hoàn thành" if story_done else "Chưa đạt",
		GameState.shift_streak
	], 13, Color("#4ade80") if story_done else COL_MUTED)
	story_lbl.name = "StorySummaryLabel"
	story_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	var wallet := _make_label(menu_box, "Số dư ví hiện tại: %s" % _vnd(GameState.money), 18, Color("#5eead4"), true)
	wallet.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_button_in(menu_box, "VỀ PHÒNG TRỌ NGAY (18:00)", func():
		GameState.advance_clock(Config.HOME_MINUTE - GameState.minute), true)

func _stat_pair(grid: GridContainer, label_txt: String, val_txt: String, val_col: Color) -> void:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(row)
	_make_label(row, label_txt, 15, COL_MUTED)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	_make_label(row, val_txt, 15, val_col, true)

func _room() -> void:
	# Neo bảng điều khiển sang bên phải để lộ trọn vẹn cảnh phòng trọ 3D bên trái màn hình landscape.
	var avail_w := safe.size.x if is_instance_valid(safe) and safe.size.x > 0 else 1220.0
	var panel_w := clampf(avail_w * 0.47, 480.0, 565.0)
	_set_menu_dock_right(true, panel_w)
	_clear_menu()

	var top_bar := HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 10)
	menu_box.add_child(top_bar)
	_make_label(top_bar, "PHÒNG TRỌ • NGÀY %d" % GameState.day, 21, Color.WHITE, true)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_bar.add_child(sp)
	_make_label(top_bar, "Ví: %s" % _vnd(GameState.money), 18, Color("#5eead4"), true)

	var cap := Config.fuel_capacity(int(GameState.upgrades.fuel_tank))
	var debt_txt := ("  •  Nợ trọ: %s" % _vnd(GameState.rent_debt)) if GameState.rent_debt > 0 else ("  •  Kỳ trọ ngày %d" % (( ((GameState.day - 1) / 30) + 1) * 30))
	_make_label(menu_box, "Thể lực %d%%  •  Tinh thần %d%%  •  Xăng %.1f/%.1fL%s" % [
		roundi(GameState.stamina), roundi(GameState.morale), GameState.fuel, cap, debt_txt
	], 14, Color("#fde68a") if GameState.rent_debt > 0 else COL_MUTED)

	# Chọn 4 nhánh nghề (Giao đồ ăn / COD tuần / ba gác / Hỏa tốc VIP): đổi khi ở Phòng trọ / đầu ngày mới.
	var job_row := HBoxContainer.new()
	job_row.name = "JobRow"
	job_row.add_theme_constant_override("separation", 6)
	menu_box.add_child(job_row)
	_make_label(job_row, "NGHỀ", 13, COL_MUTED)
	var locked_order := GameState.has_active_order()
	for job_id: String in Config.JOBS:
		if not bool(Config.JOBS[job_id].enabled):
			continue
		var need := float(Config.job_value(job_id, "min_stars", 0.0))
		var is_current: bool = GameState.job == job_id
		var short: String = str(Config.JOBS[job_id].label).split(" (")[0]
		var jb := _button_in(job_row, ("✓ " if is_current else "") + short + ("" if need <= 0.0 else " %.1f★" % need), GameState.set_job.bind(job_id), is_current, is_current or locked_order or GameState.stars < need)
		jb.name = "RoomJob_%s" % job_id
		jb.custom_minimum_size.y = 32
		jb.add_theme_font_size_override("font_size", 12)
	var gplx_max := RpgData.license_points_max()
	_make_label(menu_box, "Xe %d%% (Lốp %d • Phanh %d • Máy %d • Thùng %d)  •  GPLX %d/%d  •  CSGT %d/%d" % [
		roundi(GameState.bike_condition),
		roundi(GameState.part_condition("tires")),
		roundi(GameState.part_condition("brake_pads")),
		roundi(GameState.part_condition("engine")),
		roundi(GameState.part_condition("cargo_box")),
		GameState.license_points, gplx_max,
		GameState.traffic_warnings, int(Config.POLICE.warn_limit)
	], 12, COL_MUTED)
	var rel_lbl := _make_label(menu_box, "Quan hệ: Quán %d • Khách %d • CSGT %d • Thợ %d  •  Chuỗi ca: %d" % [
		GameState.npc_relation("restaurant"),
		GameState.npc_relation("customer"),
		GameState.npc_relation("police"),
		GameState.npc_relation("mechanic"),
		GameState.shift_streak
	], 12, Color("#93c5fd"))
	rel_lbl.name = "NpcRelationsLabel"

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 12)
	menu_box.add_child(cols)

	# Cột trái: Sinh hoạt, đổ xăng, trả nợ trọ.
	var left_col := VBoxContainer.new()
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.add_theme_constant_override("separation", 6)
	cols.add_child(left_col)
	_make_label(left_col, "SINH HOẠT & XE", 13, COL_MUTED)

	for action: String in ["meal", "coffee", "hangout"]:
		var title_map := {
			"meal": "Ăn cơm tấm (+30% sức)",
			"coffee": "Cà phê sữa (+20% tinh thần)",
			"hangout": "Nhậu lai rai (+40% tinh thần)"
		}
		var cost := int(Config.LIVING[action])
		var full: bool = (action == "meal" and GameState.stamina >= 100.0) or (action != "meal" and GameState.morale >= 100.0)
		var btn := _button_in(left_col, "%s • %dk" % [title_map[action], cost / 1000], GameState.living_action.bind(action), false, full)
		btn.custom_minimum_size.y = 36
		btn.add_theme_font_size_override("font_size", 14)

	var fuel_price_k := roundi(float(RpgData.fuel_price_per_liter()) / 1000.0)
	var refuel_btn := _button_in(left_col, "Đổ đầy bình (%dk/L)" % fuel_price_k, GameState.refuel, false, GameState.fuel >= cap - 0.01)
	refuel_btn.custom_minimum_size.y = 36
	refuel_btn.add_theme_font_size_override("font_size", 14)

	var rent_label := "Trả nợ trọ (%s)" % _vnd(GameState.rent_debt) if GameState.rent_debt > 0 else "Tiền trọ: Không nợ"
	var rent_btn := _button_in(left_col, rent_label, GameState.living_action.bind("rent"), false, GameState.rent_debt <= 0)
	rent_btn.custom_minimum_size.y = 36
	rent_btn.add_theme_font_size_override("font_size", 14)

	# Cột phải: 4 hạng mục nâng cấp xe & đồ nghề.
	var right_col := VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.add_theme_constant_override("separation", 6)
	cols.add_child(right_col)
	_make_label(right_col, "NÂNG CẤP ĐỒ NGHỀ", 13, COL_MUTED)

	for id: String in Config.UPGRADES:
		var level := int(GameState.upgrades[id])
		var max_lv: int = Config.UPGRADES[id]["prices"].size()
		var price := Config.upgrade_price(id, level)
		var price_txt := "Đã tối đa" if price < 0 else ("%dk" % (price / 1000))
		var up_btn := _button_in(right_col, "%s (Lv.%d/%d) • %s" % [
			Config.UPGRADES[id].label, level, max_lv, price_txt
		], GameState.buy_upgrade.bind(id), false, price < 0)
		up_btn.custom_minimum_size.y = 36
		up_btn.add_theme_font_size_override("font_size", 14)

	var sleep_btn := _button_in(menu_box, "NGỦ NGHỈ • SANG NGÀY MỚI (06:30)", GameState.sleep_next_day, true)
	sleep_btn.custom_minimum_size.y = 42

func _refresh() -> void:
	if not is_instance_valid(day_clock_label):
		return
	if GameState.running and GameState.phase == "room":
		_room()
	if is_instance_valid(job_popup) and job_popup.visible:
		if not GameState.can_switch_job():
			close_job_popup()
		else:
			_rebuild_job_popup()
	_update_work()

func _update_work() -> void:
	if not is_instance_valid(player) or not work_ui.visible:
		return
	day_clock_label.text = "NGÀY %d  •  %s" % [GameState.day, Config.clock_text(GameState.minute)]
	weather_label.text = "🌧 MƯA" if GameState.rain else "☀ NẮNG"
	weather_label.add_theme_color_override("font_color", Color("#7dd3fc") if GameState.rain else Color("#fde68a"))
	stars_label.text = "★ %.1f" % GameState.stars
	money_label.text = _vnd(GameState.money)
	if is_instance_valid(job_button):
		var can_switch := GameState.can_switch_job()
		job_button.disabled = not can_switch
		job_button.text = "NGHỀ" if can_switch else "🔒 NGHỀ"
		if GameState.has_active_order():
			job_button.tooltip_text = "Đang có đơn dở — giao xong mới đổi nghề"
		elif not can_switch:
			job_button.tooltip_text = "Đang trong ca làm — chỉ đổi nghề ở đầu ngày mới hoặc Phòng trọ"
		else:
			job_button.tooltip_text = "Đang chạy: %s" % str(Config.JOBS.get(GameState.job, {}).get("label", GameState.job))

	stamina_bar.value = GameState.stamina
	stamina_val.text = "%d%%" % roundi(GameState.stamina)
	morale_bar.value = GameState.morale
	morale_val.text = "%d%%" % roundi(GameState.morale)

	var cap := Config.fuel_capacity(int(GameState.upgrades.fuel_tank))
	fuel_bar.max_value = cap
	fuel_bar.value = GameState.fuel
	fuel_val.text = "%.1fL" % GameState.fuel
	if fuel_fill_style != null:
		fuel_fill_style.bg_color = COL_CORAL if GameState.fuel < 0.55 else Color("#f59e0b")

	if is_instance_valid(vehicle_status_label):
		var t_c := GameState.part_condition("tires")
		var b_c := GameState.part_condition("brake_pads")
		var e_c := GameState.part_condition("engine")
		var x_c := GameState.part_condition("cargo_box")
		var min_part := minf(minf(t_c, b_c), minf(e_c, x_c))
		var g_max := RpgData.license_points_max()
		vehicle_status_label.text = "Xe %d%% (Lốp %d • Phanh %d • Máy %d • Thùng %d)  •  GPLX %d/%d" % [
			roundi(GameState.bike_condition), roundi(t_c), roundi(b_c), roundi(e_c), roundi(x_c),
			GameState.license_points, g_max
		]
		var st_col := COL_MUTED
		if min_part < 15.0 or GameState.license_points == 0:
			st_col = Color("#fca5a5")
		elif min_part < 40.0 or GameState.license_points <= 6:
			st_col = Color("#fde68a")
		vehicle_status_label.add_theme_color_override("font_color", st_col)

	var kmh := roundi(absf(float(player.get("speed"))) * 3.6)
	speed_label.text = "%d km/h%s" % [kmh, " • Đường trơn" if GameState.rain else ""]

	var order := GameState.order
	var phone_stage := str(order.get("stage",GameState.phase))
	if phone_stage != _last_phone_stage:
		# New offers and work/morning transitions must never be hidden by a previous toggle.
		order_card.show()
		if is_instance_valid(_phone_btn): _phone_btn.text="ẨN ĐƠN"
		_last_phone_stage=phone_stage
	start_shift_button.visible = GameState.phase == "morning"
	if GameState.phase == "morning":
		quality_row.hide()
		var story := GameState.daily_story
		order_stage_badge.text = "CA SÁNG • NGÀY %d" % GameState.day
		order_stage_badge.add_theme_color_override("font_color", Color("#fde68a"))
		order_deadline_label.text = "07:00 mở app"
		order_title_label.text = str(story.get("title", "Chuẩn bị vào ca giao hàng"))
		order_detail_label.text = str(story.get("summary", "Làm quen tay lái hoặc đổ thêm xăng trước giờ cao điểm."))
		nav_direction_label.text = "Bấm ĐI LẤY XE để bắt đầu"
		order_card_style.border_color = COL_BORDER
	elif order.is_empty():
		quality_row.hide()
		order_stage_badge.text = "ĐANG QUÉT ĐƠN"
		order_stage_badge.add_theme_color_override("font_color", COL_MUTED)
		order_deadline_label.text = ""
		order_title_label.text = "Đang tìm đơn quanh khu vực..."
		order_detail_label.text = "Chạy dạo trên phố hoặc chờ thông báo đơn mới."
		action_label.text = "TÌM ĐƠN"
		if minimap_ctrl.has_destination:
			var delta: Vector3 = minimap_ctrl.destination - player.global_position
			nav_direction_label.text = ("✓ ĐẾN NƠI" if delta.length() < 5.0 else minimap_ctrl.guidance_text())
		else:
			nav_direction_label.text = "Đang chờ đơn..."
		order_card_style.border_color = COL_BORDER
		if _action_rect_style != null:
			_action_rect_style.bg_color = COL_BG_ELEV
			_action_rect_style.border_color = COL_BORDER
	elif order.stage == "offer":
		quality_row.hide()
		order_stage_badge.text = "🔔 ĐƠN ĐỀ NGHỊ MỚI"
		order_stage_badge.add_theme_color_override("font_color", Color("#fbbf24"))
		order_deadline_label.text = "Hẹn %s" % Config.clock_text(float(order.deadline))
		order_title_label.text = "%s → %s" % [Config.stop_name(int(order.from)), Config.order_destination_label(order)]
		order_detail_label.text = "%.1f km  •  Công %s  •  Tip tối đa %s" % [
			float(order.km), _vnd(int(order.pay)), _vnd(int(order.tip))
		]
		if order.has("item_name"):order_detail_label.text=str(order.item_name)+" • "+order_detail_label.text
		action_label.text = "NHẬN ĐƠN"
		nav_direction_label.text = "Xem lộ trình • Nhấn NHẬN"
		order_card_style.border_color = Color("#f59e0b")
		if _action_rect_style != null:
			_action_rect_style.bg_color = COL_AMBER
			_action_rect_style.border_color = Color("#fde68a")
	else:
		var index: int = orders.target_index()
		if index < 0:
			return
		var is_pickup := str(order.stage) == "pickup"
		var target := Config.stop_position(index)
		var difference := target - player.position
		var dist := Vector2(difference.x, difference.z).length()
		var in_range := Config.is_at_delivery_stop(index,player.position)
		# Nhãn lấy từ NavHint (debounce) của minimap để đồng bộ với mũi tên trên bản đồ.
		var dir_arrow: String = minimap_ctrl.guidance_text() if is_instance_valid(minimap_ctrl) else "ĐANG TÌM ĐƯỜNG"
		if is_instance_valid(minimap_ctrl) and not minimap_ctrl.route_valid:
			dir_arrow = "VỀ ĐƯỜNG ĐƯỢC PHÉP"

		order_stage_badge.text = ("ĐẾN QUÁN LẤY MÓN" if GameState.job=="food_shipper" else "ĐẾN CỬA TIỆM LẤY HÀNG") if is_pickup else "ĐANG GIAO KHÁCH"
		order_stage_badge.add_theme_color_override("font_color", Color("#fbbf24") if is_pickup else Color("#5eead4"))
		order_deadline_label.text = "Hẹn %s" % Config.clock_text(float(order.deadline))
		order_title_label.text = Config.stop_name(index) if is_pickup else Config.order_destination_label(order)
		order_detail_label.text = ("Cách %.0fm  •  %s" % [dist, "Đã vào điểm dừng!" if in_range else dir_arrow])
		if order.has("item_name"):order_detail_label.text=str(order.item_name)+" • "+order_detail_label.text

		quality_row.visible = not is_pickup
		if not is_pickup:
			hot_bar.value = float(order.hot)
			hot_val.text = "%d%%" % roundi(float(order.hot))
			integrity_bar.value = float(order.integrity)
			integrity_val.text = "%d%%" % roundi(float(order.integrity))

		nav_direction_label.text = ("✓ ĐẾN NƠI (%.0fm)" % dist) if in_range else dir_arrow
		var verb:="LẤY " if is_pickup else "GIAO "
		action_label.text=("✓ " if in_range else "")+verb+("MÓN" if GameState.job=="food_shipper" else "HÀNG")
		var city:Node=get_tree().current_scene.get_node_or_null("City") if get_tree().current_scene!=null else null
		if in_range and city!=null and city.has_method("delivery_spoken") and not city.delivery_spoken(index,str(order.stage)):
			action_label.text="NÓI CHUYỆN"
		if in_range and absf(player.speed)>.8:
			action_label.text="DỪNG XE"
		var accent := Color("#f59e0b") if is_pickup else COL_PRIMARY_HI
		order_card_style.border_color = accent
		if _action_rect_style != null:
			_action_rect_style.bg_color = accent if in_range else Color(0.14, 0.28, 0.34, 0.94)
			_action_rect_style.border_color = Color.WHITE if in_range else accent

	if is_instance_valid(action_label):
		var can_interact := str(order.get("stage", "")) == "offer"
		var idx: int = orders.target_index()
		if idx >= 0:
			can_interact = can_interact or Config.is_at_delivery_stop(idx,player.position)
		action_label.get_parent().visible = GameState.phase == "work" and (can_interact or not _nearby_service(player.position).is_empty())
	if GameState.phase == "work" and str(order.get("stage", "")) != "offer" and is_instance_valid(player):
		var svc := _nearby_service(player.position)
		if not svc.is_empty():
			var svc_labels := {"gas": "⛽ ĐỔ XĂNG", "repair": "🔧 SỬA XE", "room": "🏠 NGHỈ TRƯA"}
			action_label.text = str(svc_labels.get(svc, "DỊCH VỤ"))
			if _action_rect_style != null:
				var scol := Color(str(Config.SERVICES[svc].color))
				_action_rect_style.bg_color = scol.darkened(0.25)
				_action_rect_style.border_color = Color.WHITE

	# View controls and actual foot interaction, independent of the parked bike HUD.
	var world:=player.get_parent()
	var walking:bool=world.is_on_foot() if world.has_method("is_on_foot") else false
	camera_view_btn.text="GÓC 1" if world.has_method("camera_is_first") and world.camera_is_first() else "GÓC 3"
	vehicle_mount_btn.text="LÊN XE" if walking else ("LẤY XE" if GameState.phase=="morning" else "XUỐNG")
	if touch_controls.walking != walking:
		touch_controls.set_walking(walking)
	if touch_controls.action_strength(&"steer_left")==0 and touch_controls.action_strength(&"steer_right")==0:
		_steering_meter.text="VUỐT ĐỂ ĐỔI HƯỚNG" if walking else "VUỐT ĐỂ LÁI"
	for pad_name in ["gas","brake","reverse"]:
		var pad:=touch_controls.get_node_or_null(pad_name)
		if pad!=null and pad.get_child_count()>0:
			pad.get_child(0).text=("ĐI TỚI" if walking else "GA") if pad_name=="gas" else (("DỪNG" if walking else "PHANH") if pad_name=="brake" else ("LÙI BỘ" if walking else "LÙI"))
			var glyph: Control=pad.get_node_or_null("Glyph")
			if glyph!=null: glyph.update_mode(walking)
	if walking:
		start_shift_button.visible=false
		var target:int=orders.target_index()
		var at_door:bool=world.at_order_door(target) if target>=0 else false
		if GameState.phase=="morning":
			order_title_label.text="Đi bộ đến xe máy"
			order_detail_label.text="Cách xe %.1fm. Lên xe để vào ca." % world.foot_actor.global_position.distance_to(player.global_position)
			nav_direction_label.text="ĐẾN XE CỦA MÌNH"
		var mount_near:bool=world.can_mount()
		action_label.get_parent().visible=at_door or mount_near or str(order.get("stage",""))=="offer"
		if at_door:
			action_label.text=("GIAO HÀNG" if str(order.stage)=="delivery" else "NHẬN HÀNG") if world.city.delivery_spoken(target,str(order.stage)) else "NÓI CHUYỆN"
		elif mount_near:action_label.text="LÊN XE"
		elif str(order.get("stage",""))=="offer":action_label.text="NHẬN ĐƠN"
		speed_label.text="ĐI BỘ • %d km/h"%roundi(absf(world.foot_actor.speed)*3.6)

func _nearby_service(pos: Vector3) -> String:
	var best := ""
	var best_d := float(Config.SERVICES.radius)
	for id: String in ["gas", "repair", "room"]:
		var service_world := Config.service_position(id)
		var p: Array = [service_world.x, service_world.z]
		var d := Vector2(pos.x - float(p[0]), pos.z - float(p[1])).length()
		if d <= best_d:
			best = id
			best_d = d
	return best

func show_message(message: String) -> void:
	if not is_instance_valid(notification_panel) or message.is_empty():
		return
	if _dialogue_seconds > 0.0 and dialogue_panel.visible:
		_pending_notice = message
		return
	if notification_panel.visible and notification.text == message:
		return
	notification.text = message
	notification_panel.modulate.a = 1.0
	notification_panel.show()
	# Giữ thông báo nổi trên cùng nhưng không chặn cảm ứng.
	safe.move_child(notification_panel, safe.get_child_count() - 1)
	_notice_seconds = 4.2

func _flush_pending_notice() -> void:
	if _pending_notice.is_empty():
		return
	var message := _pending_notice
	_pending_notice = ""
	show_message(message)

func _apply_keyboard_inset() -> void:
	if not is_instance_valid(menu):
		return
	var inset := 0.0
	var scale_y: float = get_viewport().get_screen_transform().get_scale().y
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD) and not is_zero_approx(scale_y):
		var kb := DisplayServer.virtual_keyboard_get_height()
		if kb > 0:
			inset = clampf(float(kb) / absf(scale_y), 0.0, safe.size.y * 0.6)
	menu.offset_bottom = -inset

func _process(delta: float) -> void:
	if not is_instance_valid(day_clock_label):
		return
	_safe_poll += delta
	if _safe_poll >= 0.5:
		_safe_poll = 0.0
		_layout_safe()
	_apply_keyboard_inset()
	_last_refresh += delta
	if _last_refresh > 0.12:
		_last_refresh = 0.0
		_update_work()
	if _notice_seconds > 0.0:
		_notice_seconds -= delta
		if _notice_seconds <= 0.6 and is_instance_valid(notification_panel):
			notification_panel.modulate.a = clampf(_notice_seconds / 0.6, 0.0, 1.0)
		if _notice_seconds <= 0.0:
			notification_panel.hide()
	if _dialogue_seconds > 0.0:
		_dialogue_seconds -= delta
		if _dialogue_seconds <= 0.6 and is_instance_valid(dialogue_panel):
			dialogue_panel.modulate.a = clampf(_dialogue_seconds / 0.6, 0.0, 1.0)
		if _dialogue_seconds <= 0.0 and is_instance_valid(dialogue_panel):
			dialogue_panel.hide()
			_flush_pending_notice()

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT]:
		_release_touch()
	elif what in [NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_APPLICATION_FOCUS_IN]:
		_layout_safe.call_deferred()
