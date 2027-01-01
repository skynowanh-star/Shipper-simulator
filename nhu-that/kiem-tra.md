# Ghi chú kiểm hình QA

Nền `feat/osm-city-v2-runtime` tại `0f45cfa067f7574ba4d5f31c1493cfdb366cad2c`. Đã chạy `git apply --check` trước patch V3 1.2.0 (6). Giữ phiên bản khi kiểm hình. Không export. Mọi IPA cần thông báo Hua phiên bản, phạm vi và chờ duyệt rõ ràng trước từng lần chạy.

## Tái hiện

1. Chạy `python3 tools/prepare_runtime_visuals.py` và `godot --headless --import` với Godot 4.8. Atlas mới đã có trong Git.
2. Đặt XDG_DATA_HOME mới cho từng lượt. Riêng osm_save_roundtrip dùng chung thư mục giữa tạo đơn và mở lại với `-- resume`. Các script chụp tạo nhân vật, không dùng save cá nhân.
3. `godot --audio-driver Dummy --rendering-method mobile --resolution 960x540 --script tools/capture.gd -- /tmp/pho` chụp cảnh main trong game, ẩn CanvasLayer để xem hình. Dùng cùng script bên ngoài checkout để đo nền V3. Vị trí và basis camera có trong log. Giao thông và NPC chạy theo thời gian thực nên có thể khác.
4. Góc 0 bám xe, 1 sau phải, 2 xa, 3 hông, 4 trước. Góc 5 và 6 lặp 0 và 1 trong mưa. Góc 7 lặp 0 khi khô chiều tối. Giờ 08:30 và 18:10 được ép riêng trong công cụ, không sửa lịch gameplay. Ảnh so sánh chính dùng Vulkan Forward Mobile qua Mesa llvmpipe. Không phải Metal.
5. `tools/bench.gd` đo trên GL Compatibility llvmpipe, chất lượng cao, cùng spawn, 5 khung làm nóng rồi 200 khung. Đọc đồng bộ viewport mỗi khung. Số đo bao gồm sao chép ảnh về CPU và tải máy ảo. `tools/motion.gd` kiểm tư thế bằng 8 bước 0,1 giây khi đứng cố định. `tools/check_pho.gd` kiểm mối nối tay, trục bánh, kích thước mesh, cấp chất lượng và thời tiết.

## Các vòng xem lại

- Vòng ánh sáng. Ghi nhận mặt tiền cháy, bóng nhà trước đó mất, màu mưa quá hồng, nhà xa thiếu tách lớp, trời chiều nhạt. Bật bóng công trình, giảm exposure, tách giờ trời và màu sương.
- Vòng cận. Sửa cổ, vai, tay, cụm máy và biển số. Thêm cẳng tay biến đổi theo vị trí tay nắm, giảm độ chói đèn khi nhả phanh. Bánh và tư thế do adapter hoạt họa, không đổi điều khiển vật lý.
- Vòng tuyến mẫu. Mặt hông hướng ra phố trống, vỉa hè vàng, thảm tím, dây ngang dày, bóng mưa cháy. Bổ sung mặt hàng quán, sân lát, vạch hai cạnh, dây võng và tăng nhám gạch ướt.
- Vòng toàn bản đồ. Kính tối đồng loạt, thiếu cây, ban công lặp, quá nhiều chi tiết xa và nhiều lượt vẽ xe AI. Dùng shader kính, cây phân nhánh, biến thể lan can, lọc MultiMesh theo khoảng cách và gộp phần tĩnh xe AI. Giữ 1.304 lô và đường đi bộ hiện có. Không đặt thêm vật cản vật lý.

## Giới hạn

Ba mức dùng tỉ lệ 3D 65/85/100%, bán kính chi tiết mới 29/43/58 m, tối đa 1/2/3 đèn cục bộ, mức thấp tắt bóng mặt trời, mức cao MSAA 2×. LOD nhập GLB và culling theo ô. Chưa stream dữ liệu khỏi RAM. Vẫn còn chi phí dựng MultiMesh V3 khi mở bản đồ. Bề mặt ướt dùng phản xạ bầu trời và nguồn sáng trực tiếp, không có SSR hay gương phản chiếu chính xác nhà đối diện. Hình người, cây và nhiều khối nhà vẫn cách điệu. Có thể còn giao nhau ở mái, dây hoặc lối hẹp. Chưa đi thử thủ công tất cả phố, chưa đo RAM, nhiệt độ, FPS, Metal hay LiveContainer trên iPhone.

## Kết quả tại bản QA
Godot 4.8, 22/22 cảnh và 2/2 script OSM đạt, gồm 18/18 cốt truyện và 8/8 V3. Thử đóng mở lại theo cùng save qua hai tiến trình thành công. Kiểm tra thêm check_pho đạt, số chi tiết phố mới trong các nhóm gần spawn là 43, 64, 96 theo ba cấp. Python unittest đạt 44/44. Bốn cảnh báo của phase4a do chủ động thử dữ liệu bị thiếu. Không xác minh iOS thực.
