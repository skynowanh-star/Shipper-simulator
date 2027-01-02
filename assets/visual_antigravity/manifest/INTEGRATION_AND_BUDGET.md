# `assets/visual_antigravity/` — Godot 4.8 Mobile Integration & Performance Guide

## 1. Directory Layout (Self-Contained Delivery)
```text
assets/visual_antigravity/
├── buildings/      # 15 diverse AAA Vietnamese buildings (LOD0 GLBs, shared external PBR textures)
├── characters/     # 8 rigged anatomical Vietnamese characters (19 bones, 6 animations each, LOD0)
├── vehicles/       # 15 AAA vehicles (6 motorbikes, 6 cars, delivery truck, xe ba gác, Saigon bus, LOD0)
├── props/          # 12 street props, branching foliage trees, utilities & modular Vietnamese roads (LOD0)
├── materials/      # 16 PBR texture sets (1024px–2048px Albedo, OpenGL Normal, ORM, RGBA Foliage, VN Signs)
├── lod/            # LOD1, LOD2, and convex collision proxies (*_col.glb) mirroring each group
├── previews/       # catalog_overview.png + 6 real Blender Cycles Day/Night scene renders (zero AI concept images)
├── manifest/       # asset_manifest.json, checkpoint.json, godot48_import_report.json, this guide
└── licenses/       # LICENSES.md (100% CC0-1.0 commercial-safe original assets)
```

## 2. Coordinate, Scale & Anchor Conventions (Godot 4.8)
- **Units**: 1.0 = 1.0 meter. Ground contact at `Y = 0.0` (Godot Y-up).
- **Forward Axis**: Vehicles and characters face `-Z` in Godot (`+Y` in Blender).
- **Separate Wheel & Steering Pivots**:
  - Motorbikes & `xe_ba_gac_vn`: `steering` node pivoted at steering stem, `wheel_front` child of `steering`, `wheel_rear` (or `wheel_rl`/`wheel_rr`) children of body at exact axle center.
  - Cars, Truck, Bus: `wheel_fl`, `wheel_fr`, `wheel_rl`, `wheel_rr` at exact axle centers for steering yaw & spin pitch.
- **Shopfront Interaction Anchors (`interact_door`, `interact_pump_*`)**:
  - Placed **0.95 m–2.35 m in front of each doorway/pump on the sidewalk**, never in the road carriageway, so delivery pickup/dropoff stops naturally at the storefront curb.
- **Character Animations (6 per character, 48 total verified in Godot 4.8)**:
  - `idle`, `walk`, `sit_drive_bike`, `sit_drive_car`, `give_parcel`, `receive_parcel`.

## 3. Godot 4.8 Mobile Performance & Frame-Pacing Budget (iPhone 13 Pro Max / Mid-Range Android)
| Scene Archetype | Active Meshes (with LOD + MultiMesh) | Est. Rendered Triangles | Unique Shared Materials | Est. Draw Calls (Instanced) | Target Frame Time |
| :--- | :--- | ---: | ---: | ---: | :--- |
| **Main Street (Đường chính)** | 9 buildings (LOD0–1) + 7 vehicles + 4 NPCs + 6 trees + 14 street props/roads | ~155,000–210,000 tris | 24–32 | ~65–95 | < 12 ms (60 FPS) |
| **Narrow Alley (Hẻm nhỏ)** | 8 buildings (LOD0–1) + 3 vehicles + 3 NPCs + 6 utilities/roads | ~110,000–145,000 tris | 18–24 | ~50–75 | < 10 ms (60 FPS) |
| **Shopfront Delivery Hero** | 6 buildings + 3 vehicles + 4 NPCs + cart/tables/parcels | ~130,000–175,000 tris | 20–26 | ~55–80 | < 11 ms (60 FPS) |

### Recommended Godot 4.8 Mobile Optimization Rules
1. **LOD Switching (`visibility_range_begin` / `visibility_range_end`)**:
   - Vehicles: LOD0 `0–28 m`, LOD1 `28–75 m`, LOD2 `75–220 m`.
   - Characters: LOD0 `0–22 m`, LOD1 `22–55 m`, LOD2 `55–140 m`.
   - Buildings: LOD0 `0–45 m`, LOD1 `45–110 m`, LOD2 `110–260 m`.
2. **MultiMeshInstance3D**: Batch repeated street props (`prop_streetlight_vn`, `prop_utility_pole_vn`, `tree_saigon_*`, `road_*`, `prop_plastic_table_set`) into `MultiMeshInstance3D` per city chunk to keep draw calls under 100.
3. **Lighting & Shadows (No Bloom Abuse)**:
   - Enable directional realtime shadows ONLY for the main Sun (`DirectionalLight3D`, 2–3 CSM splits, max distance 65 m) on Hero/LOD0 dynamic objects; disable `cast_shadow` on LOD2 meshes, small props, and ground markings.
   - Use baked `LightmapGI` or static `OmniLight3D` with `shadow_enabled = false` + distance fade (`distance_fade_begin = 25 m`) for streetlights & night shop interiors.
   - Keep `WorldEnvironment` `glow_intensity <= 0.18` with high threshold (`>= 1.35`) so Vietnamese lightbox signs glow naturally at night without hazy cartoon bloom.
4. **Shared Externalized Textures**: All 200 GLBs reference shared PNGs in `materials/` (VRAM footprint stays compact with ETC2/ASTC VRAM compression in Godot 4.8 Mobile).
