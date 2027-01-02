"""Surface mapped natural-water polygons and physically screen their banks.
No elevation/bridges invented, no roadway/doorway obstruction. OSM ODbL.
Requires Shapely 2.1+. Source coordinates are exact local-metre projection.
"""
from pathlib import Path
from collections import defaultdict
import gzip,json,math,tempfile
import shapely
from shapely.geometry import Point,Polygon,LineString,box
from shapely.ops import unary_union
from shapely.strtree import STRtree
from shapely import make_valid
import osm_to_glb as osm
from bake_qa140_district import rect,parts,read_tres,write_tres
ROOT=Path(__file__).resolve().parents[1];Z=ROOT/'assets/zones/osm_city_v2'
g=read_tres(Z/'road_graph.tres');d=read_tres(Z/'district_expansion.tres');inf=read_tres(Z/'real_infill.tres');pop=read_tres(Z/'city_population.tres')
pr=osm.Projection(g['source']['bbox_wgs84'],1.)
with tempfile.NamedTemporaryFile(suffix='.osm') as f:
    f.write(gzip.decompress((ROOT/'tools/osm_sources/saigon-qa140.osm.gz').read_bytes()));f.flush()
    nodes,ways,*_=osm.read_osm(Path(f.name))
roads=osm.road_edges(ways,nodes,pr,.75,defaultdict(int))
protected=[LineString([e.a,e.b]).buffer(e.width*.5+1.8) for e in roads]
water=[]
for w in ways:
    coords=[pr.xy(nodes[r].lat,nodes[r].lon) for r in w.refs if r in nodes]
    if len(coords)>=4 and coords[0]==coords[-1] and (w.tags.get('natural')=='water' or w.tags.get('waterway')=='riverbank'):
        water.append(make_valid(Polygon(coords)))
    if len(coords)>=2 and w.tags.get('highway') in ['footway','path','pedestrian','steps','cycleway']:
        protected.append(LineString(coords).buffer(1.15))
for s in g['stops']:
    protected += [Point(s['position_xz']).buffer(4.),Point(s['anchor_xz']).buffer(3.),LineString([s['position_xz'],s['anchor_xz']]).buffer(2.)]
    if 'frontage_xz' in s:protected.append(LineString([s['position_xz'],s['frontage_xz']]).buffer(1.5))
protected += [Point(s['position_xz']).buffer(1.55) for s in g['street_furniture']]
protected += [LineString([v[:2],v[2:]]).buffer(.85) for v in pop['walks']+d['walks']]
protected += [make_valid(Polygon(v)) for v in g['building_footprints_xz']]
protected += [rect(v[0],v[1],v[2],5.,7.) for v in pop['lots']]
protected += [rect(*v[:5]) for v in inf['lots']+inf['context_lots']+d['lots']]
protected += [Polygon(v[0]) for v in d['polygons']]
protected += [rect(v[0],v[1],v[2],v[3],.20) for v in inf['frontage_fences']+d['fences']]
play=box(*g['bounds_xz']).buffer(-1.5)
raw=unary_union(water).intersection(play)
safe=raw.difference(unary_union([x for x in protected if x.intersects(raw)])).buffer(-.015)
# Visible blue/green water exactly as mapped, cropped only to keep actual
# roads, sidewalks and old/new structures intact. Triangles preserve holes.
surface=[]
for poly in parts(safe):
    if poly.area<2.:continue
    for tri in parts(shapely.constrained_delaunay_triangles(poly)):
        if tri.area>.01:
            ring=osm.polygon([(round(x,4),round(z,4)) for x,z in tri.exterior.coords[:-1]])
            if len(ring)==3:surface.append(ring)
# Bank retaining walls inside the mapped water (not the public promenade).
# Do not close actual road/footpath gaps, and don't duplicate map boundary.
tree=STRtree(protected)
rails=[]
for poly in parts(raw.buffer(-.32).simplify(.22,preserve_topology=True)):
    if poly.area<5.:continue
    ring=list(poly.exterior.coords)
    for a,b in zip(ring,ring[1:]):
        length=math.dist(a,b)
        if length<.6:continue
        count=max(1,math.ceil(length/7.))
        yaw=-math.atan2(b[1]-a[1],b[0]-a[0])
        for i in range(count):
            t=(i+.5)/count;x=round(a[0]+(b[0]-a[0])*t,4);z=round(a[1]+(b[1]-a[1])*t,4)
            w=round(length/count+.13,3)
            if not play.buffer(-1.3).covers(Point(x,z)):continue
            v=[x,z,round(yaw,6),w,1.05,3]
            shape=rect(x,z,v[2],w,.20)
            if not raw.covers(shape) or any(shape.intersection(protected[int(k)]).area>.0001 for k in tree.query(shape,predicate='intersects')):continue
            rails.append(v)
meta={'source':'© OpenStreetMap contributors, ODbL; natural=water/riverbank geometry','water_area_m2':round(unary_union([Polygon(v) for v in surface]).area,2),'mapped_safe_water_area_m2':round(safe.area,2),'surface_triangles':len(surface),'bank_panels':len(rails),'bank_length_m':round(sum(v[3] for v in rails),2)}
write_tres(Z/'district_water.tres',{'meta':meta,'triangles':surface,'rails':rails})
# Small static GLB separate from the much larger generated rowhouse geometry.
osm.MATERIALS=(('DistrictWater',(0.21,.39,.38,1.)),('DistrictFenceWater',(0.52,.57,.55,1.)),('DistrictWaterRail',(0.29,.32,.34,1.)))
water_m=osm.Mesh('DistrictWater',0);wall_m=osm.Mesh('DistrictFenceWater',1);rail_m=osm.Mesh('DistrictWaterRail',2)
for tri in surface:water_m.tri(*[(x,.045,z) for x,z in tri],upward=True)
def solid(m,x,z,yaw,w,d,y0,y1):
    c,s=math.cos(yaw),math.sin(yaw)
    ring=[(x+a*c+b*s,z-a*s+b*c) for a,b in [(-w/2,-d/2),(w/2,-d/2),(w/2,d/2),(-w/2,d/2)]]
    for a,b in zip(ring,ring[1:]+ring[:1]):
        m.tri((a[0],y0,a[1]),(a[0],y1,a[1]),(b[0],y1,b[1]));m.tri((a[0],y0,a[1]),(b[0],y1,b[1]),(b[0],y0,b[1]))
    for i,j,k in osm.ear_clip(ring):m.tri(*[(ring[n][0],y1,ring[n][1]) for n in (i,j,k)],upward=True)
for x,z,y,w,h,k in rails:
    solid(wall_m,x,z,y,w,.2,0.,h)
    solid(rail_m,x,z,y,w,.25,h-.12,h+.03)
    if w>3:
        for t in [-.5,.5]:
            solid(rail_m,x+math.cos(y)*w*t,z-math.sin(y)*w*t,y,.13,.26,.0,h+.08)
meshes=osm.tile_meshes([water_m,wall_m,rail_m],160.)
(Z/'district_water.glb').write_bytes(osm.glb_bytes(meshes))
print(json.dumps(meta),f"GLB {(Z/'district_water.glb').stat().st_size} bytes")
