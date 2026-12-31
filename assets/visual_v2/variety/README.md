# Visual V2 — Bộ Asset Đa Dạng Phố, NPC & Xe Máy Hero Việt Nam (`assets/visual_v2/variety/`)

Bộ asset 3D **semi-realistic stylized Việt Nam** mở rộng cho **Shipper Simulator (Visual V2)**, tối ưu cho **Godot 4.8 Mobile (iPhone 13 Pro Max & Android cấu hình yếu)** — loại bỏ hoàn toàn kiểu khối hộp vuông Minecraft bằng kiến trúc bo vòm/mái cong có chiều sâu, nhân vật bo tròn tự nhiên theo giải phẫu và xe máy hero thân cong sắc nét.

## Ảnh Preview (Render Cycles trực tiếp từ các file `.glb` đã xuất)

| Phố Sài Gòn tổng hợp (mặt tiền mới + prop cũ + NPC + xe máy) | Lineup 12 mặt tiền Việt Nam đa dạng |
| :---: | :---: |
| ![Street Scene Preview](preview/variety_street_scene_preview.jpg) | ![12 Facades Lineup](preview/variety_facades_lineup.jpg) |

| Lineup 8 NPC đa dạng tuổi, giới tính, dáng người & trang phục | Cận cảnh 2 xe máy hero thân cong & rider tư thế tự nhiên |
| :---: | :---: |
| ![8 NPC Lineup](preview/variety_npc_lineup.jpg) | ![2 Hero Bikes Preview](preview/variety_hero_bikes_preview.jpg) |

## Quy ước kỹ thuật (Godot 4.8 Mobile)

- **Định dạng:** glTF 2.0 nhị phân (`.glb`), tự chứa texture PBR.
- **Đơn vị & Hệ trục:** Mét (`1 unit = 1 m`), Right-handed Y-up, **hướng tiến `-Z`**, **root pivot tại điểm tiếp xúc mặt đất `(0, 0, 0)`** (`|min Y| < 0.02 m`).
- **Texture Atlas PBR dùng chung (`textures/` — tối đa 1024 px, không dùng 4K):**
  - Kiến trúc (12 mặt tiền): `variety_buildings_atlas_albedo.png` (`1024×1024`), `variety_buildings_atlas_orm.png` (`512×512`), `variety_buildings_atlas_normal.png` (`512×512`).
  - Nhân vật & Xe máy (8 NPC + 2 xe hero): `variety_characters_bikes_atlas_albedo.png` (`1024×1024`), `variety_characters_bikes_atlas_orm.png` (`512×512`), `variety_characters_bikes_atlas_normal.png` (`512×512`).
- **LOD đầy đủ:** Toàn bộ **22 asset LOD0** đều có bản **`lod/*_lod1.glb`** nhẹ tương ứng (tổng 44 file `.glb`).
- **Tổng dung lượng toàn bộ `assets/visual_v2/variety/`:** **9.27 MiB** (đạt mục tiêu **≤ 10 MiB**; tổng 44 file `.glb` = **8.05 MiB**).

## 1. 12 Mặt Tiền Đa Dạng (`buildings/` + `lod/`)

| File | Chủng loại | Kích thước X × Y × Z | LOD0 / LOD1 (tris) | Đặc điểm kiến trúc |
| :--- | :--- | :---: | :---: | :--- |
| `facade_nha_cu_phap_2f.glb` | Nhà cũ Pháp-Việt (2T) | 5.3 × 9.5 × 8.9 m | 1,632 / 116 | Tường vàng nghệ, cửa vòm lá sách xanh, trụ tròn, mái ngói đỏ |
| `facade_nha_moi_hien_dai_4f.glb` | Nhà mới hiện đại (4T) | 5.4 × 14.0 × 9.5 m | 2,184 / 36 | Trắng ngà + kính lớn + lam gỗ đứng + ban công bo góc + pergola |
| `facade_nha_ong_ban_cong_3f.glb` | Nhà ống Sài Gòn (3T) | 4.2 × 12.2 × 9.4 m | 1,712 / 36 | Mặt tiền hẹp 4 m, cửa sắt xếp, gạch bông gió, bồn nước inox sân thượng |
| `facade_nha_ong_gac_lung_2f.glb` | Nhà ống gác lửng (2T) | 4.5 × 8.5 × 9.3 m | 862 / 32 | Tường xanh pastel + gạch tầng trệt, cửa vòm gác lửng, mái hiên cong |
| `facade_cho_truyen_thong_1f.glb` | Chợ truyền thống (1T) | 9.1 × 6.7 × 10.6 m | 1,256 / 136 | Mái vòm tôn cong, cổng vòm `CHỢ TÂN PHÚ`, 3 gian sạp trái cây |
| `facade_tap_hoa_goc_2f.glb` | Tạp hóa góc phố (2T) | 5.1 × 8.1 × 9.6 m | 1,306 / 96 | `TẠP HÓA CÔ HẠNH`, kệ hàng đa sắc, tủ mát nước ngọt, mái hiên cong |
| `facade_ngan_hang_3f.glb` | Ngân hàng (3T) | 6.6 × 11.9 × 9.7 m | 976 / 96 | Đá granite + 4 cột tròn viền vàng, buồng `ATM 24/7`, kính xanh |
| `facade_cua_hang_xe_may_2f.glb` | Cửa hàng xe máy (2T) | 7.0 × 8.2 × 10.0 m | 546 / 96 | `XE MÁY THÀNH ĐẠT`, showroom kính rộng + khoang sửa xe cửa cuốn |
| `facade_kho_hang_logistics_1f.glb` | Kho hàng logistics (1T) | 8.8 × 6.8 × 11.1 m | 654 / 148 | Tôn sóng công nghiệp, mái vòm thép, 2 cửa xuất nhập, cọc tiêu & kiện hàng |
| `facade_cong_hem_nha_lien_ke_2f.glb` | Cổng hẻm + 2 nhà liền kề | 6.0 × 7.2 × 9.0 m | 1,544 / 108 | Lòng hẻm mở 2.2 m đi xuyên được, vòm `HẺM 86 - KHU PHỐ VĂN HÓA` |
| `facade_hem_quan_an_nho_2f.glb` | Quán ăn trong hẻm (2T) | 4.9 × 8.5 × 9.5 m | 1,286 / 104 | `BÚN BÒ & CÀ PHÊ HẺM`, tủ phở inox, bàn ghế thấp vỉa hè, mái hiên cong |
| `facade_nha_pho_tiem_banh_3f.glb` | Nhà phố tân cổ điển (3T) | 5.2 × 11.9 × 9.8 m | 2,074 / 96 | `TIỆM BÁNH HƯƠNG XƯA`, cửa vòm 2 tầng, chóp vòm tân cổ điển |

## 2. 8 NPC Bo Tròn Tự Nhiên (`npc/` + `lod/`)

Toàn bộ 8 NPC sử dụng hình khối loft elip bo tròn mượt (đầu oval có khuôn mặt biểu cảm, tay/chân/thân người thuôn tự nhiên, không vuông kiểu Minecraft) và giữ cấu trúc node tách khớp tương thích PR #20 (`TorsoRoot`, `ArmLeft`, `ArmRight`, `LegLeft`, `LegRight`):

- `npc_ba_ngoai_cho.glb` (1.54 m, 1,864 / 1,130 tris) — Bà ngoại đi chợ, dáng nhỏ hơi khom, tóc búi bạc, áo bà ba hoa mận, giỏ mây.
- `npc_ong_chu_huu_tri.glb` (1.66 m, 1,684 / 1,012 tris) — Ông chú hưu trí, tóc bạc, đeo kính, sơ mi kem + quần kaki + gậy đi bộ.
- `npc_nu_van_phong.glb` (1.63 m, 2,016 / 1,282 tris) — Nữ văn phòng dáng mảnh, tóc ngang vai, áo blouse hồng phấn, chân váy navy, túi xách.
- `npc_nam_cong_so.glb` (1.74 m, 1,688 / 972 tris) — Nam công sở trung niên, đeo kính, sơ mi xanh nhạt, quần tây xám, cặp táp.
- `npc_co_ban_hang_rong.glb` (1.60 m, 1,832 / 1,068 tris) — Cô bán hàng rong đội nón lá, áo chống nắng xanh bạc hà, túi tote.
- `npc_chu_tho_xay_kho.glb` (1.75 m, 1,870 / 1,202 tris) — Chú thợ kho dáng vạm vỡ, mũ lưỡi trai, áo polo cam, quần bảo hộ navy.
- `npc_nu_sinh_vien.glb` (1.59 m, 2,024 / 1,192 tris) — Nữ sinh viên tóc buộc đuôi ngựa, áo thun san hô, quần short denim, balo.
- `npc_nam_thanh_nien_the_thao.glb` (1.78 m, 1,828 / 1,052 tris) — Nam thanh niên thể thao, tóc rối hiện đại, tai nghe cổ, áo khoác rêu & sneaker trắng.

## 3. 2 Xe Máy Hero Nâng Cấp (`player/` + `lod/`)

Giữ nguyên **100% cấu trúc node, tên node, local pivot và 4 animation glTF (`idle`, `ride`, `turn_left`, `turn_right`) theo PR #20** để gắn trực tiếp vào controller hiện có mà không cần sửa code:

```text
PlayerDeliveryScooter / PlayerUnderboneBike  (root pivot: 0, 0, 0)
└── BodyFrame                                (pivot: 0, 0, 0)
    ├── SteeringAssembly                     (pivot cổ lái: scooter 0,0.94,-0.50 | underbone 0,0.92,-0.52)
    │   └── WheelFront                       (pivot trục bánh trước, xoay quanh X)
    ├── WheelRear                            (pivot trục bánh sau, xoay quanh X)
    ├── RiderShipper                         (pivot hông trên yên, tay nắm chuẩn ghi-đông)
    └── CargoBox                             (pivot baga sau 0, 0.78, 0.68)
```

- `player/player_scooter_hero_v2.glb` (5,256 tris | LOD1: 4,048 tris): Tay ga giao hàng trắng ngọc-xanh lục thân cong khí động học, vành 5 chấu + đĩa phanh đục lỗ & heo dầu vàng, gương cong, đèn LED, giá điện thoại GPS, shipper ngồi tư thế tự nhiên, thùng `GIAO NHANH 24H`, biển số hư cấu `59-S2 686.86`.
- `player/player_underbone_hero_v2.glb` (5,392 tris | LOD1: 4,128 tris): Xe số thể thao đỏ-xanh navy yếm cong chữ V, bánh lớn 17 inch + đĩa phanh & heo dầu đỏ, phuộc đôi chrome, ống xả vểnh, đèn pha + kính chắn gió khói, shipper áo cam ngồi chuẩn tư thế, thùng `SHIPPER VIỆT`, biển số hư cấu `59-H1 999.26`.

## Kiểm chứng & Bản quyền

- Tất cả **44 file `.glb`** đã pass kiểm tra glTF 2.0 header, Blender re-import, kích thước thực tế, ground contact pivot `(0, 0, 0)`, hướng `-Z`, độ phân giải texture ≤ 1024 px, node/pivot & animation chuẩn PR #20, và tổng dung lượng gói **9.27 MiB ≤ 10 MiB** (chi tiết trong [`manifest.json`](manifest.json)).
- 100% asset gốc **CC0-1.0**, thương hiệu & biển số hư cấu 100%. Xem [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).
