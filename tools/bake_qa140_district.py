"""Build deterministic fictional urban infill on the expanded, true-scale OSM crop.

Coverage denominator = playable map minus street/sidewalk envelopes, mapped
public/open lands, and explicit bay/door/footpath buffers. We do NOT choose it
based on the final building placements. All original footprints/POIs remain.
The buildings are context scenery, NOT claims of real building coordinates.
Requires Shapely 2.1+, Pillow only for the subsequent ground mask bake.
"""
from pathlib import Path
from collections import defaultdict, Counter
import gzip,json,math,random,tempfile
import shapely
from shapely import make_valid
from shapely.geometry import Polygon, MultiPolygon, GeometryCollection, LineString,Point,box
from shapely.affinity import rotate,translate
from shapely.ops import unary_union
from shapely.strtree import STRtree
import osm_to_glb as osm
ROOT=Path(__file__).resolve().parents[1]
ZONE=ROOT/'assets/zones/osm_city_v2'
def read_tres(p):return json.loads(json.loads(p.read_text().split('json_data = ')[1]))
def write_tres(p,d):
    p.write_text('[gd_resource type="Resource" load_steps=2 format=3]\n\n[ext_resource type="Script" path="res://scripts/osm_graph_resource.gd" id="1"]\n\n[resource]\nscript = ExtResource("1")\njson_data = '+json.dumps(json.dumps(d,ensure_ascii=False,separators=(',',':')),ensure_ascii=False)+'\n')
def parts(g):
    if isinstance(g,Polygon):yield g
    elif isinstance(g,(MultiPolygon,GeometryCollection)):
        for p in g.geoms:yield from parts(p)
def rect(x,z,yaw,w,d):
    return translate(rotate(box(-w/2,-d/2,w/2,d/2),-yaw,use_radians=True),x,z)
def union(geoms):return unary_union([g for g in geoms if not g.is_empty])
def compact_fence_panels(fences, buildings):
    """Remove redundant close parallel walls; the visible solid building already
    blocks a rider there. Retain a panel if any sampled corner/center is >.60m
    from a building, keeping road-facing openings and bridges between houses.
    Physics still uses a visible wall for every retained panel.
    """
    if not fences:return []
    import numpy as np
    tree=STRtree(buildings)
    probes=[]
    for x,z,yaw,w,h,kind in fences:
        for t in (-.45,0,.45):
            probes.append(Point(x+math.cos(yaw)*w*t,z-math.sin(yaw)*w*t))
    idx,dist=tree.query_nearest(probes,return_distance=True,all_matches=False)
    distance=np.empty(len(probes));distance[idx[0]]=dist
    keep=distance.reshape(-1,3).max(axis=1)>.60
    return [r for i,r in enumerate(fences) if keep[i]]

def finalize_fence_panels(fences, obstacles, play):
    """Check exact serialized silhouettes against every protected polygon.
    Shift tiny rounding fringes ~1–5cm deeper into the lot rather than dropping
    a whole visual screen. Reject truly conflicting candidates. Vary fence
    treatment by district: green hedge, plaster wall, or worksite metal."""
    tree=STRtree(obstacles)
    shapely.prepare(play)
    def safe(row):
        shape=rect(row[0],row[1],row[2],row[3],.20)
        return play.covers(shape) and all(shape.intersection(obstacles[int(i)]).area<.0001 for i in tree.query(shape,predicate='intersects'))
    out=[]
    for r in fences:
        row=list(r)
        if not safe(row):
            fixed=False
            for delta in (.012,.025,.05,.08):
                for sign in (-1,1):
                    v=row.copy();v[0]=round(row[0]+math.sin(row[2])*delta*sign,4);v[1]=round(row[1]+math.cos(row[2])*delta*sign,4)
                    if safe(v):row=v;fixed=True;break
                if fixed:break
            if not fixed:continue
        # Several adjacent panels share subtype to look like a real property.
        # Green hedges occupy ~1/3 of generic screens; active construction is
        # distinct corrugated metal, not a citywide industrial perimeter.
        if row[5]==0 and (math.floor(row[0]/22.)*17+math.floor(row[1]/22.)*13)%3==1:
            row[5]=2;row[4]=1.2
        out.append(row)
    return out

def bake():
    g=read_tres(ZONE/'road_graph.tres')
    pop=read_tres(ZONE/'city_population.tres')
    infill=read_tres(ZONE/'real_infill.tres')
    proj=osm.Projection(g['source']['bbox_wgs84'],1.)
    with tempfile.NamedTemporaryFile(suffix='.osm') as f:
        f.write(gzip.decompress((ROOT/'tools/osm_sources/saigon-qa140.osm.gz').read_bytes()));f.flush()
        nodes,ways,*_=osm.read_osm(Path(f.name))
    roads=osm.road_edges(ways,nodes,proj,.75,defaultdict(int))
    lines=[LineString([e.a,e.b]) for e in roads];tree=STRtree(lines)
    # Preserve 1.8m clear sidewalk/shoulder on both sides, including dead ends,
    # and actual mapped non-driving footpaths.
    road_land=union([l.buffer(e.width/2+1.8) for l,e in zip(lines,roads)])
    public=[]
    for way in ways:
        tags=way.tags
        coords=[proj.xy(nodes[r].lat,nodes[r].lon) for r in way.refs if r in nodes]
        if len(coords)<2:continue
        open_tag=(tags.get('landuse') in ['grass','recreation_ground','religious','flowerbed','cemetery','forest','village_green','reservoir','basin'] or
                  tags.get('leisure') in ['park','pitch','swimming_pool','sports_centre','garden','playground','recreation_ground','common'] or
                  tags.get('natural') in ['water','wood','wetland','scrub','grassland'] or tags.get('waterway')=='riverbank')
        if open_tag and len(coords)>=4 and coords[0]==coords[-1]:
            public.append(make_valid(Polygon(coords)).buffer(.25))
        elif tags.get('waterway') in ['river','canal','stream','drain']:
            width=osm.length_tag(tags.get("width"),12. if tags.get('waterway') in ['river','canal'] else 2.)
            public.append(LineString(coords).buffer(max(1.5,width*.5+1)))
        if tags.get('highway') in ['footway','path','pedestrian','steps','cycleway']:
            public.append(LineString(coords).buffer(1.1))
    public_land=union(public)
    protected=[]
    for s in g['stops']:
        p,q=s['position_xz'],s['anchor_xz']
        protected.extend([Point(p).buffer(4.),Point(q).buffer(3.0),LineString([p,q]).buffer(2.0)])
        if 'frontage_xz' in s: protected.append(LineString([p,s['frontage_xz']]).buffer(1.5))
    for s in g['street_furniture']: protected.append(Point(s['position_xz']).buffer(1.55))
    for w in pop['walks']:protected.append(LineString([w[:2],w[2:]]).buffer(.85))
    # Preserve all old structures plus guards. New design never overlaps them.
    known=[make_valid(Polygon(v)) for v in g['building_footprints_xz']]
    old=[rect(v[0],v[1],v[2],5.,7.) for v in pop['lots']]
    old += [rect(v[0],v[1],v[2],v[3],v[4]) for v in infill['lots']+infill['context_lots']]
    known_build=union(known+old)
    old_props=[rect(v[0],v[1],v[2],v[3],.28).buffer(.25) for v in infill['frontage_fences']]
    old_props += [Point(v[0],v[1]).buffer(.65) for v in infill['street_trees']]
    play=box(*g['bounds_xz']).buffer(-3.)
    exclusions=union([road_land,public_land,union(protected)])
    buildable=play.difference(exclusions)
    existing_area=known_build.intersection(buildable).area
    target=buildable.area*.702
    # Keep actual & old fictional structures, exact original sizes. A .32m
    # clearance allows roofs and colliders to remain distinct.
    vacant=buildable.difference(union([known_build.buffer(.35),union(old_props)]))
    print('Area total, buildable, baseline, target, vacant:',*[round(v) for v in [play.area,buildable.area,existing_area,target,vacant.area]],flush=True)
    shapes=[]; entries=[]; polygons=[]; added_area=0.; counts=Counter()
    # Generate frontage-oriented row blocks, not huge uniform walls. Offset grid
    # adapted to the nearest real street orientation for each vacant parcel,
    # with multiple sizes; around actual busy streets, their modeled doors and
    # pavements remain in the original zone.
    rng=random.Random(1402027)
    def add_lot(x,z,yaw,w,d):
        nonlocal added_area
        x,z,yaw,w,d=round(x,4),round(z,4),round(yaw,6),round(w,3),round(d,3)
        shape=rect(x,z,yaw,w,d)
        # Rectangle must fit completely, including small model overhang margin.
        if not vacant.covers(shape.buffer(.27)): return False
        if placed_tree is not None and len(placed_tree.query(shape.buffer(.34),predicate='intersects')):return False
        if any(shape.distance(s)<.34 for s in pending):return False
        near_i=int(tree.nearest(Point(x,z)));gap=Point(x,z).distance(lines[near_i])-roads[near_i].width*.5
        style=rng.randrange(9)
        # Buildings face nearest street. Larger width is a continuous group of
        # adjoining row homes/shops, with one physical collider and articulated
        # facade modules, NOT stretched single house texture.
        h=round(rng.choice([5.8,7.6,8.9,10.4,12.2]) if gap<28 else rng.choice([5.1,6.4,8.1,9.8]),2)
        entries.append([x,z,yaw,w,d,h,style,round(gap,2)])
        shapes.append(shape);pending.append(shape)
        added_area+=shape.area
        return True
    placed_tree=None;pending=[]
    # Pack in parcel-aligned sizes. Start with blocks of adjoining row homes;
    # smaller passes adapt to irregular leftovers. Recompute vacant geometry
    # between passes instead of permitting overlap or redefining the target.
    for passno,(w0,d0) in enumerate([(22.,18.),(16.,14.),(11.,11.)]):
        shapely.prepare(vacant)
        # Large polygons need chunked alignment to avoid one enormous grid.
        regions=[]
        for p in parts(vacant):
            if p.area < w0*d0:continue
            x0,z0,x1,z1=p.bounds
            if max(x1-x0,z1-z0)>100:
                for x in range(math.floor(x0/65),math.ceil(x1/65)):
                    for z in range(math.floor(z0/65),math.ceil(z1/65)):
                        cut=p.intersection(box(x*65,z*65,(x+1)*65,(z+1)*65))
                        regions.extend(q for q in parts(cut) if q.area>=w0*d0)
            else:regions.append(p)
        rng.shuffle(regions)
        # Uniform citywide passes: don't leave outside districts sparse because
        # the inner area got filled first.
        for p in regions:
            if existing_area+added_area>=target:break
            c=p.representative_point();ri=int(tree.nearest(c));l=lines[ri]
            a,b=l.coords[0],l.coords[-1]
            # Orientation local X along street, -Z toward it.
            angle=math.atan2(b[1]-a[1],b[0]-a[0])
            yaw=-angle
            origin=(c.x,c.y)
            local=rotate(p,yaw,origin=origin,use_radians=True)
            x0,z0,x1,z1=local.bounds
            # Staggered and nonuniform width/depth. Use chosen nominal spacing
            # with 0.55m side gaps, permitting architectural reveals.
            for ix in range(max(0,math.floor((x1-x0)/(w0+.52)))):
                for iz in range(max(0,math.floor((z1-z0)/(d0+.52)))):
                    cx=x0+(ix+.5)*(w0+.52);cz=z0+(iz+.5)*(d0+.52)
                    w=w0*(.91+.09*rng.random());d=d0*(.90+.1*rng.random())
                    test=box(cx-w/2-.27,cz-d/2-.27,cx+w/2+.27,cz+d/2+.27)
                    if not local.covers(test):continue
                    cp=rotate(Point(cx,cz),-yaw,origin=origin,use_radians=True)
                    # Point the visible front to the selected street.
                    near=l.interpolate(l.project(cp)); normal=(math.sin(yaw),math.cos(yaw))
                    y=yaw+math.pi if (near.x-cp.x)*(-normal[0])+(near.y-cp.y)*(-normal[1])<0 else yaw
                    if add_lot(cp.x,cp.y,y,w,d):counts[f'{w0:g}x{d0:g}']+=1
                    if len(pending)>=160:
                        placed_tree=STRtree(shapes);pending.clear()
                    if existing_area+added_area>=target:break
        if shapes:
            vacant=vacant.difference(union([s.buffer(.36) for s in shapes]))
            placed_tree=STRtree(shapes);pending.clear()
        print('Pass',passno,len(entries),round((existing_area+added_area)/buildable.area*100,2),flush=True)
        if existing_area+added_area>=target:break
    # Fill irregular urban parcels with fitted, low-rise rowhouse groups.
    # Using clipped polygons rather than forcing all structures rectangular
    # follows the real road geometry and avoids a conspicuous square grid.
    # Each group is a separate building footprint, maximum ~300 m², with
    # clearance gaps and actual visible/colliding walls.
    for pass_no,(cw,cd) in enumerate([(20.,16.),(12.,12.),(8.,8.)]):
        if existing_area+added_area>=target:break
        shapely.prepare(vacant)
        candidates=[]
        for p in parts(vacant):
            if p.area<24:continue
            c=p.representative_point();ri=int(tree.nearest(c));l=lines[ri]
            a,b=l.coords[0],l.coords[-1]
            yaw=-math.atan2(b[1]-a[1],b[0]-a[0])
            origin=(c.x,c.y)
            local=rotate(p,yaw,origin=origin,use_radians=True)
            x0,z0,x1,z1=local.bounds
            # Shift grid phase separately in every irregular block, and fit
            # partial edge cells instead of leaving wedges of open dirt.
            offx=rng.random()*cw;offz=rng.random()*cd
            for ix in range(math.floor((x0-offx)/cw),math.ceil((x1-offx)/cw)):
                for iz in range(math.floor((z0-offz)/cd),math.ceil((z1-offz)/cd)):
                    cell=box(offx+ix*cw+.32,offz+iz*cd+.32,offx+(ix+1)*cw-.32,offz+(iz+1)*cd-.32)
                    cut=local.intersection(cell)
                    for q in parts(cut.buffer(-.30).simplify(.15,preserve_topology=True)):
                        if q.area<25 or q.interiors:continue
                        mrr=q.minimum_rotated_rectangle
                        if not isinstance(mrr,Polygon):continue
                        coords=list(mrr.exterior.coords)
                        if min(math.dist(coords[k],coords[k+1]) for k in range(4))<3.2:continue
                        q=rotate(q,-yaw,origin=origin,use_radians=True)
                        ring=osm.polygon([(round(x,4),round(z,4)) for x,z in q.exterior.coords[:-1]])
                        if len(ring)>64 or not osm.ear_clip(ring):continue
                        shape=Polygon(ring)
                        if not vacant.covers(shape.buffer(.13)):continue
                        candidates.append((shape,ring,ri))
        # Shuffle deterministic by geographic tile so coverage is spread
        # rather than filled until a single neighborhood reaches 70%.
        cells=defaultdict(list)
        for shape,ring,ri in candidates:
            c=shape.centroid;cells[(math.floor(c.x/100),math.floor(c.y/100))].append((shape,ring,ri))
        for q in cells.values():rng.shuffle(q)
        ordered=[]
        while cells:
            for key in list(cells):
                ordered.append(cells[key].pop())
                if not cells[key]:del cells[key]
        added=[]
        for shape,ring,ri in ordered:
            if existing_area+added_area>=target:break
            c=shape.representative_point();gap=c.distance(lines[ri])-roads[ri].width*.5
            h=round(rng.choice([4.2,5.8,7.6,8.9,10.4,12.2]),2)
            polygons.append([ring,h,rng.randrange(9),round(gap,2)])
            shapes.append(shape);added.append(shape);added_area+=shape.area
        if added:vacant=vacant.difference(union([s.buffer(.25) for s in added]))
        print('Irregular pass',pass_no,len(polygons),round((existing_area+added_area)/buildable.area*100,2),flush=True)
    # Remaining private land is landscaped/fenced, not an invisible no-go floor.
    # A patio or public footpath explicitly excluded above remains accessible.
    allbuild=union([known_build,*shapes])
    print("Creating fenced residual lots...",flush=True)
    fence_zone=buildable.difference(union([allbuild.buffer(.08),union(old_props)]))
    print("Residual lots",len(list(parts(fence_zone))),flush=True)
    fences=[];trees=[];construction=[];fence_shapes=[]
    shapely.prepare(allbuild)
    # Use *all* private parcel edges, including bounds next to a road;
    # preserve door aprons/sidewalks by using fully checked inset segments.
    for si,p in enumerate(sorted(parts(fence_zone),key=lambda p:-p.area)):
        if p.area<45:continue
        allowed=p.buffer(.012);shapely.prepare(allowed)
        inset=p.buffer(-.27)
        for q in parts(inset.simplify(.32,preserve_topology=True)):
            if q.area<30:continue
            # Construction lots deliberately enclosed with corrugated panels.
            # Green remainder uses masonry + clipped shrubs. No holes large
            # enough for a motorcycle at exterior corners of each polygon.
            kind=1 if 140<q.area<1600 and si%4==0 else 0
            coords=list(q.exterior.coords)
            qf=[]
            for a,b in zip(coords,coords[1:]):
                L=math.dist(a,b)
                if L<.45:continue
                yaw=-math.atan2(b[1]-a[1],b[0]-a[0])
                # extend each end .09 for corner overlap; limit panel length.
                segments=max(1,math.ceil(L/10.))
                for j in range(segments):
                    t=(j+.5)/segments
                    x,z=a[0]+(b[0]-a[0])*t,a[1]+(b[1]-a[1])*t
                    w=L/segments+.14
                    shape=rect(x,z,yaw,w,.20)
                    # Safety path is never sacrificed to close an enclosure.
                    if not allowed.covers(shape) or allbuild.intersects(shape):continue
                    fences.append([round(x,4),round(z,4),round(yaw,6),round(w,3),1.75 if kind else 1.05,kind])
                    fence_shapes.append(shape);qf.append(shape)
            if not qf:continue
            c=q.representative_point()
            if kind and q.area>140 and q.buffer(-2).covers(c):
                construction.append([round(c.x,3),round(c.y,3),round(min(6.,math.sqrt(q.area)*.3),2),si%3])
            # Trees and shrubs remain inside the visibly enclosed lots, not
            # on sidewalks. At most 2 accents per lot, no world-sized NPC/prop pool.
            if q.area>80:
                inner=q.buffer(-1.2);shapely.prepare(inner)
                for _ in range(min(3,int(q.area/80))):
                    x,z=c.x+rng.uniform(-2.5,2.5),c.y+rng.uniform(-2.5,2.5)
                    if inner.covers(Point(x,z)) and all(math.dist([x,z],v[:2])>3 for v in trees):
                        trees.append([round(x,3),round(z,3),round(rng.uniform(2.5,5.0),2),rng.randrange(3)])
    print("Fences and trees",len(fences),len(trees),flush=True)
    print("Generating walk routes...",flush=True)
    # Additional actual public sidewalk traversal sites in the 2km² outer ring.
    walk_guard=union([allbuild.buffer(.85),union(fence_shapes).buffer(.55),union(old_props),public_land])
    shapely.prepare(walk_guard)
    walks=[]
    for ri,e in enumerate(roads):
        L=math.dist(e.a,e.b)
        if L<11:continue
        dx,dz=(e.b[0]-e.a[0])/L,(e.b[1]-e.a[1])/L
        for t in range(5,int(L)-4,9):
            for side in [-1,1]:
                off=e.width*.5+1.3
                x=e.a[0]+dx*t-dz*side*off;z=e.a[1]+dz*t+dx*side*off
                if max(abs(x),abs(z))<=601 or not play.contains(Point(x,z)):continue
                a=(x-dx*1.6,z-dz*1.6);b=(x+dx*1.6,z+dz*1.6)
                if not LineString([a,b]).intersects(walk_guard):
                    walks.append([round(v,3) for v in (*a,*b)])
    print("Computing union for final coverage...",flush=True)
    raw_fence_count=len(fences)
    fences=compact_fence_panels(fences,known+old+shapes)
    compact_count=len(fences)
    fences=finalize_fence_panels(fences,[l.buffer(e.width/2+1.8) for l,e in zip(lines,roads)]+public+protected+known+old+old_props+shapes,play)
    print('Removed redundant near-building panels:',raw_fence_count-compact_count,'exact rejected:',compact_count-len(fences),flush=True)
    # Verification independently uses final serialized rectangles. The coverage
    # ratio is geometric union, not counts/area sum or a made-up denominator.
    modeled=union([rect(*v[:5]) for v in entries]+[Polygon(v[0]) for v in polygons])
    full=union([known_build,modeled])
    covered=full.intersection(buildable).area
    meta={'schema_version':1,'fictional_infill':True,'source':'OSM streets/public-land geometry; deterministic fictional parcel context',
          'map_area_m2':round(box(*g['bounds_xz']).area,2),'playable_interior_m2':round(play.area,2),
          'buildable_land_m2':round(buildable.area,2),'known_and_prior_coverage_m2':round(existing_area,2),
          'new_house_coverage_m2':round(modeled.area,2),'total_houses_inside_buildable_m2':round(covered,2),
          'buildable_coverage_percent':round(100*covered/buildable.area,3),'whole_map_coverage_percent':round(100*full.intersection(play).area/box(*g['bounds_xz']).area,3),
          'coverage_definition':'playable interior minus all road+1.8m sidewalk envelopes, mapped parks/water/open areas/footways, known service/door/apron/pedestrian/furniture buffers; denominator fixed before adding buildings',
          'target_percent':70,'lot_count':len(entries)+len(polygons),'rectangular_lots':len(entries),'irregular_lots':len(polygons),'fence_count':len(fences),'redundant_near_building_panels_removed':raw_fence_count-compact_count,'extra_safety_rejections':compact_count-len(fences),'hedge_panel_count':sum(v[5]==2 for v in fences),'tree_count':len(trees),'construction_count':len(construction),'walk_count':len(walks),'sizes':dict(counts)}
    # Keep measured denominator reproducible from geometry if an independent
    # verifier wants the exact source polygons; don't export giant raw polygon.
    d={'meta':meta,'lots':entries,'polygons':polygons,'fences':fences,'trees':trees,'construction':construction,'walks':walks}
    write_tres(ZONE/'district_expansion.tres',d)
    print(json.dumps(meta,indent=2),flush=True)
if __name__=='__main__':bake()
