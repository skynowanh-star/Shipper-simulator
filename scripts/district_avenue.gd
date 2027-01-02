extends RefCounted
## Small visual-only avenue trial on a real OSM street. Only the existing
## validated tree anchors are used, including their existing collision cylinders.
## Source foliage is genuine textured alpha-cutout GLB geometry, not billboard
## blocks. The canopy is pruned on the house side and grown towards the road.
const ORIGIN := Vector3(-203.48549525,0,319.7159474)
const FORWARD := Vector3(-.60075015,0,-.79943684)
const SIDE := Vector3(.79943684,0,-.60075015)
const ROOT := "res://assets/antigravity_v1/"
const SPECIES := ["veg_street_tree_sao_den_01","veg_street_tree_phuong_vy_02"]
# Debug capture comparison may disable this in a separate test process.
static var preview_enabled := true
var replaced:int=0
var placements:Array[Vector3]=[]
var geometry_variants:int=0
var minimum_leaf_height:float=INF
var max_trunk_radius:float=0.0
var _cache:Dictionary={}
var _layout:Dictionary={}
var levels:Dictionary={}

func _init()->void:
	var data:Variant=JSON.parse_string(FileAccess.get_file_as_string("res://data/qa160_canopy_layout.json"))
	if data is Dictionary:
		for row in data.get("rows",[]):_layout[_key(Vector3(float(row[0]),0,float(row[1])))]=row

func _key(pos:Vector3)->Vector2i:
	return Vector2i(roundi(pos.x*1000.0),roundi(pos.z*1000.0))

func prototype_qualifies(pos:Vector3)->bool:
	var rel:=pos-ORIGIN
	var t:=rel.dot(FORWARD)
	var side:=absf(rel.dot(SIDE))
	return t>=-15.0 and t<=105.0 and side>=4.0 and side<=12.0

func qualifies(pos:Vector3)->bool:
	return preview_enabled and _layout.has(_key(pos))

func _shape(city:Node,kind:int,far:bool,level:int)->String:
	var species:String=SPECIES[kind]
	var input:=ROOT+("lod/vegetation/"+species+"_lod2.glb" if far else "models/vegetation/"+species+".glb")
	var output:=input+"#canopy_"+str(level)
	if _cache.has(output):return output
	var source:Dictionary=city._mesh_data(input)
	if source.is_empty():return ""
	var original_bounds:AABB=source.aabb
	var scale_y:=(12.4 if level==2 else 8.8)/maxf(.1,original_bounds.size.y)
	var nodes:Array[Dictionary]=[]
	var all_bounds:=AABB()
	var first:=true
	for item in source.meshes:
		var mesh:Mesh=item.mesh
		var xf:Transform3D=item.xform
		var out:=ArrayMesh.new()
		for si in mesh.get_surface_count():
			var arrays:Array=mesh.surface_get_arrays(si)
			var vertices:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
			var normals:PackedVector3Array=arrays[Mesh.ARRAY_NORMAL]
			var source_mat:Material=mesh.surface_get_material(si)
			var leaf:=source_mat!=null and ("leaf" in source_mat.resource_name.to_lower() or "foliage" in source_mat.resource_name.to_lower())
			for i in vertices.size():
				var v:Vector3=xf*vertices[i]
				var y:float=(v.y-original_bounds.position.y)*scale_y
				# The original trunk stays at its validated anchor and narrow
				# ground footprint. Only branches/crown above pedestrian head
				# height can widen and lean toward the road.
				var crown:=smoothstep(2.3,5.3,y)
				var lean:=(2.4 if level==2 else 1.1)*smoothstep(3.0,8.2,y)
				var hscale:=lerpf(.7,1.2 if level==2 else .80,crown)
				var x:=v.x*hscale
				if x<0.0:x*=lerpf(1.0,.60,crown)
				var z:=v.z*hscale
				if y<2.05:
					var radial:=Vector2(x,z)
					if radial.length()>.21:radial=radial.normalized()*.21
					x=radial.x;z=radial.y
					max_trunk_radius=maxf(max_trunk_radius,radial.length())
				vertices[i]=Vector3(x+lean,y,z)
				if leaf:minimum_leaf_height=minf(minimum_leaf_height,y)
				if i<normals.size():
					var n:Vector3=xf.basis*normals[i]
					normals[i]=Vector3(n.x/maxf(.1,hscale),n.y/scale_y,n.z/maxf(.1,hscale)).normalized()
			arrays[Mesh.ARRAY_VERTEX]=vertices
			arrays[Mesh.ARRAY_NORMAL]=normals
			out.add_surface_from_arrays(mesh.surface_get_primitive_type(si),arrays)
			if source_mat is BaseMaterial3D:
				var material:=source_mat.duplicate() as BaseMaterial3D
				if leaf:
					# Godot's ordinary per-light backlighting approximation:
					# no desktop-only subsurface scattering, ray tracing or SSR.
					material.backlight_enabled=true
					material.backlight=Color(.14,.25,.065)
					material.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
				out.surface_set_material(si,material)
			else:out.surface_set_material(si,source_mat)
		if out.get_surface_count()==0:continue
		var bounds:=out.get_aabb()
		all_bounds=bounds if first else all_bounds.merge(bounds)
		first=false
		nodes.append({"mesh":out,"xform":Transform3D.IDENTITY,"material":null})
	if nodes.is_empty():return ""
	city._mesh_cache[output]={"meshes":nodes,"aabb":all_bounds}
	_cache[output]=true
	geometry_variants+=1
	return output

func queue_tree(city:Node,pos:Vector3,near_group:String="near",far_group:String="far")->bool:
	if not qualifies(pos):return false
	var kind:=posmod(int(hash(Vector2i(roundi(pos.x),roundi(pos.z)))),2)
	var row:Array=_layout[_key(pos)]
	var level:int=int(row[4])
	var near:=_shape(city,kind,false,level)
	var far:=_shape(city,kind,true,level)
	if near.is_empty() or far.is_empty():return false
	var inward:=Vector3(float(row[2]),0,float(row[3])).normalized()
	var tangent:=Vector3(-inward.z,0,inward.x)
	var scale:=.94+float(posmod(int(hash(Vector2i(roundi(pos.z),roundi(pos.x)))),17))*.009
	var basis:=Basis(inward,Vector3.UP,tangent).scaled_local(Vector3(1.0,scale,1.0))
	var placement:=Transform3D(basis,pos)
	var suffix:="foliage" if near_group=="foliage_near" else "infill"
	city._queue(near,placement,"canopy_near_"+suffix)
	city._queue(far,placement,"canopy_far_"+suffix)
	levels[_key(pos)]=level
	replaced+=1
	placements.append(pos)
	return true
