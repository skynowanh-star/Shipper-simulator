# Visual V2 — Bộ Asset Xe Máy, Shipper, Phương Tiện & NPC Việt Nam (`assets/visual_v2/vehicles/`)

Bộ asset 3D phương tiện giao thông & nhân vật mang đặc trưng đường phố Việt Nam, tối ưu cho **Godot 4.8 Mobile (iPhone 13 Pro Max & Android cấu hình yếu)**.

## Ảnh Preview (Render Cycles từ file `.glb` đã xuất)

| Xe máy người chơi, Shipper & Thùng hàng (`preview/player_bikes_hero_preview.jpg`) | Đội hình phương tiện AI & 3 kiểu NPC (`preview/vehicles_npc_lineup_preview.jpg`) |
| :---: | :---: |
| ![Player Bikes Hero Preview](preview/player_bikes_hero_preview.jpg) | ![Vehicles & NPC Lineup](preview/vehicles_npc_lineup_preview.jpg) |

## Quy ước kỹ thuật (Godot 4.8 Mobile)

- **Định dạng:** glTF 2.0 nhị phân (`.glb`), tự chứa texture PBR.
- **Đơn vị:** Mét (`1 unit = 1 m`).
- **Hệ trục & Pivot:** Right-handed Y-up, **hướng tiến `-Z`**, **root pivot tại điểm tiếp xúc mặt đất `(0, 0, 0)`** (`min Y = 0.0`).
- **Texture Atlas PBR dùng chung (`textures/`):**
  - `textures/vietnam_vehicles_atlas_albedo.png` — `1024×1024` (sơn xe, kim loại, cao su, kính, trang phục, nón lá, biển số hư cấu `59-X1 888.88` & `51D-456.78`, đồ họa thùng hàng `GIAO NHANH 24H` / `SHIPPER VIỆT`, xe tải `VẬN TẢI PHỐ VIỆT`, màn hình GPS điện thoại).
  - `textures/vietnam_vehicles_atlas_orm.png` — `512×512` (R = AO, G = Roughness, B = Metallic).
  - `textures/vietnam_vehicles_atlas_normal.png` — `512×512` (Normal map).
  - Không dùng texture 4K; toàn bộ texture nhúng trong `.glb` ≤ 1024 px.

## Cấu trúc Node & Animation cho Xe Người Chơi

Cả 2 mẫu xe người chơi (`player/player_delivery_scooter.glb` & `player/player_underbone_bike.glb`) đều tách node rõ ràng với pivot chuẩn animation:

```text
PlayerDeliveryScooter / PlayerUnderboneBike  (root pivot: 0, 0, 0)
└── BodyFrame                                (pivot: 0, 0, 0 — khung, yếm, yên, đèn hậu, ống xả, biển số)
    ├── SteeringAssembly                     (pivot cổ lái: 0, 0.94, -0.50 — ghi-đông, gương, đèn pha, giá điện thoại GPS, phuộc trước)
    │   └── WheelFront                       (pivot trục bánh trước, xoay quanh cục bộ X để lăn bánh)
    ├── WheelRear                            (pivot trục bánh sau, xoay quanh cục bộ X để lăn bánh)
    ├── RiderShipper                         (pivot hông trên yên — shipper đội mũ bảo hiểm kính râm, áo khoác, tay nắm ghi-đông)
    └── CargoBox                             (pivot baga sau — thùng giữ nhiệt, có thể ẩn/hiện hoặc thay đổi)
```

- **Animation glTF tích hợp sẵn (import tự động vào `AnimationPlayer` của Godot 4.8):**
  - `idle`: rung máy nhẹ + nhịp thở tài xế.
  - `ride`: xoay 360° bánh trước & bánh sau quanh trục `X` + nhún giảm xóc nhẹ.
  - `turn_left` / `turn_right`: xoay `SteeringAssembly` ±20° và nghiêng thân xe ±10°.

## Danh mục Asset & Thống kê

Chi tiết từng node, local pivot (Godot), materials, textures, nguồn & license xem tại [`manifest.json`](manifest.json).

| File | Kích thước X × Y × Z | Tam giác | Dung lượng | Animation | Mesh Nodes |
| :--- | :---: | :---: | :---: | :---: | :--- |
| `player/player_delivery_scooter.glb` | 0.75 × 1.65 × 1.82 m | 2,964 | 339.8 KiB | `idle`, `ride`, `turn_left`, `turn_right` | `BodyFrame`, `SteeringAssembly`, `WheelFront`, `WheelRear`, `RiderShipper`, `CargoBox` |
| `player/player_underbone_bike.glb` | 0.75 × 1.67 × 1.89 m | 3,048 | 345.4 KiB | `idle`, `ride`, `turn_left`, `turn_right` | `BodyFrame`, `SteeringAssembly`, `WheelFront`, `WheelRear`, `RiderShipper`, `CargoBox` |
| `traffic/ai_motorbike_commuter.glb` | 0.63 × 1.55 × 1.72 m | 776 | 104.8 KiB | — | `BodyFrame`, `WheelFront`, `WheelRear`, `RiderCommuter` |
| `traffic/ai_sedan_vietnam.glb` | 1.96 × 1.42 × 4.39 m | 748 | 100.2 KiB | — | `BodyFrame`, `WheelFL`, `WheelFR`, `WheelRL`, `WheelRR` |
| `traffic/ai_hatchback_kaykit_cc0.glb` | 2.04 × 1.79 × 3.92 m | 1,194 | 67.9 KiB | — | `car_hatchback` + 4 wheel nodes (CC0 KayKit) |
| `traffic/ai_delivery_truck_small.glb` | 2.10 × 2.35 × 4.83 m | 772 | 177.7 KiB | — | `BodyFrame`, `WheelFL`, `WheelFR`, `WheelRL`, `WheelRR` |
| `npc/npc_pedestrian_office.glb` | 0.57 × 1.76 × 0.37 m | 896 | 115.9 KiB | — | `TorsoRoot`, `ArmLeft`, `ArmRight`, `LegLeft`, `LegRight` |
| `npc/npc_pedestrian_non_la.glb` | 0.57 × 1.77 × 0.49 m | 884 | 114.0 KiB | — | `TorsoRoot`, `ArmLeft`, `ArmRight`, `LegLeft`, `LegRight` |
| `npc/npc_pedestrian_student.glb` | 0.56 × 1.74 × 0.43 m | 896 | 115.7 KiB | — | `TorsoRoot`, `ArmLeft`, `ArmRight`, `LegLeft`, `LegRight` |
| `props/cargo_box_thermal_green.glb` | 0.49 × 0.52 × 0.47 m | 136 | 137.0 KiB | — | `cargo_box_thermal_green` |
| `props/cargo_box_thermal_orange.glb` | 0.49 × 0.52 × 0.47 m | 136 | 137.0 KiB | — | `cargo_box_thermal_orange` |
| `lod/player_delivery_scooter_lod1.glb` | 0.69 × 1.65 × 1.82 m | 1,268 | 139.1 KiB | — | 6 nodes (LOD1) |
| `lod/player_underbone_bike_lod1.glb` | 0.69 × 1.66 × 1.89 m | 1,288 | 140.4 KiB | — | 6 nodes (LOD1) |
| `lod/ai_sedan_vietnam_lod1.glb` | 1.88 × 1.42 × 4.39 m | 468 | 82.1 KiB | — | 5 nodes (LOD1) |
| `lod/ai_delivery_truck_small_lod1.glb` | 1.95 × 2.34 × 4.82 m | 420 | 78.7 KiB | — | 5 nodes (LOD1) |

## Kiểm chứng & Bản quyền

- Tất cả 15 file `.glb` đã pass kiểm tra glTF 2.0 header, độ phân giải texture ≤ 1024 px, ngưỡng tam giác (xe người chơi ≤ 5,000 tris; mỗi AI xe/NPC trong 500–1,500 tris), re-import sạch qua Blender glTF importer và đúng pivot tiếp đất `(0, 0, 0)`.
- Toàn bộ tên hãng vận tải, biển số, đồ họa thùng hàng là **hư cấu 100%**. Chi tiết bản quyền CC0 xem tại [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).
