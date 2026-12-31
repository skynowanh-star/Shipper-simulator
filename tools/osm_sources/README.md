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
