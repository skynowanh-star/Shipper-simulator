"""Independent geometric audit for QA1.4. Requires Shapely 2.1+.
Not an iPhone benchmark; runtime physics is tested separately in Godot.
"""
from collections import defaultdict,deque
from pathlib import Path
import gzip,json,math,tempfile
from shapely.geometry import Polygon,Point,LineString,box
from shapely import make_valid
from shapely.affinity import translate,rotate
from shapely.ops import unary_union
from shapely.strtree import STRtree
import osm_to_glb as osm
ROOT=Path(__file__).resolve().parents[1]; ZONE=ROOT/'assets/zones/osm_city_v2'
def rd(p):return json.loads(json.loads(p.read_text().split('json_data = ')[1]))
def rect(x,z,yaw,w,d):return translate(rotate(box(-w/2,-d/2,w/2,d/2),-yaw,use_radians=True),x,z)
def main(finalize=False):
    g=rd(ZONE/'road_graph.tres');old=rd(ROOT/'tools/osm_sources/qa130-road-graph.tres');pop=rd(ZONE/'city_population.tres');inf=rd(ZONE/'real_infill.tres');d=rd(ZONE/'district_expansion.tres')
    meta=d['meta'];proj=osm.Projection(g['source']['bbox_wgs84'],1.)
    assert 1.99e6<box(*g['bounds_xz']).area<2.01e6
    assert len(g['stops'])==60 and len(old['stops'])==40
    for a,b in zip(old['stops'],g['stops'][:40]):
        for field in ['id','name','kind','position_xz','anchor_xz','approach_xz','frontage_xz','frontage_outward_xz','frontage_width_m']:
            assert a.get(field)==b.get(field),(a['id'],field)
    print('Old 40 stops: exact IDs, names, road anchors, parking and doorway coordinates',flush=True)
    assert all(max(abs(x) for x in s['position_xz'])>608 for s in g['stops'][40:])
    adj=defaultdict(set)
    for r in g['roads']:
        if r['allow_ab']:adj[r['a']].add(r['b'])
        if r['allow_ba']:adj[r['b']].add(r['a'])
    pairs=0
    for a in g['stops']:
        seen={a['exit_node']};q=deque(seen)
        while q:
            v=q.popleft()
            for b in adj[v]-seen:seen.add(b);q.append(b)
        for b in g['stops']:
            assert b['entry_node'] in seen
            pairs+=1
    print('Directed route connectivity',pairs,'/ 3600',flush=True)
    with tempfile.NamedTemporaryFile(suffix='.osm') as f:
        f.write(gzip.decompress((ROOT/'tools/osm_sources/saigon-qa140.osm.gz').read_bytes()));f.flush()
        nodes,ways,*_=osm.read_osm(Path(f.name))
    roads=osm.road_edges(ways,nodes,proj,.75,defaultdict(int))
    road_envelopes=[LineString([e.a,e.b]).buffer(e.width*.5+1.8) for e in roads]
    public=[];footways=[]
    for way in ways:
        t=way.tags; coords=[proj.xy(nodes[r].lat,nodes[r].lon) for r in way.refs if r in nodes]
        if len(coords)<2:continue
        is_public=(t.get('landuse') in ['grass','recreation_ground','religious','flowerbed','cemetery','forest','village_green','reservoir','basin'] or t.get('leisure') in ['park','pitch','swimming_pool','sports_centre','garden','playground','recreation_ground','common'] or t.get('natural') in ['water','wood','wetland','scrub','grassland'] or t.get('waterway')=='riverbank')
        if is_public and len(coords)>=4 and coords[0]==coords[-1]:public.append(make_valid(Polygon(coords)).buffer(.25))
        elif t.get('waterway') in ['river','canal','stream','drain']:
            width=osm.length_tag(t.get('width'),12. if t.get('waterway') in ['river','canal'] else 2.)
            public.append(LineString(coords).buffer(max(1.5,width*.5+1)))
        if t.get('highway') in ['footway','path','pedestrian','steps','cycleway']:
            f=LineString(coords).buffer(1.1);public.append(f);footways.append(f)
    access=[]
    for s in g['stops']:
        p,q=s['position_xz'],s['anchor_xz'];access += [Point(p).buffer(4.),Point(q).buffer(3.),LineString([p,q]).buffer(2.)]
        if 'frontage_xz' in s:access.append(LineString([p,s['frontage_xz']]).buffer(1.5))
    access += [Point(s['position_xz']).buffer(1.55) for s in g['street_furniture']]
    access += [LineString([w[:2],w[2:]]).buffer(.85) for w in pop['walks']]
    play=box(*g['bounds_xz']).buffer(-3.)
    prior=[make_valid(Polygon(v)) for v in g['building_footprints_xz']]
    prior += [rect(v[0],v[1],v[2],5.,7.) for v in pop['lots']]
    prior += [rect(v[0],v[1],v[2],v[3],v[4]) for v in inf['lots']+inf['context_lots']]
    old_guards=[rect(v[0],v[1],v[2],v[3],.28).buffer(.25) for v in inf['frontage_fences']]
    old_guards += [Point(v[0],v[1]).buffer(.65) for v in inf['street_trees']]
    # Index per actual geometry, rather than comparing against the generator's
    # precomputed union, to check each exact serialized fixture independently.
    new=[rect(*v[:5]) for v in d['lots']]+[Polygon(v[0]) for v in d['polygons']]
    fences=[rect(v[0],v[1],v[2],v[3],.20) for v in d['fences']]
    obstacle=road_envelopes+public+access+prior+old_guards;tree=STRtree(obstacle)
    for i,p in enumerate(new):
        assert p.is_valid and play.covers(p) and p.area>20,(i,'invalid')
        assert all(p.intersection(obstacle[int(idx)]).area<.0001 for idx in tree.query(p,predicate='intersects')),(i,'new building overlaps protected geometry')
    ntree=STRtree(new)
    for i,p in enumerate(new):
        assert all(int(j)==i or p.intersection(new[int(j)]).area<.0001 for j in ntree.query(p,predicate='intersects')),(i,'new house overlap')
    print('Exact new house shapes screened:',len(new),flush=True)
    if finalize:
        from bake_qa140_district import finalize_fence_panels,write_tres
        count=len(d['fences']);d['fences']=finalize_fence_panels(d['fences'],obstacle+new,play);d['meta']['fence_count']=len(d['fences']);d['meta']['extra_safety_rejections']=count-len(d['fences']);d['meta']['hedge_panel_count']=sum(v[5]==2 for v in d['fences']);write_tres(ZONE/'district_expansion.tres',d);print('Finalized fence panels',count,'->',len(d['fences']),'hedges',d['meta']['hedge_panel_count'],flush=True);fences=[rect(v[0],v[1],v[2],v[3],.20) for v in d['fences']]
    for i,p in enumerate(fences):
        assert play.buffer(.02).covers(p) and all(p.intersection(obstacle[int(idx)]).area<.0001 for idx in tree.query(p,predicate='intersects')),(i,'fence interferes with protected lane/parcel')
        assert all(p.intersection(new[int(j)]).area<.001 for j in ntree.query(p,predicate='intersects')),(i,'fence crosses new building')
    print('Exact fence panels screened:',len(fences),flush=True)
    # Water source remains separate from the buildable denominator. Actual
    # rendered triangles and retaining walls must not occupy any protected
    # street/footpath/door/structure, including expanded pedestrian samples.
    if (ZONE/'district_water.tres').exists():
        wd=rd(ZONE/'district_water.tres')
        water_access=road_envelopes+footways+access+prior+[rect(v[0],v[1],v[2],v[3],.20) for v in inf["frontage_fences"]]+new+fences+[LineString([w[:2],w[2:]]).buffer(.85) for w in d['walks']]
        wt=STRtree(water_access)
        water_tri=[Polygon(v) for v in wd['triangles']]
        for i,p in enumerate(water_tri+[rect(v[0],v[1],v[2],v[3],.20) for v in wd['rails']]):
            assert p.is_valid and all(p.intersection(water_access[int(idx)]).area<.001 for idx in wt.query(p,predicate='intersects')),(i,'water or retaining wall blocks terrestrial route')
        water_area=unary_union(water_tri).area
        assert abs(water_area-wd['meta']['water_area_m2'])<1.0
        print(f"Water surface {water_area:.2f}m² and {len(wd['rails'])} bank panels independently screened",flush=True)

    # Frontage occupancy is separately measured with 8 m interval sampling;
    # no road/public land samples are removed from the denominator.
    prior_tree=STRtree(prior);all_tree=STRtree(prior+new)
    samples=0;baseline=0;final=0
    for e in g['roads']:
        a=g['node_positions_xz'][e['a']];b=g['node_positions_xz'][e['b']]
        length=math.dist(a,b)
        if length<5:continue
        dx,dz=(b[0]-a[0])/length,(b[1]-a[1])/length
        for k in range(4,int(length),8):
            for side in (-1,1):
                dist0=e['width_m']*.5+.3
                start=(a[0]+dx*k-dz*side*dist0,a[1]+dz*k+dx*side*dist0)
                end=(start[0]-dz*side*14.,start[1]+dx*side*14.)
                ray=LineString([start,end])
                baseline+=bool(len(prior_tree.query(ray,predicate='intersects')))
                final+=bool(len(all_tree.query(ray,predicate='intersects')))
                samples+=1
    print(f'Street frontage (14m from road edge, all {samples} samples): {baseline/samples*100:.2f}% -> {final/samples*100:.2f}%',flush=True)
    buildable=play.difference(unary_union(road_envelopes+public+access))
    # Actual coverage is union clipped to independently classified buildable.
    actual=unary_union(prior+new)
    covered=actual.intersection(buildable).area
    percent=covered/buildable.area*100
    whole=actual.intersection(play).area/box(*g['bounds_xz']).area*100
    assert abs(meta['buildable_land_m2']-buildable.area)<1. and abs(meta['buildable_coverage_percent']-percent)<.01 and percent>=70.0
    assert abs(meta['whole_map_coverage_percent']-whole)<.01
    print(f'Buildable {buildable.area:.2f}m², covered {covered:.2f}m²: {percent:.3f}%; whole map {whole:.3f}%')
    print('QA1.4 GEOMETRY PASS')
if __name__=='__main__':
    import sys
    main('--finalize-fences' in sys.argv)
