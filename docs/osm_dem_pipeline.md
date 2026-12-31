# Quy trình nhập `.osm` + DEM tĩnh sang Zone Godot (Offline Bake Pipeline)

> **Nguyên tắc bắt buộc:** Tuyệt đối **không** parse file `.osm` / `.osm.pbf` hoặc ảnh độ cao GeoTIFF/HGT trực tiếp lúc mở app trên thiết bị di động. Mọi bước đọc GIS đều chạy **offline trước khi build**, xuất ra scene/mesh tĩnh (`res://scenes/zones/map_<zone>.tscn`) tuân thủ hợp đồng `scripts/zone.gd`.

---

## 1. Kiến trúc tổng quan

```text
[Offline / Dev Machine hoặc CI]                    [Runtime trong App Mobile]
raw_gis/<zone>.osm   ─┐
                      ├─► bake tool (offline) ──► scenes/zones/map_<zone>.tscn
raw_gis/<zone>_dem.* ─┘   (chiếu mét, cắt lưới,    (StaticBody3D + ArrayMesh +
                           gộp vật liệu, sinh       MultiMesh + hằng tọa độ điểm dừng)
                           collider & rào biên)            │
                                                           ▼
                                                  Main.load_zone("<zone>")
                                                  Dùng chung Player + OrderManager + HUD
```

- Thư mục dữ liệu nguồn `raw_gis/` (nếu dùng ở giai đoạn sau) phải liệt kê trong `.gitignore`, **không** đóng gói vào APK/AAB/IPA.
- Khi vào game, Godot chỉ `load("res://scenes/zones/map_<zone>.tscn").instantiate()`, giữ thời gian khởi động nhanh và không tốn RAM parse XML trên iOS/LiveContainer & Android tầm trung.

---

## 2. Đầu vào chuẩn bị (Offline)

1. **Bản đồ đường & POI (`.osm` / `.osm.pbf`)**
   - Cắt hộp giới hạn (bounding box) vừa đủ vùng chơi (ví dụ `240 m × 240 m` cho nông thôn hoặc `400 m × 400 m` cho đèo miền núi) từ Overpass API hoặc Geofabrik.
   - Chỉ giữ các tag cần cho gameplay:
     - Đường giao thông: `highway=primary|secondary|tertiary|residential|service|unclassified|track`.
     - Mặt nước / cầu (tùy chọn): `waterway=*`, `bridge=yes`.
     - Công trình / điểm giao nhận gợi ý: `building=*`, `shop=*`, `amenity=*`.
2. **Mô hình số độ cao tĩnh (DEM)**
   - Nguồn: SRTM 30 m (`.hgt`) hoặc Copernicus GLO-30 / ALOS AW3D30 (`.tif` đơn kênh độ cao mét).
   - Với `map_city` và `map_rural` đồng bằng có thể dùng mặt phẳng `y = 0` hoặc nhấp nhô nhẹ; với `map_mountain` lấy mẫu lưới DEM đã làm mượt (Gaussian/bilinear) để tránh gờ gãy làm nảy `CharacterBody3D`.

---

## 3. Các bước Bake sang `map_<zone>.tscn`

### Bước 1 — Quy chiếu tọa độ WGS84 sang mét cục bộ
Chọn tâm vùng chơi `(lat0, lon0)` và cao độ gốc `h0 = dem(lat0, lon0)`, quy đổi mỗi điểm `(lat, lon)` sang không gian Godot (`+X` Đông, `-Z` Bắc, `+Y` Cao độ):

- `x = (lon - lon0) * cos(rad(lat0)) * 111320.0`
- `z = -(lat - lat0) * 110540.0`
- `y = sample_dem_bilinear(lat, lon) - h0`

Kẹp toàn bộ hình học vào hộp `[-extent, +extent]` của Zone.

### Bước 2 — Dựng mặt địa hình & va chạm
- Lấy mẫu lưới cao độ bước `4 m – 8 m`, sinh một `ArrayMesh` địa hình duy nhất dùng vật liệu `StandardMaterial3D` nhám (`roughness >= 0.85`, tắt bóng đổ động).
- Sinh `StaticBody3D` mặt đất bằng `HeightMapShape3D` hoặc `ConcavePolygonShape3D` khớp chính xác đỉnh mesh, đảm bảo xe luôn `is_on_floor()` ổn định với `floor_snap_length = 0.25` của `player.tscn`.

### Bước 3 — Dựng dải đường, rào biên & biển cảnh báo
- Từ polyline `highway=*`, làm mượt khúc cua (Chaikin/Catmull-Rom bán kính tối thiểu `>= 6 m`), extrude mặt đường rộng `6 m – 9 m` đặt cao hơn mặt địa hình `0.02 m` để tránh z-fighting.
- Gộp toàn bộ mặt đường cùng loại vào **một** `ArrayMesh`; vạch kẻ đường và cọc tiêu đèo gom vào **một** `MultiMeshInstance3D`.
- Dọc biên `±extent` (và mép vực sâu với `map_mountain`), sinh `StaticBody3D` rào chắn cao `>= 2.4 m` kèm biển cảnh báo `⚠ HẾT ĐƯỜNG` giống `city.gd` để xe không bao giờ lọt khỏi vùng chơi.

### Bước 4 — Đóng gói điểm dừng & hợp đồng `Zone`
Scene xuất ra đặt tại `res://scenes/zones/map_<zone>.tscn`, node gốc gắn script kế thừa `res://scripts/zone.gd` (hoặc dùng trực tiếp `zone.gd` với dữ liệu tĩnh):

| Thành phần `Zone` | Yêu cầu cho scene đã bake |
|---|---|
| `zone_id` | `"city"` / `"rural"` / `"mountain"` khớp khóa trong `Config.ZONES` |
| `get_extent() -> float` | Nửa cạnh vùng chơi (m); `Main` tự đồng bộ `Player.play_limit = extent - Config.BOUNDS.margin` |
| `get_spawn() -> Transform3D` | Vị trí đặt xe trên mặt đường gần tâm, hướng `-Z` theo tiếp tuyến đường |
| `get_stop_positions() -> PackedVector3Array` | Tối thiểu 8 điểm dừng (`0..3` điểm lấy hàng, `4..7` điểm giao) nằm sát lề đường, độ dốc ngang `< 8°` |
| `has_traffic() -> bool` | `true` nếu Zone có lưới đèn/AI/CSGT tương thích; `false` với đường quê/đèo chưa bật đèn đỏ |
| `set_rain_wetness(bool)` | Đổi độ nhám/màu mặt đường khi mưa (an toàn nếu để trống) |

---

## 4. Ngân sách kỹ thuật & nghiệm thu trước khi bật `ready = true`

- **Ngân sách Mobile:** tổng tam giác toàn Zone `<= 35k`, số draw call tĩnh `<= 80`, không dùng texture ngoài nặng hoặc shader phức tạp, kích thước file `.tscn`/`.res` mỗi Zone `<= 1.5 MB`.
- **Kiểm toàn vẹn vật lý:** giữ nguyên 100% thông số `Config.VEHICLE` (`max_speed = 17.0`, `accel = 7.5`, v.v.); kiểm tra leo dốc tối đa trên `map_mountain` (`<= 14°`) để xe ga lên mượt không trượt lùi.
- **Kiểm thử tự động:** chạy `godot --headless --path . --import`, giữ nguyên `24/24` trong `tests/smoke.tscn`, `28/28` trong `tests/mobile_controls.tscn` và toàn bộ kiểm thử Zone trong `tests/phase2.tscn` trước khi chuyển `Config.ZONES[zone].ready = true`.
