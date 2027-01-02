extends CanvasLayer
## Actual boot/loading gate. Lives independently of scenes so no black frame
## is exposed between the menu, loaded scene and fully initialized map.
const Backdrop := preload("res://scripts/startup_backdrop.gd")
const PackManager := preload("res://scripts/asset_pack_manager.gd")
const MAIN_PATH := "res://scenes/main.tscn"
const KEY_ART_PATH := "res://assets/loading/qa140_keyart.jpg"
const IOS_LANDSCAPE := DisplayServer.SCREEN_REVERSE_LANDSCAPE
const TEAL := Color("#22d2ac")
const MUTED := Color("#a5c2ca")
const WHITE := Color("#e9f4f1")
var base: Control
var card: PanelContainer
var title: Label
var state_label: Label
var detail_label: Label
var progress_bar: ProgressBar
var retry_button: Button
var footer: Label
var eyebrow: Label
var tagline: Label
var manager: Node
var stage := "boot"
var started_msec := 0
var _main_ready_msec := -1
var _stable_frames := 0
var _last_size := Vector2i.ZERO
var _last_orientation_attempt := 0
var _orientation_attempts := 0
var _failed_stage := ""
var _has_key_art:=false
var finished := false

func _ready()->void:
	layer=127
	process_mode=Node.PROCESS_MODE_ALWAYS
	base=Control.new()
	base.name="StartupResponsiveRoot"
	add_child(base)
	base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	base.mouse_filter=Control.MOUSE_FILTER_STOP
	var background:=Backdrop.new()
	background.name="Backdrop"
	base.add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Optional original game key art, not a screenshot. Keep the ultra-light
	# vector fallback for missing/unavailable art and all viewport aspects.
	if ResourceLoader.exists(KEY_ART_PATH):
		var image:=load(KEY_ART_PATH) as Texture2D
		if image!=null:
			_has_key_art=true
			var art:=TextureRect.new()
			art.name="OriginalKeyArt"
			art.texture=image
			art.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
			art.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_COVERED
			art.mouse_filter=Control.MOUSE_FILTER_IGNORE
			base.add_child(art)
			art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			var shade:=ColorRect.new()
			shade.color=Color(.02,.08,.11,.24)
			shade.mouse_filter=Control.MOUSE_FILTER_IGNORE
			base.add_child(shade)
			shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Centered composition, content width clamps to whichever viewport
	# the host actually gives us, including portrait before landscape.
	card=PanelContainer.new()
	card.name="LoadingCard"
	var skin:=StyleBoxFlat.new()
	skin.bg_color=Color("#0c2631")*Color(1,1,1,.90 if _has_key_art else .96)
	skin.border_color=Color("#47717a")
	skin.set_border_width_all(1)
	skin.set_corner_radius_all(22)
	skin.shadow_color=Color(0,0,0,.30)
	skin.shadow_size=18
	skin.shadow_offset=Vector2(0,8)
	for side in [SIDE_LEFT,SIDE_RIGHT]:skin.set_content_margin(side,30)
	for side in [SIDE_TOP,SIDE_BOTTOM]:skin.set_content_margin(side,23)
	card.add_theme_stylebox_override("panel",skin)
	base.add_child(card)
	card.set_anchors_preset(Control.PRESET_CENTER)
	card.mouse_filter=Control.MOUSE_FILTER_STOP
	var box:=VBoxContainer.new()
	box.add_theme_constant_override("separation",12)
	card.add_child(box)
	eyebrow=_label("1 NGÀY LÀM",20,TEAL)
	box.add_child(eyebrow)
	title=_label("SHIPPER SÀI GÒN",42,WHITE)
	box.add_child(title)
	tagline=_label("Một chuyến xe. Một hành trình.",17,MUTED)
	box.add_child(tagline)
	var spacer:=Control.new()
	spacer.custom_minimum_size.y=8
	box.add_child(spacer)
	state_label=_label("Đang chuẩn bị…",22,WHITE)
	state_label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	box.add_child(state_label)
	progress_bar=ProgressBar.new()
	progress_bar.custom_minimum_size.y=10
	progress_bar.show_percentage=false
	progress_bar.indeterminate=true
	progress_bar.max_value=100
	var track:=StyleBoxFlat.new()
	track.bg_color=Color("#224752")
	track.set_corner_radius_all(6)
	progress_bar.add_theme_stylebox_override("background",track)
	var fill:=StyleBoxFlat.new()
	fill.bg_color=TEAL
	fill.set_corner_radius_all(6)
	progress_bar.add_theme_stylebox_override("fill",fill)
	box.add_child(progress_bar)
	detail_label=_label("Tài nguyên tự lưu cho những chuyến tiếp theo.",15,MUTED)
	detail_label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	detail_label.custom_minimum_size.y=40
	box.add_child(detail_label)
	retry_button=Button.new()
	retry_button.text="THỬ LẠI"
	retry_button.custom_minimum_size.y=42
	retry_button.pressed.connect(_retry)
	retry_button.visible=false
	box.add_child(retry_button)
	footer=_label("Mỗi con đường, một câu chuyện  •  v"+str(ProjectSettings.get_setting("application/config/version","")),14,Color("#a4c0c3"))
	base.add_child(footer)
	footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	footer.offset_left=16
	footer.offset_right=-16
	footer.offset_top=-58
	footer.offset_bottom=-22
	base.resized.connect(_layout)
	card.minimum_size_changed.connect(func():_layout.call_deferred())
	call_deferred("_layout")
	started_msec=Time.get_ticks_msec()
	_last_orientation_attempt=started_msec
	manager=PackManager.new()
	manager.name="AssetPackManager"
	add_child(manager)
	manager.progress.connect(_asset_progress)
	manager.completed.connect(_assets_ready)
	manager.failed.connect(_asset_failed)
	set_process(true)
	# Give the actual render surface a frame before any file-heavy work.
	await get_tree().process_frame
	manager.start()

func _label(value:String,fs:int,color:Color)->Label:
	var l:=Label.new()
	l.text=value
	l.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size",fs)
	l.add_theme_color_override("font_color",color)
	l.mouse_filter=Control.MOUSE_FILTER_IGNORE
	return l

func _layout()->void:
	if not is_instance_valid(base) or base.size.x<=0 or base.size.y<=0:return
	var portrait:=base.size.y>base.size.x
	var width:=minf(1000 if portrait else 660,base.size.x*.86)
	var center_x:=base.size.x*.5
	# Original art places the courier on the right; preserve that focal
	# point on landscape and leave room for the iPhone's cutout.
	if _has_key_art and not portrait:
		width=minf(610,base.size.x*.52)
		var inset:=maxf(90.0 if OS.has_feature("mobile") else 32.0,base.size.x*.06)
		center_x=inset+width*.5
	# Width and height derive from actual visible root after every resize.
	card.offset_left=center_x-base.size.x*.5-width*.5
	card.offset_right=center_x-base.size.x*.5+width*.5
	_set_font(title,54 if portrait else (42 if width>=520 else 30))
	_set_font(state_label,28 if portrait else (22 if width>=520 else 18))
	_set_font(eyebrow,26 if portrait else 20)
	_set_font(tagline,22 if portrait else 17)
	_set_font(detail_label,20 if portrait else 15)
	_set_font(footer,20 if portrait else 14)
	card.offset_top=-card.get_combined_minimum_size().y*.5
	card.offset_bottom=card.get_combined_minimum_size().y*.5
	footer.visible=base.size.y>460

func _set_font(label:Label,value:int)->void:
	if label.get_theme_font_size("font_size")!=value:label.add_theme_font_size_override("font_size",value)

func _asset_progress(status:String,received:int,total:int)->void:
	stage="assets"
	_failed_stage=""
	retry_button.visible=false
	state_label.text=status
	if total>0 and status.begins_with("Đang tải"):
		progress_bar.indeterminate=false
		progress_bar.value=100.0*received/float(total)
		detail_label.text="%.1f / %.1f MB  •  %d%%  •  Tự động lưu" % [received/1000000.0,total/1000000.0,int(progress_bar.value)]
		if status.begins_with("Đang tải lại"):
			detail_label.text+="\nMáy chủ không hỗ trợ tải tiếp; đang tải lại gói."
	elif total>0 and status.begins_with("Kết nối"):
		progress_bar.indeterminate=false
		progress_bar.value=100.0*received/float(total)
		detail_label.text="%.1f MB đã lưu • Tải tiếp nếu bị gián đoạn." % (received/1000000.0)
	else:
		progress_bar.indeterminate=true
		detail_label.text="Không cần tải lại tài nguyên đã lưu."
	_layout()

func _asset_failed(message:String)->void:
	stage="error"
	_failed_stage="assets"
	state_label.text="Chưa thể mở game"
	detail_label.text=message
	progress_bar.indeterminate=false
	progress_bar.value=0
	retry_button.text="THỬ LẠI"
	retry_button.show()
	_layout()

func _retry()->void:
	retry_button.hide()
	if _failed_stage=="assets":manager.start()
	elif _failed_stage=="main":_begin_main_load()
	elif _failed_stage=="map":
		stage="handoff"
		state_label.text="Đang mở lại bản đồ…"
		progress_bar.indeterminate=true
		if get_tree().reload_current_scene()!=OK:map_failed()
	elif _failed_stage=="orientation":_complete()

func _assets_ready()->void:
	_begin_main_load()

func _begin_main_load()->void:
	stage="scene"
	_failed_stage=""
	state_label.text="Đang mở thành phố"
	detail_label.text="Đọc dữ liệu cảnh và phương tiện…"
	progress_bar.indeterminate=false
	progress_bar.value=0
	if ResourceLoader.load_threaded_request(MAIN_PATH,"PackedScene",true)!=OK:
		_scene_failed()
		return

func _scene_failed()->void:
	stage="error"
	_failed_stage="main"
	state_label.text="Không mở được cảnh game"
	detail_label.text="Hãy thử lại; dữ liệu người chơi vẫn được giữ nguyên."
	progress_bar.indeterminate=false
	retry_button.text="THỬ LẠI"
	retry_button.show()
	_layout()

func _process(_delta:float)->void:
	if OS.has_feature("mobile") and _orientation_attempts<3 and not _is_landscape():
		var now:=Time.get_ticks_msec()
		if now-_last_orientation_attempt>=1000:
			DisplayServer.screen_set_orientation(IOS_LANDSCAPE if OS.get_name()=="iOS" else DisplayServer.SCREEN_LANDSCAPE)
			_orientation_attempts+=1
			_last_orientation_attempt=now
	if stage=="scene":
		var load_progress:Array=[]
		var status:=ResourceLoader.load_threaded_get_status(MAIN_PATH,load_progress)
		if not load_progress.is_empty():
			progress_bar.value=float(load_progress[0])*100.0
		if status==ResourceLoader.THREAD_LOAD_LOADED:
			var packed:=ResourceLoader.load_threaded_get(MAIN_PATH) as PackedScene
			if packed==null:
				_scene_failed()
				return
			stage="handoff"
			state_label.text="Đang chuẩn bị hành trình"
			progress_bar.indeterminate=true
			detail_label.text="Khởi tạo giao diện và cảnh game…"
			# Gate outlives BootScene; main scene's startup updates it.
			reparent(get_tree().root)
			var result:=get_tree().change_scene_to_packed(packed)
			if result!=OK:
				_scene_failed()
		elif status in [ResourceLoader.THREAD_LOAD_FAILED,ResourceLoader.THREAD_LOAD_INVALID_RESOURCE]:
			_scene_failed()
	if stage=="orientation" or (stage=="error" and _failed_stage=="orientation"):
		var ws:=get_window().size
		if ws==_last_size and (_is_landscape() or not OS.has_feature("mobile")):
			_stable_frames+=1
		else:
			_stable_frames=0
		_last_size=ws
		if _stable_frames>=3:
			_complete()
		elif stage=="orientation" and Time.get_ticks_msec()-_main_ready_msec>2000:
			# Refusing orientation must not leave a permanent opaque cover.
			# Layout remains responsive; allow the user to continue anyway.
			stage="error"
			_failed_stage="orientation"
			state_label.text="Game đã sẵn sàng"
			detail_label.text="Hãy xoay màn hình ngang để chơi tốt nhất. Bấm Tiếp tục nếu thiết bị đã xoay."
			progress_bar.indeterminate=false
			progress_bar.value=100
			retry_button.text="TIẾP TỤC"
			retry_button.show()
			_layout()

func _is_landscape()->bool:
	var ws:=get_window().size
	return ws.x>ws.y and ws.y>0

func update_map_progress(message:String, fraction:float=-1.0)->void:
	stage="map"
	state_label.text=message
	detail_label.text="Chuẩn bị đường phố, điểm giao và người đi đường…"
	progress_bar.indeterminate=fraction<0.0
	if fraction>=0.0:
		if message=="Đang chuẩn bị khu phố…":
			# Real *completed phases* from osm_city.gd, not an elapsed timer
			# or a percentage pretending each phase costs equal wall time.
			var completed_count:=0
			for boundary in [.08,.25,.52,.76,.90,1.0]:
				if fraction>=boundary-.0001:completed_count+=1
			var phases:=["Đọc dữ liệu bản đồ","Gắn hình học đường phố","Dựng khu mở rộng","Đặt nhà cửa và vật thể","Hoàn thiện cảnh quan","Kiểm tra điểm giao hàng","Khu phố đã sẵn sàng"]
			detail_label.text="Công đoạn %d/6 đã xong • %s" % [completed_count,phases[completed_count]]
			progress_bar.value=completed_count*100.0/6.0
		else:
			progress_bar.value=clampf(fraction*100.0,0.0,100.0)
	_layout()

func map_failed()->void:
	stage="error"
	_failed_stage="map"
	state_label.text="Không mở được bản đồ"
	detail_label.text="Chưa chuẩn bị xong bản đồ. Có thể mở lại; dữ liệu đã lưu không bị xóa."
	progress_bar.indeterminate=false
	retry_button.text="MỞ LẠI"
	retry_button.show()
	_layout()

func main_ready()->void:
	stage="orientation"
	_main_ready_msec=Time.get_ticks_msec()
	state_label.text="Sẵn sàng vào ca"
	detail_label.text="Chào mừng đến Sài Gòn!"
	progress_bar.indeterminate=false
	progress_bar.value=100

func _complete()->void:
	if finished:return
	finished=true
	print("STARTUP_READY_MS ",Time.get_ticks_msec()-started_msec," cache=",manager.cached)
	queue_free()
