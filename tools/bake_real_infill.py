"""Derive separately licensed real-footprint-based scenery.
Keep authoritative OSM road graph, original 1304 lots, stop geometry, walks unchanged.
Requires Shapely 2.2. Conservative bounds, geometry and route checks, no network.
"""
from pathlib import Path
import gzip,json,math,hashlib,tempfile
from collections import Counter,defaultdict
from shapely.geometry import Polygon,Point,LineString,box
from shapely.affinity import rotate,translate
from shapely import make_valid
from shapely.strtree import STRtree
import osm_to_glb as osm
ROOT=Path(__file__).resolve().parents[1]
ZONE=ROOT/'assets/zones/osm_city_v2'
def read_tres(p):return json.loads(json.loads(p.read_text().split('json_data = ')[1]))
g=read_tres(ZONE/'road_graph.tres'); pop=read_tres(ZONE/'city_population.tres')
bbox=g['source']['bbox_wgs84'];proj=osm.Projection(bbox,1.)
with tempfile.NamedTemporaryFile(suffix='.osm') as f:
    f.write(gzip.decompress((ROOT/'tools/osm_sources/saigon-expanded.osm.gz').read_bytes())); f.flush()
    nodes,ways,*_=osm.read_osm(Path(f.name))
roads=osm.road_edges(ways,nodes,proj,.75,defaultdict(int))
lines=[LineString([e.a,e.b]) for e in roads]
line_tree=STRtree(lines)
road_buffers=[l.buffer(e.width/2+1.1,cap_style=1) for e,l in zip(roads,lines)]
road_tree=STRtree(road_buffers)
def rect(x,z,yaw,w,d):
    # Godot basis yaw rotates xz clockwise.
    return translate(rotate(box(-w/2,-d/2,w/2,d/2),-yaw,use_radians=True),x,z)
existing=[make_valid(Polygon(v)).buffer(.24) for v in g['building_footprints_xz']]
existing += [rect(v[0],v[1],v[2],5.,7.).buffer(.48) for v in pop['lots']]
extra_protected=[]
for s in g['stops']:
    p,q=s['position_xz'],s['anchor_xz']
    extra_protected.append(Point(p).buffer(3.5));extra_protected.append(Point(q).buffer(3.0))
    extra_protected.append(LineString([p,q]).buffer(2.0))
    if 'frontage_xz' in s:extra_protected.append(Point(s['frontage_xz']).buffer(2.1))
for s in g['street_furniture']:extra_protected.append(Point(s['position_xz']).buffer(1.35))
for w in pop['walks']:extra_protected.append(LineString([w[:2],w[2:]]).buffer(.85))
existing+=extra_protected
existing_tree=STRtree(existing)
raw_path=ROOT/'tools/osm_sources/ms_building_footprints_saigon.geojson.gz'
src=json.loads(gzip.decompress(raw_path.read_bytes()))
spawn=g['stops'][11]['position_xz']
play_bounds=box(*g['bounds_xz']).buffer(-1.0)
counts=Counter()
candidates=[]
for i,f in enumerate(src['features']):
    ring=f['geometry']['coordinates'][0]
    p=make_valid(Polygon([proj.xy(lat,lon) for lon,lat in ring]))
    if not isinstance(p,Polygon) or not p.is_valid or not play_bounds.covers(p) or p.area<12 or p.area>850:
        counts['invalid_or_outside']+=1;continue
    # Reject genuine overlaps with OSM/fictional footprints, except minRect may fit a safe subset.
    center=p.centroid
    line_i=int(line_tree.nearest(center));line=lines[line_i]
    anchor=line.interpolate(line.project(center))
    gap=center.distance(line)-roads[line_i].width/2
    if not 2.0<gap<30.0:
        counts['far_or_road']+=1;continue
    r=p.minimum_rotated_rectangle
    if not isinstance(r,Polygon):continue
    c=r.centroid; corners=list(r.exterior.coords)
    v0=(corners[1][0]-corners[0][0],corners[1][1]-corners[0][1])
    v1=(corners[2][0]-corners[1][0],corners[2][1]-corners[1][1])
    d0=math.hypot(*v0); d1=math.hypot(*v1)
    if min(d0,d1)<2.7:counts['too_small']+=1;continue
    tangent=(line.coords[1][0]-line.coords[0][0],line.coords[1][1]-line.coords[0][1])
    v,d,dep=(v0,d0,d1) if abs(v0[0]*tangent[0]+v0[1]*tangent[1])/d0>=abs(v1[0]*tangent[0]+v1[1]*tangent[1])/d1 else (v1,d1,d0)
    # Choose opposite of local +Z to face street.
    nx,nz=-v[1]/d,v[0]/d
    if nx*(anchor.x-c.x)+nz*(anchor.y-c.y)<0:nx,nz=-nx,-nz
    yaw=math.atan2(-nx,-nz)
    width=min(d*.92,6.8);depth=min(dep*.92,9.0)
    rect_ok=None
    for k in range(8):
        w=width*(1-.055*k);z=depth*(1-.055*k)
        if w<2.6 or z<3.4:break
        shape=rect(c.x,c.y,yaw,w,z)
        if p.buffer(.035).covers(shape) and play_bounds.covers(shape):
            # Check exact modeled AABB incl tiny overhang; maintain 1.1m street verge.
            buffered=shape.buffer(.40)
            if len(road_tree.query(buffered,predicate='intersects'))==0 and len(existing_tree.query(buffered,predicate='intersects'))==0:
                rect_ok=(w,z,shape);break
    if rect_ok is None:counts['conflict_or_irregular']+=1;continue
    w,z,shape=rect_ok
    # Prefer visually meaningful frontage; stable reproducible source order.
    priority=center.distance(Point(spawn))*.12+abs(gap-6)*.8
    h=f['properties'].get('height',-1)
    # Satellite height absent in this crop -> explicit stylistic approximate height.
    state=int(hashlib.sha256(json.dumps(ring,separators=(',',':')).encode()).hexdigest()[:8],16)
    estimate=4.0 if w<3.5 else (6.0 if state%4==0 else 8.0 if state%4 in (1,2) else 10.0)
    h=float(h) if isinstance(h,(int,float)) and h>=2.4 else estimate
    h=min(max(h,3.0),14.0)
    candidates.append((priority,i,c.x,c.y,yaw,w,z,h,state%9,shape))
selected=[];cells=Counter();shapes=[]
for _,i,x,y,yaw,w,d,h,style,shape in sorted(candidates):
    tile=(int(x//50),int(y//50))
    if cells[tile]>=5:counts['density_budget']+=1;continue
    if any(shape.distance(s)<.42 for s in shapes):counts['infill_overlap']+=1;continue
    # Round down dimensions and re-check the exact serialized transforms.
    x=round(x,4);y=round(y,4);yaw=round(yaw,6);w=math.floor(w*1000)/1000;d=math.floor(d*1000)/1000
    exact=rect(x,y,yaw,w,d);buffered=exact.buffer(.38)
    if len(road_tree.query(buffered,predicate='intersects')) or len(existing_tree.query(buffered,predicate='intersects')) or any(exact.distance(s)<.40 for s in shapes):
        counts['rounding_conflict']+=1;continue
    selected.append([x,y,yaw,w,d,round(h,2),style,i]);shapes.append(exact);cells[tile]+=1
    if len(selected)>=450:break
# Additional fictional narrow frontages only where no mapped/detected structure
# exists. This is context scenery, not a claim of actual building coordinates.
# Keep parks, sport/green areas, water, religious sites and real footprints open.
no_context=[]
for f in src['features']:
    ring=f['geometry']['coordinates'][0]
    poly=make_valid(Polygon([proj.xy(lat,lon) for lon,lat in ring]))
    if not poly.is_empty:no_context.append(poly.buffer(.2))
for way in ways:
    tags=way.tags
    avoid=(tags.get('landuse') in ['grass','recreation_ground','religious','flowerbed','construction','cemetery'] or tags.get('leisure') in ['park','pitch','swimming_pool','sports_centre'] or tags.get('natural')=='water' or tags.get('waterway') in ['riverbank','river','canal'])
    if not avoid:continue
    coords=[proj.xy(nodes[r].lat,nodes[r].lon) for r in way.refs if r in nodes]
    if len(coords)>=4 and coords[0]==coords[-1]:
        no_context.append(make_valid(Polygon(coords)).buffer(.75))
    elif len(coords)>=2 and tags.get('waterway'):
        no_context.append(LineString(coords).buffer(6.0))
outside=STRtree(no_context+existing+[s.buffer(.4) for s in shapes])
ways_by_id={str(w.id):w for w in ways}
city_kinds={'residential','service','living_street','tertiary','unclassified','secondary'}
contexts=[];context_shapes=[];ctx_cells=Counter();ctx_cand=[]
for road_idx,e in enumerate(roads):
    if ways_by_id.get(str(e.way)) is None or ways_by_id[str(e.way)].tags.get('highway') not in city_kinds:continue
    a,b=e.a,e.b;length=math.dist(a,b)
    if length<12:continue
    dx,dz=(b[0]-a[0])/length,(b[1]-a[1])/length
    for t in range(5,int(length)-4,4):
        for sign in (-1,1):
            # Narrow rowhouses close enough for coherent frontage, behind sidewalk.
            width=3.15+(.35 if (road_idx+t)%3==0 else 0)
            depth=4.8 if (road_idx+t)%2 else 5.4
            offset=e.width/2+2.05+depth/2
            xx=a[0]+dx*t-dz*sign*offset;zz=a[1]+dz*t+dx*sign*offset
            center=Point(xx,zz)
            dist_spawn=center.distance(Point(spawn))
            dist_delivery=min(center.distance(Point(st['position_xz'])) for st in g['stops'])
            if min(dist_spawn,dist_delivery)>100:continue
            outward=(dz*sign,-dx*sign)
            yaw=math.atan2(-outward[0],-outward[1])
            shape=rect(xx,zz,yaw,width,depth);buffered=shape.buffer(.43)
            if not play_bounds.covers(buffered) or len(road_tree.query(buffered,predicate='intersects')) or len(outside.query(buffered,predicate='intersects')):continue
            # Prefer first playable district; no blocking sidewalks/roads or real sites.
            ctx_cand.append((dist_spawn*.27+dist_delivery*.6,road_idx,t,sign,xx,zz,yaw,width,depth,shape))
for _,ri,t,sign,xx,zz,yaw,w,d,shape in sorted(ctx_cand,key=lambda c:c[:4]):
    cell=(int(xx//50),int(zz//50))
    if ctx_cells[cell]>=5 or any(shape.distance(s)<.5 for s in context_shapes):continue
    xx=round(xx,4);zz=round(zz,4);yaw=round(yaw,6)
    final=rect(xx,zz,yaw,w,d);buffered=final.buffer(.42)
    if not play_bounds.covers(buffered) or len(road_tree.query(buffered,predicate='intersects')) or len(outside.query(buffered,predicate='intersects')):continue
    style=[1,3,5,6,7,8][(ri+t)%6]
    h=[4.5,6.4,8.2][(ri+t+sign)%3]
    contexts.append([xx,zz,yaw,w,d,h,style,-1-len(contexts)])
    context_shapes.append(final);ctx_cells[cell]+=1
    if len(contexts)>=220:break
data={'source':'Microsoft Global ML Building Footprints','license':'CDLA-Permissive-2.0','source_sha256':hashlib.sha256(raw_path.read_bytes()).hexdigest(),'input_count':len(src['features']),'selected_count':len(selected),'approximate_height':True,'lots':selected,'context_lots':contexts,'context_count':len(contexts),'context_source':'fictional street-facing gap infill, not detected footprints; keeps mapped parks and water clear','rejected':dict(counts),'criteria':'rectangular subset inside detected footprint; no intersection with all OSM roads+1.1m, existing buildings, legacy 1304 lots, all stops/approaches/walking paths/furniture; .4m margin; max5/cell 50m; 450 max'}
out=ZONE/'real_infill.tres';raw=json.dumps(data,separators=(',',':'))
out.write_text('[gd_resource type="Resource" load_steps=2 format=3]\n\n[ext_resource type="Script" path="res://scripts/osm_graph_resource.gd" id="1"]\n\n[resource]\nscript = ExtResource("1")\njson_data = '+json.dumps(raw)+'\n')
near=sum(Point(v[:2]).distance(Point(spawn))<120 for v in selected)
print('source',len(src['features']),'candidates',len(candidates),'selected',len(selected),'near spawn 120m',near,'rejections',dict(counts))

print('Fictional context',len(contexts),'near spawn 120m',sum(Point(v[:2]).distance(Point(spawn))<120 for v in contexts))
