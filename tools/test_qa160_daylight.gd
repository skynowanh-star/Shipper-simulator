extends SceneTree
## Pure deterministic lighting tests: no screenshot/FPS claim.
func _initialize()->void:
	var main=load("res://scripts/main.gd")
	var dawn:Dictionary=main._daylight_profile(390.,false,false)
	var morning:Dictionary=main._daylight_profile(525.,false,false)
	var noon:Dictionary=main._daylight_profile(720.,false,false)
	var afternoon:Dictionary=main._daylight_profile(900.,false,false)
	var evening:Dictionary=main._daylight_profile(1110.,false,true)
	var rainy:Dictionary=main._daylight_profile(720.,true,false)
	var ok:bool=dawn.rotation.x>morning.rotation.x and morning.rotation.x>noon.rotation.x and noon.rotation.y>afternoon.rotation.y and evening.rotation.x>noon.rotation.x and rainy.energy<noon.energy and rainy.ambient>=noon.ambient
	for p in [dawn,morning,noon,afternoon,evening,rainy]:
		ok=ok and p.rotation.is_finite() and p.energy>0. and p.ambient>0.
	print("QA160 daylight ", "PASS" if ok else "FAIL", " dawn=",dawn.rotation," noon=",noon.rotation," evening=",evening.rotation)
	quit(0 if ok else 1)
