"""Bounded decorated avenue anchors: actual GLB roadway and all known keepouts.
No source geometry changes. Signs attach only to already approved road-facing
facade rows; props are strictly outside pavement traffic, doors, paths, trees,
parcel boundaries, water and each other's dimensions."""
from pathlib import Path
import math,json
from shapely.geometry import Point,LineString,Polygon,box
from shapely.strtree import STRtree
from shapely import prepare
from bake_qa160_roads import context,actual_road,rect,strip
ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/'data/qa160_street_life.json'
O=(-203.48549525,319.7159474);F=(-.60075015,-.79943684);S=(-F[1],F[0])
def dot(a,b):return a[0]*b[0]+a[1]*b[1]
def qpos(t,side):return (O[0]+F[0]*t+S[0]*side,O[1]+F[1]*t+S[1]*side)
g,guard,stops,paths=context()
road=actual_road()
# exclude already allocated frontage projection at ground
fac=json.loads((ROOT/'data/qa160_frontage_layers.json').read_text())
allrows=fac['rows']; picks=[]
for i,r in enumerate(allrows):
    x,z,y,w,h,*_=r
    p=(x,z);n=(-math.sin(y),-math.cos(y));across=(math.cos(y),-math.sin(y))
    a=(x-across[0]*w/2,z-across[1]*w/2);b=(x+across[0]*w/2,z+across[1]*w/2)
    guard.append(strip(a,b,n,.0,.69).buffer(.06))
    q=(x-O[0],z-O[1]);t=dot(q,F);side=dot(q,S)
    if -15<=t<=105 and 3.7<abs(side)<10 and dot(n,S)*side<-.7*abs(side):
        picks.append((t,side,i,r))
# Ground placement strips on actual curb geometry have a raised slab:
# keep inside its level midpoint if available, avoid raised .127m strip if crossing.
road_rows=json.loads((ROOT/'data/qa160_road_details.json').read_text())['edges']
curb=[]
for row in road_rows:
    x,z,u,v,side,half,depth,mode=row
    L=math.hypot(u-x,v-z);n=(-(v-z)/L*side,(u-x)/L*side)
    curb.append((strip((x,z),(u,v),n,half+.065,half+.065+depth),mode))
# all context guards incl existing static furniture, shrub bases & trees; wider protected walking paths
guard += [p.buffer(.25) for p in paths]
# imported road only + 0.22 margin, and actual curb strips are blocked to avoid visible sinking
guard += [p for p,k in curb if k!=2]
T=STRtree(guard); roadbuf=road.buffer(.22);prepare(roadbuf)
selected=[]
# model-based footprints reserved conservative cm margins.
props={'bench':(1.76,1.08),'bike':(.91,2.26),'planter':(.78,.78),'chair':(.93,.94)}
def safe(x,z,yaw,kind,chosen):
    w,d=props[kind];p=rect(x,z,yaw,w,d)
    if roadbuf.intersects(p):return None
    if len(T.query(p,predicate='intersects')):return None
    if any(p.distance(s)<.23 for s in chosen):return None
    return p
# reserve bench sites before scooters, scan side/t grids. Parallel road, seat faces road.
for kind,max_count in [('bench',5),('bike',7),('chair',4),('planter',7)]:
    chosen=[t[1] for t in selected]
    candidates=[]
    for side in [-1,1]:
      for t in range(-8,101):
       if t%2:continue
       for lateral in [4.9,5.35,5.8,6.2,6.8,7.4,8.0,8.8,9.6,10.4,11.2]:
        x,z=qpos(t,side*lateral)
        n=(-S[0]*side,-S[1]*side)
        # local -Z is face for bench; bike along road
        face=F if kind=='bike' else n
        yaw=math.atan2(-face[0],-face[1])
        p=safe(x,z,yaw,kind,chosen)
        if p is None:continue
        # prefer closer to visible street, in groups well separated by type
        candidates.append((lateral+abs(t-50)*.016,side,t,x,z,yaw,p))
    count=0
    for _,side,t,x,z,yaw,p in sorted(candidates):
      if count>=max_count:break
      if any(p.distance(s[1])<.25 for s in selected):continue
      if any(s[0]=='bench' and math.dist((x,z),s[2:4])<15 for s in selected) and kind=='bench':continue
      if any(s[0]==kind and math.dist((x,z),s[2:4])<6 for s in selected):continue
      selected.append((kind,p,x,z,yaw));count+=1
names=[
 ["TẠP HÓA MÂY","ĐỒ DÙNG GIA ĐÌNH"],["TIỆM MAY LÁ NON","NHẬN SỬA QUẦN ÁO"],
 ["QUÁN CƠM BẾP NHỎ","CƠM NHÀ - MÓN NGON"],["TIỆM TÓC AN NHIÊN","CẮT - GỘI - UỐN"],
 ["NHÀ SÁCH GÓC PHỐ","SÁCH VÀ VĂN PHÒNG PHẨM"],["BÁNH MÌ GIÒN","BÁNH NÓNG MỖI SÁNG"],
 ["CÀ PHÊ CHIỀU MƯA","NƯỚC UỐNG - CÀ PHÊ"],["TIỆM HOA LÁ XANH","HOA TƯƠI MỖI NGÀY"],
 ["SỬA XE TÂM AN","VÁ XE - THAY NHỚT"],["QUÁN PHỞ BỜ XANH","PHỞ - HỦ TIẾU"],
 ["TRÀ NHÀ NHỎ","TRÀ TRÁI CÂY"],["GIÀY DÉP MINH HÒA","MẪU MỚI MỖI NGÀY"]
]
signs=[]
for idx,(_,__,rowid,r) in enumerate(sorted(picks)):
    x,z,y,w,h,*_=r
    # top of door level, outside actual approved façade projection (<.69m)
    signs.append([rowid,x,z,y,round(min(3.1,w*.78),3),3.04 if h>=6.3 else 2.92,idx%len(names)])
# Recheck serialized values & exact footprint safety.
outprops=[]
for kind,_,x,z,yaw in selected:
    row=[kind,round(x,4),round(z,4),round(yaw,6)]
    check=safe(*row[1:],kind,[])
    assert check is not None
    outprops.append(row)
# pairwise guard against unrounded serialization
polys=[]
for kind,x,z,yaw in outprops:
    w,d=props[kind];p=rect(x,z,yaw,w,d);assert all(p.distance(q)>.20 for q in polys);polys.append(p)
# Candidate sellers on real approach shoulders. Runtime matches traffic node.
vendors=[]
incoming={}
for e in g['roads']:
    for a,b,allowed in [(e['a'],e['b'],e['allow_ab']),(e['b'],e['a'],e['allow_ba'])]:
        if allowed:incoming.setdefault(b,[]).append((a,e['width_m']))
nodes=g['node_positions_xz']
for node,branches in incoming.items():
    if len(branches)<3:continue
    c=nodes[node]
    for a,w in branches:
        src=nodes[a];L=math.dist(c,src)
        if w<4 or L<13:continue
        f=((c[0]-src[0])/L,(c[1]-src[1])/L);r=(-f[1],f[0])
        for side in [-1,1]:
            for back in [5,7,9]:
                for margin in [1.8,2.8,3.8]:
                    x=c[0]-f[0]*(5.5+back)+r[0]*side*(w*.48+margin)
                    z=c[1]-f[1]*(5.5+back)+r[1]*side*(w*.48+margin)
                    face=(-r[0]*side,-r[1]*side);yaw=math.atan2(-face[0],-face[1])
                    p=rect(x,z,yaw,1.0,.85)
                    if roadbuf.intersects(p) or len(T.query(p,predicate='intersects')) or any(p.distance(q)<.4 for q in polys):continue
                    if any(math.dist((x,z),st['position_xz'])<5.1 or math.dist((x,z),st['anchor_xz'])<5.1 for st in g['stops']):continue
                    vendors.append([node,round(x,4),round(z,4),round(yaw,6)])
data={'schema':1,'names':names,'signs':signs,'props':outprops,'vendor_candidates':vendors}
OUT.write_text(json.dumps(data,ensure_ascii=False,separators=(',',':'))+'\n')
from collections import Counter
print('street life:',len(signs),'signs',Counter(row[0] for row in outprops))
