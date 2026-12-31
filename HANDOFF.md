# HANDOFF — 1 Ngày Làm Shipper Sài Gòn • MVP v1.1 (Visual & Mobile UX Polish)

**Mục tiêu:** prototype di động 3D stylized/low-poly offline, không dùng asset ngoài.
Godot 4.8 stable / GDScript / renderer Mobile / landscape.
Giữ nguyên lõi gameplay/config đã ổn định và 24/24 headless smoke test; không merge hoặc phát hành thương mại trước khi chủ dự án duyệt và kiểm thử thiết bị thật.

## Kiến trúc & cây thư mục

```text
.
├── .github/workflows/build.yml  # Manual Android/iOS CI
├── .gitignore                   # cache, khóa ký, output
├── README.md
├── HANDOFF.md                   # tài liệu này
├── project.godot                # autoload, input, Mobile, landscape
├── export_presets.cfg           # Android APK/AAB và iOS Xcode
├── scenes/
│   ├── main.tscn                # composition root (City + Room + Player + HUD)
│   ├── player.tscn              # xe máy low-poly + shipper + thùng giữ nhiệt
│   └── room.tscn                # cảnh phòng trọ Sài Gòn 3D (diorama lúc 18:00)
├── scripts/
│   ├── config.gd                # Config autoload: toàn bộ balance chính (giữ nguyên)
│   ├── game_state.gd            # GameState autoload: economy, save, ca làm (giữ nguyên)
│   ├── order_manager.gd         # một đơn, deadline, sự cố đời thường (giữ nguyên)
│   ├── vehicle_controller.gd    # CharacterBody3D arcade-sim + hoạt ảnh xe & shipper
│   ├── city.gd                  # phố Sài Gòn low-poly, MultiMesh vạch đường, prop chia sẻ
│   ├── room.gd                  # dựng phòng trọ 3D, nội thất, quạt xoay, đồ nghề, nhân vật nghỉ
│   ├── minimap.gd               # minimap radar 2D & chỉ đường theo trục lưới phố
│   ├── main.gd                  # kết nối signals, camera phố/phòng trọ, mưa MultiMesh, marker
│   ├── hud.gd                   # HUD landscape, safe-area, bảng 2 cột
│   └── touch_controls.gd        # router raw touch theo ngón, hitbox = rect hiển thị
└── tests/
    ├── smoke.tscn
    ├── smoke.gd                 # 24 kiểm thử logic & vật lý headless (giữ nguyên)
    ├── mobile_controls.tscn
    └── mobile_controls.gd       # regression đa chạm, phanh/lùi, va chạm, safe-area
```

Godot tạo thêm file `*.gd.uid` (text, nên giữ trong Git); không commit
`.godot/`, `android/`, `build/`, artifact mobile hoặc khóa ký. Scene
và script là nguồn chính; không sửa cache/import sinh tự động.

### Tách trách nhiệm

- **Config** là dữ liệu balance: giờ, tốc độ, lực, xăng, kinh tế, 4 nghề,
  giá nâng cấp, sinh hoạt, khách hàng, mốc đường. Chỉ `food_shipper` được mở;
  COD (lương tuần), truck (kèo qua điện thoại), VIP (hợp đồng/tháng)
  hiện chỉ là dữ liệu, chưa có gameplay/payout riêng.
- **GameState** giữ dữ liệu tiền/thể lực/tinh thần/uy tín/nợ trọ/ngày,
  hồ sơ, nghề, cấp nâng cấp, xăng, đơn đang làm, sổ và pose xe. Không lưu node.
  UI chỉ gọi API action, không tự cộng tiền. Save schema v1:
  `user://save.json`, ghi `.tmp` rồi rename, giữ `.bak` của checkpoint cũ.
  Autosave 5 s lúc đang ngoài phòng trọ; save khi đổi trạng thái/đơn/giao dịch,
  pause app hoặc đóng cửa sổ. Không có cloud sync; tiến trình không chạy khi đóng.
- **OrderManager** tạo đơn một lần theo RNG, lưu cờ sự kiện trong order để
  không roll lại sau restart; kiểm tra khoảng cách phẳng và thời hạn, gửi signal.
  Chỉ đơn đã nhận mới bị phạt. Phí dựa trên đường lưới Manhattan, không phải
  GPS/định tuyến thành phố thật. Tip theo chất lượng; lạnh/xóc giảm tiền.
- **Vehicle (`vehicle_controller.gd` + `player.tscn`)** dùng `move_and_slide()`,
  `CollisionShape3D` không nghiêng; chỉ nhánh `Visual` nghiêng và diễn hoạt:
  bánh trước/sau có mâm & nan hoa quay theo vận tốc, cổ lái/ghi đông (kèm đèn pha,
  giá đỡ điện thoại) xoay theo hướng rẽ, đèn hậu sáng đỏ khi phanh, giảm xóc
  nhún/rung thùng hàng khi phanh gấp hoặc va chạm, nhân vật shipper thở idle,
  chống chân trái khi xe dừng, cúi người khi tăng tốc/ôm cua và gật tay khi nhận/giao.
- **City (`city.gd`)** dựng lưới phố Sài Gòn 5×5 low-poly sạch sẽ: mặt đường nhựa
  (đổi độ bóng khi mưa), vạch đứt tim đường & vạch qua đường gom trong một
  `MultiMeshInstance3D` (`RoadMarkings`), dãy nhà ống nhiều màu có cửa cuốn,
  bảng hiệu, mái hiên, ban công, cửa sổ sáng đèn, bồn nước sân thượng, cây xanh
  hai tầng tán, đèn đường, đèn giao thông và 8 điểm dừng (`StopPad` + bảng hiệu góc vỉa hè).
- **Room (`room.tscn` + `room.gd`)** dựng cảnh phòng trọ 3D diorama tách biệt tại
  `(220, 0, 220)` chỉ bật khi `phase == "room"`: sàn gạch men, tường sơn hai màu,
  cửa sổ khung sắt nhìn ra phố đêm, giường đơn, kệ nón bảo hiểm, bàn gỗ thấp
  (tô cơm tấm, ly cà phê, điện thoại), quạt cây xoay cánh, áo khoác theo màu nhân vật,
  góc đồ nghề phản ánh cấp nâng cấp và nhân vật ngồi ghế nhựa nghỉ ngơi.
- **Main (`main.gd`)** nối signals, đổi màu/nhãn `TargetMarker` (vàng cam khi nhận,
  xanh ngọc khi giao, kèm vòng tròn mặt đất co giãn), chuyển mượt giữa camera bám xe
  ngoài phố và camera góc 3/4 nhìn vào phòng trọ 3D lúc 18:00, bật hiệu ứng hạt mưa
  nhẹ bằng `MultiMeshInstance3D` (`Camera3D/RainFX`) và mặt đường ướt.
- **HUD (`hud.gd`) & Minimap (`minimap.gd`)** bố trí chuẩn landscape di động, tự động
  tính vùng `SafeArea` từ `DisplayServer.get_display_safe_area()`, chuyển về tọa độ
  viewport bằng inverse screen transform và giao với vùng game; fallback lề bảo thủ
  khi host LiveContainer trả safe-area cũ/sai tỷ lệ hoặc không có notch:
  - Góc trên trái: `StatusCard` (ngày, giờ, thời tiết, sao, ví VND, nút `+ XĂNG` nhanh
    và 3 thanh Sức / Tinh thần / Xăng).
  - Giữa trái: `OrderCard` (trạng thái đơn, lộ trình, giờ hẹn, thanh Độ nóng & Nguyên vẹn).
  - Góc trên phải: `MinimapCard` vẽ lưới phố 2D, ghim điểm nhận/giao, mũi tên hướng xe
    và đường dẫn Manhattan bám theo trục phố kèm chỉ dẫn rẽ & khoảng cách.
  - Dưới trái / dưới phải: 6 pad trong `TouchControls` (`steer_left`, `steer_right`,
    `brake`, `gas`, `reverse`, `interact`), hitbox trùng rect hiển thị;
    đồng hồ tốc độ `SpeedPill` ở giữa dưới.
  - Giữa trên (dưới thanh trạng thái): thông báo nổi `Message` không chặn cảm ứng.
  - Các màn hình Hồ sơ nhân vật, Chốt sổ 17:00 và Phòng trọ 18:00 dùng bố cục 2 cột gọn
    trong chiều cao landscape; riêng ở Phòng trọ, bảng điều khiển neo sang phải để mở
    trọn tầm nhìn cảnh phòng trọ 3D bên trái.

```text
START → CreateCharacter / Continue
      → MORNING (06:30; 12 giây thực)
      → WORK (07:00–17:00; 4 phút thực)
           offer → pickup → delivery → completed / failed
      → SUMMARY (17:00; phạt đơn chưa giao, trả lương ngày đúng 1 lần)
      → ROOM (18:00; cảnh phòng trọ 3D + ăn, cà phê/nhậu, xăng, nâng cấp, trả nợ)
      → SLEEP (ngày 30/60/... thu tiền trọ, thiếu ghi nợ)
      → MORNING ngày mới
```

Tỉ lệ: 2,5 phút game / giây thực = 2,5 giờ game / phút thực.
Mốc 17:00 khóa đơn và tính sổ, không phát sinh đơn trong summary.
Có thể nhấn VỀ PHÒNG TRỌ để chạy đồng hồ từ 17:00 đến 18:00 nhanh.
Giá VND trong Config là thông số gameplay giả định, không phải giá thị trường.

## Node contracts

```text
Main (Node3D; main.gd)
├── WorldEnvironment
├── Sun (DirectionalLight3D)
├── City (Node3D; city.gd)
│   ├── Ground / AsphaltBase / RoadNS / RoadEW / RoadMarkings (MultiMeshInstance3D)
│   ├── Sidewalk / Townhouse / Roof / Awning / Balcony / Tree / Lamp / Signal
│   ├── StaticBody3D + CollisionShape3D (nhà, sàn, biên)
│   └── StopPad + StopKiosk + Label3D (8 điểm nhận/trả, tạo runtime)
├── Room (Node3D; room.tscn / room.gd, bật khi phase == "room")
├── Player (CharacterBody3D; player.tscn / vehicle_controller.gd)
│   ├── CollisionShape3D
│   └── Visual (Node3D)
│       ├── Body (+ LegShield, Seat, RearRack, Exhaust, Taillight, PlateBoard, Steering)
│       ├── FrontWheel / RearWheel (+ Rim, SpokeA, SpokeB)
│       ├── Cargo (+ Lid, ReflectBack)
│       ├── Rider (+ LeftArm, RightArm, Hips, LeftLeg, RightLeg)
│       ├── Helmet (+ Face, Visor, HelmetStripe)
│       └── Plate (Label3D)
├── Camera3D
│   └── RainFX (Node3D; 2 lớp MultiMesh mưa nhẹ)
├── TargetMarker (Node3D)
│   ├── Beam (MeshInstance3D)
│   ├── GroundRing (MeshInstance3D)
│   └── Label3D
├── OrderManager (Node; order_manager.gd)
└── HUD (CanvasLayer; hud.gd)
    └── SafeArea (Control, runtime)
        ├── WorkUI (StatusCard, OrderCard, MinimapCard/Minimap, SpeedPill)
        │   └── TouchControls (Control; touch_controls.gd)
        │       ├── steer_left / steer_right (PanelContainer)
        │       ├── brake / gas (PanelContainer)
        │       └── reverse / interact (PanelContainer)
        ├── MenuLayer (Start / CharacterCreator / DaySummary / RoomDashboard 2 cột)
        └── Message (PanelContainer toast, runtime, MOUSE_FILTER_IGNORE)
```

Tên node cấp một và `Player/Visual/Rider`, `Plate`, `TargetMarker/Label3D`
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
| InputMap | `gas`, `brake`, `reverse`, `steer_left`, `steer_right`, `interact` |
| TouchControls | `register_pad(action, pad)`, `action_strength(action)`, `set_enabled(bool)`, `release_all()`; signals `action_changed(action, pressed)`, `interact_requested` |
| HUD | `safe_rect_for(view, screen_safe, canvas_to_screen, mobile)` (static), `safe_area_override` test-only |

### Contract điều khiển mobile / LiveContainer (iOS)

- Router `HUD/SafeArea/WorkUI/TouchControls` nhận `InputEventScreenTouch` và
  `InputEventScreenDrag` ở `_input` trước GUI; các pad không dùng Button mouse
  focus hay TouchScreenButton shape để tránh lệch hitbox. Mỗi `event.index` sở hữu
  một action; đa ngón độc lập (kể cả nhiều ngón trên cùng pad). Trượt ngón lái
  trái ↔ phải để đổi hướng, giữ ngón tại pedal bất kỳ cho đến khi thả/hủy.
  Touch gameplay riêng với InputMap phím vật lý: Player hợp nhất hai nguồn bằng
  max; `interact_requested` gọi Main._interact() một lần mỗi lần bắt đầu nhấn.
  Không tự phát touch giả từ chuột; giữ mouse-from-touch để menu/đổ xăng dùng được.
- Chỉ bật pad ở phase work; hủy mọi quyền sở hữu khi rời phase, app mất focus,
  pause, relayout/resize hoặc node bị ẩn. Event canceled/release giải phóng
  đúng ngón, không gọi Input.action_release() trên phím vật lý.
- Phanh luôn hãm về 0 dù đang tiến/lùi. Lùi dùng action riêng `reverse` (R hoặc
  pad LÙI), hãm trước khi đổi chiều; phanh ưu tiên hơn ga/lùi, giữ ga + lùi cũng
  hãm về 0. `Config.VEHICLE.low_speed_turn_scale` giúp đánh lái khi đề-pa/áp
  tường mà không đổi max speed, fuel, cargo signals hay va chạm. Không teleport.
- `project.godot` dùng landscape cố định (`orientation=0`), canvas_items + expand
  + fractional scale; Main yêu cầu lại landscape khi mở/resume mobile. iOS
  Xcode lấy orientation từ project; `export_presets.cfg` không cần plist override
  trùng orientation. Nếu LiveContainer tạm báo window dọc, HUD chuyển sang
  keep (letterbox 16:9) cho đến khi frame ngang, không kéo giãn UI dọc.
- Safe area: map rect vật lý về cùng canvas (screen transform, gồm scale/origin),
  loại rect sai tỷ lệ hoặc cũ nếu giao với viewport dưới 65% một chiều; giao
  với padding dự phòng (màn hình siêu dài tối đa ngang 88, đáy 40 đơn vị logic).
  Cập nhật khi resize/resume và mỗi 0,5 s để bắt thay đổi inset không có resize.
  `safe_area_override` nhận Rect2i screen space chỉ để mô phỏng test.
- Trước QA iPhone: test giữ GA + TRÁI/PHẢI, PHANH + lái, đổi từ phanh sang LÙI,
  luân phiên chạm, thả ngoài vùng, mở/đóng host giữa ca, kiểm cả các góc/màn hình
  khi mount bằng LiveContainer. Host có thể override orientation/insets bên
  ngoài Godot; phải xác minh trên iPhone thật, không kết luận từ headless.

## Trạng thái hoàn thiện Visual & Mobile UX (v1.1) và bước tiếp theo

- [x] Giao diện HUD/Menu gọn đẹp chuẩn landscape, né `SafeArea` & màn hình tai thỏ/siêu dài, nút cảm ứng đa chạm lớn, bảng 2 cột không tràn chiều cao 720p.
- [x] Cảnh phòng trọ 3D (`scenes/room.tscn` + `scripts/room.gd`): giường, bàn ăn/cà phê, cửa sổ phố đêm, quạt xoay, góc đồ nghề nâng cấp và nhân vật ngồi nghỉ; nối camera tự động khi sang phase `room` lúc 18:00.
- [x] Nâng cấp đồ họa low-poly cho `City`: dãy nhà ống Sài Gòn, mái hiên, ban công, bồn nước sân thượng, cây xanh, đèn đường, đèn giao thông và `MultiMeshInstance3D` cho vạch đường/vạch qua đường.
- [x] Minimap radar 2D (`scripts/minimap.gd`) hiển thị lưới đường, vị trí/hướng xe, ghim điểm nhận/giao và vạch chỉ đường Manhattan theo trục phố.
- [x] Nâng cấp `Visual` xe máy & hoạt ảnh nhân vật cơ bản: bánh xe nan hoa quay, bẻ ghi đông, đèn phanh, nhún thùng hàng, thở idle, chống chân khi dừng, nghiêng người khi chạy/vào cua, vẫy/gật khi nhận-giao.
- [x] Hiệu ứng mưa nhẹ bằng `MultiMeshInstance3D` quanh camera + mặt đường nhựa ướt bóng khi trời mưa chiều.
- [ ] (Tùy chọn mở rộng) Tách riêng từng màn hình UI thành `scenes/ui/*.tscn` hoặc thêm âm thanh động cơ/mưa procedural nếu dự án mở rộng quy mô.
- [ ] (Tùy chọn gameplay mở rộng) Giao thông AI/NPC trên phố, mở khóa 3 nghề còn lại (`cod_courier`, `cargo_truck`, `vip_express`).
- [ ] Tối ưu & đo đạc thực tế trên thiết bị Android/iPhone tầm trung (profile CPU/GPU draw calls, kiểm tra cảm ứng đa điểm, notch thực tế và Vulkan Mobile).
- [ ] Polish phát hành: icon/logo riêng, kiểm tra chính sách Google Play / App Store.

## Checklist MVP

- [x] Godot 4.8, Mobile, landscape, safe area & ultra-wide margin; scene thuần text, không asset ngoài.
- [x] Tạo nhân vật: tên, màu áo, biển số, xuất thân; nghề `food_shipper`.
- [x] Xe ga/phanh/lùi, lái theo tốc độ, lean, hoạt ảnh xe/nhân vật, va chạm slide + tín hiệu xóc.
- [x] Đơn ngẫu nhiên (nhận → lấy → giao); điểm marker, minimap chỉ đường, giá/tip/quality.
- [x] 4 sự cố: boom/không nghe máy, đổi địa chỉ, mưa (kèm hiệu ứng hạt & đường ướt), đổ nước khi xóc.
- [x] 06:30 → 07:00 → 17:00 → 18:00; phạt/trả lương không nhân đôi; cảnh phòng trọ 3D.
- [x] Sổ ngày, thể lực/tinh thần, chi phí sống, xăng, giá/nâng cấp, rent debt.
- [x] Offline checkpoint + backup; không yêu cầu tài khoản hay mạng trong game.
- [x] Export presets, workflow_dispatch, Android ARM64/SDK 36, iOS unsigned.
- [x] 24/24 Smoke test logic & vật lý headless chạy xanh sạch (`Smoke failures: 0`); nguyên bộ test cũ.
- [x] 28/28 mobile regression headless (Godot 4.8.stable), 0 failure: đa ngón, phanh/lùi, thoát va tường, tương tác, safe-area và lifecycle.
- [ ] Build APK/AAB thực trên GitHub Actions; xác nhận chữ ký và cài thiết bị.
- [ ] Build unsigned IPA thực trên macOS runner; ký/phân phối bằng quy trình Apple phù hợp.
- [ ] QA hiệu năng/touch/notch trên điện thoại Android/iPhone thật trước khi phát hành store.

## GitHub Actions (không cần PC)

Sau khi owner review và merge PR vào `main`, mở **Actions → Manual mobile build →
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
[iOS export](https://docs.godotengine.org/en/stable/tutorials/exporting_for_ios.html),
[iOS export properties](https://docs.godotengine.org/en/stable/classes/class_editorexportplatformios.html).

## QA local (tùy chọn, runner có thể thực hiện)

```bash
godot --headless --editor --path . --import --quit
XDG_DATA_HOME="$(mktemp -d)" godot --headless --path . res://tests/smoke.tscn
XDG_DATA_HOME="$(mktemp -d)" godot --headless --path . res://tests/mobile_controls.tscn
godot --path .
```

Desktop: W/↑ ga, S/↓ chỉ phanh, R lùi, A/D hoặc ←/→ lái, E/Space tương tác.
Điện thoại: các nút ảo đa chạm ở 2 góc dưới; dùng nút `+ XĂNG` trên thanh trạng thái
hoặc trong Phòng trọ để đổ xăng. Không cần GPS/Internet. Paused app lưu checkpoint;
test save corrupt/backup, thoát giữa đơn, reload, chốt sổ, nợ tiền trọ, mua cấp tối đa,
low fuel, trượt tường và phanh khi đang chở hàng.

**Giới hạn hiện tại:** chưa có giao thông AI/NPC hay âm thanh; các nghề ngoài
`food_shipper` chưa mở. Chưa có benchmark GPU trên thiết bị di động thật hoặc
chữ ký phát hành store; cần QA thiết bị thật trước khi công bố rộng rãi.

## Phase 1 – iOS/LiveContainer UX (branch fix/phase1-ios-livecontainer-ux)
- **Landscape**: `project.godot` `orientation.ios=2` (LandscapeRight, khớp Orientation Lock của LiveContainer), plist `UIInterfaceOrientation` trong `export_presets.cfg`, `Main._enforce_landscape()` gọi lúc boot/resume/focus/đổi phase và retry khi cửa sổ portrait. Trong LiveContainer nên bật: giữ app → Settings → Orientation lock → Landscape.
- **SafeArea**: `HUD._apply_keyboard_inset()` nâng MenuLayer theo chiều cao bàn phím ảo (ô nhập hồ sơ không bị che). `safe_rect_for` giữ nguyên.
- **Nhãn 3D**: `City.compute_label_lod` / `update_stop_labels` + `Main._update_3d_labels`: ẩn khi <7.2m (xe) / <8.8m (camera), thu nhỏ/mờ dần theo khoảng cách; nhãn ĐIỂM GIAO nhỏ hơn và cao hơn.
- **Minimap**: heading-up (xoay theo `rotation.y` xe), mũi tên hướng đi cố định giữa, chữ B chỉ hướng bắc, tuyến rẽ Manhattan có chevron, ghim ngoài tầm kẹp vào mép.
- **Test**: import OK, smoke 24/24, mobile_controls 28/28 (headless).
- **Chưa kiểm chứng**: iPhone/LiveContainer thật; plist export iOS chưa validate được cục bộ (thiếu export template). Chưa merge cho tới khi owner duyệt và test máy thật.
