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
	var positions:=[Vector3(-510.7835,0,-187.4703),Vector3(-198.7973,0,-421.1988)]
	var yaws:=[2.47248,-2.86348]
	for i in positions.size():
		var direction:=Vector3(sin(yaws[i]),0,cos(yaws[i]))
		camera.position=positions[i]-direction*3.4+Vector3.UP*1.55
		camera.look_at(positions[i]+direction*2.+Vector3.UP*.15)
		for j in 2:await process_frame
		RenderingServer.force_draw(false)
		await process_frame
		root.get_texture().get_image().save_png(prefix+str(i)+".png")
		print("Captured physical road finish mesh ",i)
	quit()
