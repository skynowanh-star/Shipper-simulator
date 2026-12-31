"""Fictional street scenery in gaps of the OSM dataset. OSM geometry is unchanged.
Safety uses conservative discs against *all* baked road edges and polygons."""
import json, math, random, gzip, tempfile
from pathlib import Path
from collections import defaultdict
import osm_to_glb as osm
from osm_road_graph import SpatialGrid, poly_dist, dist
root=Path(__file__).resolve().parents[1]
graph=json.loads(json.loads((root/'assets/zones/osm_city_v2/road_graph.tres').read_text().split('json_data = ')[1]))
bbox=graph['source']['bbox_wgs84']
with tempfile.NamedTemporaryFile(suffix='.osm') as f:
    f.write(gzip.decompress((root/'tools/osm_sources/saigon-expanded.osm.gz').read_bytes())); f.flush()
    nodes,ways,*_=osm.read_osm(Path(f.name))
proj=osm.Projection(bbox,1.)
roads=osm.road_edges(ways,nodes,proj,.75,defaultdict(int))
road_idx=SpatialGrid(roads,lambda e:(min(e.a[0],e.b[0])-e.width/2,min(e.a[1],e.b[1])-e.width/2,max(e.a[0],e.b[0])+e.width/2,max(e.a[1],e.b[1])+e.width/2))
building_idx=SpatialGrid(graph['building_footprints_xz'],lambda p:(min(q[0] for q in p),min(q[1] for q in p),max(q[0] for q in p),max(q[1] for q in p)))
protected=[s[k] for s in graph['stops'] for k in ['position_xz','anchor_xz']]
protected += [s['position_xz'] for s in graph['street_furniture']]
bounds=graph['bounds_xz']
def road_gap(p,r):
    return min((dist(p,osm.closest(p,e.a,e.b)[0])-e.width/2 for e in road_idx.near(p,r+8)),default=999)
def free(p,r):
    return (bounds[0]+r+1<p[0]<bounds[2]-r-1 and bounds[1]+r+1<p[1]<bounds[3]-r-1
            and road_gap(p,r)>=r and all(poly_dist(p,b)>=r for b in building_idx.near(p,r))
            and all(dist(p,q)>r+1.8 for q in protected))
rnd=random.Random(20261231)
roadlist=list(roads);rnd.shuffle(roadlist)
lots=[];cells=defaultdict(int);radius=4.6
# 5 x 7 metre model has diagonal radius 4.30 m. 4.6 leaves a safety buffer.
for e in roadlist:
    length=dist(e.a,e.b)
    if length<16:continue
    d=((e.b[0]-e.a[0])/length,(e.b[1]-e.a[1])/length);n=(-d[1],d[0])
    for t in range(8,int(length)-7,9):
        for side in [-1,1]:
            offset=e.width/2+radius+2.4
            p=(e.a[0]+d[0]*t+n[0]*side*offset,e.a[1]+d[1]*t+n[1]*side*offset)
            cell=(int(p[0]//75),int(p[1]//75))
            if cells[cell]>=6 or not free(p,radius+0.35) or any(dist(p,q[:2])<2*radius+.8 for q in lots):continue
            # Front is -Z, oriented back to road.
            outward=(-n[0]*side,-n[1]*side);yaw=math.atan2(-outward[0],-outward[1])
            lots.append([round(p[0],3),round(p[1],3),round(yaw,5),rnd.randrange(9)])
            cells[cell]+=1
# A dense set of three-metre sidewalk walking paths, not a world-sized NPC array.
walks=[];wcells=defaultdict(int)
for e in roadlist:
    length=dist(e.a,e.b)
    if length<11:continue
    d=((e.b[0]-e.a[0])/length,(e.b[1]-e.a[1])/length);n=(-d[1],d[0])
    for t in range(5,int(length)-4,8):
        for side in [-1,1]:
            off=e.width/2+1.35
            p=(e.a[0]+d[0]*t+n[0]*side*off,e.a[1]+d[1]*t+n[1]*side*off)
            cell=(int(p[0]//60),int(p[1]//60))
            if wcells[cell]>=8:continue
            a=(p[0]-d[0]*1.8,p[1]-d[1]*1.8);b=(p[0]+d[0]*1.8,p[1]+d[1]*1.8)
            samples=[(a[0]+(b[0]-a[0])*i/8,a[1]+(b[1]-a[1])*i/8) for i in range(9)]
            if not all(free(q,.65) and all(dist(q,l[:2])>radius+.8 for l in lots) for q in samples):continue
            if any(dist(p,((w[0]+w[2])/2,(w[1]+w[3])/2))<5.0 for w in walks):continue
            walks.append([round(v,3) for v in (*a,*b)]);wcells[cell]+=1
data={'fictional':True,'lots':lots,'walks':walks}
target=root/'assets/zones/osm_city_v2/city_population.tres'
raw=json.dumps(data,separators=(',',':'))
target.write_text('[gd_resource type="Resource" load_steps=2 format=3]\n\n[ext_resource type="Script" path="res://scripts/osm_graph_resource.gd" id="1"]\n\n[resource]\nscript = ExtResource("1")\njson_data = '+json.dumps(raw)+'\n')
print('Synthetic lots:',len(lots),'walk paths:',len(walks))
