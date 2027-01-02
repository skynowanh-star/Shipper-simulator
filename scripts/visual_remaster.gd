extends Node3D
## Real 3D architectural details fit to authoritative OSM wall planes.
## No collision, no new footprint or route, no text billboard fake facade.
const TILE := 100.0
const WallMaterials := preload("res://scripts/wall_materials.gd")
const PALETTE := [Color("#d7c3a2"),Color("#a8b6a6"),Color("#d9cfb5"),Color("#a2b8bd"),Color("#bcb4ad"),Color("#c9a99a")]
const TRIMS := [Color("#59655e"),Color("#655649"),Color("#4c6268"),Color("#786f67")]
var _panes:=ShaderMaterial.new()
var _evening:=false
var _quality_tier:=-1

func set_evening(enabled:bool)->void:
	if _evening==enabled:return
	_evening=enabled
	_panes.set_shader_parameter("evening",enabled)

var _tiles: Dictionary = {}
var counts := {"frame":0, "glass":0,"detail":0,"curb":0,"paving":0,"wall":0,"wall_old":0}
var _reserved: Dictionary = {}

func _part(kind: String, center: Vector3, x: Vector3, dims: Vector3, color: Color) -> void:
	if dims.x <= 0 or dims.y <= 0 or dims.z <= 0: return
	var tile := Vector2i(floori(center.x/TILE),floori(center.z/TILE))
	var key := "%s:%d:%d" % [kind,tile.x,tile.y]
	if not _tiles.has(key): _tiles[key]={"kind":kind,"items":[]}
	var orientation := Basis(x,Vector3.UP,x.cross(Vector3.UP))
	_tiles[key].items.append({"xf":Transform3D(orientation.scaled_local(dims),center),"color":color})
	counts[kind] += 1

func build(graph: RefCounted, lots: Array, supplemental: Array=[], full_house_assets:bool=false, cooperative:bool=false) -> void:
	var deadline:=Time.get_ticks_usec()+8000
	for stop in graph.stops:
		if stop.has("frontage_building"):
			var id := int(stop.frontage_building)
			if not _reserved.has(id): _reserved[id]=[]
			_reserved[id].append(int(stop.frontage_edge))
	for i in graph.footprints.size():
		if cooperative and Time.get_ticks_usec()>deadline:
			await get_tree().process_frame
			deadline=Time.get_ticks_usec()+8000
		var poly: Array = graph.footprints[i]
		var h := float(graph.building_heights[i])
		var area := 0.0
		for j in poly.size():
			var a:Vector3=graph.point_xz(poly[j])
			var b:Vector3=graph.point_xz(poly[(j+1)%poly.size()])
			area += a.x*b.z-b.x*a.z
		for j in poly.size():
			var a:Vector3=graph.point_xz(poly[j])
			var b:Vector3=graph.point_xz(poly[(j+1)%poly.size()])
			var length:=a.distance_to(b)
			if length < 2.8 or h<2.4:continue
			var x: Vector3=(b-a).normalized()
			var out := Vector3(x.z,0,-x.x)*signf(area)
			var center: Vector3=a.lerp(b,.5)
			var trim:Color=TRIMS[(i+j)%TRIMS.size()]
			var wall:Color=PALETTE[i%PALETTE.size()]
			var road:Dictionary=graph.nearest_edge(center)
			var front:=not road.is_empty() and float(road.distance)<14 and out.dot((road.anchor as Vector3)-center)>.25
			var reserved:bool=_reserved.has(i) and _reserved[i].has(j)
			# Distinct cornice, shadow gap and parapet; no components extend >.26m.
			_part("detail",center+out*.07+Vector3.UP*(h-.16),x,Vector3(length-.06,.23,.19),wall.darkened(.18))
			var bays:=clampi(floori(length/2.8),1,5)
			var spacing:=length/float(bays)
			var floor_count:=clampi(floori((h-1.0)/2.8),1,5)
			for f in floor_count:
				var y:=1.55+f*2.8
				if y+.9>h-.1:continue
				if f==0 and reserved:continue
				for k in bays:
					var p:=a+x*((k+.5)*spacing)+Vector3.UP*y
					var w:=minf(spacing*.64,1.65)
					var ht:=1.42 if f>0 else 1.76
					if f==0 and front and (i+j+k)%3==0:
						# Commercial roller shutter with actual ribs and lintel.
						_part("frame",p+out*.035,x,Vector3(w,ht,.07),trim)
						for rib in 9:
							_part("detail",p+out*.082+Vector3.UP*((rib-4)*ht/9.),x,Vector3(w-.06,.035,.035),trim.lightened(.18))
						continue
					# Setback effect: dark casing, tinted pane, physical divide & sill.
					_part("frame",p+out*.065,x,Vector3(w+.15,ht+.18,.15),trim)
					_part("glass",p+out*.146,x,Vector3(w,ht,.035),Color("#354e56").lightened(.04*((i+j+k)%4)))
					_part("detail",p+out*.177,x,Vector3(.047,ht,.037),trim.lightened(.36))
					_part("detail",p+out*.177,x,Vector3(w,.047,.037),trim.lightened(.36))
					_part("detail",p+out*.12-Vector3.UP*(ht*.5+.11),x,Vector3(w+.28,.13,.26),wall)
					if f>0 and front and (k+i+f)%4==0:
						var ac:=p+x*(w*.5-.16)-Vector3.UP*(ht*.5+.38)+out*.11
						_part("frame",ac,x,Vector3(.67,.42,.23),Color("#c6c4b7"))
						_part("detail",ac+out*.13,x,Vector3(.42,.27,.025),Color("#747a73"))
						for vent in 4:
							_part("detail",ac+out*.15+Vector3.UP*((vent-1.5)*.06),x,Vector3(.40,.02,.02),Color("#b4b7b1"))
			# Vertical drain pipes and shallow facade segmentation.
			if length>3.5 and not reserved:
				_part("detail",a+x*.20+out*.09+Vector3.UP*h*.49,x,Vector3(.09,h-.2,.14),trim)
			if front and not reserved and length>3.8:
				_part("detail",center+out*.12+Vector3.UP*2.78,x,Vector3(minf(length-.4,5.7),.22,.24),wall.darkened(.3))
	# Paint/building detail only; flat curbs outside lane boundaries, stop clear
	# of junctions and preserve all pickup and delivery bays.
	for edge in graph.edges:
		if cooperative and Time.get_ticks_usec()>deadline:
			await get_tree().process_frame
			deadline=Time.get_ticks_usec()+8000
		if float(edge.width_m)<3.1: continue
		var a:Vector3=graph.positions[int(edge.a)]
		var b:Vector3=graph.positions[int(edge.b)]
		var length:=a.distance_to(b)
		if length<8:continue
		var x:Vector3=(b-a).normalized()
		var side:=x.cross(Vector3.UP)
		for sign_value in [-1.,1.]:
			var c:Vector3=a.lerp(b,.5)+side*float(sign_value)*(float(edge.width_m)*.5+.13)
			# Avoid actual delivery/access sites; no decorative curb across a frontage.
			# A flat pavement band (non-colliding) makes the street legible;
			# actual road and delivery bay remain authoritative.
			var walk_width:=1.45 if float(edge.width_m)>5.6 else .90
			var walkway:=c+side*float(sign_value)*walk_width*.5
			_part("paving",walkway+Vector3.UP*.022,x,Vector3(length-minf(7.0,length*.36),.028,walk_width),Color("#898477"))
			if length<19 or float(edge.width_m)<5.6: continue
			var safe:=true
			for stop in graph.stops:
				var p:Vector3=graph.point_xz(stop.position_xz)
				if absf((p-c).dot(x))<length*.5+3 and absf((p-c).dot(side))<3:
					safe=false;break
			if safe:
				_part("curb",c+Vector3.UP*.04,x,Vector3(length-14,.055,.20),Color("#b1aea3"))
	# Synthetic houses already use physically sized 5×7 lots and their own safe
	# collision. Add genuine side/rear architecture so buildings look complete
	# from a moving camera, not just shop-front stage scenery.
	for i in lots.size():
		if cooperative and Time.get_ticks_usec()>deadline:
			await get_tree().process_frame
			deadline=Time.get_ticks_usec()+8000
		_lot(lots[i],i,full_house_assets)
	for i in supplemental.size():
		if cooperative and Time.get_ticks_usec()>deadline:
			await get_tree().process_frame
			deadline=Time.get_ticks_usec()+8000
		if not full_house_assets:_infill_side_detail(supplemental[i],i)
		else:
			var lot:Dictionary=supplemental[i]
			var pos:Vector3=lot.pos
			var basis:=Basis(Vector3.UP,float(lot.yaw))
			_part("paving",pos+Vector3.UP*.022,basis.x,Vector3(float(lot.width)+.18,.028,float(lot.depth)+.18),Color("#b9b3a6"))
	if cooperative:await _finish(true)
	else:_finish()

func _lot(lot: Dictionary, seed: int, paving_only:bool=false) -> void:
	var p:Vector3=lot.pos
	var h:=float(lot.height)
	var basis:=Basis(Vector3.UP,float(lot.yaw))
	var wall:Color=PALETTE[seed%PALETTE.size()]
	var trim:Color=TRIMS[seed%TRIMS.size()]
	var style:=int(lot.type)
	# Concrete forecourt / side walkway belongs to existing safe lot, not the roadway.
	_part("paving",p+Vector3.UP*.022,basis.x,Vector3(5.30,.035,7.36),Color("#b9b3a6"))
	_part("paving",p-basis.z*4.35+Vector3.UP*.022,basis.x,Vector3(4.25,.035,1.7),Color("#b7b3a6"))
	if paving_only:return
	var floors:=clampi(floori((h-.9)/2.6),1,4)
	# The source mesh has a detailed street-facing -Z side. Preserve it;
	# give the rear and both long sides the same architectural language.
	for side in [0,1,2]:
		var local_normal:Vector3=[Vector3.LEFT,Vector3.RIGHT,Vector3.BACK][side]
		var out:=basis*local_normal
		var across:=Vector3.UP.cross(out)
		var width:=7.0 if side<2 else 5.0
		var half_depth:=2.5 if side<2 else 3.5
		var center:=p+out*(half_depth+.025)
		var slots:=2 if side==2 else 3
		var spacing:=width/float(slots)
		# thin facade panels deliberately within the 4.95m validated lot radius
		var body_h:=maxf(2.0,h-.7)
		_part("wall_old" if style in [0,2] else "wall",center+Vector3.UP*body_h*.5,across,Vector3(width-.15,body_h,.06),wall)
		_part("detail",center+out*.06+Vector3.UP*.18,across,Vector3(width-.12,.31,.12),trim)
		for f in floors:
			var y:=1.45+f*2.6
			if y+.7>h-.4:continue
			for k in slots:
				var q:=center+across*((k+.5)*spacing-width*.5)+Vector3.UP*y
				var w:=minf(1.36,spacing*.68)
				var ht:=1.24
				if style==0 or style==2:
					w=minf(1.48,spacing*.7)
					ht=.58 if f==0 else .92
				elif style==3:
					w*=.68
					ht=1.45
				elif style==4:
					w=minf(1.72,spacing*.8)
					ht=1.55
				elif style==6 and f==1:
					ht=.65
				# Commercial ground-floor shutters and service entrances.
				if f==0 and style in [0,2,7,8] and (seed+k+side)%2==0:
					_part("frame",q+out*.045,across,Vector3(w+.14,1.95,.10),trim)
					for rib in 7:
						_part("detail",q+out*.11+Vector3.UP*((rib-3)*.25),across,Vector3(w,.035,.025),trim.lightened(.28))
					continue
				_part("frame",q+out*.045,across,Vector3(w+.14,ht+.14,.09),trim)
				_part("glass",q+out*.107,across,Vector3(w,ht,.028),Color("#3d5962").lightened(float((seed+k+f)%4)*.06))
				_part("detail",q+out*.13,across,Vector3(.047,ht,.025),wall.lightened(.25))
				if style!=4:
					_part("detail",q+out*.13,across,Vector3(w,.042,.028),wall.lightened(.25))
				if style==3:
					for shutter in [-1.0,1.0]:
						_part("detail",q+across*float(shutter)*(w*.66)+out*.09,across,Vector3(w*.26,ht,.09),trim)
				if f>0 and style in [3,5,7] and k==0:
					_part("detail",q+out*.12-Vector3.UP*(ht*.5+.35),across,Vector3(w+.26,.34,.21),wall.darkened(.2))
				_part("detail",q+out*.105-Vector3.UP*.72,across,Vector3(w+.21,.095,.19),wall.darkened(.16))
			if f>0:
				_part("detail",center+out*.06+Vector3.UP*(y-1.15),across,Vector3(width-.15,.11,.15),wall.darkened(.18))
		_part("detail",center+out*.07+Vector3.UP*(body_h-.1),across,Vector3(width-.10,.18,.19),trim)
		# downpipe and small AC unit, separately modeled rather than baked stickers.
		if h>5.2 and (seed+side)%3==0:
			var ac:=center+across*(width*.32)+Vector3.UP*3.15
			_part("frame",ac+out*.08,across,Vector3(.64,.43,.18),Color("#b9b9b0"))
			_part("detail",ac+out*.18,across,Vector3(.43,.27,.027),Color("#65706d"))
		_part("detail",center+across*(width*.43)+out*.07+Vector3.UP*body_h*.5,across,Vector3(.075,body_h,.11),trim)

## Lightweight architecture on the side/rear of supplemental row houses.
## Rectangles and decorative projections remain within the baked .40m safety margin.
func _infill_side_detail(lot:Dictionary, seed:int)->void:
	var p:Vector3=lot.pos
	var h:=float(lot.height)
	var w:=float(lot.width)
	var d:=float(lot.depth)
	var b:=Basis(Vector3.UP,float(lot.yaw))
	var trim:Color=TRIMS[seed%TRIMS.size()]
	var wall:Color=PALETTE[(seed*7+int(lot.type))%PALETTE.size()]
	for side in 3:
		var n:Vector3=[-b.x,b.x,b.z][side]
		var x:=Vector3.UP.cross(n)
		var across:=d if side<2 else w
		var center:=p+n*((w if side<2 else d)*.5+.025)
		var body_h:=maxf(2.4,h-.62)
		# A shallow textured facade panel supports window trim instead of floating glass.
		_part("wall_old" if int(lot.type) in [0,2] else "wall",center+Vector3.UP*(body_h*.5),x,Vector3(across-.12,body_h,.052),wall)
		_part("detail",center+n*.045+Vector3.UP*.18,x,Vector3(across-.1,.27,.11),trim)
		var columns:=clampi(floori(across/2.7),1,3)
		var floors:=clampi(floori((h-.85)/2.65),1,4)
		for f in floors:
			var y:=1.50+f*2.65
			if y+.72>body_h:continue
			for k in columns:
				var q:=center+x*((k+.5)*across/columns-across*.5)+Vector3.UP*y
				var win_w:=minf(1.25,across/columns*.57)
				var win_h:=1.12 if f==0 else 1.35
				_part("frame",q+n*.045,x,Vector3(win_w+.16,win_h+.14,.095),trim)
				_part("glass",q+n*.112,x,Vector3(win_w,win_h,.033),Color("#39515b"))
				_part("detail",q+n*.14,x,Vector3(.045,win_h,.025),wall)
				_part("detail",q+n*.115-Vector3.UP*(win_h*.5+.11),x,Vector3(win_w+.21,.10,.16),wall.darkened(.22))
			if f>0:
				_part("detail",center+n*.035+Vector3.UP*(y-1.06),x,Vector3(across-.15,.10,.12),trim.lightened(.16))

func _finish(cooperative:bool=false) -> void:
	var deadline:=Time.get_ticks_usec()+8000
	var cube:=BoxMesh.new()
	cube.size=Vector3.ONE
	var materials: Dictionary={}
	_panes.shader=preload("res://assets/pho/windows.gdshader")
	for kind in counts:
		if kind=="glass":
			materials[kind]=_panes
			continue
		var material:=StandardMaterial3D.new()
		material.vertex_color_use_as_albedo=true
		material.roughness=.84
		if kind in ["wall","wall_old"]:
			WallMaterials.apply(material,kind=="wall_old")
		if kind=="frame":
			material.albedo_texture=preload("res://assets/visual_v3/plaster.png")
			material.uv1_triplanar=true
			material.uv1_world_triplanar=true
			material.uv1_scale=Vector3.ONE*.34
		if kind=="paving":
			material.albedo_texture=preload("res://assets/visual_v3/concrete.png")
			material.uv1_triplanar=true
			material.uv1_world_triplanar=true
			material.uv1_scale=Vector3.ONE*.52
		materials[kind]=material
	for batch in _tiles.values():
		if cooperative and Time.get_ticks_usec()>deadline:
			await get_tree().process_frame
			deadline=Time.get_ticks_usec()+8000
		var mm:=MultiMesh.new()
		mm.transform_format=MultiMesh.TRANSFORM_3D
		mm.use_colors=true
		mm.mesh=cube
		mm.instance_count=batch.items.size()
		for i in batch.items.size():
			mm.set_instance_transform(i,batch.items[i].xf)
			mm.set_instance_color(i,batch.items[i].color)
		var inst:=MultiMeshInstance3D.new()
		inst.name="V3_"+str(batch.kind)
		inst.set_meta("v3_ground",batch.kind in ["curb","paving"])
		inst.multimesh=mm
		inst.material_override=materials[batch.kind]
		inst.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		inst.visibility_range_end=105.0 if batch.kind not in ["curb","paving"] else 145.0
		inst.visibility_range_end_margin=14.0
		add_child(inst)
	_tiles.clear()
	GameSettings.changed.connect(_apply_quality)
	_apply_quality()

func _apply_quality() -> void:
	var tier:=int(GameSettings.values.quality)
	if tier==_quality_tier:return
	_quality_tier=tier
	for node in get_children():
		if not node is MultiMeshInstance3D:continue
		var ground:=bool(node.get_meta("v3_ground",false))
		node.visibility_range_end=[100.,125.,145.][tier] if ground else [74.,90.,105.][tier]
