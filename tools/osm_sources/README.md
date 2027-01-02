# City V2 offline OSM source (ODbL)

Source: © OpenStreetMap contributors, [Open Database License](https://www.openstreetmap.org/copyright).
Downloaded 2026-12-31 from the official OSM API:
https://api.openstreetmap.org/api/0.6/map?bbox=106.6997,10.7573,106.7046,10.7620

The raw SHA-256 was `cc50cd5422f96fdda9fa9324fd1b72376aceafe87dc3479af37650e4f506b511`.
The gzip here is the same geometry/tags and bounds, with contributor editor metadata removed. Uncompressed SHA-256:
`8f7a34f87f2ee9e348fadb3d91fa5b3c55ab6c657862a1c94b96b67c9b96364c`.
The extract, derived road graph, and geographic database are made available under ODbL; source and generation scripts are in this repository.
No Google Maps data was copied. The shop names are fictional, and traffic lights are simulated for gameplay at selected real street junctions, not directions for real-world travel.

Reproduce the flat 1:1 QA pilot (cropped 106.7002,10.7579,106.7037,10.7614):
```sh
mkdir -p raw_gis
gzip -dc tools/osm_sources/saigon-small.osm.gz > raw_gis/saigon-clean.osm
python tools/osm_to_glb.py --osm raw_gis/saigon-clean.osm --bbox 106.7002 10.7579 106.7037 10.7614 --zone city --out-dir tools/out/osm-city-v2 --scale 1 --road-uv
python tools/osm_road_graph.py raw_gis/saigon-clean.osm --bbox 106.7002 10.7579 106.7037 10.7614 --output assets/zones/osm_city_v2/road_graph.tres
```
Map GLB 97,508 bytes, 2,100 triangles, 4 mesh batches. Runtime graph uses the largest strongly connected component for safe one-way delivery routing. Building heights approximated, multipolygon relations not rendered, no DEM. Visuals are a stylized game representation and not a navigation product.

## Expanded QA map (Map V2 open-world)

Downloaded 2026-12-31 from the official OSM API:
https://api.openstreetmap.org/api/0.6/map?bbox=106.6959,10.7537,106.7080,10.7656

Raw SHA-256: `7c7cef2b2f8e767bd1325dd2364a2391071fcdb3b1b835cc893a5348ff5537fc`.
`saigon-expanded.osm.gz` retains all geometry/tags/relations and bounds, removes editor metadata (user, UID, changeset, timestamp, version). Uncompressed SHA-256: `ac8408fcba98c4b9045343174c476f9dbe4b2923d0c27fbb1ad5943e93e07fb0`.
Contributors and database licensed ODbL as above. Fictional POIs, not a real routing product.

```sh
mkdir -p raw_gis tools/out/osm-expanded
# New crop has the same projection origin as the old QA (106.70195, 10.75965).
gzip -dc tools/osm_sources/saigon-expanded.osm.gz > raw_gis/saigon-expanded.osm
python tools/osm_to_glb.py --osm raw_gis/saigon-expanded.osm --bbox 106.69645 10.75422 106.70745 10.76508 --out-dir tools/out/osm-expanded --scale 1 --road-uv --tile-m 200 --max-span 1300 --max-triangles 35000 --max-glb-bytes 1500000
cp tools/out/osm-expanded/map.glb assets/zones/osm_city_v2/map.glb
python tools/osm_road_graph.py raw_gis/saigon-expanded.osm --bbox 106.69645 10.75422 106.70745 10.76508 --previous tools/osm_sources/qa15-stops.json --output assets/zones/osm_city_v2/road_graph.tres
```

The ~1.2×1.2 km (1.44 km²), true-scale crop has 1,223 mutually reachable graph nodes, 1,393 drivable graph segments, 731 narrow segments ≤4 m, 159 dead-end nodes, 998 known building footprints and 160 dispersed shoulder sites. Buildings and roads partition into 200 m mesh tiles (one shared terrain plane); local origin supports engine culling. No invented roads or shortcuts; 56 building-obstructed road segments rejected before connected-component selection; non-ground roads, paths without explicit road classification, isolated one-way traps and private/no-access roads are omitted from routing. Ground road artwork may include disconnected roads and clipping at map bounds; GPS excludes roads tagged inaccessible or private. Multipolygon relations and terrain elevation are not modeled. No online map dependency.

Old QA world origin and 12 stop IDs retained. Stops 0/1/4/5/8/9/10/11 remain near old sites (0–4.4m), while 2/3/6/7 extend into new districts. Existing saved player coordinates retained subject to existing collision-safe fallback. Old active-order distance/deadline adapted once, without changing payout/stage/cargo; new orders use physical kilometer distances and route-based time budgets. All service stops remain centered for accessibility.

### Door-adjacent delivery pool (revision 3)

The same 1.44 km² geometry, roads, buildings and ODbL extract are unchanged. To reproduce the expanded delivery pool after the geometry bake above, use the immediately previous stable stop reference (also stored here) and the frontage mode:

```sh
python tools/osm_road_graph.py raw_gis/saigon-expanded.osm --bbox 106.69645 10.75422 106.70745 10.76508 --previous tools/osm_sources/qa16-stops.json --frontage-stops --output assets/zones/osm_city_v2/road_graph.tres
```

16 fictional pickup shops and 20 fictional customer destinations, each tied to a distinct actual OSM footprint side and a game-created named entrance. The name is not a real business/customer record. Parking centers are 1.45–3.5m from their wall, beyond the roadway edge by at least 1m, at least 12m from junctions; safe setbacks farther from the road are used where buildings are recessed. The old delivery IDs 0–7 remain stable, seven locations moved within 58m and one old far location relocated ~271m for an actual safe door. IDs 8–11 (gas, repair, room, spawn) retain their coordinates. New pickups 12–23 and new destinations 24–39. All 40 stops remain mutually reachable; active order version 2 and earlier migrate once, keeping cargo, payment, stage and customer identity, extending deadline for the new location. New orders have randomized fictional Vietnamese customer names and persist the name across relaunch and order history. The previous city-grid mode remains unchanged.

## QA 1.4 expanded city

The new centered crop is 106.695485,10.75325,106.708415,10.76605; 1,414.06 ×
1,414.91 m (~2.0002 km²). The origin remains 106.70195,10.75965.

Official OSM API extract retrieved 2027-01-02:
https://api.openstreetmap.org/api/0.6/map?bbox=106.6947,10.7525,106.7092,10.7668
Raw SHA-256: `1d8446460aa1409d1e87b89f0dd5c1f4420e45f8fbb71c0ab6aafb230861d64f`.
`saigon-qa140.osm.gz` removes contributor editor metadata only (same nodes,
ways, tags and relations), uncompressed SHA-256:
`dfe0f8c5c6c4ce02f5049b19062f9582e7fd7039f8de068dbd5952a0dfc89385`.
All 11,407 old OSM nodes and 2,610 old ways are present without coordinate/tag
changes. No Google Maps source or imagery.

Reproduce:
```sh
gzip -dc tools/osm_sources/saigon-qa140.osm.gz > raw_gis/saigon-qa140.osm
python tools/osm_to_glb.py --osm raw_gis/saigon-qa140.osm --bbox 106.695485 10.75325 106.708415 10.76605 --out-dir tools/out/osm-qa140 --scale 1 --road-uv --tile-m 200 --max-span 1450 --max-triangles 60000 --max-glb-bytes 3000000
cp tools/out/osm-qa140/map.glb assets/zones/osm_city_v2/map.glb
# qa130-road-graph.tres is the exact prior shipped graph reference.
python tools/osm_road_graph.py raw_gis/saigon-qa140.osm --bbox 106.695485 10.75325 106.708415 10.76605 --previous tools/osm_sources/qa130-road-graph.tres --frontage-stops --preserve-existing --output assets/zones/osm_city_v2/road_graph.tres
python tools/bake_qa140_district.py  # requires Shapely 2.1+
python tools/bake_qa140_district_geometry.py
python tools/bake_ground_mask.py
```

Actual OSM road geometry: 1,651 mutually reachable drivable segments, 855 segments
≤4 m, 194 dead-end nodes, and 1,324 source footprints. The prior 40 stop IDs and
bay/door coordinates are preserved exactly, with only internal source-graph
references remapped. Twenty new door-adjacent addresses were selected on actual
outer-ring buildings; all names, merchants, orders, traffic signals and district
infill are fictional and not navigation products.

`district_expansion.tres` explicitly labels fictional context buildings, fenced
private residue, construction props and planted greenery. Buildable-land coverage
denominator is fixed before infill: playable interior minus real street widths
plus 1.8 m clear sidewalks, mapped open/green/water areas and explicit protected
pedestrian/door/service routes. The runtime credits keep OpenStreetMap ODbL and
the separately licensed Microsoft footprints (CDLA). Actual geographic relations,
bridges and elevation are still not modeled; this is game scenery.

`python tools/bake_qa140_water.py` additionally surfaces actual mapped natural=
water and riverbank polygons (Rạch Bến Nghé/Hẻm Cầu Dừa channel); it excludes
protected terrestrial routes/structures and bakes visible collision-backed retaining
walls on the bank. No bridge geometry, river routing, or elevation is inferred.
The water mesh and its checked placement metadata are small source artifacts.
The heavy `district_geometry.glb` is deterministic generated output ignored by
Git, recreated from `district_expansion.tres` with the standard-library bake at
clean source preparation; its expected SHA-256 is shipped separately. Positions
are quantized to 0.00001 m and normals to 0.000001 to suppress platform libm noise.
