# Zone & đóng gói iOS — Phase 4C

**Trạng thái:** hợp đồng dữ liệu, công cụ bake và kế hoạch đóng gói; chưa có loader pack/LOD mới, chưa xuất IPA/PCK. Không đổi `Config.ZONES`, scene, HUD, gameplay, save, preset hay workflow hiện tại.

## 1. Ngân sách và vòng đời Zone

`res://data/zones_manifest.json` schema 1: `zones` là dictionary theo ID cố định `city`, `rural`, `mountain`; đơn vị radius/extent là **world m**, bước bake là **m nguồn**, dung lượng là **byte**.

| Zone | Trạng thái hiện nay | Trần static tris / GLB | Pool radius / xe / người | LOD gần / giữa / xa (m) |
|---|---|---:|---:|---|
| city | playable, mặc định | 35.000 / 1.500.000 B | 20 m / 10 / 10 | 25 / 45 / 90 |
| rural | placeholder, tắt | 35.000 / 1.500.000 B | 24 m / 5 / 4 | 30 / 70 / 130 |
| mountain | placeholder, tắt | 35.000 / 1.500.000 B | 22 m / 4 / 2 | 28 / 60 / 120 |

- City dùng GLB stylized Phase 3B tại `res://assets/zones/city_sample.glb`, **16.794 tris**, 2 primitive/mesh (RoadSurface 72 + CityStatic 16.722), **1.029.232 B (~0,98 MiB)**, 0 ảnh nhúng, kiểm trực tiếp GLB trên main. Giữ scale 1, offset 0, rào ±72 m, hẻm 2,5 m, collider và 8 stop hiện hành. **Không** ghi đè file này bằng output OSM (pipeline khác); GLB mới chỉ ở staging.
- Rural/mountain vẫn có scene nhẹ/sàn/rào ±120 m, không có GLB, không có traffic thật. `current_glb: null`, `ready: false`, `default_enabled: false`; `planned_pack_path` và `planned_resource_prefix` là đích tương lai, không phải file hiện có.
- 35k là ngân sách **tổng geometry tĩnh của một vùng ở LOD0** (terrain + đường + nhà + props tĩnh gộp), không bao gồm Player, Traffic,Services, HUD, bóng, mưa, MultiMesh; không coi 35k là tổng tris/frame. Đếm cả số instance hiển thị, các pass, VRAM/CPU. Giữ GLB <= 1,5 MB và ưu tiên <= 4 mesh batch theo vật liệu. Hạn chế chia quá nhiều node/draw call. Không bảo đảm 60 FPS chỉ từ tri count.
- Pool city phản ánh `Config.CROWD` hiện tại; các bán kính và số lượng rural/mountain là **đích thiết kế**, chưa bật. `lod.runtime_enabled: false` cho cả ba: GLB city là mesh lớn gộp, chưa chia tile/LOD. Khi có tile, dùng near/mid/far + hysteresis (3–4 m), một cấp LOD/tile tại một thời điểm, không nhân cả ba mesh; cull sau far-radius chỉ với phần nhìn, giữ collision/đường/rào cần thiết. Dùng khoảng cách tới camera và spawn ngoài vùng an toàn xe. Nếu chưa có LOD thật thì không áp cull cứng lên mesh nguyên khối.
- Quy tắc **đề xuất** cho loader tiếp theo: 1 Zone active; chỉ mở gameplay khi ready, không có đơn dở, xác nhận đủ 4+4 stop, spawn an toàn, collider, rào biên và điều hướng. QA riêng vẫn được gọi `Main.load_zone()` với placeholder theo contract cũ; hiện hàm chưa enforce ready/khóa đơn, không thay behavior từ Phase 2. Khi chuyển vùng, validate pack/scene trước, ngừng update/pool vùng cũ, tháo node và giải phóng resource references khi hoàn tất; rollback City nếu thiếu asset. Không thay đổi dữ liệu save/đơn đang chạy.
- Khi đưa terrain DEM vào runtime: `get_spawn()` phải giữ cao độ đúng (main hiện reset Y về 0,05, cần PR gameplay riêng sau này); route points/scale phải khớp `Config.CITY.world_meters_per_km` hoặc hợp đồng scale mới, không nhầm mét GIS với khoảng cách game. Kiểm dốc/collider/đường hẻm và đảm bảo biên trước khi bật ready.

## 2. Bản test iPhone: ưu tiên một IPA offline

Giữ nguyên preset **iOS Xcode** (Godot 4.8.stable, Mobile): `include_filter="data/*.json"`, `exclude_filter="tests/*,data/README.md"`. `data/.gdignore` đã gỡ ở 4A; không thêm lại. Filter hiện khớp cả 5 JSON: dự kiến chúng được đóng cùng PCK base; RpgData vẫn chỉ nạp 4 file RPG cũ, chưa có consumer manifest runtime. Source audit không xác nhận file thực sự có trong artifact chưa được build. City + placeholder + bộ prop chung nằm trong base; **không** nhét raw OSM, DEM, source texture lớn, tools/out, pack phụ vào base. `export_filter="all_resources"` hiện tại phù hợp khi 2 vùng còn placeholder, **không** phù hợp nếu đưa asset optional vào cùng project mà không thêm exclude/đổi preset.

Giữ `textures/vram_compression/import_etc2_astc=true` ở [rendering]; nếu dùng texture 3D mới, ưu tiên vertex color/atlas nhỏ, tắt ảnh thừa, dùng VRAM Compressed + High Quality cho ASTC trên Mobile nếu thích hợp, mipmap cho texture 3D; kiểm tra import thực tế của từng texture (flag dự án một mình không biến mọi ảnh thành ASTC). Re-import bằng editor/template đúng phiên bản trên runner macOS như workflow hiện có. Không ship cả thư mục .godot hay texture nguồn riêng trong IPA. ASTC tiết kiệm VRAM nhưng không bảo đảm giảm kích thước zip tương ứng; đo dung lượng cả PCK nhập texture, .app và IPA nén. Dùng cùng build config/template/architecture để so sánh.

- Mục tiêu kiểm soát tăng base IPA: <= **5 MiB** so với baseline cùng cấu hình (soft regression gate); budget pack optional <= **8 MiB (8.388.608 byte)** mỗi vùng (trần dung lượng file PCK hoàn chỉnh trước phân phối), cả overhead import/texture; không phải kích thước IPA đã đo.
- Chọn **test APK/IPA gọn embedded** hiện tại vì người dùng cài trên iPhone bằng SideStore/LiveContainer và cần offline; chưa phụ thuộc tải nền, Internet, App Store ODR hoặc asset delivery đặc thù Android. Không sửa payload sau khi ký. IPA unsigned từ workflow chỉ là gói đầu vào cho quy trình ký/cài hợp lệ của người dùng/host, không phải IPA cài trực tiếp qua App Store; không cam kết tương thích host hoặc khả năng truy cập thư mục Files của LiveContainer.

## 3. Khi mở rộng thật: PCK data-only theo vùng (PR sau)

**Tách khi** vượt budget base/VRAM hoặc khi rural/mountain trở thành vùng thực. Không bật đường code này trong 4C.

1. Tạo staging riêng với Godot 4.8.stable và profile import Mobile/iOS giống base; bake bằng `--zone rural` hoặc `--zone mountain`, kiểm metadata/triangles, review nguồn OSM/DEM và attribution. Di chuyển chỉ asset đã QA (GLB, metadata, textures import) vào namespace pack duy nhất `res://zone_packs/<zone>/...`; tránh trùng `res://scripts`, `res://data`, UID và resource base. Ưu tiên dữ liệu tĩnh/mesh/resource, không phân phối executable, dylib, plugin native hoặc script gameplay mới; scene cần dùng class/contract đã ship trong base. Không dùng PCK để cập nhật code trên iOS.
2. Trong staging/preset riêng (chưa tạo trong repo), chọn platform iOS, Export selected resources/dependencies hoặc project staging chỉ chứa asset pack; kiểm danh sách tài nguyên thực sự được export và filter metadata non-resource JSON. Không copy base PCK toàn phần vào pack; exclude `zone_packs/**` tài nguyên optional khỏi preset base nếu chúng tồn tại trong project gốc. Test import remap/UID, không đưa lại bản trùng common props hay main scene. Ví dụ **sau khi** tạo preset `iOS Zone Rural Pack`, dùng editor đúng version trên macOS:

   ```bash
   godot --headless --editor --path /ABS/staging --import --quit
   godot --headless --path /ABS/staging --export-pack "iOS Zone Rural Pack" /ABS/out/rural-v1.pck
   shasum -a 256 /ABS/out/rural-v1.pck
   wc -c /ABS/out/rural-v1.pck
   ```

   Tương tự mountain. Tên preset ví dụ chưa có; không chạy lệnh trên preset `iOS Xcode` hiện tại để tạo pack optional. Pack cần tương thích build/format/import features của base iOS, không mặc định dùng PCK desktop. Ship bảng inventory/version/min base/size/SHA-256 của **pack được duyệt** ngoài manifest planning trong một release tương lai.
3. Phân phối pack riêng qua luồng import dữ liệu offline được app hỗ trợ (document picker hoặc kênh Files hợp lệ). Copy vào `user://zone_packs/<zone>-v1.pck` của chính instance, kiểm dung lượng, hash dựa trên inventory đáng tin cậy, version và namespace **trước** khi mount; không nạp pack tự ý hoặc từ URL bất kỳ. Chưa có document picker/loader, chưa xác nhận LiveContainer/SideStore giữ cùng đường sandbox qua reinstall. Không ghi vào `.app` hoặc thay nội dung đã ký; không đụng container app khác.
4. Trong runtime loader mới, mount pack sớm trước khi preload/ResourceLoader đọc asset zone, kiểm return bool: `ProjectSettings.load_resource_pack(pack_path, false)` (không cho ghi đè path base). Kiểm tra `ResourceLoader.exists()` cho entry asset/scene và hậu kiểm contract. `false` không phải sandbox bảo mật cho pack không tin cậy: whitelist và kiểm toàn bộ inventory trước. Nếu thiếu, sai version/hash/không mount được → vẫn chơi City; không tạo trạng thái nửa vùng hoặc ghi save vùng chưa sẵn sàng. Giải phóng node/asset mỗi lần đổi vùng, nhưng không giả định pack có thể unmount/reload an toàn giữa phiên; thay/xóa pack khi app đã đóng, khởi động lại để mount phiên bản mới.
5. Tạo artifact riêng `ShipperSimulator.ipa` + `rural-v1.pck` + `mountain-v1.pck` (chỉ pack thật đã QA); tránh ghép pack vào IPA base. App Store là luồng khác, cần tuân thủ chính sách phân phối content và code hiện hành; không giả định SideStore/LiveContainer mô phỏng ODR.

## 4. Checklist QA trước khi phát hành

- `python3 -m unittest discover -s tools/tests -v`: schema, đường dẫn thực, GLB tri/byte, profile caps, legacy.
- Khi runtime thật được thêm: Godot --import + toàn bộ smoke/mobile_controls/phase2/3a/3c/4a/4b, test ready/tải thiếu/sai hash, đổi vùng không có đơn, quay lại City; không thay save loader cũ nếu chưa migration test.
- So sánh byte size PCK base, IPA compressed/.app uncompressed và từng pack; không double package. Kiểm inventory zip `unzip -l <unsigned.ipa>` để tìm Payload/app và PCK base, **không** coi danh sách zip là inventory bên trong PCK. Kiểm nội dung PCK bằng công cụ đọc PCK tương thích phiên bản (5 đường dẫn JSON ở bảng dưới) hoặc xác minh 4 domain qua runtime smoke; manifest planning cần kiểm inventory riêng vì gameplay chưa đọc nó. Không sửa app đã ký. Sau sideload test mở offline, đổi vùng/thiếu pack fallback, tắt/mở lại app và khôi phục save. Kiểm RAM/VRAM, frame pacing, nhiệt 2 ca liên tục (cao điểm + mưa), input đa chạm, landscape, safe-area/notch. Chỉ khi có kết quả máy thật mới chốt ngân sách/mật độ. Không bảo đảm FPS từ Python.

Tài liệu chính thức: [Godot — Exporting packs, patches, and mods](https://docs.godotengine.org/en/stable/tutorials/export/exporting_pcks.html), [Importing images](https://docs.godotengine.org/en/stable/tutorials/assets_pipeline/importing_images.html), [Exporting for iOS](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_ios.html).

### Acceptance — dữ liệu trong PCK base

| Đường dẫn | Consumer / test |
|---|---|
| `res://data/vehicle_wear.json` | `RpgData.is_loaded("vehicle_wear")`; giá xăng game 20k/L, 4 part |
| `res://data/traffic_fines.json` | `RpgData.is_loaded("traffic_fines")`; GPLX/phạt theo bảng |
| `res://data/jobs_economy.json` | `RpgData.is_loaded("jobs_economy")`; nghề/chu kỳ |
| `res://data/npc_dialogues.json` | `RpgData.is_loaded("npc_dialogues")`; thoại/quy chiếu event |
| `res://data/zones_manifest.json` | Chỉ planning; kiểm entry/JSON v1 trong PCK, không mong UI Zone hoặc mở rural/mountain |

Nếu thiếu bất kỳ file RPG nào hoặc fallback 23k/L xuất hiện trên hồ sơ mới, đánh FAIL và lưu log/capture, không phát hành. Nếu thiếu manifest thì đánh FAIL packaging dù City vẫn chơi được. Không có pack optional trên bản test hiện tại: không yêu cầu tìm `rural-v1.pck` hoặc `mountain-v1.pck`. Khi phát hành pack sau này, kiểm byte thật <=8.388.608 và manifest/inventory/version/hash; vượt trần → chia tile/giảm texture hoặc hoãn pack, không nhét vào IPA mặc định.
