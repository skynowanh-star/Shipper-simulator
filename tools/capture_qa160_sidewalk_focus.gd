extends SceneTree
## Focused geometric preview of the actual road GLB and runtime road finish;
## no substituted mesh. Not presented as a complete gameplay screenshot.
func _initialize()->void:run.call_deferred()
func run()->void:
	var stage:=Node3D.new()
	root.add_child(stage)
	current_scene=stage
	var graph=load("res://scripts/road_graph.gd").new()
	assert(graph.load_data("res://assets/zones/osm_city_v2/road_graph.tres"))
	var material_source=load("res://scripts/osm_city.gd").new()
	material_source.graph=graph
	var road_mat=material_source._street_material(true)
	var ground_mat=material_source._street_material(false)
	material_source.free()
	var mapnode=(load("res://assets/zones/osm_city_v2/map.glb") as PackedScene).instantiate()
	stage.add_child(mapnode)
	for m in mapnode.find_children("*","MeshInstance3D",true,false):
		if "Roads" in m.name:m.material_override=road_mat
		elif "Terrain" in m.name:m.material_override=ground_mat
		else:
			var mat:=StandardMaterial3D.new()
			mat.albedo_texture=load("res://assets/visual_v3/plaster.png")
			mat.uv1_triplanar=true
			mat.uv1_world_triplanar=true
			mat.uv1_scale=Vector3.ONE*.5
			mat.albedo_color=Color("#d5cec0")
			m.material_override=mat
	var road=load("res://scripts/road_detail_3d.gd").new()
	stage.add_child(road)
	road.build(false)
	var env:=WorldEnvironment.new()
	env.environment=Environment.new()
	env.environment.background_mode=Environment.BG_COLOR
	env.environment.background_color=Color("#a5c9dc")
	env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color=Color("#c7d4e0")
	env.environment.ambient_light_energy=.6
	stage.add_child(env)
	var light:=DirectionalLight3D.new()
	light.rotation=Vector3(-.7,1.21,0)
	light.light_energy=1.14
	light.light_color=Color("#fff4db")
	stage.add_child(light)
	var camera:=Camera3D.new()
	camera.fov=64.
	camera.far=130.
	stage.add_child(camera)
	camera.current=true
	var prefix=OS.get_cmdline_user_args()[0]
	var origin:=Vector3(-203.4855,0,319.7159)
	var forward:=Vector3(-.60075015,0,-.79943684)
	var chosen:Array=[]
	var best:=INF
	for row in road.edge_rows:
		if int(row[7])!=0 or float(row[6])<.95:continue
		var a:=Vector3(float(row[0]),0,float(row[1]))
		var b:=Vector3(float(row[2]),0,float(row[3]))
		if a.distance_to(b)<9.0:continue
		var d:=a.lerp(b,.5).distance_to(origin+forward*12.)
		if d<best:best=d;chosen=row
	if chosen.is_empty():quit(1);return
	var a:=Vector3(float(chosen[0]),0,float(chosen[1]))
	var b:=Vector3(float(chosen[2]),0,float(chosen[3]))
	var d:Vector3=(b-a).normalized()
	var out:=Vector3(-d.z,0,d.x)*float(chosen[4])
	if d.dot(forward)<0:
		var tmp:=a;a=b;b=tmp;d=-d
	var p:=a.lerp(b,.5)+out*(float(chosen[5])+.065+float(chosen[6])*.63)
	camera.position=p-d*2.7+Vector3.UP*1.42
	camera.look_at(p+d*3.+Vector3.UP*.18)
	for j in 2:await process_frame
	RenderingServer.force_draw(false)
	await process_frame
	root.get_texture().get_image().save_png(prefix+"pavers.png")
	print("Actual baked sidewalk close geometry")
	quit()
