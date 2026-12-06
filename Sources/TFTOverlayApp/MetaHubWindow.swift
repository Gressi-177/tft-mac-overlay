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

        let rect = NSRect(x: 90, y: 80, width: 1120, height: 740)
        let win = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "Kho Đội Hình Meta & Bài Tủ ĐTCL"
        win.minSize = NSSize(width: 940, height: 620)
        win.isReleasedWhenClosed = false
        win.appearance = NSAppearance(named: .darkAqua)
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
        VStack(spacing: 0) {
            topNavigationHeader

            Divider().background(Color.white.opacity(0.12))

            Group {
                switch store.hubSection {
                case 1: VisualMetaCompsTab(store: store)
                case 0: VisualMyPlaybooksTab(store: store)
                case 2: VisualUnitsTab(store: store)
                case 3: VisualItemsTab(store: store)
                case 5: VisualFlexFinderTab(store: store)
                case 6: VisualPostGameCoachTab(store: store)
                case 7: VisualProLicenseTab(store: store)
                default: VisualAugmentsTab(store: store)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(UITheme.bgDark)
        }
        .preferredColorScheme(.dark)
        .overlay(alignment: .bottom) {
            if let toast = store.toastMessage {
                Text(toast)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color(red: 0.30, green: 0.95, blue: 0.65))
                    .cornerRadius(10)
                    .shadow(radius: 6)
                    .padding(.bottom, 16)
            }
        }
    }

    // MARK: - Clean Top Horizontal Tab Bar (Familiar, Spacious, Zero Clutter!)
    private var topNavigationHeader: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                topTabButton(1, title: "🔥 Đội Hình Mạnh")
                topTabButton(0, title: "⭐ Bài Tủ (\(store.playbooks.count))")
                topTabButton(5, title: "🧭 Gợi Bài 2-1")
                topTabButton(6, title: "📊 Sau Trận")
                topTabButton(7, title: store.licenseStatus?.isValid == true ? "👑 Pro" : "🔑 Pro")
                topTabButton(2, title: "👑 Tướng")
                topTabButton(3, title: "⚔️ Đồ")
                topTabButton(4, title: "⚡ Lõi")
            }

            Spacer()

            Text(store.db.snapshot.tftSet.replacingOccurrences(of: "TFTSet", with: "Mùa "))
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(.white.opacity(0.55))

            Button(action: {
                Task { await store.syncLatestMetaNow(silent: false) }
            }) {
                Text(store.isSyncingMeta ? "⏳ Đang tải..." : "🔄 Cập nhật Meta")
                    .font(.system(size: 11.5, weight: .bold))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.10))
                    .foregroundColor(.white)
                    .cornerRadius(7)
            }
            .buttonStyle(.plain)
            .disabled(store.isSyncingMeta)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(red: 0.08, green: 0.10, blue: 0.16))
    }

    private func topTabButton(_ section: Int, title: String) -> some View {
        let active = store.hubSection == section
        return Button(action: {
            store.hubSection = section
            if section == 0 && store.editingPlaybook == nil {
                store.editingPlaybook = store.activePlaybook
            }
        }) {
            Text(title)
                .font(.system(size: 12.5, weight: active ? .heavy : .semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(active ? UITheme.accentCyan : Color.white.opacity(0.06))
                .foregroundColor(active ? .black : .white.opacity(0.88))
                .cornerRadius(8)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - TAB 1 (HOME): Visual Meta Comps (Pictures + 1-Click Play & Copy!)

struct VisualMetaCompsTab: View {
    @ObservedObject var store: OverlayStateStore
    @State private var tierFilter: String = "Tất cả"
    @State private var styleFilter: String = "Tất cả"
    @State private var search: String = ""

    private func cleanTitle(_ raw: String) -> String {
        raw.replacingOccurrences(of: "_HeroAugment", with: " (Lõi Anh Hùng)")
           .replacingOccurrences(of: "_", with: " ")
    }

    var filtered: [MetaCompRecord] {
        store.db.snapshot.comps.filter { c in
            (tierFilter == "Tất cả" || c.tier == tierFilter)
            && (styleFilter == "Tất cả" || c.style == styleFilter)
            && (search.isEmpty || MetaDatabase.normalize(c.title + " " + c.unitsVI.joined(separator: " ")).contains(MetaDatabase.normalize(search)))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ForEach(["Tất cả", "S", "A", "B"], id: \.self) { t in
                    hubFilterPill(t == "Tất cả" ? "Mọi Hạng" : "Hạng \(t)", active: tierFilter == t) { tierFilter = t }
                }
                Divider().frame(height: 18)
                ForEach(["Tất cả", "Fast 8", "Fast 9", "Reroll Cấp 6", "Reroll Cấp 7"], id: \.self) { s in
                    hubFilterPill(s == "Tất cả" ? "Mọi lối chơi" : s, active: styleFilter == s) { styleFilter = s }
                }
                Spacer()
                TextField("🔍 Tìm tên tướng hoặc đội hình...", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 240)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(filtered) { comp in
                        let carryMap = Dictionary(
                            comp.carries.map { ($0.unitApi, $0.itemsVI) },
                            uniquingKeysWith: { first, _ in first }
                        )
                        let isActive = store.activePlaybook.title == comp.title

                        HStack(spacing: 14) {
                            // Left: Tier + Title + Stats
                            HStack(spacing: 10) {
                                TierBadgeView(tier: comp.tier, size: 34)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(cleanTitle(comp.title))
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    HStack(spacing: 6) {
                                        Text(comp.difficulty(db: store.db).shortBadge)
                                            .font(.system(size: 10, weight: .heavy))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.white.opacity(0.10))
                                            .foregroundColor(.white)
                                            .cornerRadius(4)
                                        Text(comp.style)
                                            .font(.system(size: 10, weight: .bold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.purple.opacity(0.32))
                                            .foregroundColor(.white)
                                            .cornerRadius(4)
                                        Text("TB \(String(format: "%.2f", comp.avgPlacement)) • Top4 \(String(format: "%.0f%%", comp.top4Rate))")
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundColor(.white.opacity(0.68))
                                    }
                                }
                            }
                            .frame(width: 265, alignment: .leading)

                            // Center: Visual Champion Portraits + 3 Real Item Icons under Carries!
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 7) {
                                    ForEach(comp.unitApis.compactMap { store.db.unitsByApi[$0] }) { u in
                                        VisualUnitTile(
                                            unit: u,
                                            itemNamesVI: carryMap[u.apiName] ?? [],
                                            db: store.db,
                                            avatarSize: 44,
                                            showName: true
                                        )
                                    }
                                }
                                .padding(.vertical, 2)
                            }

                            Spacer(minLength: 4)

                            // Right: Single obvious CTA button!
                            VStack(spacing: 5) {
                                Button(action: { store.useMetaCompImmediately(comp) }) {
                                    Text(isActive ? "✓ Đang Đánh" : "▶ Chơi & Chép Mã")
                                        .font(.system(size: 11.5, weight: .bold))
                                        .frame(width: 132)
                                        .padding(.vertical, 7)
                                        .background(isActive ? UITheme.accentCyan : Color(red: 0.22, green: 0.88, blue: 0.52))
                                        .foregroundColor(.black)
                                        .cornerRadius(8)
                                }
                                .buttonStyle(.plain)

                                Button(action: {
                                    let pb = PlaybookStore.makePlaybook(from: comp)
                                    store.savePlaybook(pb, activate: false)
                                    store.editingPlaybook = pb
                                    store.hubSection = 0
                                }) {
                                    Text("Tuỳ biến riêng")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundColor(.white.opacity(0.65))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(UITheme.cardBg)
                        .overlay(
                            RoundedRectangle(cornerRadius: 11)
                                .stroke(isActive ? UITheme.accentCyan : UITheme.cardBorder, lineWidth: isActive ? 1.5 : 1)
                        )
                        .cornerRadius(11)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
    }
}

// MARK: - TAB 0: Visual "Bài Tủ Của Tôi" (1-Step Code Import + Click-Avatar Team Builder!)

struct VisualMyPlaybooksTab: View {
    @ObservedObject var store: OverlayStateStore
    @State private var pasteCodeText: String = ""
    @State private var selectedStageIdx: Int = 0
    @State private var costFilter: Int = 0
    @State private var unitSearch: String = ""

    var body: some View {
        HStack(spacing: 0) {
            // Left: Saved Playbooks List + 1-Step Paste Code Box
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("⚡ Thêm bài bằng Mã Đội Hình (1 bước)")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundColor(UITheme.accentCyan)
                    HStack(spacing: 6) {
                        TextField("Dán mã 02... từ web/bạn bè", text: $pasteCodeText)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11, design: .monospaced))
                        Button("Thêm") {
                            if store.importPlaybookFromCode(title: "", code: pasteCodeText, playstyle: .fast8, note: "") {
                                pasteCodeText = ""
                                selectedStageIdx = 0
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(UITheme.accentCyan)
                    }
                }
                .padding(10)
                .background(UITheme.cardBg)
                .cornerRadius(9)

                HStack {
                    Text("DANH SÁCH BÀI TỦ")
                        .font(.system(size: 10.5, weight: .heavy))
                        .foregroundColor(.white.opacity(0.55))
                    Spacer()
                    Button(action: {
                        let fresh = UserPlaybook(
                            title: "Đội hình tự tạo #\(store.playbooks.count + 1)",
                            playstyle: .fast8,
                            stages: [
                                CompStepPlan(targetLevel: 4, title: "Cấp 4", stageHint: "2-1 → 2-4", levelAction: "2-1 lên Cấp 4", rollAction: "🚫 CẤM ROLL", unitApis: []),
                                CompStepPlan(targetLevel: 8, title: "Cấp 8+", stageHint: "4-2+", levelAction: "4-2 lên Cấp 8", rollAction: "🔥 XẢ VÀNG ROLL 2★", rollTone: "allin", unitApis: [])
                            ]
                        )
                        store.savePlaybook(fresh, activate: true)
                        selectedStageIdx = 0
                    }) {
                        Text("+ Tự Chọn Tướng")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.green)
                    }
                    .buttonStyle(.plain)
                }

                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(store.playbooks) { pb in
                            let isActive = pb.id == store.activePlaybookId
                            let isEditing = store.editingPlaybook?.id == pb.id
                            let previewUnits = (pb.stages.last?.unitApis ?? []).prefix(6).compactMap { store.db.unitsByApi[$0] }

                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(pb.title)
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    Spacer()
                                    Button(action: { store.activatePlaybook(id: pb.id, alsoCopyCode: true) }) {
                                        Text(isActive ? "✓ Đang bật" : "▶ Chơi")
                                            .font(.system(size: 10, weight: .bold))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(isActive ? Color.green : Color.white.opacity(0.14))
                                            .foregroundColor(isActive ? .black : .white)
                                            .cornerRadius(5)
                                    }
                                    .buttonStyle(.plain)
                                }

                                HStack(spacing: 4) {
                                    ForEach(previewUnits) { u in
                                        CachedRemoteImage(
                                            url: MetaDatabase.cdnUnitURL(apiName: u.apiName),
                                            fallbackText: u.nameVI,
                                            fallbackColor: UITheme.costColor(u.cost),
                                            size: 28,
                                            cornerRadius: 5
                                        )
                                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(UITheme.costColor(u.cost), lineWidth: 1.5))
                                    }
                                    Spacer()
                                    Text(pb.playstyle.rawValue)
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundColor(.white.opacity(0.55))
                                }
                            }
                            .padding(9)
                            .background(isEditing ? UITheme.accentCyan.opacity(0.16) : UITheme.cardBg)
                            .overlay(
                                RoundedRectangle(cornerRadius: 9)
                                    .stroke(isEditing ? UITheme.accentCyan : UITheme.cardBorder, lineWidth: 1)
                            )
                            .cornerRadius(9)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                store.editingPlaybook = pb
                                selectedStageIdx = max(0, pb.stages.count - 1)
                            }
                        }
                    }
                }
            }
            .padding(12)
            .frame(width: 295)

            Divider().background(Color.white.opacity(0.12))

            // Right: Clean Visual Team Planner Editor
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
            // Simple 1-row Header: Name + Playstyle + Save & Play + Delete
            HStack(spacing: 10) {
                TextField("Đặt tên bài tủ...", text: Binding(
                    get: { draft.title },
                    set: { v in var c = draft; c.title = v; store.editingPlaybook = c }
                ))
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 13.5, weight: .bold))

                Picker("", selection: Binding(
                    get: { draft.playstyle },
                    set: { v in var c = draft; c.playstyle = v; store.editingPlaybook = c }
                )) {
                    ForEach(PlaystyleKind.allCases) { k in Text(k.rawValue).tag(k) }
                }
                .labelsHidden()
                .frame(width: 150)

                Button(action: {
                    store.savePlaybook(draft, activate: true)
                    let code = TeamCodeCodec.encode(unitApis: stage.unitApis, snapshot: store.db.snapshot)
                    store.copyRawCode(code, label: draft.title)
                }) {
                    Text("💾 Lưu & Chép Mã Vào Game")
                        .font(.system(size: 12, weight: .bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color(red: 0.22, green: 0.88, blue: 0.52))
                        .foregroundColor(.black)
                        .cornerRadius(8)
                }
                .buttonStyle(.plain)

                Button(action: { store.deletePlaybook(id: draft.id) }) {
                    Text("Xoá")
                        .font(.system(size: 11, weight: .bold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .background(Color.red.opacity(0.2))
                        .foregroundColor(.red)
                        .cornerRadius(8)
                }
                .buttonStyle(.plain)
            }

            // Stage Board Box (Visual 10-slot portraits!)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    ForEach(Array(draft.stages.enumerated()), id: \.element.id) { idx, stg in
                        Button(action: { selectedStageIdx = idx }) {
                            Text(stg.stageHint.isEmpty ? "Bộ \(idx + 1)" : stg.stageHint)
                                .font(.system(size: 11, weight: .bold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(safeIdx == idx ? UITheme.accentCyan : Color.white.opacity(0.08))
                                .foregroundColor(safeIdx == idx ? .black : .white)
                                .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                    }

                    Button(action: {
                        var c = draft
                        c.stages.append(CompStepPlan(targetLevel: 9, title: "Cấp 9", stageHint: "Stage 5+", levelAction: "Lên Cấp 9", rollAction: "Hoàn thiện 2★", unitApis: []))
                        store.editingPlaybook = c
                        selectedStageIdx = c.stages.count - 1
                    }) {
                        Text("+ Thêm giai đoạn")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(UITheme.accentCyan)
                    }
                    .buttonStyle(.plain)

                    if draft.stages.count > 1 {
                        Button("Xoá giai đoạn") {
                            var c = draft
                            c.stages.remove(at: safeIdx)
                            store.editingPlaybook = c
                            selectedStageIdx = 0
                        }
                        .font(.system(size: 10))
                        .foregroundColor(.red.opacity(0.8))
                        .buttonStyle(.plain)
                    }

                    Spacer()

                    Text("\(stageUnits.count)/10 tướng (bấm vào ảnh tướng để gỡ)")
                        .font(.system(size: 10.5))
                        .foregroundColor(.white.opacity(0.55))
                }

                if stageUnits.isEmpty {
                    HStack {
                        Spacer()
                        Text("👇 Bấm chọn ảnh các vị tướng ở lưới bên dưới để xếp vào đội hình")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.white.opacity(0.5))
                            .padding(.vertical, 22)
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
                                VisualUnitTile(unit: u, itemNamesVI: items, db: store.db, avatarSize: 50, showName: true)
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                    }
                }

                HStack(spacing: 8) {
                    TextField("Mốc vòng (VD: Đầu game / Cấp 9)", text: Binding(
                        get: { stage.stageHint },
                        set: { v in var c = draft; c.stages[safeIdx].stageHint = v; store.editingPlaybook = c }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11))
                    .frame(width: 175)

                    TextField("Ghi chú ngắn hiện trên Overlay (tuỳ chọn)...", text: Binding(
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
                            Text("Hệ kích hoạt (\(activeTraits.count)): " + activeTraits.prefix(7).map { "\($0.name) \($0.count)" }.joined(separator: " • "))
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundColor(.green)
                        }
                        Spacer()
                        if !unlocks.isEmpty {
                            Text("🔓 Mở khóa: " + unlocks.map(\.unitNameVI).joined(separator: ", "))
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundColor(.yellow)
                        }
                    }
                }
            }
            .padding(12)
            .background(UITheme.cardBg)
            .cornerRadius(10)

            // Visual Champion Portrait Picker Grid
            HStack(spacing: 6) {
                ForEach([0, 1, 2, 3, 4, 5, 7], id: \.self) { cst in
                    hubFilterPill(cst == 0 ? "Tất cả" : "\(cst) vàng", active: costFilter == cst) { costFilter = cst }
                }
                Spacer()
                TextField("🔍 Tìm tướng hoặc tộc hệ...", text: $unitSearch)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 210)
            }

            ScrollView {
                let units = store.db.snapshot.units
                    .filter { costFilter == 0 || $0.cost == costFilter }
                    .filter {
                        let q = MetaDatabase.normalize(unitSearch)
                        guard !q.isEmpty else { return true }
                        return MetaDatabase.normalize($0.nameVI + " " + $0.traitsVI.joined(separator: " ")).contains(q)
                    }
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

    var filtered: [UnitRecord] {
        store.db.snapshot.units.filter { u in
            (costFilter == 0 || u.cost == costFilter)
            && (!onlyUnlockable || u.isUnlockable)
            && (search.isEmpty || MetaDatabase.normalize(u.nameVI + " " + u.traitsVI.joined(separator: " ") + " " + (u.unlockVI ?? "")).contains(MetaDatabase.normalize(search)))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                ForEach([0, 1, 2, 3, 4, 5, 7], id: \.self) { cst in
                    hubFilterPill(cst == 0 ? "Mọi giá" : "\(cst) vàng", active: costFilter == cst) { costFilter = cst }
                }
                Toggle("🔓 Chỉ Tướng Mở Khóa", isOn: $onlyUnlockable)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(.yellow)
                    .padding(.leading, 8)
                Spacer()
                TextField("🔍 Tìm tên tướng, hệ, nhiệm vụ mở khóa...", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 260)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(filtered) { u in
                        HStack(spacing: 12) {
                            TierBadgeView(tier: u.tier, size: 28)

                            CachedRemoteImage(
                                url: MetaDatabase.cdnUnitURL(apiName: u.apiName),
                                fallbackText: u.nameVI,
                                fallbackColor: UITheme.costColor(u.cost),
                                size: 48,
                                cornerRadius: 8
                            )
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(UITheme.costColor(u.cost), lineWidth: 2))

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 8) {
                                    Text("\(u.nameVI) (\(u.cost)v)")
                                        .font(.system(size: 13.5, weight: .bold))
                                        .foregroundColor(.white)
                                    Text(u.traitsVI.joined(separator: " • "))
                                        .font(.system(size: 11.5))
                                        .foregroundColor(.white.opacity(0.68))
                                }
                                if let cond = u.unlockVI, !cond.isEmpty {
                                    Text("🔓 Mở khóa\(u.unlockLevel != nil ? " (Cấp \(u.unlockLevel!)+)" : ""): \(cond)")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(.green)
                                }
                            }

                            Spacer()

                            // Visual 5 Best Item Icons!
                            HStack(spacing: 5) {
                                ForEach(u.bestItemsVI.prefix(5), id: \.self) { itName in
                                    CachedRemoteImage(
                                        url: store.db.itemIconURL(forNameVI: itName),
                                        fallbackText: itName,
                                        fallbackColor: .yellow,
                                        size: 28,
                                        cornerRadius: 5
                                    )
                                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.white.opacity(0.2), lineWidth: 1))
                                    .help(itName)
                                }
                            }

                            VStack(alignment: .trailing, spacing: 2) {
                                Text("TB \(String(format: "%.2f", u.avgPlacement))")
                                    .font(.system(size: 12.5, weight: .heavy, design: .monospaced))
                                    .foregroundColor(.white)
                                Text("Top4 \(String(format: "%.0f%%", u.top4Rate)) • Win \(String(format: "%.1f%%", u.winRate))")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.white.opacity(0.62))
                            }
                            .frame(width: 135, alignment: .trailing)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(UITheme.cardBg)
                        .cornerRadius(10)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
    }
}

// MARK: - TAB 3: Visual Items & Real Component Icon Filter Bar!

struct VisualItemsTab: View {
    @ObservedObject var store: OverlayStateStore
    @State private var categoryFilter: String = "Tất cả"
    @State private var selectedCompVI: String = "Tất cả"
    @State private var search: String = ""

    var filtered: [ItemRecord] {
        store.db.snapshot.items.filter { it in
            (categoryFilter == "Tất cả" || it.category == categoryFilter)
            && (selectedCompVI == "Tất cả" || it.compositionVI.contains(selectedCompVI))
            && (search.isEmpty || MetaDatabase.normalize(it.nameVI + " " + it.topHoldersVI.joined(separator: " ")).contains(MetaDatabase.normalize(search)))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Row 1: Click Real Component Icons!
            HStack(spacing: 7) {
                hubFilterPill("Mọi mảnh", active: selectedCompVI == "Tất cả") { selectedCompVI = "Tất cả" }

                ForEach(MetaDatabase.componentNameMap, id: \.api) { comp in
                    let active = selectedCompVI == comp.nameVI
                    Button(action: {
                        selectedCompVI = active ? "Tất cả" : comp.nameVI
                    }) {
                        HStack(spacing: 5) {
                            CachedRemoteImage(
                                url: MetaDatabase.cdnItemURL(apiName: comp.api),
                                fallbackText: comp.shortLabel,
                                fallbackColor: .orange,
                                size: 22,
                                cornerRadius: 4
                            )
                            Text(comp.shortLabel)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(active ? .black : .white)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(active ? UITheme.accentCyan : Color.white.opacity(0.08))
                        .cornerRadius(7)
                    }
                    .buttonStyle(.plain)
                    .help("Lọc các món ghép từ \(comp.nameVI)")
                }

                Spacer()
                TextField("🔍 Tìm đồ hoặc tướng cầm...", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 205)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            // Row 2: Category filter
            HStack(spacing: 6) {
                ForEach(["Tất cả", "Trang Bị Ghép", "Ấn Tộc Hệ", "Tạo Tác / Đặc Biệt", "Ánh Sáng"], id: \.self) { cat in
                    hubFilterPill(cat, active: categoryFilter == cat) { categoryFilter = cat }
                }
            }
            .padding(.horizontal, 16)

            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(filtered) { it in
                        HStack(spacing: 12) {
                            TierBadgeView(tier: it.tier, size: 28)

                            CachedRemoteImage(
                                url: MetaDatabase.cdnItemURL(apiName: it.apiName),
                                fallbackText: it.nameVI,
                                fallbackColor: .yellow,
                                size: 42,
                                cornerRadius: 7
                            )
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.white.opacity(0.22), lineWidth: 1))

                            // Visual Recipe Icons (Component A + Component B)
                            if it.compositionVI.count == 2 {
                                HStack(spacing: 4) {
                                    Text("=").foregroundColor(.white.opacity(0.4))
                                    CachedRemoteImage(url: store.db.itemIconURL(forNameVI: it.compositionVI[0]), fallbackText: it.compositionVI[0], size: 24, cornerRadius: 4)
                                        .help(it.compositionVI[0])
                                    Text("+").font(.system(size: 11, weight: .bold)).foregroundColor(.white.opacity(0.5))
                                    CachedRemoteImage(url: store.db.itemIconURL(forNameVI: it.compositionVI[1]), fallbackText: it.compositionVI[1], size: 24, cornerRadius: 4)
                                        .help(it.compositionVI[1])
                                }
                                .frame(width: 82)
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                Text(it.nameVI)
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(.white)
                                if !it.descVI.isEmpty {
                                    Text(it.descVI)
                                        .font(.system(size: 11))
                                        .foregroundColor(.white.opacity(0.65))
                                        .lineLimit(1)
                                }
                            }

                            Spacer()

                            // Top Champion Portrait Holders!
                            HStack(spacing: 5) {
                                ForEach(it.topHoldersVI.compactMap { store.db.unitsByNameVI[$0] }) { holder in
                                    CachedRemoteImage(
                                        url: MetaDatabase.cdnUnitURL(apiName: holder.apiName),
                                        fallbackText: holder.nameVI,
                                        fallbackColor: UITheme.costColor(holder.cost),
                                        size: 32,
                                        cornerRadius: 6
                                    )
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(UITheme.costColor(holder.cost), lineWidth: 1.5))
                                    .help("Hợp với: \(holder.nameVI)")
                                }
                            }

                            VStack(alignment: .trailing, spacing: 2) {
                                Text("TB \(String(format: "%.2f", it.avgPlacement))")
                                    .font(.system(size: 12.5, weight: .heavy, design: .monospaced))
                                    .foregroundColor(.white)
                                Text("Top4 \(String(format: "%.0f%%", it.top4Rate))")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.white.opacity(0.62))
                            }
                            .frame(width: 85, alignment: .trailing)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(UITheme.cardBg)
                        .cornerRadius(10)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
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

    var filtered: [AugmentRecord] {
        store.db.snapshot.augments.filter { a in
            (tierFilter == "Tất cả" || a.tier == tierFilter)
            && (rarityFilter == "Tất cả" || a.rarity == rarityFilter)
            && (roundFilter == "Tất cả" || a.rounds.isEmpty || a.rounds.contains(roundFilter))
            && (search.isEmpty || MetaDatabase.normalize(a.nameVI + " " + a.nameEN + " " + a.descVI).contains(MetaDatabase.normalize(search)))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                ForEach(["Tất cả", "S", "A", "B", "C", "D"], id: \.self) { t in
                    hubFilterPill(t == "Tất cả" ? "Mọi Hạng" : "Hạng \(t)", active: tierFilter == t) { tierFilter = t }
                }
                Divider().frame(height: 18)
                ForEach([("Tất cả", "Mọi bậc"), ("Silver", "Bạc"), ("Gold", "Vàng"), ("Prismatic", "Kim Cương")], id: \.0) { (raw, lbl) in
                    hubFilterPill(lbl, active: rarityFilter == raw) { rarityFilter = raw }
                }
                Divider().frame(height: 18)
                ForEach(["Tất cả", "2-1", "3-2", "4-2"], id: \.self) { r in
                    hubFilterPill(r == "Tất cả" ? "Mọi vòng" : "Vòng \(r)", active: roundFilter == r) { roundFilter = r }
                }
                Spacer()
                TextField("🔍 Tìm tên lõi (Việt / Anh)...", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            ScrollView {
                LazyVStack(spacing: 7) {
                    ForEach(filtered) { aug in
                        HStack(spacing: 12) {
                            TierBadgeView(tier: aug.tier, size: 28)

                            CachedRemoteImage(
                                url: MetaDatabase.cdnAugmentURL(apiName: aug.apiName),
                                fallbackText: aug.nameVI,
                                fallbackColor: .purple,
                                size: 38,
                                cornerRadius: 7
                            )

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 7) {
                                    Text(aug.nameVI)
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundColor(.white)
                                    let rb = UITheme.rarityBadge(aug.rarity)
                                    Text(rb.0)
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundColor(rb.1)
                                    if !aug.rounds.isEmpty {
                                        Text("Vòng \(aug.rounds.joined(separator: ", "))")
                                            .font(.system(size: 10))
                                            .foregroundColor(.white.opacity(0.5))
                                    }
                                }
                                Text(aug.descVI)
                                    .font(.system(size: 11.5))
                                    .foregroundColor(.white.opacity(0.74))
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(UITheme.cardBg)
                        .cornerRadius(9)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
    }
}

@MainActor
private func hubFilterPill(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Text(title)
            .font(.system(size: 11, weight: active ? .bold : .medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(active ? UITheme.accentCyan : Color.white.opacity(0.08))
            .foregroundColor(active ? .black : .white.opacity(0.88))
            .cornerRadius(7)
    }
    .buttonStyle(.plain)
}

// MARK: - TAB 5: AI Flex Line Finder (2-1 / 3-2)

struct VisualFlexFinderTab: View {
    @ObservedObject var store: OverlayStateStore

    var body: some View {
        let matches = FlexLineFinder.rankComps(
            componentsVI: store.flexSelectedComponents,
            augments: store.telemetry.matchedAugments,
            shopUnits: store.telemetry.shopUnits,
            db: store.db,
            limit: 8
        )

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("🧭 AI GỢI BÀI THEO MẢNH ĐỒ & LÕI ĐẦU TRẬN (2-1 / 3-2)")
                        .font(.system(size: 14, weight: .black))
                        .foregroundColor(.white)
                    Text("Bấm vào các mảnh đồ bạn đang cầm ở đầu trận — AI kết hợp với Lõi & Shop đang quét OCR để xếp hạng bài dễ vào Top 4 nhất.")
                        .font(.system(size: 11.5))
                        .foregroundColor(.white.opacity(0.68))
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
                                fallbackColor: .orange,
                                size: 30,
                                cornerRadius: 6
                            )
                            Text(comp.shortLabel)
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundColor(.white)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(UITheme.cardBg)
                        .cornerRadius(8)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18)

            if !store.flexSelectedComponents.isEmpty {
                HStack(spacing: 8) {
                    Text("Mảnh đồ đang có:")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundColor(.yellow)
                    ForEach(Array(store.flexSelectedComponents.enumerated()), id: \.offset) { idx, name in
                        Button(action: { store.removeFlexComponent(at: idx) }) {
                            HStack(spacing: 4) {
                                CachedRemoteImage(url: store.db.itemIconURL(forNameVI: name), fallbackText: name, fallbackColor: .orange, size: 18, cornerRadius: 4)
                                Text(name).font(.system(size: 10.5, weight: .bold)).foregroundColor(.white)
                                Text("✕").font(.system(size: 9, weight: .black)).foregroundColor(.white.opacity(0.6))
                            }
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Color.orange.opacity(0.20))
                            .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                .padding(.horizontal, 18)
            }

            ScrollView {
                LazyVStack(spacing: 9) {
                    ForEach(matches) { m in
                        HStack(spacing: 12) {
                            VStack(spacing: 2) {
                                Text("\(m.matchScore)%")
                                    .font(.system(size: 16, weight: .black, design: .monospaced))
                                    .foregroundColor(.black)
                                Text("KHỚP")
                                    .font(.system(size: 8.5, weight: .black))
                                    .foregroundColor(.black.opacity(0.75))
                            }
                            .frame(width: 56, height: 52)
                            .background(m.matchScore >= 75 ? Color.green : UITheme.accentCyan)
                            .cornerRadius(9)

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text("[\(m.comp.tier) • \(m.comp.difficulty(db: store.db).shortBadge)] \(m.comp.title)")
                                        .font(.system(size: 13.5, weight: .bold))
                                        .foregroundColor(.white)
                                    Text("TB \(String(format: "%.2f", m.comp.avgPlacement)) • Top4 \(Int(m.comp.top4Rate.rounded()))%")
                                        .font(.system(size: 11))
                                        .foregroundColor(.white.opacity(0.65))
                                }
                                Text(m.reasonVI)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundColor(.green)

                                HStack(spacing: 5) {
                                    ForEach(m.comp.unitApis.prefix(8), id: \.self) { api in
                                        if let u = store.db.unitsByApi[api] {
                                            CachedRemoteImage(
                                                url: MetaDatabase.cdnUnitURL(apiName: api),
                                                fallbackText: u.nameVI,
                                                fallbackColor: UITheme.costColor(u.cost),
                                                size: 26,
                                                cornerRadius: 5
                                            )
                                        }
                                    }
                                    if !m.craftableBiSItemsVI.isEmpty {
                                        Divider().frame(height: 18)
                                        ForEach(m.craftableBiSItemsVI.prefix(4), id: \.self) { it in
                                            RecipeMiniPill(db: store.db, itemNameVI: it)
                                        }
                                    }
                                }
                            }

                            Spacer()

                            Button(action: { store.useMetaCompImmediately(m.comp) }) {
                                Text("▶ Chốt & Chép Mã")
                                    .font(.system(size: 12, weight: .bold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(Color.green)
                                    .foregroundColor(.black)
                                    .cornerRadius(8)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(12)
                        .background(UITheme.cardBg)
                        .cornerRadius(10)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 18)
            }
        }
    }
}

// MARK: - TAB 6: Post-Game Coach & Match History (from TFTEoGStats.json)

struct VisualPostGameCoachTab: View {
    @ObservedObject var store: OverlayStateStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("📊 CHẤM ĐIỂM SAU TRẬN & NHẬT KÝ NHỊP ĐỘ (100% CHUẨN RIOT)")
                        .font(.system(size: 14, weight: .black))
                        .foregroundColor(.white)
                    Text("Tự động đọc file TFTEoGStats.json do game xuất ra sau trận, kết hợp chuỗi HP/Vàng từng vòng.")
                        .font(.system(size: 11.5))
                        .foregroundColor(.white.opacity(0.68))
                }
                Spacer()
                TextField("Tên Riot (lọc chính xác)...", text: $store.preferredRiotName)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 190)

                Button("🔄 Đọc TFTEoGStats.json") {
                    store.reloadPostGameStatsFromDisk(silent: false)
                }
                .buttonStyle(.borderedProminent)
                .tint(.cyan)
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)

            if store.postGameHistory.isEmpty {
                VStack(spacing: 10) {
                    Text("Chưa có báo cáo sau trận nào được lưu.")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                    Text("Khi bạn đánh xong một trận ĐTCL hoặc bấm nút '🔄 Đọc TFTEoGStats.json' phía trên, hệ thống sẽ tự chấm điểm và phân tích các điểm rơi Top.")
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.65))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(store.postGameHistory) { report in
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 12) {
                                    Text(report.grade)
                                        .font(.system(size: 20, weight: .black, design: .rounded))
                                        .frame(width: 44, height: 44)
                                        .background(UITheme.tierColor(report.grade))
                                        .foregroundColor(.black)
                                        .cornerRadius(9)

                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 8) {
                                            Text("TOP #\(report.placement)")
                                                .font(.system(size: 15, weight: .black))
                                                .foregroundColor(report.placement <= 4 ? .green : .orange)
                                            Text("• \(report.playbookTitle)")
                                                .font(.system(size: 13, weight: .bold))
                                                .foregroundColor(.white)
                                            if report.isRanked {
                                                Text("Xếp Hạng").font(.system(size: 10, weight: .bold)).padding(.horizontal, 6).padding(.vertical, 2).background(Color.purple.opacity(0.35)).cornerRadius(4)
                                            }
                                        }
                                        Text("\(report.playerName) • Thời lượng \(report.durationMinutes) phút • Trận #\(report.id)")
                                            .font(.system(size: 11))
                                            .foregroundColor(.white.opacity(0.6))
                                    }
                                    Spacer()
                                }

                                if !report.boardUnits.isEmpty {
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 8) {
                                            ForEach(report.boardUnits) { u in
                                                VStack(spacing: 2) {
                                                    CachedRemoteImage(
                                                        url: MetaDatabase.cdnUnitURL(apiName: u.apiName),
                                                        fallbackText: u.nameVI,
                                                        fallbackColor: UITheme.costColor(u.cost),
                                                        size: 36,
                                                        cornerRadius: 6
                                                    )
                                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(UITheme.costColor(u.cost), lineWidth: 1.5))
                                                    Text("\(String(repeating: "★", count: u.starLevel)) \(u.nameVI)")
                                                        .font(.system(size: 9.5, weight: .bold))
                                                        .foregroundColor(u.starLevel >= 2 ? .yellow : .white.opacity(0.85))
                                                        .lineLimit(1)
                                                }
                                            }
                                        }
                                    }
                                }

                                VStack(alignment: .leading, spacing: 4) {
                                    ForEach(report.coachInsightsVI, id: \.self) { insight in
                                        Text("• \(insight)")
                                            .font(.system(size: 11.5))
                                            .foregroundColor(.white.opacity(0.9))
                                    }
                                }
                            }
                            .padding(14)
                            .background(UITheme.cardBg)
                            .cornerRadius(11)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 18)
                }
            }
        }
    }
}

// MARK: - TAB 7: Cloud Pro License Activation & Web Portal Sync

struct VisualProLicenseTab: View {
    @ObservedObject var store: OverlayStateStore
    @State private var inputKey: String = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(store.licenseStatus?.isValid == true ? "👑 BẢN QUYỀN PRO ĐANG HOẠT ĐỘNG" : "🔑 KÍCH HOẠT GÓI THƯƠNG MẠI (PRO)")
                            .font(.system(size: 16, weight: .black))
                            .foregroundColor(store.licenseStatus?.isValid == true ? Color.yellow : .white)
                        Text("Mua gói Pro hàng tháng, Trọn Mùa Set 19 hoặc Founder trên Website để lấy mã TFTP-... và quản lý thiết bị Mac.")
                            .font(.system(size: 12))
                            .foregroundColor(.white.opacity(0.72))
                    }
                    Spacer()
                    Button(action: { store.openWebPortal() }) {
                        Text("🌐 Mở Website & Mua Gói")
                            .font(.system(size: 12, weight: .bold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(UITheme.accentCyan)
                            .foregroundColor(.black)
                            .cornerRadius(8)
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
                .background(UITheme.cardBg)
                .cornerRadius(12)

                if let lic = store.licenseStatus, lic.isValid {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Gói hiện tại: \(lic.planName)")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.green)
                            Spacer()
                            Text("Thiết bị: \(lic.activeDevices)/\(lic.maxDevices) máy Mac")
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundColor(.white.opacity(0.85))
                        }
                        Text("Mã kích hoạt: \(lic.licenseKey)")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundColor(.yellow)
                        if let exp = lic.expiresAt {
                            Text("Hết hạn: \(exp)")
                                .font(.system(size: 11.5))
                                .foregroundColor(.white.opacity(0.65))
                        } else {
                            Text("Thời hạn: Vĩnh viễn (Lifetime)")
                                .font(.system(size: 11.5))
                                .foregroundColor(.green)
                        }
                        HStack {
                            Button("Gỡ khỏi máy Mac này") {
                                store.deactivateLocalLicense()
                            }
                            .buttonStyle(.bordered)
                            .tint(.red)
                        }
                    }
                    .padding(16)
                    .background(Color.green.opacity(0.10))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.green.opacity(0.5), lineWidth: 1))
                    .cornerRadius(12)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Nhập Mã Bản Quyền (TFTP-XXXX-XXXX-XXXX-XXXX)")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white)

                    TextField("TFTP-XXXX-XXXX-XXXX-XXXX", text: $inputKey)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 14, weight: .bold, design: .monospaced))

                    HStack(spacing: 10) {
                        Text("Máy chủ Web:")
                            .font(.system(size: 11.5))
                            .foregroundColor(.white.opacity(0.65))
                        TextField("http://127.0.0.1:4310", text: $store.cloudServerURL)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 280)
                    }

                    Button(action: {
                        Task { await store.activateLicenseKey(inputKey) }
                    }) {
                        Text(store.isActivatingLicense ? "⏳ Đang xác thực..." : "⚡ Kích Hoạt Bản Quyền Ngay")
                            .font(.system(size: 13, weight: .black))
                            .padding(.horizontal, 18)
                            .padding(.vertical, 9)
                            .background(Color.yellow)
                            .foregroundColor(.black)
                            .cornerRadius(9)
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isActivatingLicense || inputKey.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(16)
                .background(UITheme.cardBg)
                .cornerRadius(12)
            }
            .padding(18)
        }
    }
}
