# Shipper Simulator — AAA Realistic 3D Asset Pack Licenses & Provenance

All assets in this package are **100% original / newly generated** specifically for **Shipper Simulator** (Vietnamese urban street context). No third-party copyrighted 3D models, textures, trademarked brand logos, or ripped game assets were used.

## Ownership & Commercial License
- **3D Meshes, Rigs, Animations, LODs, Scripts**: Procedurally authored and sculpted in Blender 4.0.2 (`bpy`/`bmesh`) for this deliverable. Free for commercial use, modification, and distribution inside Shipper Simulator.
- **Base Albedo Textures — Hybrid Honest Provenance**:
  - **13 Primary Textures from Gemini Nano Banana (`gemini-nano-banana-3`)**: `plaster_yellow`, `concrete_aged`, `brick_vietnam`, `stone_granite`, `tile_ceramic`, `roof_corrugated`, `roof_terracotta`, `shutter_metal`, `window_colonial`, `window_modern`, `signage_food`, `signage_service`, `fabric_shipper` — plus **18 clean cropped panels** extracted from `signage_food` (8 signs), `signage_service` (6 signs), and `window_colonial` (4 shutters/doors).
  - **Quota Disclosure**: `gemini-nano-banana-3` reached its quota limit (`retry after ~4h58m`) after the 13 textures above.
  - **13 Calibrated Procedural PBR Textures**: `sidewalk_terrazzo`, `asphalt_street`, `metal_painted`, `cardboard_parcel`, `vehicle_details`, `tire_tread`, `canvas_tarp`, `npc_skin_face`, `npc_clothing`, `bark_tropical`, `leaf_tropical`, `leaf_phuong`, `leaf_bougainvillea` generated deterministically via `proc_textures.py` (NumPy/SciPy/PIL).
  - **Derived PBR Maps (`normal.png`, `roughness.png`, `metallic.png`, `ao.png`, `orm.png`, `alpha.png`)**: Computed offline via `pbr_maps.py` for all 44 material folders.
- **6-View Orthographic Reference Sheets (`references/<group>/<asset_id>/`)**:
  - All 76 × 6 = 456 individual views (`front`, `back`, `left`, `right`, `top`, `bottom`) + 76 `sheet_6view.png` contact sheets were rendered directly from the real Blender 3D meshes on uniform neutral `#808080` studio gray using Cycles CPU orthographic cameras, guaranteeing 100% cross-view proportion & scale fidelity.
- **Signage & Branding**: Generic fictionalized Vietnamese street shop names (`PHỞ BÒ GIA TRUYỀN`, `CƠM TẤM SƯỜN BÌ`, `BÁNH MÌ SÀI GÒN`, `CÀ PHÊ SỮA ĐÁ`, `TẠP HÓA`, `NHÀ NGHỈ`, `NHÀ THUỐC TÂY`, `KHU PHỐ VĂN HÓA`, `KHO VẬN GIAO HÀNG`, `NGÂN HÀNG - ATM 24/7`, `SỬA XE MÁY - PHỤ TÙNG`, `TRẠM XĂNG DẦU`, `TIỆN LỢI 24H`, `TAXI SÀI GÒN`). Zero real-world trademarked logos.
- **Vehicle Archetypes**: Generic urban Vietnamese vehicle classes with zero manufacturer trademarks or emblems.

## Third-Party Tooling (not redistributed)
- Blender 4.0.2 (GPL — used solely offline as authoring/rendering tool; exported `.glb`/`.png` outputs carry no GPL restriction).
- Python 3.12, NumPy, SciPy, Pillow (BSD/MIT/HPND).
