"""Bake fictional road-edge finish from actual OSM GLB polygons, preserving all traffic and doors.
No source archive/mesh modifications. Shapely 2 required only for offline bake.
"""
from pathlib import Path
from collections import Counter, defaultdict
import struct, math, json, random
from shapely import make_valid, union_all
from shapely.geometry import Polygon, Point, LineString, box
from shapely.strtree import STRtree
from shapely.affinity import rotate, translate
ROOT=Path(__file__).resolve().parents[1]; ZONE=ROOT/'assets/zones/osm_city_v2'
OUT=ROOT/'data/qa160_road_details.json'
def read(name):return json.loads(json.loads((ZONE/name).read_text().split('json_data = ')[1]))
def rect(x,z,yaw,w,d):
    return translate(rotate(box(-w/2,-d/2,w/2,d/2),-yaw,use_radians=True),x,z)
def safe_poly(ring):return make_valid(Polygon(ring))
def actual_road():
    b=(ZONE/'map.glb').read_bytes();size=struct.unpack_from('<I',b,12)[0];g=json.loads(b[20:20+size]);blob=b[28+size:]
    def access(i):
        a=g['accessors'][i];v=g['bufferViews'][a['bufferView']]
        code={5126:'f',5125:'I',5123:'H',5121:'B'}[a['componentType']]
        n={'SCALAR':1,'VEC3':3}[a['type']]
        stride=v.get('byteStride',struct.calcsize('<'+code*n))
        return [struct.unpack_from('<'+code*n,blob,v.get('byteOffset',0)+a.get('byteOffset',0)+k*stride) for k in range(a['count'])]
    tris=[]
    for node in g['nodes']:
        if not node.get('name','').startswith('Roads'):continue
        tx,_,tz=node.get('translation',[0,0,0]);p=g['meshes'][node['mesh']]['primitives'][0]
        verts=access(p['attributes']['POSITION']);ids=access(p['indices'])
        for k in range(0,len(ids),3):
            points=[(verts[ids[i][0]][0]+tx,verts[ids[i][0]][2]+tz) for i in range(k,k+3)]
            poly=Polygon(points)
            if poly.area>1e-7:tris.append(poly)
    return union_all(tris)
def context():
    g=read('road_graph.tres');pop=read('city_population.tres');inf=read('real_infill.tres');d=read('district_expansion.tres');w=read('district_water.tres')
    guard=[safe_poly(p).buffer(.09) for p in g['building_footprints_xz']]
    guard += [rect(v[0],v[1],v[2],5,7).buffer(.09) for v in pop['lots']]
    guard += [rect(*v[:5]).buffer(.09) for v in inf['lots']+inf['context_lots']+d['lots']]
    guard += [safe_poly(v[0]).buffer(.09) for v in d['polygons']]
    guard += [rect(*v[:4],.28).buffer(.09) for v in inf['frontage_fences']]
    guard += [rect(*v[:4],.2).buffer(.09) for v in d['fences']+w['rails']]
    guard += [safe_poly(v).buffer(.2) for v in w['triangles']]
    guard += [Point(*v[:2]).buffer(max(.8,v[2]*.6)) for v in d['construction']]
    guard += [Point(*s['position_xz']).buffer(1.35) for s in g['street_furniture']]
    guard += [Point(*v[:2]).buffer(.46) for v in inf['street_trees']+d['trees']]
    guard += [Point(*v[:2]).buffer(.8 if v[2]>=6 else .5) for v in json.loads((ROOT/'data/qa150_greenery.json').read_text())['sites']]
    stops=[]
    for s in g['stops']:
        a,b=s['anchor_xz'],s['position_xz']
        stops += [Point(a).buffer(2.7),Point(b).buffer(3.4),LineString([a,b]).buffer(1.75)]
        if 'frontage_xz' in s:stops.append(LineString([b,s['frontage_xz']]).buffer(1.4))
    guard+=stops
    paths=[LineString([v[:2],v[2:]]).buffer(.25) for v in pop['walks']+d['walks']]
    return g,[p for p in guard if not p.is_empty],stops,paths
def strip(a,b,normal,lo,hi):
    return Polygon([(p[0]+normal[0]*o,p[1]+normal[1]*o) for p,o in [(a,lo),(b,lo),(b,hi),(a,hi)]])
def run():
    g,guard,stops,paths=context();tree=STRtree(guard);walks=STRtree(paths)
    road=actual_road()
    # Use actual exported road polygons with a 5cm seam to the raised edge.
    road_buffer=road.buffer(.05)
    roads=[x for x in getattr(road_buffer,'geoms',[road_buffer]) if not x.is_empty];rt=STRtree(roads)
    n=g['node_positions_xz'];deg=Counter();width=defaultdict(float)
    for e in g['roads']:
        for j in [e['a'],e['b']]:deg[j]+=1;width[j]=max(width[j],e['width_m'])
    bounds=box(*g['bounds_xz']).buffer(-2.4)
    patches=[];edge_rows=[];counts=Counter();meters=Counter();existing=[]
    rng=random.Random(1602027)
    for e in g['roads']:
        a,b=n[e['a']],n[e['b']];L=math.dist(a,b)
        if L<10:continue
        dx,dz=(b[0]-a[0])/L,(b[1]-a[1])/L
        half=e['width_m']*.5
        narrow=e['width_m']<=4.1
        # Leave junction hull and turning space completely untouched.
        left=max(2.2,width[e['a']]*.83+1.0) if deg[e['a']]>1 else 1.8
        right=max(2.2,width[e['b']]*.83+1.0) if deg[e['b']]>1 else 1.8
        if L-left-right<2:continue
        steps=max(1,math.ceil((L-left-right)/3.4))
        point=lambda t:(a[0]+dx*t,a[1]+dz*t)
        for side in [-1,1]:
            normal=(-dz*side,dx*side)
            accepted=[]
            for k in range(steps):
                p,q=point(left+(L-left-right)*k/steps),point(left+(L-left-right)*(k+1)/steps)
                # Broad-road footway only where actual physical space allows it.
                # Alley alternative is a low flush shallow drainage strip.
                options=[1.35,.91,.60,.34] if not narrow else [.42,.30]
                hit=None
                for depth in options:
                    shape=strip(p,q,normal,half+.065,half+.065+depth)
                    if not bounds.contains(shape):continue
                    if len(rt.query(shape,predicate='intersects')) or len(tree.query(shape,predicate='intersects')):continue
                    curb=strip(p,q,normal,half+.065,half+.065+min(depth,.38))
                    if len(walks.query(curb,predicate='intersects')):continue
                    hit=depth;break
                if hit is None:continue
                if accepted and accepted[-1][2]==hit and math.dist(accepted[-1][1],p)<.001:accepted[-1]=(accepted[-1][0],q,hit)
                else:accepted.append((p,q,hit))
            for p,q,depth in accepted:
                Ls=math.dist(p,q)
                if Ls<1.55:continue
                style=2 if narrow else (0 if depth>=.6 else 1)
                edge_rows.append([round(p[0],4),round(p[1],4),round(q[0],4),round(q[1],4),side,half,depth,style])
                counts[style]+=1;meters[style]+=Ls
        # Lane-integrated asphalt repair and flush covers with broad separation.
        # Stay within an actual road polygon, outside doorway and intersection buffers.
        for t in range(math.ceil(left)+4,math.floor(L-right)-3,16):
            if rng.random()>.56:continue
            mode=rng.choice([0,0,1,2])
            off=0.0 if mode==0 else rng.uniform(-half*.48,half*.48)
            p=point(t); x,z=p[0]-dz*off,p[1]+dx*off
            yaw=math.atan2(dx,dz)
            rx,rz=(.35,.35) if mode==0 else ((.75,.45) if mode==1 else (.95,.75))
            shape=Point(x,z).buffer(max(rx,rz)+.10)
            if not bounds.contains(shape) or not road.contains(shape) or len(tree.query(shape,predicate='intersects')):continue
            if any(math.dist((x,z),r[:2])<2.5 for r in existing):continue
            row=[round(x,4),round(z,4),round(yaw,5),mode,rx,rz]
            patches.append(row);existing.append(row)
    # Remove crossing/overlapping roadside finishes on adjacent parallel
    # roads. Prefer full paved sections, then longer uninterrupted runs.
    shapes=[]
    for row in edge_rows:
        x,z,u,v,side,half,depth,mode=row;length=math.hypot(u-x,v-z)
        shapes.append(strip((x,z),(u,v),(-(v-z)/length*side,(u-x)/length*side),half+.065,half+.065+depth))
    shape_tree=STRtree(shapes);accepted=set()
    for i in sorted(range(len(shapes)),key=lambda i:(edge_rows[i][7],-shapes[i].area,i)):
        if any(int(k) in accepted and shapes[i].intersection(shapes[int(k)]).area>.0001 for k in shape_tree.query(shapes[i],predicate='intersects')):continue
        accepted.add(i)
    edge_rows=[r for i,r in enumerate(edge_rows) if i in accepted]
    counts=Counter(r[7] for r in edge_rows);meters=Counter()
    for r in edge_rows:meters[r[7]]+=math.dist(r[:2],r[2:4])
    # Independently assert the exact rounded emitted geometry is still clear.
    for row in edge_rows:
        x,z,u,v,side,half,depth,mode=row;L=math.hypot(u-x,v-z);normal=(-(v-z)/L*side,(u-x)/L*side)
        shape=strip((x,z),(u,v),normal,half+.065,half+.065+depth)
        assert not len(rt.query(shape,predicate='intersects')) and not len(tree.query(shape,predicate='intersects')),row
    for x,z,_,mode,rx,rz in patches:
        assert road.contains(Point(x,z).buffer(max(rx,rz)+.099))
    stats={'edge_spans':len(edge_rows),'styles':dict(counts),'metres':{str(k):round(v,1) for k,v in meters.items()},'lane_details':len(patches),'lane_modes':dict(Counter(v[3] for v in patches)),'protected_stops':len(g['stops'])}
    OUT.write_text(json.dumps({'schema':1,'edges':edge_rows,'lane':patches,'stats':stats},separators=(',',':'))+'\n')
    print(stats)
if __name__=='__main__':run()
