# Visual V2 — Bộ Asset Phố Sài Gòn Modular (`assets/visual_v2/street/`)

Bộ asset 3D modular nhà phố & đường phố Sài Gòn tối ưu cho **Godot 4.8 Mobile (Android/iOS, offline)**, thay thế các khối hộp cơ bản bằng mặt tiền kiến trúc có chiều sâu thật (cửa cuốn, mái hiên di động, ban công lan can sắt, cửa lá sách gỗ, gạch bông gió, cục nóng máy lạnh, bồn nước inox sân thượng, cột điện & dây điện võng, cổng hẻm, xe bánh mì, cây xanh vỉa hè).

## Ảnh Preview Đoạn Phố

| Góc nhìn tầm phố (`preview/saigon_street_preview.jpg`) | Tổng quan dãy nhà modular (`preview/saigon_catalog_overview.jpg`) |
| :---: | :---: |
| ![Saigon Street Preview](preview/saigon_street_preview.jpg) | ![Saigon Catalog Overview](preview/saigon_catalog_overview.jpg) |

## Quy ước kỹ thuật (Godot 4.8 Mobile)

- **Định dạng:** glTF 2.0 nhị phân (`.glb`), tự chứa texture PBR để import trực tiếp vào Godot không lỗi đường dẫn.
- **Đơn vị:** Mét (`1 unit = 1 m`), tỷ lệ thực tế Sài Gòn (mặt tiền nhà ống rộng 4.0–5.0 m, kho nhỏ 8.0 m, cao 5.9–14.1 m).
- **Hệ trục & Hướng:** Right-handed Y-up, **mặt tiền hướng `-Z`**, **pivot ở chân tâm đáy `(0, 0, 0)`** (`min Y = 0.0`).
- **Texture Atlas PBR dùng chung (`textures/`):**
  - `textures/vietnam_street_atlas_albedo.png` — `1024×1024` (32 vật liệu kiến trúc Sài Gòn + 10 biển hiệu tiếng Việt hư cấu có dấu rõ nét).
  - `textures/vietnam_street_atlas_orm.png` — `512×512` (R = AO, G = Roughness, B = Metallic).
  - `textures/vietnam_street_atlas_normal.png` — `512×512` (tangent-space Normal map).
  - Không dùng texture 4K; toàn bộ texture nhúng trong `.glb` đều ≤ 1024 px.
  - *Mẹo tối ưu draw call / VRAM trong Godot:* Có thể tạo 1 `StandardMaterial3D` dùng chung 3 file trong `textures/` và gán qua Material Override / Import script để toàn bộ dãy phố dùng chung 1 bộ texture trên GPU.
- **LOD:** Toàn bộ 10 mẫu nhà phố đều có bản `lod/*_lod1.glb` siêu nhẹ (32–72 tam giác) dùng cho các block xa.

## Cấu trúc thư mục

- `buildings/` — 10 mẫu nhà phố & kho nhỏ modular (LOD0)
- `lod/` — 10 bản LOD1 nhẹ tương ứng cho các mẫu nhà
- `props/` — 13 prop đường phố, hẻm, điện, cây xanh, vỉa hè & 3 prop thích nghi từ KayKit City Builder Bits (CC0)
- `textures/` — Bộ PBR texture atlas gốc dùng chung (1024 / 512 px)
- `preview/` — Ảnh render Cycles kiểm chứng đoạn phố Sài Gòn
- `manifest.json` — Metadata chi tiết từng asset (kích thước X/Y/Z, pivot, số tam giác, vật liệu, nguồn, license)
- `THIRD_PARTY_NOTICES.md` — Ghi nhận nguồn và bản quyền CC0 1.0 đã xác minh

## Danh mục Asset & Thống kê

Chi tiết đầy đủ (kích thước chính xác từng mm, vertices, materials, file size, nguồn & license) xem tại [`manifest.json`](manifest.json).

### 1. Nhà phố & Kho nhỏ Modular (`buildings/` — 10 mẫu)

| File | Kích thước X × Y × Z | Tam giác (LOD0 / LOD1) | Dung lượng LOD0 | Đặc điểm chính |
| :--- | :---: | :---: | :---: | :--- |
| `buildings/shophouse_com_tam_3f.glb` | 4.60 × 11.70 × 8.72 m | 1,114 / 72 | 342.2 KiB | Quán Cơm Tấm Cô Ba (3 tầng), mái hiên sọc đỏ-vàng, tủ kính, cửa cuốn, ban công + bồn cây, mái tôn sân thượng, bồn nước inox |
| `buildings/shophouse_banh_mi_2f.glb` | 4.44 × 7.95 × 8.45 m | 618 / 68 | 308.8 KiB | Quán Bánh Mì Sài Gòn (2 tầng), tường vàng nghệ + gạch tầng trệt, cửa lá sách xanh, mái ngói đỏ |
| `buildings/shophouse_cafe_hem_3f.glb` | 5.14 × 10.98 × 8.72 m | 1,150 / 72 | 344.7 KiB | Cà Phê Hẻm Xưa (3 tầng), mặt tiền lam gỗ kính ấm, 2 ban công, gạch bông gió, cửa lá sách nâu |
| `buildings/shophouse_tap_hoa_3f.glb` | 4.60 × 11.70 × 8.72 m | 1,174 / 72 | 346.3 KiB | Tạp Hóa Minh Tâm (3 tầng), tường xanh bạc hà, mái hiên xanh-trắng, cửa cuốn, 2 cục nóng máy lạnh |
| `buildings/shophouse_pho_bo_4f.glb` | 4.64 × 14.08 × 9.22 m | 1,402 / 72 | 361.9 KiB | Phở Bò Gia Truyền (4 tầng), tường gạch cam đất, tầng 4 giật cấp, 2 ban công, bồn nước inox |
| `buildings/shophouse_nha_thuoc_3f.glb` | 5.14 × 11.18 × 8.72 m | 1,186 / 72 | 347.2 KiB | Nhà Thuốc An Bình (3 tầng), mặt tiền ốp gạch + kính hiện đại, lam bê tông đứng |
| `buildings/shophouse_sua_xe_2f.glb` | 5.44 × 7.90 × 8.95 m | 618 / 68 | 308.8 KiB | Sửa Xe Tấn Phát (2 tầng), cửa cuốn rộng, mái hiên xanh, mái tôn nghiêng |
| `buildings/shophouse_tra_sua_4f.glb` | 4.14 × 13.73 × 8.42 m | 1,210 / 72 | 348.8 KiB | Trà Sữa & Sinh Tố Mây (4 tầng), nhà ống hẹp hiện đại, lam gỗ dọc, tầng 4 giật cấp |
| `buildings/nha_ong_dan_cu_3f.glb` | 4.44 × 10.85 × 8.33 m | 908 / 44 | 328.6 KiB | Nhà ống dân cư (3 tầng), cửa sắt xếp, tường xanh pastel, gạch bông gió, mái ngói đỏ |
| `buildings/kho_nho_giao_hang_1f.glb` | 8.44 × 5.90 × 9.85 m | 176 / 32 | 278.5 KiB | Kho Giao Hàng Khu B (1 tầng), cửa cuốn công nghiệp rộng, cọc tiêu an toàn, thùng hàng, mái tôn |

### 2. Prop Đường phố, Hẻm & CC0 (`props/` — 13 mẫu)

- **Hẻm & Hạ tầng điện:** `prop_hem_archway.glb` (Cổng Hẻm 142 — Khu Phố Văn Hóa), `prop_power_pole_saigon.glb` (trụ điện bê tông + cuộn dây viễn thông + đèn đường), `prop_wire_span_8m.glb` (bó dây điện võng 8 m).
- **Quán vỉa hè & Phụ kiện mặt tiền:** `prop_banh_mi_cart.glb` (xe bánh mì Sài Gòn), `prop_awning_modular.glb` (mái hiên rời 4 m), `prop_ac_unit_wall.glb` (cục nóng máy lạnh rời), `prop_signboard_vertical.glb` (biển hiệu đứng 2 mặt).
- **Cây xanh & Vỉa hè:** `prop_street_tree_saigon.glb` (cây xanh vỉa hè quét vôi gốc + bồn cây bê tông), `prop_sidewalk_4m.glb` (vỉa hè gạch terrazzo 4×3 m + nắp cống), `prop_sidewalk_corner.glb` (góc vỉa hè bo dốc 3×3 m).
- **Prop thích nghi từ KayKit City Builder Bits 1.0 (CC0 1.0):** `prop_kaykit_dumpster_cc0.glb`, `prop_kaykit_bench_cc0.glb`, `prop_kaykit_delivery_crates_cc0.glb`.

## Kiểm chứng & Bản quyền

- Tất cả 33 file `.glb` đã được kiểm tra header glTF 2.0, độ phân giải texture (≤ 1024 px), re-import hợp lệ qua Blender glTF importer, và pivot chân đáy (`|min Y| < 0.02 m`).
- Toàn bộ biển hiệu tiếng Việt là **hư cấu 100%**, không sao chép thương hiệu thật hay tài nguyên có bản quyền. Xem chi tiết tại [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).
