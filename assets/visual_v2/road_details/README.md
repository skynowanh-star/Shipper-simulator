# Visual V2 — Gói Chi Tiết Đường Phố, Giao Thông & CSGT Việt Nam (`assets/visual_v2/road_details/`)

Bộ asset 3D **semi-realistic stylized Việt Nam** chuyên sâu cho hệ thống giao thông, lực lượng CSGT hư cấu và chi tiết đường phố/hẻm — tối ưu cho **Godot 4.8 Mobile (iPhone 13 Pro Max & Android cấu hình yếu)**, loại bỏ hoàn toàn kiểu khối hộp vuông Minecraft.

## Ảnh Preview (Render Cycles trực tiếp từ các file `.glb` đã xuất)

| Ngã tư Việt Nam có CSGT, chốt kiểm tra, đèn tín hiệu & vạch kẻ | Cảnh phố/hẻm chi tiết (bó vỉa, nắp cống, hàng rong, quán ăn, xe đỗ) |
| :---: | :---: |
| ![Intersection CSGT Preview](preview/intersection_csgt_preview.jpg) | ![Street & Alley Details Preview](preview/street_alley_details_preview.jpg) |

### Lineup tổng quan toàn bộ tài sản (`preview/road_details_asset_lineup.jpg`)

![Road Details Asset Lineup](preview/road_details_asset_lineup.jpg)

## Quy ước kỹ thuật & Cấu trúc Node (Godot 4.8 Mobile)

- **Định dạng:** glTF 2.0 nhị phân (`.glb`), chuẩn **mét (`1 unit = 1 m`)**, Right-handed Y-up, **hướng tiến `-Z`**, **pivot tiếp đất `(0, 0, 0)`** (`|min Y| < 0.02 m`).
- **Đèn tín hiệu giao thông (`traffic/traffic_light_pole_vertical.glb`, `traffic/traffic_light_cantilever.glb`)** — tách sẵn 4 node độc lập để script bật/tắt & đổi số đếm giây:
  ```text
  TrafficLightPoleVertical / TrafficLightCantilever  (root pivot: 0, 0, 0)
  ├── PoleFrame    (trụ thép mạ kẽm, đế bê tông, hộp đèn, mũ che nắng)
  ├── LampRed      (bóng LED đỏ độc lập + vật liệu emissive riêng)
  ├── LampYellow   (bóng LED vàng độc lập + vật liệu emissive riêng)
  ├── LampGreen    (bóng LED xanh độc lập + vật liệu emissive riêng)
  └── Countdown    (mặt hiển thị đếm giây LED độc lập)
  ```
- **4 NPC CSGT (`csgt/csgt_officer_*.glb`)** — hình khối bo tròn tự nhiên (không vuông kiểu Minecraft), tách khớp chuẩn animation:
  ```text
  CSGTMaleDirecting / CSGTFemaleDirecting / CSGTMaleClipboard / CSGTFemaleStanding
  ├── TorsoRoot    (thân, quân phục vàng cát, dây phản quang xanh-vàng, mũ kê-pi, đầu bo tròn)
  ├── ArmLeft      (pivot khớp vai trái — tay chỉ dẫn / cầm sổ biên bản)
  ├── ArmRight     (pivot khớp vai phải — gậy chỉ huy phản quang / sổ)
  ├── LegLeft      (pivot khớp hông trái)
  └── LegRight     (pivot khớp hông phải)
  ```
- **Xe máy tuần tra hư cấu (`csgt/csgt_patrol_motorbike.glb`):** Tách node chuẩn PR #20 (`BodyFrame`, `SteeringAssembly`, `WheelFront`, `WheelRear`), dán tem hư cấu `TUẦN TRA PHỐ • 59-TT 113.00`, **không dùng logo thật hay vũ khí**.

## Danh mục Asset (52 file `.glb`: 36 LOD0 + 16 LOD1)

Chi tiết kích thước từng mm, tọa độ local pivot Godot, số tam giác, vật liệu, texture và bản quyền xem tại [`manifest.json`](manifest.json).

### 1. Giao thông (`traffic/` — 13 mẫu LOD0 + 3 LOD1)
- **Đèn tín hiệu:** `traffic_light_pole_vertical.glb` (492 tris | LOD1: 216), `traffic_light_cantilever.glb` (628 tris | LOD1: 316).
- **Biển báo Việt Nam & tên đường/hẻm:** `sign_no_entry.glb` (Cấm đi ngược chiều), `sign_speed_limit_40.glb` (Tốc độ tối đa 40), `sign_one_way.glb` (Đường một chiều), `sign_warning_crossing.glb` (Cảnh báo giao nhau), `sign_street_alley_name.glb` (`ĐƯỜNG NGUYỄN VĂN PHỐ • HẺM 86`).
- **Vạch kẻ & an toàn đường bộ:** `road_marking_stop_line.glb`, `road_marking_crosswalk.glb`, `road_marking_lane_strip.glb`, `road_speed_bump.glb` (gờ giảm tốc cong), `road_median_barrier.glb` (+ LOD1), `road_reflective_bollard.glb` (cọc tiêu phản quang cam-trắng).

### 2. CSGT & Chốt kiểm tra (`csgt/` — 6 mẫu LOD0 + 6 LOD1)
- **4 NPC CSGT nam/nữ:** `csgt_officer_male_directing.glb` (1.76 m), `csgt_officer_female_directing.glb` (1.64 m), `csgt_officer_male_clipboard.glb` (1.72 m), `csgt_officer_female_standing.glb` (1.61 m) — đều có LOD1 tương ứng trong `lod/`.
- **Phương tiện & Chốt trực:** `csgt_patrol_motorbike.glb` (2,176 tris | LOD1: 1,728), `csgt_checkpoint_booth.glb` (`CHỐT AN TOÀN GIAO THÔNG` + bàn sổ + cọc tiêu + rào chắn | LOD1: 300 tris).

### 3. Chi tiết đường phố, Trạm xăng & Mái kho (`street_details/` — 17 mẫu LOD0 + 7 LOD1)
- **Mặt đường, vỉa hè & thoát nước:** `curb_straight_4m.glb`, `curb_ramp_driveway.glb`, `drain_manhole_grate.glb` (nắp cống tròn + song thoát nước), `road_pothole_patch_decal.glb` (ổ gà + vá nhựa), `sidewalk_terrazzo_tile_4m.glb`.
- **Hạ tầng đô thị:** `utility_pole_wires_vn.glb` (+ LOD1), `street_lamp_modern_vn.glb` (+ LOD1), `prop_trash_bin_vn.glb`, `prop_street_fence_railing.glb`.
- **Đời sống vỉa hè & cây xanh:** `prop_street_vendor_cart.glb` (`CÀ PHÊ SỮA ĐÁ • NƯỚC MÍA` + LOD1), `prop_eatery_table_stools.glb` (bàn inox + 4 ghế nhựa đỏ/xanh), `prop_parked_motorbike_curved.glb` (+ LOD1), `prop_urban_tree_bush.glb` (+ LOD1), `prop_terracotta_planter.glb`, `prop_curved_canopy_awning.glb`.
- **Công trình chuyên biệt:** `prop_gas_station_canopy.glb` (`XĂNG DẦU PHỐ VIỆT` + 2 trụ bơm + LOD1), `prop_warehouse_loading_canopy.glb` (`KHO VẬN PHỐ VIỆT 24H` mái vòm thép + LOD1).

### 4. Bộ Texture PBR dùng chung (`textures/` — 512 đến 2048 px)
- **Mặt đường tileable:** `road_surface_old_albedo.png` (1024), `road_surface_new_albedo.png` (1024), `road_surface_wet_orm.png` (512 — vùng vũng nước roughness thấp 0.14 phản chiếu ánh sáng), `road_surface_normal.png` (1024).
- **Decal mặt đường (RGBA):** `road_decals_atlas_albedo.png` (1024 — ổ gà, vá nhựa, vết nứt/bụi, vũng nước).
- **Atlas 3D dùng chung:** `road_details_atlas_albedo.png` (2048×2048), `road_details_atlas_orm.png` (1024×1024), `road_details_atlas_normal.png` (1024×1024).

## Kiểm chứng & Bản quyền

- **52/52 file `.glb`** đã pass kiểm tra glTF 2.0 header, Blender re-import, pivot chân đất `(0, 0, 0)`, hướng `-Z`, node đèn (`LampRed`, `LampYellow`, `LampGreen`, `Countdown`), node khớp CSGT (`TorsoRoot`, `ArmLeft/Right`, `LegLeft/Right`), và node xe tuần tra (`BodyFrame`, `SteeringAssembly`, `WheelFront`, `WheelRear`).
- **Tổng dung lượng toàn gói:** **13.19 MiB** (tổng 52 file `.glb` = **8.25 MiB**; `textures/` PBR gốc = **4.4 MiB**).
- 100% tài sản tự tạo **CC0-1.0**, không dùng logo thật, không vũ khí, không lấy từ game thương mại. Xem [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).
