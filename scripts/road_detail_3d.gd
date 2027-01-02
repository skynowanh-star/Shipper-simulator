extends Node3D
## Low-profile modeled roadside finish. Offline rows are checked against the
## actual exported OSM road polygons, district solids and protected door bays.
## The authoritative ground remains flat: curbs/drains/manholes are visual,
## never an invisible traffic obstacle.
const WallMaterials := preload("res://scripts/wall_materials.gd")
const StreetTextureCache := preload("res://scripts/street_texture_cache.gd")
const TILE := 80.0
var stats:Dictionary={}
var edge_rows:Array=[]
var lane_rows:Array=[]
var _tiles:Dictionary={}
var _materials:Array[Material]=[]
var mesh_count:=0
var triangle_count:=0

func _mat(tint:Color,concrete:bool=false)->StandardMaterial3D:
	var m:=StandardMaterial3D.new()
	m.albedo_color=tint
	m.roughness=.94
	m.cull_mode=BaseMaterial3D.CULL_DISABLED
	if concrete:
		WallMaterials.apply(m,true)
		m.uv1_scale=Vector3.ONE*.82
	return m

func _sidewalk_material(finish:int)->ShaderMaterial:
	var m:=ShaderMaterial.new()
	m.shader=preload("res://assets/pho/sidewalk_finish.gdshader")
	m.set_shader_parameter("finish",finish)
	m.set_shader_parameter("concrete_map",StreetTextureCache.get_texture(WallMaterials.CONCRETE_ALBEDO))
	m.set_shader_parameter("concrete_normal",StreetTextureCache.get_texture(WallMaterials.CONCRETE_NORMAL,true))
	m.set_shader_parameter("stone_map",preload("res://assets/antigravity_v1/materials/stone_granite/albedo.png"))
	return m

func _materials_init()->void:
	_materials=[_sidewalk_material(2),_sidewalk_material(1),_sidewalk_material(0),_mat(Color("#555550")),_mat(Color("#353a3c")),_mat(Color("#666a67"))]
	var metal:=_materials[4] as StandardMaterial3D
	metal.metallic=.55
	metal.roughness=.76
	var asphalt:=_materials[5] as StandardMaterial3D
	asphalt.albedo_texture=StreetTextureCache.get_texture(preload("res://assets/vendor/polyhaven/asphalt_02/albedo.png"))
	asphalt.normal_enabled=true
	asphalt.normal_texture=StreetTextureCache.get_texture(preload("res://assets/vendor/polyhaven/asphalt_02/normal.png"),true)
	asphalt.normal_scale=.65
	asphalt.uv1_triplanar=true
	asphalt.uv1_world_triplanar=true
	asphalt.uv1_scale=Vector3.ONE*.8
	var patch:=_mat(Color("#454847"))
	patch.albedo_texture=asphalt.albedo_texture
	patch.uv1_triplanar=true
	patch.uv1_world_triplanar=true
	patch.uv1_scale=Vector3.ONE*.8
	_materials.append(patch)

func _surface(tile:Vector2i,material:int)->SurfaceTool:
	if not _tiles.has(tile):_tiles[tile]={}
	var t:Dictionary=_tiles[tile]
	if not t.has(material):
		var st:=SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_material(_materials[material])
		t[material]=st
	return t[material]

func _triangle(tile:Vector2i,material:int,a:Vector3,b:Vector3,c:Vector3,normal:Vector3,uvs:PackedVector2Array=PackedVector2Array())->void:
	var st:=_surface(tile,material)
	var points:=[a,b,c]
	for i in 3:
		var v:Vector3=points[i]
		st.set_normal(normal)
		st.set_uv(uvs[i] if uvs.size()==3 else Vector2(v.x,v.z))
		st.add_vertex(v)
	triangle_count+=1

func _quad(tile:Vector2i,material:int,a:Vector3,b:Vector3,c:Vector3,d:Vector3,normal:Vector3,uvs:PackedVector2Array=PackedVector2Array())->void:
	if uvs.size()==4:
		_triangle(tile,material,a,b,c,normal,PackedVector2Array([uvs[0],uvs[1],uvs[2]]))
		_triangle(tile,material,a,c,d,normal,PackedVector2Array([uvs[0],uvs[2],uvs[3]]))
	else:
		_triangle(tile,material,a,b,c,normal)
		_triangle(tile,material,a,c,d,normal)

func _id(p:Vector3)->Vector2i:return Vector2i(floori(p.x/TILE),floori(p.z/TILE))
func _ramp_height(h:float,ramp:float)->float:return minf(h,.055)+maxf(0.,h-.055)*ramp

func _band(tile:Vector2i,material:int,a:Vector3,b:Vector3,out:Vector3,lo:Vector2,hi:Vector2,u0:float=0.,ramp_a:float=1.,ramp_b:float=1.)->void:
	if hi.x<=lo.x+.0001:return
	var a0:=a+out*lo.x+Vector3.UP*_ramp_height(lo.y,ramp_a)
	var b0:=b+out*lo.x+Vector3.UP*_ramp_height(lo.y,ramp_b)
	var b1:=b+out*hi.x+Vector3.UP*_ramp_height(hi.y,ramp_b)
	var a1:=a+out*hi.x+Vector3.UP*_ramp_height(hi.y,ramp_a)
	var normal:Vector3=(Vector3.UP*(hi.x-lo.x)-out*(hi.y-lo.y)*maxf(.2,(ramp_a+ramp_b)*.5)).normalized()
	var u1:=u0+a.distance_to(b)
	_quad(tile,material,a0,b0,b1,a1,normal,PackedVector2Array([Vector2(u0,lo.x),Vector2(u1,lo.x),Vector2(u1,hi.x),Vector2(u0,hi.x)]))

func _edge_piece(tile:Vector2i,a:Vector3,b:Vector3,out:Vector3,depth:float,mode:int,u0:float,ramp_a:float,ramp_b:float)->void:
	var gutter:=minf(.22,depth*.50)
	var top:=.125 if mode!=2 else .075
	var curb_end:=minf(depth*.78,gutter+.17)
	var end:=maxf(curb_end,depth-.045)
	_band(tile,0,a,b,out,Vector2(0,.055),Vector2(gutter*.65,.018),u0,ramp_a,ramp_b)
	_band(tile,0,a,b,out,Vector2(gutter*.65,.018),Vector2(gutter,.043),u0,ramp_a,ramp_b)
	# Rounded coping with two real chamfer breaks, distinct curb face and cap.
	var toe:=minf(curb_end-.025,gutter+.023)
	var shoulder:=minf(curb_end-.012,toe+.04)
	_band(tile,1,a,b,out,Vector2(gutter,.043),Vector2(toe,.058),u0,ramp_a,ramp_b)
	_band(tile,1,a,b,out,Vector2(toe,.058),Vector2(shoulder,top-.018),u0,ramp_a,ramp_b)
	_band(tile,1,a,b,out,Vector2(shoulder,top-.018),Vector2(curb_end,top),u0,ramp_a,ramp_b)
	_band(tile,2 if mode==0 else 1,a,b,out,Vector2(curb_end,top),Vector2(end,top+.004),u0,ramp_a,ramp_b)
	_band(tile,1,a,b,out,Vector2(end,top+.004),Vector2(depth,.026),u0,ramp_a,ramp_b)

func _edge(row:Array)->void:
	var a:=Vector3(float(row[0]),0,float(row[1]))
	var b:=Vector3(float(row[2]),0,float(row[3]))
	var forward:Vector3=(b-a).normalized()
	var out:=Vector3(-forward.z,0,forward.x)*float(row[4])
	var depth:float=float(row[6])
	var mode:int=int(row[7])
	a+=out*(float(row[5])+.065)
	b+=out*(float(row[5])+.065)
	var tile:=_id(a.lerp(b,.5))
	var length:=a.distance_to(b)
	var u0:=a.dot(forward)
	# Taper both ends to the road height in the existing footprint. Every
	# gap in the validated rows now has a visually flush access transition.
	var ramp:=minf(.88,length*.24)
	var start:=a+forward*ramp
	var finish:=b-forward*ramp
	_edge_piece(tile,a,start,out,depth,mode,u0,.0,1.)
	_edge_piece(tile,start,finish,out,depth,mode,u0+ramp,1.,1.)
	_edge_piece(tile,finish,b,out,depth,mode,u0+length-ramp,1.,.0)
	# Small, recessed iron inlet slats, limited to long actual drainage runs.
	var gutter:=minf(.22,depth*.50)
	if length>5.0:
		var p:=a.lerp(b,.52)
		_band(tile,4,p-forward*.24,p+forward*.24,out,Vector2(.045,.039),Vector2(gutter*.86,.039))
		for i in 5:
			var q:=p+forward*(float(i)-2.)*.088
			_band(tile,3,q-forward*.014,q+forward*.014,out,Vector2(.048,.043),Vector2(gutter*.85,.043))

func _disc(tile:Vector2i,p:Vector3,outer:float,inner:float,material:int,n:int=16)->void:
	for i in n:
		var t:=TAU*float(i)/float(n)
		var u:=TAU*float(i+1)/float(n)
		var a:=Vector3(cos(t),0,sin(t))
		var b:=Vector3(cos(u),0,sin(u))
		if inner<=.0:_triangle(tile,material,p,p+a*outer,p+b*outer,Vector3.UP)
		else:_quad(tile,material,p+a*inner,p+a*outer,p+b*outer,p+b*inner,Vector3.UP)

func _lane(row:Array)->void:
	var p:=Vector3(float(row[0]),.061,float(row[1]))
	var tile:=_id(p)
	var kind:int=int(row[3])
	if kind==0:
		# Flush 70cm cast-iron cover: modeled rim, recess and relief pattern,
		# only 2 cm above the underlying asphalt; no collision shape.
		_disc(tile,p,.35,0,4)
		_disc(tile,p+Vector3.UP*.004,.35,.30,0)
		_disc(tile,p+Vector3.UP*.008,.29,.265,4)
		for i in range(-2,3):
			for j in range(-2,3):
				if Vector2(i,j).length()>2.45:continue
				var c:=p+Vector3(float(i)*.094,.008,float(j)*.094)
				var f:=Vector3(.035,0,.012)
				_quad(tile,0,c+Vector3(-f.x,0,-f.z),c+Vector3(f.x,0,-f.z),c+Vector3(f.x,0,f.z),c+Vector3(-f.x,0,f.z),Vector3.UP)
	else:
		# Irregular repair edge, not a hard floating rectangle. Smaller dark
		# center resembles a weathered patch / shallow pothole visually only.
		var basis:=Basis(Vector3.UP,float(row[2]))
		var n:=9
		for i in n:
			var t:=TAU*float(i)/n
			var u:=TAU*float(i+1)/n
			var a:=basis*Vector3(cos(t)*float(row[4])*(.84+.13*sin(t*4.)),0,sin(t)*float(row[5])*(.86+.11*sin(t*3.+1.)))
			var b:=basis*Vector3(cos(u)*float(row[4])*(.84+.13*sin(u*4.)),0,sin(u)*float(row[5])*(.86+.11*sin(u*3.+1.)))
			_triangle(tile,5,p,p+a,p+b,Vector3.UP)
			if kind==2:
				_triangle(tile,6,p+Vector3.UP*.003,p+a*.63+Vector3.UP*.003,p+b*.63+Vector3.UP*.003,Vector3.UP)

func build(cooperative:bool=false)->void:
	var data:Variant=JSON.parse_string(FileAccess.get_file_as_string("res://data/qa160_road_details.json"))
	if not data is Dictionary:return
	edge_rows=data.get("edges",[])
	lane_rows=data.get("lane",[])
	stats=data.get("stats",{})
	_materials_init()
	var deadline:=Time.get_ticks_usec()+7000
	for row in edge_rows:
		_edge(row)
		if cooperative and Time.get_ticks_usec()>deadline:
			await get_tree().process_frame
			deadline=Time.get_ticks_usec()+7000
	for row in lane_rows:
		_lane(row)
		if cooperative and Time.get_ticks_usec()>deadline:
			await get_tree().process_frame
			deadline=Time.get_ticks_usec()+7000
	for id in _tiles:
		var mesh:=ArrayMesh.new()
		for s in _tiles[id]:
			var surface:SurfaceTool=_tiles[id][s]
			if int(s)<=2:surface.generate_tangents()
			surface.commit(mesh)
		var mi:=MeshInstance3D.new()
		mi.name="RoadFinish_%d_%d"%[id.x,id.y]
		mi.mesh=mesh
		mi.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end=128.0
		mi.visibility_range_end_margin=14.0
		add_child(mi)
		mesh_count+=1
		if cooperative and Time.get_ticks_usec()>deadline:
			await get_tree().process_frame
			deadline=Time.get_ticks_usec()+7000
	_tiles.clear()
