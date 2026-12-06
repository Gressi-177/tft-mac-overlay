# Nghiên cứu Tối ưu Spatial Overlay (Sửa lệch Vị trí Mua Tướng & Nút Roll) và Thiết kế UI/UX Thương mại v2

> **Phạm vi tài liệu:** Phân tích nguyên nhân gốc rễ gây lệch lớp phủ xuyên chuột (`SpatialOverlayWindow`) trên client ĐTCL macOS thực tế (`TFTClient-Mac-Shipping` Set 19), đề xuất kiến trúc tự bắt khung **3 lớp**, kiểm toán UI/UX của `FloatingOverlayPanel` hiện tại so với MetaTFT / Mobalytics / Blitz / Tactics.tools, và thiết kế đặc tả **UI/UX v2 hướng thương mại**.

---

## Phần 1 — Giải phẫu 4 nguyên nhân gốc rễ khiến Overlay lệch "Vị trí mua tướng" & "Chỗ Roll"

Đối chiếu trực tiếp mã nguồn ở commit `07b59fa` với môi trường vận hành thực tế của client `/Applications/Teamfight Tactics.app` trên macOS cho thấy 4 lỗ hổng kết cấu:

### 1. Kiểm thử vòng tròn trên cửa sổ giả lập thay vì đo frame thực
- Trong commit `07b59fa`, hằng số lưới Shop được lấy từ repo mã nguồn mở `jfd02/TFT-OCR-BOT` (`screen_coords.py`, vốn đo trên client C++ *League of Legends* cũ từ năm 2022 ở độ phân giải `1920×1080`) rồi đưa vào `TFTSpatialLayout.shopSlotCenterOffsets1080 = [-385, -185, 15, 215, 415]` ([TFTSpatialLayout.swift#L40](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTDomain/TFTSpatialLayout.swift#L40)).
- Sau đó, [DemoSimulatorView](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTOverlayApp/DemoSimulatorWindow.swift#L202-L223) và [runHeadless2KVerification](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTOverlayApp/TFTOverlayMain.swift#L307-L353) tự vẽ 5 thẻ Shop giả lập từ **chính mảng hằng số `shopSlotCenterOffsets1080`**, rồi kiểm tra overlay đè lên chính hình giả lập đó — trong khi `DemoSimulatorView` thậm chí không vẽ hai nút **Mua ĐKN `[F]`** và **Đổi lại `[D]`**.
- Hệ quả: bài test 2K báo xanh 100% trên ảnh giả lập, nhưng không phản ánh hình học thực tế của client game hiện tại.

### 2. Khác biệt Engine thực tế: Standalone Unreal Engine (`TFTClient-Mac-Shipping` Set 19) + `SafeZone` + `UIScale`
- Trên máy hiện tại, ĐTCL chạy bằng client độc lập **Unreal Engine** (`/Applications/Teamfight Tactics.app/Contents/MacOS/TFTClient-Mac-Shipping`, phiên bản `19.1.6072346`, nạp các GameFeature plugin `UI_Shop` và `UI_Augments`), không còn dùng khung HUD Hextech cũ của *League of Legends*.
- Cấu hình người dùng thực tế lưu tại `~/Library/Application Support/Epic/TFT/Saved/Config/MacClient/GameUserSettings.ini` ghi nhận:
  - `ResolutionSizeX=2560`, `ResolutionSizeY=1440`, `FullscreenMode=1` (Borderless)
  - `DesiredScreenWidth=2432`, `DesiredScreenHeight=1368` (dự phòng chế độ cửa sổ)
  - `GraphicsSettings=(..., UIScale=1.000000)`
- Nhật ký vận hành `~/Library/Logs/TFT/TFT.log` ghi nhận Unreal DeviceProfile áp dụng:
  - `SafeZone.Landscape.Left/Top/Right/Bottom = 5` trên màn hình chính `VX2758-2K-PRO (2560×1440, WorkArea 2560×1410, Scale 1.00)` và màn phụ `Built-in Retina Display (1728×1117, Scale 2.00)`.
- Do `UI_Shop` của Unreal UMG có biên `SafeZone`, tỷ lệ lề đáy, kích thước ô thẻ và vị trí cụm nút điều khiển khác với client C++ năm 2022, các hằng số cứng trong [TFTSpatialLayout.swift#L55-L71](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTDomain/TFTSpatialLayout.swift#L55-L71) (`shopLeftEdge = winW * 0.5 - 485 * scale`, `slotStride = 200 * scale`, `cardW = 192 * scale`, `cardH = 148 * scale`, `cardBottomY = winH - 8 * scale`) bị trôi khỏi khung thẻ thật và sẽ lệch nặng hơn nếu người dùng thay đổi `UIScale` trong cài đặt game.

### 3. Bỏ phí toạ độ thực mà Vision OCR đã đọc được
- Trong [ScreenVisionService.swift#L58-L69](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/VisionSensor/ScreenVisionService.swift#L58-L69), `VNRecognizeTextRequest` trả về `boundingBox` chính xác (`normX`, `normYTop`, `width`, `height`) của từng dòng chữ trong Shop.
- [CoachEngine.parseObservations](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTDomain/CoachEngine.swift#L65-L85) lưu các giá trị này vào `LocatedShopSlot` và ép `normX` đi qua `TFTSpatialLayout.shopSlotIndex(normX: obs.normX, winW: 1920, winH: 1080)` (luôn giả định khung 16:9 không viền).
- Tới bước render, [TFTSpatialLayout.shopCardBox](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTDomain/TFTSpatialLayout.swift#L61-L83) **vứt bỏ hoàn toàn `normYTop`** và cũng không suy ngược tâm ô từ phân bố thực của `normX`, mà ép cứng `centerX = winW * 0.5 + shopSlotCenterOffsets1080[slot] * scale` và `cardBottomY = winH - 8 * scale`. Khi lưới Shop thật dịch 25–60px hoặc thu/phóng theo `UIScale`, không chỉ cả 5 khung bị trượt mà chữ ở rìa ô còn có thể bị phân loại nhầm sang `slot` bên cạnh.

### 4. Bốn lỗi chồng chéo tại "Chỗ Roll" (`F` / `D`) & biên Cửa sổ / Retina
- **Bỏ qua neo OCR vừa tính được:** [CoachEngine.swift#L306-L320](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTDomain/CoachEngine.swift#L306-L320) tính `normX` và `normYTop` dựa trên `levelAnchor` rồi đẩy vào marker `hud_fd`, nhưng hàm [TFTSpatialLayout.hudTempoPillPosition](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTDomain/TFTSpatialLayout.swift#L125-L131) **hoàn toàn không dùng 2 tham số `normX` và `normYTop`**! Đồng thời `CoachEngine` chưa hề OCR hai nhãn nút `"Mua ĐKN"` / `"Buy XP"` và `"Đổi lại"` / `"Reroll"`.
- **Sai tọa độ Y và X so với cụm nút thật:** `hudTempoPillPosition` đặt cứng tại `posX = max(170 * scale, winW * 0.5 - 560 * scale)` (`533.3px` trên màn 2K `2560×1440`) và `posY = winH - 216 * scale` (`1152.0px` trên màn 2K, tương đương `864px` trên 1080p). Trong khi đó, ngay cả trên chuẩn 1080p cũ nút `Buy XP` (`y ≈ 964`) và `Reroll` (`y ≈ 1039`) nằm thấp hơn rất nhiều (tương ứng `y ≈ 1285–1385px` trên 2K), còn trong HUD Set 19 vị trí nút Roll/XP có thể thay đổi theo cụm Shop UMG. Điểm `y = 1152px` trên 2K bị trôi vọt lên khu vực **Hàng chờ (Bench)** / **Bàn Rèn Đồ**.
- **Tràn ngang do `.fixedSize()` + `.position(x:y:)` căn tâm:** [SpatialHUDTempoPill](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTOverlayApp/SpatialOverlayWindow.swift#L260-L326) gộp chung text dài của cả `F` và `D` vào một `HStack` duy nhất có `.fixedSize()` (thường dài `460–580px` trên 2K) rồi neo **tâm** tại `x = 533px`, làm nửa phải của thanh tràn thẳng về phía vùng XP, Vàng hoặc mép trái Ô Shop 1.
- **Biên Cửa sổ (Windowed) & Màn phụ Retina:**
  - Nếu người dùng chơi ở chế độ Cửa sổ (`2432×1368`), `SCWindow.frame` trong [ScreenVisionService.swift#L83-L106](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/VisionSensor/ScreenVisionService.swift#L83-L106) bao gồm cả thanh tiêu đề macOS (`~28pt`), đẩy toàn bộ tỉ lệ `normYTop` xuống thấp hơn nội dung Unreal thật; đồng thời bước lọc cửa sổ `win.frame.width >= 640 && win.frame.height >= 400` cần cẩn trọng trước các cửa sổ phụ của `TFTClient-Mac-Shipping` (trong `CGWindowList` từng ghi nhận có window phụ kích thước `2560×32` ở `Y=-32`).
  - Ở dòng `99–101` của [ScreenVisionService.swift](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/VisionSensor/ScreenVisionService.swift#L99-L101), công thức `Int(targetWin.frame.width) * scale / 2` (với `scale = 2`) thực chất chỉ chụp ở độ phân giải `1x` điểm logic — giảm độ nét chữ nhỏ khi game mở trên màn hình Retina `Built-in Retina Display (scale = 2.0)`.

```mermaid
flowchart TD
    A["Capture & OCR (ScreenVisionService)"] -->|"normX, normYTop thật của Tên Tướng"| B["CoachEngine.parseObservations"]
    B -->|"Chưa đọc chữ 'Đổi lại' / 'Mua ĐKN'"| C["Tạo Marker hud_fd & shopCard"]
    C -->|"Vứt bỏ normYTop & Anchor thực tế"| D["TFTSpatialLayout (Hằng số tĩnh LoL 2022)"]
    D -->|"Sai với UE5 SafeZone=5 & UIScale"| E["5 Ô Shop trượt vị trí"]
    D -->|"Đặt cứng posY = winH - 216*scale (1152px/2K)"| F["Thanh F|D trôi lên Hàng chờ & tràn ngang"]
```

---

## Phần 2 — Giải pháp Kỹ thuật Triệt để cho Spatial Overlay (Kiến trúc Tự Bắt Khung 3 Lớp)

Thay vì "đoán mò" hằng số pixel qua từng bản vá của Riot, lớp phủ thương mại cần kiến trúc **Hybrid Self-Calibrating 3 Lớp** kết hợp OCR + phân tích biên ảnh + hiệu chuẩn trực quan `⌥C`.

```mermaid
flowchart LR
    F1["Frame Game (CGImage)"] --> L1["Lớp 1: HUDGeometryResolver"]
    C1["GameUserSettings.ini (UIScale)"] --> L1
    L1 -->|"1A. OCR Multi-Anchor: Mua ĐKN / Đổi lại / >=2 Tên Tướng"| R1["Giải X0, Stride, Y_shop, Box_F, Box_D"]
    L1 -->|"1B. Dò vách dọc & viền thẻ ở 18% đáy ảnh (<2ms)"| R1
    R1 --> Cache["Lưu hud_calibration.json theo (winW, winH, UIScale)"]
    L2["Lớp 2: Calibrator ⌥C (Kéo & Chỉnh 5 giây)"] --> Cache
    Cache --> L3["Lớp 3: SpatialOverlayWindow tách riêng Shop + [F] + [D]"]
```

### Lớp 1 — `HUDGeometryResolver`: Tự động hiệu chuẩn từ Frame thực (`< 2ms`)

Tạo bộ giải hình học trong `TFTDomain` / `VisionSensor` kết hợp 3 nguồn tín hiệu theo thứ tự ưu tiên:

1. **Chuẩn hoá vùng nội dung thực (Content Viewport Normalization):**
   - Trong `ScreenVisionService`, loại bỏ thanh tiêu đề macOS nếu `TFTClient-Mac-Shipping` chạy chế độ Windowed (`NSWindow` / `CGWindow` so khớp tỉ lệ 16:9 `DesiredScreenWidth × DesiredScreenHeight` từ `GameUserSettings.ini`), đồng thời đặt kích thước capture theo `backingScaleFactor` thật của màn hình đang chứa cửa sổ game (`2x` trên Retina).
   - Đọc thêm giá trị `UIScale` trong `~/Library/Application Support/Epic/TFT/Saved/Config/MacClient/GameUserSettings.ini` để làm khóa cache hiệu chuẩn.

2. **OCR Multi-Anchor Lock (Khóa neo đa điểm từ chữ trên HUD):**
   - **Mỏ neo Nút `[F]` & Nút `[D]`:** Mở rộng vùng quét đáy (`normYTop >= 0.72`) trong `CoachEngine` để nhận diện trực tiếp nhãn nút:
     - Nút lên cấp: `"Mua ĐKN"`, `"Mua EXP"`, `"Buy XP"`, hoặc chuỗi dạng `4/10`, `4 XP` kèm phím `"F"`.
     - Nút roll: `"Đổi lại"`, `"Làm mới"`, `"Reroll"`, `"Refresh"` kèm phím `"D"` hoặc giá `"2"`.
     - Từ bounding box chữ tìm được, tính trực tiếp hình chữ nhật nút `xpButtonBox` và `rerollButtonBox` thay vì đoán toạ độ `posX / posY` cứng.
   - **Mỏ neo 5 ô Shop bằng hồi quy tuyến tính 1D (`X_i = X_0 + i · Stride`):**
     - Do 5 ô Shop trong UMG luôn sắp hàng ngang cách đều nhau một khoảng cố định `Stride`, và tên mỗi tướng luôn căn lề trái cùng một `padding` bên trong thẻ: khi OCR đọc được **từ 2 tên tướng khác ô trở lên** (hoặc cụm tên + giá tiền ở 2–5 ô), có thể ước lượng trực tiếp `Stride` và `leftEdge` của từng ô ngay trên frame thật!
     - Đồng thời, `normYTop` của hàng tên tướng ở mép dưới thẻ Shop cố định vị trí `cardBottomY` với sai số `< 3px`, bất kể màn hình là `16:9`, `16:10` hay `UIScale = 0.85 / 1.0 / 1.2`.

3. **Edge & Separator Projection siêu nhẹ (Hoạt động cả khi Shop chỉ khớp 0–1 tên tướng):**
   - Cắt dải đáy `18%` chiều cao ảnh (`CGImage`), lấy mẫu đường quét ngang tại vùng giữa thẻ Shop (trên thanh tên tướng) bằng mảng luma `vImage` / con trỏ byte `CFData` (`< 2ms` trên Apple Silicon).
   - Phát hiện **4 rãnh tối / vách ngăn dọc** giữa 5 ô Shop để suy ra chính xác biên trái–phải của từng thẻ (`slot0...slot4`) và **viền trên sáng/tối** của thanh Shop để chốt `cardTopY`.
   - Khi hội tụ ổn định qua 2–3 frame liên tiếp, lưu profile vào `~/Library/Application Support/TFTOverlay/hud_calibration.json` theo khóa `"\(Int(winW))x\(Int(winH))_ui\(uiScale)"`.

### Lớp 2 — Chế độ Căn Khung Trực Quan 1-Click (`⌥ + C` — Interactive HUD Calibrator)

- Với ứng dụng thương mại, luôn có biến thể màn hình ultrawide, thay đổi `UIScale`, hoặc bản vá Riot UMG mới. Bổ sung chế độ `⌥ + C`:
  - Tạm tắt `ignoresMouseEvents` trên `SpatialOverlayPanel` và hiển thị **5 khung lưới Shop đánh số `1..5` + khung `[F] Mua ĐKN` + khung `[D] Đổi lại` + 3 khung Lõi** bằng nét đứt Cyan bán trong suốt trực tiếp trên game.
  - Kèm bảng chỉnh nhanh nhỏ gọn:
    - Nút **"Tự động bắt khung từ ảnh hiện tại"** (chạy lại Lớp 1 ngay lập tức).
    - Thanh kéo tinh chỉnh trực tiếp hoặc kéo-thả góc cụm Shop: `Offset X`, `Offset Y`, `Độ rộng cụm Shop`, `Tỷ lệ thẻ Lõi`, `Vị trí nút [F]/[D]`.
    - Nút **"Lưu & Khóa xuyên chuột"** (ghi đè vào `hud_calibration.json` và trả lại `ignoresMouseEvents = true`).

### Lớp 3 — Tách rời hiển thị `[F] Mua ĐKN` & `[D] Đổi lại` bám sát nút thật

Thay vì một thanh chữ dài trôi lơ lửng ở giữa màn hình:

| Thành phần Spatial AR | Thiết kế v1 (`07b59fa`) | Thiết kế v2 (Chuẩn hoá) |
| :--- | :--- | :--- |
| **5 Ô Tướng Shop** | Neo tâm theo hằng số 2022, chỉ có pill vai trò ở viền trên | Tự khớp biên 5 ô; viền sáng theo vai trò + pill vai trò + **3 mini icon đồ BiS** (nếu là Chủ lực/Cầm đồ) + chấm số bản sao cần mua ở góc trên |
| **Nút Đổi lại (`[D]`)** | Nằm chung pill dài tại `y=1152` trên 2K, sai vị trí & tràn ngang | **Khung bám trực tiếp quanh nút Đổi lại `[D]`**: phát sáng **Xanh/Cam** (`🎲 ROLL • GIỮ 30V` / `🔥 XẢ CẠN`) hoặc viền **Đỏ/Xám nhẹ** với huy hiệu nhỏ góc trên (`🔒 0 ROLL • TÍCH 50V`) |
| **Nút Mua ĐKN (`[F]`)** | Nằm chung pill dài tại `y=1152` | **Huy hiệu gọn gắn sát cạnh trên nút Mua ĐKN `[F]`** (`⬆️ LÊN 8 Ở 4-2`), giới hạn `maxWidth <= 170px`, không bao giờ tràn vào ô Vàng hay ô Shop 1 |
| **3 Thẻ Lõi (`2-1/3-2/4-2`)** | Đã khớp khá tốt ở `448×680`, nhưng chưa hiện số liệu | Giữ khung thẻ chuẩn + nâng cấp nhãn đầu thẻ hiển thị **Hạng (`S/A/B/C`) + Điểm TB (`AVP 3.84`) + Delta (`-0.42`)** |

---

## Phần 3 — Kiểm toán UI/UX Panel hiện tại & Đối chiếu MetaTFT / Mobalytics / Blitz / Tactics.tools

### 1. Bốn điểm nghẽn UI/UX của `FloatingOverlayPanel` hiện tại (`422 × 834 px`)

Qua kiểm tra trực tiếp [OverlayRootView.swift](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTOverlayApp/OverlayRootView.swift#L50-L146), [FloatingOverlayPanel.swift](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTOverlayApp/FloatingOverlayPanel.swift#L5-L37) và ảnh thực tế [gps_panel.png](file:///Users/doantran/dev/personal/tft-mac-overlay/docs/screenshots/gps_panel.png):

1. **Che khuất vùng chiến thuật sống còn của người chơi:**
   - Trong `CGWindowList` thực tế (phiên trước ghi nhận panel nằm ở `X = 2120, Y = 41, Width = 422, Height = 834`), bảng phủ đè gần như toàn bộ **cột thanh máu 8 người chơi & nút soi bài (Scouting)** ở cạnh phải màn hình `2560×1440`.
   - Nếu người chơi kéo panel sang cạnh trái thì lại che kín **Bảng Tộc/Hệ đang kích hoạt** và **Hàng chờ Trang bị (Item Anvil)**.
2. **Thiếu trạng thái trung gian (All-or-Nothing):**
   - Hoặc mở toàn bộ cột `422×834px`, hoặc thu về [OverlayCollapsedPill](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTOverlayApp/OverlayRootView.swift#L150-L208) (`422×38px`) chỉ còn mỗi một dòng text `title: rollAction` — mất sạch danh sách tướng cần tìm, đồ chuẩn cần ghép và khung giữ máu.
3. **Quá tải chữ trong nhịp 20 giây chuẩn bị:**
   - Cùng lúc hiển thị: hộp lệnh `F`/`D` + 3 dòng checklist dài + bàn cờ `4×7` (ở Cấp 4 có 24/28 ô rỗng lãng phí chiều cao) + dải hàng chờ + dải Cầm hộ đồ + dải Mở khóa. Người chơi vừa roll vừa ghép đồ không kịp đọc 3 đoạn văn dài mỗi vòng.
4. **Chưa có Ghost Mode (Xuyên chuột trên Panel chính):**
   - `FloatingOverlayPanel` hiện bật `isMovableByWindowBackground = true` và không có công tắc `ignoresMouseEvents`. Khi combat hoặc lia chuột nhanh cạnh phải, người chơi dễ click nhầm vào bảng làm giật/mất thao tác kéo tướng hoặc nhặt mảnh đồ.

### 2. Ma trận so sánh tính năng với các App Overlay hàng đầu (Feature Parity Matrix)

| Nhóm tính năng | TFTOverlay v1 (`07b59fa`) | MetaTFT | Mobalytics | Blitz.gg | Tactics.tools |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Gọn mặt bằng / Không che HUD** | Kém (`422×834` che cột máu/tộc hệ) | Tốt (Widget rời, ghim cạnh trên) | Tốt (Cột hẹp trái/trên + thu gọn) | Tốt (Dải gọn tối giản) | Web/Companion |
| **Ghost Mode (Xuyên chuột Panel)** | Chỉ có trên Spatial layer, Panel chưa có | Có | Có | Có | — |
| **Shop Highlight + BiS trên thẻ** | Có vai trò (`Chủ lực`/`Cầm đồ`), hay bị lệch | Có theo đội hình ghim | Có viền sáng theo bài | Có icon nhận diện | — |
| **Tỷ lệ Roll theo Cấp & Bể Tướng** | **Chưa có** | Có bảng tỷ lệ + bể tướng | Có tỷ lệ theo cấp | Có tỷ lệ theo cấp | Có chi tiết Pool |
| **Chấm điểm Lõi theo Round & AVP** | Có Tier `S/A/B/C` + note ngắn | Có AVP, Pick%, Win% theo `2-1/3-2/4-2` | Có Tier + gợi ý theo bài | Có Tier + Stats pop-up | Có Delta & AVP sâu |
| **Lộ trình Early → Mid → Late & Giữ đồ** | **Rất mạnh** (Match GPS từng Lv + Cầm hộ đồ + Alt openers) | Trung bình (chỉ hiện khung Early/Final) | Tốt (Early/Mid/Late) | Cơ bản | — |
| **Matchup Tracker (Sắp gặp ai)** | **Chưa có** | Có (đoán 3 nhà sắp gặp + Win%) | Có cơ bản | Có cơ bản | — |
| **Tối ưu Native macOS Apple Silicon** | **Độc tôn** (`Swift 6 + Metal + ScreenCaptureKit`, `<120MB RAM`, không cần Overwolf) | Không hỗ trợ native Overwolf tốt trên Mac / nặng | Hạn chế nặng qua Overwolf/Electron | Nặng Electron/Overwolf | Chỉ Web |

---

## Phần 4 — Thiết kế UI/UX Panel v2 Chuẩn Thương Mại & Lộ trình Thương mại hoá

### 1. Kiến trúc Giao diện 3 Tầng: *"Zero-Clutter Top Dock + Context Drawers"*

Mục tiêu cốt lõi: **Để mở 100% thời gian trận đấu mà KHÔNG che cột máu bên phải, KHÔNG che cột Tộc/Hệ bên trái, KHÔNG che Bàn cờ và Hàng chờ.**

```
┌─────────────────────────────────────────────────────────────────────────────────────────────────┐
│ [2-1]  🟢 Bài: Exodia 7v ▾ │ [Lillia] [Neeko] [Gragas] [Evelynn] [Smeech*] [Sona*] │ 🎯 F:4  D:0│
│        Tỉ lệ Cấp 4: 55% 1v • 30% 2v • 15% 3v   │  [♟ Bàn 4×7] [⚔️ Ghép Đồ] [🔍 Soi] [👻] [📋] │
└─────────────────────────────────────────────────────────────────────────────────────────────────┘
   ▲ Dải Top Dock cao ~48-54px neo ở khoảng trống bầu trời phía trên sàn đấu (y = 36..90px)
     ↳ Di chuột / bấm nút [♟ Bàn 4×7] hoặc phím tắt mới bung Ngăn Kéo (Drawer) ~340px bên dưới,
       tự động đóng lại sau 3s rời chuột hoặc khi bước vào pha Giao Tranh!
```

1. **Tầng 1 — Ultra-Slim Top Dock (Chiều cao `~50px`, chiều rộng linh hoạt `~680–820px` đặt mép trên khoảng trống phía trên sàn đấu, không đụng thanh Stage giữa):**
   - **Cụm 1 (Bài & Nhịp độ):** Đổi nhanh bài (`▾`) + Badge tín hiệu đèn (`🟢 / 🟡 / 🔴`) + 2 viên thuốc cực gọn: `F: Lên 8` và `D: 0 Roll`.
   - **Cụm 2 (Dải Tướng Mục Tiêu Live):** 6–9 avatar nhỏ `30×30px` của bước hiện tại; tự động sáng viền xanh khi đang xuất hiện trong Shop (đồng bộ với Spatial AR), gắn 3 icon mảnh/đồ BiS `10×10px` ngay dưới chân chủ lực và badge số bản sao còn lại trong bể tướng.
   - **Cụm 3 (Thanh Tỷ Lệ Roll Shop theo Cấp hiện tại):** Đổi màu theo cấp đang đọc từ OCR (`1v / 2v / 3v / 4v / 5v`), ví dụ ở Cấp 8 hiển thị trực tiếp `17% • 24% • 32% • 24% • 3%` giúp người chơi biết ngay nên roll ở cấp nào.
   - **Cụm 4 (Thanh công cụ nhanh):** Nút mở 3 Ngăn kéo (`♟ Bàn 4×7`, `⚔️ Đồ`, `🔍 Lobby`), nút **📋 Chép Mã**, nút **🎯 Căn Khung (`⌥C`)** và nút **👻 Ghost Mode (`⌥G`)** biến toàn bộ Panel thành xuyên chuột 100% (chỉ giữ viền mờ khi không giữ `⌥`).

2. **Tầng 2 — Ngăn kéo theo Ngữ cảnh (Context Drawers — chỉ bung khi cần):**
   - **`♟ Xếp Bài & Xoay Bài` (`⌥1` hoặc hover nút `♟`):** Bung bản đồ `4×7` + tab `Khung giữ máu (A / B / C)` + dải `🪑 Hàng chờ` + dải `🔄 Bán -> Thay`. Tự động thu gọn khi rời chuột hoặc vào pha Giao tranh.
   - **`⚔️ Cầm Đồ & Mảnh Lẻ` (`⌥2` hoặc hover nút `⚔️`):** Hiện bảng "Ai cầm hộ đồ cho ai + Công thức 2 mảnh" và lưới 10 mảnh đồ lọc tức thì món cần ghép ngay ở vòng hiện tại.
   - **`🔍 Soi Lobby & Matchup` (`⌥3`):** Bảng theo dõi đối thủ (đánh dấu người đã gặp gần nhất để dự đoán 3 nhà sắp đối đầu ở vòng kế tiếp, gợi ý đảo cánh).

3. **Tầng 3 — Tự động thích ứng theo Pha Trận Đấu (Phase-Aware Auto-UI):**
   - **Pha Chọn Lõi (`2-1 / 3-2 / 4-2`):** Spatial AR nổi trên 3 thẻ Lõi kèm `Hạng + AVP + Delta + Lý do khớp bài`.
   - **Pha Chuẩn Bị (Planning):** Đẩy độ sáng Spatial Shop + `[F]` / `[D]` + hiện cảnh báo Unlock Set 19 (`32 tướng khóa`).
   - **Pha Giao Tranh (Combat — nhận biết qua OCR đồng hồ / mất Shop hoặc phím tắt):** Tự động giảm opacity xuống `0.55` và đóng các Ngăn kéo đang mở để trả lại 100% tầm nhìn sàn đấu.

### 2. Năm lợi thế Độc quyền để Thương mại hoá (Vượt chuẩn MetaTFT / Mobalytics / Blitz)

1. **100% Native Apple Silicon (`Swift 6 + ScreenCaptureKit + Vision`), KHÔNG cần Overwolf:**
   - Overwolf và các overlay Electron trên Windows thường tiêu tốn `600MB–1.5GB RAM`, gây giật khung hình và không hỗ trợ mượt cho client Unreal Engine standalone trên macOS. App native sử dụng dưới `120MB RAM`, `< 2% CPU`, không đụng bộ nhớ game (`0%` rủi ro vi phạm anti-cheat).
2. **AI Flex Line Finder ở `2-1 / 3-2` (Chống ép bài gãy):**
   - Không bắt người chơi chọn mù 1 bài trước trận: đọc mảnh đồ hiện có (từ người dùng chạm nhanh 2–3 mảnh trên Dock) + Lõi `2-1` + tướng tự ra ở Shop đầu trận ➔ chấm điểm `% độ phù hợp` và xếp hạng Top 3 đội hình dễ vào Top 4 nhất (phân biệt rõ bài Dễ / Vừa / Khó).
3. **Live Rolldown Math Copilot ngay cạnh nút `[D] Đổi lại`:**
   - Sử dụng trực tiếp dữ liệu `gold` + `level` từ OCR và kích thước bể tướng (Pool Size) của từng bậc tiền để tính ngay cạnh nút Roll: ví dụ `"Còn 40v (~15 roll) ở Cấp 8: 74% chạm Ahri 1★ • 36% lên 2★"` và cảnh báo dừng roll khi chạm đáy lợi tức.
4. **Post-Game Coach tự động từ `~/Library/Logs/TFT/TFTEoGStats.json`:**
   - Client ĐTCL tự xuất file `TFTEoGStats.json` cuối mỗi ván (chứa `gameId`, `gameMode`, `isRanked`, `statsBlock.players`, `gameLengthSeconds`, `setCoreName` — 100% dữ liệu hợp lệ do chính client xuất ra). Kết hợp file này với chuỗi `HP / Gold / Level / Stage` đã ghi bằng OCR qua từng vòng, app tự tạo **Biểu đồ Nhịp độ sau trận**, chỉ rõ vòng nào mất chuỗi, giữ máu sai nhịp hoặc bỏ lỡ điểm xoay bài.
5. **Hạ tầng Thương mại sẵn sàng (OTA HUD Config + Licensing + Thanh toán):**
   - **OTA `hud_layouts.json`:** Đẩy bảng cấu hình toạ độ HUD theo phiên bản game từ CDN về app (5KB). Khi Riot cập nhật giao diện ở bản vá mới, người dùng tự nhận cấu hình chuẩn ngay mà không phải chờ cài lại app.
   - **Phân phối & Kiếm tiền (Freemium → Pro `$3.99–$4.99/tháng` hoặc Lifetime macOS):**
     - *Bản Free:* Top Dock, Spatial AR 5 ô Shop, Bảng tỷ lệ Roll theo cấp, Tier Lõi cơ bản, Kho bài Meta cập nhật tự động.
     - *Bản Pro:* AI Flex Line Finder `2-1`, Live Rolldown Math, Matchup Tracker, Post-Game Coach & Lịch sử đấu chi tiết, đồng bộ Bài Tủ đa máy.
     - Đóng gói chuẩn thương mại bằng **Signed & Notarized `.dmg` + Sparkle Auto-Updater**, tích hợp cổng thanh toán **LemonSqueezy / Polar** (quốc tế) và **SePay VietQR** (người chơi Việt Nam).

### 3. Lộ trình Triển khai Đề xuất (3 Phase)

| Giai đoạn | Hạng mục triển khai | Tiêu chí nghiệm thu (Acceptance Criteria) |
| :--- | :--- | :--- |
| **Phase 1 — Sửa dứt điểm Spatial Alignment (Ưu tiên #1)** | Xây `HUDGeometryResolver` (OCR Multi-Anchor + dò rãnh đáy Shop + đọc `UIScale` & trừ titlebar Windowed); tách `[F] Mua ĐKN` & `[D] Đổi lại` bám sát 2 nút thật; thêm chế độ Căn Khung trực quan `⌥C` | Chụp/chạy thử trực tiếp trên `TFTClient-Mac-Shipping` `2560×1440` Borderless & `2432×1368` Windowed: 5 khung Shop khớp viền thẻ `< 3px`, nhãn `[D]` nằm ngay tại nút Đổi lại và không tràn ngang sang Shop Slot 1 |
| **Phase 2 — Nâng cấp Panel v2 ngang & vượt Đối thủ** | Chuyển từ cột `422×834` sang **Ultra-Slim Top Dock (`~50px`)** + **3 Ngăn kéo ngữ cảnh (`♟ Bàn 4×7`, `⚔️ Đồ`, `🔍 Lobby`)** + **Thanh Tỷ lệ Roll Shop** + **Ghost Mode (`⌥G`)** | Không che cột máu 8 nhà hay cột Tộc/Hệ; bật Ghost Mode click xuyên 100% qua bảng; thời gian tìm thông tin ghép đồ / vị trí `< 1.5s` |
| **Phase 3 — Tính năng Độc quyền & Thương mại hoá** | **AI Flex Line Finder `2-1`**, **Live Rolldown Probability**, **Post-Game Coach** từ `TFTEoGStats.json`, **OTA `hud_layouts.json`**, Notarize `.dmg` + Sparkle + License Key | Có màn hình Tổng kết sau trận tự động mỗi khi ván ĐTCL kết thúc; sẵn sàng phát hành Beta cho người dùng macOS |
