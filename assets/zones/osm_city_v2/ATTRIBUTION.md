Geographic data © OpenStreetMap contributors, licensed under ODbL.
https://www.openstreetmap.org/copyright
Source extract and reproducibility: tools/osm_sources/README.md.
Shop labels and simulated traffic controls are fictional gameplay content.
Expanded QA crop: 106.69645,10.75422,106.70745,10.76508. See `tools/osm_sources/README.md` for extract hash and offline rebuild. Buildings and road heights are simplified; not for actual navigation.
Delivery revision 3 uses existing geographic building footprints and fictional named entrances, shops and customer identities. No real personal/customer data is used.

## Supplemental building footprint scenery (independent source)
- Microsoft Global ML Building Footprints, Vietnam quadkey 132230111, release partition 2026-02-03 (uploaded 2026-02-23), accessed 2027-01-02.
- Source: https://github.com/microsoft/GlobalMLBuildingFootprints . Data under CDLA Permissive 2.0: https://cdla.dev/permissive-2-0/ . See tools/osm_sources/CDLA-Permissive-2.0.txt.
- Cropped 1,867 detected footprints within the existing game bbox; selected 394 collision-safe rectangular subsets of these footprints. Rectangles and approximate heights are illustrative 3D scenery, not exact real building shape/height; roads, stops, existing fictional lots, and routing unchanged. Source crop provided separately at tools/osm_sources/ms_building_footprints_saigon.geojson.gz. Original graph and ODbL attribution retained. No Google Maps images, tiles, or proprietary Google Maps data used.
- Regenerate with `python3 tools/bake_real_infill.py` (Shapely 2.2). All selected rectangles checked against all source road buffers, existing buildings, fictional lot bounds, stops and approach path, walking paths, and street furniture; a tile-level density budget limits cost.

- Additional 220 fictional narrow street-facing infill homes are not detected real buildings. They are generated only in previously vacant safety-checked gaps, avoiding real/detected buildings, protected road/stop/walk areas and mapped parks, water and recreation areas. All building visuals are approximate and not a navigational product.
