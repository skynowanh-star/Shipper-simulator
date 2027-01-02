extends Node
## Boot-time downloadable art only. The immutable manifest is inside the
## trusted core PCK; it pins exact bytes/SHA256 and all URLs use TLS.
## Downloaded bytes remain in user://asset_cache (never touch save files).
signal progress(status: String, received: int, total: int)
signal completed
signal failed(message: String)

const MANIFEST_PATH := "res://data/asset_pack_manifest.json"
const CACHE := "user://asset_cache"
const MAX_PACK_BYTES := 1536 * 1024 * 1024
const STORAGE_RESERVE := 24 * 1024 * 1024
const INACTIVITY_MS := 30000
const MAX_REDIRECTS := 5
const ART_PATHS := ["assets/antigravity_v1/","assets/visual_antigravity/","assets/muse_selected/"]
const ART_SUFFIXES := [".glb.import",".gltf.import",".png.import",".jpg.import",".jpeg.import",".webp.import",".exr.import"]
const ART_MARKER := "assets/shipper_art_pack_version.txt"
const WORLD_IMPORTS := ["assets/zones/osm_city_v2/district_geometry.glb.import","assets/zones/osm_city_v2/district_water.glb.import"]
const REQUIRED := [
	"res://assets/visual_antigravity/characters/char_shipper_main.glb",
	"res://assets/visual_antigravity/vehicles/moto_wave_underbone.glb",
	"res://assets/antigravity_v1/animations/shared_humanoid_rig.glb",
	"res://assets/zones/osm_city_v2/district_geometry.glb",
	"res://assets/zones/osm_city_v2/district_water.glb",
]
var manifest: Dictionary = {}
var downloaded := 0
var total := 0
var cached := false
var ready_to_play := false
var state := "idle"
var last_error := ""
var _client: HTTPClient
var _file: FileAccess
var _thread: Thread
var _checked_path := ""
var _last_activity := 0
var _last_flush := 0
var _offset := 0
var _redirects := 0
var _url := ""
var _path := ""
var _partial := ""
var _final := ""
var _local_test := false
var _range_restart := false

func _ready() -> void:
	set_process(false)

func start() -> void:
	if state not in ["idle","error"] or ready_to_play:
		return
	last_error = ""
	_local_test = OS.get_cmdline_user_args().has("--asset-local-test")
	# Full source or bundled Android builds can run with local artwork.
	# A thin exported core has none of these required paths (fails closed
	# without an embedded pinned manifest instead of loading missing art).
	if not FileAccess.file_exists(MANIFEST_PATH):
		if _all_required():
			cached = true
			_succeed()
		else:
			_fail("Không có thông tin gói tài nguyên. Hãy cài đúng phiên bản game.")
		return
	var f := FileAccess.open(MANIFEST_PATH,FileAccess.READ)
	if f == null or f.get_length() > 32768:
		_fail("Không đọc được thông tin gói tài nguyên.")
		return
	var parsed:Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not _valid_manifest(parsed):
		_fail("Thông tin gói tài nguyên không hợp lệ.")
		return
	manifest = parsed
	total = int(manifest.bytes)
	_final = "%s/art-%s-%s.pck" % [CACHE,manifest.version,str(manifest.sha256).substr(0,16)]
	_partial = _final + ".part"
	if DirAccess.make_dir_recursive_absolute(CACHE)!=OK and not DirAccess.dir_exists_absolute(CACHE):
		_fail("Không tạo được thư mục tài nguyên trên máy.")
		return
	# Verify existing cache on a worker thread; main/UI stays responsive.
	progress.emit("Kiểm tra tài nguyên đã lưu…",0,total)
	downloaded = _size(_final)
	if downloaded == total:
		cached = true
		_verify(_final)
		return
	if FileAccess.file_exists(_final) and DirAccess.remove_absolute(_final)!=OK:
		_fail("Không thay thế được gói cache chưa đầy đủ. Kiểm tra dung lượng và quyền lưu.")
		return
	downloaded = _size(_partial)
	if downloaded > total:
		if DirAccess.remove_absolute(_partial)!=OK:
			_fail("Không xóa được phần tải không hợp lệ.")
			return
		downloaded = 0
	if downloaded == total:
		cached = false
		_verify(_partial)
		return
	_begin_download()

func _valid_manifest(value: Variant) -> bool:
	if not value is Dictionary:
		return false
	var schema:Variant=value.get("schema")
	if not (schema is int or schema is float) or float(schema)!=1.0:
		return false
	var version:Variant = value.get("version")
	var checksum:Variant = value.get("sha256")
	var count:Variant = value.get("bytes")
	var url:Variant = value.get("url")
	var entry_count:Variant = value.get("entry_count")
	if not version is String or not checksum is String or not url is String:
		return false
	if not (count is int or count is float):
		return false
	if not is_finite(float(count)) or float(count)!=floorf(float(count)) or int(count)<=0 or int(count)>MAX_PACK_BYTES:
		return false
	if not (entry_count is int or entry_count is float) or not is_finite(float(entry_count)) or float(entry_count)!=floorf(float(entry_count)) or int(entry_count)<100 or int(entry_count)>50000:
		return false
	var re := RegEx.create_from_string("^[A-Za-z0-9][A-Za-z0-9._-]{1,63}$")
	if re.search(version)==null or RegEx.create_from_string("^[a-f0-9]{64}$").search(checksum)==null:
		return false
	if _parse_url(url).is_empty():
		return false
	return value.get("marker","")=="res://assets/shipper_art_pack_version.txt" and value.get("required",[])==REQUIRED

func _all_required() -> bool:
	for path:String in REQUIRED:
		if not ResourceLoader.exists(path):
			return false
	return true

func _size(path:String)->int:
	if not FileAccess.file_exists(path):
		return 0
	var f:=FileAccess.open(path,FileAccess.READ)
	if f==null:
		return 0
	var n:=f.get_length()
	f.close()
	return n

func _begin_download() -> void:
	cached=false
	var d:=DirAccess.open(CACHE)
	if d==null:
		_fail("Không mở được thư mục tải tài nguyên.")
		return
	var free:=d.get_space_left()
	if free>0 and free < total-downloaded+STORAGE_RESERVE:
		_fail("Thiết bị không đủ dung lượng. Hãy giải phóng ít nhất %d MB rồi thử lại." % ceili(float(total-downloaded+STORAGE_RESERVE-free)/1048576.0))
		return
	_offset=downloaded
	_range_restart=false
	_redirects=0
	_connect(str(manifest.url))

func _parse_url(value:String)->Dictionary:
	if value.length()>4096 or "#" in value:
		return {}
	for i in value.length():
		var cp:=value.unicode_at(i)
		if cp<33 or cp==127:return {}
	# HTTPS only. Explicit localhost HTTP is restricted to the test harness.
	var pattern:=RegEx.create_from_string("^(https?)://([A-Za-z0-9.-]+)(?::([0-9]{1,5}))?(/[^\\s]*)?$")
	var m:=pattern.search(value)
	if m==null:
		return {}
	var scheme:=m.get_string(1)
	var host:=m.get_string(2).to_lower()
	if scheme!="https" and not (_local_test and host in ["localhost","127.0.0.1"]):
		return {}
	var port_text:=m.get_string(3)
	var port:=int(port_text) if not port_text.is_empty() else (443 if scheme=="https" else 80)
	if port<=0 or port>65535:
		return {}
	return {"host":host,"port":port,"secure":scheme=="https","path":m.get_string(4) if not m.get_string(4).is_empty() else "/"}

func _connect(value:String)->void:
	var server:=_parse_url(value)
	if server.is_empty():
		_fail("Máy chủ tài nguyên không hợp lệ.")
		return
	if _client!=null:
		_client.close()
	_client=HTTPClient.new()
	_client.read_chunk_size=256*1024
	_url=value
	_path=str(server.path)
	_last_activity=Time.get_ticks_msec()
	state="connect"
	set_process(true)
	progress.emit("Kết nối tải tài nguyên…",downloaded,total)
	var err:=_client.connect_to_host(str(server.host),int(server.port),TLSOptions.client() if bool(server.secure) else null)
	if err!=OK:
		_fail("Không kết nối được máy chủ tài nguyên. Đã giữ phần tải dở.")

func _process(_delta:float)->void:
	if state=="verify":
		if _thread!=null and not _thread.is_alive():
			var result:Dictionary=_thread.wait_to_finish()
			_thread=null
			_finish_verification(result)
		return
	if _client==null:
		return
	if Time.get_ticks_msec()-_last_activity>INACTIVITY_MS:
		_fail("Kết nối quá lâu. Phần đã tải được lưu lại, hãy thử lại.")
		return
	var err:=_client.poll()
	var status:=_client.get_status()
	if err!=OK and status not in [HTTPClient.STATUS_DISCONNECTED,HTTPClient.STATUS_CONNECTED]:
		_fail("Kết nối gián đoạn. Đã lưu phần tải dở.")
		return
	if state=="connect":
		if status==HTTPClient.STATUS_CONNECTED:
			var headers:=PackedStringArray(["Accept-Encoding: identity","Accept: application/octet-stream","User-Agent: ShipperSimulator-Assets/1"])
			if _offset>0:
				headers.append("Range: bytes=%d-" % _offset)
			if _client.request(HTTPClient.METHOD_GET,_path,headers)!=OK:
				_fail("Không gửi được yêu cầu tải.")
				return
			state="headers"
			_last_activity=Time.get_ticks_msec()
		elif status not in [HTTPClient.STATUS_CONNECTING,HTTPClient.STATUS_RESOLVING]:
			_fail("Không kết nối được máy chủ. Thử lại khi có mạng.")
		return
	if state=="headers":
		if _client.has_response():
			_receive_headers()
		elif status not in [HTTPClient.STATUS_REQUESTING,HTTPClient.STATUS_BODY]:
			_fail("Máy chủ chưa trả dữ liệu. Hãy thử lại.")
		return
	if state!="body":
		return
	# Bound work per rendered frame. Poll/download/hash never suspend the UI.
	if status==HTTPClient.STATUS_BODY:
		var start:=Time.get_ticks_usec()
		for i in 8:
			if _client.get_status()!=HTTPClient.STATUS_BODY:break
			var chunk:=_client.read_response_body_chunk()
			if chunk.is_empty():
				break
			if downloaded+chunk.size()>total:
				_fail("Máy chủ trả nhiều dữ liệu hơn dự kiến.")
				return
			_file.store_buffer(chunk)
			if _file.get_error()!=OK:
				_fail("Không ghi được tài nguyên. Kiểm tra bộ nhớ thiết bị.")
				return
			downloaded+=chunk.size()
			_last_activity=Time.get_ticks_msec()
			if downloaded-_last_flush>=2*1024*1024:
				_file.flush()
				_last_flush=downloaded
			if Time.get_ticks_usec()-start>4000:
				break
		progress.emit("Đang tải lại từ đầu…" if _range_restart else "Đang tải tài nguyên…",downloaded,total)
	elif status in [HTTPClient.STATUS_CONNECTED,HTTPClient.STATUS_DISCONNECTED]:
		_close_file()
		if downloaded!=total:
			_fail("Tải chưa xong. Đã lưu %d%%, thử lại để tiếp tục." % int(100.0*downloaded/float(total)))
			return
		_client.close()
		_client=null
		_verify(_partial)
	else:
		_fail("Kết nối gián đoạn. Đã lưu phần tải dở.")

func _receive_headers()->void:
	var code:=_client.get_response_code()
	var h:Dictionary={}
	var response_headers:=_client.get_response_headers_as_dictionary()
	for key in response_headers:
		h[str(key).to_lower()]=response_headers[key]
	_last_activity=Time.get_ticks_msec()
	if code in [301,302,303,307,308]:
		_redirects+=1
		var location:=str(h.get("location",""))
		if _redirects>MAX_REDIRECTS or location.is_empty():
			_fail("Liên kết tải không hợp lệ.")
			return
		# GitHub release downloads return absolute HTTPS redirects.
		# Avoid inheriting a relative or protocol-relative host ambiguously.
		_connect(location)
		return
	if code not in [200,206]:
		_fail("Máy chủ tài nguyên trả lỗi %d. Đã giữ phần tải dở." % code)
		return
	if str(h.get("content-encoding","identity")).to_lower() not in ["","identity"]:
		_fail("Máy chủ trả định dạng nén không hỗ trợ.")
		return
	if code==206:
		var re:=RegEx.create_from_string("^bytes ([0-9]+)-([0-9]+)/([0-9]+)$")
		var m:=re.search(str(h.get("content-range","")))
		if m==null or int(m.get_string(1))!=_offset or int(m.get_string(2))!=total-1 or int(m.get_string(3))!=total:
			_fail("Máy chủ không trả đúng phần tải tiếp. Không ghi đè dữ liệu đã lưu.")
			return
	else:
		# Server ignored Range: restart safely from byte 0. No append duplication.
		_range_restart=_offset>0
		_offset=0
	var n:=int(h.get("content-length",-1))
	if n>=0 and n!=total-_offset:
		_fail("Kích thước gói tải không khớp. Kiểm tra phiên bản máy chủ.")
		return
	_file=FileAccess.open(_partial,FileAccess.READ_WRITE if _offset>0 else FileAccess.WRITE)
	if _file==null:
		_fail("Không mở được file tải xuống.")
		return
	if _offset>0:
		_file.seek_end()
		if _file.get_position()!=_offset:
			_fail("File tải dở thay đổi. Hãy thử lại.")
			return
	downloaded=_offset
	_last_flush=_offset
	state="body"

func _close_file()->void:
	if _file!=null:
		_file.flush()
		_file.close()
		_file=null

func _verify(path:String)->void:
	_checked_path=path
	state="verify"
	set_process(true)
	progress.emit("Đang xác minh SHA-256…",total,total)
	_thread=Thread.new()
	if _thread.start(_check_file.bind(path,str(manifest.sha256),int(manifest.entry_count)))!=OK:
		_thread=null
		_fail("Không thể kiểm tra tài nguyên. Hãy thử lại.")

func _check_file(path:String,expected:String,entries:int)->Dictionary:
	var digest:=FileAccess.get_sha256(path)
	return {"digest":digest,"valid":digest==expected and _validate_pck_paths(path,entries)}

# Extra defense before mounting trusted bytes: standalone v4 Godot art-only
# packs are the only permitted format. Never mount scripts/project config,
# traversal paths or arbitrary overlays, even with a mistaken build manifest.
func _validate_pck_paths(path:String,expected_entries:int)->bool:
	var f:=FileAccess.open(path,FileAccess.READ)
	if f==null:return false
	var length:=f.get_length()
	if length<116 or f.get_buffer(4).get_string_from_ascii()!="GDPC":return false
	for expected in [4,4,8,0,2]:
		if f.get_32()!=expected:return false
	var data_base:=f.get_64()
	var directory:=f.get_64()
	if data_base!=112 or directory<=data_base or directory>=length-4:return false
	f.seek(directory)
	if f.get_32()!=expected_entries:return false
	var seen:Dictionary={}
	for i in expected_entries:
		if f.get_position()+4>length:return false
		var n:=f.get_32()
		if n<=0 or n>4096 or n%4!=0 or f.get_position()+n+36>length:return false
		var encoded:=f.get_buffer(n)
		var cut:=encoded.size()
		while cut>0 and encoded[cut-1]==0:cut-=1
		if cut==0 or encoded.slice(0,cut).has(0):return false
		var name:=encoded.slice(0,cut).get_string_from_utf8()
		if name.is_empty() or "\\" in name or ":" in name or seen.has(name):return false
		for part in name.split("/"):
			if part in ["",".",".."]:return false
		seen[name]=true
		var allowed:=name==ART_MARKER or name in WORLD_IMPORTS
		if name.begins_with(".godot/imported/"):
			allowed=name.ends_with(".scn") or name.ends_with(".ctex")
		for prefix in ART_PATHS:
			if name.begins_with(prefix):
				for ending in ART_SUFFIXES:
					if name.ends_with(ending):allowed=true
		if not allowed:return false
		var offset:=f.get_64()
		var bytes:=f.get_64()
		f.get_buffer(16) # exporter MD5, already authenticated by whole-pack SHA
		if f.get_32()!=0 or offset<0 or bytes<0 or offset>directory-data_base or bytes>directory-data_base-offset:return false
	var valid:=f.get_position()==length and seen.has(ART_MARKER)
	f.close()
	return valid

func _finish_verification(result:Dictionary)->void:
	if str(result.digest)!=str(manifest.sha256):
		if DirAccess.remove_absolute(_checked_path)!=OK:
			_fail("Không xóa được gói cache bị lỗi. Kiểm tra dung lượng và quyền lưu.")
			return
		downloaded=0
		if _checked_path==_final:
			# Cache damaged: keep a valid resumable partial if present.
			downloaded=_size(_partial)
			if downloaded>total:
				if DirAccess.remove_absolute(_partial)!=OK:
					_fail("Không xóa được phần tải không hợp lệ.")
					return
				downloaded=0
			if downloaded==total:
				_verify(_partial)
				return
			_begin_download()
		else:
			_fail("Gói tải không đúng mã kiểm tra. Thử lại để tải bản sạch.")
		return
	if not bool(result.valid):
		_fail("Gói tải có cấu trúc không hợp lệ. Không nạp file vào game.")
		return
	if _checked_path==_partial:
		if DirAccess.rename_absolute(_partial,_final)!=OK:
			_fail("Không lưu được gói tài nguyên đã xác minh.")
			return
	if not ProjectSettings.load_resource_pack(_final,false):
		_fail("Tài nguyên đã tải nhưng không tương thích với game. Hãy kiểm tra phiên bản.")
		return
	if FileAccess.get_file_as_string(str(manifest.marker))!=str(manifest.version) or not _all_required():
		_fail("Gói tài nguyên thiếu dữ liệu cần thiết. Kiểm tra phiên bản game.")
		return
	_succeed()

func _succeed()->void:
	state="ready"
	ready_to_play=true
	progress.emit("Tài nguyên đã sẵn sàng",total,total)
	set_process(false)
	completed.emit()

func _fail(message:String)->void:
	_close_file()
	if _client!=null:
		_client.close()
		_client=null
	state="error"
	last_error=message
	set_process(false)
	failed.emit(message)

func _notification(what:int)->void:
	if what==NOTIFICATION_APPLICATION_PAUSED and _file!=null:
		_file.flush()
	# iOS may suspend or kill a backgrounded app. The next cold boot resumes
	# from the saved byte count; on active resume proactively reconnect instead
	# of leaving the user to wait on an expired mobile socket.
	if what==NOTIFICATION_APPLICATION_RESUMED and state in ["connect","headers","body"]:
		_close_file()
		if _client!=null:_client.close()
		_client=null
		downloaded=_size(_partial)
		if downloaded==total:_verify(_partial)
		else:_begin_download()

func _exit_tree()->void:
	_close_file()
	if _client!=null:
		_client.close()
		_client=null
	if _thread!=null and _thread.is_started():
		_thread.wait_to_finish()
