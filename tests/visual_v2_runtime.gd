extends Node
var failures := 0
func verify(ok:bool,msg:String)->void:
	print("PASS: " if ok else "FAIL: ",msg)
	if not ok:failures+=1

func _ready()->void:
	run.call_deferred()

func run()->void:
	var main:=preload("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	verify(main.load_zone("osm_city"),"actual city loads with shared-atlas assets")
	await get_tree().process_frame
	var detail:=main.get_node("City/VisualCityV2")
	print("Facade modules: ",detail.placed_facades," street props: ",detail.placed_props," pedestrians: ",detail._pedestrians.size()," visual tiles: ",detail._tiles.size())
	verify(detail.placed_facades>=10,"real modular street meshes placed")
	verify(detail.placed_props>=5,"street props present")
	verify(detail._tiles.size()>0,"tile-batched meshes")
	verify(detail._pedestrians.size()>0,"pedestrian models and routes")
	var bike:=main.get_node("Player/Visual/VisualBikeAdapter")
	GameState.create_character("Visual QA","Xanh ngọc","59-QA","Sài Gòn")
	GameState.resume_game()
	GameState.advance_clock(30)
	GameState.owned_vehicles.assign(["starter","underbone","scooter"])
	var shop:=GameState.facility_position("shop")
	verify(GameState.select_vehicle("underbone",shop),"physical shop selects underbone")
	verify(is_instance_valid(bike.model) and bike.wheel_front!=null and bike.wheel_rear!=null,"underbone visible with wheel nodes")
	var old:float=bike.wheel_front.rotation.x
	bike.animate(.1,5,.5,0,0)
	verify(not is_equal_approx(bike.wheel_front.rotation.x,old),"wheel animation uses real movement")
	verify(GameState.select_vehicle("scooter",shop),"physical shop selects scooter")
	verify(is_instance_valid(bike.model) and bike.model.name.to_lower().contains("scooter"),"separate scooter model")
	verify(GameState.select_vehicle("starter",shop) and is_instance_valid(bike.model),"starter uses rounded model")
	verify(bike._new_asset,"new hero asset selected")
	verify(detail.facade_types_used.size()>=15 and detail.people_types_used.size()==8,"diverse V2 facade and NPC assets actually placed")
	print("Distinct facades: ",detail.facade_types_used.size(),", NPCs: ",detail.people_types_used.size(),", facilities: ",detail.facility_facades)
	bike.set_profile_color(Color("#674ca0"))
	print("Profile color applied: ",bike._profile_applied)
	verify(detail.facility_facades.has("bank") and detail.facility_facades.has("shop"),"bank/shop have matching facade near safe service bay")
	var traffic:=main.get_node("GraphTraffic")
	verify(traffic.vehicles.size()>=6,"real AI vehicles remain active")
	main.get_node("City").set_night_lights(true)
	verify(detail._night,"night lights switch")
	print("Visual V2 runtime: ", "PASS" if failures==0 else "%d FAIL"%failures)
	get_tree().quit(0 if failures==0 else 1)
