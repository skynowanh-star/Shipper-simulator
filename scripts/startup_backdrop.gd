extends Control
## Original lightweight vector skyline: no 3D assets or shader compilation
## on the menu/loading path. Repaint for every real viewport aspect change.
func _ready()->void:
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)
	queue_redraw()

func _draw()->void:
	if size.x<1 or size.y<1:return
	draw_rect(Rect2(Vector2.ZERO,size),Color("#09212a"))
	for i in 32:
		var t:=float(i)/31.0
		draw_rect(Rect2(0,size.y*t,size.x,ceilf(size.y/32.0)+4),Color("#09212a").lerp(Color("#0e4850"),t))
	var hz:=size.y*.72
	draw_circle(Vector2(size.x*.84,size.y*.23),size.y*.14,Color("#dca46b")*Color(1,1,1,.18))
	# Architectural silhouettes inspired by Saigon alley shophouses.
	var rng:=RandomNumberGenerator.new()
	rng.seed=437
	for layer in 2:
		var x:=0.0
		var base:=hz+(26.0 if layer==1 else 0.0)
		while x<size.x:
			var w:=rng.randf_range(size.y*.065,size.y*.125)
			var h:=rng.randf_range(size.y*.075,size.y*.28)*(1.0 if layer==0 else .7)
			var top:=base-h
			var body:=Color("#22505a") if layer==0 else Color("#153940")
			draw_rect(Rect2(x,top,w-3,h),body)
			draw_rect(Rect2(x-2,top-4,w+1,4),body.lightened(.08))
			if layer==1:
				for row in int(h/27):
					for col in maxi(1,int(w/22)):
						var window_pos:=Vector2(x+7+col*18,top+10+row*24)
						if window_pos.x+8<x+w-3:
							draw_rect(Rect2(window_pos,Vector2(7,9)),Color("#d6bb8c")*Color(1,1,1,.32) if rng.randf()<.28 else Color("#0d2b33"))
			x+=w
	draw_colored_polygon(PackedVector2Array([Vector2(0,hz+24),Vector2(size.x,hz+24),size,Vector2(0,size.y)]),Color("#0c2932"))
	draw_colored_polygon(PackedVector2Array([Vector2(size.x*.49,hz+24),Vector2(size.x*.51,hz+24),Vector2(size.x*.77,size.y),Vector2(size.x*.23,size.y)]),Color("#23414a"))
	for i in 4:
		var t0:=float(i)*.22+.08
		var t1:=t0+.09
		var y0:=lerpf(hz+24,size.y,t0)
		var y1:=lerpf(hz+24,size.y,t1)
		draw_line(Vector2(size.x*.5,y0),Vector2(size.x*.5,y1),Color("#c9af7b")*Color(1,1,1,.55),2+4*t1)
	draw_rect(Rect2(0,0,size.x,4),Color("#17b49a"))
