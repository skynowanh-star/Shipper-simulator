"""Baked short dog patrols. Entire swept route stays outside road and keepouts."""
from bake_qa160_roads import context,actual_road,rect,strip
from shapely import prepare
from shapely.geometry import LineString,Point
from shapely.strtree import STRtree
from pathlib import Path
import math,json
ROOT=Path(__file__).resolve().parents[1];g,guard,stops,paths=context()
road=actual_road().buffer(.45);prepare(road)
O=(-203.48549525,319.7159474);F=(-.60075015,-.79943684);S=(-F[1],F[0])
def p(t,s):return (O[0]+F[0]*t+S[0]*s,O[1]+F[1]*t+S[1]*s)
for r in json.loads((ROOT/'data/qa160_frontage_layers.json').read_text())['rows']:
    x,z,y,w,h,*_=r;n=(-math.sin(y),-math.cos(y));t=(math.cos(y),-math.sin(y))
    guard.append(strip((x-t[0]*w/2,z-t[1]*w/2),(x+t[0]*w/2,z+t[1]*w/2),n,0,.69).buffer(.1))
for x,z,u,v,side,half,depth,mode in json.loads((ROOT/'data/qa160_road_details.json').read_text())['edges']:
    if mode!=2:
        length=math.hypot(u-x,v-z);n=(-(v-z)/length*side,(u-x)/length*side)
        guard.append(strip((x,z),(u,v),n,half+.065,half+.065+depth))
life=json.loads((ROOT/'data/qa160_street_life.json').read_text())
dims={'bench':(1.76,1.08),'bike':(.91,2.26),'planter':(.78,.78),'chair':(.93,.94)}
for kind,x,z,y in life['props']:guard.append(rect(x,z,y,*dims[kind]).buffer(.20))
T=STRtree(guard)
candidates=[]
for side in [-1,1]:
 for t in range(-5,105):
  for lateral in [4.8,5.3,5.8,6.3,7,7.6,8.4,9,10.2,11.2]:
   for length in [4,3,2]:
    a=p(t,side*lateral);b=p(t+length,side*lateral);route=LineString([a,b]).buffer(.55)
    if road.intersects(route) or len(T.query(route,predicate='intersects')):continue
    candidates.append((lateral+(4-length)*.7,t,side,a,b,route));break
rows=[];polys=[]
for _,t,side,a,b,route in sorted(candidates):
    if any(route.distance(x)<13 for x in polys):continue
    rows.append([*[round(x,4) for x in a],*[round(x,4) for x in b]])
    polys.append(route)
    if len(rows)>=6:break
assert len(rows)>=4
for row in rows:
    route=LineString([row[:2],row[2:]]).buffer(.549)
    assert not road.intersects(route) and not len(T.query(route,predicate='intersects'))
(ROOT/'data/qa160_dog_routes.json').write_text(json.dumps({'schema':1,'routes':rows},separators=(',',':'))+'\n')
print('dog routes',len(rows), rows)
