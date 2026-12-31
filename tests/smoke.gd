extends Node
## Run with isolated user data: XDG_DATA_HOME="$(mktemp -d)" godot --headless --path . res://tests/smoke.tscn
var failures := 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error("FAIL: " + message)
	else:
		print("PASS: " + message)

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	if GameState.has_character():
		push_error("Use a fresh isolated XDG_DATA_HOME to avoid overwriting a real save.")
		get_tree().quit(2)
		return
	GameState.set_process(false)
	var world := preload("res://scenes/main.tscn").instantiate()
	add_child(world)
	await get_tree().process_frame
	var orders = world.get_node("OrderManager")
	var bike = world.get_node("Player")
	check(GameState.create_character("QA Shipper","Xanh ngọc","59-QA","Sài Gòn"),"create character")
	check(not GameState.create_character("Other","Xanh ngọc","X","Sài Gòn"),"no accidental overwrite")
	GameState.resume_game()
	check(GameState.phase == "morning" and is_equal_approx(GameState.minute,390.0),"06:30 morning")
	GameState.advance_clock(30)
	check(GameState.phase == "work" and is_equal_approx(GameState.minute,420.0),"07:00 shift start")
	orders.rng.seed = 42
	orders.generate_offer()
	check(GameState.order.stage == "offer", "generate offer")
	GameState.order.boom = false
	GameState.order.change_address = false
	orders.interact_at(Vector3.ZERO)
	check(GameState.order.stage == "pickup", "accept order")
	var pickup := Config.stop_position(int(GameState.order.from))
	orders.interact_at(pickup + Vector3(10,0,0))
	check(GameState.order.stage == "pickup", "cannot collect outside radius")
	orders.interact_at(pickup)
	check(GameState.order.stage == "delivery", "collect order")
	orders.cargo_shock(1.0)
	check(float(GameState.order.integrity) < 100.0, "shock reduces cargo integrity")
	GameState.advance_clock(5)
	check(float(GameState.order.hot) < 100.0,"food cools over time")
	var delivery := Config.stop_position(int(GameState.order.to))
	var old_money := GameState.money
	orders.interact_at(delivery)
	check(GameState.ledger.completed == 1 and GameState.money > old_money,"delivery adds pay and tip")
	check(GameState.save_game(),"write checkpoint")
	var saved_money := GameState.money
	GameState.money = 1
	check(GameState.load_game() and GameState.money == saved_money,"reload checkpoint")
	# Vehicle physical input + fuel, behind a free road intersection.
	Input.action_press("gas")
	for i in 40: await get_tree().physics_frame
	Input.action_release("gas")
	check(bike.speed > 0 and bike.position.z < 0,"gas moves CharacterBody3D")
	check(GameState.fuel < Config.fuel_capacity(0),"driving consumes fuel")
	bike.restore_pose()
	# Forced address change, then boom at destination.
	orders.generate_offer()
	GameState.order.boom = true
	GameState.order.change_address = true
	orders.interact_at(Vector3.ZERO)
	orders.interact_at(Config.stop_position(int(GameState.order.from)))
	var old_target := int(GameState.order.to)
	GameState.advance_clock(9)
	check(bool(GameState.order.address_changed) and int(GameState.order.to) != old_target,"address change reroutes")
	orders.interact_at(Config.stop_position(int(GameState.order.to)))
	check(GameState.ledger.failed == 1 and GameState.order.is_empty(),"boom penalized")
	orders.generate_offer()
	orders.interact_at(Vector3.ZERO)
	GameState.minute = 1019.0
	GameState.advance_clock(1.0)
	check(GameState.phase == "summary" and GameState.ledger.failed == 2 and GameState.ledger.salary == Config.JOBS.food_shipper.salary,"17:00 penalty and daily salary")
	var close_money := GameState.money
	GameState.close_shift()
	check(GameState.money == close_money,"settlement idempotent")
	GameState.advance_clock(60)
	check(GameState.phase == "room","18:00 room")
	GameState.money = 500000
	GameState.stamina = 30
	GameState.morale = 30
	GameState.living_action("meal")
	GameState.living_action("coffee")
	check(GameState.stamina == 60 and GameState.morale == 50,"room recovery")
	GameState.buy_upgrade("thermal_bag")
	check(GameState.upgrades.thermal_bag == 1,"upgrade purchase")
	GameState.day = 30
	GameState.money = 100000
	GameState.sleep_next_day()
	check(GameState.day == 31 and GameState.phase == "morning" and GameState.rent_debt == Config.LIVING.rent - 100000,"rent debt on day 30")
	check(GameState.ledger.completed == 0 and GameState.stamina > 60,"new day resets ledger and recovers")
	GameState.running = false
	print("Smoke failures: ",failures)
	get_tree().quit(0 if failures == 0 else 1)
