extends Control
## A real simulation pause; only this modal and its controls process while paused.
const MinimapScript := preload("res://scripts/minimap.gd")
signal closed
var _hud
var _panel: PanelContainer
var _body: VBoxContainer
var _saved_pause := false
var _owned_pause := false
var _map
var _destination_text: Label
var _settings_controls: Dictionary = {}

func configure(hud: CanvasLayer) -> void:
	_hud = hud
	name = "PauseOverlay"
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hide()
	var shade := ColorRect.new()
	shade.color = Color(0.015, 0.045, 0.065, 0.92)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", _hud._style_box(_hud.COL_BG_DARK, 16, 2, _hud.COL_BORDER, 18, 14))
	_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel.offset_left = 12
	_panel.offset_top = 12
	_panel.offset_right = -12
	_panel.offset_bottom = -12
	add_child(_panel)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 9)
	_panel.add_child(_body)

func _activate(title: String) -> bool:
	if _owned_pause or get_tree().paused:
		return false
	_saved_pause = get_tree().paused
	_owned_pause = true
	_hud._release_touch()
	_hud.touch_controls.set_enabled(false)
	if GameState.running and GameState.has_character():
		GameState.save_game()
	get_tree().paused = true
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
	_map = null
	_settings_controls.clear()
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	_body.add_child(top)
	var heading: Label = _hud._make_label(top, title, 24, Color.WHITE, true)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hud._make_label(top, "II  ĐÃ TẠM DỪNG", 14, Color("#fde68a"))
	var resume: Button = _hud._button_in(top, "TIẾP TỤC ▶", close, true)
	resume.name = "Resume"
	_hud.safe.move_child(self, _hud.safe.get_child_count() - 1)
	show()
	return true

func close() -> void:
	if not _owned_pause: return
	if not GameSettings.save_preferences():
		_hud.show_message("Không lưu được cài đặt; thay đổi vẫn áp dụng trong phiên này.")
	_owned_pause = false
	hide()
	get_tree().paused = _saved_pause
	_hud.touch_controls.set_enabled(GameState.running and (GameState.phase == "work" or (_hud.player.get_parent().has_method("is_on_foot") and _hud.player.get_parent().is_on_foot())))
	closed.emit()

func open_map() -> void:
	if not _activate("BẢN ĐỒ KHU VỰC"):
		return
	var tools := HBoxContainer.new()
	tools.add_theme_constant_override("separation", 8)
	_body.add_child(tools)
	_map = MinimapScript.new()
	_map.name = "ExpandedMap"
	_map.expanded = true
	_map.player = _hud.player
	_map.orders = _hud.orders
	if _hud.minimap_ctrl.has_destination:
		_map.set_destination(_hud.minimap_ctrl.destination, _hud.minimap_ctrl.destination_label)
	_map.destination_chosen.connect(func(pos: Vector3, label: String):
		_hud.minimap_ctrl.set_destination(pos, label)
		_refresh_destination())
	_hud._button_in(tools, "+", func(): _map.zoom_by(1.35), false)
	_hud._button_in(tools, "−", func(): _map.zoom_by(1.0 / 1.35), false)
	_hud._button_in(tools, "TOÀN KHU", func(): _map.recenter(), false)
	_hud._button_in(tools, "LỘ TRÌNH", func(): _map.fit_active_route(), false)
	_hud._button_in(tools, "XÓA ĐÍCH", func():
		_map.clear_destination()
		_hud.minimap_ctrl.clear_destination()
		_refresh_destination(), false)
	var info: Label = _hud._make_label(tools, "Kéo / chụm để phóng", 14, _hud.COL_MUTED)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_child(_map)
	_map.fit_active_route.call_deferred()
	_destination_text = _hud._make_label(_body, "", 16, Color("#7dd3fc"), true)
	_refresh_destination()

func _refresh_destination() -> void:
	if not is_instance_valid(_destination_text): return
	if not GameState.order.is_empty():
		_destination_text.text = "GPS đơn hàng đang ưu tiên • Vàng: nhận hàng • Xanh lá: giao hàng"
	elif is_instance_valid(_map) and _map.has_destination:
		_destination_text.text = "GPS tự do: " + _map.destination_label
	else:
		_destination_text.text = "Chạm vào điểm nhận/giao hoặc dịch vụ để đặt đích GPS (khi không có đơn)."

func open_settings() -> void:
	if not _activate("CÀI ĐẶT"):
		return
	var scroll := ScrollContainer.new()
	scroll.name = "SettingsScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(scroll)
	var settings := GridContainer.new()
	settings.columns = 2
	settings.add_theme_constant_override("h_separation", 32)
	settings.add_theme_constant_override("v_separation", 8)
	settings.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(settings)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 8)
	settings.add_child(left)
	_hud._make_label(left, "ĐIỀU KHIỂN & HÌNH ẢNH", 17, Color("#5eead4"), true)
	_add_slider(left, "steering", "Độ nhạy tay lái", 0.5, 1.5, 0.05)
	_add_slider(left, "button_size", "Kích thước nút", 0.8, 1.15, 0.05)
	_add_slider(left, "control_opacity", "Độ đậm nút", 0.65, 1.0, 0.05)
	_add_slider(left, "control_lift", "Nâng nút lên", 0.0, 28.0, 4.0)
	_add_slider(left, "camera", "Độ nhạy camera", 0.5, 1.5, 0.05)
	_add_choice(left, "camera_view", "Góc nhìn", ["Thứ nhất • Qua mắt nhân vật", "Thứ ba • Sau nhân vật"], [1, 3])
	_add_choice(left, "quality", "Đồ họa", ["Thấp • 65%", "Vừa • 85%", "Cao • 100%"], [0, 1, 2])
	_add_choice(left, "fps", "Giới hạn FPS", ["30 • tiết kiệm pin", "60 • mượt"], [30, 60])
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 8)
	settings.add_child(right)
	_hud._make_label(right, "ÂM THANH", 17, Color("#5eead4"), true)
	_add_slider(right, "master", "Âm lượng tổng", 0.0, 1.0, 0.05)
	_add_slider(right, "engine", "Động cơ", 0.0, 1.0, 0.05)
	_add_slider(right, "ambience", "Môi trường / mưa", 0.0, 1.0, 0.05)
	_add_slider(right, "effects", "Hiệu ứng đơn hàng", 0.0, 1.0, 0.05)
	_hud._make_label(right, "Mẹo: vuốt vùng trống để nhìn xung quanh.\nCamera tự quay về sau xe khi thả tay.", 14, _hud.COL_MUTED)
	_hud._make_label(right, "NGUỒN DỮ LIỆU BẢN ĐỒ & GIẤY PHÉP", 16, Color("#5eead4"), true)
	var sources:Label=_hud._make_label(right, "© OpenStreetMap contributors — ODbL\nopenstreetmap.org/copyright\nMicrosoft Global ML Building Footprints — CDLA Permissive 2.0\ngithub.com/microsoft/GlobalMLBuildingFootprints\nDấu chân công trình từ ảnh vệ tinh; một phần nhà phố được mô phỏng. Không phải bản đồ dẫn đường.\nAsset: Antigravity V1 (original commercial use), Antigravity V2 (CC0-1.0), Muse V1 (original commercial use). Chó Shiba: Quaternius (CC0 1.0). Biển hiệu và khách hàng hư cấu.", 13, _hud.COL_MUTED)
	sources.name="MapDataCredits"
	sources.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	# Offline license bundled with the distributed footprint-derived data.
	var notice:Label=_hud._make_label(right, FileAccess.get_file_as_string("res://assets/zones/osm_city_v2/CDLA-Permissive-2.0.txt"), 12, _hud.COL_MUTED)
	notice.name="MapDataLicenseText"
	notice.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	notice.hide()
	_hud._button_in(right,"XEM GIẤY PHÉP CDLA",func():notice.visible=not notice.visible,false)
	var asset_license:Label=_hud._make_label(right,
		"Antigravity V1 • 1d79dd6\n"+FileAccess.get_file_as_string("res://assets/antigravity_v1/licenses/LICENSES.md")
		+"\nAntigravity V2 • 681ebc2\n"+FileAccess.get_file_as_string("res://assets/visual_antigravity/licenses/LICENSES.md")
		+"\nMuse • V1\n"+FileAccess.get_file_as_string("res://assets/muse_selected/LICENSES.md")
		+"\nQuaternius • Shiba Inu\n"+FileAccess.get_file_as_string("res://assets/vendor/quaternius_dogs/LICENSE.txt"),12,_hud.COL_MUTED)
	asset_license.name="AssetLicenseText"
	asset_license.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	asset_license.hide()
	_hud._button_in(right,"XEM NGUỒN ASSET",func():asset_license.visible=not asset_license.visible,false)

	_hud._button_in(_body, "KHÔI PHỤC MẶC ĐỊNH", func():
		GameSettings.reset_preferences()
		_sync_settings_widgets(), false)
	_hud._make_label(_body, "Mọi cài đặt được lưu riêng, không ảnh hưởng tiền hoặc tiến độ.", 14, _hud.COL_MUTED)

func _add_slider(parent: Control, key: String, title: String, lo: float, hi: float, step: float) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var desc: Label = _hud._make_label(row, title, 15)
	desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var value: Label = _hud._make_label(row, "%d%%" % roundi(float(GameSettings.values[key]) * 100.0), 15, Color("#fbbf24"))
	var slider := HSlider.new()
	slider.name = key
	slider.min_value = lo
	slider.max_value = hi
	slider.step = step
	slider.custom_minimum_size.y = 35
	slider.value = float(GameSettings.values[key])
	parent.add_child(slider)
	slider.value_changed.connect(func(v: float):
		GameSettings.set_preference(key, v)
		value.text = "%d%%" % roundi(v * 100.0))
	_settings_controls[key] = {"slider": slider, "value": value}

func _add_choice(parent: Control, key: String, title: String, labels: Array, ids: Array) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var desc: Label = _hud._make_label(row, title, 15)
	desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var choice := OptionButton.new()
	choice.name = key
	choice.custom_minimum_size = Vector2(190, 40)
	for i in labels.size():
		choice.add_item(str(labels[i]), int(ids[i]))
	choice.select(ids.find(int(GameSettings.values[key])))
	choice.item_selected.connect(func(i: int): GameSettings.set_preference(key, choice.get_item_id(i)))
	row.add_child(choice)
	_settings_controls[key] = {"choice": choice, "ids": ids}

func _sync_settings_widgets() -> void:
	for key in _settings_controls:
		var entry: Dictionary = _settings_controls[key]
		if entry.has("slider"):
			entry.slider.set_value_no_signal(float(GameSettings.values[key]))
			entry.value.text = "%d%%" % roundi(float(GameSettings.values[key]) * 100.0)
		else:
			entry.choice.select(entry.ids.find(int(GameSettings.values[key])))

func _unhandled_key_input(event: InputEvent) -> void:
	if _owned_pause and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()

func _exit_tree() -> void:
	if _owned_pause and is_inside_tree():
		get_tree().paused = _saved_pause
