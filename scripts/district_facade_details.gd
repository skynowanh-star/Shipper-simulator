extends Node3D
## QA1.6 core-only facade upgrade. The existing GLB has 2 indexed triangles
## per window quad, with no UV, and a duplicate flat teal window material.
## Fit UV/texture and small genuine sill/lintel geometry to the original pane.
## No new wall/collider, no changes to map placement or hosted art source.
## Tiles are prepared near the camera ahead of view, then released when far.
const ART:="res://assets/antigravity_v1/materials/"
const SHADER:=preload("res://assets/pho/district_windows.gdshader")
const FRAME_RANGE:=125.0
const PANE_RANGE:=200.0
const PREPARE_RANGE:=290.0
const EVICT_RANGE:=430.0
var _tiles:Array[Dictionary]=[]
var coverage:RefCounted
var _pane:ShaderMaterial
var _sill:StandardMaterial3D
var _frame_mesh:BoxMesh
var _running:=false
var _preparing:=false
var _elapsed:=0.0
var prepared_total:=0
var prepared_panels:=0
var converted_doors:=0
var geometry_strips:=0
var _prepared_count:=0
const MAX_PREPARED:=24

func _ready()->void:
	set_process(false)

func register_pane(node:MeshInstance3D)->void:
	# Keep the original mesh available, so evicting distant details does not
	# alter city geometry or permanently consume RAM as the player travels.
	_tiles.append({"node":node,"mesh":node.mesh,"material":node.material_override,"detail":null,"failed":false,"count":0,"doors":0,"strips":0})

func finish()->void:
	if _tiles.is_empty():return
	_pane=ShaderMaterial.new()
	_pane.shader=SHADER
	for entry in [["modern","window_modern"],["wood","win_wood_glass"],["folding_gate","door_iron_fold"],["roller","shutter_metal"]]:
		var path:=ART+str(entry[1])+"/albedo.png"
		var tex:=load(path) as Texture2D if ResourceLoader.exists(path) else null
		if tex==null:
			push_warning("Missing hosted facade texture "+path+"; original windows retained")
			return
		_pane.set_shader_parameter(str(entry[0]),tex)
	_sill=StandardMaterial3D.new()
	_sill.albedo_color=Color.WHITE
	_sill.vertex_color_use_as_albedo=true
	_sill.albedo_texture=load(ART+"tile_ceramic/albedo.png") as Texture2D
	_sill.uv1_triplanar=true
	_sill.uv1_world_triplanar=true
	_sill.uv1_scale=Vector3.ONE*.85
	_sill.roughness=.79
	_frame_mesh=BoxMesh.new()
	_frame_mesh.size=Vector3.ONE
	_frame_mesh.material=_sill
	_running=true
	GameSettings.changed.connect(_update_quality)
	_update_quality()
	# City visual setup first supplies its exact fitted GLB coverage.
	# A standalone structural test can call prepare_near() explicitly.
	set_process(false)

func start_with_coverage(source:RefCounted)->void:
	coverage=source
	if _running:set_process(true)

func _update_quality()->void:
	var tier:=int(GameSettings.values.quality)
	for tile in _tiles:
		tile.node.visibility_range_end=140. if tier==0 else PANE_RANGE
		if tile.detail!=null:tile.detail.visibility_range_end=80. if tier==0 else FRAME_RANGE

func _process(delta:float)->void:
	if not _running or _preparing:return
	var cam:=get_viewport().get_camera_3d()
	if cam==null:return
	# The preparation range exceeds the visible range by 90m; at urban
	# riding speed this leaves multiple seconds to prepare before a tile is seen.
	_elapsed+=delta
	if _elapsed<.075:return
	_elapsed=0.
	prepare_near(cam.global_position,false)

func prepare_near(pos:Vector3,all_visible:bool=false)->void:
	if not _running:return
	var best:Dictionary={}
	var best_dist:=INF
	for tile in _tiles:
		var node:MeshInstance3D=tile.node
		if not is_instance_valid(node):continue
		var distance:=Vector2(node.global_position.x-pos.x,node.global_position.z-pos.z).length()
		if tile.detail!=null:
			if distance>EVICT_RANGE:_release(tile)
			continue
		if distance>PREPARE_RANGE or tile.failed:continue
		if all_visible and distance<=PANE_RANGE+35. and _prepared_count<MAX_PREPARED:
			_prepare(tile)
		elif distance<best_dist:
			best_dist=distance
			best=tile
	if not all_visible and not best.is_empty():
		# A player who traverses the whole city must not strand the cache full
		# of farther tiles. Evict only well beyond display range.
		if _prepared_count>=MAX_PREPARED:
			var farthest:Dictionary={}
			var far_dist:=PANE_RANGE+50.
			for tile in _tiles:
				if tile.detail==null:continue
				var d:float=tile.node.global_position.distance_to(pos)
				if d>far_dist:
					far_dist=d
					farthest=tile
			if not farthest.is_empty() and best_dist+60.<far_dist:_release(farthest)
		if _prepared_count<MAX_PREPARED:_prepare_async(best)

func _release(tile:Dictionary)->void:
	var node:MeshInstance3D=tile.node
	node.mesh=tile.mesh
	node.material_override=tile.material
	var detail:MultiMeshInstance3D=tile.detail
	detail.hide()
	detail.queue_free()
	tile.detail=null
	_prepared_count-=1

func _prepare_async(tile:Dictionary)->void:
	_preparing=true
	await _prepare(tile,true)
	_preparing=false

# Production conversion yields between bounded CPU chunks. The caller keeps
# the original pane visible until the new pane and real frame batch are ready.
# Synchronous mode is useful only for deterministic regression/capture scripts.
func _prepare(tile:Dictionary,cooperative:bool=false)->void:
	if tile.failed or tile.detail!=null:return
	tile.failed=true # do not repeatedly rebuild unexpected topology
	var node:MeshInstance3D=tile.node
	var source:Mesh=tile.mesh
	if source.get_surface_count()!=1:return
	var data:Array=source.surface_get_arrays(0)
	var positions:PackedVector3Array=data[Mesh.ARRAY_VERTEX]
	var normals:PackedVector3Array=data[Mesh.ARRAY_NORMAL]
	var indices:PackedInt32Array=data[Mesh.ARRAY_INDEX]
	if indices.size()%6!=0 or positions.size()!=indices.size()/6*4 or normals.size()!=positions.size():return
	# The exporter uses four unique vertices per pane. Every pair of triangle
	# indices must therefore refer to consecutive four-vertex ranges.
	var uv:=PackedVector2Array()
	uv.resize(positions.size())
	var colors:=PackedColorArray()
	colors.resize(positions.size())
	var strips:Array[Transform3D]=[]
	var tint:=PackedColorArray()
	var door_count:=0
	var deadline:=Time.get_ticks_usec()+3500
	for q in range(0,indices.size(),6):
		if cooperative and q%96==0 and Time.get_ticks_usec()>deadline:
			await get_tree().process_frame
			deadline=Time.get_ticks_usec()+3500
		var start:=floori(q/6.0)*4
		var valid:=true
		for k in range(q,q+6):
			if indices[k]<start or indices[k]>=start+4:
				valid=false
				break
		if not valid:return
		var normal:=normals[start]
		normal.y=0.
		normal=normal.normalized()
		if normal.length_squared()<.5:return
		var right:=Vector3.UP.cross(normal).normalized()
		var lo:=INF
		var hi:=-INF
		var ylo:=INF
		var yhi:=-INF
		var center:=Vector3.ZERO
		for k in range(start,start+4):
			var v:=positions[k]
			var x:=v.dot(right)
			lo=minf(lo,x)
			hi=maxf(hi,x)
			ylo=minf(ylo,v.y)
			yhi=maxf(yhi,v.y)
			center+=v*.25
		var width:=hi-lo
		var height:=yhi-ylo
		if width<.05 or height<.1:return
		var world:=node.position+center
		var seed:=posmod(hash(Vector2i(floori(world.x*2.),floori(world.z*2.)))+floori(center.y*100.),10000)
		var ground_access:=ylo<.8 and height>1.8
		var kind:=0.1 if seed%4<2 else (.3 if seed%4==2 else .9)
		if ground_access:
			# The original lower tall blue "window" looks like a floating door.
			# Bring some to the visible threshold while retaining the solid wall.
			kind=.5 if seed%3!=0 else .7
			door_count+=1
		var style:=Color(kind,float(seed%5)/4.,float(seed%9)/8.,1.0)
		for k in range(start,start+4):
			var v:=positions[k]
			var is_bottom:=absf(v.y-ylo)<.02
			uv[k]=Vector2(clampf((v.dot(right)-lo)/width,0.,1.),clampf((yhi-v.y)/height,0.,1.))
			colors[k]=style
			if ground_access and is_bottom:
				v.y=.045
				positions[k]=v
		# True narrow extruded masonry sills, lintels and door jambs (rather
		# than dark rectangles printed on the wall). Limit geometry to lower
		# storeys and occasional upper windows; textured panes cover all floors.
		# Old exterior pane is +.039m. Furthest detail face is <.18m.
		if (center.y<4.7 or seed%3==0) and (coverage==null or not coverage.covers_panel(world,normal)):
			var basis:=Basis(right,Vector3.UP,normal)
			var c:=center
			var stone:=Color("#9b967f") if seed%3==0 else (Color("#b5ac99") if seed%3==1 else Color("#777f7b"))
			if not ground_access:
				strips.append(Transform3D(basis.scaled_local(Vector3(width+.10,.09,.14)),Vector3(c.x,ylo-.027,c.z)+normal*.060))
				tint.append(stone)
			# Strong narrow head trim articulates horizontal shadows.
			strips.append(Transform3D(basis.scaled_local(Vector3(width+.12,.075,.11)),Vector3(c.x,yhi+.028,c.z)+normal*.049))
			tint.append(stone.lightened(.10))
			if ground_access:
				for side in [-1.0,1.0]:
					strips.append(Transform3D(basis.scaled_local(Vector3(.065,yhi-.025,.108)),Vector3(c.x,yhi*.5,c.z)+right*float(side)*(width*.5+.025)+normal*.041))
					tint.append(stone)
	var out:Array=[]
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX]=positions
	out[Mesh.ARRAY_NORMAL]=normals
	out[Mesh.ARRAY_INDEX]=indices
	out[Mesh.ARRAY_TEX_UV]=uv
	out[Mesh.ARRAY_COLOR]=colors
	var detail_mesh:=ArrayMesh.new()
	detail_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,out)
	if detail_mesh.get_surface_count()!=1:return
	var mm:=MultiMesh.new()
	mm.transform_format=MultiMesh.TRANSFORM_3D
	mm.use_colors=true
	mm.mesh=_frame_mesh
	mm.instance_count=strips.size()
	for i in strips.size():
		if cooperative and i%64==0 and Time.get_ticks_usec()>deadline:
			await get_tree().process_frame
			deadline=Time.get_ticks_usec()+3500
		mm.set_instance_transform(i,strips[i])
		mm.set_instance_color(i,tint[i])
	var detail:=MultiMeshInstance3D.new()
	detail.name="FittedFrame"
	detail.multimesh=mm
	detail.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	detail.visibility_range_end=FRAME_RANGE if int(GameSettings.values.quality)>0 else 80.0
	detail.visibility_range_end_margin=18.
	# Commit all visible changes together at frame boundary.
	node.mesh=detail_mesh
	node.material_override=_pane
	node.add_child(detail)
	tile.detail=detail
	tile.failed=false
	tile.count=indices.size()/6
	tile.doors=door_count
	tile.strips=strips.size()
	_prepared_count+=1
	prepared_total+=1
	prepared_panels+=int(tile.count)
	converted_doors+=door_count
	geometry_strips+=strips.size()
