"""Additional small, map-authored planting data for QA1.5.0.

No alterations to roads, structures, protected paths, or downloadable art.
Trees are fictional scenery: choose sites along the road envelope, then
validate exact trunk/planter bounds against all existing solid geometry,
door/apron buffers, paths, mapped land/water and existing trees.
"""
from pathlib import Path
import json, math, random, gzip, tempfile, collections, sys
from shapely.geometry import Point, Polygon, LineString, box
from shapely import make_valid
from shapely.strtree import STRtree
from bake_qa140_district import read_tres, rect, osm, ROOT, ZONE

TARGET=ROOT/'data/qa150_greenery.json'
SEED=1502027
def context():
    g=read_tres(ZONE/'road_graph.tres')
    pop=read_tres(ZONE/'city_population.tres')
    inf=read_tres(ZONE/'real_infill.tres')
    d=read_tres(ZONE/'district_expansion.tres')
    water=read_tres(ZONE/'district_water.tres')
    roads=[]; lines=[]
    for e in g['roads']:
        a,b=g['node_positions_xz'][e['a']],g['node_positions_xz'][e['b']]
        line=LineString([a,b])
        if line.length>0.005: roads.append(e); lines.append(line)
    guard=[l.buffer(e['width_m']/2+1.8) for e,l in zip(roads,lines)]
    buildings=[make_valid(Polygon(p)) for p in g['building_footprints_xz']]
    buildings.extend(rect(v[0],v[1],v[2],5.,7.) for v in pop['lots'])
    buildings.extend(rect(*v[:5]) for v in inf['lots']+inf['context_lots']+d['lots'])
    buildings.extend(make_valid(Polygon(v[0])) for v in d['polygons'])
    guard.extend(b.buffer(.35) for b in buildings)
    guard.extend(rect(*v[:4],.28).buffer(.25) for v in inf['frontage_fences'])
    guard.extend(rect(*v[:4],.20).buffer(.25) for v in d['fences']+water['rails'])
    guard.extend(Point(*v[:2]).buffer(max(1.,v[2]*.6)) for v in d['construction'])
    guard.extend(Polygon(v).buffer(.3) for v in water['triangles'])
    for s in g['stops']:
        p,q=s['position_xz'],s['anchor_xz']
        guard.extend([Point(p).buffer(4.),Point(q).buffer(3.),LineString([p,q]).buffer(2.)])
        if 'frontage_xz' in s:guard.append(LineString([p,s['frontage_xz']]).buffer(1.5))
    guard.extend(Point(s['position_xz']).buffer(1.55) for s in g['street_furniture'])
    guard.extend(LineString([v[:2],v[2:]]).buffer(.85) for v in pop['walks']+d['walks'])
    # Preserve actual mapped footpaths, parks, open water and mapped public spaces.
    proj=osm.Projection(g['source']['bbox_wgs84'],1.)
    with tempfile.NamedTemporaryFile(suffix='.osm') as f:
        f.write(gzip.decompress((ROOT/'tools/osm_sources/saigon-qa140.osm.gz').read_bytes()));f.flush()
        nodes,ways,*_=osm.read_osm(Path(f.name))
    for way in ways:
        tags=way.tags
        coords=[proj.xy(nodes[r].lat,nodes[r].lon) for r in way.refs if r in nodes]
        if len(coords)<2:continue
        is_public=(tags.get('landuse') in ['grass','recreation_ground','religious','flowerbed','cemetery','forest','village_green','reservoir','basin'] or
                  tags.get('leisure') in ['park','pitch','swimming_pool','sports_centre','garden','playground','recreation_ground','common'] or
                  tags.get('natural') in ['water','wood','wetland','scrub','grassland'] or tags.get('waterway')=='riverbank')
        if is_public and len(coords)>=4 and coords[0]==coords[-1]:
            guard.append(make_valid(Polygon(coords)).buffer(.25))
        elif tags.get('waterway') in ['river','canal','stream','drain']:
            width=osm.length_tag(tags.get('width'),12. if tags.get('waterway') in ['river','canal'] else 2.)
            guard.append(LineString(coords).buffer(max(1.5,width*.5+1.)))
        if tags.get('highway') in ['footway','path','pedestrian','steps','cycleway']:
            guard.append(LineString(coords).buffer(1.1))
    # Exclude pre-existing trees and all junction sight lines.
    existing=[Point(*v[:2]) for v in inf['street_trees']+d['trees']]
    guard.extend(v.buffer(2.4) for v in existing)
    deg=collections.Counter()
    for e in roads:deg[e['a']]+=1;deg[e['b']]+=1
    guard.extend(Point(g['node_positions_xz'][i]).buffer(7.0) for i,n in deg.items() if n>=3)
    return g,roads,lines,[x for x in guard if not x.is_empty],existing

def radius(kind):return .48 if kind<6 else .75

def generate():
    g,roads,lines,guard,existing=context()
    tree=STRtree(guard)
    play=box(*g['bounds_xz']).buffer(-4.0)
    rng=random.Random(SEED)
    sites=[]; cells=collections.defaultdict(list)
    # Distribute planting regularly across road-facing strips, not random empty sky.
    road_indices=list(range(len(roads)));rng.shuffle(road_indices)
    for ri in road_indices:
        e,l=roads[ri],lines[ri]
        if l.length<7.0:continue
        (ax,az),(bx,bz)=l.coords
        dx,dz=(bx-ax)/l.length,(bz-az)/l.length
        for t in range(rng.randint(4,8),int(l.length)-3,8):
            for side in rng.sample([-1,1],2):
                # A low shrub sometimes fits where tall canopy would feel cramped.
                kind=rng.choices(range(8),[16,18,13,14,6,7,20,6])[0]
                for extra in (2.5,3.05,3.8,4.9,6.0,8.0):
                    off=e['width_m']*.5+extra
                    x,z=round(ax+dx*t-dz*side*off,3),round(az+dz*t+dx*side*off,3)
                    p=Point(x,z)
                    if not play.contains(p.buffer(radius(kind))):continue
                    if len(tree.query(p.buffer(radius(kind)),predicate='intersects')):continue
                    cell=(math.floor(x/12),math.floor(z/12))
                    nearby=[v for ix in range(cell[0]-1,cell[0]+2) for iz in range(cell[1]-1,cell[1]+2) for v in cells[ix,iz]]
                    if any(math.dist((x,z),v[:2])<(5.8 if kind<6 and v[2]<6 else 3.5) for v in nearby):continue
                    if len(cells[cell])>=3:continue
                    h=round(rng.uniform(5.3,8.3) if kind<5 else rng.uniform(6.2,9.0) if kind==5 else rng.uniform(.8,1.3),2)
                    row=[x,z,kind,h,round(rng.uniform(0,math.tau),3)]
                    cells[cell].append(row);sites.append(row);break
    return sites,guard,g

def verify(sites,guard,g):
    tree=STRtree(guard)
    play=box(*g['bounds_xz']).buffer(-4.)
    assert len(sites)>=300, f'only {len(sites)} sites'
    for x,z,kind,h,yaw in sites:
        footprint=Point(x,z).buffer(radius(kind))
        assert play.covers(footprint)
        assert not len(tree.query(footprint,predicate='intersects')), (x,z)
        assert 0<=kind<8 and (5.3<=h<=9 if kind<6 else .8<=h<=1.3)
    p=STRtree([Point(*s[:2]) for s in sites])
    for i,v in enumerate(sites):
        for j in p.query(Point(*v[:2]).buffer(5.8),predicate='intersects'):
            if i==j:continue
            other=sites[int(j)]
            gap=5.8 if v[2]<6 and other[2]<6 else 3.5
            assert math.dist(v[:2],other[:2])>=gap-.0001
    return dict(collections.Counter(s[2] for s in sites))
if __name__=='__main__':
    sites,guard,g=generate()
    result=verify(sites,guard,g)
    document={'schema':1,'fictional_planting':True,'sites':sites,'variants':result}
    payload=json.dumps(document,separators=(',',':'))+'\n'
    if '--check' in sys.argv:
        assert TARGET.read_text()==payload, 'greenery generation must be reproducible'
    else:TARGET.write_text(payload)
    print('PASS: %d safe additional green sites; variants %s; deterministic; preserved map data'%(len(sites),result))
