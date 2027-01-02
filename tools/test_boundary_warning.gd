extends SceneTree
const BoundaryHint:=preload("res://scripts/boundary_hint.gd")
var failures:=0
func _initialize()->void:
	# Asymmetric real map extents. Outer edge warnings are directional.
	var b:=Rect2(-500,-700,1400,1400)
	check(not BoundaryHint.approaching(b,Vector2(890,0),Vector2(0,12),20),"parallel valid street never warns")
	check(not BoundaryHint.approaching(b,Vector2(890,0),Vector2(-5,2),20),"moving in from eastern edge never warns")
	check(BoundaryHint.approaching(b,Vector2(890,0),Vector2(5,2),20),"approaching actual east edge warns")
	check(BoundaryHint.approaching(b,Vector2(-490,0),Vector2(-5,0),20),"approaching actual west edge warns")
	check(BoundaryHint.approaching(b,Vector2(0,-690),Vector2(0,-5),20),"approaching actual north edge warns")
	check(BoundaryHint.approaching(b,Vector2(0,690),Vector2(0,5),20),"approaching actual south edge warns")
	check(not BoundaryHint.approaching(b,Vector2(0,0),Vector2(10,0),20),"interior has no false warning")
	check(BoundaryHint.approaching(b,Vector2(901,0),Vector2.ZERO,20),"out-of-bounds reports")
	check(not BoundaryHint.approaching(b,Vector2(890,0),Vector2.ZERO,20),"stationary boundary-side delivery no repeated warning")
	print("Boundary QA failures=",failures)
	quit(1 if failures else 0)
func check(ok:bool,description:String)->void:
	print(("PASS " if ok else "FAIL ")+description)
	if not ok:failures+=1
