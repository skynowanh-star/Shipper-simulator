extends Node
var total := 0
var failed := 0

func check(ok: bool, msg: String) -> void:
	total += 1
	if ok: print("PASS: ",msg)
	else:
		failed += 1
		push_error("FAIL: "+msg)

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	GameState.set_process(false)
	var world := preload("res://scenes/main.tscn").instantiate()
	add_child(world)
	await get_tree().process_frame
	check(world.load_zone("osm_city"),"OSM map")
	check(GameState.create_character("Economy QA","Xanh ngọc","59-QA","Sài Gòn"),"new profile")
	GameState.resume_game()
	GameState.advance_clock(30)
	var player = world.get_node("Player")
	var order_manager = world.get_node("OrderManager")
	var phone = world.get_node("HUD/SafeArea/CareerPhone")
	check(is_instance_valid(phone),"phone overlay mounted")
	var at_bank: Vector3 = GameState.facility_position("bank")
	var at_shop: Vector3 = GameState.facility_position("shop")
	var old_cash := GameState.money
	check(not GameState.bank_transfer(50000,true,at_bank+Vector3(30.0,0,0)),"remote ATM rejects")
	check(not GameState.bank_transfer(-100,true,at_bank),"reject negative amount")
	check(not GameState.bank_transfer(old_cash+1,true,at_bank),"reject insufficient cash")
	check(GameState.bank_transfer(50000,true,at_bank) and GameState.money == old_cash-50000 and GameState.bank_balance == 50000,"deposit conservation")
	check(GameState.bank_transfer(20000,false,at_bank) and GameState.money == old_cash-30000 and GameState.bank_balance == 30000,"withdraw conservation")
	check(not GameState.bank_transfer(30001,false,at_bank),"reject insufficient bank")
	GameState.money = 2000000
	check(not GameState.purchase_vehicle("scooter",at_shop),"progression lock")
	GameState.career_deliveries = 15
	check(not GameState.purchase_vehicle("scooter",at_shop+Vector3(30.0,0,0)),"remote shop rejects")
	check(GameState.purchase_vehicle("underbone",at_shop),"purchase")
	check(GameState.money == 1400000 and GameState.owned_vehicles.has("underbone"),"purchase charges once")
	check(not GameState.purchase_vehicle("underbone",at_shop),"duplicate purchase rejects")
	GameState.order.clear()
	order_manager.generate_offer()
	phone.open_phone()
	check(get_tree().paused and phone.modal.visible,"phone pauses")
	phone._set_tab("bank")
	check(phone.content.get_child_count()>0,"bank tab builds")
	phone._set_tab("shop")
	check(phone.content.get_child_count()>0,"shop tab builds")
	phone._set_tab("income")
	check(phone.content.get_child_count()>0,"income tab builds")
	phone._set_tab("support")
	check(phone.content.get_child_count()>0,"support tab builds")
	phone._set_tab("orders")
	check(phone.content.get_child_count()>0,"order tab builds")
	phone.close_phone()
	check(not get_tree().paused,"phone resumes")
	check(order_manager.decline_offer() and GameState.order.is_empty(),"decline offer no active order")
	order_manager.generate_offer()
	order_manager.interact_at(at_shop)
	check(GameState.has_active_order(),"accept offer")
	check(not GameState.select_vehicle("underbone",at_shop),"prevent switch during active delivery")
	GameState.order.boom = false
	GameState.order.change_address = false
	order_manager.interact_at(Config.stop_position(int(GameState.order.from)))
	order_manager.interact_at(Config.stop_position(int(GameState.order.to)))
	check(GameState.career_deliveries == 16 and GameState.delivery_history.size()==1 and GameState.delivery_history[0].success,"delivery tracked")
	var wear := GameState.bike_condition
	var fuel := GameState.fuel
	check(GameState.select_vehicle("underbone",at_shop) and GameState.selected_vehicle=="underbone","select owned vehicle")
	check(is_equal_approx(wear,GameState.bike_condition) and is_equal_approx(fuel,GameState.fuel),"swap preserves wear/fuel")
	check(GameState.save_game(),"save migrated state")
	GameState.bank_balance = 0
	GameState.selected_vehicle = "starter"
	GameState.owned_vehicles.assign(["starter"])
	GameState.delivery_history.clear()
	check(GameState.load_game(),"reload state")
	check(GameState.bank_balance==30000 and GameState.owned_vehicles.has("underbone") and GameState.selected_vehicle=="underbone","bank and vehicle persist")
	check(GameState.career_deliveries==16 and GameState.delivery_history.size()==1,"career persists")
	var old := GameState.snapshot()
	for key in ["bank_balance","owned_vehicles","selected_vehicle","career_deliveries","career_failed","career_income","delivery_history"]:
		old.erase(key)
	var legacy := FileAccess.open(GameState.SAVE_PATH, FileAccess.WRITE)
	legacy.store_string(JSON.stringify(old))
	legacy.close()
	check(GameState.load_game(),"load old save")
	check(GameState.bank_balance==0 and GameState.selected_vehicle=="starter" and GameState.owned_vehicles==["starter"],"old save safe defaults")
	print("Economy QA: %d/%d PASS" % [total-failed,total])
	get_tree().quit(0 if failed==0 else 1)
