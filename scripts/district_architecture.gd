extends RefCounted
## Actual road-facing halves of existing textured Antigravity models, clipped
## to the verified wall span. The authoritative district wall/collision stays.
## The fitted models keep real railings, layered awnings, vents and details.
const PATH:="res://data/qa160_frontage_layers.json"
const V2:="res://assets/visual_antigravity/lod/buildings/"
const V1:="res://assets/antigravity_v1/"
const MAX_PROJECTION:=.665
const AWNING:=V1+"lod/props_street/prop_retractable_awning_11_lod1.glb"
const TILE:=18. # spatial lookup for covered panes, not render tile size
var count:=0
var awnings:=0
var parapets:=0
var models:Dictionary={}
var triangles_by_model:Dictionary={}
var _coverage:Dictionary={}
var _rows:Array=[]
var _models:Array=[]

func build(visual:Node3D,cooperative:bool=false)->void:
	var d:Variant=JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if not d is Dictionary or int(d.get("schema",0))!=1:return
	_rows=d.rows
	_models=d.models
	var deadline:=Time.get_ticks_usec()+6500
	for row in _rows:
		if cooperative and Time.get_ticks_usec()>deadline:
			await visual.get_tree().process_frame
			deadline=Time.get_ticks_usec()+6500
		var name:String=_models[int(row[5])]
		var p:=Vector3(float(row[0]),0,float(row[1]))
		var yaw:=float(row[2])
		var width:=float(row[3])
		var height:=float(row[4])
		var seed:=int(row[6])
		var source:=_asset(name,false)
		var far:=_asset(name,true)
		var min_height:=maxf(4.0,floorf(height*.5)*2.)
		var data:=_front_data(visual,source,min_height)
		if data.is_empty():continue
		var box:AABB=data.aabb
		var sx:=width*.985/maxf(.05,box.size.x)
		# Vary the actual frontage roof outline slightly above the original
		# collision shell; never change the underlying map footprint.
		var sy:=(height+.20+.13*float(seed%4))/maxf(.05,box.size.y)
		var basis:=Basis(Vector3.UP,yaw).scaled_local(Vector3(sx,sy,1.0))
		var pivot:=p-basis*Vector3(box.get_center().x,box.position.y,0.)
		visual._queue(str(data.key),Transform3D(basis,pivot),"district_near")
		var far_data:=_front_data(visual,far,min_height)
		if not far_data.is_empty():
			var fb:AABB=far_data.aabb
			var far_basis:=Basis(Vector3.UP,yaw).scaled_local(Vector3(width*.985/maxf(.05,fb.size.x),(height+.20+.13*float(seed%4))/maxf(.05,fb.size.y),1.0))
			var far_pivot:=p-far_basis*Vector3(fb.get_center().x,fb.position.y,0.)
			visual._queue(str(far_data.key),Transform3D(far_basis,far_pivot),"district_far")
		else:visual._queue(str(data.key),Transform3D(basis,pivot),"district_far")
		var out:=Basis(Vector3.UP,yaw)*Vector3.FORWARD
		var across:=Basis(Vector3.UP,yaw)*Vector3.RIGHT
		var tile:=Vector2i(floori(p.x/TILE),floori(p.z/TILE))
		if not _coverage.has(tile):_coverage[tile]=[]
		_coverage[tile].append({"p":p,"out":out,"across":across,"width":width,"height":height})
		count+=1
		models[name]=int(models.get(name,0))+1
		# Actual masonry crown coping follows the original roof line on each
		# tube-house bay. It is shallow, tied to the wall, not rooftop clutter.
		var cap_h:=.15+.075*float(seed%3)
		var cap_key:=_cap_data(visual,seed%3)
		var top:=p-out*.06+Vector3.UP*(height+cap_h*.41)
		var cap_basis:=Basis(Vector3.UP,yaw).scaled_local(Vector3(width-.08,cap_h,.27))
		visual._queue(cap_key,Transform3D(cap_basis,top),"district_near")
		parapets+=1
		# Genuine striped retractable awning asset at safe head height on
		# selected businesses. Footprint remains within the baked .69m strip.
		if _is_business(name) and seed%3==0:
			var awning_data=visual._mesh_data(AWNING)
			if not awning_data.is_empty():
				var aabb:AABB=awning_data.aabb
				var ab:=Basis(Vector3.UP,yaw).scaled_local(Vector3(width*.87/maxf(.01,aabb.size.x),.64/maxf(.01,aabb.size.y),.595/maxf(.01,aabb.size.z)))
				var front:=p+out*.65+Vector3.UP*2.08
				var at:=front-ab*Vector3(aabb.get_center().x,aabb.position.y,aabb.position.z)
				visual._queue(AWNING,Transform3D(ab,at),"district_near")
				awnings+=1

func _is_business(name:String)->bool:
	return "shop_" in name or "banh_mi" in name or "taphoa" in name or "cafe" in name or "restaurant" in name

func _asset(name:String,far:bool)->String:
	if name.begins_with("bldg_"):return V2+name+("_lod2.glb" if far else "_lod1.glb")
	return V1+("lod/buildings_shophouse/"+name+"_lod2.glb" if far else "models/buildings_shophouse/"+name+".glb")

func _cap_data(visual:Node3D,style:int)->String:
	var key:="district_coping_%d"%style
	if not visual._mesh_cache.has(key):
		var mat:=StandardMaterial3D.new()
		mat.albedo_color=[Color("#c9bba1"),Color("#9da59d"),Color("#a9967e")][style]
		mat.albedo_texture=load("res://assets/vendor/polyhaven/concrete_wall_008/albedo.jpg") as Texture2D
		mat.uv1_triplanar=true
		mat.uv1_world_triplanar=true
		mat.uv1_scale=Vector3.ONE*.75
		mat.roughness=.84
		var cube:=BoxMesh.new()
		cube.size=Vector3.ONE
		cube.material=mat
		visual._mesh_cache[key]={"meshes":[{"mesh":cube,"xform":Transform3D.IDENTITY,"material":mat}],"aabb":cube.get_aabb()}
	return key

## Keep genuine façade triangles and materials; remove the rear/side slab
## triangles behind the wall. Mapping positive model Z to the thin exterior
## recessed band makes glass and interior-facing details visible without
## intersecting the authoritative wall. Lower parts extrude at most 24cm;
## overhead awnings/ledges reach .665m, inside verified clear strips.
func _front_data(visual:Node3D,path:String,min_height:float)->Dictionary:
	var key:="%s#DistrictFront_%d"%[path,int(min_height)]
	if visual._mesh_cache.has(key):return visual._mesh_cache[key]
	if not ResourceLoader.exists(path):return {}
	var source:Dictionary=visual._mesh_data(path)
	if source.is_empty():return {}
	var box:AABB=source.aabb
	var wall_z:=(-box.end.z+.45) if path.begins_with(V1) else 0.
	var head_cut:=2.0*box.size.y/maxf(.1,min_height+.20)
	var result:Array[Dictionary]=[]
	var triangles:=0
	for entry in source.meshes:
		var m:Mesh=entry.mesh
		var xform:Transform3D=entry.xform
		var n_basis:=xform.basis.inverse().transposed()
		var shell:=ArrayMesh.new()
		for surface in m.get_surface_count():
			if m.surface_get_primitive_type(surface)!=Mesh.PRIMITIVE_TRIANGLES:continue
			var arr:Array=m.surface_get_arrays(surface)
			var vertices:PackedVector3Array=arr[Mesh.ARRAY_VERTEX]
			var normals:PackedVector3Array=arr[Mesh.ARRAY_NORMAL]
			var indices:PackedInt32Array=arr[Mesh.ARRAY_INDEX]
			if indices.is_empty():
				indices.resize(vertices.size())
				for i in indices.size():indices[i]=i
			if vertices.is_empty() or indices.size()%3!=0:continue
			var local:=PackedVector3Array()
			local.resize(vertices.size())
			for i in vertices.size():
				var p:=xform*vertices[i]
				p.z-=wall_z
				local[i]=p
			var keep:=PackedInt32Array()
			for j in range(0,indices.size(),3):
				var a:=local[indices[j]]
				var b:=local[indices[j+1]]
				var c:=local[indices[j+2]]
				if maxf(a.z,maxf(b.z,c.z))>1.22:continue
				keep.append(indices[j])
				keep.append(indices[j+1])
				keep.append(indices[j+2])
			if keep.is_empty():continue
			# All original UV maps and material assignments remain valid; just
			# normalize depth into the clear visual interval. Normals are
			# adjusted for each local compression ratio.
			for i in vertices.size():
				var p:=local[i]
				var z_scale:=.36 if p.z<0. else .045
				var z:float=-.14+p.z*z_scale
				z=clampf(z,-MAX_PROJECTION,-.078)
				if p.y-box.position.y<head_cut:z=maxf(z,-.24)
				p.z=z
				vertices[i]=p
				if normals.size()==vertices.size():
					var n:Vector3=n_basis*normals[i]
					n.z/=z_scale
					normals[i]=n.normalized()
			arr[Mesh.ARRAY_VERTEX]=vertices
			arr[Mesh.ARRAY_NORMAL]=normals
			arr[Mesh.ARRAY_INDEX]=keep
			# Imported tangent maps have original basis; remove compressed
			# tangents only if empty/invalid. Geometry/material UV is original.
			shell.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arr)
			if shell.get_surface_count()>0:shell.surface_set_material(shell.get_surface_count()-1,m.surface_get_material(surface))
			triangles+=keep.size()/3
		if shell.get_surface_count()>0:
			result.append({"mesh":shell,"xform":Transform3D.IDENTITY,"material":entry.material})
	if result.is_empty():return {}
	var built:={"key":key,"aabb":box,"meshes":result,"triangles":triangles}
	visual._mesh_cache[key]=built
	triangles_by_model[key]=triangles
	return built

## Original panes are still available as fallback if a model is missing.
## Do not add protruding sill/lintel geometry on a wall that now has its
## own real rails and threshold.
func covers_panel(pos:Vector3,normal:Vector3)->bool:
	var tile:=Vector2i(floori(pos.x/TILE),floori(pos.z/TILE))
	for dx in range(-1,2):
		for dz in range(-1,2):
			for row in _coverage.get(tile+Vector2i(dx,dz),[]):
				if pos.y>float(row.height)+.2:continue
				var out:Vector3=row.out
				if out.dot(normal)<.9:continue
				var delta:Vector3=pos-row.p
				if absf(delta.dot(out))>.25:continue
				if absf(delta.dot(row.across))<float(row.width)*.48:return true
	return false
