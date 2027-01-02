extends SceneTree
func _initialize()->void:run.call_deferred()
func run()->void:
	var state=root.get_node("GameState")
	state.set_process(false)
	state.running=true
	state.phase="work"
	state.money=50000
	state.stamina=100.
	state.ledger.dog_bites=0
	var points:int=state.license_points
	var old_road:int=state.ledger.road_penalty
	var old_penalty:int=state.ledger.penalty
	var one:Dictionary=state.handle_dog_bite()
	var ok:bool=one.cost==15000 and state.money==35000 and state.stamina==96. and state.ledger.penalty==old_penalty+15000 and state.ledger.road_penalty==old_road and state.license_points==points
	state.money=2000
	var two:Dictionary=state.handle_dog_bite()
	ok=ok and two.cost==2000 and state.money==0 and state.stamina==92. and state.ledger.dog_bites==2
	ok=ok and state.handle_dog_bite().is_empty() and state.stamina==92. and state.money==0
	state.phase="room"
	state.ledger.dog_bites=0
	ok=ok and state.handle_dog_bite().is_empty()
	print("QA160 fictional dog incident ","PASS" if ok else "FAIL")
	quit(0 if ok else 1)
