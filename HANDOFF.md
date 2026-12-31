# HANDOFF — 1 Ngày Làm Shipper Sài Gòn • MVP v1.1 (Visual & Mobile UX Polish)

## QA 1.0.2 (3) — City V2 OSM pilot (separate save)
- QA-only default scene swaps to a 383 × 387 m real OSM-derived, offline neighborhood. Grid city remains available for regression tests; not a production merge. Source, ODbL attribution and reproducible commands in tools/osm_sources/README.md. Buildings are approximate footprints; streets, geometry, graph and fictional facility anchors used offline.
- Runtime graph: 98 mutually reachable nodes, 101 SCC segments / 103 connected directed road segments. 12 separated safe parking bays (4 pickups/4 deliveries/3 services/spawn), road GPS with one-way support, no fictitious shortcuts through blocks, building-wall and perimeter collision. Existing delivery/economy logic retained; no old grid signals active. Six physical graph-routed AI motorbikes, three explicitly simulated signal junctions (11 approaches) and visible signals/stop lines, cooldown/warning rules, no invisible police witness. This is a pilot, not fully validated real road traffic.
- Planar CC0 asphalt texture with normal/roughness, ambient color, short mobile sun shadows, haze, instanced facade detail, licensed sidewalk props. Higher-detail Vietnamese asset pack pending separate asset PR, no overlapping edits.
- Save isolation: user://city_v2_qa_save.json only; previous user://save.json is untouched. Resume a QA active order and coordinates safely; day reset uses graph spawn. Do not distribute as commercial replacement.
- QA local: 132 graph routes, 21 runtime checks (12 clear bays + pickup/delivery), six AI moving and zero overlapping pairs in 900 simulation frames, 11/11 visible signal crossings and 12 clear curb approaches, app-launch and separate-save/active-order relaunch PASS; all prior Godot and Python suites pass. Pack must include assets/zones/osm_city_v2/road_graph.tres and all four economy JSON files. No physical iPhone or Android FPS/heat/visual quality approval.
- Build iOS only on dedicated QA push branch feat/osm-city-v2-runtime with [qa-ios]; never merge without owner's acceptance.

## QA 1.0.1 (2) — Curbside city / Visual pass 1
- Fix all 8 pickup/drop-off centers: compact bike bays parallel to the street, 16 m from intersections and 5.5 m off the road centerline. Stable IDs preserve save / active-order compatibility. Frontage labels, actual geometry, minimap and route length share the same world coordinates. Interactions no longer require entering a signal zone.
- Real asphalt 512px PBR (CC0 Poly Haven) with planar baked UV; small CC0 KayKit furniture placed outside parking zones. See assets/vendor/THIRD_PARTY_NOTICES.md. Corrected ambient source (Color, not Sky with no sky); lower follow camera with collider ray protection. City remains the original grid in this QA; an OSM conversion is a separate work in progress, not a playable map yet.
- Regression: tests/curbside_map.tscn checks all 8 parking spaces, no stop-line crossing for curb approaches, and 56 routing pairs; 80 checks. Existing 8 Godot suites and 44 Python tests pass locally. Device graphics and feel still require real iPhone acceptance.
- QA-only push trigger is limited to branch fix/curbside-delivery-city-qa with commit marker [qa-ios]. Android is not triggered. Do not auto-merge main or publish.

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
├── assets/
│   └── zones/
│       └── city_sample.glb      # Bản đồ mẫu tĩnh phố Sài Gòn bake offline từ pipeline OSM/DEM
├── docs/
│   └── osm_dem_pipeline.md      # quy trình bake tĩnh .osm + DEM sang Zone .tscn (offline)
├── tools/
│   └── bake_city_glb.py         # script offline bake .glb mẫu (scale 1:1, offset (0,0,0))
├── scenes/
│   ├── main.tscn                # composition root (City/Zone + Traffic + Services + Room + Player + HUD)
│   ├── player.tscn              # xe máy low-poly + shipper + thùng giữ nhiệt
│   ├── room.tscn                # cảnh phòng trọ Sài Gòn 3D (diorama lúc 18:00)
│   └── zones/
│       ├── map_city.tscn        # Zone phố Sài Gòn 5×5 nạp CityGLB tĩnh + collider BoxShape3D gọn
│       ├── map_rural.tscn       # Zone nông thôn (placeholder phẳng + rào biên)
│       └── map_mountain.tscn    # Zone miền núi (placeholder phẳng + rào biên)
├── scripts/
│   ├── config.gd                # Config autoload: toàn bộ balance, 4 nghề, đèn/AI/CSGT, dịch vụ, zones
│   ├── game_state.gd            # GameState autoload: economy, 4 nghề, khóa đơn dở, CSGT, độ bền xe, save
│   ├── order_manager.gd         # một đơn, hệ số theo nghề, deadline, sự cố đời thường
│   ├── vehicle_controller.gd    # CharacterBody3D arcade-sim + hoạt ảnh xe/shipper + kẹp biên an toàn
│   ├── zone.gd                  # base class & contract chung cho mọi địa hình Zone
│   ├── city.gd                  # Zone phố Sài Gòn nạp city_sample.glb + BoxShape3D nhà/rào biên + nhãn 3D
│   ├── traffic.gd               # đèn xanh/vàng/đỏ đếm ngược, 8 AI chạy tuyến cố định, CSGT bắt đèn đỏ
│   ├── services.gd              # tương tác ven đường: trạm xăng, tiệm sửa xe, phòng trọ nghỉ trưa
│   ├── nav_hint.gd              # hysteresis + debounce chống nháy QUAY ĐẦU (<15 m) đồng bộ minimap
│   ├── room.gd                  # dựng phòng trọ 3D, nội thất, quạt xoay, đồ nghề, nhân vật nghỉ
│   ├── minimap.gd               # minimap radar 2D xoay theo xe, hẻm Sài Gòn, ghim dịch vụ & NavHint
│   ├── main.gd                  # kết nối signals, load_zone(), cảnh báo biên, camera, mưa MultiMesh
│   ├── hud.gd                   # HUD landscape, nút NGHỀ + JobPopup trong SafeArea, phòng trọ, safe-area
│   └── touch_controls.gd        # router raw touch theo ngón, hitbox = rect hiển thị
└── tests/
    ├── smoke.tscn
    ├── smoke.gd                 # 24 kiểm thử logic & vật lý headless (giữ nguyên)
    ├── mobile_controls.tscn
    ├── mobile_controls.gd       # 28 regression đa chạm, phanh/lùi, va chạm, safe-area
    ├── phase2.tscn
    ├── phase2.gd                # 42 kiểm thử Phase 2: debounce nav, đèn/AI/CSGT, 4 nghề, dịch vụ, zones
    ├── phase3a.tscn
    └── phase3a.gd               # 33 kiểm thử Phase 3A: UI/khóa 4 nghề, map_city .glb, BoxShape3D, minimap
```

Godot tạo thêm file `*.gd.uid` (text, nên giữ trong Git); không commit
`.godot/`, `android/`, `build/`, `raw_gis/`, artifact mobile hoặc khóa ký. Scene
và script là nguồn chính; không sửa cache/import sinh tự động.

### Tách trách nhiệm

- **Config** là dữ liệu balance: giờ, tốc độ (`max_speed = 17.0` giữ nguyên), lực, xăng,
  kinh tế, 4 nghề đã mở (`food_shipper` lương ngày, `cod_courier` lương tuần, `cargo_truck`
  phí chuyến/gig, `vip_express` hợp đồng tháng), nâng cấp, sinh hoạt, biên bản đồ (`BOUNDS`),
  debounce điều hướng (`NAV`), đèn & tuyến AI (`TRAFFIC`, `AI_ROUTES`), CSGT (`POLICE`),
  3 điểm dịch vụ (`SERVICES`) và danh mục địa hình (`ZONES`).
- **GameState** giữ dữ liệu tiền/thể lực/tinh thần/uy tín/nợ trọ/ngày,
  hồ sơ, nghề (`set_job`), cấp nâng cấp, xăng, độ bền xe (`bike_condition`, `repair_bike`),
  mức cảnh báo CSGT (`traffic_warnings`, `traffic_violation`), nghỉ trưa (`rest_at_room`),
  đơn đang làm, sổ và pose xe. Không lưu node.
  UI/Services chỉ gọi API action, không tự cộng trừ tiền. Save schema v1 (tương thích ngược):
  `user://save.json`, ghi `.tmp` rồi rename, giữ `.bak` của checkpoint cũ.
  Autosave 5 s lúc đang ngoài phòng trọ; save khi đổi trạng thái/đơn/giao dịch,
  pause app hoặc đóng cửa sổ. Không có cloud sync; tiến trình không chạy khi đóng.
- **OrderManager** tạo đơn cho cả 4 nghề theo RNG + hệ số nghề (`Config.job_value`),
  lưu cờ sự kiện trong order để không roll lại sau restart; kiểm tra khoảng cách phẳng và
  thời hạn, gửi signal. Chỉ đơn đã nhận mới bị phạt. Phí dựa trên đường lưới Manhattan.
  Tip theo chất lượng; đồ ăn nguội theo thời gian (`cold_chain`), các nghề hàng khô chỉ giảm nguyên vẹn khi xóc.
- **Vehicle (`vehicle_controller.gd` + `player.tscn`)** giữ nguyên cảm giác lái & thông số vật lý gốc,
  dùng `move_and_slide()`, kẹp failsafe theo `play_limit` của Zone đang nạp để không lọt khỏi biên;
  `CollisionShape3D` không nghiêng; chỉ nhánh `Visual` nghiêng và diễn hoạt:
  bánh trước/sau có mâm & nan hoa quay theo vận tốc, cổ lái/ghi đông (kèm đèn pha,
  giá đỡ điện thoại) xoay theo hướng rẽ, đèn hậu sáng đỏ khi phanh, giảm xóc
  nhún/rung thùng hàng khi phanh gấp hoặc va chạm, nhân vật shipper thở idle,
  chống chân trái khi xe dừng, cúi người khi tăng tốc/ôm cua và gật tay khi nhận/giao.
- **Zone (`zone.gd`) & City (`city.gd` / `scenes/zones/map_*.tscn`)**: `zone.gd` định nghĩa contract địa hình
  dùng chung cho `map_city.tscn`, `map_rural.tscn`, `map_mountain.tscn`. `city.gd` kế thừa `zone.gd`,
  dựng lưới phố Sài Gòn 5×5 low-poly, `RoadMarkings` (`MultiMeshInstance3D`), nhà ống, cây xanh,
  rào chắn biên cao `2,4 m` + vạch vàng-đen & biển đỏ `⚠ HẾT ĐƯỜNG` ở cuối mọi trục phố, và 8 điểm dừng.
- **Traffic (`traffic.gd`) & Services (`services.gd`)**: `traffic.gd` vận hành đèn xanh/vàng/đỏ có số đếm ngược
  tại các ngã tư, 8 xe máy/ô tô AI (`AnimatableBody3D`) chạy theo vòng cố định có dừng đèn đỏ & nhường khoảng cách,
  cùng 2 chốt CSGT phát hiện vượt đèn đỏ. `services.gd` dựng 3 điểm tương tác ven đường (Trạm xăng, Tiệm sửa xe, Phòng trọ nghỉ trưa).
- **Room (`room.tscn` + `room.gd`)** dựng cảnh phòng trọ 3D diorama tách biệt tại
  `(220, 0, 220)` chỉ bật khi `phase == "room"`: sàn gạch men, tường sơn hai màu,
  cửa sổ khung sắt nhìn ra phố đêm, giường đơn, kệ nón bảo hiểm, bàn gỗ thấp
  (tô cơm tấm, ly cà phê, điện thoại), quạt cây xoay cánh, áo khoác theo màu nhân vật,
  góc đồ nghề phản ánh cấp nâng cấp và nhân vật ngồi ghế nhựa nghỉ ngơi.
- **Main (`main.gd`)** nối signals, hỗ trợ `load_zone(zone_id)` hoán đổi địa hình dùng chung xe & đơn,
  cảnh báo khi tiến sát biên vùng chơi, ưu tiên tương tác dịch vụ ven đường khi không giữ đơn `offer`,
  đổi màu/nhãn `TargetMarker`, chuyển camera phố/phòng trọ và bật mưa `MultiMeshInstance3D` (`Camera3D/RainFX`).
- **HUD (`hud.gd`), Minimap (`minimap.gd`) & NavHint (`nav_hint.gd`)** bố trí chuẩn landscape di động, tự động
  tính vùng `SafeArea` từ `DisplayServer.get_display_safe_area()`, chuyển về tọa độ
  viewport bằng inverse screen transform và giao với vùng game; fallback lề bảo thủ
  khi host LiveContainer trả safe-area cũ/sai tỷ lệ hoặc không có notch:
  - Góc trên trái: `StatusCard` (ngày, giờ, thời tiết, sao, ví VND, nút `+ XĂNG` nhanh
    và 3 thanh Sức / Tinh thần / Xăng).
  - Giữa trái: `OrderCard` (trạng thái đơn, lộ trình, giờ hẹn, thanh Độ nóng & Nguyên vẹn, chỉ dẫn rẽ đã debounce).
  - Góc trên phải: `MinimapCard` vẽ lưới phố 2D, ký hiệu 3 dịch vụ ven đường, ghim điểm nhận/giao, mũi tên hướng xe,
    chevron hướng đích đồng bộ trực tiếp với `NavHint` và đường dẫn Manhattan bám theo trục phố.
  - Dưới trái / dưới phải: 6 pad trong `TouchControls` (`steer_left`, `steer_right`,
    `brake`, `gas`, `reverse`, `interact` tự đổi nhãn khi đứng tại trạm xăng/tiệm sửa/phòng trọ), hitbox trùng rect hiển thị;
    đồng hồ tốc độ `SpeedPill` ở giữa dưới.
  - Giữa trên (dưới thanh trạng thái): thông báo nổi `Message` không chặn cảm ứng.
  - Các màn hình Hồ sơ nhân vật, Chốt sổ 17:00 và Phòng trọ 18:00 (có thêm hàng chọn 4 nghề + trạng thái độ bền xe & cảnh báo CSGT)
    dùng bố cục 2 cột gọn trong chiều cao landscape; ở Phòng trọ bảng neo sang phải để mở tầm nhìn cảnh 3D bên trái.

```text
START → CreateCharacter / Continue
      → MORNING (06:30; 12 giây thực)
      → WORK (07:00–17:00; 4 phút thực)
           offer → pickup → delivery → completed / failed
           (+ đèn đỏ/CSGT, trạm xăng, sửa xe, nghỉ trưa phòng trọ)
      → SUMMARY (17:00; phạt đơn chưa giao, trả lương kỳ đến hạn đúng 1 lần)
      → ROOM (18:00; cảnh phòng trọ 3D + đổi nghề, ăn, cà phê/nhậu, xăng, nâng cấp, trả nợ)
      → SLEEP (giảm 1 cảnh báo CSGT; ngày 30/60/... thu tiền trọ, thiếu ghi nợ)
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
├── City (Node3D; scenes/zones/map_city.tscn → city.gd extends zone.gd)
│   ├── CityGLB (res://assets/zones/city_sample.glb; scale (1,1,1), offset (0,0,0): RoadSurface + CityStatic)
│   ├── GroundCollider / BlockCollider_<gx>_<gz>_<side> / EdgeColliderX_* / EdgeColliderZ_* (StaticBody3D + BoxShape3D)
│   └── EdgeWarning + StopLabel_<0..7> (Label3D biển cảnh báo biên & 8 điểm nhận/trả đồng bộ Config.STOPS)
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
├── Traffic (Node3D; traffic.gd — bật khi ngoài phòng trọ và Zone.has_traffic())
│   ├── Signal_<ix>_<iz>_<axis> (+ Countdown Label3D)
│   ├── PoliceBooth (2 chốt CSGT tại lưới [-1,-1] và [1,1])
│   └── bike_AI_* / car_AI_* (8 AnimatableBody3D chạy tuyến cố định)
├── Services (Node3D; services.gd — 3 điểm dịch vụ ven đường: gas, repair, room)
├── Camera3D
│   └── RainFX (Node3D; 2 lớp MultiMesh mưa nhẹ)
├── TargetMarker (Node3D)
│   ├── Beam (MeshInstance3D)
│   ├── GroundRing (MeshInstance3D)
│   └── Label3D
├── OrderManager (Node; order_manager.gd)
└── HUD (CanvasLayer; hud.gd)
    └── SafeArea (Control, runtime)
        ├── WorkUI (StatusCard [+ TopRow/JobButton `NGHỀ`, FuelButton `+ XĂNG`], OrderCard, MinimapCard/Minimap, SpeedPill)
        │   └── TouchControls (Control; touch_controls.gd)
        │       ├── steer_left / steer_right (PanelContainer)
        │       ├── brake / gas (PanelContainer)
        │       └── reverse / interact (PanelContainer)
        ├── MenuLayer (Start / CharacterCreator [+ InitialJobChoice] / DaySummary / RoomDashboard [+ JobRow])
        ├── JobPopup (Backdrop + CenterContainer/JobPopupCard/JobPopupBox/JobGrid 4 nghề)
        └── Message (PanelContainer toast, runtime, MOUSE_FILTER_IGNORE)
```

Tên node cấp một và `Player/Visual/Rider`, `Plate`, `TargetMarker/Label3D`
là contract đang được truy cập qua code. Nếu đổi tên phải sửa toàn bộ
đường dẫn tương ứng. Trục Godot: Y lên, -Z tiến; 1 unit ~1 m vật lý.
City mốc lưới 32 m, bán kính 2, biên rào chắn ở `±72 m` (`144 × 144 m`). 4 điểm pickup
(indices 0–3), 4 điểm drop (4–7); không đổi thứ tự nếu chưa migrate save.
Dùng `Config.stop_position(i)`, không copy tọa độ vào UI hoặc order.

### APIs/signal cần giữ

| Phần | API / signal |
|---|---|
| GameState | `create_character(name, shirt, plate, origin)`, `resume_game()`, `sleep_next_day()`, `living_action(id)`, `refuel()`, `buy_upgrade(id)`, `set_job(id)`, `traffic_violation(witnessed)`, `repair_bike()`, `rest_at_room()` |
| GameState | `phase_changed(phase)`, `time_advanced(previous,current)`, `changed`, `day_started`, `notice(message)`, `save_failed(message)` |
| OrderManager | `interact_at(world_position)`, `target_index()`, `cargo_shock(strength)`, `target_changed(index)`, `message_received(message)` |
| Player | `hard_brake(strength)`, `strong_impact(strength)`, `restore_pose()`, `speed`, `play_limit` |
| Zone (`zone.gd`) | `zone_id`, `get_extent()`, `get_spawn()`, `get_stop_positions()`, `has_traffic()`, `set_rain_wetness(bool)` |
| Main | `load_zone(zone_id)` |
| Traffic | `signal_state(axis, t)`, `crossing(prev, cur, t)`, `police_witness(pos, warnings)`, `advance(dt)`, signal `red_light_violation(pos, witnessed)` |
| Services | `service_at(pos)`, `try_interact(pos)` |
| NavHint | `update(raw_bearing_deg, dist, delta)`, `classify(bearing, current)`, `label()`, `reset()` |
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
- [x] Giao thông AI chạy tuyến cố định + đèn xanh/vàng/đỏ đếm ngược + chốt CSGT bắt vượt đèn đỏ, mở đủ 4 nghề (`food_shipper`, `cod_courier`, `cargo_truck`, `vip_express`) và 3 điểm tương tác dịch vụ ven đường.
- [x] Khung đa địa hình `Zone` (`map_city.tscn`, `map_rural.tscn`, `map_mountain.tscn`) + tài liệu quy trình bake tĩnh `.osm` + DEM (`docs/osm_dem_pipeline.md`).
- [ ] Tối ưu & đo đạc thực tế trên thiết bị Android/iPhone tầm trung (profile CPU/GPU draw calls, kiểm tra cảm ứng đa điểm, notch thực tế và Vulkan Mobile).
- [ ] Polish phát hành: icon/logo riêng, kiểm tra chính sách Google Play / App Store.

## Checklist MVP

- [x] Godot 4.8, Mobile, landscape, safe area & ultra-wide margin; scene thuần text, không asset ngoài.
- [x] Tạo nhân vật: tên, màu áo, biển số, xuất thân; mở đủ 4 nghề với chu kỳ trả lương & rủi ro riêng.
- [x] Xe ga/phanh/lùi, lái theo tốc độ, lean, hoạt ảnh xe/nhân vật, va chạm slide + tín hiệu xóc (giữ nguyên `max_speed = 17.0` và vật lý gốc).
- [x] Đơn ngẫu nhiên (nhận → lấy → giao); điểm marker, minimap chỉ đường đồng bộ `NavHint` chống nháy `QUAY ĐẦU`, giá/tip/quality.
- [x] 4 sự cố: boom/không nghe máy, đổi địa chỉ, mưa (kèm hiệu ứng hạt & đường ướt), đổ nước khi xóc.
- [x] 06:30 → 07:00 → 17:00 → 18:00; phạt/trả lương theo kỳ nghề không nhân đôi; cảnh phòng trọ 3D.
- [x] Sổ ngày, thể lực/tinh thần, chi phí sống, xăng, sửa xe, nghỉ trưa, giá/nâng cấp, rent debt.
- [x] Offline checkpoint + backup; không yêu cầu tài khoản hay mạng trong game.
- [x] Export presets, workflow_dispatch, Android ARM64/SDK 36, iOS unsigned.
- [x] 24/24 Smoke test logic & vật lý headless chạy xanh sạch (`Smoke failures: 0`); nguyên bộ test cũ.
- [x] 28/28 mobile regression headless (Godot 4.8.stable), 0 failure: đa ngón, phanh/lùi, thoát va tường, tương tác, safe-area và lifecycle.
- [x] 42/42 Phase 2 regression headless (`tests/phase2.tscn`), 0 failure: hysteresis/debounce `QUAY ĐẦU`, đèn/AI/CSGT, 4 nghề, dịch vụ và `Zone` contract.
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
godot --headless --path . --import
XDG_DATA_HOME="$(mktemp -d)" godot --headless --path . res://tests/smoke.tscn
XDG_DATA_HOME="$(mktemp -d)" godot --headless --path . res://tests/mobile_controls.tscn
XDG_DATA_HOME="$(mktemp -d)" godot --headless --path . res://tests/phase2.tscn
XDG_DATA_HOME="$(mktemp -d)" godot --headless --path . res://tests/phase3a.tscn
XDG_DATA_HOME="$(mktemp -d)" godot --headless --path . res://tests/phase3c.tscn
XDG_DATA_HOME="$(mktemp -d)" godot --headless --path . res://tests/phase4a.tscn
XDG_DATA_HOME="$(mktemp -d)" godot --headless --path . res://tests/phase4b.tscn
python3 -m unittest discover -s tools/tests -v
godot --path .
```

Desktop: W/↑ ga, S/↓ chỉ phanh, R lùi, A/D hoặc ←/→ lái, E/Space tương tác.
Điện thoại: các nút ảo đa chạm ở 2 góc dưới; dùng nút `+ XĂNG` trên thanh trạng thái,
ghé 3 điểm dịch vụ ven đường (`TRẠM XĂNG`, `TIỆM SỬA XE`, `PHÒNG TRỌ`) hoặc trong Phòng trọ 18:00.
Không cần GPS/Internet. Paused app lưu checkpoint; test save corrupt/backup, thoát giữa đơn,
reload, chốt sổ, đổi nghề, vượt đèn đỏ trước chốt CSGT, nợ tiền trọ, mua cấp tối đa, low fuel,
trượt tường và phanh khi đang chở hàng.

**Giới hạn hiện tại:** chưa có âm thanh; `map_rural.tscn` và `map_mountain.tscn` hiện là khung
placeholder phẳng (`ready = false`) chờ nạp dữ liệu bake tĩnh theo `docs/osm_dem_pipeline.md`.
Chưa có benchmark GPU trên thiết bị di động thật hoặc chữ ký phát hành store; cần QA thiết bị thật trước khi công bố rộng rãi.

## Phase 1 – iOS/LiveContainer UX (branch fix/phase1-ios-livecontainer-ux)
- **Landscape**: `project.godot` `orientation.ios=2` (LandscapeRight, khớp Orientation Lock của LiveContainer), plist `UIInterfaceOrientation` trong `export_presets.cfg`, `Main._enforce_landscape()` gọi lúc boot/resume/focus/đổi phase và retry khi cửa sổ portrait. Trong LiveContainer nên bật: giữ app → Settings → Orientation lock → Landscape.
- **SafeArea**: `HUD._apply_keyboard_inset()` nâng MenuLayer theo chiều cao bàn phím ảo (ô nhập hồ sơ không bị che). `safe_rect_for` giữ nguyên.
- **Nhãn 3D**: `City.compute_label_lod` / `update_stop_labels` + `Main._update_3d_labels`: ẩn khi <7.2m (xe) / <8.8m (camera), thu nhỏ/mờ dần theo khoảng cách; nhãn ĐIỂM GIAO nhỏ hơn và cao hơn.
- **Minimap**: heading-up (xoay theo `rotation.y` xe), mũi tên hướng đi cố định giữa, chữ B chỉ hướng bắc, tuyến rẽ Manhattan có chevron, ghim ngoài tầm kẹp vào mép.
- **Test**: import OK, smoke 24/24, mobile_controls 28/28 (headless).
- **Chưa kiểm chứng**: iPhone/LiveContainer thật; plist export iOS chưa validate được cục bộ (thiếu export template). Chưa merge cho tới khi owner duyệt và test máy thật.

## Phase 2 – Biên vùng chơi, Debounce điều hướng, Nghề/Đèn đỏ/CSGT/Dịch vụ & Khung Zone

### 1. Biên vùng chơi & biển cảnh báo cuối đường (`city.gd`, `vehicle_controller.gd`, `main.gd`)
- Rào chắn `Edge` nâng lên cao `2,4 m` (có collider `StaticBody3D` + sọc phản quang `EdgeStripe`) bao trọn `±extent` (`±72 m` ở phố Sài Gòn).
- Cuối mỗi tuyến đường lưới dựng dải cảnh báo vàng-đen trên mặt đường, 2 trụ biên và biển đỏ `⚠ HẾT ĐƯỜNG / KHÔNG ĐƯỢC VÀO` (`_build_edge_warnings`).
- `Main._check_boundary()` phát toast cảnh báo khi xe vào trong `Config.BOUNDS.warn_distance` (`12,0 m`, cooldown `6,0 s`); `vehicle_controller.gd` kẹp vị trí an toàn theo `play_limit = zone.get_extent() - 1,8 m` mà **không** kẹp hay giảm `max_speed` (`17,0 m/s`) hay thông số vật lý gốc.

### 2. Contract Hysteresis / Debounce `QUAY ĐẦU` & đồng bộ Minimap (`scripts/nav_hint.gd`)
- **Hysteresis góc (`NavHint.classify`)**:
  - `↑ THẲNG`: vào khi `|bearing| < 20°`, chỉ thoát khi `|bearing| >= 28°`.
  - `↩ QUAY ĐẦU`: vào khi `|bearing| >= 145°`, chỉ thoát khi `|bearing| <= 130°`.
  - Khoảng giữa phân nhánh `↰ RẼ TRÁI` / `↱ RẼ PHẢI` theo dấu `bearing`.
- **Hysteresis khoảng cách gần đích (`Config.NAV`)**: bật trạng thái `near = true` khi khoảng cách phẳng tới đích `< 15,0 m` (`near_enter`), chỉ tắt khi `> 18,0 m` (`near_exit`).
- **Làm mượt góc + Debounce thời gian**:
  - Góc `bearing` được lọc mượt bằng `lerp_angle` với tốc độ `2,5` khi `near` (chậm hơn mức `7,0` khi ở xa để triệt tiêu dao động quanh điểm dừng).
  - Nhãn mới phải giữ liên tục đủ `hold_far = 0,30 s` (ở xa) hoặc `hold_near = 0,80 s` (khi `< 15 m`); riêng chuyển sang `QUAY ĐẦU` khi `< 15 m` cần giữ `1,5 × hold_near = 1,20 s` mới đổi trạng thái.
- **Đồng bộ một nguồn duy nhất**: `Minimap.nav` là instance `NavHint` duy nhất; `HUD._update_work()` đọc `minimap_ctrl.nav.label()` và `Minimap._draw()` vẽ chevron hướng đích từ `nav.bearing` + `nav.hint`, đảm bảo chữ chỉ dẫn và mũi tên minimap không bao giờ lệch nhau.

### 3. Contract Đèn giao thông, AI tuyến cố định & CSGT (`scripts/traffic.gd`, `GameState`)
- **Đèn giao thông đếm giờ**:
  - Mỗi ngã tư `(ix, iz)` có 2 trụ đèn theo trục `0` (xe đi dọc `Z` Bắc–Nam) và trục `1` (dọc `X` Đông–Tây).
  - Chu kỳ `cycle = 2 × (green 9,0 s + yellow 2,5 s + all_red 1,0 s) = 25,0 s`; trục `1` lệch nửa chu kỳ (`12,5 s`) nên không bao giờ hai trục cùng xanh; mỗi ngã tư lệch pha cố định `((3·ix + 5·iz) mod 7) × 2,3 s`.
  - `Countdown` (`Label3D`) hiển thị số giây còn lại (`ceil(remaining)`) theo màu đèn cho các trụ trong bán kính `48 m` quanh người chơi.
- **AI xe máy & ô tô (`Config.AI_ROUTES`)**:
  - Sinh 8 `AnimatableBody3D` (5 xe máy `7,5 m/s`, 3 ô tô `6,0 m/s`) bám làn phải (`ai_lane_offset = 2,2 m`) trên 3 vòng chữ nhật cố định; tự hãm dừng trước vạch dừng khi đèn đỏ (hoặc vàng khi còn cách `> 2 m`) và giữ khoảng cách `ai_follow_gap = 6,0 m` với xe khác và người chơi.
- **CSGT & phát hiện vượt đèn đỏ (`Traffic.crossing`, `GameState.traffic_violation`)**:
  - Chỉ kiểm tra khi `GameState.running` và `GameState.phase == "work"`.
  - Ghi nhận vi phạm khi đoạn di chuyển `prev → cur` cắt qua vạch dừng (`stop_line = 5,5 m` phía trước tâm ngã tư, trong bề rộng làn đường) đúng lúc trục di chuyển đang **`red`** (vượt đèn `yellow` không bị phạt), tốc độ `|speed| >= 2,0 m/s`, cách lần vi phạm trước `>= 3,0 s` (`violation_cooldown`).
  - Hai chốt `PoliceBooth` đặt tại giao lộ lưới `[-1, -1]` và `[1, 1]`. Bán kính quan sát `witness_radius = 38,0 × (1 + 0,25 × traffic_warnings) m`.
  - Nếu có chốt quan sát thấy (`witnessed == true`) **hoặc** `traffic_warnings + 1 >= 3` (`warn_limit`): phạt trực tiếp `100.000 đ` (trừ `money`, cộng `ledger.penalty`), trừ `0,15★`, reset `traffic_warnings = 0` và phát signal `red_light_violation(pos, witnessed)`.
  - Nếu khuất chốt (`witnessed == false` và chưa chạm ngưỡng): tăng `traffic_warnings += 1`, nhắc đầu ca `work` kế tiếp; mỗi lần `sleep_next_day()` giảm `1` mức cảnh báo.

### 4. Nhánh nghề & Dịch vụ ven đường (`Config.JOBS`, `scripts/services.gd`)
- **4 nghề trong `Config.JOBS`** (đổi qua `GameState.set_job(id)` ở `morning` / `room` khi không có đơn đang nhận):
  - `food_shipper`: lương cứng ngày `80.000 đ`, giữ nguyên 100% công thức gốc (đảm bảo `24/24` smoke test).
  - `cod_courier` (`>= 3,5★`): lương tuần `1.800.000 đ` trả lúc chốt ca ngày `7, 14, 21...`; phí đơn `0,55×`, tip `0,3×`, hạn giao `1,3×`, không nguội hàng (`cold_chain = false`).
  - `cargo_truck`: trả theo chuyến (`gig`) cộng trực tiếp `+250.000 đ` vào mỗi đơn; phí quãng đường `1,6×`, hao xăng `2,2×`, hư hại xóc `1,8×`, phạt trễ `3,0×`.
  - `vip_express` (`>= 4,3★`): hợp đồng tháng `9.000.000 đ` trả ngày `30, 60...`; hạn giao gấp `0,5×`, tip `2,0×`, không boom đơn, phạt trễ tiền `4,0×` & sao `3,0×`.
- **3 dịch vụ ven đường (`Config.SERVICES`, bán kính `6,0 m`, nhấn `interact` khi không giữ đơn `offer`)**:
  - `gas` (`TRẠM XĂNG` tại `(0, -16)`): gọi `GameState.refuel()`.
  - `repair` (`TIỆM SỬA XE` tại `(0, 16)`): gọi `GameState.repair_bike()` (`800 đ` mỗi điểm `bike_condition`; va chạm mạnh làm mòn xe, dưới `35%` hao xăng `1,5×`).
  - `room` (`PHÒNG TRỌ` tại `(-16, 0)`): gọi `GameState.rest_at_room()` khi không ôm đơn (`-15.000 đ`, tua `+60` phút game, hồi `+25` thể lực).

### 5. Contract Zone đa địa hình & Pipeline `.osm` + DEM tĩnh (`scripts/zone.gd`, `scenes/zones/`, `docs/osm_dem_pipeline.md`)
- **Contract `Zone` (`scripts/zone.gd`)**:
  - Thuộc tính `@export var zone_id: String`, `@export var extent: float`.
  - Hàm dựng hình học `_build_zone()` (mặc định gọi `build_placeholder()` tạo sàn phẳng + rào biên `2,4 m`; Zone thực như `city.gd` override `_build_zone()` để không sinh trùng collider).
  - Các phương thức bắt buộc: `get_extent() -> float`, `get_spawn() -> Transform3D`, `get_stop_positions() -> PackedVector3Array`, `has_traffic() -> bool`, `set_rain_wetness(bool)`.
- **3 scene tách biệt**:
  - `res://scenes/zones/map_city.tscn` (`zone_id = "city"`, `ready = true`, gắn `city.gd`).
  - `res://scenes/zones/map_rural.tscn` (`zone_id = "rural"`, `ready = false`, `extent = 120.0`, placeholder nhẹ).
  - `res://scenes/zones/map_mountain.tscn` (`zone_id = "mountain"`, `ready = false`, `extent = 120.0`, placeholder nhẹ).
- **Hoán đổi & tái sử dụng lõi**: `Main.load_zone(zone_id)` nạp scene Zone vào vị trí node `$City`, cập nhật `Player.play_limit`, đặt xe về `get_spawn()`, tự ẩn/hiện `Traffic` + `Services` theo `has_traffic()` và dùng chung toàn bộ `Player`, `OrderManager`, `HUD`.
- **Quy trình `.osm` + DEM tĩnh**: mô tả chi tiết tại `docs/osm_dem_pipeline.md` — mọi bước đọc `.osm` và lấy mẫu cao độ DEM phải bake **offline** ra `.tscn`/`ArrayMesh` tĩnh trước khi đóng gói, tuyệt đối không parse `.osm` lúc mở app.

## Phase 3A – Hotfix UI chọn 4 nhánh nghề & Bản đồ mẫu tĩnh `.glb` cho `map_city.tscn`

### 1. Đường dẫn UI chọn 4 nhánh nghề (`Config.JOBS` ↔ `HUD` / `GameState`)
- **4 nhánh nghề trong `Config.JOBS`**:
  1. `food_shipper` — Giao đồ ăn (lương cứng ngày `80.000 đ`).
  2. `cod_courier` — Giao COD lương tuần (`1.800.000 đ`, yêu cầu `>= 3,5★`).
  3. `cargo_truck` — Chở hàng ba gác (`+250.000 đ`/chuyến gig, hao xăng `2,2×`).
  4. `vip_express` — Hỏa tốc VIP hợp đồng tháng (`9.000.000 đ`, yêu cầu `>= 4,3★`).
- **3 đường dẫn UI nối trực tiếp với `Config.JOBS` và `GameState.set_job`**:
  - **Nút `NGHỀ` gọn trên HUD (trong `SafeArea`)**: `HUD/SafeArea/WorkUI/StatusCard/VBoxContainer/TopRow/JobButton` (đặt cạnh ví tiền và nút `FuelButton` `+ XĂNG`), gọi `HUD.open_job_popup()`.
  - **Popup chọn nghề (`JobPopup` trong `SafeArea`)**: `HUD/SafeArea/JobPopup/CenterContainer/JobPopupCard/JobPopupBox/JobGrid` chứa 4 thẻ `JobCard_<job_id>` và nút `Select_<job_id>` (gọi `GameState.set_job(job_id, true)`). Khi mở popup sẽ tạm tắt `TouchControls` để không rò cảm ứng lái xe, đóng popup tự bật lại ở phase `work`.
  - **Tạo hồ sơ mới & Phòng trọ 18:00**:
    - Màn tạo hồ sơ: `OptionButton` `InitialJobChoice` trong `HUD/SafeArea/MenuLayer/.../VBoxContainer`.
    - Màn Phòng trọ 18:00: hàng `JobRow` (`RoomJob_<job_id>`) trong `HUD/SafeArea/MenuLayer/.../VBoxContainer/JobRow`.

### 2. Quy tắc khóa đổi nghề khi đang có đơn dở (`GameState.has_active_order`, `GameState.set_job`)
- **Định nghĩa đơn dở (`has_active_order() == true`)**: `GameState.order` không rỗng và `order.stage in ["pickup", "delivery"]` (đã nhận đơn, đang đi lấy hoặc đang giao cho khách).
- **Khi đang có đơn dở (`pickup` / `delivery`)**:
  - Khóa cứng `GameState.set_job(...)` (trả `false`, phát thông báo nhắc giao xong đơn hiện tại để tránh lệch tiền/cọc).
  - Nút `JobButton` trên HUD chuyển sang trạng thái `disabled = true` (`🔒 NGHỀ`); `HUD.open_job_popup()` từ chối mở và tự đóng nếu đang mở.
- **Khi chưa ôm đơn dở** (`order` rỗng hoặc mới ở `stage == "offer"` chưa nhận):
  - Cho phép mở `JobPopup` từ nút `NGHỀ` (ở `morning` / `work`) hoặc chọn tại `RoomDashboard` (`room`), kiểm tra điều kiện `stars >= min_stars`.
  - Nếu đang có đơn đề nghị `stage == "offer"` chưa nhận mà người chơi đổi sang nghề khác qua `JobPopup`, đơn đề nghị cũ tự được xóa sạch (`order.clear()`) để phát đơn mới theo đúng hệ số nghề vừa chọn; gọi trực tiếp `GameState.set_job(id)` không qua popup trong ca `work` vẫn giữ nguyên hành vi từ chối cũ (bảo toàn 100% kiểm thử Phase 2).

### 3. Asset bản đồ mẫu tĩnh `.glb`, Scale/Offset & Va chạm (`scenes/zones/map_city.tscn`, `scripts/city.gd`)
- **Asset tĩnh**: `res://assets/zones/city_sample.glb` (sinh offline bằng `tools/bake_city_glb.py` theo `docs/osm_dem_pipeline.md`, quy chiếu gốc WGS84 `(10.7769, 106.6951, 4.5 m)` với DEM đồng bằng phẳng `y = 0`).
  - Quy mô ngân sách mobile: **14.676 tam giác** (`<= 35k`), **2 mesh tĩnh gộp** (`RoadSurface` + `CityStatic`, vertex color `COLOR_0` + `NORMAL`, không hoạt ảnh 3D nặng, không parse `.osm`/DEM lúc runtime), dung lượng `~1,19 MB` (`<= 1,5 MB`).
  - Bao gồm: lưới đường chính `5×5` bước `32 m` (rộng `9 m`), vạch kẻ đường & vạch zebra 25 ngã tư, lối hẻm Sài Gòn (`2,5 m`) xuyên giữa hai dãy nhà mỗi ô phố (kèm cổng chào hẻm), khối nhà ống low-poly + mái hiên/ban công/bồn nước, mốc nhận diện (nhà lồng chợ khu `(-1, -1)`, cao ốc góc trung tâm `(0, 0)`), cây xanh/đèn đường, 8 bệ & quầy điểm dừng và rào biên `±72 m`.
- **Transform đồng bộ 1:1**:
  - Node trong `scenes/zones/map_city.tscn`: `Zone_city/CityGLB`.
  - **Scale**: `Vector3(1.0, 1.0, 1.0)` (`1 unit = 1 m` vật lý Godot).
  - **Offset (Position)**: `Vector3(0.0, 0.0, 0.0)` (tâm lưới trùng gốc `(0, 0, 0)`, khớp tuyệt đối với `Config.stop_position(0..7)`, `Traffic`, `Services` và `Minimap` xoay heading-up theo `player.rotation.y`).
- **Va chạm tĩnh gọn (`BoxShape3D`)**:
  - `GroundCollider`: `BoxShape3D(168, 1, 168)` tại `(0, -0.5, 0)`.
  - `BlockCollider_<gx>_<gz>_<side>`: 2 khối `BoxShape3D(8.2, 10.0, 18.2)` mỗi ô phố đặt tại `center.x ± 5.35`, giữ thông thoáng lối hẻm `2,5 m` ở giữa để xe máy chạy xuyên hẻm được.
  - `EdgeColliderX_±1` & `EdgeColliderZ_±1`: 4 bức rào biên cao `2,4 m` tại `±72 m`.
- **Giữ sạch khung Zone lượt sau**: `scenes/zones/map_rural.tscn` và `scenes/zones/map_mountain.tscn` giữ nguyên placeholder phẳng nhẹ (`ready = false` trong `Config.ZONES`).
- **Kiểm thử headless (Godot 4.8.stable)**: `--import` sạch, `smoke` **24/24**, `mobile_controls` **28/28**, `phase2` **42/42**, `phase3a` **33/33** (`0` failure).

## Phase 3B – Asset 3D Low-Poly Tĩnh & Tối ưu Phần Nhìn Mobile/iOS

### 1. Danh sách asset / mô hình 3D tĩnh đã thay (không hoạt ảnh xương / NPC)
Tất cả khối hộp nguyên thủy ở phố, phương tiện, cột đèn, dịch vụ và chốt CSGT đã được thay bằng mô hình low-poly tĩnh đồng bộ bảng màu Sài Gòn (bake offline bằng `tools/bake_city_glb.py` & `tools/bake_phase3b_assets.py`, dùng `NORMAL` + `COLOR_0` chuẩn hóa `UBYTE4`, không texture ngoài, nạp qua `scripts/prop_assets.gd`):

- **`res://assets/zones/city_sample.glb`** (`scenes/zones/map_city.tscn` — **16.794 tam giác**, **2 mesh tĩnh gộp** `RoadSurface` + `CityStatic`, **~0,98 MB**):
  - Mặt tiền quán xá nâng cấp: mái hiên tôn nghiêng có diềm (`sloped awning`), bảng hiệu đóng khung tương phản, cửa cuốn/cửa kính ánh sáng ấm, cục nóng điều hòa, mái ngói dốc cho chợ/nhà phố và bồn nước inox hình trụ trên sân thượng.
  - 8 điểm dừng đồng bộ `Config.STOPS`: 4 quầy xe đẩy/tủ kính bán đồ ăn (điểm nhận 0–3) và 4 trụ biển báo + cọc tiêu vỉa hè (điểm giao 4–7).
  - Cổng chào hẻm có mái ngói (giữ trọn khoảng thông thủy hẻm `2,5 m`), cây xanh thân thon + tán đa tầng vát, cột đèn đường thân thon và khối rào bê tông Jersey tại cuối mỗi tuyến phố.
- **`res://assets/props/player_bike.glb`** (`scenes/player.tscn`, `scripts/vehicle_controller.gd` — **1.104 tam giác** runtime, giảm từ 26 xuống **13 `MeshInstance3D`**):
  - Thân xe máy số Sài Gòn vát mũi (`BikeBody`), cổ lái/ghi đông kèm gương & giá đỡ điện thoại GPS (`BikeSteering`), bánh xe 12 cạnh có mâm/nan hoa (`BikeWheel`), thùng giữ nhiệt vát nắp có dải phản quang (`BikeCargo`), đèn hậu (`BikeTaillight`, giữ đổi sáng khi phanh), cùng dáng shipper tĩnh gọn (`RiderTorso`, `RiderArm`, `RiderLeg`, `RiderHips`, `RiderHelmet`, giữ đổi màu áo theo hồ sơ).
- **`res://assets/props/traffic_vehicles.glb`** (`scripts/traffic.gd` — 8 xe AI, mỗi xe **1 `MeshInstance3D`**):
  - `AiCar` (ô tô low-poly mui dốc, kính chắn gió, cản, 4 bánh, đèn pha/hậu) & `AiBike` (xe máy + người lái tĩnh). Mỗi mesh 2 surface: surface `0` dùng chung bảng màu sơn theo palette, surface `1` dùng chung material vertex-color.
- **`res://assets/props/street_props.glb`** (`scripts/traffic.gd`):
  - `TrafficSignalPole`: trụ đèn giao thông lục giác thân thon có bệ bê tông, hộp đèn vát và mái che chống chói 2 mặt (gộp `Pole` + `Head` thành 1 mesh, bóng đèn tròn lục giác tối giản không đáy).
  - `PoliceBooth`: bốt CSGT bát giác sọc xanh-trắng, cửa kính bao quanh, mái che có đèn chớp và tượng CSGT mặc áo phản quang đứng chốt (gộp 3 khối cũ thành **1 mesh**).
- **`res://assets/props/service_stations.glb`** (`scripts/services.gd` — mỗi điểm dịch vụ **1 `MeshInstance3D`**, giảm từ 12 xuống **3**):
  - `ServiceGas` (mái che đỏ-vàng + 2 trụ bơm xăng), `ServiceRepair` (mái tôn xanh-trắng, tủ đồ nghề, máy nén khí, chồng lốp), `ServiceRoom` (hiên phòng trọ mái ngói, cổng xanh, chậu hoa giấy — xoay nằm gọn trên vỉa hè phía Nam đường Đông-Tây).

### 2. Sửa biển rào chắn cuối đường (`HẾT ĐƯỜNG / KHÔNG ĐI`)
- Khung bảng đỏ viền trắng trong `city_sample.glb` được nâng lên `y = 2,85 m` (thoát hẳn rào biên `2,4 m`), kích thước `6,8 × 1,18 m`.
- Nhãn `EdgeWarning` trong `scripts/city.gd` đổi sang text gọn `"⚠ HẾT ĐƯỜNG\nKHÔNG ĐI"`, tắt billboard (`BILLBOARD_DISABLED`, `double_sided = false`), xoay phẳng theo hướng đường (`atan2(inward.x, inward.z)`) và đặt lệch trước mặt bảng `0,16 m` để không bao giờ bị cắt hoặc xuyên bảng khi nhìn từ xa/góc camera đuổi.

### 3. Ngân sách tam giác & lưu ý hiệu năng Mobile / iOS
- **Tổng tam giác `map_city.tscn`**: **16.794 tam giác** (<= 35.000 tam giác, chỉ dùng **48%** ngân sách, **2 draw calls** tĩnh).
- **Tổng tam giác runtime các hệ thống phụ**: `Player` **1.104** tris (13 mesh), `Services` **866** tris (3 mesh), `Traffic` **16.804** tris (50 trụ đèn + 300 bóng lục giác + 2 bốt CSGT + 8 xe AI).
- **Tối ưu iOS / Vulkan Mobile**:
  - Mọi `.glb` dùng vertex color `COLOR_0` (`UBYTE4` chuẩn hóa) thay vì texture bitmap: **0 MB VRAM texture**, giảm dung lượng `city_sample.glb` từ `~1,19 MB` xuống `~0,98 MB`, tổng 4 gói prop chỉ `~193 KB`.
  - Gộp vật liệu dùng chung theo hệ thống (`PropAssets.vertex_color_material` & bảng màu sơn chia sẻ trong `traffic.gd`), tắt `cast_shadow` cho toàn bộ vật thể tĩnh/AI/dịch vụ để tránh pass shadow tốn GPU trên iPhone/LiveContainer.
  - Giữ nguyên 100% `BoxShape3D` / static collision (`GroundCollider`, `BlockCollider_*` hẻm `2,5 m`, `EdgeCollider*` tại `±72 m`, collider xe người chơi & AI), giữ nguyên cảm giác lái "tự canh" (`max_speed = 17.0`), logic nghề/đèn đỏ/CSGT/dịch vụ và vị trí `InitialJobChoice`, `JobButton`, `JobPopup`.
- **Kiểm thử headless (Godot 4.8.stable)**: `--import` sạch (0 error), `smoke` **24/24**, `mobile_controls` **28/28**, `phase2` **42/42**, `phase3a` **33/33** (`0` failure), cộng 10/10 Python GIS unit tests PASS.

## Phase 3C – Hoạt ảnh 3D Cơ bản & Mật độ Đường phố Tối ưu iOS

### 1. Chuyển động nhẹ cho xe người chơi & xe AI (`scripts/vehicle_controller.gd`, `scripts/traffic.gd`)
- **Xe người chơi**: giữ nguyên 100% vật lý lái "tự canh" (`max_speed = 17.0`, không nghiêng `CollisionShape3D`); bánh trước/sau quay theo vận tốc, thân xe nghiêng khi ôm cua, bổ sung độ chúi mũi & nhún giảm xóc nhẹ (`_brake_dive`) khi phanh gấp và chùm đèn pha unshaded (`HeadlightFX`) bật khi chiều tối.
- **Xe AI (8 xe tuyến cố định + xe pool)**: bọc nhánh `Visual` tách khỏi collider, xoay hướng mượt (`lerp_angle`) để tính tốc độ góc ôm cua, nghiêng thân xe khi vào cua (xe máy tối đa `±12,5°`, ô tô `±3,1°`), chúi mũi nhẹ khi hãm dừng đèn đỏ/tránh xe, và quay nan bánh theo vận tốc qua `AiWheelsMM` (`MultiMeshInstance3D` dùng chung).

### 2. Mật độ "đông ảo" quanh camera & giới hạn Object Pool (`Config.CROWD`, `scripts/traffic.gd`)
- **Object Pooling hoạt động gần camera (`< 20 m`, không `new()`/`queue_free()` lúc chạy)**:
  - `pool_vehicles_max = 10` (7 xe máy + 3 ô tô thuần hiển thị, không collider để không chặn người chơi hay lối hẻm `2,5 m`): tái chế tự động khi cách camera `> 20 m` hoặc sát biên, sinh lại trong vòng `[8,5 m .. 19,2 m]` quanh camera và cách người chơi tối thiểu `6,0 m`.
  - `pool_walkers_max = 10`: người đi bộ hoạt động trên vỉa hè (`±5,55 m` tính từ tim đường, lọt gọn giữa mép đường `4,5 m` và mặt nhà `6,55 m`), tái chế quanh camera `< 20 m`, dựng bằng **1 `MultiMeshInstance3D`** (`NearWalkersMM`).
- **Đám đông vỉa hè bằng `MultiMeshInstance3D` (tắt bóng đổ, chia sẻ 1 material vertex-color)**:
  - `SidewalkWalkersMM`: tối đa `48` người đi bộ dọc vỉa hè 16 ô phố (**1 draw call**).
  - `SeatedPatronsMM`: tối đa `40` khách ngồi ghế nhựa quanh 4 quán nhận đơn (`Config.STOPS[0..3]`) và các góc nhà phố (**1 draw call**).

### 3. Lưu lượng & ánh sáng theo khung giờ (`Config.time_of_day_profile`, `scripts/city.gd`, `scripts/main.gd`)
- **Cao điểm sáng (`06:30–09:00`) & cao điểm chiều (`15:30–18:00+`)**: `100%` xe pool (`10/10`), `90–95%` người đi bộ, `85–100%` khách ngồi quán.
- **Giữa sáng (`09:00–11:30`) / chiều sớm (`14:00–15:30`)**: `65–70%` lưu lượng.
- **Trưa nắng (`11:30–14:00`)**: vắng rõ rệt (`35%` xe pool & người đi bộ, `55%` khách ngồi quán).
- **Chiều tối (`>= 16:00` / `960` phút hoặc `summary`)**: tự động bật đèn đường `City/StreetLights` (`LampBulbsMM` + `LampPoolsMM` khớp đúng 16 trụ đèn trong `city_sample.glb`), đèn pha xe AI (`AiHeadlightsMM`) và đèn pha xe người chơi (`HeadlightFX`); chuyển tông nắng/trời sang chạng vạng mà **không dùng đèn động `OmniLight3D`/`SpotLight3D`**.

### 4. Ước tính Draw Call / Tam giác phát sinh & Lưu ý test trên iPhone thật
- **Chi phí hình học & draw call phát sinh của Phase 3C**:
  - `Pool_bike/car` (tối đa 10 xe): `~2.950` tris, tối đa `+10` draw calls (dùng chung material sơn & vertex-color).
  - `AiWheelsMM` (tối đa 48 bánh nan chữ thập): `384` tris, `+1` draw call.
  - `NearWalkersMM` (10) + `SidewalkWalkersMM` (48) + `SeatedPatronsMM` (40): `400 + 1.920 + 2.000 = 4.320` tris, `+3` draw calls.
  - Đèn buổi tối (`>= 16:00`, ban ngày = `0` draw call): `AiHeadlightsMM` (`216` tris, `+1` draw call), `LampBulbsMM` + `LampPoolsMM` (`448` tris, `+2` draw calls), `Player/HeadlightFX` (`12` tris, `+1` draw call).
  - **Tổng phát sinh 3C**: `~7.654` tris / `+14` draw calls ban ngày; `~8.330` tris / `+18` draw calls buổi tối; **0 MB VRAM texture** mới; tắt `cast_shadow` toàn bộ.
- **Lưu ý kiểm thử trên iPhone thật / LiveContainer**:
  - Chạy thử khung giờ nặng nhất (`16:00–17:00` có mưa chiều + cao điểm + bật toàn bộ đèn đường/xe) để xác nhận giữ mượt frame-time trên Vulkan/MoltenVK Mobile và không ấm máy bất thường sau 2 ca liên tục.
  - Quan sát trực tiếp vòng tái chế `< 20 m` khi chạy nhanh ở tốc độ tối đa (`17 m/s`): kiểm tra không có xe/người pop-in ngay trước mũi xe người chơi và lối hẻm `2,5 m` luôn thông thoáng.
  - Kiểm tra lại cảm ứng đa chạm (`gas + steer`, `brake`, `reverse`), safe-area/notch và hướng ngang trong LiveContainer sau khi dựng thêm lớp `MultiMesh`.
- **Kiểm thử headless (Godot 4.8.stable)**: `--import` sạch (0 error), `smoke` **24/24**, `mobile_controls` **28/28**, `phase2` **42/42**, `phase3a` **33/33**, `phase3c` **20/20** (`0` failure), cộng **10/10** Python GIS unit tests PASS.

## Phase 4A – Tích hợp Bộ dữ liệu Đời thực `data/*.json` vào Gameplay

### 1. Cách nạp `res://data/*.json` & Fallback an toàn (`scripts/rpg_data.gd`, `project.godot`)
- Đăng ký autoload `RpgData` (`scripts/rpg_data.gd`) nạp **1 lần duy nhất khi khởi động** (0 I/O theo frame, 0 kết nối mạng) 4 file UTF-8 JSON:
  - `res://data/vehicle_wear.json` (giá xăng `20.000 đ/L`, 4 bộ phận `tires`, `brake_pads`, `engine`, `cargo_box`, ngưỡng `<40%` / `<15%`, dịch vụ sửa/thay).
  - `res://data/traffic_fines.json` (khung luật 6 lỗi vi phạm, `police_policy` với `license_points_max = 12` & `automatic_repeat_impound = false`, 3 dải va chạm `collision_light` `[0,25)`, `collision_medium` `[25,65)`, `collision_severe` `[65,100]`).
  - `res://data/jobs_economy.json` (4 nghề khớp `Config.JOBS`, 3 khung giờ cao điểm `peak_windows_game_minutes`, hệ số cao điểm/mưa kèm trần `combined_multiplier_cap`).
  - `res://data/npc_dialogues.json` (25+ sự kiện lời thoại tiếng Việt, đánh chỉ mục theo `id` và đối chiếu `event_id`/`event_ids` chéo giữa 4 file).
- Mọi file được kiểm tra cấu trúc (`schema_version == 1`, `currency == "VND"`, khóa bắt buộc, kiểu số/khoảng hợp lệ). Nếu thiếu file hoặc JSON hỏng khi chạy runtime, `RpgData` ghi cảnh báo debug và tự fallback về `Config`, **không crash**.

### 2. Lưu ý Export Android & iOS / LiveContainer (`export_presets.cfg`, `data/`)
- Đã **gỡ `data/.gdignore`** để Godot 4 nhận diện thư mục `res://data/` khi đóng gói `.pck` (nếu giữ `.gdignore`, bộ exporter bỏ qua toàn bộ thư mục kể cả khi khai báo `include_filter`).
- Cả 3 preset (`Android APK`, `Android AAB`, `iOS Xcode`) trong `export_presets.cfg` đều đặt:
  - `include_filter="data/*.json"` — bảo đảm 4 file JSON được gói vào `.pck` trong gói cài đặt Android/iOS (vì `export_filter="all_resources"` mặc định không đóng gói file `.json` thuần).
  - `exclude_filter="tests/*,data/README.md"` — loại toàn bộ bộ test và tài liệu khỏi bản build chạy máy thật.
- **Lưu ý kiểm thử iOS / LiveContainer**:
  - Sau khi xuất IPA unsigned và mount trong LiveContainer, kiểm tra HUD hiển thị `Xe 100% (...) • GPLX 12/12` và nút đổ xăng Phòng trọ hiển thị `20k/L` (xác nhận `RpgData` đã nạp được `res://data/*.json` từ `.pck`, không rơi vào fallback `23k/L`).
  - Hiệu ứng khói pô `Player/Visual/ExhaustSmoke` dùng 3 khối low-poly unshaded (0 texture VRAM, tắt `cast_shadow`) và **ẩn hoàn toàn (`0` draw call)** khi máy còn khỏe (`>= 40%`).
  - Nhãn `VehicleStatusLabel` đặt trong `StatusCard` với `MOUSE_FILTER_IGNORE`, `OrderCard` lùi gọn xuống `y = 104`, tuyệt đối không đè lên `TouchControls` hay làm lệch `InitialJobChoice`, `JobButton`, `JobPopup`.

### 3. Hệ hao mòn 4 bộ phận, va chạm, phạt CSGT & Save migration
- **Hao mòn 4 bộ phận (`GameState.part_conditions`)**: gom quãng đường chạy theo đợt (`>= 0,05 km` game, không trừ mỗi frame) và va chạm thật; đồng bộ `bike_condition` = trung bình 4 bộ phận. Khi khỏe (`>= 40%`) mọi hệ số đúng `1,0` (giữ nguyên cảm giác lái "tự canh" & `max_speed = 17,0`). Khi `< 40%` / `< 15%`: phanh dài hơn nhẹ, máy ì hơn + bật khói pô nhẹ, thùng hàng dễ móp hơn khi xóc, cảnh báo 1 lần/ngưỡng. Nối thẳng vào `TIỆM SỬA XE` (`repair_bike()` / `repair_part()`) và `TRẠM XĂNG` (`refuel()` dùng giá từ `vehicle_wear.json`).
- **Va chạm & CSGT (`Main._on_collision_impact` → `GameState.handle_collision`, `GameState.traffic_violation`)**: phân biệt va chạm xe AI (`AnimatableBody3D` tên `*_AI_*`) vs vật cản, tính `impact_score` (`0..100`) vào 3 mức nhẹ/vừa/nặng; ghi nhận hư hàng đúng 1 lần (không cộng trùng `strong_impact`), trừ điểm GPLX (`license_points` `0..12`, tách riêng khỏi `stars`), mở review tái phạm từ biên bản thứ 2 mà **không tự tạm giữ**, thông báo ngắn gọn qua toast `Message`.
- **Save v1 tương thích ngược**: giữ `SAVE_VERSION = 1`; save cũ thiếu `part_conditions` / `license_points` tự migrate về `bike_condition` hiện có và `12` điểm GPLX.
- **Kiểm thử headless (Godot 4.8.stable)**: `--import` sạch (0 error), `smoke` **24/24**, `mobile_controls` **28/28**, `phase2` **42/42**, `phase3a` **33/33**, `phase3c` **20/20**, `phase4a` **35/35** (`0` failure), cộng **25/25** Python unittest (`tools/tests`) PASS.

## Phase 4B – Nhập vai, Tương tác NPC & Cốt truyện theo Ngày

### 1. Luồng chọn nghề tạo hồ sơ & Khóa đổi nghề giữa ca (`GameState`, `HUD`)
- **Chọn nghề ngay khi tạo hồ sơ**: `HUD._character_screen()` hiển thị `InitialJobChoice` (4 nhánh nghề) kèm mô tả lương/chu kỳ (`InitialJobSummary`) và truyền trực tiếp `initial_job` vào `GameState.create_character(name, shirt, plate, origin, initial_job)` trước khi vào ca.
- **Khóa đổi nghề giữa ca (`GameState.can_switch_job`)**:
  - Đang có đơn dở (`pickup` / `delivery`) → luôn khóa cứng (giữ nguyên contract tránh lệch tiền/cọc).
  - Đang trong ca làm (`phase == "work"`) → khóa nút `JobButton` (`🔒 NGHỀ`), khóa `HUD.open_job_popup()` và `GameState.set_job(...)` kể cả khi chưa nhận đơn.
  - Chỉ mở lại quyền đổi nghề ở **đầu ngày mới (`morning`, 06:30–07:00)** hoặc tại **Phòng trọ (`room`, 18:00)** khi đủ sao `min_stars`.

### 2. Hộp thoại NPC ngữ cảnh từ `data/npc_dialogues.json` (`39` sự kiện / `68` lời thoại)
- `GameState.emit_npc_dialogue(event_id, speaker_override, rep_delta)` phát signal `npc_dialogue(payload)` đọc trực tiếp từ `RpgData` (không sinh lời thoại cứng ngoài JSON), nối vào hộp thoại ngắn gọn `HUD/SafeArea/DialogueBox`:
  - **Chủ quán (`restaurant`)**: `restaurant_ready`, `restaurant_rush`, `restaurant_busy`, `restaurant_liquid` khi nhận món tại quán (`OrderManager.interact_at`).
  - **Khách nhận (`customer`)**: `customer_on_time`, `customer_tip`, `customer_damaged` (khi `integrity < 70%` hoặc chất lượng thấp), `customer_late` (quá giờ hẹn), `customer_no_answer` / `customer_refuse` (bom hàng), `customer_address_change` (đổi địa chỉ), `cargo_phone_offer` (ba gác), `cod_reconcile` (đối soát cuối ca COD).
  - **Người đi đường (`road_user`)**: `road_hard_brake` (phanh gấp/đổ nước), `road_minor_collision` / `road_medium_collision` / `road_severe_collision` (va chạm).
  - **CSGT (`police`)**: `police_warning` (nhắc nhở), `police_red_light` / `police_impound_review` (lập biên bản / tái phạm), `police_collision` (hiện trường tai nạn nặng).
  - **Thợ sửa xe (`mechanic`) & Đường phố (`environment`)**: cảnh báo/sự cố 4 bộ phận xe và mưa chiều (`environment_rain`).

### 3. Hệ uy tín/quan hệ NPC, Chuỗi ca & Sự kiện theo ngày + Save/Load v1
- **Quan hệ 4 nhóm NPC (`GameState.npc_relations`, thang `0..100`, mặc định `50`)**: `restaurant`, `customer`, `police`, `mechanic` (các bậc: `Căng thẳng` / `Quen biết` / `Thân thiết` / `Ruột`). Tăng/giảm tự nhiên khi lấy món, giao đúng giờ/hàng móp/trễ, sửa xe hoặc vượt đèn đỏ; đạt `>= 70` mở ưu đãi nhẹ (`+10%` tip khách / `-10%` phí sửa xe).
- **Chuỗi ca & sự kiện đặc biệt theo ngày (`GameState.daily_story`, `GameState.shift_streak`)**:
  - Ngày 1–5 theo tuyến sự kiện riêng (`Config.DAILY_STORIES`), ngày bội số `7` (`weekly_settlement`), ngày bội số `30` (`rent_day_push`), tự động thưởng 1 lần duy nhất (`claimed = true`) khi đạt mục tiêu.
  - Hiển thị gọn trong `OrderCard` lúc `CA SÁNG`, `StorySummaryLabel` ở Chốt sổ `17:00`, và `NpcRelationsLabel` tại Phòng trọ `18:00`.
- **Luồng Save/Load (`user://save.json`, giữ `SAVE_VERSION = 1`)**:
  - Lưu thêm `npc_relations`, `shift_streak`, `shift_violations`, `daily_story` vào snapshot chuẩn JSON (ghi `.tmp` → `.bak` → rename).
  - Tương thích ngược 100%: save cũ thiếu các khóa Phase 4B tự migrate về `npc_relations = 50`, `shift_streak = 0`, `shift_violations = 0` và tạo `daily_story` khớp ngày hiện tại.

### 4. Lưu ý Export iOS / LiveContainer & Kiểm thử
- Giữ nguyên cấu hình `export_presets.cfg` từ Phase 4A (`include_filter="data/*.json"`, `exclude_filter="tests/*,data/README.md"`) để 39 sự kiện / 68 lời thoại luôn có sẵn trong `.pck` offline.
- `HUD/SafeArea/DialogueBox` đặt `MOUSE_FILTER_IGNORE` trên toàn nhánh, neo `PRESET_CENTER_BOTTOM` (`offset_bottom = -48`, ngay trên `SpeedPill` và lọt giữa hai cụm `TouchControls`), tự mờ ẩn sau `~4,8 s` và ẩn khi rời phase `morning`/`work` — tuyệt đối không cản đa chạm, không che tầm nhìn lái hay bị cắt bởi Dynamic Island/notch trong LiveContainer.
- Giữ nguyên cảm giác lái "tự canh" (`max_speed = 17.0`), collider hẻm `2,5 m`, rào biên `±72 m`, và toàn bộ logic hao mòn/phạt/CSGT/kinh tế Phase 4A.
- **Kiểm thử headless (Godot 4.8.stable)**: `--import` sạch (0 error), `smoke` **24/24**, `mobile_controls` **28/28**, `phase2` **42/42**, `phase3a` **33/33**, `phase3c` **20/20**, `phase4a` **35/35**, `phase4b` **40/40** (`0` failure), cộng **25/25** Python unittest (`tools/tests`) PASS.

## Phase 4C — Zone manifest, pipeline bake & chiến lược đóng gói iOS

- **Dữ liệu planning**: `res://data/zones_manifest.json` (schema v1; 3 ID `city`, `rural`, `mountain`). Mỗi zone có đường dẫn scene, ready/extent, budget **35.000 tam giác tĩnh, 1.500.000 byte GLB**, pool radius/cap, LOD gần–giữa–xa và hysteresis, profile OSM/DEM, kế hoạch pack. City giữ ready=true, pool 20 m; rural/mountain vẫn placeholder, ready=false; cả ba chưa có LOD runtime mới. Chính sách tương lai chỉ một zone active, không đổi vùng khi có đơn dở và phải xác nhận collider/spawn/stop trước khi mở. `Main.load_zone()` hiện vẫn giữ contract QA placeholder cũ; manifest chưa được runtime nạp.
- **City hiện tại**: `res://assets/zones/city_sample.glb` (Phase 3B), kiểm trực tiếp **16.794 tris**, 2 mesh `RoadSurface` + `CityStatic`, **1.029.232 byte**, không ảnh nhúng. Giữ nguyên scale/offset, hẻm/rào/collider/8 stop; không ghi đè bằng pipeline OSM. 35k chỉ là trần static per-zone, không phải tris/frame khi có Player/Traffic/đám đông/mưa.
- **Bake offline**: `python3 tools/osm_to_glb.py --zone rural --osm tools/examples/sample.osm --dem tools/examples/sample_dem.asc` → `tools/out/rural/{map.glb,map_meta.json}` (fixture hư cấu). Chọn city/rural/mountain; có thể dùng `--manifest`, flag explicit trong giới hạn cap. Không có --zone giữ schema, default output, geometry cũ. `zone` metadata chỉ xuất khi có --zone. Xem [tools/README.md](tools/README.md).
- **Test iOS unsigned IPA (SideStore/LiveContainer)**: giữ base embedded City + placeholder và 5 JSON, `include_filter="data/*.json"`, ASTC/ETC2 import flag hiện có; không thêm `.gdignore` cho data. Không đưa raw GIS hay pack tùy chọn vào base. Khi vùng thật lớn, pack data-only có namespace riêng, xuất PCK cùng 4.8.stable/iOS Mobile import, đo dung lượng, version/hash, mount từ `user://zone_packs/` bằng `ProjectSettings.load_resource_pack(path, false)` trước khi load resource. Thiếu pack → City, không thay app đã ký. Chưa có loader, preset pack riêng hoặc import Files; chưa xác nhận host trên máy thật. Chỉ mục tiêu tăng base <=5 MiB và pack <=8 MiB/vùng, chưa benchmark IPA hoặc FPS.
- **Hướng dẫn/handoff chi tiết**: [docs/zone_packaging.md](docs/zone_packaging.md) (export pack, filters/ASTC, sandbox, fallback, LOD/pool, checklist mobile). Phase 4C không sửa scene/HUD/save/gameplay/export/workflow; không build APK/IPA. QA Python: 35/35 PASS (10 GIS cũ + 15 RPG cũ + 10 manifest/profile mới; test RPG whitelist thêm đúng manifest). Godot test runtime chưa chạy lại ở 4C; giữ nguyên toàn bộ file Godot test và kết quả Phase 4B đã ghi bên trên.

## iOS Release Readiness — checklist iPhone thật

**Chuẩn bị:** ghi commit/build artifact, model iPhone/iOS, host SideStore hoặc LiveContainer + version, cấu hình hiển thị/giới hạn FPS; ký/cài theo luồng hợp lệ của host. Dùng hồ sơ test mới hoặc sao lưu save hiện tại trước; sau đó bật chế độ máy bay để xác nhận City vẫn chạy offline. Chưa đánh PASS máy thật cho tới khi hoàn thành các mục sau.

- [ ] **Data:** inventory bên trong PCK base có đủ 5 JSON, không chỉ nhìn danh sách ZIP IPA: `vehicle_wear.json`, `traffic_fines.json`, `jobs_economy.json`, `npc_dialogues.json`, `zones_manifest.json` dưới `res://data/`. 4 file RPG được RpgData nạp lúc boot; manifest v1 chỉ planning, không có loader. Hồ sơ mới: HUD Xe 100% / GPLX 12/12, giá xăng 20k/L (23k/L là dấu hiệu fallback); test cả nghề/thoại/phạt để phát hiện fallback domain riêng. Không cần PCK rural/mountain; giữ placeholder tắt, cap pack tương lai 8.388.608 byte/vùng.
- [ ] **Nghề:** Start → tạo hồ sơ, chọn từng nghề đủ điều kiện (lương ngày/tuần/kèo/hợp đồng); 06:30–07:00 có quyền đổi nếu đủ sao, vào ca 07:00 khóa nút/ngăn đổi dù chưa nhận đơn; đang pickup/delivery luôn khóa; mở lại ở phòng trọ 18:00 khi đủ điều kiện. Không nhân đôi lương/cọc khi chốt ca.
- [ ] **NPC & đơn:** lấy món, giao đúng giờ, thử trễ/hỏng và sự kiện quán chờ/khách đổi địa chỉ khi xuất hiện; DialogueBox tiếng Việt có ngữ cảnh, tự ẩn khoảng 4,8 s, không che nút ga/phanh/trái/phải hay notch/home indicator. Không đợi một event ngẫu nhiên cụ thể để chốt tất cả dialogue.
- [ ] **Hao mòn & CSGT (chỉ trong game):** chạy đủ quãng đường/va quẹt; condition từng lốp/phanh/máy/thùng giảm, cảnh báo tại <40% / <15% khi đạt, sửa/đổ xăng đúng giá. Thử lỗi đèn đỏ được CSGT xác nhận: trừ GPLX 4 và tiền theo luật game; sao độc lập, không trừ hư hàng/tiền hai lần, tái phạm mở review không tự giữ xe. Kiểm chốt sổ, ngủ, thoát/mở lại và save cũ không mất dữ liệu.
- [ ] **Lái xe/hẻm:** chạy thử qua hẻm rộng 2,5 m theo cả 2 chiều, vòng cua và gần điểm giao/biên ±72 m; không kẹt, không xuyên collider, không khựng khi giữ ga+trái/phải hoặc phanh rồi lùi; xoay ngang/đưa app ra nền rồi resume, safe-area đúng.
- [ ] **Hiệu năng/đèn/mưa:** ghi FPS/frame pacing từ monitor sẵn có nếu có (không bịa số khi thiếu công cụ), so sáng/trưa vs 16:00–17:00 cao điểm chiều+mưa+đèn bật và chặng tối; chơi 2 ca liên tục. Mục tiêu 60 FPS ổn định, không tụt kéo dài, giật/căng nhiệt/throttle, không crash; ghi nhiệt cảm nhận/công cụ, FPS thấp nhất quan sát và thiết bị. City-only không đo PCK/LOD chưa triển khai.
- [ ] **Kết luận:** ghi PASS/FAIL từng mục + video/ảnh/log các lỗi, thời gian/tình huống tái hiện; đặc biệt nếu SideStore khác LiveContainer ghi riêng. Chỉ khi đủ kết quả mới quyết định release; source QA 44/44 Python PASS, không build/đo IPA hoặc Godot runtime trong lượt readiness.


## iOS LiveContainer — hotfix từ test máy thật

- **Startup:** giữ orientation iOS LandscapeRight (2) từ project/export; Main yêu cầu trước khi child ready, không ép lại theo phase/khung hình. Chỉ retry khi cửa sổ còn portrait (tối đa 3 lần, cách 1 s, reset khi resume/landscape). `StartupCover` (iOS, layer 100) cùng màu splash, hiện trạng thái tải cho đến 3 khung landscape cùng kích thước (tối thiểu 0,15 s; fallback tối đa 2 s). Giữ canvas stretch ổn định khi drawable đổi kích thước.
- **CSGT/kinh tế game:** cooldown 10 s + latch cùng giao lộ đến khi rời bán kính 12 m; loại bỏ teleport khỏi kiểm tra vạch dừng. Va chạm cùng collider chỉ ghi lại sau khi rời tiếp xúc 2,5 s. `Config.ROAD_BALANCE`: bồi thường nhẹ/vừa/nặng tối đa 25k/45k/80k VND, tổng phạt CSGT + bồi thường tối đa 200k/ca, riêng các khoản này không đẩy số dư xuống dưới -100k. Vượt đèn đỏ vẫn phạt đến 100k, giữ GPLX/sao/hư hàng và khung luật JSON; HUD ghi tiền thực thu. `ledger.road_penalty` lưu trong save v1, mặc định 0 cho save cũ, reset khi ngủ; không xóa nợ cũ hay thay các chi phí sinh hoạt.
- **City:** không sửa GLB/material/lighting/đường/hẻm. Thêm BoxShape3D `RoadEndX_*`/`RoadEndZ_*` khớp Jersey blocks đã bake, giữ rào ±72 m; clamp pose cũ vào phía trong rào khi khôi phục và camera chase không nhìn xuyên vào từ ngoài biên. 8 xe AI spawn cách người chơi ≥8 m, tâm giao lộ ≥9 m; chọn vị trí không chồng footprint, kiểm tra footprint dự kiến trước khi tiến/xoay, reset spawn đầu ngày. Countdown đèn thu nhỏ và chỉ hiện trục tiếp cận trong 18 m.
- **HUD:** giữ `HUD/SafeArea/WorkUI/TouchControls` và đa chạm; thêm đệm vào trong 12 logical px ngang / 16 px đáy, giữ nút GA/PHANH/LÙI/NHẬN ĐƠN-GIAO MÓN trong rect safe. `DialogueBox`/ `Message` dùng một vùng giữa, neo dưới hoặc trên cụm nút nếu hẹp; chỉ một panel hiện, chi tiết tiền cảnh báo/CSGT đi cùng `extra_note`, thông báo khác được giữ tối đa một mục chờ. Không chỉnh export preset, workflow, test cũ hoặc asset city.
- **QA nguồn:** Godot 4.8.stable `--headless --path . --import`; 7 bộ test cũ **222/222** (smoke 24, mobile_controls 28, phase2 42, phase3a 33, phase3c 20, phase4a 35, phase4b 40), thêm `tests/ios_hotfix.tscn` **26/26**, Python **44/44**, 0 failure. Khi test IPA thật, ghi video từ splash tới Start, resume từ nền, giữ ga+trái/phải, qua/rời chốt CSGT, chạm rào rồi lùi/quay đầu, kiểm nút/banner với notch và Home Indicator; kiểm 2 ca liên tiếp. Chưa xác nhận drawable/Metal hay safe-area native của LiveContainer trên iPhone bằng headless; cần test lại bằng IPA. Không tự build hoặc merge.

## 2026-12-31 — Open-world QA (local integration pending)
- Approved scope: map ~1–2 km² based on OSM, narrow/mixed alleys and real curb delivery, Vietnamese street variety, mobile analog controls, pause/zoom/pan minimap and GPS, economy with bank, vehicle shop, career and phone, persistent audio/graphics/FPS/control settings. Mobile performance first, no Android/IPA build until a separate explicit approval of exact version/scope.
- PR #19 (street) and #20 (vehicles/NPC) retargeted and merged into existing `feat/osm-city-v2-runtime` only. Remote baseline b3cdb596f7f571a86f595b90a33620bc09bc779b. Main unchanged. Merge titles [skip ci].
- 48 source GLBs validated by glTF header, triangle totals and import. Found 9 unique embedded textures; `python3 tools/prepare_runtime_visuals.py` creates deterministic shared-atlas runtime GLBs and marks source pack as editor-ignored. Run script before Godot import. No preview or duplicate source GLBs exported. Runtime street detail is tile-batched over physical OSM geometry; labels distance-limited, pedestrians use safe curbside routes, 3 pooled nonshadow night lamps. Vehicle adapter preserves legacy rider for starter and animates owned models on actual wheel/steering nodes.
- Economy/phone local commits f380b19 and c641a3f, visual local commits c4bb389 and ff3dba6. Existing physical bay+route test 21/21, economy 33/33, mixed bike traffic 900-frame overlap check PASS, visual integration test PASS (legacy pilot 75 facades/24 props/24 pedestrians). Visual proof in Godot rendering not verified; headless tests are not device/FPS acceptance. Expanded map and controls work are being prepared and must be integrated/tested together. Anti has additional variety/sound prompts; do not merge any new PR without review. Preserve local checkpoint; no build triggers.

### Integrated QA checkpoint — 18:12 VN
- Local QA tree now integrates the open-world OSM expansion (9d616db), economy/phone, controls/settings/SFX (2737905), and visual adapter/tiles. Map is ~1.44 km², 1,393 usable segments, 731 narrow <=4m, 159 dead-end nodes, 998 footprints; stable 12 delivery/service/spawn IDs; old active order migration, true kilometers and longer time budget. Physical graph vehicles 16 (including wide-road cars/truck), 25 simulated approaches, 900 physics frames zero overlaps, all bays clear. Added distinct vehicle handling/fuel specs, real-scale fuel/wear and AI collision classification fix.
- Integrated headless Godot 16/16 suites PASS (including controls 30, career 33, expanded graph 160, graph 132, runtime 21, curb 80, visual runtime, traffic, all legacy tests); Python 44/44 PASS. Actual local pack generated only for verification (not IPA/APK): source preview excluded, runtime shared atlas models/audio and actual 1.44 km² map launch from pack PASS. Pack size ~5.3 MiB; 658 modular frontage modules, 160 street props, 158 pedestrian paths, 77 visual tiles. No physical iPhone FPS/heat/appearance/real gameplay claimed.
- Pending: Hua's Antigravity variety pack and audio pack; review actual art/license/GLBs, dedup only acceptable assets, test real entrypoints and packed launch after integrating. Keep source preview excluded, and present final version/scope to Hua for explicit approval BEFORE an IPA (including retries); no Android build, no main merge. Development on existing feat/osm-city-v2-runtime. No CI dispatched.

### Variety checkpoint — 18:43 VN
- PR #21 merged ONLY into QA (merge ffcf67200d17748ac8f1da1b908bfd98b25d3279, [skip ci]); 44 GLBs validated against manifest and reimported without errors. New assets are better rounded/stylized, not photorealism. Four actual asset preview renders delivered, not an in-game screenshot.
- Runtime uses 21 distinct facade types (including reserved bank and dealership frontages nearest their safe service bays), all 8 new NPC types, and rounded starter/underbone/scooter visuals with preserved controller physics/animated wheel/steering. Profile color recolors only the verified clothing atlas tile. 658 facade modules, 158 pedestrian paths; tile-batched near/far LOD proxies and distance hysteresis controlled by graphics tier. 17 deduplicated textures across 92 GLBs; source preview excluded.
- Integrated 16 Godot suites and Python 44/44 PASS again; visual test confirms 21 facade types, 8 NPCs, new starter, visible wheel rotation, bank/shop reserved facades and profile color application. No real-device render, FPS or audio quality verified yet. Hua prioritizes quality and accepts 100–300 MB installation size; RAM/heat/FPS remain the constraints. Pending Antigravity audio pack and road-details/CSGT pack (user requested final comprehensive prompt), check exact scope/license/visuals and test local. Do not start a mobile build until separate approval with version/scope.

### Road/CSGT checkpoint — 18:59 VN
- Anti PR #22 accepted after checking exact 66-file asset-only scope and original CC0 notice, 52 GLB headers/node contracts and successful headless Godot import; merged only into existing QA branch at 5e7bd5f3b5cc7e4a7cebc9d60219f3462ad03f0e [skip ci]. No mobile CI/build. Actual asset preview reviewed; stylized models, not photorealistic.
- Runtime imports road-details models with shared textures (144 GLBs). 25 signal approaches now use actual signal lamp nodes, live red/yellow/green and countdown (no baked number), stop lines and crosswalks on wide approaches, broken road stripes only wide two-way sections. Eight visible officers placed at verified shoulders with clearance from road, footprints and delivery bays; only nearby visible unobstructed officers witness violations/collisions. Existing warning/cooldown/fine cap retained. Street prop variety uses safe existing anchors. Original map/physics/save retained; not all source props placed indiscriminately.
- Godot 16/16 suites and Python 44/44 PASS. Traffic test: 16/16 moving, 900 frames zero overlap, 25/25 actual signal crossings, correct on/off lamp states, all 12 delivery bays clear, 8 police with safe placement/visibility and no witness when hidden. User asked about NPC interaction: current scripted dialogue/reputation (shop/customer/traffic/mechanic), walker NPCs decorative; free tap-to-talk and ask-directions suggested, not yet approved. Pending audio pack; no IPA or APK until separate version/scope approval.

### Audio V2 checkpoint — 19:15 VN
- PR #23 audio-only (36 files), head 8b11d408c804a758def62ea86c557a627b93f032, merged only into existing QA branch eae3a380946ec3d6ba4f287b59e90b22ff4afea1 [skip ci]. Original procedural CC0 notice; 33 independent Vorbis files @48kHz, no music. Independently decoded 33/33, verified mono/stereo, finite samples, peak <= -0.9 dBFS; measured loop endpoint step/maximum internal step <=0.305. Actual acoustic realism must be confirmed by listening after iPhone build.
- Audio adapter uses 3 speed-crossfaded loops with actual Engine bus, street/alley/evening and rain on Ambience, order/pickup/payment/success/failure/CSGT/collision cues on Effects and starter/brake on Engine. Codec-specific loop configuration, old WAV fallback; no duplicate events when GameState.changed repeats, suspend/resume handling. Audio V2 test 21/21 and controls/settings 35/35 PASS (headless validates real resource references, mixer logic and bus mute, not audible playback on device).
- Hua additionally requested more shops and customer points, randomized fictional customer names, true storefront/house door placement with safe pull-in rather than middle of roads/junctions. Work underway separately, keep old IDs/service/save, then integrate and run all tests. No IPA/APK or main until explicit version/scope approval.
- Additional digital mixer proof with Godot Dummy device (no physical speaker): captured 552,960 mixed stereo frames, 3 actual OGG loop wraps, peak 0.252211, actual fast loop transition, independent bus mutes produce silence, order cue still produces PCM; 5/5 PASS clean exit. Prepared version 1.1.0 (4) configuration only; no mobile build requested or triggered.

### QA 1.1.0 (4) — final pre-build checkpoint 19:19 VN
- Source commits integrated locally from stop expansion 5fc24342f899af86bcf529bf14e812378f5247e7 and storefront visual enhancement 8d182c307cbe0932a92de4788b608cdb97672136. Real 16 shops + 20 customer doors and 4 unchanged service/spawn bays, 40 stable IDs connected. All 36 delivery bays 1.45–3.5m from the source building wall, clear of carriageways and junctions; interactions require entering the bay, not road center. Named storefronts/door trims/awnings, retain neighboring modular facades. 160 randomized orders exercised all 16 pickup and 20 delivery points, 131 distinct fictional Vietnamese names. Shop/customer IDs and name persistence through actual process save/relaunch. Legacy deliveries 0–7 retain names and IDs; seven positions moved <=58m, one moved ~271m to a safe door. Revision 3 adapts old active order route/deadline once, preserving payment/cargo.
- Combined 19 Godot suites and 44 Python tests PASS, including 228/228 named door/COD checks, 1560/1560 ordered graph routes, 49/49 physical city runtime, 160/160 expanded/migration, 35/35 controls, 33/33 career economy, 21/21 audio, 5/5 actual digital mixer (3 loop wraps/mute independence), 15 traffic vehicles moving with zero overlaps, all 40 bays clear, 25/25 signals, 8 visible safe officers. After final facade enhancement, reran frontage/visual/runtime/traffic suites, all PASS. Independent 14 MiB local PCK launch proves version 1.1.0, 40 stops, 36 named doors, 636 modular facades, 8 officers, actual OGG resources, preview exclusion. Real iPhone 3D appearance/audio/FPS/heat/gesture/LiveContainer acceptance remains pending.
- Hua explicitly approved the exact 1.1.0 (4) scope and **one iOS unsigned IPA CI** at 19:19 VN. No Android, no main merge, no retries without renewed explicit approval. Use existing feat/osm-city-v2-runtime branch; run one push-triggered iOS job with [qa-ios] only after exact tree verification. Do not mark commercial release.
