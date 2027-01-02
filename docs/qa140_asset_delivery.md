# QA 1.4.0 (9) · Boot, tải tài nguyên và bảo toàn dữ liệu

## Bản chất thay đổi

- Màn hình mở game là scene nhẹ, không phụ thuộc GLB/texture của khu phố. Nền key art gốc (vector dự phòng) và card responsive theo viewport thực; không cần đợi map để hiện UI.
- Chỉ giữ màn che khi chuẩn bị game. Tải tài nguyên thật theo byte, kiểm tra SHA-256 trên worker thread, đọc scene bằng ResourceLoader threaded và dựng map theo các công đoạn hợp tác/yield. Cuối cùng mở cảnh hoàn chỉnh; không render nửa thành phố sau splash. Khi viewport bị giữ dọc, vẫn vẽ đủ khung và cho người chơi tiếp tục thay vì khóa vĩnh viễn.
- Bản iOS QA thin core tách *cùng những byte asset đã export*: model/texture Antigravity V1/V2, Muse đã chọn và mesh hình học khu mở rộng nặng, không giảm chất lượng. Mọi script, project config, graph, dữ liệu bản đồ/parcel, thông tin license, save/settings logic ở core. Pack chỉ chứa dữ liệu hình ảnh/model đã import. Android export hiện vẫn bundle art như trước; không ép tải hoặc giảm chất lượng nếu vẫn có đủ asset local.
- Tài nguyên tải vào `user://asset_cache/art-<version>-<digest-prefix>.pck.part`; lưu phần dở theo byte, tự resume ở lần mở sau, hoặc nhấn THỬ LẠI khi mất mạng. HTTP Range phải có Content-Range đúng; nếu server không hỗ trợ Range, thông báo và tải sạch từ đầu, tuyệt đối không nối trùng byte.
- Manifest nằm **trong core PCK**, gồm version, URL HTTPS, byte size, SHA-256, danh sách entry và marker. Không lấy manifest tin cậy từ Internet. Trước mount xác minh digest và PCK v4 path whitelist (art remap và imported scene/texture, không file script/project config/path traversal). Mount bằng `ProjectSettings.load_resource_pack(..., false)` để không thay thế resource core. File hoàn tất được đổi tên trong cùng thư mục sau kiểm tra; verify lại cache trên worker khi mở lần sau. Dữ liệu save/settings không nằm trong thư mục cache, không bị xóa/ghi đè bởi downloader.
- Kiểm tra dung lượng còn trống khi hệ thống có thông tin (thêm 24 MiB dự phòng); có thông báo thao tác được khi không thể ghi file hoặc kết nối. Tất cả byte cache hoàn tất vẫn giữ để chơi offline. Phiên bản gói art độc lập với phiên bản app; khi art không đổi, giữ cùng version/hash và URL. Nếu phiên bản art mới có hash khác, không xóa bản cũ tự tiện. Tổng dung lượng sau tải vẫn tương đương trước; thiết kế này giảm **dung lượng IPA ban đầu**, không nói sai rằng tổng asset đã mất hoặc được nén thêm.

## Đường phân phối được đề xuất

CI iOS (chỉ khi Hua duyệt version & phạm vi) tạo lại mesh district từ metadata và SHA đã kiểm tra (không commit GLB sinh ra), export đầy đủ Xcode như trước, sau đó chạy `tools/split_asset_pack.py` đối với PCK chính xác do native exporter tạo ra. Script kiểm tra MD5 từng entry, giới hạn định dạng/header/đường dẫn, phân loại chỉ asset art cho gói tải, bảo toàn tài nguyên chia sẻ và đọc lại cả hai PCK để xác minh mọi byte tài nguyên gốc không đổi. Sau đó mới thay PCK Xcode bằng core. CI xuất hai artifact:
 
- `ShipperSimulator-iOS-unsigned` → `ShipperSimulator-QA1.4.0-9-unsigned.ipa`
- `ShipperSimulator-iOS-art` → `ShipperSimulator-QA1.4.0-9-art.pck` + manifest báo cáo

**Phải phát hành đúng gói art PCK thứ hai tại link release HTTPS đã được pin trong IPA, trước khi gửi IPA cho người kiểm thử.** Tag riêng `shipper-assets-qa1.4.0-9`; tên file đúng tuyệt đối. Không dùng CI artifacts hết hạn làm endpoint. Không publish app code/IPA trong asset-only release. Chỉ công bố sau phê duyệt của chủ repo, xác nhận quyền/giấy phép asset, trạng thái public ổn định. Nếu repo bị đóng private thì link tải mới sẽ không hoạt động; thiết bị đã cache vẫn mở offline. Không tuyên bố IPA thin core đã chơi được nếu URL chưa host và chưa được xác minh thực tế. Bất kỳ rerun IPA CI đều cần duyệt lại theo quy định.

## Kiểm thử

Các test source cũ có thể tiếp tục mở trực tiếp `res://scenes/main.tscn` (hợp đồng load_zone sync). Entry point người chơi thực tế đổi sang `res://scenes/startup.tscn`, có luồng async. Kiểm tra core PCK thật bằng phiên bản manifest localhost riêng trước khi release:

1. Export full pack đúng preset trên Godot 4.8. Chỉ export PCK local không phải build IPA.
2. Split ra file core và art riêng, với `--version qa1.4.0-test --url http://127.0.0.1:18081/art.pck` (HTTP localhost chỉ cho harness khi có `--asset-local-test`; bản thật chỉ HTTPS).
3. Chạy local HTTP server hỗ trợ Range/resume. Sao chép `tools/test_startup_core.gd` đến đường dẫn độc lập ngoài pack vì tools bị exclude khi export. Dùng HOME, XDG_DATA_HOME test **trống riêng**, không trỏ vào dữ liệu người dùng. Chạy `godot --headless --main-pack .../core.pck --script .../test_startup_core.gd -- --asset-local-test`. Harness kiểm tra hero absent trước mount, gameplay/hero thật sau mount, SHA save và setting không đổi.
4. Chặn server giữa lượt tải, chạy thêm `--expect-failure`; lần chạy tiếp cùng home phải dùng đúng `Range: bytes=<length>-`, xác minh digest, chơi được. Tắt server và chạy lần thứ ba cùng home phải mở game offline.
5. Thử sửa byte trong .part rồi resume (`--expect-hash-error`), server bỏ qua Range (trả 200 đúng tổng dung lượng, phải tải sạch), manifest hoặc PCK chứa đường dẫn không cho phép (`--expect-invalid-pack`), server không có mạng trên home mới (`--expect-no-network`).
6. Chạy visual harness `tools/test_startup_layout.gd` với renderer thực và server chậm: chụp lúc đang tải ở cửa sổ dọc 540×960 và khi resize ngang 960×540. Harness kiểm tra root bao phủ viewport, card không bị clip, bốn góc không đen. Không gọi đây là test iPhone; iOS LiveContainer vẫn cần test riêng portrait/landscape, cold launch, resume và tải qua mạng thật.

CI iOS còn chạy harness offline với **core production** trước xcodebuild, chỉ seed chính xác pack vào cache riêng của runner (không cần publish, không gọi endpoint). Test chuyển cảnh, nhân vật/PBR, district và water, dữ liệu lưu không đổi; không tuyên bố đã thử iOS physical hoặc tải từ Internet.

Unit tests cho pack splitter: `python -m unittest discover -s tools/tests -p test_asset_pack_split.py -v`.

## Giới hạn và điều kiện xác nhận

Runtime download test localhost xác nhận cơ chế bytes/Range/cache/verify, không xác nhận tốc độ Internet hoặc GitHub release chưa publish. Visual renderer máy kiểm thử chỉ chứng minh bố cục responsive; orientation native iOS/LiveContainer, GPU upload/throttling và FPS trên iPhone cần thiết bị thật. Thời gian mở game tùy máy và tài nguyên đã cache, không cam kết mốc thời gian của cloud headless cho iPhone.
