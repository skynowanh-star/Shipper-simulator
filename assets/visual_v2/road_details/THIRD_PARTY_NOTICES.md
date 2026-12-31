# Third-Party Notices — `assets/visual_v2/road_details/`

This directory (`assets/visual_v2/road_details/`) contains semi-realistic stylized Vietnamese traffic infrastructure, fictional traffic-control officers (CSGT style), patrol motorbike, roadside checkpoint, street/alley props, gas station & warehouse canopies, PBR road/decal textures, LOD1 proxies, and Cycles preview renders for **Shipper Simulator (Visual V2 Road Details)**.

## 1. Original Procedural Visual V2 Road Details Assets

- **Assets:**
  - `traffic/*.glb` (13 LOD0 assets: vertical & cantilever traffic lights with separated `LampRed`, `LampYellow`, `LampGreen`, `Countdown` nodes; 4 Vietnamese road signs; street/alley name sign; stop line, crosswalk, lane strip, curved speed bump, median barrier, reflective bollard)
  - `csgt/*.glb` (6 LOD0 assets: 4 naturally rounded male/female traffic-control officers with separated `TorsoRoot`, `ArmLeft`, `ArmRight`, `LegLeft`, `LegRight` pivots; fictional curved patrol motorbike with `BodyFrame`, `SteeringAssembly`, `WheelFront`, `WheelRear`; roadside safety checkpoint)
  - `street_details/*.glb` (17 LOD0 assets: straight curb, driveway ramp, manhole & storm drain grate, pothole & asphalt patch, terrazzo sidewalk, utility pole with sagging wires, curved street lamp, public trash bin, street vendor pushcart, eatery table & plastic stools, parked curved motorbike, pedestrian fence, urban tree & bush, terracotta planter, curved awning canopy, fictional gas station canopy, arched warehouse loading canopy)
  - `lod/*_lod1.glb` (16 lightweight LOD1 proxies)
  - `textures/*.png` (tileable old/new/wet asphalt PBR maps, RGBA road decals atlas, and shared 2048/1024 PBR atlas)
- **License:** Creative Commons Zero v1.0 Universal (`CC0-1.0`) — `https://creativecommons.org/publicdomain/zero/1.0/`.

## 2. Typography & Fictional Branding / Safety Policy

- **Liberation Sans** (SIL OFL 1.1) and **DejaVu Sans** (Bitstream Vera / DejaVu permissive license) were used solely to rasterize Vietnamese street signage into static bitmap textures (`textures/*.png`). No font binaries are redistributed.
- **No Real Official Insignia or Weapons:** All CSGT-style officer uniforms, patrol bike markings, and checkpoint banners use **100% fictional** graphics (`TUẦN TRA PHỐ • 59-TT 113.00`, `CHỐT AN TOÀN GIAO THÔNG`, `ĐƯỜNG NGUYỄN VĂN PHỐ`, `XĂNG DẦU PHỐ VIỆT`, `CÀ PHÊ SỮA ĐÁ • NƯỚC MÍA`, `KHO VẬN PHỐ VIỆT 24H`), contain **zero real police emblems, badges, or weapons**, and do not use any commercial game assets.
- Preview renders `preview/intersection_csgt_preview.jpg` and `preview/street_alley_details_preview.jpg` reuse existing CC0 buildings/props from `assets/visual_v2/street/` (PR #19) purely for contextual scene framing without modifying any file outside `assets/visual_v2/road_details/`.
