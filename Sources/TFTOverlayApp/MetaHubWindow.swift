import AppKit
import SwiftUI
import TFTDomain

@MainActor
public final class MetaHubWindowController {
    private var window: NSWindow?
    private let store: OverlayStateStore

    public init(store: OverlayStateStore) {
        self.store = store
    }

    public func showWindow() {
        if let win = window {
            NSApp.activate(ignoringOtherApps: true)
            win.makeKeyAndOrderFront(nil)
            return
        }

        let rect = NSRect(x: 90, y: 70, width: 1180, height: 760)
        let win = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.title = "Kho Đội Hình Meta & Bài Tủ ĐTCL"
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        win.isMovableByWindowBackground = true
        win.minSize = NSSize(width: 980, height: 640)
        win.isReleasedWhenClosed = false
        win.appearance = NSAppearance(named: .darkAqua)
        win.backgroundColor = NSColor(calibratedRed: 0.071, green: 0.071, blue: 0.122, alpha: 1.0)
        win.contentView = NSHostingView(rootView: MetaHubRootView(store: store))

        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
        self.window = win
    }
}

public struct MetaHubRootView: View {
    @ObservedObject var store: OverlayStateStore

    public init(store: OverlayStateStore) {
        self.store = store
    }

    public var body: some View {
        HStack(spacing: 0) {
            nativeSidebarRail

            Rectangle()
                .fill(UITheme.cardBorder)
                .frame(width: 1)

            VStack(spacing: 0) {
                detailTitleHeader

                Rectangle()
                    .fill(UITheme.cardBorder)
                    .frame(height: 1)

                Group {
                    switch store.hubSection {
                    case 1: VisualMetaCompsTab(store: store)
                    case 0: VisualMyPlaybooksTab(store: store)
                    case 2: VisualUnitsTab(store: store)
                    case 3: VisualItemsTab(store: store)
                    case 5: VisualFlexFinderTab(store: store)
                    case 6: VisualPostGameCoachTab(store: store)
                    case 7: VisualProLicenseTab(store: store)
                    case 8: VisualPlayerLookupTab(store: store)
                    default: VisualAugmentsTab(store: store)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(UITheme.bgDark)
            }
        }
        .background(UITheme.bgDark)
        .preferredColorScheme(.dark)
        .overlay(alignment: .bottom) {
            if let toast = store.toastMessage {
                Text(toast)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(UITheme.platinum)
                    .clipShape(Capsule())
                    .shadow(color: .black.opacity(0.45), radius: 10, y: 3)
                    .padding(.bottom, 16)
            }
        }
    }

    // MARK: - Native macOS Translucent Sidebar Rail

    private var nativeSidebarRail: some View {
        let setLabel = store.db.snapshot.tftSet.replacingOccurrences(of: "TFTSet", with: "Mùa ")
        return VStack(alignment: .leading, spacing: 0) {
            // Clearance for macOS Traffic Lights + Mobalytics Hexagon Brand Header
            HStack(spacing: 10) {
                ZStack {
                    HexagonShape()
                        .fill(LinearGradient(colors: [UITheme.appleBlue, UITheme.accentCyan], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .overlay(HexagonShape().strokeBorder(Color.white.opacity(0.42), lineWidth: 0.8))
                        .shadow(color: UITheme.accentCyan.opacity(0.45), radius: 6)
                    Image(systemName: "hexagon.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white.opacity(0.95))
                }
                .frame(width: 28, height: 31)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text("TFTOverlay")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundColor(.white)
                        Text("PRO")
                            .font(.system(size: 8.5, weight: .black))
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1)
                            .background(UITheme.champagne)
                            .foregroundColor(UITheme.bgDark)
                            .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                    }
                    Text("\(setLabel) · SQLite WAL")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(UITheme.accentCyan.opacity(0.85))
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 36)
            .padding(.bottom, 14)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        sidebarSectionTitle("Chiến thuật")
                        sidebarRow(section: 1, symbol: "flame", title: "Đội hình Meta")
                        sidebarRow(section: 0, symbol: "bookmark", title: "Bài tủ của tôi", badge: "\(store.playbooks.count)")
                        sidebarRow(section: 5, symbol: "wand.and.stars", title: "Gợi bài đầu trận")
                        sidebarRow(section: 6, symbol: "chart.xyaxis.line", title: "Phân tích sau trận")
                        sidebarRow(section: 8, symbol: "person.text.rectangle", title: "Tra cứu & BXH")
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        sidebarSectionTitle("Dữ liệu mùa")
                        sidebarRow(section: 2, symbol: "person.crop.square", title: "Tướng & Mở khóa")
                        sidebarRow(section: 3, symbol: "shield.lefthalf.filled", title: "Trang bị & Mảnh")
                        sidebarRow(section: 4, symbol: "sparkles", title: "Lõi nâng cấp")
                    }
                }
                .padding(.horizontal, 10)
            }

            Spacer()

            VStack(spacing: 4) {
                Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1).padding(.horizontal, 12)

                sidebarRow(
                    section: 7,
                    symbol: store.hasProAccess ? "checkmark.seal.fill" : "key.fill",
                    title: "Bản quyền Pro",
                    badge: store.isProLicensed ? "Active" : "\(store.remainingFreeProSessionsToday)/3",
                    badgeColor: store.hasProAccess ? UITheme.emerald : UITheme.champagne
                )
                .padding(.horizontal, 10)
                .padding(.top, 4)

                Button(action: { store.openWebPortal() }) {
                    HStack(spacing: 7) {
                        Image(systemName: "globe")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(UITheme.accentCyan.opacity(0.85))
                        Text("Mở Web Tra Cứu")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(.white.opacity(0.82))
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(.white.opacity(0.42))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.045))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 10)

                Button(action: {
                    Task { await store.syncLatestMetaNow(silent: false) }
                }) {
                    HStack(spacing: 7) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.white.opacity(0.55))
                        Text(store.isSyncingMeta ? "Đang đồng bộ Meta..." : "Cập nhật MetaTFT")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(.white.opacity(0.75))
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.04))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(store.isSyncingMeta)
                .padding(.horizontal, 10)
                .padding(.bottom, 12)
            }
        }
        .frame(width: 224)
        .frame(maxHeight: .infinity)
        .background(UITheme.sidebarBg)
    }

    private func sidebarSectionTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.6)
            .foregroundColor(.white.opacity(0.38))
            .padding(.horizontal, 8)
            .padding(.bottom, 3)
    }

    private func sidebarRow(
        section: Int,
        symbol: String,
        title: String,
        badge: String? = nil,
        badgeColor: Color? = nil
    ) -> some View {
        let active = store.hubSection == section
        return Button(action: {
            store.hubSection = section
            if section == 0 && store.editingPlaybook == nil {
                store.editingPlaybook = store.activePlaybook
            }
        }) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: active ? .semibold : .medium))
                    .foregroundColor(active ? .white : .white.opacity(0.62))
                    .frame(width: 16, alignment: .center)
                Text(title)
                    .font(.system(size: 12, weight: active ? .semibold : .medium))
                    .foregroundColor(active ? .white : .white.opacity(0.8))
                    .lineLimit(1)
                Spacer()
                if let badge {
                    Text(badge)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundColor(badgeColor ?? .white.opacity(0.6))
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background((badgeColor ?? .white).opacity(badgeColor == nil ? 0.08 : 0.14))
                        .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6.5)
            .background(
                Group {
                    if active {
                        LinearGradient(colors: [UITheme.appleBlue.opacity(0.32), UITheme.accentCyan.opacity(0.08)], startPoint: .leading, endPoint: .trailing)
                    } else {
                        Color.clear
                    }
                }
            )
            .overlay(alignment: .leading) {
                if active {
                    Capsule()
                        .fill(UITheme.accentCyan)
                        .frame(width: 3, height: 18)
                        .shadow(color: UITheme.accentCyan.opacity(0.85), radius: 4)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .strokeBorder(active ? UITheme.appleBlue.opacity(0.55) : Color.clear, lineWidth: 0.7)
            )
            .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var detailTitleHeader: some View {
        let meta: (title: String, subtitle: String) = {
            switch store.hubSection {
            case 1: return ("Đội hình Meta", "Thống kê trực tiếp từ \(store.db.snapshot.comps.count) đội hình xếp hạng")
            case 0: return ("Bài tủ của tôi", "Tùy chỉnh giai đoạn, vị trí tướng và mã Team Planner")
            case 2: return ("Tra cứu Tướng & Mở khóa", "Chỉ số trung bình, tỉ lệ Top 4 và điều kiện mở khóa")
            case 3: return ("Trang bị & Công thức ghép", "Lọc nhanh theo mảnh thành phần và tướng cầm chuẩn")
            case 4: return ("Bảng xếp hạng Lõi nâng cấp", "Phân bậc S/A/B/C/D theo vòng 2-1, 3-2 và 4-2")
            case 5: return ("Gợi bài đầu trận (Flex)", "Phân hoạch mảnh đồ không trùng và gợi ý Đi Chợ ưu tiên")
            case 6: return ("Phân tích sau trận (GPI)", "Chẩn đoán 5 trục phong độ và rò rỉ vàng từ TFTEoGStats.json")
            case 8: return ("Tra cứu Người chơi & BXH Thách Đấu", "Soi Riot ID#TAG trên mọi máy chủ (VN2, KR, TW2...), lịch sử 20 trận & ghim bài")
            default: return ("Bản quyền Pro & Kích hoạt", "Quản lý giấy phép TFTP trên macOS và lượt dùng thử mỗi ngày")
            }
        }()

        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1.5) {
                Text(meta.title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
                Text(meta.subtitle)
                    .font(.system(size: 11.5))
                    .foregroundColor(.white.opacity(0.54))
            }
            Spacer()
            HStack(spacing: 6) {
                headerKpiChip("\(store.db.curatedPlaybooks.count) Giáo Án", tint: UITheme.champagne)
                headerKpiChip("\(store.db.snapshot.comps.count) Bài Meta", tint: UITheme.crimson)
                headerKpiChip("\(store.db.snapshot.units.count) Tướng", tint: UITheme.accentCyan)
                headerKpiChip("\(store.db.snapshot.augments.count) Lõi", tint: UITheme.indigo)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .background(UITheme.sidebarBg.opacity(0.65))
    }

    private func headerKpiChip(_ label: String, tint: Color) -> some View {
        Text(label)
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .foregroundColor(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(tint.opacity(0.11))
            .overlay(Capsule().strokeBorder(tint.opacity(0.32), lineWidth: 0.6))
            .clipShape(Capsule())
    }
}

// MARK: - TAB 1: Visual Meta Comps

struct VisualMetaCompsTab: View {
    @ObservedObject var store: OverlayStateStore
    @State private var tierFilter: String = "Tất cả"
    @State private var styleFilter: String = "Tất cả"
    @State private var search: String = ""
    @State private var expandedCompId: String? = nil

    private func cleanTitle(_ raw: String) -> String {
        raw.replacingOccurrences(of: "_HeroAugment", with: " (Lõi Anh Hùng)")
           .replacingOccurrences(of: "_", with: " ")
    }

    private func carriesFirst(_ apis: [String], carries: [CarryBuild]) -> [String] {
        let carryRank = Dictionary(carries.enumerated().map { ($1.unitApi, $0) }, uniquingKeysWith: { a, _ in a })
        return apis.sorted { a, b in
            let ra = carryRank[a] ?? Int.max
            let rb = carryRank[b] ?? Int.max
            if ra != rb { return ra < rb }
            let ca = store.db.unitsByApi[a]?.cost ?? 0
            let cb = store.db.unitsByApi[b]?.cost ?? 0
            if ca != cb { return ca > cb }
            return a < b
        }
    }

    var filtered: [MetaCompRecord] {
        let q = MetaDatabase.normalize(search)
        let list = store.db.snapshot.comps.filter { c in
            let matchesTierOrCurated: Bool = {
                if tierFilter == "Tất cả" { return true }
                if tierFilter == "★ Giáo Án" { return store.db.curatedPlaybooksByCompId[c.id] != nil }
                if tierFilter == "Tăng ↑" { return c.patchTrend == .rising || c.patchTrend == .new }
                if tierFilter == "X" { return c.tier == "X" || c.proTier == "X" }
                return c.tier == tierFilter
            }()
            return matchesTierOrCurated
                && (styleFilter == "Tất cả" || c.style == styleFilter)
                && (q.isEmpty || (store.db.compSearchHaystackById[c.id]?.contains(q) ?? false))
        }
        if tierFilter == "Tất cả" || tierFilter == "★ Giáo Án" || tierFilter == "Tăng ↑" {
            return list.sorted { a, b in
                let ca = store.db.curatedPlaybooksByCompId[a.id] != nil ? 0 : 1
                let cb = store.db.curatedPlaybooksByCompId[b.id] != nil ? 0 : 1
                if ca != cb && a.tier == b.tier { return ca < cb }
                if a.tier != b.tier {
                    let order = ["S": 0, "A": 1, "B": 2, "C": 3, "D": 4]
                    return (order[a.tier] ?? 9) < (order[b.tier] ?? 9)
                }
                return a.avgPlacement < b.avgPlacement
            }
        }
        return list
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                ForEach(["Tất cả", "★ Giáo Án", "Tăng ↑", "S", "A", "B", "X"], id: \.self) { t in
                    let label: String = {
                        switch t {
                        case "Tất cả": return "Mọi hạng"
                        case "★ Giáo Án": return "★ Giáo Án"
                        case "Tăng ↑": return "Tăng ↑ / Mới"
                        case "X": return "Hạng X (ĐK)"
                        default: return "Hạng \(t)"
                        }
                    }()
                    hubFilterPill(label, active: tierFilter == t) { tierFilter = t }
                }
                Divider().frame(height: 16).overlay(Color.white.opacity(0.1))
                ForEach(["Tất cả", "Fast 8", "Fast 9", "Reroll Cấp 6", "Reroll Cấp 7"], id: \.self) { s in
                    hubFilterPill(s == "Tất cả" ? "Mọi lối chơi" : s, active: styleFilter == s) { styleFilter = s }
                }
                Spacer()
                MacSearchField("Tìm tướng hoặc đội hình...", text: $search, width: 185)
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)

            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(filtered) { comp in
                        let carryMap = Dictionary(
                            comp.carries.map { ($0.unitApi, $0.itemsVI) },
                            uniquingKeysWith: { first, _ in first }
                        )
                        let curatedPb = store.db.curatedPlaybooksByCompId[comp.id]
                        let isActive = store.activePlaybook.linkedCompId == comp.id || store.activePlaybook.title == comp.title
                        let isExpanded = expandedCompId == comp.id

                        let primaryCarryApi = comp.carries.first?.unitApi ?? comp.unitApis.last ?? "DA_19_Ahri"
                        let activeTraits = store.db.compActiveTraitsById[comp.id] ?? store.db.activeTraits(for: comp.unitApis)
                        let compDiff = store.db.compDifficultyById[comp.id] ?? comp.difficulty(db: store.db)
                        let compIsReroll = comp.style.lowercased().contains("reroll")
                        let orderedUnits = carriesFirst(comp.unitApis, carries: comp.carries).compactMap { store.db.unitsByApi[$0] }

                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 14) {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 10) {
                                        TierBadgeView(tier: comp.proTier == "X" ? "X" : comp.tier, size: 34)
                                        VStack(alignment: .leading, spacing: 3.5) {
                                            HStack(spacing: 6) {
                                                Text(cleanTitle(comp.title))
                                                    .font(.system(size: 14, weight: .bold))
                                                    .foregroundColor(.white)
                                                    .shadow(color: .black.opacity(0.8), radius: 2)
                                                    .lineLimit(1)
                                                if curatedPb != nil {
                                                    Text("★ GIÁO ÁN")
                                                        .font(.system(size: 8.5, weight: .black))
                                                        .padding(.horizontal, 5)
                                                        .padding(.vertical, 1.5)
                                                        .background(UITheme.champagne.opacity(0.22))
                                                        .foregroundColor(UITheme.champagne)
                                                        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(UITheme.champagne.opacity(0.55), lineWidth: 0.6))
                                                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                                }
                                                PatchTrendPill(trend: comp.patchTrend, compact: true)
                                            }
                                            HStack(spacing: 5) {
                                                DifficultyDotBadge(compDiff)
                                                Text(comp.style)
                                                    .font(.system(size: 10, weight: .semibold))
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(UITheme.bgDark.opacity(0.85))
                                                    .foregroundColor(.white.opacity(0.88))
                                                    .overlay(RoundedRectangle(cornerRadius: 4.5, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.6))
                                                    .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                                                Text("TB \(String(format: "%.2f", comp.avgPlacement)) · Top4 \(String(format: "%.0f%%", comp.top4Rate))")
                                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                                    .foregroundColor(comp.avgPlacement <= 4.05 ? UITheme.emerald : .white.opacity(0.75))
                                            }
                                        }
                                    }

                                    if !activeTraits.isEmpty {
                                        ScrollView(.horizontal, showsIndicators: false) {
                                            HStack(spacing: 4) {
                                                ForEach(activeTraits.prefix(4)) { badge in
                                                    TraitHexBadgeView(badge: badge, showName: true)
                                                }
                                            }
                                        }
                                    }
                                }
                                .frame(width: 262, alignment: .leading)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    expandedCompId = isExpanded ? nil : comp.id
                                }

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 5) {
                                        ForEach(orderedUnits) { u in
                                            VisualUnitTile(
                                                unit: u,
                                                itemNamesVI: carryMap[u.apiName] ?? [],
                                                db: store.db,
                                                avatarSize: 38,
                                                showName: true,
                                                isThreeStar: compIsReroll && carryMap[u.apiName] != nil
                                            )
                                        }
                                    }
                                    .padding(.vertical, 2)
                                }

                                Spacer(minLength: 4)

                                VStack(spacing: 5) {
                                    Button(action: { store.useMetaCompImmediately(comp) }) {
                                        HStack(spacing: 5) {
                                            Image(systemName: isActive ? "checkmark" : "play.fill")
                                                .font(.system(size: 9.5, weight: .bold))
                                            Text(isActive ? "Đang đánh" : "Chơi & Chép mã")
                                                .font(.system(size: 11, weight: .bold))
                                        }
                                        .frame(width: 126)
                                        .padding(.vertical, 6.5)
                                        .background(
                                            isActive
                                                ? LinearGradient(colors: [UITheme.emerald.opacity(0.24), UITheme.emerald.opacity(0.14)], startPoint: .top, endPoint: .bottom)
                                                : LinearGradient(colors: [Color(red: 1.0, green: 0.83, blue: 0.42), UITheme.champagne], startPoint: .top, endPoint: .bottom)
                                        )
                                        .foregroundColor(isActive ? UITheme.emerald : UITheme.bgDark)
                                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(isActive ? UITheme.emerald.opacity(0.55) : Color.white.opacity(0.35), lineWidth: 0.75))
                                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    }
                                    .buttonStyle(.plain)

                                    HStack(spacing: 8) {
                                        Button(action: {
                                            expandedCompId = isExpanded ? nil : comp.id
                                        }) {
                                            Text(isExpanded ? "Thu gọn" : "Chi tiết")
                                                .font(.system(size: 10.5, weight: .semibold))
                                                .foregroundColor(UITheme.accentCyan)
                                        }
                                        .buttonStyle(.plain)

                                        Text("·").foregroundColor(.white.opacity(0.25))

                                        Button(action: {
                                            let pb = PlaybookStore.makePlaybook(from: comp)
                                            store.savePlaybook(pb, activate: false)
                                            store.editingPlaybook = pb
                                            store.hubSection = 0
                                        }) {
                                            Text("Tùy chỉnh")
                                                .font(.system(size: 10.5, weight: .medium))
                                                .foregroundColor(.white.opacity(0.65))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(alignment: .leading) {
                                ZStack(alignment: .leading) {
                                    UITheme.cardBg
                                    CachedSplashBannerView(
                                        apiName: primaryCarryApi,
                                        bannerWidth: 320,
                                        bannerHeight: 96,
                                        bannerOpacity: 0.34,
                                        cornerRadius: 10
                                    )
                                }
                            }

                            if isExpanded {
                                MetaCompExpandedDrawerView(store: store, comp: comp, curatedPlaybook: curatedPb)
                            }
                        }
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(isActive ? UITheme.emerald.opacity(0.52) : (isExpanded ? UITheme.appleBlue.opacity(0.55) : UITheme.cardBorder), lineWidth: (isActive || isExpanded) ? 1.2 : 0.8)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 18)
            }
        }
    }
}

private struct MetaCompExpandedDrawerView: View {
    @ObservedObject var store: OverlayStateStore
    let comp: MetaCompRecord
    let curatedPlaybook: UserPlaybook?

    var body: some View {
        let steps = curatedPlaybook?.stages ?? comp.steps
        return VStack(alignment: .leading, spacing: 10) {
            Rectangle().fill(UITheme.cardBorder).frame(height: 1)

            if !steps.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("LỘ TRÌNH EARLY / MID / LATE GAME")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.6)
                        .foregroundColor(.white.opacity(0.55))

                    HStack(alignment: .top, spacing: 8) {
                        ForEach(steps.prefix(4)) { stp in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text("Lv.\(stp.targetLevel)")
                                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                        .foregroundColor(UITheme.accentCyan)
                                    Text(stp.stageHint)
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundColor(.white.opacity(0.52))
                                }
                                Text(UITheme.cleanText(stp.rollAction))
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundColor(.white.opacity(0.84))
                                    .lineLimit(1)
                                HStack(spacing: 3) {
                                    ForEach(stp.unitApis.prefix(6), id: \.self) { api in
                                        if let u = store.db.unitsByApi[api] {
                                            CachedRemoteImage(
                                                url: MetaDatabase.cdnUnitURL(apiName: api),
                                                fallbackText: u.nameVI,
                                                fallbackColor: UITheme.costColor(u.cost),
                                                size: 22,
                                                cornerRadius: 4
                                            )
                                            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(UITheme.costColor(u.cost).opacity(0.8), lineWidth: 0.9))
                                        }
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(9)
                            .background(UITheme.bgDark.opacity(0.85))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.6))
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }
            }

            if !comp.carries.isEmpty {
                HStack(spacing: 10) {
                    ForEach(comp.carries.prefix(3), id: \.unitApi) { carry in
                        HStack(spacing: 6) {
                            Text(carry.unitNameVI)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.white)
                            HStack(spacing: 3) {
                                ForEach(carry.itemsVI.prefix(3), id: \.self) { itVI in
                                    RecipeMiniPill(db: store.db, itemNameVI: itVI)
                                }
                            }
                        }
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(UITheme.bgDark.opacity(0.75))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.6))
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    Spacer()
                }
            }

            if let pb = curatedPlaybook {
                HStack(alignment: .top, spacing: 10) {
                    if !pb.commitWhen.isEmpty {
                        briefingBlock("Khi nào chốt bài", UITheme.emerald, pb.commitWhen.prefix(2).map { $0 })
                    }
                    if !pb.avoidWhen.isEmpty {
                        briefingBlock("Bẫy cần né", UITheme.crimson, pb.avoidWhen.prefix(2).map { $0 })
                    }
                    if !pb.unlockSecrets.isEmpty || !pb.positioningTips.isEmpty {
                        let tips = Array((pb.unlockSecrets + pb.positioningTips).prefix(2))
                        briefingBlock("Mở khóa & Xếp bài", UITheme.champagne, tips)
                    }
                }
            } else if comp.stageNotes != nil || !comp.augmentPriority.isEmpty || !comp.maxCapSwaps.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        if !comp.augmentPriority.isEmpty {
                            HStack(spacing: 5) {
                                Label("Ưu tiên Lõi:", systemImage: "sparkles")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(UITheme.champagne)
                                Text(comp.augmentPriority.map { AugmentCategoryPriority.labelVI(for: $0) }.joined(separator: " › "))
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundColor(.white)
                            }
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(UITheme.bgDark.opacity(0.8))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(UITheme.champagne.opacity(0.32), lineWidth: 0.6))
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        if !comp.carouselPriorityApis.isEmpty {
                            HStack(spacing: 4) {
                                Text("Đi chợ:")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(UITheme.accentCyan)
                                ForEach(comp.carouselPriorityApis.prefix(4), id: \.self) { api in
                                    CachedRemoteImage(url: MetaDatabase.cdnItemURL(apiName: api), fallbackText: api, size: 19, cornerRadius: 4)
                                }
                            }
                            .padding(.horizontal, 9).padding(.vertical, 4.5)
                            .background(UITheme.bgDark.opacity(0.8))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.6))
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        Spacer()
                    }

                    HStack(alignment: .top, spacing: 10) {
                        if let notes = comp.stageNotes {
                            briefingBlock("Kịch bản Stage 2 · Stage 3 · Stage 4", UITheme.accentCyan, [
                                "Stage 2: \(notes.stage2VI)",
                                "Stage 3: \(notes.stage3VI)",
                                "Stage 4: \(notes.stage4VI)"
                            ])
                        }
                        if !comp.maxCapSwaps.isEmpty {
                            let capLines = comp.maxCapSwaps.prefix(3).map { sw -> String in
                                let toNm = store.db.unitsByApi[sw.toUnitApi]?.nameVI ?? sw.toUnitApi
                                if sw.fromUnitApis.isEmpty { return "Lên Lv.9 kẹp thêm \(toNm)" }
                                let fromNm = sw.fromUnitApis.compactMap { store.db.unitsByApi[$0]?.nameVI }.joined(separator: "/")
                                return "Bỏ \(fromNm) ➔ Thay \(toNm)"
                            }
                            briefingBlock("Mở trần Cấp 9/10 (Max Cap)", UITheme.champagne, capLines)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
        .background(UITheme.sidebarBg)
    }

    private func briefingBlock(_ title: String, _ tint: Color, _ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 3.5) {
            Text(title)
                .font(.system(size: 10.5, weight: .bold))
                .foregroundColor(tint)
            ForEach(items, id: \.self) { line in
                Text("· \(UITheme.cleanText(line))")
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.84))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background(tint.opacity(0.08))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(tint.opacity(0.30), lineWidth: 0.6))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

// MARK: - TAB 0: Visual "Bài tủ của tôi"

struct VisualMyPlaybooksTab: View {
    @ObservedObject var store: OverlayStateStore
    @State private var pasteCodeText: String = ""
    @State private var selectedStageIdx: Int = 0
    @State private var costFilter: Int = 0
    @State private var unitSearch: String = ""

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Nhập bằng mã đội hình")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white.opacity(0.82))
                    HStack(spacing: 6) {
                        TextField("Dán mã 02...TFTSet19", text: $pasteCodeText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11, design: .monospaced))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5.5)
                            .background(Color.black.opacity(0.32))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.7))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                        Button(action: {
                            if store.importPlaybookFromCode(title: "", code: pasteCodeText, playstyle: .fast8, note: "") {
                                pasteCodeText = ""
                                selectedStageIdx = 0
                            }
                        }) {
                            Text("Thêm")
                                .font(.system(size: 11, weight: .semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5.5)
                                .background(UITheme.platinum)
                                .foregroundColor(.black)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(10)
                .background(UITheme.cardBg)
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.7))
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                HStack {
                    Text("BÀI TỦ ĐÃ LƯU")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.5)
                        .foregroundColor(.white.opacity(0.45))
                    Spacer()
                    Button(action: {
                        let fresh = UserPlaybook(
                            title: "Bài tự tạo #\(store.playbooks.count + 1)",
                            playstyle: .fast8,
                            stages: [
                                CompStepPlan(targetLevel: 4, title: "Cấp 4", stageHint: "2-1 → 2-4", levelAction: "2-1 lên Cấp 4", rollAction: "Tích lợi tức", unitApis: []),
                                CompStepPlan(targetLevel: 8, title: "Cấp 8+", stageHint: "4-2+", levelAction: "4-2 lên Cấp 8", rollAction: "Roll nâng 2★", rollTone: "allin", unitApis: [])
                            ]
                        )
                        store.savePlaybook(fresh, activate: true)
                        selectedStageIdx = 0
                    }) {
                        Label("Tạo mới", systemImage: "plus")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(UITheme.emerald)
                    }
                    .buttonStyle(.plain)
                }

                ScrollView {
                    VStack(spacing: 7) {
                        ForEach(store.playbooks) { pb in
                            let isActive = pb.id == store.activePlaybookId
                            let isEditing = store.editingPlaybook?.id == pb.id
                            let previewUnits = (pb.stages.last?.unitApis ?? []).prefix(6).compactMap { store.db.unitsByApi[$0] }

                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(pb.title)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    Spacer()
                                    Button(action: { store.activatePlaybook(id: pb.id, alsoCopyCode: true) }) {
                                        Text(isActive ? "Đang đánh" : "Chọn")
                                            .font(.system(size: 10, weight: .semibold))
                                            .padding(.horizontal, 7.5)
                                            .padding(.vertical, 3)
                                            .background(isActive ? UITheme.emerald.opacity(0.18) : Color.white.opacity(0.08))
                                            .foregroundColor(isActive ? UITheme.emerald : .white)
                                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }

                                HStack(spacing: 4) {
                                    ForEach(previewUnits) { u in
                                        CachedRemoteImage(
                                            url: MetaDatabase.cdnUnitURL(apiName: u.apiName),
                                            fallbackText: u.nameVI,
                                            fallbackColor: UITheme.costColor(u.cost),
                                            size: 27,
                                            cornerRadius: 5
                                        )
                                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(UITheme.costColor(u.cost).opacity(0.8), lineWidth: 1.2))
                                    }
                                    Spacer()
                                    Text(pb.playstyle.rawValue)
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundColor(.white.opacity(0.48))
                                }
                            }
                            .padding(9)
                            .background(isEditing ? Color.white.opacity(0.09) : UITheme.cardBg)
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(isEditing ? Color.white.opacity(0.28) : UITheme.cardBorder, lineWidth: isEditing ? 1 : 0.7)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .contentShape(Rectangle())
                            .onTapGesture {
                                store.editingPlaybook = pb
                                selectedStageIdx = max(0, pb.stages.count - 1)
                            }
                        }
                    }
                }
            }
            .padding(14)
            .frame(width: 288)

            Rectangle().fill(Color.white.opacity(0.075)).frame(width: 1)

            if let draft = store.editingPlaybook ?? store.playbooks.first {
                visualBuilderPane(draft: draft)
            }
        }
        .onAppear {
            if store.editingPlaybook == nil {
                store.editingPlaybook = store.activePlaybook
            }
        }
    }

    private func visualBuilderPane(draft: UserPlaybook) -> some View {
        let safeIdx = min(max(0, selectedStageIdx), max(0, draft.stages.count - 1))
        let stage = draft.stages[safeIdx]
        let stageUnits = stage.unitApis.compactMap { store.db.unitsByApi[$0] }
        let activeTraits = TeamCodeCodec.computeActiveNonUniqueTraits(unitApis: stage.unitApis, snapshot: store.db.snapshot)
        let unlocks = TeamCodeCodec.extractUnlockTasks(for: draft, snapshot: store.db.snapshot)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField("Tên bài tủ...", text: Binding(
                    get: { draft.title },
                    set: { v in var c = draft; c.title = v; store.editingPlaybook = c }
                ))
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.3))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.7))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                Picker("", selection: Binding(
                    get: { draft.playstyle },
                    set: { v in var c = draft; c.playstyle = v; store.editingPlaybook = c }
                )) {
                    ForEach(PlaystyleKind.allCases) { k in Text(k.rawValue).tag(k) }
                }
                .labelsHidden()
                .frame(width: 146)

                Button(action: {
                    store.savePlaybook(draft, activate: true)
                    let code = TeamCodeCodec.encode(unitApis: stage.unitApis, snapshot: store.db.snapshot)
                    store.copyRawCode(code, label: draft.title)
                }) {
                    Label("Lưu & Chép mã", systemImage: "doc.on.doc")
                        .font(.system(size: 11.5, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6.5)
                        .background(UITheme.platinum)
                        .foregroundColor(.black)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)

                Button(action: { store.deletePlaybook(id: draft.id) }) {
                    Image(systemName: "trash")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(UITheme.crimson)
                        .frame(width: 28, height: 28)
                        .background(UITheme.crimson.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Xóa bài tủ")
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 5) {
                    ForEach(Array(draft.stages.enumerated()), id: \.element.id) { idx, stg in
                        hubFilterPill(stg.stageHint.isEmpty ? "Bộ \(idx + 1)" : stg.stageHint, active: safeIdx == idx) {
                            selectedStageIdx = idx
                        }
                    }

                    Button(action: {
                        var c = draft
                        c.stages.append(CompStepPlan(targetLevel: 9, title: "Cấp 9", stageHint: "Stage 5+", levelAction: "Lên Cấp 9", rollAction: "Hoàn thiện 2★", unitApis: []))
                        store.editingPlaybook = c
                        selectedStageIdx = c.stages.count - 1
                    }) {
                        Label("Thêm bước", systemImage: "plus")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(.white.opacity(0.75))
                    }
                    .buttonStyle(.plain)

                    if draft.stages.count > 1 {
                        Button("Xóa bước") {
                            var c = draft
                            c.stages.remove(at: safeIdx)
                            store.editingPlaybook = c
                            selectedStageIdx = 0
                        }
                        .font(.system(size: 10.5))
                        .foregroundColor(UITheme.crimson.opacity(0.85))
                        .buttonStyle(.plain)
                    }

                    Spacer()

                    Text("\(stageUnits.count)/10 tướng (chạm để gỡ)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundColor(.white.opacity(0.45))
                }

                if stageUnits.isEmpty {
                    HStack {
                        Spacer()
                        Text("Chọn tướng ở lưới bên dưới để xếp vào đội hình")
                            .font(.system(size: 12))
                            .foregroundColor(.white.opacity(0.45))
                            .padding(.vertical, 20)
                        Spacer()
                    }
                } else {
                    HStack(spacing: 10) {
                        ForEach(stageUnits) { u in
                            let items = draft.resolvedItems(for: u.apiName, on: stage.unitApis, db: store.db)
                            Button(action: {
                                var c = draft
                                c.stages[safeIdx].unitApis.removeAll { $0 == u.apiName }
                                store.editingPlaybook = c
                            }) {
                                VisualUnitTile(unit: u, itemNamesVI: items, db: store.db, avatarSize: 48, showName: true)
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                    }
                }

                HStack(spacing: 8) {
                    TextField("Mốc vòng (VD: Cấp 8)", text: Binding(
                        get: { stage.stageHint },
                        set: { v in var c = draft; c.stages[safeIdx].stageHint = v; store.editingPlaybook = c }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11))
                    .frame(width: 175)

                    TextField("Ghi chú ngắn hiện trên Overlay...", text: Binding(
                        get: { stage.checklist.first ?? "" },
                        set: { v in
                            var c = draft
                            c.stages[safeIdx].checklist = v.isEmpty ? [] : [v]
                            store.editingPlaybook = c
                        }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11))
                }

                if !activeTraits.isEmpty || !unlocks.isEmpty {
                    HStack(spacing: 12) {
                        if !activeTraits.isEmpty {
                            Text("Hệ kích hoạt (\(activeTraits.count)): " + activeTraits.prefix(7).map { "\($0.name) \($0.count)" }.joined(separator: " · "))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundColor(UITheme.emerald)
                        }
                        Spacer()
                        if !unlocks.isEmpty {
                            Label("Mở khóa: " + unlocks.map(\.unitNameVI).joined(separator: ", "), systemImage: "lock.open.fill")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundColor(UITheme.champagne)
                        }
                    }
                }
            }
            .padding(12)
            .background(UITheme.cardBg)
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.7))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            if !draft.commitWhen.isEmpty || !draft.avoidWhen.isEmpty || !draft.unlockSecrets.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Label("Cẩm Nang Cao Thủ (\(draft.sources.joined(separator: " · ")))", systemImage: "star.circle.fill")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundColor(UITheme.champagne)
                            .lineLimit(1)
                        Spacer()
                    }
                    HStack(alignment: .top, spacing: 10) {
                        if let commit = draft.commitWhen.first {
                            Text("Chốt khi: \(commit)")
                                .font(.system(size: 10.5))
                                .foregroundColor(UITheme.emerald)
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if let trap = draft.avoidWhen.first {
                            Text("Tránh bẫy: \(trap)")
                                .font(.system(size: 10.5))
                                .foregroundColor(UITheme.crimson)
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if let unlock = draft.unlockSecrets.first {
                            Text("Mở khóa: \(unlock)")
                                .font(.system(size: 10.5))
                                .foregroundColor(UITheme.accentCyan)
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(UITheme.champagne.opacity(0.06))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(UITheme.champagne.opacity(0.32), lineWidth: 0.7))
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }

            HStack(spacing: 6) {
                ForEach([0, 1, 2, 3, 4, 5, 7], id: \.self) { cst in
                    hubFilterPill(cst == 0 ? "Tất cả" : "\(cst) vàng", active: costFilter == cst) { costFilter = cst }
                }
                Spacer()
                MacSearchField("Tìm tướng hoặc tộc hệ...", text: $unitSearch, width: 205)
            }

            ScrollView {
                let q = MetaDatabase.normalize(unitSearch)
                let units = store.db.snapshot.units
                    .filter { costFilter == 0 || $0.cost == costFilter }
                    .filter { q.isEmpty || (store.db.unitSearchHaystackByApi[$0.apiName]?.contains(q) ?? false) }
                    .sorted { ($0.cost, $0.nameVI) < ($1.cost, $1.nameVI) }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 68), spacing: 8)], spacing: 10) {
                    ForEach(units) { u in
                        let selected = stage.unitApis.contains(u.apiName)
                        Button(action: {
                            var c = draft
                            if selected {
                                c.stages[safeIdx].unitApis.removeAll { $0 == u.apiName }
                            } else if c.stages[safeIdx].unitApis.count < 10 {
                                c.stages[safeIdx].unitApis.append(u.apiName)
                            } else {
                                store.showToast("Tối đa 10 tướng trên bàn")
                            }
                            store.editingPlaybook = c
                        }) {
                            VisualUnitTile(
                                unit: u,
                                db: store.db,
                                isInShop: selected,
                                highlightLabel: "✓",
                                avatarSize: 48,
                                showName: true
                            )
                            .opacity(selected ? 1.0 : 0.88)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding(14)
    }
}

// MARK: - TAB 2: Visual Units & Unlock Conditions

struct VisualUnitsTab: View {
    @ObservedObject var store: OverlayStateStore
    @State private var costFilter: Int = 0
    @State private var onlyUnlockable: Bool = false
    @State private var search: String = ""
    @State private var expandedUnitApi: String? = nil

    var filtered: [UnitRecord] {
        let q = MetaDatabase.normalize(search)
        return store.db.snapshot.units.filter { u in
            (costFilter == 0 || u.cost == costFilter)
            && (!onlyUnlockable || u.isUnlockable)
            && (q.isEmpty || (store.db.unitSearchHaystackByApi[u.apiName]?.contains(q) ?? false))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                ForEach([0, 1, 2, 3, 4, 5, 7], id: \.self) { cst in
                    hubFilterPill(cst == 0 ? "Mọi giá" : "\(cst) vàng", active: costFilter == cst) { costFilter = cst }
                }
                Toggle(isOn: $onlyUnlockable) {
                    Label("Tướng mở khóa", systemImage: "lock.open")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(UITheme.champagne)
                }
                .toggleStyle(.checkbox)
                .padding(.leading, 6)
                Spacer()
                MacSearchField("Tìm tên tướng, hệ, điều kiện...", text: $search, width: 230)
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)

            ScrollView {
                LazyVStack(spacing: 7) {
                    ForEach(filtered) { u in
                        let isExpanded = expandedUnitApi == u.apiName
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 12) {
                                TierBadgeView(tier: u.tier, size: 28)

                                CachedRemoteImage(
                                    url: MetaDatabase.cdnUnitURL(apiName: u.apiName),
                                    fallbackText: u.nameVI,
                                    fallbackColor: UITheme.costColor(u.cost),
                                    size: 46,
                                    cornerRadius: 8
                                )
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(UITheme.costColor(u.cost).opacity(0.85), lineWidth: 1.5))

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 8) {
                                        Text("\(u.nameVI) (\(u.cost)v)")
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundColor(.white)
                                        Text(u.traitsVI.joined(separator: " · "))
                                            .font(.system(size: 11))
                                            .foregroundColor(.white.opacity(0.55))
                                        if let bestDelta = u.itemDeltas.first {
                                            let sign = bestDelta.delta <= 0 ? "" : "+"
                                            Text("Δ \(sign)\(String(format: "%.2f", bestDelta.delta))")
                                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                                .padding(.horizontal, 5).padding(.vertical, 1.5)
                                                .background((bestDelta.delta <= 0 ? UITheme.emerald : UITheme.crimson).opacity(0.16))
                                                .foregroundColor(bestDelta.delta <= 0 ? UITheme.emerald : UITheme.crimson)
                                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                        }
                                    }
                                    if let cond = u.unlockVI, !cond.isEmpty {
                                        Label("Mở khóa\(u.unlockLevel != nil ? " (Cấp \(u.unlockLevel!)+)" : ""): \(cond)", systemImage: "lock.open.fill")
                                            .font(.system(size: 10.5, weight: .medium))
                                            .foregroundColor(UITheme.emerald)
                                    }
                                }

                                Spacer()

                                HStack(spacing: 5) {
                                    ForEach(u.bestItemsVI.prefix(5), id: \.self) { itName in
                                        CachedRemoteImage(
                                            url: store.db.itemIconURL(forNameVI: itName),
                                            fallbackText: itName,
                                            fallbackColor: UITheme.champagne,
                                            size: 27,
                                            cornerRadius: 5
                                        )
                                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.7))
                                        .help(itName)
                                    }
                                }

                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("TB \(String(format: "%.2f", u.avgPlacement))")
                                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                        .foregroundColor(.white)
                                    Text("Top4 \(String(format: "%.0f%%", u.top4Rate)) · Win \(String(format: "%.1f%%", u.winRate))")
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundColor(.white.opacity(0.52))
                                }
                                .frame(width: 138, alignment: .trailing)

                                if !u.itemDeltas.isEmpty || !u.itemTrios.isEmpty || u.curatedBIS != nil {
                                    Button(action: {
                                        expandedUnitApi = isExpanded ? nil : u.apiName
                                    }) {
                                        HStack(spacing: 3) {
                                            Text("BIS & Δ")
                                                .font(.system(size: 10, weight: .semibold))
                                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                                .font(.system(size: 9))
                                        }
                                        .padding(.horizontal, 8).padding(.vertical, 4)
                                        .background(isExpanded ? UITheme.appleBlue : UITheme.surfaceSubtle)
                                        .foregroundColor(.white)
                                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            if isExpanded {
                                UnitConditionalDeltaDrawer(db: store.db, unit: u)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(UITheme.cardBg)
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(isExpanded ? UITheme.appleBlue.opacity(0.65) : UITheme.cardBorder, lineWidth: isExpanded ? 0.9 : 0.6))
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 18)
            }
        }
    }
}

// MARK: - TAB 3: Visual Items & Recipe Lookup

struct VisualItemsTab: View {
    @ObservedObject var store: OverlayStateStore
    @State private var categoryFilter: String = "Tất cả"
    @State private var selectedCompVI: String = "Tất cả"
    @State private var search: String = ""

    var filtered: [ItemRecord] {
        let q = MetaDatabase.normalize(search)
        let list = store.db.snapshot.items.filter { it in
            (categoryFilter == "Tất cả" || it.category == categoryFilter)
            && (selectedCompVI == "Tất cả" || it.compositionVI.contains(selectedCompVI))
            && (q.isEmpty || (store.db.itemSearchHaystackByApi[it.apiName]?.contains(q) ?? false))
        }
        if categoryFilter != "Tất cả" {
            let order = ["S": 0, "A": 1, "B": 2, "C": 3]
            return list.sorted { a, b in
                let pa = order[a.proTier ?? ""] ?? 9
                let pb = order[b.proTier ?? ""] ?? 9
                if pa != pb { return pa < pb }
                return a.avgPlacement < b.avgPlacement
            }
        }
        return list
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                hubFilterPill("Mọi mảnh", active: selectedCompVI == "Tất cả") { selectedCompVI = "Tất cả" }

                ForEach(MetaDatabase.componentNameMap, id: \.api) { comp in
                    let active = selectedCompVI == comp.nameVI
                    Button(action: {
                        selectedCompVI = active ? "Tất cả" : comp.nameVI
                    }) {
                        HStack(spacing: 4) {
                            CachedRemoteImage(
                                url: MetaDatabase.cdnItemURL(apiName: comp.api),
                                fallbackText: comp.shortLabel,
                                fallbackColor: UITheme.amber,
                                size: 20,
                                cornerRadius: 4
                            )
                            Text(comp.shortLabel)
                                .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                                .foregroundColor(.white)
                        }
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 4)
                        .background(active ? UITheme.surfaceSelected : UITheme.surfaceSubtle)
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(active ? Color.white.opacity(0.28) : UITheme.cardBorder, lineWidth: 0.6))
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help("Lọc trang bị từ \(comp.nameVI)")
                }

                Spacer()
                MacSearchField("Tìm trang bị...", text: $search, width: 175)
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)

            HStack(spacing: 6) {
                ForEach(["Tất cả", "Trang Bị Ghép", "Ấn Tộc Hệ", "Tạo Tác / Đặc Biệt", "Ánh Sáng"], id: \.self) { cat in
                    hubFilterPill(cat, active: categoryFilter == cat) { categoryFilter = cat }
                }
            }
            .padding(.horizontal, 18)

            ScrollView {
                LazyVStack(spacing: 7) {
                    ForEach(filtered) { it in
                        HStack(spacing: 12) {
                            TierBadgeView(tier: it.tier, size: 28)

                            CachedRemoteImage(
                                url: MetaDatabase.cdnItemURL(apiName: it.apiName),
                                fallbackText: it.nameVI,
                                fallbackColor: UITheme.champagne,
                                size: 40,
                                cornerRadius: 7
                            )
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.8))

                            if it.compositionVI.count == 2 {
                                HStack(spacing: 4) {
                                    Text("=").foregroundColor(.white.opacity(0.35))
                                    CachedRemoteImage(url: store.db.itemIconURL(forNameVI: it.compositionVI[0]), fallbackText: it.compositionVI[0], size: 22, cornerRadius: 4)
                                    Text("+").font(.system(size: 10, weight: .semibold)).foregroundColor(.white.opacity(0.45))
                                    CachedRemoteImage(url: store.db.itemIconURL(forNameVI: it.compositionVI[1]), fallbackText: it.compositionVI[1], size: 22, cornerRadius: 4)
                                }
                                .frame(width: 80)
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(it.nameVI)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(.white)
                                    if let pro = it.proTier {
                                        Text("PRO \(pro)")
                                            .font(.system(size: 8.5, weight: .black, design: .monospaced))
                                            .padding(.horizontal, 5).padding(.vertical, 1.5)
                                            .background(UITheme.tierColor(pro).opacity(0.20))
                                            .foregroundColor(UITheme.tierColor(pro))
                                            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(UITheme.tierColor(pro).opacity(0.45), lineWidth: 0.6))
                                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                    }
                                }
                                if !it.descVI.isEmpty {
                                    Text(it.descVI)
                                        .font(.system(size: 11))
                                        .foregroundColor(.white.opacity(0.55))
                                        .lineLimit(1)
                                }
                            }

                            Spacer()

                            HStack(spacing: 5) {
                                ForEach(it.topHoldersVI.compactMap { store.db.unitsByNameVI[$0] }) { holder in
                                    CachedRemoteImage(
                                        url: MetaDatabase.cdnUnitURL(apiName: holder.apiName),
                                        fallbackText: holder.nameVI,
                                        fallbackColor: UITheme.costColor(holder.cost),
                                        size: 30,
                                        cornerRadius: 6
                                    )
                                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(UITheme.costColor(holder.cost).opacity(0.85), lineWidth: 1.2))
                                    .help("Hợp: \(holder.nameVI)")
                                }
                            }

                            VStack(alignment: .trailing, spacing: 2) {
                                Text("TB \(String(format: "%.2f", it.avgPlacement))")
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .foregroundColor(.white)
                                Text("Top4 \(String(format: "%.0f%%", it.top4Rate))")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.52))
                            }
                            .frame(width: 84, alignment: .trailing)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(UITheme.cardBg)
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.6))
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 18)
            }
        }
    }
}

// MARK: - TAB 4: Visual Augments Tier List

struct VisualAugmentsTab: View {
    @ObservedObject var store: OverlayStateStore
    @State private var tierFilter: String = "Tất cả"
    @State private var rarityFilter: String = "Tất cả"
    @State private var roundFilter: String = "Tất cả"
    @State private var search: String = ""

    private var activeStageQuery: String? {
        roundFilter == "Tất cả" ? nil : roundFilter
    }

    var filtered: [AugmentRecord] {
        let q = MetaDatabase.normalize(search)
        let stageQ = activeStageQuery
        let tierOrder = ["S": 0, "A": 1, "B": 2, "C": 3, "D": 4]
        return store.db.snapshot.augments.filter { a in
            let eff = a.effectiveTier(forStage: stageQ)
            return (tierFilter == "Tất cả" || eff == tierFilter)
                && (rarityFilter == "Tất cả" || a.rarity == rarityFilter)
                && (roundFilter == "Tất cả" || a.rounds.isEmpty || a.rounds.contains(roundFilter))
                && (q.isEmpty || (store.db.augmentSearchHaystackByApi[a.apiName]?.contains(q) ?? false))
        }.sorted { a, b in
            let ta = tierOrder[a.effectiveTier(forStage: stageQ)] ?? 9
            let tb = tierOrder[b.effectiveTier(forStage: stageQ)] ?? 9
            if ta != tb { return ta < tb }
            return a.nameVI < b.nameVI
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                ForEach(["Tất cả", "S", "A", "B", "C", "D"], id: \.self) { t in
                    hubFilterPill(t == "Tất cả" ? "Mọi hạng" : "Hạng \(t)", active: tierFilter == t) { tierFilter = t }
                }
                Divider().frame(height: 16).overlay(Color.white.opacity(0.1))
                ForEach([("Tất cả", "Mọi bậc"), ("Silver", "Bạc"), ("Gold", "Vàng"), ("Prismatic", "Kim cương")], id: \.0) { (raw, lbl) in
                    hubFilterPill(lbl, active: rarityFilter == raw) { rarityFilter = raw }
                }
                Divider().frame(height: 16).overlay(Color.white.opacity(0.1))
                ForEach(["Tất cả", "2-1", "3-2", "4-2"], id: \.self) { r in
                    hubFilterPill(r == "Tất cả" ? "Mọi vòng" : "Vòng \(r)", active: roundFilter == r) { roundFilter = r }
                }
                Spacer()
                MacSearchField("Tìm tên lõi...", text: $search, width: 200)
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)

            ScrollView {
                LazyVStack(spacing: 7) {
                    ForEach(filtered) { aug in
                        let effTier = aug.effectiveTier(forStage: activeStageQuery)
                        HStack(spacing: 12) {
                            TierBadgeView(tier: effTier, size: 28)

                            CachedRemoteImage(
                                url: MetaDatabase.cdnAugmentURL(apiName: aug.apiName),
                                fallbackText: aug.nameVI,
                                fallbackColor: UITheme.indigo,
                                size: 36,
                                cornerRadius: 7
                            )

                            VStack(alignment: .leading, spacing: 2.5) {
                                HStack(spacing: 7) {
                                    Text(aug.nameVI)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(.white)
                                    let rb = UITheme.rarityBadge(aug.rarity)
                                    Text(rb.0)
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundColor(rb.1)
                                    if !aug.rounds.isEmpty {
                                        Text("Vòng \(aug.rounds.joined(separator: ", "))")
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundColor(.white.opacity(0.45))
                                    }
                                    ForEach(["2-1", "3-2", "4-2"], id: \.self) { stg in
                                        if let stTier = aug.stageTiers[stg] {
                                            Text("\(stg): \(stTier)")
                                                .font(.system(size: 8.8, weight: .bold, design: .monospaced))
                                                .padding(.horizontal, 4.5).padding(.vertical, 1)
                                                .background(UITheme.tierColor(stTier).opacity(0.16))
                                                .foregroundColor(UITheme.tierColor(stTier))
                                                .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                                        }
                                    }
                                }
                                Text(aug.descVI)
                                    .font(.system(size: 11.5))
                                    .foregroundColor(.white.opacity(0.62))
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(UITheme.cardBg)
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.6))
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 18)
            }
        }
    }
}

@MainActor
private func hubFilterPill(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Text(title)
            .font(.system(size: 11, weight: active ? .semibold : .medium))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 9.5)
            .padding(.vertical, 4.5)
            .background(active ? UITheme.surfaceSelected : UITheme.surfaceSubtle)
            .foregroundColor(active ? .white : .white.opacity(0.68))
            .overlay(RoundedRectangle(cornerRadius: 6.5, style: .continuous).strokeBorder(active ? Color.white.opacity(0.24) : UITheme.cardBorder, lineWidth: 0.6))
            .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
    }
    .buttonStyle(.plain)
}

// MARK: - TAB 5: AI Flex Line Finder

struct VisualFlexFinderTab: View {
    @ObservedObject var store: OverlayStateStore
    @State private var cachedMatches: [FlexCompMatch] = []

    private var flexInputKey: String {
        "\(store.db.snapshot.syncedAtISO)|\(store.flexSelectedComponents.joined(separator: "|"))#\(store.telemetry.matchedAugments.map(\.apiName).joined(separator: ","))#\(store.telemetry.shopUnits.map(\.apiName).joined(separator: ","))#\(store.effectiveContestedCompIds.sorted().joined(separator: ","))"
    }

    private func recomputeMatches() {
        cachedMatches = FlexLineFinder.rankComps(
            componentsVI: store.flexSelectedComponents,
            augments: store.telemetry.matchedAugments,
            shopUnits: store.telemetry.shopUnits,
            db: store.db,
            limit: 8,
            contestedCompIds: store.effectiveContestedCompIds
        )
    }

    var body: some View {
        let matches = cachedMatches

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Chọn mảnh đồ đang cầm trên hàng chờ")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(.white)
                    Text("Thuật toán phân hoạch mảnh rời không trùng, kết hợp Lõi và Shop OCR để xếp hạng bài có EV cao nhất.")
                        .font(.system(size: 11.5))
                        .foregroundColor(.white.opacity(0.55))
                }
                Spacer()
                if !store.flexSelectedComponents.isEmpty {
                    Button("Xóa hết mảnh đồ") { store.flexSelectedComponents.removeAll() }
                        .buttonStyle(.bordered)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)

            HStack(spacing: 8) {
                ForEach(MetaDatabase.componentNameMap, id: \.api) { comp in
                    Button(action: { store.addFlexComponent(comp.nameVI) }) {
                        VStack(spacing: 4) {
                            CachedRemoteImage(
                                url: MetaDatabase.cdnItemURL(apiName: comp.api),
                                fallbackText: comp.shortLabel,
                                fallbackColor: UITheme.amber,
                                size: 28,
                                cornerRadius: 6
                            )
                            Text(comp.shortLabel)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundColor(.white.opacity(0.88))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(UITheme.cardBg)
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.6))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18)

            if !store.flexSelectedComponents.isEmpty {
                HStack(spacing: 8) {
                    Text("Đang giữ:")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.white.opacity(0.62))
                    ForEach(Array(store.flexSelectedComponents.enumerated()), id: \.offset) { idx, name in
                        Button(action: { store.removeFlexComponent(at: idx) }) {
                            HStack(spacing: 4) {
                                CachedRemoteImage(url: store.db.itemIconURL(forNameVI: name), fallbackText: name, fallbackColor: UITheme.amber, size: 17, cornerRadius: 4)
                                Text(name).font(.system(size: 10.5, weight: .medium)).foregroundColor(.white)
                                Image(systemName: "xmark").font(.system(size: 8.5, weight: .semibold)).foregroundColor(.white.opacity(0.5))
                            }
                            .padding(.horizontal, 7).padding(.vertical, 4)
                            .background(UITheme.surfaceSubtle)
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.6))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                .padding(.horizontal, 18)
            }

            if let topMatch = matches.first, let carousel = topMatch.carouselPriorityVI, store.hasProAccess {
                HStack(spacing: 8) {
                    Image(systemName: "target")
                        .font(.system(size: 12))
                        .foregroundColor(UITheme.champagne)
                    Text("Đi chợ ưu tiên cho \(topMatch.comp.title): \(carousel)")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(.white)
                    Spacer()
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(UITheme.champagne.opacity(0.10))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(UITheme.champagne.opacity(0.32), lineWidth: 0.7))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .padding(.horizontal, 18)
            }

            ScrollView {
                LazyVStack(spacing: 9) {
                    ForEach(Array(matches.enumerated()), id: \.element.id) { idx, m in
                        if idx == 0 && !store.hasProAccess {
                            HStack(spacing: 12) {
                                VStack(spacing: 2) {
                                    Text("\(m.matchScore)%")
                                        .font(.system(size: 15, weight: .bold, design: .monospaced))
                                        .foregroundColor(UITheme.champagne)
                                    Text("TOP #1")
                                        .font(.system(size: 8.5, weight: .semibold))
                                        .foregroundColor(UITheme.champagne.opacity(0.85))
                                }
                                .frame(width: 56, height: 50)
                                .background(UITheme.champagne.opacity(0.14))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(UITheme.champagne.opacity(0.35), lineWidth: 0.7))
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                                VStack(alignment: .leading, spacing: 3) {
                                    Label("Phương án #1 EV cao nhất (Pro Solver)", systemImage: "lock.fill")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(UITheme.champagne)
                                    Text("Hiển thị tổ hợp ghép đồ không trùng mảnh và ưu tiên nhặt mảnh Đi Chợ cho trận này.")
                                        .font(.system(size: 11))
                                        .foregroundColor(.white.opacity(0.65))
                                }
                                Spacer()
                                Button(action: { store.unlockFreeProMatchSession() }) {
                                    Text(store.remainingFreeProSessionsToday > 0
                                         ? "Mở trận này (\(store.remainingFreeProSessionsToday)/3 Free)"
                                         : "Nâng cấp Pro")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .padding(.horizontal, 13)
                                        .padding(.vertical, 8)
                                        .background(UITheme.platinum)
                                        .foregroundColor(.black)
                                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(14)
                            .background(UITheme.champagne.opacity(0.07))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(UITheme.champagne.opacity(0.38), lineWidth: 0.9))
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        } else {
                            HStack(spacing: 12) {
                                VStack(spacing: 1.5) {
                                    Text("\(m.matchScore)%")
                                        .font(.system(size: 15, weight: .bold, design: .monospaced))
                                        .foregroundColor(m.matchScore >= 75 ? UITheme.emerald : .white)
                                    Text("Khớp")
                                        .font(.system(size: 8.5, weight: .medium))
                                        .foregroundColor(.white.opacity(0.55))
                                }
                                .frame(width: 54, height: 50)
                                .background(m.matchScore >= 75 ? UITheme.emerald.opacity(0.14) : UITheme.surfaceSubtle)
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(m.matchScore >= 75 ? UITheme.emerald.opacity(0.35) : UITheme.cardBorder, lineWidth: 0.7))
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text("[\(m.comp.tier) · \(m.comp.difficulty(db: store.db).shortBadge)] \(m.comp.title)")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundColor(.white)
                                        Text("TB \(String(format: "%.2f", m.comp.avgPlacement)) · Top4 \(Int(m.comp.top4Rate.rounded()))%")
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundColor(.white.opacity(0.55))
                                    }
                                    Text(UITheme.cleanText(m.reasonVI) + (m.carouselPriorityVI.map { " · Đi chợ: \($0)" } ?? ""))
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundColor(UITheme.emerald)

                                    HStack(spacing: 5) {
                                        ForEach(m.comp.unitApis.prefix(8), id: \.self) { api in
                                            if let u = store.db.unitsByApi[api] {
                                                CachedRemoteImage(
                                                    url: MetaDatabase.cdnUnitURL(apiName: api),
                                                    fallbackText: u.nameVI,
                                                    fallbackColor: UITheme.costColor(u.cost),
                                                    size: 25,
                                                    cornerRadius: 5
                                                )
                                            }
                                        }
                                        if !m.craftableBiSItemsVI.isEmpty {
                                            Divider().frame(height: 16)
                                            ForEach(m.craftableBiSItemsVI.prefix(4), id: \.self) { it in
                                                RecipeMiniPill(db: store.db, itemNameVI: it)
                                            }
                                        }
                                    }
                                }

                                Spacer()

                                Button(action: { store.useMetaCompImmediately(m.comp) }) {
                                    Label("Chốt & Chép mã", systemImage: "play.fill")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7.5)
                                        .background(UITheme.platinum)
                                        .foregroundColor(.black)
                                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(12)
                            .background(UITheme.cardBg)
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.6))
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 18)
            }
        }
        .onAppear { recomputeMatches() }
        .onChange(of: flexInputKey) { _, _ in recomputeMatches() }
    }
}

// MARK: - TAB 6: Post-Game 5-Axis GPI Forensics

struct VisualPostGameCoachTab: View {
    @ObservedObject var store: OverlayStateStore
    @State private var scopeAllHistory: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Nhật ký ván đấu từ TFTEoGStats.json")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(.white)
                    Text("Thống kê toàn bộ lịch sử đã ghi nhận và đồng bộ trực tiếp hồ sơ Mùa 19 theo Riot ID.")
                        .font(.system(size: 11.5))
                        .foregroundColor(.white.opacity(0.55))
                }
                Spacer()
                TextField("Riot ID (Tên#TAG)...", text: $store.preferredRiotName)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 175)

                Button(action: { store.syncPersonalRiotSeasonProfile() }) {
                    Label(store.isSyncingPersonalRiot ? "Đang đồng bộ..." : "Đồng bộ Riot M19", systemImage: "person.badge.shield.checkmark")
                        .font(.system(size: 11.5, weight: .semibold))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(UITheme.champagne.opacity(0.22))
                        .foregroundColor(UITheme.champagne)
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(UITheme.champagne.opacity(0.55), lineWidth: 0.7))
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(store.isSyncingPersonalRiot)

                Button(action: { store.reloadPostGameStatsFromDisk(silent: false) }) {
                    Label("Đọc TFTEoGStats.json", systemImage: "arrow.clockwise")
                        .font(.system(size: 11.5, weight: .semibold))
                        .padding(.horizontal, 11).padding(.vertical, 6)
                        .background(UITheme.platinum)
                        .foregroundColor(.black)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)

                if !store.postGameHistory.isEmpty {
                    Button(action: {
                        Task { await store.pushPostGameProfileToWeb() }
                    }) {
                        Label(store.isSyncingWebGPI ? "Đang đồng bộ..." : "Mở trên Web GPI", systemImage: "arrow.up.right.square")
                            .font(.system(size: 11.5, weight: .semibold))
                            .padding(.horizontal, 11).padding(.vertical, 6)
                            .background(UITheme.appleBlue)
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isSyncingWebGPI)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)

            if let synced = store.personalSyncedRiotProfile {
                HStack(spacing: 12) {
                    if let embStr = synced.tierEmblemUrl, let embUrl = URL(string: embStr) {
                        CachedRemoteImage(url: embUrl, fallbackText: synced.rankShortBadge, size: 36, cornerRadius: 6)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("Riot Mùa 19: \(synced.riotId)")
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundColor(.white)
                            Text(synced.rankLabel)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(UITheme.champagne.opacity(0.16))
                                .foregroundColor(UITheme.champagne)
                                .clipShape(Capsule())
                        }
                        Text("Cả Mùa 19: \(synced.seasonStats.games) trận · Hạng TB #\(String(format: "%.2f", synced.seasonStats.avgPlace)) · Top 4 \(String(format: "%.1f", synced.seasonStats.top4Rate))% · Vô Địch \(String(format: "%.1f", synced.seasonStats.winRate))%")
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.78))
                    }
                    Spacer()
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(UITheme.cardBg)
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(UITheme.champagne.opacity(0.38), lineWidth: 0.7))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .padding(.horizontal, 18)
            }

            if store.postGameHistory.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "chart.xyaxis.line")
                        .font(.system(size: 28, weight: .light))
                        .foregroundColor(.white.opacity(0.28))
                    Text("Chưa có báo cáo sau trận nào được lưu.")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(.white)
                    Text("Sau khi hoàn thành trận ĐTCL, bấm 'Đọc TFTEoGStats.json' hoặc nhập Riot ID phía trên rồi bấm 'Đồng bộ Riot M19'.")
                        .font(.system(size: 11.5))
                        .foregroundColor(.white.opacity(0.55))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    let summary = store.matchAnalyticsSummary
                    let profile = scopeAllHistory ? store.personalStatsProfile : store.recentPersonalStatsProfile
                    LazyVStack(spacing: 10) {
                        if summary.totalGames > 0 {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(scopeAllHistory ? "PHONG ĐỘ TOÀN BỘ LỊCH SỬ ĐÃ LƯU" : "PHONG ĐỘ 20 TRẬN GẦN NHẤT")
                                        .font(.system(size: 10.5, weight: .bold))
                                        .foregroundColor(.white.opacity(0.65))
                                    Spacer()
                                    Picker("", selection: $scopeAllHistory) {
                                        Text("Toàn Bộ (\(store.personalStatsProfile.gamesCount))").tag(true)
                                        Text("20 Gần Nhất").tag(false)
                                    }
                                    .pickerStyle(.segmented)
                                    .frame(width: 240)
                                }

                                HStack(spacing: 10) {
                                    sqlMetricTile(scopeAllHistory ? "Toàn Bộ Lịch Sử" : "20 Trận Gần Nhất", "\(profile.gamesCount)", UITheme.accentCyan)
                                    sqlMetricTile("Hạng TB", String(format: "%.2f", profile.avgPlacement), profile.avgPlacement <= 4.0 ? UITheme.emerald : UITheme.champagne)
                                    sqlMetricTile("Top 4%", String(format: "%.1f%%", profile.top4Rate), UITheme.emerald)
                                    sqlMetricTile("Thắng Top 1%", String(format: "%.1f%%", profile.winRate), UITheme.champagne)
                                    sqlMetricTile("GPI TB", "\(profile.avgGPI.overall) / 100", UITheme.indigo)
                                }

                                HStack(spacing: 10) {
                                    if let bestPB = profile.topPlaybookTitle {
                                        Label("Bài tủ ổn định: \(bestPB)", systemImage: "crown.fill")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundColor(UITheme.champagne)
                                    }
                                    Spacer()
                                    Text(profile.primaryLeakVI)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundColor(.white.opacity(0.75))
                                }
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(UITheme.cardBg)
                                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.6))
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                        }

                        ForEach(store.postGameHistory) { report in
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 12) {
                                    TierBadgeView(tier: report.grade, size: 40)

                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 8) {
                                            Text("TOP #\(report.placement)")
                                                .font(.system(size: 14.5, weight: .bold, design: .monospaced))
                                                .foregroundColor(report.placement <= 4 ? UITheme.emerald : UITheme.amber)
                                            Text("· \(report.playbookTitle)")
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundColor(.white)
                                            if report.isRanked {
                                                Text("Xếp hạng")
                                                    .font(.system(size: 9.5, weight: .medium))
                                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                                    .background(UITheme.indigo.opacity(0.22))
                                                    .foregroundColor(.white.opacity(0.9))
                                                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                            }
                                        }
                                        Text("\(report.playerName) · \(report.durationMinutes) phút · Trận #\(report.id)")
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundColor(.white.opacity(0.52))
                                    }
                                    Spacer()
                                }

                                if !report.boardUnits.isEmpty {
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 8) {
                                            ForEach(report.boardUnits) { u in
                                                VStack(spacing: 2.5) {
                                                    CachedRemoteImage(
                                                        url: MetaDatabase.cdnUnitURL(apiName: u.apiName),
                                                        fallbackText: u.nameVI,
                                                        fallbackColor: UITheme.costColor(u.cost),
                                                        size: 35,
                                                        cornerRadius: 6
                                                    )
                                                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(UITheme.costColor(u.cost).opacity(0.85), lineWidth: 1.2))
                                                    Text("\(String(repeating: "★", count: u.starLevel)) \(u.nameVI)")
                                                        .font(.system(size: 9.5, weight: .semibold))
                                                        .foregroundColor(u.starLevel >= 2 ? UITheme.champagne : .white.opacity(0.8))
                                                        .lineLimit(1)
                                                    if !u.itemsVI.isEmpty {
                                                        HStack(spacing: 2) {
                                                            ForEach(Array(u.itemsVI.prefix(3).enumerated()), id: \.offset) { _, itVI in
                                                                CachedRemoteImage(
                                                                    url: store.db.itemIconURL(forNameVI: itVI),
                                                                    fallbackText: itVI,
                                                                    fallbackColor: UITheme.amber,
                                                                    size: 13.5,
                                                                    cornerRadius: 3
                                                                )
                                                                .help(itVI)
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                if store.hasProAccess {
                                    if let gpi = report.gpi {
                                        PostGameGPIStripView(gpi: gpi)
                                    }
                                    VStack(alignment: .leading, spacing: 4) {
                                        ForEach(report.coachInsightsVI, id: \.self) { insight in
                                            Text("· \(UITheme.cleanText(insight))")
                                                .font(.system(size: 11.5))
                                                .foregroundColor(.white.opacity(0.86))
                                        }
                                    }
                                    if !report.lobbyStandings.isEmpty {
                                        LobbyStandingsCompactTable(standings: report.lobbyStandings, db: store.db)
                                    }
                                } else {
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Label("Chẩn đoán 5 trục GPI & Lỗi rò rỉ vàng (Pro)", systemImage: "lock.fill")
                                                .font(.system(size: 11.5, weight: .semibold))
                                                .foregroundColor(UITheme.champagne)
                                            Text("Mở khóa để xem điểm Kinh tế, Nhịp cấp, Độ chuẩn đồ và lượng vàng lãi bị thất thoát.")
                                                .font(.system(size: 10.5))
                                                .foregroundColor(.white.opacity(0.65))
                                        }
                                        Spacer()
                                        Button(action: { store.unlockFreeProMatchSession() }) {
                                            Text(store.remainingFreeProSessionsToday > 0
                                                 ? "Xem miễn phí (\(store.remainingFreeProSessionsToday)/3)"
                                                 : "Mở khóa Pro")
                                                .font(.system(size: 11, weight: .semibold))
                                                .padding(.horizontal, 11).padding(.vertical, 6)
                                                .background(UITheme.platinum)
                                                .foregroundColor(.black)
                                                .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(10)
                                    .background(UITheme.champagne.opacity(0.08))
                                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(UITheme.champagne.opacity(0.35), lineWidth: 0.7))
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                            }
                            .padding(14)
                            .background(UITheme.cardBg)
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.7))
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 18)
                }
            }
        }
    }

    private func sqlMetricTile(_ label: String, _ value: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(.white.opacity(0.55))
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .monospaced))
                .foregroundColor(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(UITheme.cardBg)
        .overlay(RoundedRectangle(cornerRadius: 8.5, style: .continuous).strokeBorder(tint.opacity(0.32), lineWidth: 0.7))
        .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
    }
}

// MARK: - TAB 7: Cloud Pro License Activation

struct VisualProLicenseTab: View {
    @ObservedObject var store: OverlayStateStore
    @State private var inputKey: String = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        Label(
                            store.licenseStatus?.isValid == true ? "Bản quyền Pro đang hoạt động" : "Kích hoạt bản quyền Pro",
                            systemImage: store.licenseStatus?.isValid == true ? "checkmark.seal.fill" : "key.fill"
                        )
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(store.licenseStatus?.isValid == true ? UITheme.emerald : .white)

                        Text("Mua gói Pro trên Web Portal để nhận mã TFTP-... và quản lý giới hạn máy Mac kích hoạt.")
                            .font(.system(size: 11.5))
                            .foregroundColor(.white.opacity(0.62))
                    }
                    Spacer()
                    Button(action: { store.openWebPortal() }) {
                        Label("Mở Web Portal", systemImage: "globe")
                            .font(.system(size: 11.5, weight: .semibold))
                            .padding(.horizontal, 13)
                            .padding(.vertical, 7.5)
                            .background(UITheme.platinum)
                            .foregroundColor(.black)
                            .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
                .background(UITheme.cardBg)
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.7))
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))

                if !store.isProLicensed {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Label("Dùng thử hàng ngày: Còn \(store.remainingFreeProSessionsToday)/3 lượt hôm nay", systemImage: "sparkles")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundColor(UITheme.champagne)
                            Text("Mỗi ngày bạn có 3 phiên dùng thử Full 5 thuật toán Pro miễn phí (40 phút/phiên).")
                                .font(.system(size: 11.5))
                                .foregroundColor(.white.opacity(0.65))
                        }
                        Spacer()
                        Button(action: { store.unlockFreeProMatchSession() }) {
                            Text(store.isProTrialActiveNow ? "Đang bật Pro (40p)" : (store.remainingFreeProSessionsToday > 0 ? "Bật Pro trận này" : "Hết lượt hôm nay"))
                                .font(.system(size: 11.5, weight: .semibold))
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(store.isProTrialActiveNow ? UITheme.emerald.opacity(0.18) : (store.remainingFreeProSessionsToday > 0 ? UITheme.platinum : Color.white.opacity(0.08)))
                                .foregroundColor(store.isProTrialActiveNow ? UITheme.emerald : (store.remainingFreeProSessionsToday > 0 ? .black : .white.opacity(0.45)))
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(store.remainingFreeProSessionsToday == 0 && !store.isProTrialActiveNow)
                    }
                    .padding(14)
                    .background(UITheme.champagne.opacity(0.07))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(UITheme.champagne.opacity(0.32), lineWidth: 0.7))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                if let lic = store.licenseStatus, lic.isValid {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Gói hiện tại: \(lic.planName)")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(UITheme.emerald)
                            Spacer()
                            Text("\(lic.activeDevices)/\(lic.maxDevices) máy Mac")
                                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                .foregroundColor(.white.opacity(0.75))
                        }
                        Text(lic.licenseKey)
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundColor(UITheme.champagne)
                        Text(lic.expiresAt != nil ? "Hết hạn: \(lic.expiresAt!)" : "Thời hạn: Vĩnh viễn (Lifetime)")
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.58))
                        Button("Gỡ khỏi máy Mac này") {
                            store.deactivateLocalLicense()
                        }
                        .buttonStyle(.bordered)
                        .tint(.red)
                    }
                    .padding(16)
                    .background(UITheme.emerald.opacity(0.08))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(UITheme.emerald.opacity(0.35), lineWidth: 0.8))
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Nhập mã kích hoạt (TFTP-XXXX-XXXX-XXXX-XXXX)")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(.white)

                    TextField("TFTP-XXXX-XXXX-XXXX-XXXX", text: $inputKey)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))

                    HStack(spacing: 10) {
                        Text("Máy chủ Web:")
                            .font(.system(size: 11.5))
                            .foregroundColor(.white.opacity(0.55))
                        TextField("http://tftoverlay.189.31.41.118.sslip.io", text: $store.cloudServerURL)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 280)
                    }

                    Button(action: {
                        Task { await store.activateLicenseKey(inputKey) }
                    }) {
                        Text(store.isActivatingLicense ? "Đang xác thực..." : "Kích hoạt bản quyền")
                            .font(.system(size: 12.5, weight: .semibold))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(UITheme.platinum)
                            .foregroundColor(.black)
                            .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isActivatingLicense || inputKey.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(16)
                .background(UITheme.cardBg)
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.7))
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .padding(18)
        }
    }
}

private struct PostGameGPIStripView: View {
    let gpi: PostGameGPIScores

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Chỉ số GPI 5 trục · \(gpi.overall)/100")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white.opacity(0.9))
                Spacer()
            }
            HStack(spacing: 8) {
                gpiAxisChip("Kinh tế", score: gpi.economy)
                gpiAxisChip("Nhịp cấp", score: gpi.tempo)
                gpiAxisChip("Chuẩn đồ", score: gpi.itemization)
                gpiAxisChip("Nâng sao", score: gpi.upgrade)
                gpiAxisChip("Giữ máu", score: gpi.survivability)
            }
        }
        .padding(9)
        .background(Color.black.opacity(0.24))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.6))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func gpiAxisChip(_ label: String, score: Int) -> some View {
        let barColor: Color = score >= 80 ? UITheme.emerald : (score >= 60 ? UITheme.amber : UITheme.crimson)
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label).font(.system(size: 9.5, weight: .medium)).foregroundColor(.white.opacity(0.68))
                Spacer()
                Text("\(score)").font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundColor(barColor)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2).fill(Color.white.opacity(0.08))
                    RoundedRectangle(cornerRadius: 2).fill(barColor).frame(width: geo.size.width * CGFloat(score) / 100.0)
                }
            }
            .frame(height: 4.5)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct UnitConditionalDeltaDrawer: View {
    let db: MetaDatabase
    let unit: UnitRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Rectangle().fill(UITheme.cardBorder).frame(height: 1)

            if let bis = unit.curatedBIS, !bis.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Label("BIS 4 TẦNG THÁCH ĐẤU (TFTACADEMY)", systemImage: "crown.fill")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundColor(UITheme.champagne)
                        if !bis.roleVI.isEmpty {
                            Text("· \(bis.roleVI)")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundColor(UITheme.accentCyan)
                        }
                    }

                    HStack(alignment: .top, spacing: 10) {
                        if !bis.coreCraftablesVI.isEmpty {
                            bisLayerBlock("Đúc Chuẩn (3 Món)", items: bis.coreCraftablesVI, tint: UITheme.champagne)
                        }
                        if !bis.flexCraftablesVI.isEmpty {
                            bisLayerBlock("Đồ Linh Hoạt", items: bis.flexCraftablesVI, tint: UITheme.emerald)
                        }
                        if !bis.radiantsVI.isEmpty {
                            bisLayerBlock("Đập Ánh Sáng", items: bis.radiantsVI, tint: Color(red: 0.78, green: 0.52, blue: 0.96))
                        }
                        if !bis.artifactsVI.isEmpty {
                            bisLayerBlock("Tạo Tác Ornn", items: bis.artifactsVI, tint: UITheme.accentCyan)
                        }
                    }
                }
                .padding(8)
                .background(UITheme.bgDark.opacity(0.65))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(UITheme.champagne.opacity(0.28), lineWidth: 0.6))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            HStack(alignment: .top, spacing: 14) {
                if !unit.itemDeltas.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("CHỈ SỐ DELTA (Δ) ĐỒ THEO TƯỚNG · TACTICS.TOOLS")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundColor(.white.opacity(0.6))
                        ForEach(unit.itemDeltas.prefix(6), id: \.nameVI) { d in
                            let sign = d.delta <= 0 ? "" : "+"
                            let col = d.delta <= -0.25 ? UITheme.emerald : (d.delta > 0.15 ? UITheme.crimson : UITheme.champagne)
                            HStack(spacing: 7) {
                                CachedRemoteImage(url: db.itemIconURL(forNameVI: d.nameVI), fallbackText: d.nameVI, size: 20, cornerRadius: 4)
                                Text(d.nameVI)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(.white)
                                if d.isSlammableEarly {
                                    Text("Slam sớm")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .padding(.horizontal, 4.5).padding(.vertical, 1)
                                        .background(UITheme.accentCyan.opacity(0.18))
                                        .foregroundColor(UITheme.accentCyan)
                                        .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                                } else if d.delta > 0.15 {
                                    Text("Bẫy")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .padding(.horizontal, 4.5).padding(.vertical, 1)
                                        .background(UITheme.crimson.opacity(0.18))
                                        .foregroundColor(UITheme.crimson)
                                        .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                                }
                                Spacer()
                                Text("TB \(String(format: "%.2f", d.avgPlacement))")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.55))
                                Text("\(sign)\(String(format: "%.2f", d.delta))")
                                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                    .foregroundColor(col)
                                    .frame(width: 48, alignment: .trailing)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if !unit.itemTrios.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("BỘ 3 ĐỒ CHUẨN CHỨNG THỰC (TRIOS)")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundColor(.white.opacity(0.6))
                        ForEach(Array(unit.itemTrios.enumerated()), id: \.offset) { idx, trio in
                            HStack(spacing: 6) {
                                Text("#\(idx + 1)")
                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                    .foregroundColor(UITheme.champagne)
                                ForEach(trio, id: \.self) { itName in
                                    CachedRemoteImage(url: db.itemIconURL(forNameVI: itName), fallbackText: itName, size: 22, cornerRadius: 4.5)
                                        .help(itName)
                                }
                                Text(trio.joined(separator: " + "))
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.white.opacity(0.85))
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(UITheme.sidebarBg)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.top, 4)
    }

    private func bisLayerBlock(_ title: String, items: [String], tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 8.8, weight: .bold))
                .foregroundColor(tint)
            VStack(alignment: .leading, spacing: 3) {
                ForEach(items.prefix(4), id: \.self) { itName in
                    HStack(spacing: 4) {
                        CachedRemoteImage(url: db.itemIconURL(forNameVI: itName), fallbackText: itName, size: 17, cornerRadius: 3.5)
                        Text(itName)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundColor(.white.opacity(0.88))
                            .lineLimit(1)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct LobbyStandingsCompactTable: View {
    let standings: [EoGLobbyOpponent]
    let db: MetaDatabase

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("SOI BỂ CẢ 8 NHÀ TRONG PHÒNG (TỪ TFTEOGSTATS)")
                .font(.system(size: 9.5, weight: .bold))
                .foregroundColor(.white.opacity(0.62))

            ForEach(standings) { opp in
                HStack(spacing: 8) {
                    Text("#\(opp.placement)")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundColor(opp.isMe ? UITheme.champagne : (opp.placement <= 4 ? UITheme.emerald : .white.opacity(0.6)))
                        .frame(width: 24, alignment: .leading)

                    Text(opp.playerName + (opp.isMe ? " (Bạn)" : ""))
                        .font(.system(size: 10.5, weight: opp.isMe ? .bold : .medium))
                        .foregroundColor(opp.isMe ? UITheme.champagne : .white)
                        .frame(width: 145, alignment: .leading)
                        .lineLimit(1)

                    HStack(spacing: 3) {
                        ForEach(opp.units.prefix(7)) { u in
                            CachedRemoteImage(url: MetaDatabase.cdnUnitURL(apiName: u.apiName), fallbackText: u.nameVI, size: 19, cornerRadius: 4)
                                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(u.starLevel >= 3 ? UITheme.champagne : Color.clear, lineWidth: 1))
                                .help("\(String(repeating: "★", count: u.starLevel)) \(u.nameVI)")
                        }
                    }

                    Spacer()

                    if !opp.contestedUnitsVI.isEmpty {
                        Text("Tranh: \(opp.contestedUnitsVI.prefix(2).joined(separator: ", ")) (\(opp.contestedCopiesCount))")
                            .font(.system(size: 9.5, weight: .semibold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(UITheme.crimson.opacity(0.18))
                            .foregroundColor(UITheme.crimson)
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                }
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(opp.isMe ? UITheme.champagne.opacity(0.08) : UITheme.sidebarBg.opacity(0.75))
                .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
            }
        }
        .padding(9)
        .background(Color.black.opacity(0.22))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.6))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct VisualPlayerLookupTab: View {
    @ObservedObject var store: OverlayStateStore
    @State private var searchInput: String = ""
    @State private var subTab: Int = 1 // 0 = Player Profile, 1 = Regional Leaderboard (default to live BXH!)
    @State private var lbSearch: String = ""
    @State private var lbTierFilter: String = "all"
    @State private var lbScopePatch: Bool = false
    @State private var profileAnalyticsTab: Int = 0
    @State private var showAllMatches: Bool = false

    private let regions = ["VN2", "KR", "TW2", "SG2", "NA1", "EUW1", "JP1", "OC1"]
    private let fallbackFeatured = ["SSC Inusaki#giang", "IS GIN#NPH", "SSC MeoM3o#3636"]

    private func rankTierColor(_ tier: String) -> Color {
        switch tier.uppercased() {
        case "CHALLENGER": return UITheme.champagne
        case "GRANDMASTER": return Color(red: 0.976, green: 0.451, blue: 0.25)
        case "MASTER": return Color(red: 0.753, green: 0.337, blue: 1.0)
        case "DIAMOND": return UITheme.accentCyan
        case "EMERALD": return UITheme.emerald
        case "GOLD": return UITheme.champagne
        case "SILVER": return Color(white: 0.74)
        default: return Color(white: 0.62)
        }
    }

    private func hexUnitBadge(_ apiName: String, nameVI: String, iconUrl: String?, itemNamesVI: [String] = [], isThreeStar: Bool = false, size: CGFloat = 28) -> AnyView {
        if let rec = store.db.unitsByApi[apiName]
            ?? store.db.snapshot.units.first(where: { $0.apiName.caseInsensitiveCompare(apiName) == .orderedSame }) {
            return AnyView(
                VisualUnitTile(
                    unit: rec,
                    itemNamesVI: itemNamesVI,
                    db: store.db,
                    avatarSize: size,
                    showName: false,
                    isThreeStar: isThreeStar
                )
            )
        }
        return AnyView(
            CachedRemoteImage(url: iconUrl.flatMap(URL.init(string:)), fallbackText: nameVI, size: size, cornerRadius: 5)
                .clipShape(HexagonShape())
                .overlay(HexagonShape().strokeBorder(Color.white.opacity(0.24), lineWidth: 1))
                .help(nameVI)
        )
    }

    var body: some View {
        let chipIds: [String] = {
            if let entries = store.playerLeaderboard?.entries, !entries.isEmpty {
                return Array(entries.prefix(3).map(\.riotId))
            }
            return fallbackFeatured
        }()

        VStack(alignment: .leading, spacing: 12) {
            // Search & Quick Bar
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Picker("", selection: $store.playerLookupRegion) {
                        ForEach(regions, id: \.self) { r in
                            Text(r).tag(r)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 82)

                    TextField("Nhập Tên Riot#TAG (VD: SSC Inusaki#giang, SSC MeoM3o#3636)...", text: $searchInput)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit {
                            subTab = 0
                            store.lookupPlayerInHub(region: store.playerLookupRegion, riotId: searchInput)
                        }

                    Button(action: {
                        subTab = 0
                        store.lookupPlayerInHub(region: store.playerLookupRegion, riotId: searchInput)
                    }) {
                        Text(store.isLoadingPlayerProfile ? "Đang tìm..." : "Tra cứu")
                            .font(.system(size: 11.5, weight: .bold))
                            .padding(.horizontal, 14).padding(.vertical, 6)
                            .background(UITheme.champagne)
                            .foregroundColor(UITheme.bgDark)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isLoadingPlayerProfile)
                }

                HStack(spacing: 6) {
                    Picker("", selection: $subTab) {
                        Text("Hồ sơ & Lịch sử Mùa 19").tag(0)
                        Text("BXH Thách Đấu (\(store.playerLookupRegion))").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 340)

                    Spacer()

                    if !store.preferredRiotName.isEmpty {
                        quickChip("★ \(store.preferredRiotName)") {
                            searchInput = store.preferredRiotName
                            subTab = 0
                            store.lookupPlayerInHub(region: store.playerLookupRegion, riotId: store.preferredRiotName)
                        }
                    }
                    ForEach(chipIds, id: \.self) { rid in
                        quickChip(rid) {
                            searchInput = rid
                            subTab = 0
                            store.lookupPlayerInHub(region: store.playerLookupRegion, riotId: rid)
                        }
                    }
                }
            }
            .padding(12)
            .background(UITheme.cardBg)
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.7))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            if subTab == 1 {
                leaderboardBody
            } else {
                profileBody
            }
        }
        .padding(18)
        .onAppear {
            if store.playerLookupProfile != nil {
                subTab = 0
            }
            if searchInput.isEmpty {
                searchInput = store.playerLookupQuery.isEmpty ? store.preferredRiotName : store.playerLookupQuery
            }
            if store.playerLeaderboard == nil {
                store.loadLeaderboardInHub(region: store.playerLookupRegion)
            }
        }
        .onChange(of: store.playerLookupProfile?.riotId) { _, nextId in
            if nextId != nil { subTab = 0 }
        }
        .onChange(of: store.playerLookupRegion) { _, nextReg in
            store.loadLeaderboardInHub(region: nextReg)
        }
    }

    private func quickChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(UITheme.sidebarBg)
                .foregroundColor(UITheme.accentCyan)
                .overlay(Capsule().strokeBorder(UITheme.cardBorder, lineWidth: 0.6))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var profileBody: some View {
        if store.isLoadingPlayerProfile {
            ProgressView("Đang tải hồ sơ Mùa 19 cho \(searchInput)...")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = store.playerLookupError {
            Text(err)
                .font(.system(size: 12))
                .foregroundColor(UITheme.crimson)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(UITheme.crimson.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        } else if let prof = store.playerLookupProfile {
            let tierCol = rankTierColor(prof.tier)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // Header Summary
                    HStack(spacing: 12) {
                        ZStack(alignment: .bottom) {
                            CachedRemoteImage(
                                url: prof.summonerIconUrl.flatMap(URL.init(string:)),
                                fallbackText: String(prof.gameName.prefix(2)),
                                size: 48,
                                cornerRadius: 10
                            )
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(tierCol.opacity(0.85), lineWidth: 1.5))

                            Text(prof.rankShortBadge)
                                .font(.system(size: 8.5, weight: .black, design: .monospaced))
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(UITheme.bgDark.opacity(0.96))
                                .foregroundColor(tierCol)
                                .overlay(Capsule().strokeBorder(tierCol.opacity(0.75), lineWidth: 0.7))
                                .clipShape(Capsule())
                                .offset(y: 5)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                if let embStr = prof.tierEmblemUrl, let embUrl = URL(string: embStr) {
                                    CachedRemoteImage(url: embUrl, fallbackText: prof.rankShortBadge, size: 22, cornerRadius: 4)
                                }
                                Text(prof.riotId)
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundColor(.white)
                                Text(prof.rankLabel)
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 7).padding(.vertical, 2)
                                    .background(tierCol.opacity(0.16))
                                    .foregroundColor(tierCol)
                                    .overlay(Capsule().strokeBorder(tierCol.opacity(0.5), lineWidth: 0.7))
                                    .clipShape(Capsule())
                                Text(prof.region)
                                    .font(.system(size: 10, weight: .bold))
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(UITheme.accentCyan.opacity(0.16))
                                    .foregroundColor(UITheme.accentCyan)
                                    .clipShape(Capsule())
                                if let lr = prof.localRank, lr.rank > 0 {
                                    Text("#\(lr.rank) \(prof.region)")
                                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(UITheme.emerald.opacity(0.16))
                                        .foregroundColor(UITheme.emerald)
                                        .clipShape(Capsule())
                                }
                                if let otp = prof.otpComp {
                                    Text("OTP: \(otp.title)")
                                        .font(.system(size: 10, weight: .bold))
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(UITheme.amber.opacity(0.18))
                                        .foregroundColor(UITheme.amber)
                                        .clipShape(Capsule())
                                }
                            }
                            Text("\(prof.source) · Toàn Mùa 19: \(prof.seasonStats.games) trận (đã phân tích \(prof.matches.count) trận)")
                                .font(.system(size: 11))
                                .foregroundColor(.white.opacity(0.62))
                        }
                        Spacer()
                        Button("← BXH") { subTab = 1 }
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(UITheme.sidebarBg)
                            .foregroundColor(.white.opacity(0.85))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .buttonStyle(.plain)
                        Button("Mở Web") { store.openWebPlayerProfile(region: prof.region, riotId: prof.riotId) }
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(UITheme.sidebarBg)
                            .foregroundColor(UITheme.accentCyan)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .buttonStyle(.plain)
                    }
                    .padding(12)
                    .background(UITheme.cardBg)
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(UITheme.cardBorder, lineWidth: 0.7))
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                    if let pastSets = prof.pastSetRanks, !pastSets.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                Text("Mùa trước:")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(.white.opacity(0.55))
                                ForEach(pastSets) { ps in
                                    HStack(spacing: 4) {
                                        Text(ps.setLabel)
                                            .font(.system(size: 10))
                                            .foregroundColor(.white.opacity(0.68))
                                        Text(ps.shortBadge)
                                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                                            .foregroundColor(rankTierColor(ps.tier))
                                    }
                                    .padding(.horizontal, 7).padding(.vertical, 3)
                                    .background(UITheme.sidebarBg)
                                    .clipShape(RoundedRectangle(cornerRadius: 5))
                                }
                            }
                        }
                    }

                    // Full-Season KPI 4-up (matches BXH 1:1)
                    HStack(spacing: 10) {
                        kpiMiniBox("Hạng TB Mùa 19", "#\(String(format: "%.2f", prof.seasonStats.avgPlace))", color: prof.seasonStats.avgPlace <= 4.1 ? UITheme.emerald : .white)
                        kpiMiniBox("Top 4% Cả Mùa", "\(String(format: "%.1f", prof.seasonStats.top4Rate))%", color: UITheme.emerald)
                        kpiMiniBox("Vô Địch% Cả Mùa", "\(String(format: "%.1f", prof.seasonStats.winRate))%", color: UITheme.champagne)
                        kpiMiniBox("Tổng Trận M19", "\(prof.seasonStats.games) trận", color: UITheme.accentCyan)
                    }

                    // Recent 20 Match Strip + Subtab Picker
                    HStack(spacing: 10) {
                        if !prof.matches.isEmpty {
                            HStack(spacing: 3.5) {
                                Text("20T:")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(.white.opacity(0.6))
                                ForEach(prof.matches.prefix(20)) { m in
                                    let pCol: Color = m.placement == 1 ? UITheme.champagne : (m.placement <= 4 ? UITheme.emerald : .white.opacity(0.45))
                                    Text("#\(m.placement)")
                                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                        .frame(width: 21, height: 20)
                                        .background(m.placement == 1 ? UITheme.champagne.opacity(0.2) : (m.placement <= 4 ? UITheme.emerald.opacity(0.14) : UITheme.sidebarBg))
                                        .foregroundColor(pCol)
                                        .clipShape(RoundedRectangle(cornerRadius: 4))
                                }
                                Text("· TB #\(String(format: "%.2f", prof.recentStats.avgPlace))")
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.75))
                            }
                            .padding(8)
                            .background(UITheme.cardBg)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }

                        Spacer()

                        Picker("", selection: $profileAnalyticsTab) {
                            Text("Lịch sử (\(prof.matches.count))").tag(0)
                            Text("Tướng Toàn Mùa (\(prof.topUnits.count))").tag(1)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 260)
                    }

                    if !prof.insightsVI.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(prof.insightsVI, id: \.self) { line in
                                Text(line)
                                    .font(.system(size: 11.5))
                                    .foregroundColor(.white.opacity(0.86))
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(UITheme.cardBg)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }

                    if profileAnalyticsTab == 1 {
                        if prof.topUnits.isEmpty {
                            Text("Chưa có thống kê tướng Mùa 19.")
                                .font(.system(size: 12))
                                .foregroundColor(.white.opacity(0.7))
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(UITheme.cardBg)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        } else {
                            VStack(spacing: 6) {
                                ForEach(prof.topUnits) { u in
                                    HStack(spacing: 10) {
                                        hexUnitBadge(u.apiName, nameVI: u.nameVI, iconUrl: u.iconUrl, size: 30)
                                        Text(u.nameVI)
                                            .font(.system(size: 12.5, weight: .bold))
                                            .foregroundColor(.white)
                                        Spacer()
                                        Text("\(u.games ?? 0) trận")
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundColor(.white.opacity(0.7))
                                        Text("Top 4: \(String(format: "%.1f", u.top4Rate ?? 0))%")
                                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                                            .foregroundColor(UITheme.emerald)
                                        Text("TB #\(String(format: "%.2f", u.avgPlace ?? 4.5))")
                                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                                            .foregroundColor((u.avgPlace ?? 4.5) <= 4.1 ? UITheme.champagne : .white.opacity(0.8))
                                    }
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(UITheme.cardBg)
                                    .clipShape(RoundedRectangle(cornerRadius: 7))
                                }
                            }
                        }
                    } else if prof.matches.isEmpty {
                        Text("Tài khoản này chưa có trận ĐTCL Mùa 19 nào được ghi nhận gần đây.")
                            .font(.system(size: 12))
                            .foregroundColor(.white.opacity(0.7))
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(UITheme.cardBg)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    } else {
                        let visibleMatches = showAllMatches ? prof.matches : Array(prof.matches.prefix(15))
                        ForEach(visibleMatches) { match in
                            matchRowView(match)
                        }
                        if prof.matches.count > 15 {
                            Button(showAllMatches ? "Thu gọn danh sách ▴" : "Xem tất cả \(prof.matches.count) trận Mùa 19 ▾") {
                                showAllMatches.toggle()
                            }
                            .font(.system(size: 11.5, weight: .bold))
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(UITheme.sidebarBg)
                            .foregroundColor(UITheme.champagne)
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text("Tra cứu bất kỳ kỳ thủ ĐTCL Mùa 19 theo Riot ID (VD: SSC Inusaki#giang, SSC MeoM3o#3636) hoặc mở BXH Thách Đấu ngay trong app.")
                    .font(.system(size: 12.5))
                    .foregroundColor(.white.opacity(0.72))
                Text("Mẹo: Khi đang trong game, nhấn ⌥K rồi gõ trực tiếp Tên#TAG để mở nhanh hồ sơ.")
                    .font(.system(size: 11.5))
                    .foregroundColor(UITheme.accentCyan)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(UITheme.cardBg)
            .clipShape(RoundedRectangle(cornerRadius: 9))
        }
    }

    private func kpiMiniBox(_ label: String, _ value: String, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 15, weight: .heavy, design: .monospaced))
                .foregroundColor(color)
            Text(label)
                .font(.system(size: 10))
                .foregroundColor(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(UITheme.cardBg)
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(UITheme.cardBorder, lineWidth: 0.6))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func matchRowView(_ match: CloudPlayerMatch) -> some View {
        let placeColor: Color = match.placement == 1 ? UITheme.champagne : (match.placement <= 4 ? UITheme.emerald : UITheme.crimson)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("#\(match.placement)")
                    .font(.system(size: 16, weight: .black, design: .monospaced))
                    .foregroundColor(placeColor)
                Text("Lv.\(match.level)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.white.opacity(0.65))
                if let stage = match.stageLabel, !stage.isEmpty {
                    Text(stage)
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundColor(UITheme.accentCyan)
                }
            }
            .frame(width: 56, alignment: .leading)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(match.compTitle)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                    if let gold = match.boardGold, gold > 0 {
                        Text("\(gold)v")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 5).padding(.vertical, 1.5)
                            .background(UITheme.champagne.opacity(0.14))
                            .foregroundColor(UITheme.champagne)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    if let diff = match.lpDiff {
                        Text(diff >= 0 ? "+\(diff) LP" : "\(diff) LP")
                            .font(.system(size: 9.5, weight: .heavy, design: .monospaced))
                            .padding(.horizontal, 5).padding(.vertical, 1.5)
                            .background((diff >= 0 ? UITheme.emerald : UITheme.crimson).opacity(0.16))
                            .foregroundColor(diff >= 0 ? UITheme.emerald : UITheme.crimson)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                }
                HStack(spacing: 5) {
                    ForEach(match.units.prefix(9)) { u in
                        hexUnitBadge(
                            u.apiName,
                            nameVI: u.nameVI,
                            iconUrl: u.iconUrl,
                            itemNamesVI: u.items.map(\.nameVI),
                            isThreeStar: u.tier >= 3,
                            size: 28
                        )
                    }
                }
            }
            Spacer()

            if let cid = match.compId {
                Button("Ghim bài") {
                    store.pinCompByIdOrPlaybook(cid, alsoCopyCode: true)
                }
                .font(.system(size: 10.5, weight: .bold))
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(UITheme.champagne)
                .foregroundColor(UITheme.bgDark)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .buttonStyle(.plain)
            } else if let code = match.teamCode, !code.isEmpty {
                Button("Chép mã") {
                    store.copyRawCode(code, label: match.compTitle)
                }
                .font(.system(size: 10.5, weight: .semibold))
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(UITheme.sidebarBg)
                .foregroundColor(.white)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .buttonStyle(.plain)
            }
        }
        .padding(10)
        .background(UITheme.cardBg)
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(UITheme.cardBorder, lineWidth: 0.6))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private var leaderboardBody: some View {
        if store.isLoadingLeaderboard && store.playerLeaderboard == nil {
            ProgressView("Đang tải BXH \(store.playerLookupRegion)...")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = store.playerLeaderboardError, store.playerLeaderboard == nil {
            VStack(spacing: 10) {
                Text(err).font(.system(size: 12)).foregroundColor(UITheme.crimson)
                Button("Thử tải lại BXH \(store.playerLookupRegion)") {
                    store.loadLeaderboardInHub(region: store.playerLookupRegion, forceRefresh: true)
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let lb = store.playerLeaderboard {
            let filteredEntries = lb.entries.filter { e in
                let tierOk = lbTierFilter == "all" || e.tier.uppercased() == lbTierFilter
                let scopeOk = !lbScopePatch || (e.patchGames ?? 0) > 0
                let q = lbSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let searchOk = q.isEmpty
                    || e.riotId.lowercased().contains(q)
                    || e.topUnits.contains { $0.nameVI.lowercased().contains(q) }
                return tierOk && scopeOk && searchOk
            }
            let top3 = filteredEntries.prefix(3)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    TextField("Lọc tên kỳ thủ hoặc tướng tủ...", text: $lbSearch)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 195)

                    Picker("", selection: $lbScopePatch) {
                        Text("Toàn Mùa").tag(false)
                        Text("Patch 19.1b").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 160)

                    Picker("", selection: $lbTierFilter) {
                        Text("Tất cả").tag("all")
                        Text("TĐ").tag("CHALLENGER")
                        Text("ĐCT").tag("GRANDMASTER")
                        Text("CT").tag("MASTER")
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 185)

                    Spacer()

                    if let cuts = lb.thresholds, cuts.count >= 2, cuts[0] > 0 {
                        Text("Mốc TĐ: \(cuts[0]) LP · ĐCT: \(cuts[1]) LP")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundColor(.white.opacity(0.65))
                    }

                    Button(store.isLoadingLeaderboard ? "Đang tải..." : "Làm mới") {
                        store.loadLeaderboardInHub(region: store.playerLookupRegion, forceRefresh: true)
                    }
                    .font(.system(size: 10.5, weight: .semibold))
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(UITheme.sidebarBg)
                    .foregroundColor(UITheme.accentCyan)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .buttonStyle(.plain)
                }

                if lbTierFilter == "all" && lbSearch.isEmpty && top3.count == 3 {
                    HStack(spacing: 8) {
                        ForEach(Array(top3)) { e in
                            let tCol = rankTierColor(e.tier)
                            Button(action: {
                                searchInput = e.riotId
                                subTab = 0
                                store.lookupPlayerInHub(region: e.region, riotId: e.riotId)
                            }) {
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack {
                                        Text(e.rankNum == 1 ? "👑 #1" : (e.rankNum == 2 ? "🥈 #2" : "🥉 #3"))
                                            .font(.system(size: 11, weight: .black))
                                            .foregroundColor(e.rankNum == 1 ? UITheme.champagne : .white.opacity(0.8))
                                        Spacer()
                                        if let embStr = e.rankEmblemUrl, let embUrl = URL(string: embStr) {
                                            CachedRemoteImage(url: embUrl, fallbackText: e.tier, size: 22, cornerRadius: 4)
                                        }
                                        Text("\(e.lp) LP")
                                            .font(.system(size: 12, weight: .black, design: .monospaced))
                                            .foregroundColor(tCol)
                                    }
                                    Text(e.riotId)
                                        .font(.system(size: 12.5, weight: .bold))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    let dGames = lbScopePatch ? (e.patchGames ?? e.games) : e.games
                                    let dT4 = lbScopePatch ? (e.patchTop4Rate ?? e.top4Rate) : e.top4Rate
                                    let dWin = lbScopePatch ? (e.patchWinRate ?? e.winRate) : e.winRate
                                    HStack(spacing: 4) {
                                        Text("\(dGames)T · \(String(format: "%.1f", dT4))% T4 · \(String(format: "%.1f", dWin))% W")
                                            .font(.system(size: 10))
                                            .foregroundColor(UITheme.emerald)
                                        Spacer()
                                        ForEach(e.topUnits.prefix(3)) { u in
                                            hexUnitBadge(u.apiName, nameVI: u.nameVI, iconUrl: u.iconUrl, size: 22)
                                        }
                                    }
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(UITheme.cardBg)
                                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(e.rankNum == 1 ? UITheme.champagne.opacity(0.55) : UITheme.cardBorder, lineWidth: 0.9))
                                .clipShape(RoundedRectangle(cornerRadius: 9))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(filteredEntries) { entry in
                            let tCol = rankTierColor(entry.tier)
                            HStack(spacing: 10) {
                                Text("#\(entry.rankNum)")
                                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                    .foregroundColor(entry.rankNum <= 3 ? UITheme.champagne : .white.opacity(0.7))
                                    .frame(width: 34, alignment: .leading)
                                Text(entry.riotId)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(.white)
                                    .frame(width: 170, alignment: .leading)
                                    .lineLimit(1)
                                Text(entry.rankLabel)
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 7).padding(.vertical, 2.5)
                                    .background(tCol.opacity(0.14))
                                    .foregroundColor(tCol)
                                    .clipShape(RoundedRectangle(cornerRadius: 5))
                                    .frame(width: 148, alignment: .leading)
                                HStack(spacing: 5) {
                                    let dT4 = lbScopePatch ? (entry.patchTop4Rate ?? entry.top4Rate) : entry.top4Rate
                                    Text("\(String(format: "%.1f", dT4))%")
                                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                        .foregroundColor(UITheme.emerald)
                                        .frame(width: 44, alignment: .trailing)
                                    GeometryReader { geo in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(Color.white.opacity(0.08))
                                            Capsule().fill(UITheme.emerald)
                                                .frame(width: max(4, geo.size.width * min(1, dT4 / 100.0)))
                                        }
                                    }
                                    .frame(width: 46, height: 5)
                                }
                                HStack(spacing: 4) {
                                    ForEach(entry.topUnits.prefix(4)) { u in
                                        hexUnitBadge(u.apiName, nameVI: u.nameVI, iconUrl: u.iconUrl, size: 22)
                                    }
                                }
                                Spacer()
                                Button("Soi hồ sơ") {
                                    searchInput = entry.riotId
                                    subTab = 0
                                    store.lookupPlayerInHub(region: entry.region, riotId: entry.riotId)
                                }
                                .font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(UITheme.sidebarBg)
                                .foregroundColor(UITheme.accentCyan)
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(UITheme.cardBg)
                            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(UITheme.cardBorder.opacity(0.6), lineWidth: 0.5))
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                        }
                    }
                }
            }
        } else {
            Button("Tải BXH \(store.playerLookupRegion)") {
                store.loadLeaderboardInHub(region: store.playerLookupRegion)
            }
            .buttonStyle(.borderedProminent)
        }
    }
}
