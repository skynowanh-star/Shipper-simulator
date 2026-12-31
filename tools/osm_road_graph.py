from __future__ import annotations
import hashlib, json, math, sys, heapq
from collections import defaultdict, deque
from pathlib import Path
import argparse
import osm_to_glb as osm

def dist(p,q): return math.hypot(p[0]-q[0],p[1]-q[1])
def reachable(adj,start):
    seen={start}; todo=[start]
    while todo:
        for nxt in adj.get(todo.pop(),()):
            if nxt not in seen: seen.add(nxt); todo.append(nxt)
    return seen

def paths(adj,nodes,start):
    cost={start:0.}; queue=[(0.,start)]
    while queue:
        c,n=heapq.heappop(queue)
        if c>cost[n]: continue
        for k in adj.get(n,()):
            v=c+dist(nodes[n],nodes[k])
            if v<cost.get(k,float('inf')):
                cost[k]=v; heapq.heappush(queue,(v,k))
    return cost

def inside(point,poly):
    x,z=point; inside=False
    for a,b in zip(poly,poly[1:]+poly[:1]):
        if (a[1]>z)!=(b[1]>z):
            if x < (b[0]-a[0])*(z-a[1])/(b[1]-a[1])+a[0]:inside=not inside
    return inside

def poly_dist(point,poly):
    if inside(point,poly):return 0.
    return min(dist(point,osm.closest(point,a,b)[0]) for a,b in zip(poly,poly[1:]+poly[:1]))

class SpatialGrid:
    """AABB buckets; keep expensive distance checks local without a GIS dependency."""
    def __init__(self, items, bounds, cell=32.):
        self.cell=cell; self.items=items; self.index=defaultdict(list)
        for i,item in enumerate(items):
            x0,z0,x1,z1=bounds(item)
            for x in range(math.floor(x0/cell),math.floor(x1/cell)+1):
                for z in range(math.floor(z0/cell),math.floor(z1/cell)+1):
                    self.index[x,z].append(i)
    def near(self,p,r):
        x,z=p; ids=set(); c=self.cell
        for i in range(math.floor((x-r)/c),math.floor((x+r)/c)+1):
            for j in range(math.floor((z-r)/c),math.floor((z+r)/c)+1):
                ids.update(self.index.get((i,j),()))
        return (self.items[i] for i in sorted(ids))

def bake_graph(path,bbox,previous=None):
    osm_nodes,ways,_,_,synthetic=osm.read_osm(path)
    proj=osm.Projection(bbox,1.)
    by_id={w.id:w for w in ways}
    edges=osm.road_edges(ways,osm_nodes,proj,.75,defaultdict(int))
    # Use exactly the mesh's clipped/simplified edges; no invented crossing at geometric overlays.
    points=sorted({p for e in edges for p in (e.a,e.b)})
    ids={p:i for i,p in enumerate(points)}
    # Build the exact same accepted footprint set as the flat mesh; use a spatial
    # index to reject covered passages and building-intersecting road centre lines.
    buildings=[]; heights=[]
    for w in ways:
        if w.tags.get('building') in (None,'no','demolished','ruins') or len(w.refs)<4 or w.refs[0]!=w.refs[-1] or any(i not in osm_nodes for i in w.refs):continue
        ring=osm.polygon([proj.xy(osm_nodes[i].lat,osm_nodes[i].lon) for i in w.refs[:-1]])
        if not ring or len(ring)>256 or not all(proj.inside(p) for p in ring) or not osm.ear_clip(ring):continue
        buildings.append([tuple(round(v,3) for v in pt) for pt in ring])
        levels=osm.length_tag(w.tags.get("building:levels"),2.)
        heights.append(min(60.,max(3.,osm.length_tag(w.tags.get("height"),levels*3.))))
    building_index=SpatialGrid(buildings,lambda ring:(min(x for x,z in ring),min(z for x,z in ring),max(x for x,z in ring),max(z for x,z in ring)))
    def building_clear(p,radius=14.):
        return min((poly_dist(p,poly) for poly in building_index.near(p,radius)),default=999.)
    def passage_clear(a,b,margin=.65):
        # Samples every <=0.5m with a +0.25m safety margin. Distance to a
        # polygon is 1-Lipschitz, so the whole line has >= margin clearance.
        steps=max(1,math.ceil(dist(a,b)/.5))
        for i in range(steps+1):
            t=i/steps; p=(a[0]+(b[0]-a[0])*t,a[1]+(b[1]-a[1])*t)
            if building_clear(p,margin+.25)<margin+.25:return False
        return True
    adj=defaultdict(set);rev=defaultdict(set);undirected=defaultdict(set); all_roads=[]; roads=[]; blocked=0
    geom_adj=defaultdict(set)
    for e in edges:
        a,b=ids[e.a],ids[e.b]; t=by_id[e.way].tags
        geom_adj[a].add(b);geom_adj[b].add(a)
        oneway=t.get('oneway','yes' if t.get('junction')=='roundabout' else 'no').lower()
        ab=oneway not in ('-1','reverse');ba=oneway not in ('yes','true','1')
        road={'id':len(all_roads),'a':a,'b':b,'width_m':round(e.width,3),'allow_ab':ab,'allow_ba':ba,'source_way':e.way,'highway':t.get('highway',''),'service':t.get('service','')}
        all_roads.append(road)
        if t.get('highway') in ('motorway','motorway_link') or t.get('motorcycle')=='no' or t.get('motor_vehicle')=='no':continue
        if not passage_clear(e.a,e.b):
            blocked+=1;continue
        if ab: adj[a].add(b);rev[b].add(a)
        if ba: adj[b].add(a);rev[a].add(b)
        undirected[a].add(b);undirected[b].add(a)
        roads.append(road)
    # Every selected point must be mutually reachable, including one-way streets.
    pending=set(undirected); best=set()
    while pending:
        seed=min(pending); component=reachable(adj,seed)&reachable(rev,seed)
        pending-=component
        if len(component)>len(best):best=component
    keep=[r for r in roads if r['a'] in best and r['b'] in best]
    if not keep: raise ValueError('no connected drivable road component')
    # Bidirectional dead ends remain in SCC; disconnected roads and one-way traps
    # still appear in artwork but routing never leads through an impassable building.
    network=keep
    road_index=SpatialGrid(all_roads,lambda r:(min(points[r['a']][0],points[r['b']][0])-r['width_m']/2,min(points[r['a']][1],points[r['b']][1])-r['width_m']/2,max(points[r['a']][0],points[r['b']][0])+r['width_m']/2,max(points[r['a']][1],points[r['b']][1])+r['width_m']/2))
    junctions=[points[i] for i in geom_adj if len(geom_adj[i])>=3]
    junction_index=SpatialGrid(junctions,lambda p:(*p,*p))
    def junction_clear(p):
        return min((dist(p,q) for q in junction_index.near(p,40.)),default=999.)
    candidates=[]
    for r in keep:
        a,b=points[r['a']],points[r['b']]; L=dist(a,b)
        if L<16 or r['width_m']<4: continue
        dx,dz=(b[0]-a[0])/L,(b[1]-a[1])/L
        for t in (.35,.5,.65):
            center=(a[0]+dx*L*t,a[1]+dz*L*t)
            if junction_clear(center)<12:continue
            if min(center[0]-proj.xmin,proj.xmax-center[0],center[1]-proj.zmin,proj.zmax-center[1])<12:continue
            for sign in (1,-1):
                # Dedicated shoulder on the road's right or left; future runtime must draw tấp xe pad.
                normal=(-dz*sign,dx*sign)
                shoulder=r['width_m']/2+0.7
                park=(center[0]+normal[0]*shoulder,center[1]+normal[1]*shoulder)
                clear=building_clear(park)
                if not 1.25<clear<13 or not passage_clear(center,park):continue
                # A bike-sized clear space along the street. Reject overlapping building, other road/junction.
                poses=[(park[0]+dx*t2,park[1]+dz*t2) for t2 in (-1.3,0,1.3)]
                if any(building_clear(p,1.0)<.75 for p in poses):continue
                other=[r2 for r2 in road_index.near(park,10.) if r2['id']!=r['id']]
                if any(dist(park,osm.closest(park,points[r2['a']],points[r2['b']])[0])<r2['width_m']/2+.5 for r2 in other):continue
                # Allow both styles of road; use entry direction aligned with a legal allowed edge direction.
                if not r['allow_ab']: dx2,dz2=-dx,-dz
                else:dx2,dz2=dx,dz
                candidates.append({'road_id':r['id'],'entry_node':r['a'] if r['allow_ab'] else r['b'],'exit_node':r['b'] if r['allow_ab'] else r['a'],'anchor_xz':center,'position_xz':park,'approach_xz':(dx2,dz2),'clearance_to_building_m':round(clear,2),'junction_clearance_m':round(junction_clear(center),2)})
    if not candidates: raise ValueError('no safe curb candidates')
    # Keep old stop IDs and most original locations. Four delivery-related points extend
    # into new outer neighborhoods so the open-world expansion matters to gameplay.
    if previous is not None:
        choices=[None]*12
        for i in [0,1,4,5,8,9,10,11]:
            old=previous['stops'][i]['position_xz']
            eligible=[p for p in candidates if p not in choices and all(q is None or dist(q['position_xz'],p['position_xz'])>=12 for q in choices)]
            choices[i]=min(eligible,key=lambda p:dist(p['position_xz'],old))
        for i in [2,3,6,7]:
            eligible=[p for p in candidates if p not in choices and all(q is None or dist(q['position_xz'],p['position_xz'])>=30 for q in choices)]
            # Keep within 550 m of old city centre for a reasonable shift duration, but
            # cover distinct districts and both directions of exploration.
            outer=[p for p in eligible if 250<=dist((0,0),p['position_xz'])<=550]
            choices[i]=max(outer or eligible,key=lambda p:min(dist(p['position_xz'],q['position_xz']) for q in choices if q is not None))
    else:
        first=max(candidates,key=lambda p:p['junction_clearance_m'])
        choices=[first]
        while len(choices)<12:
            pts=[p for p in candidates if p not in choices]
            if not pts:break
            nxt=max(pts,key=lambda p:min(dist(p['position_xz'],q['position_xz']) for q in choices))
            if min(dist(nxt['position_xz'],q['position_xz']) for q in choices)<12:break
            choices.append(nxt)
    assert len(choices)>=12, f'found only {len(choices)} parking bays'
    name=['Cơm tấm Bà Hạnh','Bún bò Góc Phố','Cà phê Hẻm Nhỏ','Bánh mì Sáng','Nhà phố Bông Giấy','Chung cư Bình An','Văn phòng Mặt Trời','Hẻm Hoa Sứ','Trạm xăng','Tiệm sửa xe','Phòng trọ','Điểm xuất phát']
    for i,(n,p) in enumerate(zip(name,choices)):
        p.update({'id':i,'name':n,'kind':'pickup' if i<4 else 'dropoff' if i<8 else 'service' if i<11 else 'spawn'})
    # All 12 anchor nodes share a directed component. Verify every ordered pair.
    unreachable=0
    for p in choices:
        d=paths(adj,points,p['exit_node'])
        for q in choices:
            if q['entry_node'] not in d: unreachable+=1
    assert unreachable==0
    # Sample one or two safe shoulder sites per 96 m grid cell first, then fill
    # additional sites using max-spacing. This spreads decor across districts.
    buckets=defaultdict(list)
    for p in candidates:
        if min(dist(p['position_xz'],q['position_xz']) for q in choices)<8: continue
        x,z=p['position_xz'];buckets[math.floor(x/96),math.floor(z/96)].append(p)
    furniture=[]
    for bucket in sorted(buckets):
        for p in sorted(buckets[bucket],key=lambda p:-p['junction_clearance_m']):
            if furniture and min(dist(p['position_xz'],q['position_xz']) for q in furniture)<18:continue
            furniture.append(p)
            break
    for p in sorted(candidates,key=lambda p:-p['junction_clearance_m']):
        pos=p['position_xz']
        if min(dist(pos,q['position_xz']) for q in choices)<8:continue
        if furniture and min(dist(pos,q['position_xz']) for q in furniture)<25:continue
        furniture.append(p)
        if len(furniture)>=160:break
    return {'schema_version':1,'purpose':'offline open-world road network; fictional stops and traffic','source':{'type':'synthetic' if synthetic else 'osm_xml','attribution':'Fictional geometry' if synthetic else '© OpenStreetMap contributors','license':'ODbL','source_sha256':hashlib.sha256(path.read_bytes()).hexdigest(),'copyright_url':'https://www.openstreetmap.org/copyright','bbox_wgs84':bbox},'scale':1.0,'bounds_xz':[proj.xmin,proj.zmin,proj.xmax,proj.zmax],'node_positions_xz':points,'roads':network,'building_footprints_xz':buildings,'building_heights_m':heights,'street_furniture':furniture,'stops':choices,'stats':{'road_nodes':len(points),'strong_component_nodes':len(best),'directed_road_segments':len(network),'mutually_reachable_segments':len(keep),'buildings':len(buildings),'blocked_road_segments':blocked,'narrow_segments':sum(r['width_m']<=4 for r in network),'dead_end_nodes':sum(len(adj[n]|rev[n])==1 for n in best),'curb_candidates':len(candidates),'unreachable_pairs':unreachable}}

if __name__=='__main__':
    parser=argparse.ArgumentParser();parser.add_argument('osm',type=Path);parser.add_argument('--bbox',nargs=4,type=float,required=True);parser.add_argument('--output',type=Path,required=True);parser.add_argument('--previous',type=Path);args=parser.parse_args()
    previous=None
    if args.previous:
        raw=args.previous.read_text(encoding='utf-8')
        previous=json.loads(json.loads(raw.split('json_data = ',1)[1])) if args.previous.suffix=='.tres' else json.loads(raw)
    data=bake_graph(args.osm,tuple(args.bbox),previous)
    payload=json.dumps(data,ensure_ascii=False,separators=(',',':'))
    if args.output.suffix==".tres":
        text='[gd_resource type="Resource" load_steps=2 format=3]\n\n[ext_resource type="Script" path="res://scripts/osm_graph_resource.gd" id="1"]\n\n[resource]\nscript = ExtResource("1")\njson_data = '+json.dumps(payload,ensure_ascii=False)+'\n'
    else:
        text=payload+'\n'
    args.output.write_text(text,encoding="utf-8")
    print(data['stats'])
