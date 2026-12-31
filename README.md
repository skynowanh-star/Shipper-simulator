# 1 Ngày Làm Shipper Sài Gòn

Game mobile 3D offline • Godot 4.8 • GDScript • Mobile renderer • landscape.

Prototype MVP: lái xe máy, nhận đơn giao đồ ăn, cân đối tiền/xăng/thể lực,
chốt ca 17:00 và về phòng trọ lúc 18:00. Các cảnh đều dùng primitive meshes.
Không có asset ngoài hoặc backend.

- [HANDOFF.md](HANDOFF.md): kiến trúc, node contracts, hướng dẫn GitHub Actions,
  secrets, các bước QA và công việc tiếp theo cho Antigravity Web.
- Chạy thử với Godot: mở project.godot. W/↑ ga, A/D hoặc ←/→ lái, S/↓ phanh, R lùi, E/Space tương tác hoặc nút ảo đa chạm trên mobile.
- Build từ xa: **Actions → Manual mobile build → Run workflow** sau khi workflow
  có trên nhánh mặc định. Mặc định chỉ Android debug; không tự chạy.
- Android release/AAB yêu cầu keystore chính chủ qua Secrets. iOS unsigned IPA
  chỉ là artifact build, chưa ký và không cài trực tiếp.

Chưa phát hành; xác nhận build và test thiết bị trước khi xuất bản.
