# Third-Party Notices — `assets/visual_v2/variety/`

This directory (`assets/visual_v2/variety/`) contains semi-realistic stylized Vietnamese architectural facades, organic rounded pedestrian NPCs, upgraded curved hero delivery motorbikes, LOD1 proxies, shared PBR texture atlases, and Cycles preview renders for **Shipper Simulator (Visual V2 Variety)**.

## 1. Original Procedural Visual V2 Variety Assets

- **Assets:**
  - `buildings/*.glb` (12 diverse Vietnamese facades: old French-Vietnamese colonial house, modern 4F townhouse, 2 tube house variants, traditional market hall, neighborhood grocery, bank branch, motorbike showroom & service shop, logistics warehouse, Saigon alleyway arch with flanking houses, alleyway eatery, neoclassical bakery shophouse)
  - `npc/*.glb` (8 distinct naturally rounded organic Vietnamese NPCs across ages, genders, body builds, hairstyles/hats, outfits, and accessories)
  - `player/player_scooter_hero_v2.glb`, `player/player_underbone_hero_v2.glb` (curved bodywork, alloy wheels with brake discs & calipers, curved mirrors, LED lights, naturally seated shipper riders, exact PR #20 node pivots, and 4 embedded glTF animations: `idle`, `ride`, `turn_left`, `turn_right`)
  - `lod/*_lod1.glb` (22 lightweight LOD1 proxies corresponding to all 12 facades, 8 NPCs, and 2 hero motorbikes)
  - `textures/variety_buildings_atlas_*.png` and `textures/variety_characters_bikes_atlas_*.png` (shared 1024×1024 Albedo, 512×512 ORM, 512×512 Normal PBR atlases)
- **License:** Creative Commons Zero v1.0 Universal (`CC0-1.0`) — `https://creativecommons.org/publicdomain/zero/1.0/`.

## 2. Typography Used in Baked Texture Atlases

- **Liberation Sans** (`LiberationSans-Bold.ttf`, SIL Open Font License 1.1) and **DejaVu Sans** (`DejaVuSans-Bold.ttf`, Bitstream Vera / DejaVu permissive license) were used solely to rasterize Vietnamese signboard text, delivery cargo box graphics, and fictional license plates into static bitmap textures (`textures/*.png`). No font binaries are redistributed in this package.

## 3. Trademark & Fictional Branding Policy

- All storefront names, bank names, dealership names, alleyway numbers, cargo box brands, and vehicle license plates (`CHỢ TÂN PHÚ`, `TẠP HÓA CÔ HẠNH`, `NGÂN HÀNG PHỐ VIỆT / PHOVIET BANK`, `XE MÁY THÀNH ĐẠT`, `KHO VẬN SÀI GÒN 24H`, `HẺM 86 - KHU PHỐ VĂN HÓA`, `BÚN BÒ & CÀ PHÊ HẺM`, `TIỆM BÁNH HƯƠNG XƯA`, `NHÀ MAY THANH TÂM`, `PHỐ MỚI RESIDENCE`, `GIAO NHANH 24H`, `SHIPPER VIỆT`, `59-S2 686.86`, `59-H1 999.26`) are **100% fictional** and do not replicate any real-world copyrighted brands, banks, motorbike manufacturers, or delivery platforms.

## 4. Street Preview Scene Composition

- `preview/variety_street_scene_preview.jpg` was rendered in Blender Cycles by combining the newly exported `.glb` assets in `assets/visual_v2/variety/` with existing CC0 street props (`prop_sidewalk_4m.glb`, `prop_street_tree_saigon.glb`, `prop_power_pole_saigon.glb`, `prop_wire_span_8m.glb`) from `assets/visual_v2/street/props/` (PR #19). No files outside `assets/visual_v2/variety/` were modified.
