# Nghiên Cứu Chuyên Sâu Đối Thủ ĐTCL & Lộ Trình Nâng Cấp TFTOverlay (`v3.5` → `v4.0`)

> **Mục tiêu tài liệu:** Đối chiếu toàn diện `TFTOverlay v3.4.0` với 8 nền tảng dẫn đầu thị trường (*MetaTFT*, *Tactics.tools*, *TFTAcademy*, *TFTFlow*, *Mobalytics*, *Blitz.gg*, *HexKey Desktop*, *TFTSense*) dựa trên nguồn tài liệu chính thức của từng đối thủ, kiểm toán trực tiếp từng điểm nối trong mã nguồn hiện tại, và đề xuất lộ trình nâng cấp theo 3 giai đoạn nhằm giữ vững lợi thế **thuần Apple Silicon 0ms Blur** đồng thời bứt phá về **độ thông minh chiến thuật** và **tốc độ thao tác trong trận**.

---

## 1. Toàn Cảnh 8 Đối Thủ ĐTCL (2025–2026) & Lợi Thế Độc Quyền Trên macOS

| Nền tảng | Công nghệ / Hệ điều hành | Điểm mạnh cốt lõi ("vũ khí" giữ chân user) | Điểm mù / Lỗ hổng đối với người chơi macOS & Việt Nam |
| :--- | :--- | :--- | :--- |
| **MetaTFT** ([metatft.com](https://metatft.com)) | Web + Windows Desktop (Overwolf DirectX/Vulkan) | Kho stat lớn nhất (~1.5M+ trận/patch); **Comp Tracker** tự tick tướng vừa mua; **Lobby Scouting & Matchmaking Pool**; **Winout / Win Chance Estimator**; **Early Game Transition Comps**; **Data Explorer**. | **0% hỗ trợ overlay trên macOS** (Overwolf chỉ chạy Windows). Stat thô dễ dính bẫy chọn mẫu (đẩy Ấn/Ánh Sáng/sai cấp Reroll lên đầu). Không có tiếng Việt tự nhiên cho giáo án macro. |
| **Tactics.tools** ([tactics.tools](https://tactics.tools)) | Web Analytics chuyên sâu | Chuẩn vàng về **Conditional Stats Explorer** và **Delta (`Δ`) Placement** (tách riêng giá trị thực của trang bị/lõi trên *từng* tướng thay vì AVP thô bị sai lệch sống sót); **Player Profile** soi chuỗi 20/50/100 trận để tìm điểm rò rỉ kỹ năng. | Chỉ có Web — quá nhiều bảng số, khó tra trong 20 giây chuẩn bị vòng đấu; hoàn toàn không có overlay macOS hay Spatial AR. |
| **TFTAcademy** ([tftacademy.com](https://tftacademy.com)) | Web Editorial (Dishsoap & Frodan) | Đọc meta chuẩn Thách Đấu theo từng patch; **Study Hall** phân tích macro/điều kiện chốt bài; phân loại riêng Đồ Ghép / **Tạo Tác Ornn** / **Đồ Hỗ Trợ** / **Ánh Sáng**; bảng tỉ lệ Shop & Bể Tướng. | Thiếu đồng bộ real-time vào client macOS; nhiều phần Study Hall chuyên sâu nằm sau paywall Academy+. |
| **TFTFlow** ([tftflow.com](https://tftflow.com)) | Web Strategy Flowcharts (GM Blue) | **Condition & Component Flowchart** trực quan: chọn mảnh đồ rơi vòng quái 1-2/1-3/1-4 hoặc tướng mở bài 2★ → rẽ nhánh sang **2–3 bài đích dùng chung khung đồ** để không bị kẹt khi bị tranh. | Đứng riêng lẻ ngoài game (Patreon gated), không tự đọc mảnh đồ/tướng từ màn hình game. |
| **Mobalytics TFT** ([mobalytics.gg/tft](https://mobalytics.gg/tft)) | Web + Windows Desktop | Giao diện obsidian sạch nhất phân khúc; nút **"1-Click Push to Desktop App"** đẩy đội hình từ Web Team Builder vào overlay ngay lập tức; bảng công thức đồ & hệ thống chấm điểm đa trục **GPI**. | App desktop phụ thuộc Windows/Overwolf; không có AR đọc Shop/Lõi bằng Computer Vision trên macOS. |
| **Blitz.gg** ([blitz.gg/tft](https://blitz.gg/tft)) & **LoLCHESS.GG** ([lolchess.gg](https://lolchess.gg)) | Desktop / Web (DAK.GG) | Ma trận công thức đồ `10×10`, Team Planner chia sẻ mã nhanh, có phiên bản Mac tối giản (Blitz) và Synergy Builder (LoLCHESS). | Blitz Mac chạy nền nặng (Electron), hay lag khi giao tranh trên Apple Silicon và không có lớp phủ Spatial AR đọc chữ tiếng Việt ĐTCL Set 19. |
| **HexKey Desktop** ([hexkey.app](https://hexkey.app)) | **Native macOS** (Rust/Tauri, Apple Silicon + Intel) | **Đối thủ trực diện trên Mac**: Miễn phí 100%; **Thanh lệnh Command Palette (`Cmd/Ctrl + K` / `@`) kiểu Raycast** tra tướng/đồ/bể tướng cực nhanh; thông báo âm thanh **Match Found**; tự quay & xem lại trận local. | **Không có Computer Vision (`ScreenCaptureKit`)** — không tự đọc Vòng/Cấp/Vàng/Shop/Lõi, không vẽ Spatial AR lên ô Shop hay 3 thẻ Lõi, cũng không có Web Portal đồng bộ Team Builder. |
| **TFTSense** ([tftsense.gg](https://tftsense.gg)) | Windows-only Computer Vision (`$3/tháng` hoặc `$17` trọn đời) | Đọc màn hình bằng Computer Vision (không chọc bộ nhớ game), dán nhãn trực tiếp **`BUY` / `CONSIDER` / `SKIP`** lên từng ô Shop, gợi ý đồ nên **Slam ngay vs Chờ** và bong bóng xếp hex trực tiếp trên bàn. | **Chỉ hỗ trợ Windows + card Intel/Nvidia** (0% macOS, 0% AMD); không có hệ sinh thái Web tra cứu hay giáo án Cao Thủ tiếng Việt. |

### Tuân thủ Chính sách Riot Games (Third-Party Policy)
Theo chính sách nhà phát triển của Riot Games ([Riot Developer Policies](https://developer.riotgames.com)):
- **Cấm tuyệt đối:** Chọc đọc bộ nhớ client trực tiếp (*memory reading/injection*), hoặc kéo dữ liệu tỉ lệ thắng động của **Lõi Nâng Cấp (Augment Stats)** theo thời gian thực để "chỉ tay bấm hộ".
- **Cho phép & Khuyến khích:** Overlay đọc hiển thị bề mặt hợp lệ, Team Planner, thống kê tổng hợp/giáo án tĩnh ngoài trận, công cụ tính toán xác suất toán học (*Hypergeometric Pool Odds*), và phân tích file hậu kiểm **`TFTEoGStats.json`**.
- **Vị thế độc quyền của `TFTOverlay`:** Là sản phẩm duy nhất kết hợp **Apple `ScreenCaptureKit` 0-Blit CV (`<0.05ms` skip) + 0ms Matte Compositing + Spatial AR Shop/Lõi + Web Portal SQLite + Giáo án Cao Thủ Việt hóa**.

---

## 2. Kiểm Toán Mã Nguồn `TFTOverlay v3.4.0`: 8 Lỗ Hổng Thực Chiến So Với Đối Thủ

Qua đối chiếu trực tiếp mã nguồn `v3.4.0` với các tính năng mạnh nhất của 8 đối thủ, dưới đây là **8 lỗ hổng có bằng chứng dòng code cụ thể** và giải pháp nâng cấp tương ứng:

### Lỗ hổng 1 — Đứt gãy luồng "1-Chạm Web ↔ App Mac" (`tftoverlay://` Deep Link & Cloud Sync)
- **Thực trạng mã nguồn:**
  - Trang Web đã quảng bá *"đồng bộ 1 chạm từ Web vào App Mac"* tại [index.html](file:///Users/doantran/dev/personal/tft-mac-overlay/web/public/index.html#L183-L185) và lưu bài tự tạo lên SQLite Cloud qua `/api/user-comps` tại [index.mjs](file:///Users/doantran/dev/personal/tft-mac-overlay/web/server/index.mjs#L174-L257).
  - Tuy nhiên [build_app.sh](file:///Users/doantran/dev/personal/tft-mac-overlay/build_app.sh#L19-L52) chưa đăng ký `CFBundleURLTypes` (`tftoverlay://`), [TFTOverlayMain.swift](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTOverlayApp/TFTOverlayMain.swift#L1-L40) chưa xử lý `application(_:open:)`, và [OverlayStateStore.swift](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTOverlayApp/OverlayStateStore.swift#L54-L60) chưa kéo `/api/user-comps`.
- **Học từ đối thủ (*Mobalytics Desktop Sync*):** Bấm nút **"Đẩy vào Overlay Mac"** trên Web Comp Card, Giáo Án, hoặc Team Builder 4×7 phải mở/gọi thẳng `TFTOverlay.app` qua `tftoverlay://pin?comp=...` hoặc `tftoverlay://import?payload=...` để ghim bài ngay vào trận chỉ sau 1 click — **không cần copy-paste thủ công**.

### Lỗ hổng 2 — Thiếu Thanh Tra Cứu Tức Thì Trong Trận `⌥K` Kiểu Raycast/HexKey & Mất Bảng Nổ Hũ trên App
- **Thực trạng mã nguồn:**
  - Phím tắt hiện tại trong [GlobalHotKeyManager.swift](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTOverlayApp/GlobalHotKeyManager.swift#L71-L90) mới có `⌥T` (thu gọn), `⌥S` (quét), `⌥M` (MetaHub), `⌥G` (Ghost), `⌥C` (căn khung).
  - Bảng **Nổ Hũ Set 19 (`True Damage Bling`, `8-Bit Highscore`, `Heartsteel Cashout`, `Tiệc Cua`)** và dữ liệu **Tạo Tác Ornn chi tiết** đang nằm riêng ở Web tại [set19Extras.mjs](file:///Users/doantran/dev/personal/tft-mac-overlay/web/server/set19Extras.mjs#L5-L85) — người chơi đang trong trận muốn xem mốc nổ hũ 130 vs 250 Tim hay điều kiện mở Vladimir/Baron phải Alt-Tab ra trình duyệt!
- **Học từ đối thủ (*HexKey Desktop*):** Bổ sung **In-Game Command Bar (`⌥K`)** siêu gọn (Spotlight style): gõ `no hu`, `tim`, `baron`, `ornn`, `ahri`, `dao` trong `< 1.5 giây` → hiện tức thì công thức, mẹo Mở Khóa, mốc Cashout, tạo tác Ornn chuẩn, hoặc bấm `Enter` để đổi sang giáo án đó ngay lập tức. Toàn bộ bảng `CASHOUT_TABLES` cần đưa vào `TFTDomain` để hoạt động 100% offline.

### Lỗ hổng 3 — Bỏ Phí Chỉ Số `Delta (Δ)` & Bộ 3 Đồ Chuẩn (`Item Trios`) Dù API Đã Tải Về
- **Thực trạng mã nguồn:**
  - Trong [LiveMetaSyncService.swift](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTDomain/LiveMetaSyncService.swift#L28-L32) & [L115-L119](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTDomain/LiveMetaSyncService.swift#L115-L119), app đã gọi cả `unit_items_processed` và `comp_builds`, nhưng chỉ trích đúng mảng tên `[String]` (`bestItemsVI`), **vứt bỏ toàn bộ chỉ số `Delta (Δ)` trên từng tướng, tỉ lệ chọn và bộ 3 trang bị phối hợp (`comp_builds` trios)**.
  - Tương tự trong [Models.swift](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTDomain/Models.swift#L161-L167), `ItemRecord` chỉ có `avgPlacement` thô toàn cục (dễ dính *survivorship bias* khi đồ late/Ấn có AVP đẹp ảo).
- **Học từ đối thủ (*Tactics.tools Explorer & MetaTFT Item Stats*):** Lưu trực tiếp **`ItemUnitDelta`** (ví dụ: *Ahri + Găng Bảo Thạch: AVP 4.10 | Δ -0.28*), phân tách **Đồ Slam Giữ Máu Stage 2** vs **Đồ Cap Late**, và thêm **Drawer Conditional Explorer** trên Web + `MetaHub` (bấm 1 Tướng + 1 Đồ/Lõi để xem ngay mức tăng/giảm hạng thật).

### Lỗ hổng 4 — Mục "Đầu Trận (`Openers`)" Đang Tĩnh, Thiếu Cây Rẽ Nhánh Theo Mảnh Đồ (*TFTFlow*)
- **Thực trạng mã nguồn:**
  - Hàm `buildEarlyOpeners` trong [set19Extras.mjs](file:///Users/doantran/dev/personal/tft-mac-overlay/web/server/set19Extras.mjs#L87-L170) đang cắt cơ học `step0/step1` của 9 comp đầu tiên và mỗi opener chỉ gắn 1 `pivotComps` đơn lẻ.
  - Ở phía app, [FlexLineFinder.swift](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTDomain/FlexLineFinder.swift#L28-L35) tính được phân hoạch mảnh đồ không trùng, nhưng chưa trình bày thành **Cây quyết định Stage 2-1 → Stage 3 → 2–3 hướng xoay ở 4-2**.
- **Học từ đối thủ (*TFTFlow & TFTAcademy*):** Nâng cấp mục **Đầu Trận** thành **Sơ Đồ Quyết Định Tương Tác (`Component + Opener Flowchart`)**: người chơi chọn 2–3 mảnh đồ rơi sau vòng quái (ví dụ `Cung + Kiếm + Giáp`) → hiển thị 1 bàn giữ máu Cấp 4–5 + người cầm đồ tạm (`Caitlyn / Tristana`) → rẽ ra **3 hướng xoay bài ở Cấp 8** (*Vayne Mẹo Vặt*, *Jhin Cổ Điển*, *Yasuo 8-Bit*) dùng chung chính những món vừa slam!

### Lỗ hổng 5 — Thuật Toán Soi Lobby Chưa Theo Đúng Luật Riot & Tham Số `contestedCompIds` Bị Bỏ Không
- **Thực trạng mã nguồn (2 điểm nghẽn rõ ràng):**
  1. Trong [PostGameAnalyzer.swift](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTDomain/PostGameAnalyzer.swift#L162-L173), `OpponentScoutEntry.nextLikelyOpponentIds` đang cắt cứng `.prefix(3)` bất kể còn mấy nhà sống. Thực tế luật matchmaking của Riot thu hẹp cửa sổ loại trừ theo số người chơi còn sống (`8 sống → loại 4 nhà gần nhất = 3 khả dĩ`, `7 sống → loại 3 = 3`, `6 sống → loại 2 = 3`, `5 sống → loại 2 = 2`, `4 sống → vòng tròn 3 nhà còn lại`, và **Reset Pool** khi rớt xuống mốc 4 / 3 / 2 người).
  2. Trong [FlexLineFinder.swift](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTDomain/FlexLineFinder.swift#L34), tham số `contestedCompIds: Set<String> = []` đã được viết sẵn logic trừ điểm tranh bài (`score -= 14.0`), **nhưng ở [OverlayRootView.swift](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTOverlayApp/OverlayRootView.swift#L1448-L1454) lại gọi `FlexLineFinder.rankComps(...)` mà không truyền `contestedCompIds`!**
- **Học từ đối thủ (*MetaTFT Lobby Tracker*):** Sửa chuẩn thuật toán cửa sổ loại trừ động của Riot + nút *"Reset Pool (vừa có nhà chết)"*, cho phép đánh dấu nhanh bài của từng đối thủ trong tab Soi Lobby (1 chạm chọn *Jhin / Ahri / Kobuko...*), từ đó tự động:
  - Truyền `contestedCompIds` vào `FlexLineFinder` (tự hạ hạng bài đang có 2+ nhà tranh);
  - Tự cộng vào `contestedCarryCopies` trong [RolldownPoolCalculatorView](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTOverlayApp/OverlayRootView.swift#L1301-L1395) và [ShopOddsAndMath.swift](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTDomain/ShopOddsAndMath.swift#L78-L103).

### Lỗ hổng 6 — Web Server Cloud Chưa Tự Đồng Bộ Meta Khi Riot Ra B-Patch
- **Thực trạng mã nguồn:**
  - App macOS có [LiveMetaSyncService.swift](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTDomain/LiveMetaSyncService.swift#L5-L35) tự crawl MetaTFT mỗi 2 giờ, nhưng server Web Coolify ([metaService.mjs](file:///Users/doantran/dev/personal/tft-mac-overlay/web/server/metaService.mjs#L46-L50)) chỉ đọc tĩnh file `seed_snapshot.json` đóng gói lúc build Docker! Nếu Riot ra B-patch cân bằng giữa tuần, Web sẽ bị trễ stat cho tới khi deploy lại container.
- **Giải pháp:** Bổ sung background sync worker ngay trong `web/server/` cập nhật bảng `meta_comps_cache`, `meta_units_cache`, `meta_items_cache`, `meta_augments_cache` trong `/data/tft_cloud.sqlite` mỗi 2 giờ (vẫn giữ bảng `curated_playbooks` bất biến do bạn kiểm duyệt, fallback về `seed_snapshot.json` nếu mất mạng).

### Lỗ hổng 7 — Thiếu Nút Lật Gương Bàn Cờ 1-Chạm (`⇄ Mirror Left ↔ Right`) Khi Soi Đối Thủ
- **Thực trạng mã nguồn:**
  - Cả [Board4x7SectionView](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTOverlayApp/OverlayRootView.swift#L1641-L1738) trên macOS Overlay lẫn Web Comp Guide/Team Builder hiện đều vẽ cố định một hướng (`col = 0..6`).
  - Trong thực chiến Stage 4–6 (đặc biệt gặp *Smeech*, sát thủ, hoặc kỹ năng bắn góc), người chơi liên tục phải lật toàn bộ đội hình từ góc Phải sang góc Trái trong 3 giây cuối trước giao tranh.
- **Học từ đối thủ (*TFTAcademy & MetaTFT*):** Thêm nút **`⇄ Lật gương`** ngay trên header `Bàn 4×7` (phép biến đổi `col → 6 - col`) ở cả Overlay macOS và Web Team Builder/Guide, kèm tab **Biến thế xếp né** (*Chuẩn / Né góc / Mở Khóa*).

### Lỗ hổng 8 — Hậu Kiểm `TFTEoGStats.json` Đang Bỏ Phí 7 Nhà Còn Lại & Chưa Có Hồ Sơ Phong Độ 20 Trận
- **Thực trạng mã nguồn:**
  - [PostGameAnalyzer.swift](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTDomain/PostGameAnalyzer.swift#L186-L200) đọc mảng `players` từ file `TFTEoGStats.json` của client Riot, vốn chứa **đầy đủ đội hình, cấp sao, trang bị và thứ hạng của cả 8 người chơi trong phòng**, nhưng hiện chỉ lọc lấy mình người chơi chính!
  - Đồng thời dữ liệu phân tích GPI [renderGPIView](file:///Users/doantran/dev/personal/tft-mac-overlay/web/public/app.js#L2231-L2280) trên Web đang dùng preset minh họa chứ chưa kéo chuỗi lịch sử 20 trận thực tế từ SQLite.
- **Học từ đối thủ (*Tactics.tools Player Stats & HexKey Match Review*):**
  - Phân tích cả 7 nhà còn lại để chẩn đoán tự động: *"Bạn Top 6 trận Jhin do phòng có 2 nhà cùng giữ tổng cộng 7 bản sao Jhin"* hoặc *"Top 1 lobby roll sớm Cấp 7 để chốt nhịp"*.
  - Tổng hợp lịch sử trong [TFTLocalDatabase.swift](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTDomain/TFTLocalDatabase.swift#L10-L130) thành **Hồ Sơ 20 Trận** (AVP, Top 4%, Winrate theo Lối chơi Fast 8 vs Reroll, Lỗi kinh tế lặp lại) và tùy chọn đồng bộ lên tab **GPI 5 Trục** trên Web; kèm tùy chọn **Thông báo Vào Trận (`Match Found`)** khi phát hiện chuyển sang Stage `1-1`/`1-2`.

---

## 3. Ma Trận Ưu Tiên & Lộ Trình Nâng Cấp 3 Giai Đoạn

| Giai đoạn | Hạng mục nâng cấp | Tác động UX / Giữ chân | Độ khó kỹ thuật | Rủi ro giật/lag FPS game |
| :--- | :--- | :---: | :---: | :--- |
| **GĐ 1 (`v3.5`)** | 1. `tftoverlay://` 1-Chạm Web ↔ App + Sync Bài Tự Tạo | Rất cao (Liên thông Web–App) | Thấp–TB | **0%** (Event-driven URL/HTTP) |
| **GĐ 1 (`v3.5`)** | 2. Thanh lệnh nhanh `⌥K` + Bảng Nổ Hũ / Tạo Tác Ornn offline | Cực cao (Cạnh tranh trực diện HexKey) | TB | **0%** (Chỉ mở khi bấm phím) |
| **GĐ 1 (`v3.5`)** | 3. Nút `⇄ Lật gương 4×7` + Sửa luật Lobby Riot → Tranh bài | Cao (Thực chiến mỗi round) | Thấp | **0%** (Pure UI + O(7) logic) |
| **GĐ 1 (`v3.5`)** | 4. Auto Live Meta Sync trên Web Server Coolify (WAL SQLite) | Cao (Không lỗi thời khi B-patch) | Thấp | **0%** (Chạy trên cloud server) |
| **GĐ 2 (`v3.6`)** | 5. Chỉ số `Delta (Δ)` Tướng×Đồ + Bộ 3 Đồ Trios + Explorer | Rất cao (Chuẩn Tactics.tools) | TB | **0%** (Cache tĩnh lúc sync) |
| **GĐ 2 (`v3.6`)** | 6. Sơ đồ quyết định `TFTFlow` (Mảnh đồ → Đa hướng xoay bài) | Cao (Giúp người mới + Flex) | TB | **0%** (Dựng lúc sync/render) |
| **GĐ 3 (`v4.0`)** | 7. Soi cả 8 nhà từ `TFTEoGStats.json` + Hồ sơ 20 trận Web GPI | Cao (Giữ chân dài hạn) | TB–Cao | **0%** (Chạy sau khi hết trận) |
| **GĐ 3 (`v4.0`)** | 8. Cảnh báo Vào Trận (`Match Found`) + Nhận diện hàng đồ CV | TB–Cao | Cao | Cần test kỹ ngưỡng `SCStream` |

---

## 4. Kiến Trúc Kết Hợp Đề Xuất (`v3.5+`)

```mermaid
flowchart LR
    Web["Web Portal (Coolify WAL SQLite)\nAuto-Sync Meta 2h + Delta Stats + TFTFlow"] -->|"1-Chạm Deep Link\ntftoverlay://pin / import"| MacDelegate["TFTOverlayMain\n(CFBundleURLTypes)"]
    Web <-->|"Sync /api/user-comps & GPI"| Store["OverlayStateStore\n(tft_local.sqlite WAL)"]
    MacDelegate --> Store
    HotKey["GlobalHotKeyManager\n⌥K Command Palette / ⌥C / ⌥G"] --> CmdBar["In-Game Quick Search\nTướng · Đồ · Nổ Hũ · Ornn · Mở Khóa"]
    Lobby["Lobby Tracker\n(Luật loại trừ Riot + Tag bài địch)"] -->|"contestedCompIds +\ncontestedCarryCopies"| Math["FlexLineFinder +\nShopOddsAndMath"]
    EoG["TFTEoGStats.json\n(Cả 8 người chơi)"] --> Forensics["PostGameAnalyzer\nBắt bệnh Tranh Bài & Hồ sơ 20 trận"]
    CmdBar --> Store
    Math --> Store
    Forensics --> Store
```

---

## 5. Nguyên Tắc Bất Biến Khi Nâng Cấp (Bảo Toàn Tối Ưu `v3.4.0`)

1. **Giữ 0ms Compositor Blur & Direct-to-Display:** Không thêm hiệu ứng `NSVisualEffectView` hay blur thời gian thực vào bất kỳ cửa sổ/thanh lệnh mới nào; thanh `⌥K` dùng matte obsidian `#12121f` thuần, chỉ gắn vào màn hình khi người dùng kích hoạt.
2. **Giữ Zero-Blit `SCStream` 1 FPS:** Không chạy model Computer Vision nặng vào luồng quét `CVPixelBuffer`; mọi logic nặng như *Tactics.tools Delta*, *TFTFlow tree*, *8-Player EoG Forensics* chạy lúc sync metadata (2 giờ/lần) hoặc sau trận đấu.
3. **Sạch Phím Rối (`Zero Hotkey Clutter`):** Giữ nguyên quy tắc không chèn chữ `[F]`, `[D]`, `"Bấm F"`, `"Bấm D"` trong UI Web hay Overlay.
4. **An Toàn Game Trực Tiếp:** Không chọc bộ nhớ Riot, chỉ đọc ảnh màn hình `ScreenCaptureKit` và file `TFTEoGStats.json` công khai của client.
