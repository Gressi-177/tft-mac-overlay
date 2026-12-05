# TFT Overlay & Meta Hub cho macOS (Spatial AR + Match GPS)

Ứng dụng Overlay gốc cho macOS (**Apple Silicon / Swift 6 + AppKit `NSPanel` + `ScreenCaptureKit` + Apple `Vision` OCR**) hỗ trợ Đấu Trường Chân Lý (Teamfight Tactics) theo thời gian thực — không can thiệp bộ nhớ game, xuyên chuột 100%, tự cập nhật dữ liệu Meta trực tiếp theo mùa.

## Giao diện thực tế

### 1. Lớp phủ Xuyên Chuột đè trực tiếp lên Thẻ Lõi & Ô Shop (`SpatialOverlayWindow`)
![Spatial AR Augments & Shop](docs/screenshots/spatial_augments.png)

![Spatial AR Late Game Shop](docs/screenshots/spatial_shop.png)

### 2. Bảng Match GPS từng Cấp Độ (`Lv.4 ➔ Lv.10`) & Kho Đội Hình Meta
| Match GPS 4×7 Ô + Công Thức Cầm Hộ Đồ | Kho Đội Hình Meta + Xưởng Bài Tủ (`⌥M`) |
| :---: | :---: |
| <img src="docs/screenshots/gps_panel.png" width="380" /> | <img src="docs/screenshots/meta_hub.png" width="540" /> |

---

## Tính năng cốt lõi

1. **Spatial AR Click-Through Overlay (`ignoresMouseEvents = true`, `sharingType = .none`):**
   - Bám sát khung cửa sổ `Teamfight Tactics`, click mua tướng/chọn lõi xuyên qua bình thường và tự ẩn khỏi luồng `ScreenCaptureKit` để chữ đè lên không bao giờ gây nhiễu OCR.
   - **Đè thẳng lên 5 ô Shop:** Bọc khung phát sáng đúng ô tướng cần mua kèm vai trò (`⭐ CHỦ LỰC!`, `🎒 CẦM ĐỒ`, `🛒 VÀO SÂN`, `🪑 CẤT GHẾ`). Hỗ trợ sáng đồng thời nhiều ô nếu cùng ra bản sao trùng nhau.
   - **Đè thẳng lên 3 Thẻ Lõi (`2-1 / 3-2 / 4-2`):** Chấm điểm và gắn huy hiệu `👑 CHỐT LÕI NÀY! • HẠNG S` ngay trên đầu thẻ tối ưu nhất cho bài đang đánh.
   - **Thanh nhắc nhanh `F` & `D`:** Hiển thị ngay trên cụm `Lv.` góc trái dưới.

2. **Match GPS dẫn đường từng Cấp Độ (`Lv.4 ➔ Lv.5 ➔ Lv.6-7 ➔ Lv.8 ➔ Lv.9 ➔ Lv.10`):**
   - Bàn cờ **4×7 ô** hiển thị đúng sĩ số và vị trí xếp bài của từng cấp độ, kèm 3 tab **Khung giữ máu thay thế** ở đầu trận.
   - Tách bạch rõ **Mua cất hàng chờ (`🪑`)**, **Xoay bài Bán bỏ ➔ Thay vào (`🔄`)**, và **Ai cầm hộ đồ + Công thức mảnh lẻ (`🎒`)**.
   - Gắn nhãn Độ khó (`🟢 Dễ` / `🟡 Vừa` / `🔴 Khó`) và cảnh báo chống ép bài khó khi không có Lõi Kinh Tế ở `2-1`.

3. **Tự động Crawl Meta theo mùa & Xưởng Bài Tủ cá nhân:**
   - Đồng bộ dữ liệu mùa hiện tại từ MetaTFT (Đội hình, Tướng & điều kiện Mở Khóa, Trang bị, Lõi nâng cấp) lưu đệm offline tại `~/Library/Application Support/TFTOverlay/`.
   - Hỗ trợ nhập/xuất mã Riot Team Planner (`02...`) chỉ với 1 cú bấm.

---

## Biên dịch & Cài đặt

Yêu cầu: **macOS 14.0+** và **Swift 6.0+** (Xcode Command Line Tools). Cài chế độ hiển thị trong game ở **Không Viền (Borderless)** hoặc **Cửa Sổ (Windowed)** và cấp quyền *Ghi màn hình (Screen Recording)* cho app ở lần chạy đầu tiên.

```bash
# Chạy kiểm thử đơn vị
swift test

# Đóng gói ứng dụng Release ARM64 (.app)
./build_app.sh

# Cài vào /Applications và khởi chạy
cp -R dist/TFTOverlay.app /Applications/TFTOverlay.app
open /Applications/TFTOverlay.app
```

### Phím tắt toàn cục
- **`⌥ + T`**: Thu gọn / Mở rộng bảng Match GPS
- **`⌥ + M`**: Mở Kho Đội Hình Meta & Xưởng Bài Tủ
- **`⌥ + S`**: Quét OCR màn hình ngay lập tức
