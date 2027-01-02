extends SceneTree
const Surface:=preload("res://scripts/road_surface_feedback.gd")
func _initialize()->void:run.call_deferred()
func run()->void:
	var s:=Surface.new()
	var rows:Array=[[2.,0.,0.,2,.95,.75],[7.,0.,0.,0,.35,.35],[9.,0.,0.,1,.75,.45],[14.,0.,.9,2,.95,.75]]
	s.configure(rows)
	var ok:=s._rows.size()==2
	ok=ok and s.advance(Vector3(1,0,0),Vector3(2,0,0),4.,.2)==0.
	s.reset()
	ok=ok and s.advance(Vector3(1,0,2),Vector3(2,0,2),12.,.2)==0.
	ok=ok and s.advance(Vector3(1,0,0),Vector3(2,0,0),12.,.2)>0.
	ok=ok and s.advance(Vector3(2,0,0),Vector3(2.3,0,0),12.,.1)==0.
	ok=ok and s.advance(Vector3(2.3,0,0),Vector3(4,0,0),12.,1.2)==0.
	ok=ok and s.advance(Vector3(6,0,0),Vector3(7,0,0),12.,.2)==0.
	ok=ok and s.advance(Vector3(8,0,0),Vector3(9,0,0),12.,.2)==0.
	ok=ok and s.advance(Vector3(1,0,0),Vector3(14,0,0),12.,.2)==0.
	ok=ok and s.advance(Vector3(13,0,0),Vector3(14,0,0),12.,.2)>0.
	var actual:=Surface.new()
	ok=ok and actual.load_data() and actual._rows.size()==210
	var main=load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	current_scene=main
	await process_frame
	if not main.load_zone("osm_city"):quit(1);return
	main.set_process(false)
	main.player.set_physics_process(false)
	var state=root.get_node("GameState")
	state.set_process(false)
	state.running=true
	state.phase="work"
	var wallet:int=state.money
	var ledger=state.ledger.duplicate()
	var order=state.order.duplicate(true)
	var first:Vector2=actual._rows[0].p
	main.player.position=Vector3(first.x-1.,0.,first.y)
	main.player.speed=12.0
	main._update_road_feel(.016)
	main.player.position=Vector3(first.x,0.,first.y)
	main._update_road_feel(.016)
	var jolt:bool=main._road_jolt_strength>0. and main.player.speed<12. and absf(main.camera.v_offset)>0.
	ok=ok and jolt and state.money==wallet and state.ledger==ledger and state.order==order
	main._foot_active=true
	main._update_road_feel(.016)
	ok=ok and main.camera.v_offset==0.
	print("QA160 pothole ", "PASS" if ok else "FAIL", " real potholes=",actual._rows.size()," actual player jolt=",jolt)
	quit(0 if ok else 1)
