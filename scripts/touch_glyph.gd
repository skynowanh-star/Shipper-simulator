extends Control
## Resolution-independent line symbols for touch controls (no icon font required).
var kind := ""
var walking := false
var pressed := false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)

func update_mode(value: bool) -> void:
	if walking == value: return
	walking = value
	queue_redraw()

func _draw() -> void:
	var c := Vector2(size.x * .5, size.y * .39)
	var r := minf(18.0, size.y * .23)
	var col := Color.WHITE if pressed else Color("#e9f9fa")
	var wt := 2.7
	match kind:
		"gas":
			if walking:
				draw_circle(c+Vector2(0,-r*.6),r*.20,col)
				draw_polyline(PackedVector2Array([c+Vector2(-r*.62,r*.07),c+Vector2(0,-r*.23),c+Vector2(r*.64,r*.08)]),col,wt,true)
				draw_line(c+Vector2(0,-r*.23),c+Vector2(0,r*.35),col,wt,true)
				draw_polyline(PackedVector2Array([c+Vector2(-r*.5,r*.9),c+Vector2(0,r*.35),c+Vector2(r*.42,r*.9)]),col,wt,true)
			else:
				for i in 2:
					var y := c.y-r*.6+i*r*.64
					draw_polyline(PackedVector2Array([Vector2(c.x-r*.85,y+r*.55),Vector2(c.x,y),Vector2(c.x+r*.85,y+r*.55)]),col,wt,true)
		"brake":
			draw_arc(c,r*.9,0,TAU,48,col,wt,true)
			draw_line(c+Vector2(-r*.42,0),c+Vector2(r*.42,0),col,wt,true)
		"reverse":
			draw_polyline(PackedVector2Array([c+Vector2(r*.74,-r*.66),c+Vector2(r*.74,r*.25),c+Vector2(-r*.62,r*.25),c+Vector2(-r*.15,-r*.22)]),col,wt,true)
			draw_line(c+Vector2(-r*.62,r*.25),c+Vector2(-r*.15,r*.72),col,wt,true)
