# Nguồn hình ảnh và phạm vi sử dụng

- Bộ mới trong `assets/pho/` gồm 28 GLB, 1 atlas PNG và 2 shader. Tự tạo cho dự án Shipper Simulator. Mã dựng tiết diện, vật liệu, màu, chữ, trục chuyển động ở `tools/bake_pho.py`. Không nhập mesh, nhãn hiệu hay khung hình từ video. Bộ mới đi cùng mã nguồn của dự án, không gán giấy phép CC0 cho tài sản của chủ dự án.
- Từ thư mục gốc chạy `python3 tools/bake_pho.py` với NumPy, Pillow, DejaVuSans-Bold.ttf. Chỉ atlas chứa chữ raster hóa. Không đóng gói tệp phông. [DejaVu Fonts](https://dejavu-fonts.github.io/License.html).
- Nhựa đường dùng lại [Poly Haven Asphalt 02](https://polyhaven.com/a/asphalt_02), CC0, 512² albedo, normal OpenGL và roughness. Xem `assets/vendor/THIRD_PARTY_NOTICES.md` cho nguồn và KayKit sẵn có. Lát nền và vữa lấy từ V3, có thể tạo lại bằng `tools/bake_visual_v3_textures.py`.
- Địa hình, dữ liệu OSM và ghi công © OpenStreetMap contributors, ODbL được giữ lại. Các pack V2 hiện hữu tiếp tục qua `tools/prepare_runtime_visuals.py`. Không thêm gói Antigravity mới. Hai tệp đầu vào chỉ có hướng dẫn và patch V3 kèm log.
- Video Drive 50,8 giây dùng để tham khảo phố chiều mưa, ánh sáng cửa tiệm, bóng và mặt đường. Không lấy texture hoặc âm thanh.
