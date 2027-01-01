extends Node
var total:=0
var failed:=0
func check(ok: bool, message: String) -> void:
	total+=1
	if ok: print("PASS: ",message)
	else:
		failed+=1
		push_error("FAIL: "+message)
func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	GameState.set_process(false)
	var world := preload("res://scenes/main.tscn").instantiate()
	add_child(world)
	await get_tree().process_frame
	check(world.load_zone("osm_city"),"OSM map")
	check(GameState.create_character("Story QA","Xanh ngọc","59-QA","Sài Gòn"),"new save")
	GameState.resume_game()
	check(GameState.start_shift_now(),"immediate shift")
	check(GameState.campaign_status().completed==0,"first chapter")
	for i in 8:
		GameState.order={"stage":"delivery","from":0,"to":12+i,"integrity":100}
		GameState.complete_order(15000,0,1.0)
	check(GameState.campaign.good==8 and GameState.campaign.doors.size()==8,"good orders and unique destinations")
	check(GameState.campaign_status().completed==3,"chapters progress by actual orders")
	var before:=GameState.money
	GameState.complete_order(15000,0,1.0)
	check(GameState.money==before and GameState.campaign.good==8,"no replay or duplicate revenue")
	for i in 3:
		GameState.ledger.completed=1
		GameState.ledger.failed=0
		GameState.shift_violations=0
		GameState.phase="work"
		GameState.close_shift()
		GameState.phase="room"
		GameState.sleep_next_day()
	check(GameState.campaign.clean==3,"three clean shifts")
	GameState.phase="work"
	GameState.money=2500000
	check(GameState.bank_transfer(200000,true,GameState.facility_position("bank")),"savings")
	check(GameState.bank_transfer(100000,false,GameState.facility_position("bank")),"withdraw")
	check(GameState.campaign.savings==200000 and GameState.campaign_status().completed==5,"savings chapter retained")
	check(GameState.purchase_vehicle("underbone",GameState.facility_position("shop")),"vehicle milestone")
	for i in 22:
		GameState.order={"stage":"delivery","from":0,"to":12+i%8,"integrity":100}
		GameState.complete_order(15000,0,1.0)
	check(GameState.campaign_status().completed==6,"complete story")
	check(GameState.save_game(),"persist")
	GameState.campaign={"good":0,"doors":[],"clean":0,"savings":0}
	check(GameState.load_game() and GameState.campaign_status().completed==6,"story save roundtrip")
	var phone=world.get_node("HUD/SafeArea/CareerPhone")
	phone.open_phone()
	phone._set_tab("story")
	check(phone.content.get_child_count()>=4,"story tab visible")
	phone.close_phone()
	var legacy:=GameState.snapshot()
	legacy.erase("campaign")
	var f:=FileAccess.open(GameState.SAVE_PATH,FileAccess.WRITE)
	f.store_string(JSON.stringify(legacy));f.close()
	check(GameState.load_game() and GameState.career_deliveries==30 and GameState.campaign.good==0,"legacy save preserves real totals")
	check(GameState.campaign.doors.size()==8,"legacy history known destinations")
	print("Campaign QA: %d/%d PASS" % [total-failed,total])
	get_tree().quit(0 if failed==0 else 1)
