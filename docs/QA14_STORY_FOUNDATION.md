# QA 1.4 — nền tảng phát triển nhân vật và cốt truyện

Phạm vi QA 1.4 được Hua chốt: ổn định map, loading, quản lý tài nguyên trước. Không quảng cáo cốt truyện mới như đã hoàn chỉnh.

## Nền hiện hữu phải bảo toàn
- Profile nhân vật, trang phục, quê quán, biển số trong `GameState.profile`.
- Tiền, tài khoản ngân hàng, xe sở hữu/xe chọn, tiền trọ, sức khỏe/tinh thần, uy tín; các quan hệ restaurant/customer/police/mechanic.
- `campaign.gd`: 6 chương hành trình tự lập, dùng số đơn hoàn thành, chất lượng đơn, địa chỉ giao khác nhau, ca sạch vi phạm, tiết kiệm và sở hữu xe. Nội dung hiện diện ở Điện thoại → Cốt truyện. Có các sự kiện ngày, lịch sử giao nhận và thông báo tiến trình.
- Các stop ID cũ không được đổi; đơn đang thực hiện, tiền, ngày, profile, tiến trình cũ và bản sao save phải giữ nguyên khi mở rộng map.
- Giao nhận tại cửa, tương tác NPC, đi bộ lấy xe, hai góc nhìn giữ nguyên.

## Hướng triển khai sau QA map/loading
1. Chương mở đầu: nhận việc, lấy xe, được người hướng dẫn giới thiệu quy trình, giao đơn đầu.
2. Nhân vật phát triển qua lựa chọn ca, uy tín, quan hệ khách/chủ quán, thu nhập, kỹ năng và phương tiện. Không đánh giá người chơi chỉ dựa vào tốc độ.
3. NPC có ID ổn định, lịch hoạt động và hội thoại thay đổi theo quan hệ/tiến trình. Nhiệm vụ chính/phụ có mục tiêu rõ, không chặn chế độ tự do.
4. Cốt truyện tiếp tục qua các khu phố mới; save dùng ID ổn định, có migration và rollback; không nối logic vào vị trí chỉ số mảng.
5. Kiểm tra thay đổi trong cùng save phiên bản trước khi phát triển nội dung mới. Xác minh thoại, tải lại game, tính tiền, chặn hoàn thưởng hai lần luôn bằng test ở entry point gameplay.

Đây là thiết kế chuẩn bị, không phải danh sách tính năng mới đã bàn giao.
