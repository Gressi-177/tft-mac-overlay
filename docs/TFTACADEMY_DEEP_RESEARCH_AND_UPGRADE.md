# Nghiên Cứu Chuyên Sâu TFTAcademy & Kiến Trúc Nâng Cấp TFTOverlay v5.1 (Hybrid Pro + Stat)

> **Mục tiêu tài liệu:** Phân tích kiến trúc dữ liệu gốc của **TFTAcademy** ([tftacademy.com](https://tftacademy.com) — Dishsoap & Frodan, Mùa 19 · Patch 19.1b), đối chiếu 1:1 với hệ sinh thái `TFTOverlay v5.0`, và thiết kế kiến trúc **Hybrid Pro + Stat (`v5.1.0`)** hợp nhất chất xám Thách Đấu với thống kê 1.56M+ trận từ MetaTFT trên cả **macOS Native Spatial AR** lẫn **Cổng Web SQLite**.

---

## 1. Kiến Trúc Kỹ Thuật & Nguồn Dữ Liệu Gốc Của TFTAcademy (Mùa 19 · Patch 19.1b)

TFTAcademy vận hành trên kiến trúc **SvelteKit SSR + PocketBase CMS**, được cập nhật thủ công mỗi ngày bởi nhà vô địch thế giới **Dishsoap** và **Frodan** cùng đội ngũ Thách Đấu. Khác với các trang thống kê thuần (MetaTFT, Tactics.tools) dễ dính sai lệch mẫu (*Emblem bias*, *Radiant bias*, *nhầm cấp Reroll*), TFTAcademy lưu trữ cấu trúc chiến thuật giàu ngữ cảnh thông qua 4 endpoint JSON chính thức cho Set 19:

| Endpoint Chính Thức (`tftacademy.com`) | PocketBase Collection | Quy mô dữ liệu Set 19 | Trường dữ liệu cốt lõi & Giá trị chiến thuật |
| :--- | :--- | :--- | :--- |
| **`/api/tierlist/comps?set=19`** | `better_guides` | **53 giáo án** (44 công khai) | `tier` (`S/A/B/C/X`), `sticker` (`0=Ổn định`, `1=Mới`, `2=Tăng ↑`, `3=Giảm ↓`, `9=ĐK Đặc Biệt`, `10=Lõi Vàng`, `11=Lõi Bạc`), `augmentTypes` (thứ tự ưu tiên nhóm Lõi như `ECON > ITEMS > COMBAT`), `augments` + `overlayAugments`, `carousel` (chuỗi ưu tiên Đi Chợ), `earlyComp` (tướng giữ máu & cầm hộ đồ Stage 2), `finalComp` (vị trí `boardIndex` & trang bị), `maxCap` + `levelUpUnits` (điều kiện thay tướng ở Cấp 9–10 qua `predecessors`), `altBuilds`, `tips` (Stage 2 / Stage 3 / Stage 4). |
| **`/api/tierlist/augments?set=19`** | `augments_tierlist` | **12 ma trận** (`3 Bậc × 4 Vòng`) | Phân tách bậc xếp hạng (`S/A/B/C`) theo đúng **`augmenttier`** (`1=Bạc`, `2=Vàng`, `3=Kim Cương`) và từng **`stage`** (`All`, `2-1`, `3-2`, `4-2`). Giải quyết điểm mù kinh điển: nhiều lõi kinh tế là `S` ở `2-1` nhưng rớt xuống `C` ở `4-2`. |
| **`/api/tierlist/items?set=19`** | `items_tierlist` | **4 nhóm chuyên biệt** | Tách rạch ròi 4 bảng xếp hạng: `craftables` (36 đồ ghép chuẩn), `radiants` (36 đồ Ánh Sáng), `ornns` (32 Tạo Tác Ornn), `emblems` (22 Ấn Tộc Hệ). |
| **`/api/assets/champions?set=19`** | `better_champions` | **105 tướng** (**94 tướng có `recommendedItems`**) | Nguồn dữ liệu của tính năng mới **`BIS Tierlist` (`/tierlist/bis`)**: gắn ~10 trang bị chia 4 tầng cho mỗi tướng (*3 Đồ Đúc Chuẩn · Đồ Đúc Linh Hoạt · Nâng Cấp Ánh Sáng · Tạo Tác Ornn hợp nhất*), kèm `role` chi tiết (`Magic Caster`, `Attack Fighter`, `Magic Tank`...). |

### Giới hạn nền tảng của TFTAcademy Overlay (`/overlay`) so với TFTOverlay
- **Phụ thuộc Overwolf (Windows-only):** App `/overlay` của TFTAcademy hoàn toàn không chạy trên **macOS Apple Silicon** (`M1/M2/M3/M4`).
- **Không có Computer Vision (`ScreenCaptureKit`):** Không tự đọc Stage/HP/Vàng/Shop/Lõi trực tiếp trên màn hình Unreal Engine 5 và không gắn nhãn AR thẳng lên 3 thẻ Lõi (`2-1`, `3-2`, `4-2`).
- **Thiếu thống kê định lượng & soi sảnh local:** Không hiển thị `AVP`, `Top4%`, `Win%`, `Conditional Item Delta (Δ)` trên từng tướng, và không có `LiveLobbyLogWatcher` đọc phần đuôi `TFT.log` để soi ngay 7 đối thủ đầu trận.

---

## 2. Độ Khớp Mã Nội Bộ `DA_...19` & Thiết Kế "Hybrid Pro + Stat"

Qua kiểm tra trực tiếp với [seed_snapshot.json](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTDomain/Resources/seed_snapshot.json), dữ liệu của `TFTOverlay` và `TFTAcademy` dùng **chung chuẩn `apiName` Set 19 của Riot/DataDragon**:
- **Tướng (`Units`):** Khớp **`94 / 94` (`100%`)** (ví dụ `DA_19_Ahri`, `DA_Alune19`, `DA_Kobuko19`).
- **Trang bị (`Items`):** Khớp **`136 / 136` (`100%`)** (đầy đủ 39 đồ đúc, 36 đồ Ánh Sáng, 39 Tạo Tác/Đặc Biệt, 22 Ấn).
- **Lõi nâng cấp (`Augments`):** Khớp **`342 / 367` (`93.2%`)**.
- **Đội hình (`Comps`):** Kết nối tự động bằng công thức **Weighted Jaccard + Carry Overlap** (`0.55 × UnitJaccard + 0.45 × CarryOverlap`, yêu cầu ngưỡng `>= 0.56` và trùng ít nhất 1 chủ lực chính), tránh ghép nhầm giữa các biến thể khác chủ lực (ví dụ *Vệ Sĩ Renata* vs *Vệ Sĩ Jax*).

| Tiêu chí chiến thuật | MetaTFT (Thuần Thống Kê) | TFTAcademy (Thuần Chuyên Gia) | **TFTOverlay v5.1 (Hybrid Pro + Stat)** |
| :--- | :--- | :--- | :--- |
| **Xếp hạng đội hình** | Chỉ số `AVP / Top4 / Win` từ 1.56M+ trận | Bậc `S/A/B/C/X` + Xu hướng Patch (`Mới / Tăng ↑ / Giảm ↓`) | **Cả hai:** Giữ `AVP / Δ` thực chiến + Nhãn `Pro Tier`, `Xu hướng Patch`, cảnh báo `Hạng X (Cần ĐK)` |
| **Trang bị chuẩn (BIS)** | Dễ dính bẫy Ấn / 2x đồ giống nhau | 4 tầng: Đúc Chuẩn · Linh Hoạt · Ánh Sáng · Ornn | **4 tầng BIS Thách Đấu + Conditional Delta `Δ`** chống bẫy stat |
| **Lõi nâng cấp** | 1 bậc `S/A/B/C` tĩnh cho mọi vòng | Tách bậc riêng cho `2-1`, `3-2`, `4-2` + Dải ưu tiên theo bài | **Spatial AR chấm Lõi theo đúng vòng hiện tại** + boost trực tiếp `recommendedAugments` của bài đang ghim |
| **Lộ trình trong trận** | Chỉ có danh sách tướng cuối trận | Kịch bản `Stage 2/3/4` + `Max Cap Lv9–10` + `Carousel` | **Phủ giáo án cho 50+ bài Meta**, tự hiện dải **Ưu tiên Đi Chợ** vào vòng chợ & đổi trần Cấp 9 |
| **Nền tảng macOS** | 0% (Chỉ Windows Overwolf) | 0% (Chỉ Windows Overwolf) | **100% Native Swift 6 · 0ms Blur · 1 FPS SCStream + Web Portal SQLite** |

---

## 3. Sơ Đồ Kiến Trúc Hợp Nhất Dual-Source (`v5.1.0`)

```mermaid
flowchart LR
    TA["TFTAcademy JSON Feeds\nComps · Stage Augments · 4-Tab Items · 4-Layer BIS"] -->|"Scripts/sync_tftacademy_seed.mjs\n+ Live Concurrent Fetch"| Seed["tftacademy_seed.json\n& tftacademy_live.json"]
    MT["MetaTFT 1.56M+ Matches\nAVP · Top4 · Win · Item Delta"] -->|"LiveMetaSyncService\n& liveMetaWorker.mjs"| Hydrate["Hybrid Enrichment Layer\nTFTAcademyKnowledgeService.swift\n& web/server/metaService.mjs"]
    Seed --> Hydrate
    Hydrate -->|"Swift TFTDomain"| App["macOS Overlay v5.1\nSpatial AR Stage Augments\nTop Dock Carousel & Max Cap\n⌥K 4-Layer BIS · ⌥M Meta Hub"]
    Hydrate -->|"Node SQLite WAL"| Web["Web Portal v5.1\nTier X & Trend Filters\n4-Layer BIS Tab · Stage 2-4 Tips\n1-Tap Deep Link tftoverlay://"]
```

---

## 4. 6 Trụ Cột Nâng Cấp & Nguyên Tắc Bất Biến

1. **Chấm Lõi theo đúng Vòng `2-1 / 3-2 / 4-2` + Dải Ưu Tiên Nhóm Lõi (`ECON > ITEMS > COMBAT`):** Phản ánh giá trị thực của Lõi theo thời điểm trong trận ngay trên lớp phủ Spatial AR (`SpatialOverlayWindow`) và bộ lọc `MetaHub` / Web.
2. **BIS Tướng 4 Lớp (`Đồ Đúc Chuẩn · Linh Hoạt · Ánh Sáng · Tạo Tác Ornn`):** Mở rộng mô hình dữ liệu tướng để tra cứu ngay trong `⌥K` (`QuickCommandPaletteWindow`), `MetaHub`, tab **BIS Tướng 4 Lớp** trên Web và nút **Tự gắn đồ chuẩn** sạch 100% trong Team Builder.
3. **Phủ Sóng Kịch Bản `Stage 2/3/4`, `Max Cap Lv9–10` & `Alt Builds` Cho Toàn Bộ Kho Bài Meta:** Mọi bài trong `seed_snapshot.json` ghép khớp TFTAcademy đều nhận hướng dẫn đầu/giữa/cuối trận tiếng Việt sạch, tướng cầm đồ hộ Stage 2 và công thức thay tướng khi lên Cấp 9–10 (giữ nguyên 7 Giáo Án Việt hóa 100/100 điểm trong [curated_playbooks.json](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTDomain/Resources/curated_playbooks.json) ở vị trí ưu tiên cao nhất).
4. **Chuỗi Ưu Tiên Đi Chợ (`Carousel Priority`) Thông Minh:** Ưu tiên chuỗi Đi Chợ Thách Đấu, tự loại bỏ các đồ đã tick ghép xong và tự hiển thị nhắc mảnh ngay trên Top Dock khi OCR đọc thấy các vòng Đi Chợ (`1-1`, `2-4`, `3-4`, `4-4`, `5-4`).
5. **Huy Hiệu Biến Động Patch (`MỚI` · `TĂNG ↑` · `GIẢM ↓`) & Bậc Tình Huống `X`:** Tách biệt bài cần Lõi Anh Hùng / Ấn (`Hạng X`) khỏi bài ép thẳng để tránh người chơi mất LP oan.
6. **Bảng Xếp Hạng Trang Bị 4 Nhóm Hybrid (`Đồ Đúc · Ánh Sáng · Ornn · Ấn`):** Gắn song song `Bậc Pro (S/A/B/C)` với `TB Hạng` và `Top 4%`.

### Nguyên tắc bảo toàn hiệu năng
- **0ms Compositor Blur:** Không thêm `NSVisualEffectView` hay hiệu ứng mờ đắt đỏ vào cửa sổ Overlay.
- **Zero-Blit `1 FPS` `SCStream`:** Toàn bộ suy luận nối dữ liệu chạy một lần lúc hydrate `MetaDatabase`, **0ms I/O** trong luồng quét màn hình.
- **Sạch phím tắt thừa (`Zero [F]/[D] Clutter`):** Tuyệt đối không sinh ký tự `[F]`/`[D]`/`Bấm F`/`Bấm D` trong dữ liệu đồng bộ và giao diện.
- **Tuân thủ Chính sách Riot Games:** Chỉ dùng dữ liệu tĩnh/tổng hợp ngoài trận kết hợp OCR bề mặt, không đọc bộ nhớ game.
