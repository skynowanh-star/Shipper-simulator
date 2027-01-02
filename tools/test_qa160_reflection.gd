extends SceneTree
const Ave:=preload("res://scripts/avenue_reflection.gd")
func _initialize()->void:run.call_deferred()
func run()->void:
	var ave:=Ave.new()
	root.add_child(ave)
	var zone:=Node3D.new()
	zone.set_script(load("res://scripts/zone.gd"))
	zone.zone_id="osm_city"
	root.add_child(zone)
	var stat:=Node3D.new()
	stat.name="OSMGeometry"
	zone.add_child(stat)
	var building:=MeshInstance3D.new()
	building.mesh=BoxMesh.new()
	stat.add_child(building)
	var dynamic:=MeshInstance3D.new()
	dynamic.mesh=BoxMesh.new()
	zone.add_child(dynamic)
	var c:=Ave.CENTER
	ave.update_for(zone,c,false,2)
	var ok:=ave._probe==null
	ave.update_for(zone,c,true,1)
	ok=ok and ave._probe==null
	ave.update_for(zone,c+Vector3(1000,0,0),true,2)
	ok=ok and ave._probe==null
	ave.update_for(zone,c,true,2)
	ok=ok and ave._probe!=null and ave._probe.visible and ave._probe.update_mode==ReflectionProbe.UPDATE_ONCE and ave._probe.cull_mask==Ave.STATIC_MASK and (building.layers&Ave.STATIC_MASK)!=0 and (dynamic.layers&Ave.STATIC_MASK)==0
	ave.update_for(zone,c,false,2)
	ok=ok and not ave._probe.visible
	print("QA160 optional static rainy reflection ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
