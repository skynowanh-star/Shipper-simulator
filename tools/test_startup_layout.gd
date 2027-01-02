extends SceneTree
## Visual regression harness. Run a thin test PCK with local, throttled HTTP
## delivery and a real renderer (not --headless); use --asset-local-test.
## Isolated test dir only. Captures real active loading at portrait and
## landscape viewport sizes; no AI/mock proof or click simulation.
var _failures:=0
func _initialize()->void:_run.call_deferred()
func _gate()->Node:
	var gate:=root.get_node_or_null("StartupGate")
	if gate==null and current_scene!=null:gate=current_scene.get_node_or_null("StartupGate")
	return gate
func _output()->String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="):return arg.trim_prefix("--capture-dir=")
	return "user://"
func _capture(label:String,desired:Vector2i)->void:
	root.size=desired
	for i in 12:await process_frame
	var gate:=_gate()
	if gate==null:
		push_error("FAIL: loader left before capture; throttle local server")
		_failures+=1
		return
	var rect:Rect2=root.get_visible_rect()
	var box:Rect2=gate.card.get_global_rect()
	var covers:bool=gate.base.size.is_equal_approx(rect.size)
	var fits:bool=Rect2(Vector2.ZERO,gate.base.size).encloses(box)
	var art=gate.base.get_node_or_null("OriginalKeyArt")
	var art_ok:bool=not ResourceLoader.exists("res://assets/loading/qa140_keyart.jpg") or (art!=null and art.size.is_equal_approx(gate.base.size))
	await RenderingServer.frame_post_draw
	var img:=root.get_texture().get_image()
	var corners_ok:=true
	for point in [Vector2i(6,6),Vector2i(img.get_width()-7,6),Vector2i(6,img.get_height()-7),Vector2i(img.get_width()-7,img.get_height()-7)]:
		var c:=img.get_pixelv(point)
		if maxf(c.r,maxf(c.g,c.b))<.045:corners_ok=false
	var target:=_output().path_join(label+".png")
	if img.save_png(target)!=OK:_failures+=1
	if not covers or not fits or not corners_ok or not art_ok:_failures+=1
	print("LAYOUT ",label," window=",root.size," viewport=",rect.size," root=",gate.base.size," card=",box," full=",covers," fits=",fits," nonblack_corners=",corners_ok," keyart_full=",art_ok," download=",gate.manager.downloaded," output=",target)
func _run()->void:
	change_scene_to_file(str(ProjectSettings.get_setting("application/run/main_scene")))
	await scene_changed
	var start:=Time.get_ticks_msec()
	while Time.get_ticks_msec()-start<15000:
		await process_frame
		var gate:=_gate()
		if gate!=null and gate.manager.downloaded>0 and gate.manager.state=="body":break
	await _capture("loading_portrait",Vector2i(540,960))
	await _capture("loading_landscape",Vector2i(960,540))
	quit(0 if _failures==0 else 1)
