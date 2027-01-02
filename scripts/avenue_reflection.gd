extends Node3D
## One localized, update-once reflection probe for the rainy avenue prototype.
## Godot Mobile lacks SSR/full SSS; don't render a second scene every frame.
## Static-only mask excludes the player, moving AI, NPCs, effects and markers.
const CENTER:=Vector3(-230.52,5.0,283.74)
const FORWARD:=Vector3(-.60075015,0.,-.79943684)
const STATIC_MASK:=1<<17
const RANGE:=100.0
var _probe:ReflectionProbe
var _zone_ref:Node3D
var _tagged:=false

static func eligible(is_wet:bool,tier:int,dist:float)->bool:
	return is_wet and tier==2 and dist<RANGE

func _tag_meshes(node:Node)->void:
	if node is GeometryInstance3D:node.layers|=STATIC_MASK
	for child in node.get_children():_tag_meshes(child)

func _tag_static(zone:Node3D)->void:
	for path in ["OSMGeometry","DistrictScenery","RoadDetail3D","VisualRemasterV3"]:
		var node:=zone.get_node_or_null(path)
		if node!=null:_tag_meshes(node)
	var city:=zone.get_node_or_null("VisualCityV2")
	if city!=null:
		for node in city.get_children():
			if str(node.name).begins_with("VisualTile_") or str(node.name).begins_with("AvenueTrees"):_tag_meshes(node)
	_tagged=true

func _create_probe()->void:
	_probe=ReflectionProbe.new()
	_probe.name="RainyAvenueStaticProbe"
	_probe.position=CENTER
	_probe.rotation.y=atan2(-FORWARD.x,-FORWARD.z)
	_probe.size=Vector3(30.,19.,124.)
	_probe.max_distance=64.
	_probe.update_mode=ReflectionProbe.UPDATE_ONCE
	_probe.intensity=.70
	_probe.box_projection=true
	_probe.enable_shadows=false
	_probe.ambient_mode=ReflectionProbe.AMBIENT_DISABLED
	_probe.cull_mask=STATIC_MASK
	add_child(_probe)

func update_for(zone:Node3D,viewer:Vector3,wet:bool,tier:int)->void:
	if _zone_ref!=zone:
		if is_instance_valid(_probe):_probe.queue_free()
		_probe=null
		_tagged=false
		_zone_ref=zone
	var wanted:=zone!=null and str(zone.get("zone_id"))=="osm_city" and eligible(wet,tier,Vector2(viewer.x-CENTER.x,viewer.z-CENTER.z).length())
	if not wanted:
		if is_instance_valid(_probe):_probe.hide()
		return
	if not _tagged:_tag_static(zone)
	if not is_instance_valid(_probe):_create_probe()
	else:_probe.show()
