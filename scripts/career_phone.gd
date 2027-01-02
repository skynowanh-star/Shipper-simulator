extends Control
## Offline shipper phone. It pauses the simulation while open, never calls real services.
## The shop and ATM use the existing safe repair/room service bays; all transfers are game VND.
var bike: CharacterBody3D
var orders: Node
var driving_hud: CanvasLayer
var phone_button: Button
var modal: ColorRect
var panel: PanelContainer
var content: VBoxContainer
var feedback: Label
var current_tab := "orders"
var _owns_pause := false
var _poll := 0.0
var _bank_marker: Label3D
var _shop_marker: Label3D

func configure(hud: CanvasLayer, rider: CharacterBody3D, manager: Node) -> void:
	bike = rider
	orders = manager
	driving_hud = hud
	name = "CareerPhone"
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.safe.add_child(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build()
	_bank_marker = _facility_marker("ATM • NGÂN HÀNG", Color("#5eead4"))
	_shop_marker = _facility_marker("CỬA HÀNG XE", Color("#fbbf24"))
	_refresh_button()

func _facility_marker(title: String, tint: Color) -> Label3D:
	var marker := Label3D.new()
	marker.text = title
	marker.font_size = 24
	marker.pixel_size = 0.012
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.outline_size = 6
	marker.modulate = tint
	marker.visible = false
	bike.get_parent().add_child(marker)
	return marker

func _style(bg: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.set_corner_radius_all(10)
	box.set_border_width_all(1)
	box.border_color = Color("#365865")
	box.content_margin_left = 14
	box.content_margin_right = 14
	box.content_margin_top = 9
	box.content_margin_bottom = 9
	return box

func _button(parent: Node, title: String, action: Callable, disabled := false) -> Button:
	var button := Button.new()
	button.text = title
	button.disabled = disabled
	button.custom_minimum_size.y = 42
	button.add_theme_font_size_override("font_size", 17)
	button.add_theme_stylebox_override("normal", _style(Color("#14554e")))
	button.add_theme_stylebox_override("hover", _style(Color("#216d63")))
	button.add_theme_stylebox_override("pressed", _style(Color("#123f3c")))
	button.add_theme_stylebox_override("disabled", _style(Color("#28363c")))
	button.pressed.connect(action)
	parent.add_child(button)
	return button

func _label(parent: Node, title: String, font_size := 17, tint := Color("#e5f4f3")) -> Label:
	var label := Label.new()
	label.text = title
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", tint)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
	return label

func _build() -> void:
	phone_button = _button(self, "ĐIỆN THOẠI", open_phone)
	phone_button.name = "PhoneButton"
	phone_button.tooltip_text = "Mở điện thoại: đơn hàng, thu nhập, cốt truyện, cửa hàng xe và ATM"
	phone_button.add_theme_font_size_override("font_size", 14)
	phone_button.add_theme_stylebox_override("normal", _style(Color(0.035,0.17,0.17,0.84)))
	phone_button.add_theme_stylebox_override("hover", _style(Color(0.08,0.30,0.27,0.93)))
	phone_button.add_theme_stylebox_override("pressed", _style(Color(0.04,0.24,0.21,0.95)))
	if driving_hud.has_method("_apply_hud_icon"):
		driving_hud._apply_hud_icon(phone_button, "phone")
	phone_button.anchor_left = 0.5
	phone_button.anchor_right = 0.5
	phone_button.offset_left = -70
	phone_button.offset_right = 70
	phone_button.offset_top = 8
	phone_button.offset_bottom = 50
	modal = ColorRect.new()
	modal.name = "PhoneModal"
	modal.color = Color(0.015, 0.035, 0.05, 0.89)
	modal.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(modal)
	modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _style(Color("#102832")))
	modal.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)
	var top := HBoxContainer.new()
	vbox.add_child(top)
	var title := _label(top, "SHIPPER  •  ĐIỆN THOẠI", 22, Color("#5eead4"))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button(top, "ĐÓNG / TIẾP TỤC", close_phone)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 5)
	vbox.add_child(tabs)
	for item in [["orders", "Đơn hàng"], ["income", "Thu nhập"], ["story", "Cốt truyện"], ["shop", "Cửa hàng xe"], ["bank", "ATM"], ["support", "Hỗ trợ"]]:
		var tab := _button(tabs, str(item[1]), _set_tab.bind(str(item[0])))
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)
	content = VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 8)
	scroll.add_child(content)
	feedback = _label(vbox, "", 15, Color("#fbbf24"))
	feedback.custom_minimum_size.y = 25
	modal.hide()
	resized.connect(_resize_panel)
	_resize_panel()

func _resize_panel() -> void:
	if not is_instance_valid(panel): return
	var w := minf(780.0, size.x - 24.0)
	var h := minf(550.0, size.y - 24.0)
	panel.position = Vector2((size.x-w)*0.5, (size.y-h)*0.5)
	panel.size = Vector2(w,h)

func _process(delta: float) -> void:
	_poll += delta
	if _poll < 0.25: return
	_poll = 0.0
	_refresh_button()
	if not is_instance_valid(bike): return
	for row in [[_bank_marker, "bank"], [_shop_marker, "shop"]]:
		var marker: Label3D = row[0]
		if not is_instance_valid(marker): continue
		var p: Vector3 = GameState.facility_position(str(row[1]))
		marker.position = p + Vector3.UP * 2.8
		var dist := bike.position.distance_to(p)
		marker.visible = GameState.running and GameState.phase == "work" and dist < 38.0
		# Keep the world sign small, without huge billboard text close to the camera.
		marker.modulate.a = clampf((38.0-dist)/10.0, 0.0, 1.0)

func _refresh_button() -> void:
	if not is_instance_valid(phone_button): return
	var active := GameState.running and GameState.has_character()
	phone_button.visible = active and not modal.visible and not get_tree().paused
	if not active or not is_instance_valid(bike): return
	var at_bank := GameState.can_use_facility("bank", bike.position)
	var at_shop := GameState.can_use_facility("shop", bike.position)
	phone_button.text = "ATM / ĐIỆN THOẠI" if at_bank else "SHOP / ĐIỆN THOẠI" if at_shop else "ĐIỆN THOẠI"

func open_phone() -> void:
	if get_tree().paused or not GameState.running or not GameState.has_character(): return
	if is_instance_valid(driving_hud.touch_controls):
		driving_hud.touch_controls.release_all()
	GameState.save_game()
	_owns_pause = true
	get_tree().paused = true
	modal.show()
	phone_button.hide()
	current_tab = "bank" if GameState.can_use_facility("bank", bike.position) else "shop" if GameState.can_use_facility("shop", bike.position) else "orders"
	feedback.text = ""
	_render_tab()

func close_phone() -> void:
	if not _owns_pause: return
	_owns_pause = false
	modal.hide()
	get_tree().paused = false
	_refresh_button()

func _exit_tree() -> void:
	if _owns_pause and is_inside_tree():
		get_tree().paused = false
	_owns_pause = false
	if is_instance_valid(_bank_marker): _bank_marker.queue_free()
	if is_instance_valid(_shop_marker): _shop_marker.queue_free()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and _owns_pause:
		close_phone()
		get_viewport().set_input_as_handled()

func _set_tab(id: String) -> void:
	current_tab = id
	feedback.text = ""
	_render_tab()

func _render_tab() -> void:
	for child in content.get_children():
		content.remove_child(child)
		child.queue_free()
	match current_tab:
		"orders": _orders_tab()
		"income": _income_tab()
		"story": _story_tab()
		"shop": _shop_tab()
		"bank": _bank_tab()
		"support": _support_tab()

func _story_tab() -> void:
	var chapter := GameState.campaign_status()
	_label(content, "HÀNH TRÌNH TỰ LẬP · %d/%d chương" % [int(chapter.completed), int(chapter.total)], 20, Color("#5eead4"))
	_label(content, str(chapter.title), 25)
	_label(content, str(chapter.speaker), 18, Color("#fbbf24"))
	_label(content, str(chapter.line), 19)
	_label(content, str(chapter.goal), 19, Color("#5eead4"))
	if int(chapter.target) > 0:
		var progress := ProgressBar.new()
		progress.max_value = float(chapter.target)
		progress.value = float(chapter.current)
		progress.custom_minimum_size.y = 24
		content.add_child(progress)
		_label(content, "%d / %d" % [int(chapter.current), int(chapter.target)], 17)
	if chapter.has("extra"): _label(content, str(chapter.extra), 17, Color("#fbbf24"))
	_label(content, "Tiến độ lưu theo nhân vật. Không phải chờ hoặc trả phí để mở chương tiếp theo.", 15)

func _orders_tab() -> void:
	_label(content, GameState.career_rank() + "  •  " + str(Config.JOBS[GameState.job].label), 20, Color("#5eead4"))
	var order := GameState.order
	if order.is_empty():
		_label(content, "Chưa có đơn. Đơn mới đến trong giờ làm việc." if GameState.phase == "work" else "Ngoài giờ làm việc.")
		return
	_label(content, "%s → %s" % [Config.stop_name(int(order.from)),Config.order_destination_label(order)], 20)
	_label(content, "%s  •  %.2f km  •  Hẹn %s" % [Config.money_text(int(order.pay)), float(order.km),Config.clock_text(float(order.deadline))])
	if str(order.stage) == "offer":
		var h := HBoxContainer.new()
		content.add_child(h)
		_button(h, "NHẬN ĐƠN", func():
			orders.interact_at(bike.position)
			if str(GameState.order.get("stage", "")) == "pickup":
				close_phone()
			else:
				feedback.text = "Chưa nhận được đơn. Kiểm tra thể lực.")
		_button(h, "BỎ QUA", func():
			if orders.decline_offer():
				feedback.text = "Đã bỏ qua đơn, không bị phạt."
				_render_tab())
	else:
		_label(content, "Đến đúng điểm đỗ để nhận/giao hàng; không giao từ xa.")
		_button(content, "TIẾP TỤC CHỈ ĐƯỜNG", close_phone)

func _income_tab() -> void:
	_label(content, "VÍ %s   •   NGÂN HÀNG %s" % [Config.money_text(GameState.money), Config.money_text(GameState.bank_balance)], 22, Color("#5eead4"))
	_label(content, "Hôm nay: lương %s  •  đơn %s  •  tip %s  •  phạt %s" % [
		Config.money_text(int(GameState.ledger.salary)), Config.money_text(int(GameState.ledger.delivery)),
		Config.money_text(int(GameState.ledger.tips)), Config.money_text(int(GameState.ledger.penalty))])
	_label(content, "%s • Tổng %d đơn thành công, %d đơn lỗi • Thu nhập tích lũy %s" % [
		GameState.career_rank(),GameState.career_deliveries,GameState.career_failed, Config.money_text(GameState.career_income)])
	_label(content, "LỊCH SỬ GIAO HÀNG (tối đa %d)" % GameState.ECONOMY_HISTORY_LIMIT, 19)
	var records := GameState.delivery_history.duplicate()
	records.reverse()
	if records.is_empty(): _label(content, "Chưa có lịch sử đơn từ phiên bản này.")
	for record in records:
		var idx := int(record.to)
		var place: String = Config.order_destination_label(record)
		_label(content, "Ngày %d • %s • %s  %s" % [int(record.day), place,
			"Đã giao" if bool(record.success) else "Thất bại",
			Config.money_text(int(record.pay)+int(record.tip))], 15)

func _facility_hint(id: String, title: String) -> bool:
	var pos := GameState.facility_position(id)
	var distance := Vector2(bike.position.x-pos.x,bike.position.z-pos.z).length()
	var near := GameState.can_use_facility(id, bike.position)
	var ready := near and absf(float(bike.speed)) < 1.0
	_label(content, "%s  •  %.0f m" % [title, distance], 20, Color("#5eead4"))
	if near and not ready:
		_label(content, "Xe còn chạy. Đóng điện thoại và dừng xe trước khi giao dịch.", 15, Color("#fbbf24"))
	elif not ready:
		_label(content, "Đến điểm dịch vụ được đánh dấu cạnh %s trong ca làm mới giao dịch được." % ("phòng trọ" if id=="bank" else "tiệm sửa xe"), 15)
	return ready

func _shop_tab() -> void:
	var here := _facility_hint("shop", "CỬA HÀNG XE")
	var active_order := GameState.has_active_order()
	_label(content, "Ví: %s • %s • %d đơn đã giao" % [Config.money_text(GameState.money),GameState.career_rank(),GameState.career_deliveries])
	if active_order: _label(content, "Hoàn thành đơn đang giao trước khi đổi xe/nâng cấp.", 15, Color("#fbbf24"))
	for id: String in GameState.VEHICLE_CATALOG:
		var spec: Dictionary = GameState.VEHICLE_CATALOG[id]
		var row := HBoxContainer.new()
		content.add_child(row)
		var label := _label(row, "%s • %s • %d đơn\n%s" % [spec.label, Config.money_text(int(spec.cost)), int(spec.deliveries), str(spec.detail)])
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if GameState.selected_vehicle == id:
			_label(row, "ĐANG DÙNG", 16, Color("#5eead4"))
		elif GameState.owned_vehicles.has(id):
			_button(row, "CHỌN", func(): _choose_vehicle(id), not here or active_order)
		else:
			_button(row, "MUA", func(): _buy_vehicle(id), not here or active_order or not GameState.can_purchase_vehicle(id))
	_label(content, "NÂNG CẤP PHỤ KIỆN (giữ khi đổi xe)", 18)
	for id: String in Config.UPGRADES:
		var row := HBoxContainer.new()
		content.add_child(row)
		var level := int(GameState.upgrades[id])
		var price := Config.upgrade_price(id,level)
		var label := _label(row, "%s • Cấp %d • %s" % [Config.UPGRADES[id].label, level, Config.money_text(price) if price>=0 else "Tối đa"], 16)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_button(row, "NÂNG CẤP", func():
			GameState.buy_upgrade_at_shop(id,bike.position)
			_render_tab(), not here or active_order or price < 0 or price > GameState.money)

func _buy_vehicle(id: String) -> void:
	var ok := absf(float(bike.speed)) < 1.0 and GameState.purchase_vehicle(id,bike.position)
	feedback.text = "Đã mua xe. Chọn xe để sử dụng." if ok else "Chưa đủ điều kiện mua xe."
	_render_tab()

func _choose_vehicle(id: String) -> void:
	var ok := absf(float(bike.speed)) < 1.0 and GameState.select_vehicle(id,bike.position)
	feedback.text = "Đã chọn xe." if ok else "Chưa đổi được xe."
	_render_tab()

func _bank_tab() -> void:
	var here := _facility_hint("bank", "ATM • GỬI/RÚT TIỀN")
	_label(content, "Ví: %s  •  Số dư ATM: %s" % [Config.money_text(GameState.money),Config.money_text(GameState.bank_balance)], 22)
	_label(content, "Tiền ảo trong game; không có lãi suất, vay nợ hoặc giao dịch thật.", 15)
	for amount: int in [50000,100000,500000,1000000]:
		var row := HBoxContainer.new()
		content.add_child(row)
		var label := _label(row, Config.money_text(amount))
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_button(row, "GỬI", _transfer.bind(amount,true), not here or GameState.money < amount)
		_button(row, "RÚT", _transfer.bind(amount,false), not here or GameState.bank_balance < amount)
	var row := HBoxContainer.new()
	content.add_child(row)
	_button(row, "GỬI TẤT CẢ", _transfer.bind(GameState.money,true), not here or GameState.money <= 0)
	_button(row, "RÚT TẤT CẢ", _transfer.bind(GameState.bank_balance,false), not here or GameState.bank_balance <= 0)

func _transfer(amount: int, deposit: bool) -> void:
	var ok := absf(float(bike.speed)) < 1.0 and GameState.bank_transfer(amount,deposit,bike.position)
	feedback.text = ("Đã gửi " if deposit else "Đã rút ") + Config.money_text(amount) if ok else "Giao dịch không thành công."
	_render_tab()

func _support_tab() -> void:
	_label(content, "HỖ TRỢ TRONG GAME", 20, Color("#5eead4"))
	_label(content, "• Nhận đơn trên điện thoại; đến điểm đánh dấu để nhận/giao đúng vị trí.\n• Nếu xe hỏng hoặc hết xăng, ghé tiệm sửa xe hoặc trạm xăng.\n• ATM cạnh phòng trọ. Đổi xe tại tiệm sửa xe khi không có đơn đang giao.\n• Game tạm dừng trong điện thoại; đóng để chạy tiếp.")
	_button(content, "LƯU TIẾN ĐỘ", func():
		feedback.text = "Đã lưu tiến độ." if GameState.save_game() else "Không lưu được.")
	_button(content, "TIẾP TỤC CA LÀM", close_phone)
