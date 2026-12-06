# Cẩm Nang Sử Dụng TFTOverlay v5.0 Từ A–Z Cho Người Mới

Chào mừng bạn đến với **TFTOverlay v5.0** — trợ lý Đấu Trường Chân Lý (ĐTCL Mùa 19) chạy gốc trên macOS Apple Silicon kết hợp đồng bộ 1 chạm với Cổng Web **http://tftoverlay.189.31.41.118.sslip.io**.

Tài liệu này giúp bạn thiết lập chỉ trong **2 phút** và tận dụng **100% sức mạnh thực chiến** từ lúc tra cứu meta/cao thủ, vào trận soi 7 đối thủ cho tới khi chấm điểm sau ván.

---

## 1. Chuẩn bị trong 2 phút (Chỉ làm 1 lần đầu tiên)

1. **Tải và cài ứng dụng:**
   - Truy cập [http://tftoverlay.189.31.41.118.sslip.io](http://tftoverlay.189.31.41.118.sslip.io) ➔ bấm **Tải App macOS** (hoặc tải file `.zip` từ mục [Releases v5.0.0](https://github.com/Gressi-177/tft-mac-overlay/releases/tag/v5.0.0)).
   - Giải nén và kéo **`TFTOverlay.app`** vào thư mục **`/Applications`** (Ứng dụng).
   - *Mẹo lần đầu mở trên macOS:* Nếu máy báo app tải từ Internet, nhấp chuột phải vào `TFTOverlay.app` trong `/Applications` ➔ chọn **Open (Mở)** một lần duy nhất (hoặc vào *System Settings ➔ Privacy & Security ➔ Open Anyway*).
2. **Chỉnh chế độ hiển thị trong ĐTCL (Bắt buộc):**
   - Vào **Cài đặt Hình ảnh** của game ➔ chọn **Không Viền (Borderless)** hoặc **Cửa Sổ (Windowed)**.
   - *Lưu ý:* Không chọn Toàn màn hình độc quyền (*Fullscreen*), vì macOS sẽ không cho bất kỳ lớp AR nào hiển thị đè lên cửa sổ Toàn màn hình độc quyền.
3. **Cấp quyền Ghi màn hình (Screen Recording):**
   - Lần đầu khởi chạy `TFTOverlay.app`, hệ thống hỏi quyền *Screen Recording* để đọc hình ảnh Cửa hàng và 3 thẻ Lõi nâng cấp ngay trên màn hình của bạn (ứng dụng **không đọc hay can thiệp bộ nhớ game**, 100% an toàn).
   - Bật công tắc cho `TFTOverlay` trong *System Settings ➔ Privacy & Security ➔ Screen & System Audio Recording* rồi mở lại app.
4. **Căn khung 5 giây (Chỉ cần nếu bạn dùng màn hình tỷ lệ lạ):**
   - Vào trận (hoặc phòng tập), bấm **`⌥ + C`** để bật lưới **Căn Khung Trực Quan**, kéo nhẹ viền cho khớp 5 ô Cửa hàng và 3 thẻ Lõi nâng cấp rồi bấm **`⌥ + C`** lần nữa để lưu. Ứng dụng ghi nhớ vĩnh viễn cho từng độ phân giải màn hình.

---

## 2. Bảng 6 Phím Tắt Vàng (Không cần Alt-Tab khỏi game)

| Phím tắt | Chức năng | Khi nào bấm? |
| :--- | :--- | :--- |
| **`⌥ + K`** | **Thanh Tra Nhanh Trong Trận** (*Command Palette*) | Bất cứ lúc nào muốn tra trong 1 giây: gõ tên tướng để **Soi Δ** đồ chuẩn, tra bảng **Nổ Hũ** (`tim`, `bling`, `8bit`, `tf`, `cua`), tra **Đồ Ornn**, **Mở khóa tướng ẩn**, gõ **`Tên#TAG`** để mở hồ sơ người chơi hoặc đổi nhanh bài (`↑↓` rồi `Enter`). |
| **`⌥ + T`** | Thu gọn / Mở rộng thanh **Top Dock** | Muốn thu gọn hết ngăn kéo để nhìn trọn sàn đấu (`0%` che thanh máu 8 nhà & cột Tộc/Hệ). |
| **`⌥ + G`** | Bật / Tắt **Ghost Mode** (Xuyên chuột 100%) | Khi bước vào pha Roll nhanh hoặc giao tranh căng thẳng mà không muốn lỡ tay bấm nhầm vào Overlay. |
| **`⌥ + M`** | Mở cửa sổ **Meta Hub** | Trước trận, lúc rảnh giữa vòng hoặc cuối trận: xem *Đội hình Meta, Bài tủ của tôi, Gợi bài đầu trận, Phân tích sau trận, Tướng & Mở khóa, Trang bị & Mảnh, Lõi nâng cấp, Bản quyền Pro*. |
| **`⌥ + C`** | Bật / Tắt **Căn Khung Trực Quan** | Dùng 1 lần duy nhất nếu chuyển màn hình rời hoặc thay đổi kích thước cửa sổ game. |
| **`⌥ + S`** | Ép **quét nhận diện màn hình** ngay | Ngay khi vừa mở bảng chọn 3 Lõi nâng cấp hoặc vừa đổi cửa hàng mà muốn chấm điểm tức thì. |

---

## 3. Quy trình 5 Giai Đoạn Tận Dụng Tối Đa TFTOverlay v4.0 Trong 1 Ván Đấu

### Giai đoạn 0 — Trước trận: Chốt bài trên Web / Soi Cao Thủ BXH ➔ Đẩy sang App Mac 1 chạm
1. Mở Cổng Web **[http://tftoverlay.189.31.41.118.sslip.io](http://tftoverlay.189.31.41.118.sslip.io)**:
   - Vào **Đội Hình Meta** ➔ tab **Giáo Án Cao Thủ** để chọn 1 trong 7 bộ giáo án chuyên sâu (hoặc tự xếp ở **Team Builder 4×7**).
   - Hoặc vào **Tra Cứu & BXH** ➔ gõ `Tên#TAG` (của bạn hoặc Top 1 BXH `VN2 / KR`) để xem **20 trận gần nhất** rồi bấm **"Đẩy sang App Mac"** ngay từ trận vừa Top 1 của họ!
2. Bấm nút **"Đẩy sang App Mac"**: liên kết `tftoverlay://` tự động ghim thẳng bài đó lên Overlay trên máy Mac và chép sẵn mã **Đội Hình Dự Kiến** (`02...TFTSet19`) vào bộ nhớ tạm.
3. Khi vào game, bạn chỉ cần mở *Đội Hình Dự Kiến* của ĐTCL ➔ bấm **Dán (`⌘V`)** là game tự phát sáng tướng cho bạn.
4. Khi tìm thấy trận (vào màn hình chờ / vòng `1-1`), app tự động đọc `TFT.log` để **nhận diện Riot ID của bạn + 7 đối thủ trong phòng** (và gắn nhãn cảnh báo nếu đối thủ hay spam bài trùng bạn).

### Giai đoạn 1 — Đầu trận (`1-4` ➔ `2-1`): Chọn nhánh TFTFlow, Slam đồ sớm & Chấm Lõi
1. **Sau vòng quái `1-3` / `1-4`:**
   - Mở ngăn kéo **Xoay Pro ➔ Gợi bài 2-1** ngay trên thanh Overlay (hoặc mục **Đầu Trận** *TFTFlow* trên Web).
   - Bấm tích các mảnh trang bị vừa rớt từ quái ➔ app lập tức xếp hạng những đội hình **khớp đồ nhất**, gợi ý **Tướng Cầm Hộ** đầu game và **đồ ghép sớm (Slam)** giúp giữ máu chuỗi thắng.
2. **Khi chọn Lõi Nâng Cấp (`2-1`, `3-2`, `4-2`):**
   - Nhìn trực tiếp thẻ AR hiện đè lên 3 Lõi trong game:
     - **`Khuyên chọn · Hạng S/A`** (xanh ngọc): ưu tiên lấy ngay.
     - **`Bẫy lõi · Né ngay`** (đỏ): cảnh báo lõi bị âm điểm hoặc sai điều kiện đội hình/máu hiện tại (ví dụ ham lấy lõi tích tiền khi đang chuỗi thua sâu thiếu đồ).
   - Nếu Lõi vừa bật ra chưa hiện khung ngay, gõ **`⌥ + S`** để chấm tức thì.

### Giai đoạn 2 — Giữa trận (`Stage 3`): Giữ mốc lãi, Mở khóa Tướng Ẩn & Tra cứu `⌥ + K`
1. **Không bị rò rỉ vàng Stage 3:**
   - Thanh Top Dock hiển thị **lịch lên cấp theo từng vòng** + **nhắc giữ mốc lãi kép (`10 / 20 / 30 / 40 / 50 vàng`)** và bảng tỷ lệ tướng theo cấp độ hiện tại (`1v..5v %`).
2. **Làm nhiệm vụ Mở Khóa Tướng Ẩn Mùa 19 không mất máu oan:**
   - Mở ngăn kéo **Giáo Án** hoặc **Bàn 4×7** để xem thẻ nhắc điều kiện mở khóa đi kèm đội hình bạn đang đánh, ví dụ:
     - *Vladimir (5v):* Chỉ đặt đúng **1 tướng** ở 2 hàng trên (`Hàng 1 & Hàng 2`) khi kết thúc giao tranh — mẹo Cao thủ làm ở vòng quái **3-7 (Sói)** để mở miễn phí mà không mất máu!
     - *Seraphine Indie (2v):* Đổi cửa hàng đủ **4 lần** trước vòng đi chợ `2-4`.
     - *Alune (4v), Thresh (4v), Zac (4v), Vayne (4v), Baron Nashor (7v · chiếm 2 ô sân)*: đều có nhắc chi tiết từng điều kiện ngay trong giáo án.
3. **Tra bảng Nổ Hũ, Đồ Ornn & `Soi Δ` trong 1 giây bằng `⌥ + K`:**
   - Đang chơi **Heartsteel**, **True Damage**, **8-Bit**, **Hyperpop**, **Twisted Fate** hay gặp Kỳ ngộ **Tiệc Cua**? Nhấn **`⌥ + K`**, gõ `tim`, `bling`, `8bit`, `tf`, `cua` hoặc `no hu` để xem bảng mốc nổ hũ & giá trị quy đổi ngay trên game mà không cần mở trình duyệt.
   - Gõ `ornn` (hoặc tên Tạo Tác) để xem tướng nào cầm phát huy mạnh nhất.
   - Để tránh **ghép nhầm đồ bẫy thống kê**, gõ tên tướng chủ lực vào `⌥ + K` hoặc bấm nút **`Soi Δ`** trong **Meta Hub (`⌥ + M`)** / **Thư Viện Mùa 19** trên Web: ưu tiên chọn món có chỉ số **`Δ` âm sâu** (ví dụ `-0.25` đến `-0.45`, giúp hạng trung bình tốt hơn rõ rệt khi tướng đó cầm).

### Giai đoạn 3 — Cuối trận (`Stage 4-2+`): Xả vàng chuẩn Toán Bể Tướng, Soi Lobby & Đảo góc `⇄ Lật bên`
1. **Nhìn màu khung AR trên 5 ô Cửa hàng để mua siêu tốc:**
   - **`Chủ lực`** / **`Vào sân`** / **`Cầm hộ`** / **`Hàng chờ`**: kèm 3 biểu tượng đồ chuẩn và số bản sao còn cần mua — giúp bạn xoay Cửa hàng ở vòng `4-2` cực nhanh mà không mua nhầm hoặc bỏ lỡ tướng.
2. **Kiểm tra trước khi xả cạn vàng bằng `Xoay Pro`:**
   - Vào **Xoay Pro ➔ Tỉ lệ Roll & Bể** để xem xác suất thực tế ra chủ lực `2★` / `3★` với số vàng hiện có.
   - Vào **Xoay Pro ➔ Soi Lobby**:
     - Sau mỗi vòng đánh người, bấm **`Vừa gặp`** vào đối thủ vừa chạm trán: app áp dụng đúng luật loại trừ ghép cặp của Riot để khoanh vùng **2–3 nhà sắp đụng độ tiếp theo**.
     - Gắn tên bài mà đối thủ trong phòng đang chơi: hệ thống **tự động trừ số bản sao đang bị giữ trên tay đối thủ khỏi bể tướng chung**, giúp bạn biết chính xác còn bao nhiêu lá trong bể để quyết định roll tiếp hay đổi chủ lực.
3. **Đảo góc 1 chạm trước giao tranh (`⇄ Lật bên`):**
   - Trong **3 giây cuối** chuẩn bị gặp nhà có Smeech / sát thủ hoặc có Phong Kiếm / Áo Choàng Tĩnh Lặng: mở ngăn kéo **Bàn 4×7** (hoặc dùng trong **Team Builder / Giáo Án** trên Web) và bấm **`⇄ Lật bên`** để lật đối xứng toàn bộ đội hình trái ↔ phải ngay lập tức.

### Giai đoạn 4 — Sau trận: Soi bể 8 nhà & Chấm điểm GPI 5 trục
1. Ngay khi ván đấu kết thúc, bấm **`⌥ + M`** ➔ chọn **Phân tích sau trận**.
2. Ứng dụng tự động đọc dữ liệu trận vừa xong (`TFTEoGStats.json` + nhật ký vòng đấu) để hiển thị:
   - **Chỉ số GPI 5 trục:** *Kinh tế, Linh hoạt, Ghép đồ, Nhịp độ, Cuối trận* — chỉ rõ lỗi làm tụt Top (ví dụ tụt máu nặng ở Stage 3 hoặc roll thiếu nhịp).
   - **Bảng xếp hạng cả 8 nhà trong phòng:** tự động cảnh báo xem trong sảnh vừa rồi **có nhà nào tranh cùng chủ lực** của bạn và mỗi nhà cầm bao nhiêu bản sao.
   - **Phong độ 20 trận gần nhất** kèm nút **`Mở trên Web GPI`** để đẩy báo cáo lên liên kết Web lưu trữ và chia sẻ nhanh với bạn bè hoặc người hướng dẫn.

---

## 4. Gói Miễn Phí, 3 Lượt Dùng Thử Pro Mỗi Ngày & Mã Bản Quyền `TFTP-...`

| Quyền lợi | Gói Miễn Phí (Mặc định) | Chế độ Pro (Dùng thử hoặc Mã `TFTP-...`) |
| :--- | :---: | :---: |
| Toàn bộ Cổng Web, 7 Giáo Án Cao Thủ, Team Builder `4×7`, `TFTFlow`, `Soi Δ` | **Không giới hạn** | **Không giới hạn** |
| Đồng bộ 1 chạm Web ➔ App Mac (`tftoverlay://`) & Chép mã `02...TFTSet19` | **Không giới hạn** | **Không giới hạn** |
| Nhận diện AR 5 ô Cửa hàng, 3 thẻ Lõi & Thanh tra nhanh `⌥ + K` | **Có** | **Có** |
| **Xoay Pro 2-1, Toán Bể Tướng, Soi Lobby Loại Trừ & Phân Tích Sau Trận GPI** | — | **Đầy đủ** |

- **Khách hàng mới có sẵn 3 lượt mở Full Pro miễn phí MỖI NGÀY (40 phút/lượt = trọn vẹn 1 ván ĐTCL):**
  - Trước khi bắt đầu ván xếp hạng quan trọng, mở **`⌥ + M` ➔ Bản quyền Pro** (góc dưới bên trái, nơi hiển thị `3/3`) và bấm kích hoạt 1 lượt miễn phí trong ngày — **không cần thẻ ngân hàng, không cần tài khoản**.
- **Kích hoạt vĩnh viễn / theo mùa (Gói Plus):**
  - Vào mục **Plus** trên Web [http://tftoverlay.189.31.41.118.sslip.io](http://tftoverlay.189.31.41.118.sslip.io), quét **VietQR** để hệ thống tự động cấp mã **`TFTP-XXXX-XXXX-XXXX-XXXX`**.
  - Quay lại App Mac ➔ **`⌥ + M` ➔ Bản quyền Pro** ➔ dán mã vào ô kích hoạt là xong.

---

## 5. Xử lý nhanh 4 tình huống thường gặp (FAQ)

1. **Mở game rồi nhưng không thấy khung viền AR đè lên Cửa hàng hoặc Lõi?**
   - Kiểm tra 2 việc: (a) ĐTCL đang để **Không Viền (Borderless)** hoặc **Cửa Sổ (Windowed)** chứ không phải *Fullscreen*; (b) `TFTOverlay` đã được tích xanh trong *System Settings ➔ Privacy & Security ➔ Screen & System Audio Recording*. Sau đó bấm **`⌥ + S`** để quét lại ngay.
2. **Viền AR hơi lệch nhẹ trên màn hình rời / màn hình Ultrawide?**
   - Bấm **`⌥ + C`** để bật lưới căn chỉnh 5 ô Cửa hàng & 3 thẻ Lõi, kéo khớp vị trí thực tế rồi bấm **`⌥ + C`** để lưu theo đúng độ phân giải hiện tại.
3. **Đang roll gấp sợ click nhầm vào bảng Overlay làm mất lượt thao tác trong game?**
   - Bấm **`⌥ + G`** để bật **Ghost Mode** (toàn bộ bảng xuyên chuột 100%) hoặc **`⌥ + T`** để thu gọn thanh Top Dock lại mức mảnh nhất.
4. **Muốn vừa xem hướng dẫn trên điện thoại / tab khác vừa đẩy bài sang máy Mac?**
   - Đăng nhập trên Cổng Web [http://tftoverlay.189.31.41.118.sslip.io](http://tftoverlay.189.31.41.118.sslip.io) trên cùng máy Mac đó, mở **Giáo Án** hoặc **Team Builder** và bấm **"Đẩy sang App Mac"**.
