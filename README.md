# TFTOverlay & Meta Portal v5.4 cho macOS (Spatial AR + Hybrid TFTAcademy & MetaTFT + Soi Lobby Tự Động)

Ứng dụng Overlay gốc cho macOS (**Apple Silicon / Swift 6 + AppKit `NSPanel` + `ScreenCaptureKit` + Apple `Vision` OCR**) kết hợp **Cổng Web Tra Cứu Người Chơi & Đồng Bộ SQLite** hỗ trợ Đấu Trường Chân Lý (Teamfight Tactics · Mùa 19) theo thời gian thực — không can thiệp bộ nhớ game, xuyên chuột 100%, tự bắt khung HUD trên client Unreal Engine (`TFTClient-Mac-Shipping`), tự nhận diện 7 đối thủ đầu trận từ `TFT.log` và cập nhật dữ liệu Meta.

> **Bắt đầu nhanh cho người chơi mới:**
> - **Cổng Web & Tải App `.zip`:** [http://tftoverlay.189.31.41.118.sslip.io](http://tftoverlay.189.31.41.118.sslip.io)
> - **Cẩm nang sử dụng từ A–Z (Cài 2 phút & Quy trình 5 bước):** [docs/USER_GUIDE_QUICKSTART.md](docs/USER_GUIDE_QUICKSTART.md)
> - **Bản phát hành macOS mới nhất:** [GitHub Releases v5.0.0](https://github.com/Gressi-177/tft-mac-overlay/releases/tag/v5.0.0)

---

## Giao diện thực tế

### 1. Spatial AR Tự Bắt Khung Cửa Hàng, Nút Lên Cấp / Đổi Bài & Thẻ Lõi (`SpatialOverlayWindow`)
![Spatial AR Augments & Shop](docs/screenshots/spatial_augments.png)

![Spatial AR Late Game Shop](docs/screenshots/spatial_shop.png)

### 2. Ultra-Slim Top Dock (`0%` Che Màn Hình) + Meta Hub SQLite & Giáo Án Cao Thủ
| Top Dock + Ngăn kéo Bàn 4×7 (`⌥T`) | Meta Hub, Flex 2-1 & Phân tích sau trận (`⌥M`) |
| :---: | :---: |
| <img src="docs/screenshots/gps_panel.png" width="440" /> | <img src="docs/screenshots/meta_hub.png" width="480" /> |

---

## Tính năng cốt lõi (v5.0.0)

1. **Spatial AR Tự Bắt Khung 3 Lớp (`HUDGeometryResolver` + `ShopGridPixelDetector` + `⌥C`):**
   - **Tự động khóa biên Cửa hàng & 2 nút Mua ĐKN / Đổi lại:** Kết hợp OCR đa điểm, hồi quy tuyến tính từ tên tướng và phân tích rãnh tối đáy Cửa hàng (`< 1ms`), tự đọc `UIScale` trong `GameUserSettings.ini`, bù thanh tiêu đề Windowed và chụp `2x` trên màn Retina.
   - **Tách riêng khung nút Mua ĐKN & Đổi lại:** Hiển thị gọn xác suất Rolldown (`% 1★ / 2★`) ngay cạnh nút mà không tràn sang ô Cửa hàng.
   - **Đè thẳng lên 5 ô Cửa hàng & 3 thẻ Lõi:** Gắn nhãn vai trò (`Chủ lực`, `Cầm hộ`, `Vào sân`, `Hàng chờ`), 3 icon trang bị chuẩn, số bản sao còn cần và đánh giá Lõi (`Khuyên chọn · Hạng S/A` / `Bẫy lõi · Né ngay`).
   - **Chế độ Căn Khung Trực Quan (`⌥ + C`):** Kéo tinh chỉnh 5 ô Cửa hàng, 3 thẻ Lõi và lưu vĩnh viễn theo từng độ phân giải màn hình.

2. **Thanh Tra Nhanh Trong Trận (`⌥ + K`) & Đồng Bộ Web 1 Chạm (`tftoverlay://`):**
   - **Thanh tìm kiếm nổi `QuickCommandPaletteWindow`:** Hỗ trợ gõ tiếng Việt không dấu để tra bảng **Nổ Hũ** (*Heartsteel, True Damage Bling, 8-Bit, Hyperpop, Twisted Fate, Tiệc Cua*), **Đồ Tạo Tác Ornn**, **Mở khóa tướng ẩn**, **25 Kỳ ngộ**, **Soi Δ trang bị** và **Đội hình**; nhấn `Enter` để ghim bài & tự chép mã Đội Hình Dự Kiến (`02...TFTSet19`).
   - **Deep-link `tftoverlay://`:** Bấm **"Đẩy sang App Mac"** từ Cổng Web (ở trang Đội Hình, Giáo Án hoặc Team Builder `4×7`) để ghim bài tức thì vào Overlay trên macOS.
   - **Mở rộng Bàn `4×7` với nút `⇄ Lật bên`:** Lật đối xứng đội hình trái ↔ phải chỉ với 1 chạm để né Sát thủ / Smeech / Phong Kiếm ngay trước giao tranh.

3. **Ultra-Slim Top Dock (`0%` che HUD), Soi Lobby & Chấm Điểm Sau Trận GPI:**
   - **7 Giáo Án Cao Thủ (`Curated Playbooks`) trong SQLite:** Chi tiết kịch bản Stage 2–4, bẫy cần tránh và mẹo mở khóa tướng ẩn (*Vladimir, Alune, Thresh, Seraphine Indie, Baron Nashor 2 ô...*).
   - **Xoay Pro (`Gợi bài 2-1` · `Tỉ lệ Roll & Bể` · `Soi Lobby`):** Lọc nhánh **TFTFlow** theo mảnh trang bị & đồ ghép sớm giữ máu; trừ số bản sao đối thủ đang ôm trong **Toán Bể Tướng**; đánh dấu `"Vừa gặp"` để thu hẹp 2–3 nhà sắp đụng độ theo luật ghép cặp của Riot.
   - **Phân tích sau trận 8 nhà & Hồ sơ GPI 5 trục:** Tự đọc `~/Library/Logs/TFT/TFTEoGStats.json`, phát hiện cả 8 người chơi trong sảnh có ai tranh trùng chủ lực, theo dõi 20 trận gần nhất và bấm **`Mở trên Web GPI`** để lưu báo cáo trực tuyến.

4. **Tra Cứu Người Chơi, BXH Thách Đấu & Tự Động Soi 7 Đối Thủ Từ `TFT.log` (`v5.0`):**
   - **Tra cứu mọi Riot ID (`Tên#TAG` — `VN2`, `KR`, `TW2`, `SG2`, `NA1`, `EUW1`...):** Xem Bậc Rank, LP, Tỉ lệ Top 4/Thắng, biểu đồ LP, nhận diện OTP bài tủ, **GPI 5 trục** thật và danh sách 20 trận gần nhất kèm nút **Mở vào Team Builder** / **Đẩy sang App Mac (`tftoverlay://`)**.
   - **BXH Thách Đấu / Cao Thủ trực tuyến:** Xem Top khu vực kèm 4 tướng đánh nhiều nhất và bấm soi từng cao thủ chỉ với 1 click.
   - **Tự động soi 7 đối thủ đầu trận (`LiveLobbyLogWatcher`):** Đọc an toàn phần đuôi `~/Library/Logs/TFT/TFT.log` (`0%` tác động FPS) để tự điền Riot ID của bạn, nhận diện đủ 7 đối thủ ngay khi vào trận, gắn huy hiệu Rank và cảnh báo sớm nhà hay spam bài trùng bạn vào Toán Bể Tướng.
   - **Hỗ trợ Dual-Provider (`RIOT_API_KEY` + Zero-Key Live Engine):** Chạy mượt ngay lập tức không cần API key; Quản trị viên có thể dán & kiểm tra nóng khóa `RGAPI-...` ngay trong Admin Console.

5. **Phím tắt toàn cục & Ghost Mode (`⌥ + G`):**
   - **`⌥ + K`**: Mở / Đóng **Thanh Tra Nhanh Trong Trận** (Nổ hũ, Đồ Ornn, Mở khóa, Soi Δ, Ghim bài & gõ `Tên#TAG` để mở hồ sơ)
   - **`⌥ + T`**: Thu gọn / Mở rộng thanh **Top Dock**
   - **`⌥ + G`**: Bật / Tắt **Ghost Mode** (Xuyên chuột 100% qua bảng Overlay)
   - **`⌥ + C`**: Bật / Tắt **Căn Khung Trực Quan**
   - **`⌥ + M`**: Mở cửa sổ **Meta Hub** (*Đội hình Meta, Bài tủ, Đầu trận, Sau trận, Tướng & Mở khóa, Đồ, Lõi, Bản quyền Pro*)
   - **`⌥ + S`**: Ép quét OCR màn hình ngay lập tức

---

## Biên dịch & Cài đặt từ mã nguồn

Yêu cầu: **macOS 14.0+** và **Swift 6.0+** (Xcode Command Line Tools). Xem hướng dẫn cài đặt dành cho người dùng cuối tại [docs/USER_GUIDE_QUICKSTART.md](docs/USER_GUIDE_QUICKSTART.md).

```bash
# Chạy bộ kiểm thử Swift (TFTDomain + TFTOverlay)
swift test

# Kiểm tra chất lượng 7 Giáo Án Cao Thủ
node Scripts/validate_playbooks.mjs

# Đóng gói ứng dụng Release ARM64 (.app)
./build_app.sh

# Cài vào /Applications và khởi chạy ngầm
rm -rf /Applications/TFTOverlay.app && cp -R dist/TFTOverlay.app /Applications/TFTOverlay.app
codesign --force --deep --sign - /Applications/TFTOverlay.app
open -g /Applications/TFTOverlay.app
```

---

## Cổng Web Thương Mại, Kho Đội Hình & Quản Lý Bản Quyền (`web/`)

Thư mục `web/` và `Scripts/` chạy trực tiếp trên **Windows & macOS** bằng **Node 24 built-in + `node:sqlite`** (zero dependencies, không cần cài thư viện ngoài), tích hợp đồng bộ tự động mỗi 2 giờ (`liveMetaWorker`), Team Builder `4×7` + `⇄ Lật bên`, Đầu Trận `TFTFlow`, Soi `Δ` toàn bộ tướng Mùa 19, lưu/xem báo cáo `GPI 5 Trục`, hỗ trợ phát hành đa hệ điều hành (**Windows & macOS**) và cấp/kích hoạt bản quyền đa thiết bị `TFTP-...` qua VietQR:

```bash
cd web
npm test   # Chạy kiểm thử API, thanh toán & kích hoạt thiết bị
npm start  # Khởi chạy tại http://127.0.0.1:4310
```

- **Đóng gói Docker / Coolify:** Dùng [web/Dockerfile](web/Dockerfile) (gắn volume `/data` để lưu `tft_cloud.sqlite`, cấu hình biến môi trường `ADMIN_EMAIL`, `PAYMENT_WEBHOOK_SECRET`, `VIETQR_BANK_ID`, `VIETQR_ACCOUNT_NO`, `VIETQR_ACCOUNT_NAME`).
- **Đồng bộ với app macOS:** Mở app ➔ **Meta Hub (`⌥M`)** ➔ **`Bản quyền Pro`** để kích hoạt **3 lượt dùng thử Pro miễn phí mỗi ngày (40 phút/lượt)** hoặc dán mã **`TFTP-...`**.
