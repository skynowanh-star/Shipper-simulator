"""Offline OSM-based approximate paved/green classification for the existing map.
Geometric mask only, no imagery. Pillow + standard library. No gameplay collision.
"""
import math,gzip,json,tempfile
from pathlib import Path
from collections import defaultdict
from PIL import Image,ImageDraw,ImageFilter
import osm_to_glb as osm
ROOT=Path(__file__).resolve().parents[1]
ZONE=ROOT/'assets/zones/osm_city_v2'
read=lambda p:json.loads(json.loads(p.read_text().split('json_data = ')[1]))
g=read(ZONE/'road_graph.tres');pop=read(ZONE/'city_population.tres');infill=read(ZONE/'real_infill.tres')
district=read(ZONE/'district_expansion.tres') if (ZONE/'district_expansion.tres').exists() else {}
proj=osm.Projection(g['source']['bbox_wgs84'],1.)
with tempfile.NamedTemporaryFile(suffix='.osm') as f:
    f.write(gzip.decompress((ROOT/'tools/osm_sources'/('saigon-qa140.osm.gz' if district else 'saigon-expanded.osm.gz')).read_bytes()));f.flush()
    nodes,ways,*_=osm.read_osm(Path(f.name))
roads=osm.road_edges(ways,nodes,proj,.75,defaultdict(int))
size=3072 if district else 2048
xmin,zmin,xmax,zmax=g['bounds_xz']
sx=(size-1)/(xmax-xmin);sz=(size-1)/(zmax-zmin)
def px(p):return ((p[0]-xmin)*sx,(p[1]-zmin)*sz)
paved=Image.new('L',(size,size),0); pd=ImageDraw.Draw(paved)
green=Image.new('L',(size,size),0); gd=ImageDraw.Draw(green)
def round_line(draw,points,meters,fill=255):
    w=max(1,round(meters*(sx+sz)/2));xy=[px(p) for p in points]
    draw.line(xy,fill=fill,width=w,joint='curve')
    for x,y in [xy[0],xy[-1]]:
        r=w*.5;draw.ellipse((x-r,y-r,x+r,y+r),fill=fill)
for e in roads:round_line(pd,[e.a,e.b],e.width+3.0)
for poly in g['building_footprints_xz']:
    xy=[px(v) for v in poly];pd.polygon(xy,fill=255);pd.line(xy+xy[:1],fill=255,width=3)
def lot(v,real=False):
    x,z,yaw=v[:3];w,d=v[3:5] if real else (5.,7.)
    w+=1.4;d+=1.8;co=math.cos(yaw);si=math.sin(yaw)
    points=[(x+a*co+b*si,z-a*si+b*co) for a,b in [(-w/2,-d/2),(w/2,-d/2),(w/2,d/2),(-w/2,d/2)]]
    pd.polygon([px(p) for p in points],fill=255)
for v in pop['lots']:lot(v)
for v in infill['lots']+infill['context_lots']:lot(v,True)
for v in district.get('lots',[]):lot(v,True)
for v in district.get('polygons',[]):pd.polygon([px(p) for p in v[0]],fill=255)
for v in district.get('trees',[]):
    x,y=px(v[:2]);r=max(1,round(1.4*sx));gd.ellipse((x-r,y-r,x+r,y+r),fill=255)
for s in g['stops']:round_line(pd,[s['position_xz'],s['anchor_xz']],3.3)
for w in ways:
    if w.tags.get('leisure') not in ['park','pitch','recreation_ground'] and w.tags.get('landuse') not in ['grass','recreation_ground','flowerbed']:continue
    pts=[proj.xy(nodes[r].lat,nodes[r].lon) for r in w.refs if r in nodes]
    if len(pts)>=4 and pts[0]==pts[-1]:gd.polygon([px(p) for p in pts],fill=255)
outsize=1536 if district else 1024
paved=paved.resize((outsize,outsize),Image.Resampling.LANCZOS).filter(ImageFilter.GaussianBlur(.5))
green=green.resize((outsize,outsize),Image.Resampling.LANCZOS).filter(ImageFilter.GaussianBlur(.5))
Image.merge('RGB',(paved,green,Image.new('L',(outsize,outsize),0))).save(ZONE/'ground_mask.png',optimize=True)
print('Ground mask generated: paved streets/aprons plus mapped green areas')
