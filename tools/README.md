# Offline OSM + DEM → GLB (Phase GIS, độc lập)
Công cụ Python 3.10+ (chỉ thư viện chuẩn, không pip/Godot/API), không sửa scene,
HUD, gameplay, test Godot hay kích hoạt Zone. Dữ liệu nguồn GIS do người dùng chuẩn bị trước.

## Chạy thử tại thư mục gốc repo

```bash
# File OSM XML mẫu + DEM giả lập; output tools/out/ (đã ignore).
python3 tools/osm_to_glb.py --osm tools/examples/sample.osm --dem tools/examples/sample_dem.asc
# Không DEM: nền phẳng.
python3 tools/osm_to_glb.py --osm tools/examples/sample.osm --out-dir tools/out/flat
# Chỉ bbox: DEMO giả lập, KHÔNG phải bản đồ địa lý thật.
python3 tools/osm_to_glb.py --bbox 106.700 10.770 106.703 10.773 --out-dir tools/out/demo
# OSM thật tải/lưu từ trước, cắt vùng ~330 m × 332 m.
python3 tools/osm_to_glb.py --osm raw_gis/city.osm --bbox 106.700 10.770 106.703 10.773 --scale 1 --terrain-step 8 --out-dir tools/out/city
```

**BBox**: `WEST SOUTH EAST NORTH` (kinh độ/vĩ độ EPSG:4326), không qua đường đổi ngày.
Không có `--osm` thì sinh demo giả lập có nhãn `synthetic_demo`, không tải mạng.
Khi dùng OSM thật, bảo đảm extract gồm đầy đủ node được way tham chiếu và bbox đủ vùng chơi.
Nếu không truyền bbox, ưu tiên `<bounds>` của OSM, rồi extent của node.

**DEM tùy chọn**: `--dem path.asc`, ESRI ASCII Grid có `ncols/nrows`,
`xllcorner/yllcorner` (hoặc center), `cellsize` **độ WGS84**, cao độ **mét**;
hàng đầu tiên là phía Bắc. DEM phải phủ bbox và không có NODATA tại vùng lấy mẫu.
Không trực tiếp đọc GeoTIFF/HGT/PBF: chuyển offline bằng GIS trước.
Ví dụ nếu đã cài GDAL và có DEM GeoTIFF/HGT hợp lệ (cao độ mét):

```bash
gdalwarp -t_srs EPSG:4326 -te 106.6995 10.7695 106.7035 10.7735 -tr 0.00025 0.00025 -r bilinear input.tif dem_wgs84.tif
gdal_translate -of AAIGrid dem_wgs84.tif dem.asc
# Dùng --dem dem.asc cùng --osm và --bbox ở trên.
```

### Tham số chính

| Tham số | Mặc định | Ý nghĩa |
|---|---:|---|
| `--scale` | 1 | Game unit/m; cả X/Y/Z, không đổi shape |
| `--terrain-step` | 8 | Mét giữa đỉnh địa hình, road bám chính xác mặt tam giác địa hình |
| `--simplify` | 0.75 | Mét sai số RDP polyline đường, giữ node giao nhau |
| `--road-lift` | 0.05 | Nâng mặt đường so với nền (m), chống z-fighting |
| `--max-snap` | 30 | Khoảng cách tối đa POI tới tim đường (m) |
| `--max-points-per-kind` | 32 | Số ứng viên tối đa mỗi loại nhận/giao |
| `--max-span` | 2000 | Bbox tối đa mỗi chiều (m); nên 240–400 m / Zone |
| `--max-triangles` | 35000 | Ngưỡng tổng mesh, vượt thì báo lỗi, không ghi output mới |
| `--max-glb-bytes` | 1500000 | Ngưỡng dung lượng GLB (bytes) |

### Đầu ra / contract cho các phase sau

- `map.glb`: glTF 2.0 có indexed triangle primitives, POSITION + NORMAL,
  tối đa **4 mesh batches** (Terrain, Roads, BuildingWalls, BuildingRoofs),
  4 vật liệu màu nhám, không texture, node tĩnh. Nối giao lộ theo node OSM chung,
  cắt đường ở bbox, bỏ trùng segment và giảm điểm thẳng. Mái phẳng tam giác hóa
  footprint lồi/lõm đơn, chiều cao từ `height`, `building:levels` hoặc 6 m.
- `map_meta.json`: schema v1, source, bbox, gốc lat/lon/elevation, hệ số chiếu,
  `scale_game_units_per_meter`, `offset_world_xyz` (= [0,0,0]),
  `bounds_world_xz`, thống kê tri/vertex/mesh và cảnh báo. X Đông, Y cao, -Z Bắc;
  phù hợp công thức trong `docs/osm_dem_pipeline.md`. Đơn vị mặc định 1 m = 1 game unit.
- `pickup_candidates` / `dropoff_candidates`: tọa độ lat/lon **[lat,lon]**,
  `world_position` **[x,y,z]**, loại nguồn, ID, khoảng cách snap, hướng tiếp cận,
  ước lượng dốc ngang và cờ `needs_slope_review`. Điểm POI snap trong bề rộng
  đường gần lề. Nếu thiếu 4 điểm mỗi loại, thử bổ sung `road_sample` có
  `fallback: true`; có thể thiếu tiếp nếu mạng đường quá nhỏ. Đây chỉ là ứng viên,
  không phải điểm dừng đã xác thực gameplay. Antigravity chọn 4+4 và kiểm tra dốc/collider.
- Thư mục `tools/` có `.gdignore`; không import công cụ/raw GIS vào Godot.
  Chuyển **chỉ** GLB/metadata cần thiết vào phase khác sau review; chưa tạo collider,
  rào biên, navmesh, scene, NPC hoặc rule Zone.

**Giới hạn MVP:** hỗ trợ road ground-level và footprint way đơn; bỏ bridge/tunnel,
layer khác 0, đường private/no access, relation/multipolygon (kể cả lỗ/đảo),
nhà cắt qua biên bbox và footprint lỗi. Junction dùng convex patch/stylized,
không xử lý topology giao cắt phức tạp không chung node, roundabout/grade separation
chuyên sâu hay union chồng đường bất thường. DEM quá thưa/dốc hoặc POI không thực tế
cần QA; không cam kết 60 FPS hoặc physical collisions trước tích hợp. Bản đồ mẫu
và bbox-only là dữ liệu hư cấu để kiểm thử, không đại diện địa điểm thật.
Dữ liệu OSM thật giữ ghi công © OpenStreetMap contributors; xem
[Copyright và ODbL](https://www.openstreetmap.org/copyright), kiểm tra quyền DEM theo nguồn.

## QA Python (không cần chạy Godot)

```bash
python3 -m unittest discover -s tools/tests -v
```

Mẫu có DEM: 4.122 tam giác, 88.820 bytes GLB, 4 mesh batches,
1 ngã tư, 8 nhà, 4 pickup + 4 dropoff; nền phẳng: 96 tam giác, 8.184 bytes.
10 kiểm thử Python xác minh GLB header/chunk/accessor/index/normal/winding,
DEM bám terrain, bbox, scale, tọa độ, mái lõm, NODATA, budget và deterministic output.
