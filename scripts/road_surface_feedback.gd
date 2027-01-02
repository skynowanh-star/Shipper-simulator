extends RefCounted
## Shallow potholes are a road-feel mechanic, NOT holes in the collision mesh.
## Only the player's rolling bike is affected, with no money/cargo penalty.
const PATH:="res://data/qa160_road_details.json"
const CELL:=12.0
const COOLDOWN:=1.2
const SLOW_THRESHOLD:=5.55 # 20km/h
var _index:Dictionary={}
var _rows:Array[Dictionary]=[]
var _cooldown:=0.0
var _latch:=-1

func load_data()->bool:
	var data:Variant=JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if not data is Dictionary or int(data.get("schema",0))!=1:return false
	configure(data.get("lane",[]))
	return not _rows.is_empty()

func configure(rows:Array)->void:
	_index.clear()
	_rows.clear()
	reset()
	for row in rows:
		if not row is Array or row.size()!=6 or int(row[3])!=2:continue
		var p:=Vector2(float(row[0]),float(row[1]))
		var r:=Vector2(float(row[4]),float(row[5]))
		var yaw:=float(row[2])
		if not p.is_finite() or not r.is_finite() or not is_finite(yaw) or r.x<=0. or r.y<=0.:continue
		var id:=_rows.size()
		_rows.append({"p":p,"r":r,"yaw":yaw})
		var cell:=_cell(p)
		if not _index.has(cell):_index[cell]=[]
		_index[cell].append(id)

func reset()->void:
	_cooldown=0.
	_latch=-1

static func _cell(p:Vector2)->Vector2i:
	return Vector2i(floori(p.x/CELL),floori(p.y/CELL))

static func _inside_segment(a:Vector2,b:Vector2,hole:Dictionary)->bool:
	# Convert the wheel sweep to ellipse-local coordinates. +/- 7cm accounts
	# for the narrow tyre; we do not penalize a near-miss elsewhere in the lane.
	var center:Vector2=hole.p
	var rr:Vector2=hole.r+Vector2.ONE*.07
	var yaw:float=hole.yaw
	# Godot yaw about +Y maps +X to -Z; inverse is +yaw in XZ.
	var u:Vector2=(a-center).rotated(yaw)/rr
	var v:Vector2=(b-center).rotated(yaw)/rr
	var closest:=Geometry2D.get_closest_point_to_segment(Vector2.ZERO,u,v) if u.distance_squared_to(v)>.000001 else u
	return closest.length_squared()<=1.

func advance(a3:Vector3,b3:Vector3,speed:float,dt:float)->float:
	_cooldown=maxf(0.,_cooldown-dt)
	var a:=Vector2(a3.x,a3.z)
	var b:=Vector2(b3.x,b3.z)
	var moved:=a.distance_to(b)
	# No effects on spawn, teleport, or stationary frames.
	if moved>4.0 or moved<.025:return 0.
	if _latch>=0 and not _inside_segment(a,a,_rows[_latch]):_latch=-1
	if absf(speed)<SLOW_THRESHOLD or _cooldown>0.:return 0.
	var c:=_cell((a+b)*.5)
	for x in range(-1,2):
		for y in range(-1,2):
			for id in _index.get(c+Vector2i(x,y),[]):
				if id==_latch or not _inside_segment(a,b,_rows[id]):continue
				_cooldown=COOLDOWN
				_latch=id
				return clampf((absf(speed)-SLOW_THRESHOLD)/10.,.15,1.)
	return 0.
