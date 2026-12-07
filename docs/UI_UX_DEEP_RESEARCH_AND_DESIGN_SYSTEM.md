# Nghiên Cứu Chuyên Sâu UI/UX & Hệ Thống Thiết Kế TFTOverlay v5.5 (Challenger Obsidian & Hexagon Design System)

> **Mục tiêu:** Đối chiếu trực tiếp giao diện `TFTOverlay v5.4` với chuẩn UX cao cấp của **TFTAcademy** (`tftacademy.com/tierlist/comps`, `/bis`, `/augments`, `/items`), chỉ ra 7 điểm nghẽn khiến UI trước đó "chưa được xịn", và xác lập hệ thống thiết kế **Challenger Obsidian & Pointy-Top Hexagon** đồng bộ 1:1 giữa **Web Portal** và **macOS Native Spatial AR**.

---

## 1. Chẩn Đoán 7 Điểm Nghẽn Giao Diện Trên Bản `v5.4`

Qua soi trực tiếp 8 ảnh chụp `v5.4` cạnh giao diện live của `tftacademy.com` (`1440×900`, Set 19 · Patch 19.1b):

1. **Nền tím bùn & xung đột màu Tier vs Giá Vàng:** Web dùng `--bg: #12121f` / `--card: #232334` hơi nhạt làm giảm tương phản icon tướng/đồ; đồng thời `A Tier = #b36bff` (tím) đụng trực tiếp với viền tướng 4 vàng (`#b94cff`) và lõi Kim Cương. TFTAcademy sử dụng **True OLED Obsidian (`#090a0f` / `#151824`)** và phổ màu **Nóng → Lạnh độc lập**: `S` Đỏ thẫm (`#ef4444`), `A` Cam (`#f97316`), `B` Vàng (`#eab308`), `C` Xanh lá (`#84cc16`), `X` Xanh ngọc (`#38bdf8`).
2. **Avatar hình tròn kiểu chat thay vì Lục giác ĐTCL:** `renderCircularUnit` dùng bo tròn `999px` khiến hàng tướng mất chất chiến thuật, item bị trôi rời rạc, và thiếu biểu tượng **Mở trần Cấp 9/10 (`+` `⬆9`)** ngay trên dòng comp.
3. **Thẻ chữ dày đặc ở BIS / Lõi / Đồ thay vì Tier Swimlane & Cost-Band Grid:**
   - Tab **BIS Tướng 4 Lớp** chỉ xem được 4 thẻ/màn hình thay vì **lưới Lục giác 5 dải giá vàng** cho phép quét 50+ tướng trong 1 nháy mắt.
   - Tab **Lõi Nâng Cấp** và **Trang Bị** thiếu chế độ **Tier Swimlane (`S / A / B / C`)** phản ứng theo từng vòng (`2-1 / 3-2 / 4-2`) hoặc nhóm đồ (`Đồ Ghép / Ánh Sáng / Ornn / Ấn`).
4. **Rò rỉ dữ liệu thô lên UI:**
   - Chuỗi mẫu Riot chưa điền (`{Augment.Variant.WeStickTogether.Tooltip}`, `{ItemTags.RabadonsDeathcap.DeadlierCapsStacks}`) lộ trên 3 lõi và 7 trang bị.
   - Cột **Tướng hợp đồ** bị trống ở nhóm **Ánh Sáng** trong bảng Trang bị.
   - Chuỗi thay tướng ở Stage 4 lặp tên (ví dụ `bỏ Leona ➔ thay Rakan`, kèm tên trùng trong danh sách).
5. **Chrome header quá dày:** Hai thanh điều hướng + cặp card intro chiếm gần nửa chiều cao màn hình đầu tiên trước khi thấy đội hình đầu tiên.
6. **macOS Top Dock bị cắt tên bài thành `Top...` & Bàn `4×7` lệch khớp:**
   - Header Top Dock (`428px`) nhồi quá nhiều pill + 6 nút icon lên cùng một hàng khiến tên đội hình bị ép chỉ còn 3 chữ cái.
   - Ô có tướng trên bàn `4×7` cao hơn ô trống do đặt tên dưới đáy lục giác, cộng thêm thụt lề hàng lẻ `14pt` không khớp nửa bước ô làm mất hình tổ ong.
7. **Thẻ mô phỏng AR (`DemoSimulatorView`) dùng ô vuông tím trơn:** Thiếu chất Hextech và huy hiệu Verdict AR chưa tách rõ bậc theo đúng vòng đấu.

---

## 2. Đặc Tả Hệ Thống Thiết Kế `v5.5` (Challenger Obsidian & Hexagon)

### A. Bảng Màu & Phổ Bậc Xếp Hạng (Web CSS & Swift `UITheme`)
| Thành phần | Mã màu `v5.5` | Mục đích |
| :--- | :--- | :--- |
| Nền OLED Chính | `#090a0f` (`bgDark`) | Tạo độ sâu tối đa để splash art và icon trang bị bật sáng |
| Bề mặt Card / Surface | `#151824` / `#11141e` | Phân tách nhẹ, không loang tím đục |
| Đường viền Keyline | `#23283b` / `#323954` | Khung sắc nét `1px` cho Desktop & `0.7pt` trên macOS |
| Vàng Thách Đấu | `#f5c451` | Accent hành động chính (`Chép mã`, `Tải App`, `Active Tab`) |
| `Tier S` / `Tier A` / `Tier B` / `Tier C` / `Tier X` | `#ef4444` / `#f97316` / `#eab308` / `#84cc16` / `#38bdf8` | Tách biệt hoàn toàn khỏi viền tướng 4 vàng (`#c056ff`) |

### B. Hình Học Lục Giác ĐTCL & Tier Swimlane
- **Pointy-Top Champion Hexagon (`clip-path: polygon(50% 0%, 96% 25%, 96% 75%, 50% 100%, 4% 75%, 4% 25%)`):** viền theo giá vàng (`1v` Xám, `2v` Xanh lục, `3v` Lam, `4v` Tím, `5v` Vàng kim, `7v` Đa sắc Prismatic), ribbon `★★★` đỉnh lục giác và dock **3 trang bị** ghim đè gọn mép đáy.
- **Inline Max Cap (`+` `⬆9`):** Hiển thị ngay cuối hàng tướng trên comp card khi comp có công thức nâng trần Cấp 9/10.
- **Mặc định chế độ quét nhanh (`Tier Swimlane` & `5 Cost-Band Grid`):** Lõi, Trang bị và BIS đều có sẵn chế độ xem mật độ cao chuẩn Thách Đấu (bấm vào bất kỳ ô nào để soi Tooltip / `Δ` chi tiết) và vẫn giữ nút chuyển về bảng thống kê đầy đủ.

### C. Nguyên Tắc Bố Cục macOS Native Overlay (`460pt`, `0ms` Blur)
- **Top Dock 2 tầng thoáng mắt (`460pt`):** Hàng 1 chỉ chứa `TierBadge` + `Tên Đội Hình` (`.layoutPriority(1)`) + `Chép mã ▾` + 3 nút lõi (`⌥K`, `⌥M`, Thu gọn) + menu `⋯`; chuyển badge `GIÁO ÁN` và `PatchTrendPill` xuống dòng thông số bên dưới để không bao giờ bị `Top...`.
- **Khớp tổ ong `4×7` tuyệt đối (`46×52pt` mọi ô):** Hàng lẻ thụt đúng nửa bước `(46 + 4) / 2 = 25pt`, tên tướng đặt dạng ribbon tối ở 1/3 dưới ngay trong khung lục giác để mọi ô đồng kích thước.
- **Bảo toàn hiệu năng & OCR:** Tuyệt đối không dùng `NSVisualEffectView` (giữ `0ms` compositor blur), giữ nguyên toạ độ + text gốc trong ROI của `DemoSimulatorView`.
