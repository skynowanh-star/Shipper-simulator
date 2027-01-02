"""Select actual road-facing wall spans for visual clipping of existing GLB
facades. This is decoration only, preserving every checked district footprint,
door, road, footpath and parcel barrier. No original asset is altered.
Requires Shapely 2.1+ for one offline bake; runtime reads compact JSON.
"""
from pathlib import Path
import math,json,hashlib
from collections import Counter,defaultdict
from shapely import make_valid
from shapely.geometry import Polygon,Point,LineString,box
from shapely.affinity import rotate,translate
from shapely.strtree import STRtree
from shapely.geometry.polygon import orient
ROOT=Path(__file__).resolve().parents[1]
ZONE=ROOT/'assets/zones/osm_city_v2'
OUT=ROOT/'data/qa160_frontage_layers.json'
def read(p): return json.loads(json.loads((ZONE/p).read_text().split('json_data = ')[1]))
def rect(x,z,yaw,w,d):
    return translate(rotate(box(-w/2,-d/2,w/2,d/2),-yaw,use_radians=True),x,z)
def polygon(x):
    p=make_valid(Polygon(x))
    if p.geom_type!='Polygon':return None
    return orient(p,1.0)
def make_strip(p,across,out,w,depth):
    return Polygon([(p[0]+i*across[0]*w/2+j*out[0]*depth,p[1]+i*across[1]*w/2+j*out[1]*depth) for i,j in [(-1,.001),(1,.001),(1,1.),(-1,1.)]])
def build():
    g=read('road_graph.tres');d=read('district_expansion.tres');p=read('city_population.tres');q=read('real_infill.tres')
    n=g['node_positions_xz']
    roads=[LineString([n[r['a']],n[r['b']]]) for r in g['roads']]
    road_tree=STRtree(roads)
    road_clear=[line.buffer(float(r['width_m'])/2+1.05) for line,r in zip(roads,g['roads'])]
    safe_roads=STRtree(road_clear)
    buildings=[]; info=[]
    for j,(x,z,yaw,w,dep,h,s,gap) in enumerate(d['lots']):
        buildings.append(orient(rect(x,z,yaw,w,dep),1.0));info.append((h,s,gap,j))
    for j,(ring,h,s,gap) in enumerate(d['polygons']):
        poly=polygon(ring)
        if poly is None:continue
        buildings.append(poly);info.append((h,s,gap,j+len(d['lots'])))
    obstacles=buildings.copy()
    obstacles += [poly for ring in g['building_footprints_xz'] if (poly:=polygon(ring)) is not None]
    obstacles += [rect(x,z,y,5,7) for x,z,y,_ in p['lots']]
    obstacles += [rect(row[0],row[1],row[2],row[3],row[4]) for row in q['lots']+q['context_lots']]
    obstacles += [rect(row[0],row[1],row[2],row[3],.23) for row in d['fences']]
    obstacles += [rect(row[0],row[1],row[2],row[3],.28) for row in q['frontage_fences']]
    # Protect existing vegetation, footwear corridors & all delivery approaches.
    obstacles += [Point(row[0],row[1]).buffer(.30) for row in d['trees']+q['street_trees']]
    obstacles += [LineString([row[:2],row[2:4]]).buffer(.40) for row in d['walks']+p['walks']]
    obstacles += [Point(s['position_xz']).buffer(1.30) for s in g['street_furniture']]
    for stop in g['stops']:
        a=stop['anchor_xz'];b=stop['position_xz']
        obstacles += [Point(a).buffer(2.4),Point(b).buffer(3.2),LineString([a,b]).buffer(1.55)]
        if 'frontage_xz' in stop:obstacles += [LineString([b,stop['frontage_xz']]).buffer(1.3)]
    if (ZONE/'district_water.tres').exists():
        water=read('district_water.tres')
        obstacles += [p for t in water['triangles'] if (p:=polygon(t)) is not None]
    obstacle_tree=STRtree(obstacles)
    candidates=[]
    for bid,(shape,(height,style,gap,seed)) in enumerate(zip(buildings,info)):
        if gap>37:continue
        coords=list(shape.exterior.coords)
        for j,(a,b) in enumerate(zip(coords,coords[1:])):
            dx,dz=b[0]-a[0],b[1]-a[1];L=math.hypot(dx,dz)
            if L<3.25:continue
            across=(dx/L,dz/L);out=(across[1],-across[0])
            center=((a[0]+b[0])/2,(a[1]+b[1])/2)
            pt=Point(center);ri=int(road_tree.nearest(pt));r=roads[ri]
            anchor=r.interpolate(r.project(pt));vx,vz=anchor.x-center[0],anchor.y-center[1]
            dist=math.hypot(vx,vz);width=float(g['roads'][ri]['width_m'])
            if dist<width/2+1.45 or dist>15.8 or (vx*out[0]+vz*out[1])/max(.01,dist)<.68:continue
            # Same wall becomes a series of narrow independent tube-house
            # fronts, not a giant stretched single house.
            modules=max(1,min(5,round((L-.16)/4.7)))
            slot=(L-.10)/modules
            if slot<2.65:continue
            rows=[]
            for k in range(modules):
                offset=(k+.5)*slot+.05
                c=(a[0]+across[0]*offset,a[1]+across[1]*offset)
                w=slot-.10
                # Head-height features max 0.66m; ground max 0.225m.
                strip=make_strip(c,across,out,w+.02,.69)
                if len(safe_roads.query(strip,predicate='intersects')):continue
                blocked=False
                for oid in obstacle_tree.query(strip,predicate='intersects'):
                    if int(oid)==bid:
                        if strip.intersection(obstacles[int(oid)]).area>.002:blocked=True;break
                        continue
                    if strip.intersection(obstacles[int(oid)]).area>.0001:blocked=True;break
                if blocked:continue
                cyaw=math.atan2(-out[0],-out[1])
                cseed=(seed*103+j*29+k*61+style*997)%100000
                commercial=(width>=5.5 and cseed%4==0)
                # Existing Antigravity V2 actual GLBs; height bands keep
                # storefront ground floors full-size instead of squashing them.
                if height<6.65:
                    names=['bldg_shop_comtam','bldg_shop_motorbike_repair','bld_banh_mi_shop_08'] if commercial else ['bld_alley_house_15','bld_alley_house_15','bldg_shop_comtam']
                elif height<8.2:
                    names=['bldg_shop_comtam','bldg_shop_motorbike_repair','bldg_shop_convenience_24h','bld_grocery_taphoa_11','bld_cafe_vintage_09'] if commercial else ['bld_alley_house_15','bld_shophouse_old_colonial_01','bldg_tubehouse_mint_3f']
                elif height<10.25:
                    names=['bldg_shop_convenience_24h','bldg_tubehouse_mint_3f','bldg_shop_milktea','bldg_tubehouse_colonial_3f'] if commercial else ['bldg_tubehouse_mint_3f','bldg_tubehouse_colonial_3f','bld_shophouse_old_colonial_01','bld_alley_house_15']
                else:
                    names=['bldg_shop_pho','bldg_shop_cafe','bldg_tubehouse_colonial_3f','bldg_tubehouse_mint_3f'] if commercial else ['bldg_tubehouse_colonial_3f','bldg_tubehouse_mint_3f','bldg_tubehouse_old_4f','bldg_tubehouse_modern_4f']
                name=names[cseed%len(names)]
                row=[round(c[0],4),round(c[1],4),round(cyaw,6),round(w,3),round(height,2),name,cseed,seed,j]
                rows.append((row,c,strip))
            if rows:
                # Prioritize nearer faces on major road and entire continuous
                # sequence of adjoining fronts rather than scattering one-off props.
                pri=dist-width*.23
                candidates.append((pri,seed,j,rows))
    cells=Counter();rows=[];picked=[]
    for _,seed,j,group in sorted(candidates):
        for row,c,strip in group:
            tile=(math.floor(c[0]/110),math.floor(c[1]/110))
            if cells[tile]>=35:continue
            if len(rows)>=2500:break
            # Adjacent strips touch only through tiny reserved gap.
            cells[tile]+=1;rows.append(row);picked.append(strip)
    # No two new visual facade strips overlap beyond numerical tolerances.
    candidate_tree=STRtree(picked)
    disallowed=set()
    for i,strip in enumerate(picked):
        if i in disallowed:continue
        for other in candidate_tree.query(strip,predicate='intersects'):
            other=int(other)
            if other<=i or other in disallowed:continue
            if strip.intersection(picked[other]).area>.002:disallowed.add(other)
    if disallowed:
        rows=[row for i,row in enumerate(rows) if i not in disallowed]
    model_names=sorted({r[5] for r in rows})
    for row in rows:row[5]=model_names.index(row[5])
    # Numerical safety after serialized rounding; preserve original placement only.
    for r in rows:
        x,z,y,w,h,model,seed,src,j=r
        across=(math.cos(y),-math.sin(y));out=(-math.sin(y),-math.cos(y))
        s=make_strip((x,z),across,out,w+.015,.685)
        if len(safe_roads.query(s,predicate='intersects')):raise ValueError('Serialized unsafe road')
        # Shallow 0.7m outer strips do not enter adjacent lots/foot corridors.
        for oid in obstacle_tree.query(s,predicate='intersects'):
            i=int(oid)
            if i<len(info) and info[i][3]==src:
                if s.intersection(obstacles[i]).area<=.003:continue
            if s.intersection(obstacles[i]).area>.0005:raise ValueError(f'Serialized obstacle {src=} {j=} {i=}')
    by_model=Counter(model_names[r[5]] for r in rows)
    # Schema: centreX,Z, yaw (local -Z outward), width, wallH, modelIndex,
    # stable seed, source district lot id, source wall edge id.
    data={'schema':1,'max_outer_depth_m':.69,'source_sha256':hashlib.sha256((ZONE/'district_expansion.tres').read_bytes()).hexdigest(),'models':model_names,'rows':rows}
    temp=OUT.with_suffix('.tmp');temp.write_text(json.dumps(data,separators=(',',':'))+'\n');temp.replace(OUT)
    print('QA160 street frontages:',len(rows),'in',len(cells),'tiles','max tile',max(cells.values(),default=0),'bytes',OUT.stat().st_size)
    print('models',dict(by_model))
    for stop in [11,12,16,24,40,57]:
        c=g['stops'][stop]['position_xz']; print('stop',stop,'within 60m:',sum(math.dist(c,r[:2])<60 for r in rows))
if __name__=='__main__':build()
