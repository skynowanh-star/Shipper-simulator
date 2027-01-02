extends Node3D
## QA 1.4: baked, tiled fictional rowhouses and visibly colliding parcel screens.
## No always-loaded Node per house/fence. Structural mesh surfaces are exact
## wall/fence colliders; windows, rail trim, planted trees and construction props
## are visual detail placed in checked areas behind the enclosure.
const ROOT_PATH:="res://assets/zones/osm_city_v2/district_geometry.glb"
const WATER_PATH:="res://assets/zones/osm_city_v2/district_water.glb"
const WallMaterials:=preload("res://scripts/wall_materials.gd")
const FacadeDetails:=preload("res://scripts/district_facade_details.gd")
const MASONRY:=preload("res://assets/pho/district_masonry.gdshader")
var facade_details:Node3D
const PLASTER:=preload("res://assets/visual_v3/plaster.png")
const ROOF:=preload("res://assets/visual_v3/roof.png")
var wall_count:=0
var fence_count:=0
var mesh_count:=0
var _materials:Dictionary={}
var _water_material:ShaderMaterial

func _masonry_material(_kind:String,tint:Color,fence:bool)->ShaderMaterial:
	var mat:=ShaderMaterial.new()
	mat.shader=MASONRY
	mat.set_shader_parameter("plaster",WallMaterials.CONCRETE_ALBEDO if fence else WallMaterials.PAINTED_ALBEDO)
	mat.set_shader_parameter("plaster_normal",WallMaterials.CONCRETE_NORMAL if fence else WallMaterials.PAINTED_NORMAL)
	mat.set_shader_parameter("rough_map",WallMaterials.CONCRETE_ROUGH if fence else WallMaterials.PAINTED_ROUGH)
	mat.set_shader_parameter("tile_map",load("res://assets/antigravity_v1/materials/tile_ceramic/albedo.png") as Texture2D)
	mat.set_shader_parameter("colored",not fence)
	mat.set_shader_parameter("fence",fence)
	mat.set_shader_parameter("tint",tint)
	return mat

func _canal_material()->ShaderMaterial:
	if _water_material==null:
		var sh:=Shader.new()
		sh.code="""shader_type spatial;
render_mode cull_disabled;
varying vec2 world_xz;
void vertex() {world_xz=(MODEL_MATRIX*vec4(VERTEX,1.0)).xz;}
void fragment() {
	float t=TIME*.38;
	float ripple=sin(world_xz.x*.45+sin(world_xz.y*.32+t)*1.8+t)*.5+.5;
	float little=sin(world_xz.y*2.1+world_xz.x*.77-t)*.5+.5;
	ALBEDO=mix(vec3(.08,.20,.17),vec3(.23,.40,.37),ripple*.40+little*.13);
	ROUGHNESS=.27+little*.12;
	METALLIC=.08;
	SPECULAR=.52;
}"""
		_water_material=ShaderMaterial.new()
		_water_material.shader=sh
	return _water_material


func build(cooperative:bool=false)->void:
	var packed:PackedScene
	if cooperative:
		var err:=ResourceLoader.load_threaded_request(ROOT_PATH,"PackedScene",true)
		if err==OK:
			var status:=ResourceLoader.load_threaded_get_status(ROOT_PATH)
			while status==ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				await get_tree().process_frame
				status=ResourceLoader.load_threaded_get_status(ROOT_PATH)
			if status==ResourceLoader.THREAD_LOAD_LOADED:
				packed=ResourceLoader.load_threaded_get(ROOT_PATH) as PackedScene
		else:packed=load(ROOT_PATH) as PackedScene
	else:packed=load(ROOT_PATH) as PackedScene
	if packed==null:
		push_error("District scenery missing")
		return
	var root:=packed.instantiate() as Node3D
	add_child(root)
	facade_details=FacadeDetails.new()
	facade_details.name="DistrictFacadeDetails"
	add_child(facade_details)
	var meshes:=root.find_children("*","MeshInstance3D",true,false)
	var water:=load(WATER_PATH) as PackedScene
	if water!=null:
		var canal:=water.instantiate() as Node3D
		add_child(canal)
		meshes.append_array(canal.find_children("*","MeshInstance3D",true,false))
	else:
		push_error("OSM canal scenery missing")
	var deadline:=Time.get_ticks_usec()+8000
	for mesh in meshes:
		if cooperative and Time.get_ticks_usec()>deadline:
			await get_tree().process_frame
			deadline=Time.get_ticks_usec()+8000
		var mi:=mesh as MeshInstance3D
		var title:=str(mi.name)
		var structural:=title.begins_with("DistrictWall") or title.begins_with("DistrictRoof") or title.begins_with("DistrictFence")
		var fence:=title.begins_with("DistrictFence")
		if title.begins_with("DistrictWater_Tile"):
			mi.material_override=_canal_material()
			mi.visibility_range_end=440.0
			mi.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mesh_count+=1
			continue
		var kind:=title.get_slice("_Tile_",0)
		mi.visibility_range_end=330.0 if structural and not fence else (200.0 if fence else 130.0)
		mi.visibility_range_end_margin=18.0
		if not structural:mi.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Cheap opaque glass with deeper contrast than flat bright-blue panels.
		# No screen-copy/reflection or transparency pass on the mobile renderer.
		if kind=="DistrictGlass":
			if not _materials.has(kind):
				var glass:=StandardMaterial3D.new()
				glass.albedo_color=Color("#30484b")
				glass.roughness=.27
				glass.metallic=.12
				glass.metallic_specular=.35
				_materials[kind]=glass
			mi.material_override=_materials[kind]
			mi.visibility_range_end=200.0
			facade_details.register_pane(mi)
		elif kind=="DistrictTrim":
			if not _materials.has(kind):
				var trim:=StandardMaterial3D.new()
				trim.albedo_color=Color("#8d8272")
				trim.albedo_texture=PLASTER
				trim.uv1_triplanar=true
				trim.uv1_world_triplanar=true
				trim.uv1_scale=Vector3.ONE*.65
				trim.roughness=.8
				WallMaterials.apply(trim,true)
				_materials[kind]=trim
			mi.material_override=_materials[kind]
		if structural:
			if not _materials.has(kind):
				var src:=mi.mesh.surface_get_material(0) as StandardMaterial3D
				var mat:=StandardMaterial3D.new()
				mat.albedo_color=src.albedo_color if src!=null else Color("#bdb8a8")
				mat.albedo_texture=ROOF if title.begins_with("DistrictRoof") else PLASTER
				# Baked GLB has no UV set. Triplanar mapping is required for roof
				# and fences too, otherwise the sampler sees one color everywhere.
				mat.uv1_triplanar=true
				mat.uv1_world_triplanar=true
				mat.uv1_scale=Vector3.ONE*.60
				if fence and not title.begins_with("DistrictFenceHedge"):
					WallMaterials.apply(mat,true)
					mat.albedo_color=Color("#b9b4a6") if kind=="DistrictFenceGreen" else Color("#8a968f") if kind=="DistrictFenceBuild" else Color("#a2aca8")
				if title.begins_with("DistrictFenceHedge"):
					var leaves:=load("res://assets/antigravity_v1/materials/leaf_tropical/albedo.png") as Texture2D if ResourceLoader.exists("res://assets/antigravity_v1/materials/leaf_tropical/albedo.png") else null
					mat.albedo_texture=leaves
				mat.uv1_triplanar=true
				mat.uv1_world_triplanar=true
				mat.uv1_scale=Vector3.ONE*.55
				mat.roughness=.91
				if title.begins_with("DistrictWall"):
					_materials[kind]=_masonry_material(kind,Color.WHITE,false)
				elif fence and not title.begins_with("DistrictFenceHedge"):
					_materials[kind]=_masonry_material(kind,mat.albedo_color,true)
				else:_materials[kind]=mat
			mi.material_override=_materials[kind]
			var shape:=mi.mesh.create_trimesh_shape()
			shape.backface_collision=true
			var body:=StaticBody3D.new()
			body.name="DistrictFenceCollision" if fence else "DistrictBuildingCollision"
			mi.add_child(body)
			var cs:=CollisionShape3D.new()
			cs.shape=shape
			body.add_child(cs)
			if fence:fence_count+=1
			else:wall_count+=1
		mesh_count+=1

	facade_details.finish()
