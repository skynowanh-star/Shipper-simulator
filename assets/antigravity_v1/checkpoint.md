# Checkpoint — Shipper Simulator AAA 3D Asset Pack (`assets/antigravity-v1`)

**Nhánh bàn giao:** `assets/antigravity-v1` (tách từ `main`, KHÔNG merge `main`, KHÔNG sửa gameplay/map/save/collision/GPS, KHÔNG kích hoạt CI/build)  
**Tỷ lệ / Hệ trục:** `1.0 unit = 1.0 mét` | glTF 2.0 / Godot 4 Mobile: `+Y` up, `-Z` forward, `+X` right | Pivot tâm đáy `min_y ≈ 0.0`

## Tối ưu hóa tách & loại trùng texture (Deduplication)
- **Trước (GLB nhúng texture PNG trùng lặp):** `1,788.94 MB` (228 GLB)
- **Sau (GLB trỏ URI tương đối ra `materials/` dùng chung):** **`13.69 MB`** (giảm **`99.23%`**!)
  - `models/` (76 LOD0 GLB): `7.3 MB`
  - `lod/` (152 LOD1/LOD2 GLB): `7.0 MB`
  - `materials/` (44 bộ PBR gốc: giữ nguyên **1024×1024** cho 26 bộ chính, 512×512 cho 18 crop biển hiệu/cửa, chỉ giữ `albedo.png` + `normal.png` + `orm.png` + `material.json`): `90 MB`
  - `materials/_shared_variants/` (2 bản ORM bake duy nhất): `288 KB`
  - `animations/` (10 clip riêng + `shared_humanoid_rig.glb` tích hợp NLA): `2.5 MB`
  - `previews/` (39 ảnh render 3D Cycles thật dạng JPEG q90 kèm `.gdignore` để Godot bỏ qua): `7.8 MB`
- **Đã loại trừ khỏi nhánh git:** Không đưa `references/` (532 PNG concept/6 góc dung lượng lớn), không đưa `.zip`, không đưa `.godot/` hay `.import`.

## Kết quả import thực tế trên Godot `4.8-stable` Mobile (`--headless --import`)
- **Phiên bản:** `4.8-stable (official)` (`renderer = mobile`, `etc2_astc = true`)
- **Import log errors (`ERROR:` / `SCRIPT ERROR:`):** **`0`**
- **Tải & khởi tạo GLB thực tế:**
  - `models/` (LOD0): **76 / 76**
  - `lod/` (LOD1 + LOD2): **152 / 152**
  - `animations/`: **11 / 11** (`shared_humanoid_rig.glb` chứa đủ **10 clips**)
- **Kiểm tra texture ngoài qua URI tương đối trong GLB:**
  - `textured_mat_slots_ok`: **330** slot nạp thành công (**`null_tex_errors = 0`**)
  - `albedo_1024px_slots`: **300** slot xác nhận đúng **1024×1024 px**
- **Kiểm tra rig / pivot:**
  - Xe máy (`SteeringFork`, `WheelFront`, `WheelRear`): **8 / 8**
  - Ô tô / Van / Tải (`SteerFL`, `SteerFR`, `WheelFL`, `WheelFR`, `WheelRL`, `WheelRR`): **10 / 10**
  - NPC (`Skeleton3D` 24 xương): **12 / 12**
- **Lưu ý nén VRAM khi tích hợp:** File `.png.import` mặc định do Godot sinh tự động là `compress/mode=0` (Lossless). Khi tích hợp vào gameplay chính thức, khuyến nghị chuyển `materials/**/*.png` sang **VRAM Compressed (`compress/mode=2`, ETC2/ASTC)** để tối ưu RAM/GPU thiết bị iOS/Android.

## Ghi chú nguồn gốc (Provenance)
- **13 bộ texture PBR gốc** + **18 panel crop** (biển hiệu tiếng Việt, cửa/chớp Pháp cổ) được tạo từ **Gemini Nano Banana (`gemini-nano-banana-3`)**.
- Sau 13 texture đó model ảnh hết quota (`retry after ~4h58m`), nên 13 bộ PBR còn lại được tạo procedural bằng NumPy/SciPy/PIL (`albedo/normal/orm`).
- Chi tiết đầy đủ trong `licenses/LICENSES.md` và `licenses/ASSET_PROVENANCE.json`.

## Ghi chú animation
- 10 clip (`anim_idle`, `anim_walk`, `anim_run`, `anim_turn`, `anim_talk`, `anim_pickup_package`, `anim_deliver_package`, `anim_mount_bike`, `anim_dismount_bike`, `anim_ride_bike`) có contact sheet render thật tại `previews/animations/`.
- Ở frame cúi sâu của `anim_pickup_package` giày có nhấc nhẹ ~10cm; `anim_turn` báo `min_toe_z_m=-0.1` khi xoay root 90°; `mount/dismount` trigger heuristic `bad_knee_frames=11` khi vung chân qua yên xe. Có thể thêm `SkeletonIK3D` nhẹ trong Godot khi tích hợp.
