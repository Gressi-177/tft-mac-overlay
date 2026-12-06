# Hướng Dẫn Xin Khóa Riot API (Personal & Production Key) + Lộ Trình Tiếp Theo Cho TFTOverlay

Tài liệu này tổng hợp chính xác các yêu cầu duyệt hồ sơ **Đấu Trường Chân Lý (Teamfight Tactics)** trên **[Riot Developer Portal](https://developer.riotgames.com/)**, giúp bạn bỏ qua giới hạn 24 giờ của khóa Development và điền đơn bằng tiếng Anh đúng trọng tâm ngay lần đầu.

---

## Phần 1: Phân biệt 2 loại khóa không hết hạn 24h (Nên xin theo thứ tự nào?)

| Loại khóa | Thời hạn | Hạn mức mặc định | Yêu cầu tên miền riêng + `riot.txt`? | Khuyên dùng |
| :--- | :---: | :--- | :---: | :--- |
| **Personal API Key** | **Không hết hạn 24h** | `20 req / 1s`, `100 req / 2 phút` | **Không bắt buộc tên miền thương mại** (duyệt nhanh nhất cho công cụ cá nhân / test / nhóm nhỏ) | **Bước A — Nộp ngay để khỏi phải tạo lại key mỗi ngày** |
| **Production API Key** | **Vĩnh viễn** | `500 req / 10s`, `30,000 req / 10 phút` | **Bắt buộc** có Web tên miền riêng (`https://...`), **`/riot.txt`**, và Footer pháp lý Riot | **Bước B — Nộp ngay khi bạn gắn xong tên miền riêng lên Coolify** |

> *Ghi chú:* Dù chưa được duyệt Production Key, **Zero-Key Live Engine + SQLite Cache** trên TFTOverlay vẫn hoạt động bình thường 24/7 khi khóa Dev hết hạn.

---

## Phần 2: Quy trình 4 bước chuẩn bị trước khi bấm Register Product

### Bước 1 — Gắn tên miền thật + HTTPS cho Web (nếu xin Production Key)
Riot hiếm khi duyệt tên miền IP tạm `.sslip.io` cho Production Key. Bạn chỉ cần:
1. Mua 1 tên miền gọn (VD: `tftoverlay.vn`, `tftoverlay.app`, hoặc `tftoverlay.io.vn`).
2. Trỏ bản ghi **`A`** về IP máy chủ Coolify: **`189.31.41.118`**.
3. Vào Coolify ➔ ứng dụng **`tft-overlay-web`** ➔ mục **Domains** ➔ đổi sang **`https://ten-mien-cua-ban`** để Coolify tự cấp chứng chỉ SSL (Let's Encrypt) miễn phí.

### Bước 2 — Xác minh quyền sở hữu tên miền bằng `/riot.txt` (Đã làm sẵn trong code `v5.1`)
1. Khi tạo đơn trên `developer.riotgames.com`, tới bước **Domain Verification**, Riot sẽ cấp cho bạn 1 chuỗi ký tự xác minh (`verification token`).
2. Đăng nhập **Tài khoản Admin** trên Web TFTOverlay ➔ cuộn xuống **Cấu Hình Riot Games API Key ➔ Xác Minh Tên Miền `/riot.txt`** ➔ dán chuỗi vừa nhận và bấm **Lưu `/riot.txt`**.
3. Kiểm tra mở trình duyệt tới **`https://ten-mien-cua-ban/riot.txt`** thấy hiện đúng chuỗi token là đạt (code `v5.1` đã mở sẵn route `GET /riot.txt` trả về `text/plain`).

### Bước 3 — Kiểm tra các tiêu chuẩn bắt buộc đối với app ĐTCL (TFTOverlay đã đáp ứng đủ)
- **Footer pháp lý Riot Legal Jibber Jabber:** Đã gắn ở cuối mọi trang Web kèm modal **Chính Sách & Điều Khoản Riot**.
- **Gói Miễn Phí (Free Tier) + Giá trị chuyển hóa (Transformative Value):** Toàn bộ Web tra cứu, BXH, Team Builder, 7 Giáo án và AR cơ bản miễn phí cho người chơi; gói Plus bán các phân tích nâng cao (GPI, Flex 2-1, Toán Bể Tướng), **tuyệt đối không đánh bạc/cá độ**, không lộ `RIOT_API_KEY` về phía client.
- **Tuân thủ luật Trong Trận ĐTCL:** Không đọc/chọc bộ nhớ tiến trình game; **không kéo hay hiển thị tỉ lệ thắng động của Lõi Nâng Cấp trong trận**; chỉ dùng đọc ảnh bề mặt hợp lệ + log hậu kiểm `TFTEoGStats.json` / `TFT.log`.

---

## Phần 3: Bộ Câu Trả Lời Mẫu Bằng Tiếng Anh (Copy-Paste Điền Đơn `Register Product`)

Truy cập **`https://developer.riotgames.com/`** ➔ bấm **REGISTER PRODUCT** ➔ chọn **Production API Key** (hoặc **Personal API Key**) và điền các trường tương ứng:

- **Product Name:**
  > `TFTOverlay — macOS TFT Companion & Vietnamese Meta Portal`

- **Product URL:**
  > `https://ten-mien-cua-ban` *(hoặc URL Web đang chạy của bạn)*

- **Product Group / Game:**
  > `Teamfight Tactics (TFT)` (chọn API nhóm `account-v1`, `tft-league-v1`, `tft-summoner-v1`, `tft-match-v1`, `tft-status-v1`)

- **Product Description (Mô tả ngắn gọn chuẩn chính sách):**
  > `TFTOverlay is a native macOS SwiftUI companion and web analytics portal built specifically for Teamfight Tactics players on Apple Silicon Macs (where Overwolf is unavailable). The web portal provides Riot ID profile lookup, regional ranked leaderboards (VN2/KR/SEA), 5-axis GPI performance analytics, hex board Team Builder, and curated patch study guides. The companion app uses macOS ScreenCaptureKit strictly for non-invasive HUD reading and reads local TFTEoGStats.json post-game logs—never touching game memory or providing live dynamic augment win-rates.`

- **How will users interact with the API / How do you cache data? (Giải trình chống spam Rate Limit):**
  > `All Riot API requests are executed exclusively on our Node.js backend server with strict SQLite caching (10-minute TTL for player profiles, 30-minute TTL for regional leaderboards) and on-demand refresh throttling. The RIOT_API_KEY is never shipped to macOS clients or frontend browsers. We only query summoner/match endpoints on explicit user lookup or live lobby start.`

- **Monetization & Compliance (Giải trình mô hình kinh doanh hợp lệ):**
  > `The entire web analytics portal (player lookup, leaderboards, match history, GPI radar, hex board builder, curated guides) and core macOS overlay features are 100% free for all players, with no ads or gambling mechanics. An optional Plus tier unlocks original transformative analytics (hypergeometric pool odds math, component-pair flex optimizer, and multi-game GPI coaching profiles) and includes 3 free daily Pro match sessions.`

---

## Phần 4: Lộ Trình Mở Rộng Tiếp Theo (Ưu Tiên Theo Tác Động Kinh Doanh & Người Dùng)

1. **Gắn tên miền chính thức & SSL (`15 phút`):** Mua domain ➔ trỏ về `189.31.41.118` ➔ bật HTTPS Coolify ➔ nộp đơn **Production Key**.
2. **Tự động xác nhận chuyển khoản VietQR thật (`SePay` / `Casso` webhook):** Nối webhook vào `/api/webhooks/payment` đã viết sẵn để khách chuyển khoản xong là nhảy mã `TFTP-...` tự động sau 3 giây không cần Admin duyệt tay.
3. **Trang Hồ Sơ Cộng Đồng & Streamer Share Links:** Cho phép cao thủ/creator đăng công khai bài tự dựng từ Team Builder lên bảng **Bài Cộng Đồng** với lượt thích & nút `"Đẩy sang App Mac"` gắn tên tác giả.
4. **Cải thiện Engine macOS (`v5.2`):** Thêm nhận diện hàng mảnh trang bị đầu trận trực tiếp bằng OCR/Template Matching để tự tích dấu mảnh đồ vào **Gợi bài 2-1** mà không cần bấm tay.
