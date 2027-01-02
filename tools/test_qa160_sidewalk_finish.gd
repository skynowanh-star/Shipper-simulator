extends SceneTree
## Actual generated sidewalk mesh PBR and ramp test, independent of screenshots.
var failed:=0
func check(ok:bool,label:String)->void:
	print("PASS " if ok else "FAIL ",label)
	if not ok:failed+=1
func _initialize()->void:run.call_deferred()
func run()->void:
	var world=load("res://scenes/main.tscn").instantiate()
	root.add_child(world)
	await process_frame
	if not world.load_zone("osm_city"):quit(1);return
	var road=world.city.get_node("RoadDetail3D")
	check(road.edge_rows.size()==2318 and road.lane_rows.size()==800 and world.city.graph.stops.size()==60,"all previously validated map rows and doors preserved")
	var materials:=0
	var tangent_ok:=true
	var uv_ok:=true
	for m in road.get_children():
		if not m is MeshInstance3D:continue
		for surface in m.mesh.get_surface_count():
			var mat:Material=m.mesh.surface_get_material(surface)
			if not mat is ShaderMaterial:continue
			materials+=1
			var arrays:Array=m.mesh.surface_get_arrays(surface)
			var verts:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
			var uv:PackedVector2Array=arrays[Mesh.ARRAY_TEX_UV]
			var tangents:PackedFloat32Array=arrays[Mesh.ARRAY_TANGENT]
			tangent_ok=tangent_ok and tangents.size()==verts.size()*4
			uv_ok=uv_ok and uv.size()==verts.size() and mat.get_shader_parameter("concrete_map")!=null and mat.get_shader_parameter("concrete_normal")!=null and mat.get_shader_parameter("stone_map")!=null
	check(materials>300 and tangent_ok and uv_ok,"actual tile-local UV + tangent-space PBR for %d textured mesh surfaces"%materials)
	var ramps:=0
	var checked:=0
	for row in road.edge_rows:
		if int(row[7])!=0 or float(row[6])<.9:continue
		var a:=Vector3(float(row[0]),0,float(row[1]))
		var b:=Vector3(float(row[2]),0,float(row[3]))
		if a.distance_to(b)<5.0:continue
		var direction:Vector3=(b-a).normalized()
		var out:=Vector3(-direction.z,0,direction.x)*float(row[4])
		var width:float=float(row[6])
		a+=out*(float(row[5])+.065)
		b+=out*(float(row[5])+.065)
		var mid:=a.lerp(b,.5)
		var m=road.get_node_or_null("RoadFinish_%d_%d"%[floori(mid.x/80.),floori(mid.z/80.)])
		if m==null:continue
		var ramp_start:=false
		var ramp_end:=false
		var paved_top:=false
		for surface in m.mesh.get_surface_count():
			var mat:Material=m.mesh.surface_get_material(surface)
			if not mat is ShaderMaterial or int(mat.get_shader_parameter("finish"))!=0:continue
			var verts:PackedVector3Array=m.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
			for v in verts:
				var relative:=v-a
				var t:=relative.dot(direction)
				var cross:=relative.dot(out)
				if cross<.36 or cross>width+.002:continue
				if absf(t)<.005 and v.y<=.056:ramp_start=true
				if absf(t-a.distance_to(b))<.005 and v.y<=.056:ramp_end=true
				if t>.70 and t<a.distance_to(b)-.70 and v.y>=.123:paved_top=true
		checked+=1
		if ramp_start and ramp_end and paved_top:ramps+=1
		if checked>=40:break
	check(checked==40 and ramps==checked,"40/40 actual paved spans have flush entry and exit vertices and raised center")
	check(road.find_children("*","CollisionObject3D",true,false).is_empty(),"no newly blocking sidewalk or road body")
	quit(1 if failed else 0)
