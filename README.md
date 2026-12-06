# TFT Overlay & Meta Hub v2 cho macOS (Spatial AR Tự Bắt Khung + Top-Dock Thương Mại)

Ứng dụng Overlay gốc cho macOS (**Apple Silicon / Swift 6 + AppKit `NSPanel` + `ScreenCaptureKit` + Apple `Vision` OCR**) hỗ trợ Đấu Trường Chân Lý (Teamfight Tactics) theo thời gian thực — không can thiệp bộ nhớ game, xuyên chuột 100%, tự bắt khung HUD trên client Unreal Engine (`TFTClient-Mac-Shipping`), tự cập nhật dữ liệu Meta theo mùa.

## Giao diện thực tế

### 1. Spatial AR v2 Tự Bắt Khung Shop, Nút `[F]` / `[D]` & Thẻ Lõi (`SpatialOverlayWindow`)
![Spatial AR Augments & Shop](docs/screenshots/spatial_augments.png)

![Spatial AR Late Game Shop](docs/screenshots/spatial_shop.png)

### 2. Ultra-Slim Top Dock (`0%` Che Màn Hình) + Ngăn Kéo Ngữ Cảnh & Kho Đội Hình Meta
| Top Dock + Ngăn kéo Bàn 4×7 (`⌥T`) | Kho Đội Hình Meta, Flex 2-1 & Sau Trận (`⌥M`) |
| :---: | :---: |
| <img src="docs/screenshots/gps_panel.png" width="440" /> | <img src="docs/screenshots/meta_hub.png" width="480" /> |

---

## Tính năng cốt lõi (v2)

1. **Spatial AR v2 Tự Bắt Khung 3 Lớp (`HUDGeometryResolver` + `ShopGridPixelDetector` + `⌥C`):**
   - **Tự động khóa biên Shop & Nút Roll:** Kết hợp OCR đa điểm (`Mua ĐKN [F]`, `Đổi lại [D]`, hồi quy tuyến tính `X₀ + i·Stride` từ tên tướng) + phân tích 4 rãnh tối ở đáy Shop (`< 1ms`), tự đọc `UIScale` trong `GameUserSettings.ini`, bù thanh tiêu đề Windowed và chụp `2x` trên màn Retina.
   - **Tách riêng khung nút `Mua ĐKN [F]` & `Đổi lại [D]`:** Bọc viền sáng đúng vị trí 2 nút thật kèm nhãn siêu gọn bên trái (hiển thị luôn xác suất Rolldown `% 1★ / 2★`), không bao giờ trôi hay tràn sang ô Shop.
   - **Đè thẳng lên 5 ô Shop & 3 thẻ Lõi:** Hiện vai trò mua (`⭐ CHỦ LỰC!`, `🎒 CẦM ĐỒ`, `🛒 VÀO SÂN`, `🪑 CẤT GHẾ`), 3 icon đồ BiS, số bản sao cần tìm, và bảng điểm Lõi (`HẠNG S/A/B/C` + `TB / Delta`).
   - **Chế độ Căn Khung Trực Quan (`⌥ + C`):** Hiện lưới nét đứt cho 5 ô Shop + `[F]` + `[D]` để tự bắt khung hoặc kéo tinh chỉnh lưu vĩnh viễn theo từng độ phân giải.

2. **Ultra-Slim Top Dock (`0%` che HUD) + Ghost Mode (`⌥ + G`):**
   - Thu gọn thành thanh ngang mảnh neo phía trên sàn đấu (không che cột máu 8 người chơi hay cột Tộc/Hệ; có tùy chọn quay lại Cột Phải trong `⚙️`).
   - Luôn hiển thị dải tướng mục tiêu (tự sáng viền xanh khi xuất hiện trong Shop), **Thanh Tỷ Lệ Roll Shop theo Cấp hiện tại (`1v..5v %`)** và **Live Rolldown Math** (tính xác suất chạm chủ lực theo vàng dư & bể tướng).
   - **3 Ngăn kéo mở theo nhu cầu:** `♟ Bàn 4×7 & Xoay Bài` (kèm 3 Khung giữ máu), `⚔️ Đồ & AI Flex 2-1`, và `🔍 Soi Lobby` (dự đoán 3 nhà sắp gặp + danh sách Mở khóa Set 19).
   - **Ghost Mode (`⌥ + G`)** biến toàn bộ Panel thành xuyên chuột 100%, kèm chế độ tự làm mờ khi vào pha Giao tranh (Combat).

3. **AI Gợi Bài `2-1` (Flex), Chấm Điểm Sau Trận & Tự Động Crawl Meta:**
   - **AI Flex Line Finder (`2-1 / 3-2`):** Chấm điểm `% độ khớp` các đội hình Meta từ mảnh đồ đang cầm, Lõi & Shop hiện tại.
   - **Post-Game Coach:** Tự động đọc `~/Library/Logs/TFT/TFTEoGStats.json` cuối mỗi ván kết hợp log HP/Vàng từng vòng để chấm hạng (`S/A/B/C`) và chỉ ra điểm rơi Top.
   - Đồng bộ MetaTFT (Đội hình, Tướng & điều kiện Mở Khóa, Trang bị, Lõi nâng cấp) và mã Riot Team Planner (`02...`).

---

## Biên dịch & Cài đặt

Yêu cầu: **macOS 14.0+** và **Swift 6.0+** (Xcode Command Line Tools). Cài chế độ hiển thị trong game ở **Không Viền (Borderless)** hoặc **Cửa Sổ (Windowed)** và cấp quyền *Ghi màn hình (Screen Recording)* cho app ở lần chạy đầu tiên.

```bash
# Chạy kiểm thử đơn vị (10/10 tests)
swift test

# Đóng gói ứng dụng Release ARM64 (.app)
./build_app.sh

# Cài vào /Applications và khởi chạy ngầm
rm -rf /Applications/TFTOverlay.app && cp -R dist/TFTOverlay.app /Applications/TFTOverlay.app
codesign --force --deep --sign - /Applications/TFTOverlay.app
open -g /Applications/TFTOverlay.app
```

### Phím tắt toàn cục
- **`⌥ + T`**: Thu gọn / Mở rộng bảng Top Dock
- **`⌥ + G`**: Bật / Tắt **Ghost Mode** (Xuyên chuột Panel)
- **`⌥ + C`**: Bật / Tắt **Căn Khung Trực Quan** cho 5 ô Shop, `[F]` & `[D]`
- **`⌥ + M`**: Mở Kho Đội Hình Meta, AI Gợi Bài 2-1 & Chấm Điểm Sau Trận
- **`⌥ + S`**: Quét OCR màn hình ngay lập tức

---

## Cổng Web Thương Mại, Tải App & Quản Lý Bản Quyền (`web/`)

Thư mục `web/` cung cấp đầy đủ Landing Page, Kho Đội Hình Set 19 Live, Tải gói `.zip` Apple Silicon, Thanh toán VietQR / Webhook, Cấp mã `TFTP-...`, Quản lý máy Mac & Admin Console (chạy trên **Node 24 + `node:sqlite`**, không cần cài thư viện ngoài):

```bash
cd web
npm test   # Chạy kiểm thử API, thanh toán & kích hoạt thiết bị
npm start  # Khởi chạy tại http://127.0.0.1:4310
```

- **Đóng gói Docker / Coolify:** Dùng [web/Dockerfile](file:///Users/doantran/dev/personal/tft-mac-overlay/web/Dockerfile) (gắn volume `/data` để lưu `tft_cloud.sqlite`, cấu hình biến môi trường `ADMIN_EMAIL`, `PAYMENT_WEBHOOK_SECRET`, `VIETQR_BANK_ID`, `VIETQR_ACCOUNT_NO`, `VIETQR_ACCOUNT_NAME`).
- **Đồng bộ với app macOS:** Mở app ➔ **Kho Bài (`⌥M`)** ➔ tab **`🔑 Pro`** để dán mã `TFTP-...` kích hoạt và nhận cấu hình OTA HUD mới nhất.
