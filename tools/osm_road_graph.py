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

def bake_graph(path,bbox,previous=None,frontage_stops=False,preserve_existing=False):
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
        for t in (sorted(set((.35,.5,.65)+tuple(i/L for i in range(5,int(L)-4,5)))) if frontage_stops else (.35,.5,.65)):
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
    names=['Cơm tấm Bà Hạnh','Bún bò Góc Phố','Cà phê Hẻm Nhỏ','Bánh mì Sáng','Nhà phố Bông Giấy','Chung cư Bình An','Văn phòng Mặt Trời','Hẻm Hoa Sứ','Trạm xăng','Tiệm sửa xe','Phòng trọ','Điểm xuất phát']
    kinds=['pickup']*4+['dropoff']*4+['service']*3+['spawn']
    if frontage_stops:
        # Each delivery bay is tied to an actual building footprint side and a
        # fictional doorway/sign. Park fully outside the asphalt and close to
        # the entrance; never place a shop or customer in an intersection.
        frontage=[]; building_ids={id(ring):idx for idx,ring in enumerate(buildings)}
        for candidate in candidates:
            anchor=candidate['anchor_xz']; old_park=candidate['position_xz']
            normal=((old_park[0]-anchor[0])/dist(old_park,anchor),(old_park[1]-anchor[1])/dist(old_park,anchor))
            for offset in (.3,1.3,2.3,3.3,4.3,5.3,6.3,7.3,8.3):
                park=(old_park[0]+normal[0]*offset,old_park[1]+normal[1]*offset)
                clear=building_clear(park)
                if not 1.45<=clear<=3.5 or not passage_clear(anchor,park): continue
                dx,dz=candidate['approach_xz']
                if any(building_clear((park[0]+dx*t,park[1]+dz*t),1.0)<.85 for t in (-1.8,0,1.8)):continue
                other=[r for r in road_index.near(park,10.) if r['id']!=candidate['road_id']]
                if any(dist(park,osm.closest(park,points[r['a']],points[r['b']])[0])<r['width_m']/2+.8 for r in other):continue
                selected=None
                for ring in building_index.near(park,4.0):
                    b_id=building_ids[id(ring)]
                    area=sum(a[0]*b[1]-b[0]*a[1] for a,b in zip(ring,ring[1:]+ring[:1]))
                    sign=1 if area>0 else -1
                    for edge_idx,(a,b) in enumerate(zip(ring,ring[1:]+ring[:1])):
                        length=dist(a,b)
                        if length<3.0:continue
                        door,t=osm.closest(park,a,b)
                        if min(t,1-t)*length<1.35:continue
                        d=dist(park,door)
                        if not 1.45<=d<=3.5:continue
                        outward=((b[1]-a[1])/length*sign,-(b[0]-a[0])/length*sign)
                        if ((park[0]-door[0])*outward[0]+(park[1]-door[1])*outward[1])/d<.93:continue
                        # Door must face the road/parking lane, not the side wall of
                        # a building behind another property. Check intervening lots.
                        if (outward[0]*normal[0]+outward[1]*normal[1])>-.65:continue
                        entrance=(door[0]+outward[0]*.15,door[1]+outward[1]*.15)
                        mid=((entrance[0]+park[0])*.5,(entrance[1]+park[1])*.5)
                        if any(id(r)!=id(ring) and min(poly_dist(p,r) for p in (entrance,mid,park))<.75 for r in building_index.near(mid,4.0)):continue
                        # The closest valid front wall (and its source side) defines
                        # exactly where the runtime draws the entrance/sign.
                        width=min(2.7,2*min(t,1-t)*length-.15)
                        if selected is None or d<selected[0]:
                            selected=(d,{'frontage_xz':door,'frontage_outward_xz':outward,'frontage_building':b_id,'frontage_edge':edge_idx,'frontage_width_m':round(width,3),'frontage_distance_m':round(d,3)})
                if selected:
                    frontage.append(dict(candidate,position_xz=park,clearance_to_building_m=round(clear,3),**selected[1]))
                    break
        if len(frontage)<36: raise ValueError(f'only {len(frontage)} door-adjacent candidates')
        # Preserve services and spawn exactly, preserve delivery IDs and move
        # each old named stop only the short distance to a validated entrance.
        references=previous['stops'] if previous is not None else choices
        occupied=[choices[i] for i in range(8,12)]
        if previous is not None:
            # Input is the immediately preceding QA map, including services.
            for i in range(8,12):
                choices[i]=min(candidates,key=lambda p:dist(p['position_xz'],references[i]['position_xz']))
            occupied=[choices[i] for i in range(8,12)]
        used_buildings=set()
        def available(p,spacing=18):
            return p['frontage_building'] not in used_buildings and all(dist(p['position_xz'],q['position_xz'])>=spacing for q in occupied)
        for i in range(8):
            eligible=[p for p in frontage if available(p,spacing=18)]
            old=references[i]['position_xz']
            selected=min(eligible,key=lambda p:dist(p['position_xz'],old))
            choices[i]=selected;occupied.append(selected);used_buildings.add(selected['frontage_building'])
        extra_pickups=['Phở Cô Mai','Cơm gà Bếp Nhỏ','Bún riêu Mây Hồng','Bánh bao Hẻm Xưa','Tiệm bánh Lá Xanh','Tạp hóa Mộc Lan','Kho hàng Bình Minh','Cà phê Góc Nắng','Quán bún Chị Sương','Tiệm trái cây Vườn Nhỏ','Kho giao hàng Hướng Đông','Bếp nhà An Nhiên']
        extra_drops=['Nhà phố Xanh Lam','Căn hộ Gió Mát','Văn phòng Mây Trắng','Nhà hẻm Ánh Dương','Tiệm may Nắng Mai','Nhà phố Lộc Vừng','Cửa hàng Hoa Giấy','Nhà vườn Bình Minh','Căn hộ An Bình','Văn phòng Sông Xanh','Nhà hẻm Tường Vy','Cửa tiệm Phố Nhỏ','Nhà phố Mười Giờ','Căn hộ Sao Mai','Tiệm sách Mộc','Nhà phố Bờ Tây']
        # Interleave types while maximizing minimum spacing, so both pickup and
        # customer sites are spread throughout the world, not isolated districts.
        extras={'pickup':[], 'dropoff':[]}
        for i in range(max(len(extra_pickups),len(extra_drops))):
            for kind,labels in [('pickup',extra_pickups),('dropoff',extra_drops)]:
                if i>=len(labels):continue
                eligible=[p for p in frontage if available(p,spacing=25)]
                if not eligible: eligible=[p for p in frontage if available(p,spacing=18)]
                selected=max(eligible,key=lambda p:min(dist(p['position_xz'],q['position_xz']) for q in occupied))
                occupied.append(selected);used_buildings.add(selected['frontage_building']);extras[kind].append(selected)
        choices+=extras['pickup']+extras['dropoff']
        names+=extra_pickups+extra_drops;kinds+=['pickup']*len(extra_pickups)+['dropoff']*len(extra_drops)
    if preserve_existing:
        if previous is None or not frontage_stops: raise ValueError("preserve_existing requires previous graph and frontage mode")
        # Never remap saved customer addresses by selecting new sample points.
        # The original QA coordinate frame is unchanged. Match the same road and
        # wall by geometry in the larger crop, then retain exact old bay/door.
        previous_roads={r['id']:r for r in previous['roads']}
        by_way=defaultdict(list)
        for r in network: by_way[r['source_way']].append(r)
        def ringkey(ring): return tuple(sorted(tuple(round(v,3) for v in p) for p in ring))
        footprint_ids={ringkey(ring):i for i,ring in enumerate(buildings)}
        preserved=[]
        for stop in previous['stops']:
            old=dict(stop)
            way=previous_roads[old['road_id']]['source_way']
            anchor=old['anchor_xz']
            possible=[r for r in by_way[way] if dist(anchor,osm.closest(anchor,points[r['a']],points[r['b']])[0])<.01]
            if not possible: raise ValueError(f"Old stop {old['id']} lost exact street anchor")
            direction=old['approach_xz']
            def same_direction(r):
                u,v=points[r['a']],points[r['b']]
                dot=(v[0]-u[0])*direction[0]+(v[1]-u[1])*direction[1]
                return (dot>0 and r['allow_ab']) or (dot<0 and r['allow_ba'])
            chosen=next((r for r in possible if same_direction(r)),None)
            if chosen is None: raise ValueError(f"Old stop {old['id']} lost legal arrival direction")
            u,v=points[chosen['a']],points[chosen['b']]
            ab=(v[0]-u[0])*direction[0]+(v[1]-u[1])*direction[1]>0
            old.update(road_id=chosen['id'],entry_node=chosen['a' if ab else 'b'],exit_node=chosen['b' if ab else 'a'])
            if 'frontage_building' in old:
                prev_ring=previous['building_footprints_xz'][old['frontage_building']]
                new_id=footprint_ids.get(ringkey(prev_ring))
                if new_id is None:raise ValueError(f"Old stop {old['id']} lost wall")
                new_ring=buildings[new_id]
                prev_edge=old['frontage_edge']
                old_pair={tuple(round(v,3) for v in prev_ring[j]) for j in (prev_edge,(prev_edge+1)%len(prev_ring))}
                new_edge=next((j for j in range(len(new_ring)) if {tuple(new_ring[j]),tuple(new_ring[(j+1)%len(new_ring)])}==old_pair),None)
                if new_edge is None:raise ValueError(f"Old stop {old['id']} lost door-facing wall")
                old.update(frontage_building=new_id,frontage_edge=new_edge)
            preserved.append(old)
        choices=preserved.copy()
        used_buildings={s['frontage_building'] for s in choices if 'frontage_building' in s}
        names=[s['name'] for s in choices];kinds=[s['kind'] for s in choices]
        outer_min=min(abs(previous['bounds_xz'][0]),abs(previous['bounds_xz'][1]))
        extra_pickups=['Hylan Coffee • Phố Mới','Lamino Coffee • Bờ Bắc','Cơm nhà Cô Thảo','Bánh mì Lúa Mới','Tạp hóa Hẻm Cây','Trà sữa Mây','Kho chuyển phát Hòa Bình','Quán bún Nhà Ngoại']
        extra_drops=['Nhà phố Tường Vi','Nhà hẻm Dừa','Văn phòng Bờ Bắc','Chung cư Hòa Phát','Cửa hàng Vườn Mây','Nhà phố Chí Hòa','Nhà hẻm Bình Yên','Văn phòng Bến Gió','Nhà phố Sân Gạch','Căn hộ Lá Mơ','Tiệm may Bên Hẻm','Nhà phố Lối Nhỏ']
        for kind,labels in [('pickup',extra_pickups),('dropoff',extra_drops)]:
            for label in labels:
                # Candidate must actually be in the new ring, away from the
                # transition edge and all existing doorways; no mid-road stops.
                eligible=[p for p in frontage if max(abs(v) for v in p['position_xz'])>outer_min+8 and p['frontage_building'] not in used_buildings and all(dist(p['position_xz'],q['position_xz'])>=18 for q in choices)]
                if not eligible: break
                selected=max(eligible,key=lambda p:min(dist(p['position_xz'],q['position_xz']) for q in choices))
                choices.append(selected);names.append(label);kinds.append(kind);used_buildings.add(selected['frontage_building'])
        if len(choices)<=len(preserved): raise ValueError("No safe expanded delivery sites found")
    for i,(n,p,kind) in enumerate(zip(names,choices,kinds)):
        p.update({'id':i,'name':n,'kind':kind})
    # All anchor nodes share a directed component. Verify every ordered pair.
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
        if preserve_existing and max(abs(v) for v in p['position_xz'])<=outer_min+2:continue
        x,z=p['position_xz'];buckets[math.floor(x/96),math.floor(z/96)].append(p)
    furniture=[]
    if preserve_existing:
        # Furniture references are visual-only but preserve coordinates (existing
        # infill was checked against those shoulder sites).
        for p in previous['street_furniture']:
            oldroad=previous_roads[p['road_id']]
            matches=[r for r in by_way[oldroad['source_way']] if dist(p['anchor_xz'],osm.closest(p['anchor_xz'],points[r['a']],points[r['b']])[0])<.01]
            if not matches: continue
            r=matches[0]
            furniture.append(dict(p,road_id=r['id'],entry_node=r['a'],exit_node=r['b']))
    for bucket in sorted(buckets):
        if preserve_existing and len(furniture)>=210:break
        for p in sorted(buckets[bucket],key=lambda p:-p['junction_clearance_m']):
            if furniture and min(dist(p['position_xz'],q['position_xz']) for q in furniture)<18:continue
            furniture.append(p)
            break
    for p in sorted(candidates,key=lambda p:-p['junction_clearance_m']):
        pos=p['position_xz']
        if preserve_existing and (len(furniture)>=210 or max(abs(v) for v in pos)<=outer_min+2):continue
        if min(dist(pos,q['position_xz']) for q in choices)<8:continue
        if furniture and min(dist(pos,q['position_xz']) for q in furniture)<25:continue
        furniture.append(p)
        if len(furniture)>=160:break
    return {'schema_version':1,'purpose':'offline open-world road network; fictional stops and traffic','source':{'type':'synthetic' if synthetic else 'osm_xml','attribution':'Fictional geometry' if synthetic else '© OpenStreetMap contributors','license':'ODbL','source_sha256':hashlib.sha256(path.read_bytes()).hexdigest(),'copyright_url':'https://www.openstreetmap.org/copyright','bbox_wgs84':bbox},'scale':1.0,'bounds_xz':[proj.xmin,proj.zmin,proj.xmax,proj.zmax],'node_positions_xz':points,'roads':network,'building_footprints_xz':buildings,'building_heights_m':heights,'street_furniture':furniture,'stops':choices,'stats':{'road_nodes':len(points),'strong_component_nodes':len(best),'directed_road_segments':len(network),'mutually_reachable_segments':len(keep),'buildings':len(buildings),'blocked_road_segments':blocked,'narrow_segments':sum(r['width_m']<=4 for r in network),'dead_end_nodes':sum(len(adj[n]|rev[n])==1 for n in best),'curb_candidates':len(candidates),'pickup_stops':sum(p['kind']=='pickup' for p in choices),'dropoff_stops':sum(p['kind']=='dropoff' for p in choices),'unreachable_pairs':unreachable}}

if __name__=='__main__':
    parser=argparse.ArgumentParser();parser.add_argument('osm',type=Path);parser.add_argument('--bbox',nargs=4,type=float,required=True);parser.add_argument('--output',type=Path,required=True);parser.add_argument('--previous',type=Path);parser.add_argument('--frontage-stops',action='store_true');parser.add_argument('--preserve-existing',action='store_true');args=parser.parse_args()
    previous=None
    if args.previous:
        raw=args.previous.read_text(encoding='utf-8')
        previous=json.loads(json.loads(raw.split('json_data = ',1)[1])) if args.previous.suffix=='.tres' else json.loads(raw)
    data=bake_graph(args.osm,tuple(args.bbox),previous,args.frontage_stops,args.preserve_existing)
    payload=json.dumps(data,ensure_ascii=False,separators=(',',':'))
    if args.output.suffix==".tres":
        text='[gd_resource type="Resource" load_steps=2 format=3]\n\n[ext_resource type="Script" path="res://scripts/osm_graph_resource.gd" id="1"]\n\n[resource]\nscript = ExtResource("1")\njson_data = '+json.dumps(payload,ensure_ascii=False)+'\n'
    else:
        text=payload+'\n'
    args.output.write_text(text,encoding="utf-8")
    print(data['stats'])
