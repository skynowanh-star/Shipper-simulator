# HANDOFF — 1 Ngày Làm Shipper Sài Gòn • MVP v1.0

**Mục tiêu:** prototype di động 3D stylized/low-poly offline, không dùng asset ngoài.
Godot 4.8 stable / GDScript / renderer Mobile / landscape. Nhánh
`feat/godot-mvp-v1` từ `main`. Không merge hoặc phát hành trước khi chủ dự án duyệt.

## Kiến trúc & cây thư mục

```text
.
├── .github/workflows/build.yml  # Manual Android/iOS CI
├── .gitignore                 # cache, khóa ký, output
├── README.md
├── HANDOFF.md                  # tài liệu này
├── project.godot               # autoload, input, Mobile, landscape
├── export_presets.cfg          # Android APK/AAB và iOS Xcode
├── scenes/
│   ├── main.tscn               # composition root
│   └── player.tscn             # xe + rider + cargo primitive
├── scripts/
│   ├── config.gd               # Config autoload: toàn bộ balance chính
│   ├── game_state.gd           # GameState autoload: economy, save, ca làm
│   ├── order_manager.gd        # một đơn, deadline, sự cố đời thường
│   ├── vehicle_controller.gd   # CharacterBody3D arcade-sim
│   ├── city.gd                 # phố procedural, mesh/material chia sẻ
│   ├── main.gd                 # kết nối signals, camera, target
│   └── hud.gd                  # prototype menus, safe-area, multitouch
└── tests/
    ├── smoke.tscn
    └── smoke.gd                # chạy headless với user dir riêng
```

Godot tạo thêm file `*.gd.uid` (text, nên giữ trong Git); không commit
`.godot/`, `android/`, `build/`, artifact mobile hoặc khóa ký. Scene
và script là nguồn chính; không sửa cache/import sinh tự động.

### Tách trách nhiệm

- **Config** là dữ liệu balance: giờ, tốc độ, lực, xăng, kinh tế, 4 nghề,
  giá nâng cấp, sinh hoạt, khách hàng, mốc đường. Chỉ food_shipper được mở;
  COD (lương tuần), truck (kèo qua điện thoại), VIP (hợp đồng/tháng)
  hiện chỉ là dữ liệu, chưa có gameplay/payout riêng.
- **GameState** giữ dữ liệu tiền/thể lực/tinh thần/uy tín/nợ trọ/ngày,
  hồ sơ, nghề, cấp nâng cấp, xăng, đơn đang làm, sổ và pose xe. Không lưu node.
  UI chỉ gọi API action, không tự cộng tiền. Save schema v1:
  `user://save.json`, ghi .tmp rồi rename, giữ .bak của checkpoint cũ.
  Autosave 5 s lúc đang ngoài phòng trọ; save khi đổi trạng thái/đơn/giao dịch,
  pause app hoặc đóng cửa sổ. Không có cloud sync; tiến trình không chạy khi đóng.
- **OrderManager** tạo đơn một lần theo RNG, lưu cờ sự kiện trong order để
  không roll lại sau restart; kiểm tra khoảng cách phẳng và thời hạn, gửi signal.
  Chỉ đơn đã nhận mới bị phạt. Phí dựa trên đường lưới Manhattan, không phải
  GPS/định tuyến thành phố thật. Tip theo chất lượng; lạnh/xóc giảm tiền.
- **Vehicle** dùng `move_and_slide()`, collision shape không lean; chỉ
  `Visual` nghiêng. Tốc độ và tiêu hao xăng dùng đơn vị m/s, lít/m.
- **Main** nối signals, bật marker, camera bám xe, trời mưa đổi ánh sáng.
  **HUD** đọc trạng thái; touch dùng TouchScreenButton độc lập cho đa ngón.

```text
START → CreateCharacter / Continue
      → MORNING (06:30; 12 giây thực)
      → WORK (07:00–17:00; 4 phút thực)
           offer → pickup → delivery → completed / failed
      → SUMMARY (17:00; phạt đơn chưa giao, trả lương ngày đúng 1 lần)
      → ROOM (18:00; ăn, cà phê/nhậu, xăng, nâng cấp, trả nợ)
      → SLEEP (ngày 30/60/... thu tiền trọ, thiếu ghi nợ)
      → MORNING ngày mới
```

Tỉ lệ: 2,5 phút game / giây thực = 2,5 giờ game / phút thực.
Mốc 17:00 khóa đơn và tính sổ, không phát sinh đơn trong summary.
Có thể nhấn VỀ PHÒNG TRỌ để chạy đồng hồ từ 17:00 đến 18:00 nhanh.
Giá VND trong Config là thông số gameplay giả định, không phải giá thị trường.

## Node contracts cho Antigravity Web

```text
Main (Node3D; main.gd)
├── WorldEnvironment
├── Sun (DirectionalLight3D)
├── City (Node3D; city.gd)
│   ├── Road / Sidewalk / Townhouse / Roof / Awning
│   ├── StaticBody3D + CollisionShape3D (nhà, sàn, biên)
│   └── StopPad + Label3D (8 điểm nhận/trả, tạo runtime)
├── Player (CharacterBody3D; player.tscn)
│   ├── CollisionShape3D
│   └── Visual (Node3D)
│       ├── Body / FrontWheel / RearWheel / Cargo
│       ├── Rider / Helmet
│       └── Plate (Label3D)
├── Camera3D
├── TargetMarker (Node3D)
│   ├── Beam (MeshInstance3D)
│   └── Label3D
├── OrderManager (Node; order_manager.gd)
└── HUD (CanvasLayer; hud.gd)
    └── SafeArea (Control, runtime)
        ├── WorkUI (Control)
        ├── Message (Label, runtime)
        └── menus (CenterContainer)
```

Tên node cấp một và Player/Visual/Rider, Plate, TargetMarker/Label3D
là contract đang được truy cập qua code. Nếu đổi tên phải sửa toàn bộ
đường dẫn tương ứng. Trục Godot: Y lên, -Z tiến; 1 unit ~1 m vật lý.
City mốc lưới 32 m, bán kính 2, khoảng 144 x 144 m. 4 điểm pickup
(indices 0–3), 4 điểm drop (4–7); không đổi thứ tự nếu chưa migrate save.
Dùng `Config.stop_position(i)`, không copy tọa độ vào UI hoặc order.

### APIs/signal cần giữ

| Phần | API / signal |
|---|---|
| GameState | `create_character(name, shirt, plate, origin)`, `resume_game()`, `sleep_next_day()`, `living_action(id)`, `refuel()`, `buy_upgrade(id)` |
| GameState | `phase_changed(phase)`, `time_advanced(previous,current)`, `changed`, `day_started`, `notice(message)`, `save_failed(message)` |
| OrderManager | `interact_at(world_position)`, `target_index()`, `cargo_shock(strength)`, `target_changed(index)`, `message_received(message)` |
| Player | `hard_brake(strength)`, `strong_impact(strength)`, `restore_pose()`, `speed` |
| InputMap | `gas`, `brake`, `steer_left`, `steer_right`, `interact` |

## Giai đoạn Antigravity Web tiếp theo

Ưu tiên giữ core hiện tại, chỉnh scene/UI độc lập rồi test mỗi thay đổi:

- [ ] Chuyển UI runtime sang `scenes/ui/*.tscn`: StartMenu, CharacterCreator,
  WorkHUD, PhoneOrderPanel, MessagePopup, DaySummary, RoomMenu. Giữ API/signal.
- [ ] Tạo `Room.tscn` primitive thật: giường, bàn, cửa, xe cạnh phòng;
  nối phase room qua camera/scene, hiện MVP dùng menu trên nền city.
- [ ] Nâng cấp City thành các khu phố, vạch đường, hàng quán, hẻm, đèn giao
  thông; mesh instancing/MultiMesh cho prop lặp, collision đơn giản.
  Thêm `PickupArea` / `DeliveryArea` (Area3D + shape) nếu cần trigger,
  vẫn dùng OrderManager làm nguồn quyết định nhận/giao.
- [ ] Thêm minimap hoặc route 2D; marker và hướng tương đối hiện có.
- [ ] Nâng Visual xe/rider (tay, ghi đông, bánh quay, animation), màu áo/biển số,
  camera collision/spring arm; không làm thay đổi collision gameplay.
- [ ] Mưa: thêm hiệu ứng hạt nhẹ, mặt đường ướt, âm báo tự tạo nếu cần.
  Hiện giảm tốc và ánh sáng, chưa có mô phỏng nước động.
- [ ] UI nút có vùng chạm lớn; đo notch, home indicator, layout tablet,
  hai ngón trái/phải + ga/phanh, keyboard focus, app background/foreground.
- [ ] Tối ưu thực tế: profile CPU/GPU draw calls trên máy tầm trung,
  giảm scale/shadow/LOD nếu không đạt mục tiêu 60 FPS. Kiểm tra Vulkan Mobile.
- [ ] Polish: icon/logo riêng, localization nếu mở thị trường khác,
  save validation/migration nâng cao, accessibility, QA store.

## Checklist MVP v1.0

- [x] Godot 4.8, Mobile, landscape, safe area cơ bản; scene thuần text, không asset ngoài.
- [x] Tạo nhân vật: tên, màu áo, biển số, xuất thân; nghề food_shipper.
- [x] Xe ga/phanh/lùi, lái theo tốc độ, lean, va chạm slide + tín hiệu xóc.
- [x] Đơn ngẫu nhiên (nhận → lấy → giao); điểm marker, hướng, giá/tip/quality.
- [x] 4 sự cố: boom/không nghe máy, đổi địa chỉ, mưa, đổ nước khi xóc.
- [x] 06:30 → 07:00 → 17:00 → 18:00; phạt/trả lương không nhân đôi; phòng trọ.
- [x] Sổ ngày, thể lực/tinh thần, chi phí sống, xăng, giá/nâng cấp, rent debt.
- [x] Offline checkpoint + backup; không yêu cầu tài khoản hay mạng trong game.
- [x] Export presets, workflow_dispatch, Android ARM64/SDK 36, iOS unsigned.
- [x] Smoke test logic headless (không thay thế test thiết bị).
- [ ] Build APK/AAB thực trên GitHub Actions; xác nhận chữ ký và cài thiết bị.
- [ ] Build unsigned IPA thực trên macOS runner; ký/phân phối bằng quy trình Apple phù hợp.
- [ ] QA hiệu năng/touch/notch, kiểm thử đời thực Android/iPhone, chính sách store.

## GitHub Actions (không cần PC)

Sau khi owner review và merge PR vào main, mở **Actions → Manual mobile build →
Run workflow**. Workflow chỉ có `workflow_dispatch`; không tự chạy khi push/PR.
Mặc định chỉ Android debug (Linux); chọn release/AAB/iOS khi cần.
iOS runner macOS có thể tính quota khác Linux; kiểm tra allowance trước.
Không dựa vào việc public/private để đảm bảo miễn phí.

- **android=true**: APK debug, tự tạo khóa debug tạm cho mỗi lần chạy.
  Debug APK các lần build có thể khác chữ ký, phải gỡ app cũ trước khi cài
  (có thể mất save). Không dùng debug APK phát hành thương mại.
- **android_release=true**: APK release ký bằng keystore chính chủ.
- **android_aab=true**: AAB release ký upload key, dùng để nộp Play sau QA.
  Có thể chọn riêng AAB hoặc APK. Cả hai dùng package name
  `com.skynowanh.shippersimulator` (đề xuất tạm, owner xác nhận trước store).
- **ios=true**: export Xcode project, build arm64 iPhoneOS, no code signing,
  pack `Payload/ShipperSimulator.app` thành unsigned IPA.
  IPA unsigned **không thể cài trực tiếp như IPA đã ký, cũng chưa đủ để nộp App Store**.
  Phải sign/provision distribute theo tài khoản Apple hợp lệ sau này.

Secrets tại **Settings → Secrets and variables → Actions**:

| Secret | Giá trị |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | Base64 của file keystore upload/release do owner giữ |
| `ANDROID_KEY_ALIAS` | Alias khóa |
| `ANDROID_KEYSTORE_PASSWORD` | Mật khẩu keystore/key (dùng cùng mật khẩu để Godot export) |
| `IOS_TEAM_ID` | Không bắt buộc cho unsigned: 10 ký tự Apple Team ID nếu exporter cần đúng ID |

Không upload file keystore vào Git, không đưa password vào export config,
không in secret. Godot nhận password qua env; thiếu secret release thì fail rõ,
không fallback sang debug hoặc tạo khóa release khác. Team ID
`0000000000` trong preset chỉ là placeholder dành cho unsigned build.
Artifacts giữ 7 ngày và nằm ở cuối trang workflow run:
`ShipperSimulator-Android`, `ShipperSimulator-iOS-unsigned`.
Tải ZIP từ GitHub Actions bằng trình duyệt trên điện thoại và giải nén.

**Cấu hình đã chọn:** Godot editor/templates 4.8-stable cùng phiên bản,
JDK 17, Android API >=28, target API 36, arm64-v8a; iOS tối thiểu 16,
arm64. Xác nhận lại yêu cầu store và Xcode ngay trước khi phát hành.
Tham chiếu: [Android export](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_android.html),
[iOS export](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_ios.html),
[iOS export properties](https://docs.godotengine.org/en/stable/classes/class_editorexportplatformios.html).

## QA local (tùy chọn, runner có thể thực hiện)

```bash
godot --headless --editor --path . --import --quit
XDG_DATA_HOME="$(mktemp -d)" godot --headless --path . res://tests/smoke.tscn
godot --path .
```

Desktop: W/↑ ga, S/↓ phanh và giữ để lùi, A/D hoặc ←/→ lái, E/Space tương tác.
Điện thoại: các nút ảo đa chạm; dùng nút ĐỔ XĂNG để refuel trong MVP.
Không cần GPS/Internet. Paused app lưu checkpoint; test save corrupt/backup,
thoát giữa đơn, reload, chốt sổ, nợ tiền trọ, mua cấp tối đa, low fuel,
trượt tường và phanh khi đang chở hàng.

**Giới hạn hiện tại:** giao diện/đồ họa placeholder, minimap/traffic/NPC/
room mesh chưa có; nghề ngoài food_shipper chưa mở. Chưa có benchmark GPU
thiết bị thật hoặc CI artifact; không khẳng định 60 FPS hay store-ready.
