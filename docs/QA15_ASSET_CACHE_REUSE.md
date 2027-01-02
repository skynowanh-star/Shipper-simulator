# QA 1.5 — không bắt tải lại 145 MB

QA 1.5 giữ nguyên tài nguyên đồ hoạ QA 1.4 đã được thử trên iPhone. Cây và bố trí mới tái sử dụng model hiện có; thay đổi UI, logic, material runtime và metadata thuộc core.

- Gói public cố định: `shipper-assets-qa1.4.0-9/ShipperSimulator-QA1.4.0-9-art.pck`.
- 145,252,072 bytes, SHA-256 `25eb973fa42687c447bf1fce0051132463a046f140a29b50fb0944751d3de934`, 985 entries.
- Trước khi Godot import, kiểm tra SHA của mọi asset source thuộc pack (582 file; 15 ảnh Godot sinh ra chỉ là tuỳ chọn trong workspace cũ). Bất kỳ thay đổi source art bị từ chối để tránh tái sử dụng nhầm dữ liệu.
- CI tạo full PCK mục đích đối chiếu danh sách entry và remap; dùng đúng PCK gốc kiểm tra SHA, whitelist dữ liệu, không nhúng code. Khi import khác byte do nền tảng nhưng danh sách path/dependency vẫn đúng và source đã khoá, sử dụng nguyên pack đã chạy trên thiết bị, không tái nén.
- Manifest trong core IPA vẫn ghi đúng version/SHA/URL cũ; cache file có cùng tên. Bản nâng cấp giữ container và cache sẽ kiểm tra lại SHA tại chỗ rồi vào game, không tải lại. Cài container mới, xoá cache hoặc file hỏng thì cần tải lại; save/settings ở ngoài thư mục asset cache.
- Nếu dữ liệu art thay đổi thực sự hoặc dependency không khớp, pipeline fail đóng và yêu cầu phiên bản art mới; tuyệt đối không ghi đè asset release bất biến. Không tự trigger CI IPA lại.
- Trước khi xcodebuild, thử boot core chính xác với pack đã pin trong cache riêng của CI, đảm bảo PBR/hero/district/water và save. Tính năng được kiểm chứng trên local/CI; lần nâng cấp iPhone/LiveContainer thực tế vẫn cần người dùng test.
