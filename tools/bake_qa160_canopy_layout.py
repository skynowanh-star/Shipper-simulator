"""Select existing collision-backed tree anchors, never invent new sites.
Road class and exact inward direction control crown size/lean. Spread capped
instances across city tiles so a few dense roads don't consume the budget.
"""
from collections import defaultdict
from pathlib import Path
import hashlib,json,math
from shapely.geometry import Point,LineString
from shapely.strtree import STRtree
from bake_qa140_district import read_tres,ROOT,ZONE
TARGET=ROOT/'data/qa160_canopy_layout.json'
P=(-203.48549525,319.7159474)
F=(-.60075015,-.79943684)
S=(.79943684,-.60075015)
def avenue(x,z):
 d=(x-P[0],z-P[1]);t=sum(a*b for a,b in zip(d,F));s=sum(a*b for a,b in zip(d,S))
 return -15<=t<=105 and 4<=abs(s)<=12
def main():
 g=read_tres(ZONE/'road_graph.tres')
 inc=read_tres(ZONE/'real_infill.tres')['street_trees']
 qa=json.loads((ROOT/'data/qa150_greenery.json').read_text())['sites']
 anchors=[(v[0],v[1],v[2],v[3]) for v in inc]+[(v[0],v[1],v[2],v[3]) for v in qa if v[2]<6]
 roads=[];lines=[]
 for e in g['roads']:
  a,b=g['node_positions_xz'][e['a']],g['node_positions_xz'][e['b']]
  l=LineString([a,b])
  if l.length>.01:roads.append(e);lines.append(l)
 tree=STRtree(lines)
 candidates=defaultdict(list);trial=[]
 for x,z,kind,h in anchors:
  p=Point(x,z); idx=int(tree.nearest(p)); e,l=roads[idx],lines[idx]; w=float(e['width_m'])
  dist=p.distance(l)
  q=l.interpolate(l.project(p));dx,dz=q.x-x,q.y-z
  if dist<.1:continue
  if avenue(x,z):
   # preserve exact prototype orientation for the verified 14 anchors.
   d=(x-P[0],z-P[1]);side=sum(a*b for a,b in zip(d,S));direction=[-math.copysign(1,side)*v for v in S]
   trial.append([x,z,round(direction[0],5),round(direction[1],5),2]);continue
  # Do not promote alleys, service streets, shrubs or sites deep in lots.
  if e.get('service')=='alley' or e.get('highway')=='service' or w<4.8:continue
  if not w*.5+1.2<=dist<=w*.5+5.5:continue
  level=2 if w>=6.8 else 1
  direction=[dx/dist,dz/dist]
  # prefer large existing trees with sites facing same real road, close enough to shade it
  seed=int(hashlib.sha1(f'{x},{z}'.encode()).hexdigest()[:8],16)
  score=(abs(dist-w*.5-2.4)*1.8-.25*float(h)+.0000000001*seed)
  cell=(math.floor(x/110),math.floor(z/110))
  candidates[(level,*cell)].append((score,[x,z,round(direction[0],5),round(direction[1],5),level]))
 # Round-robin across all 110m tiles; arterial max 5/tile, residential max 4/tile.
 selected=trial[:];by_level={1:0,2:0};cells=defaultdict(int)
 for row in trial:by_level[row[4]]+=1;cells[(row[4],math.floor(row[0]/110),math.floor(row[1]/110))]+=1
 for key in candidates:candidates[key].sort()
 for rank in range(10):
  for key in sorted(candidates):
   level=key[0]
   if by_level[level]>={1:130,2:260}[level] or cells[key]>={1:4,2:5}[level]:continue
   if rank>=len(candidates[key]):continue
   _,row=candidates[key][rank]
   # Space mature trees appropriately: avoid a solid unbroken alpha canopy.
   if any(math.dist(row[:2],old[:2])<(7.5 if level==2 and old[4]==2 else 6.) for old in selected):continue
   selected.append(row);by_level[level]+=1;cells[key]+=1
 assert len(trial)==14
 assert len(selected)<=390 and len(selected)>200
 assert len({(v[0],v[1]) for v in selected})==len(selected)
 output={'schema':1,'source_anchor_sha256':hashlib.sha256((ZONE/'real_infill.tres').read_bytes()+(ROOT/'data/qa150_greenery.json').read_bytes()).hexdigest(),'arterial_count':by_level[2],'residential_count':by_level[1],'prototype_count':len(trial),'rows':selected}
 TARGET.write_text(json.dumps(output,separators=(',',':'))+'\n')
 print(f'QA160 city canopy {len(selected)} verified existing tree anchors; arterial {by_level[2]}, residential {by_level[1]}, prototype {len(trial)}, tiles {len({(math.floor(v[0]/110),math.floor(v[1]/110)) for v in selected})}')
if __name__=='__main__':main()
