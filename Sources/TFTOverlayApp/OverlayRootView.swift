import SwiftUI
import TFTDomain

public struct OverlayRootView: View {
    @ObservedObject var store: OverlayStateStore
    @State private var showSettingsPopover: Bool = false
    @State private var selectedAltOpenerIndex: Int = 0
    @State private var itemsSubTab: Int = 0 // 0 = Khay Đồ Chuẩn, 1 = Ưu Tiên Đi Chợ & Lịch Cấp
    @State private var selectedComponentFilter: String = "Tất cả"
    @State private var compSearchQuery: String = ""
    @State private var compFilterMode: String = "all"
    @State private var proSubTab: Int = 0 // 0 = Flex 2-1, 1 = Roll & Pool Math, 2 = Lobby Tracker

    public init(store: OverlayStateStore) {
        self.store = store
    }

    private var currentStepIndex: Int {
        min(max(0, store.selectedStageBoardIndex), max(0, store.activePlaybook.stages.count - 1))
    }

    private var currentStep: CompStepPlan {
        store.activePlaybook.stages[currentStepIndex]
    }

    private var activeMetaComp: MetaCompRecord? {
        if let cid = store.activePlaybook.linkedCompId {
            if let byId = store.db.snapshot.comps.first(where: { $0.id == cid }) {
                return byId
            }
        }
        return store.db.snapshot.comps.first(where: { $0.title == store.activePlaybook.title })
    }

    private var activeCompTier: String {
        if activeMetaComp?.proTier == "X" || store.activePlaybook.proTier == "X" {
            return "X"
        }
        return activeMetaComp?.tier ?? store.activePlaybook.tier
    }

    private var activePatchTrend: CompPatchTrend {
        store.activePlaybook.patchTrend != .stable
            ? store.activePlaybook.patchTrend
            : (activeMetaComp?.patchTrend ?? .stable)
    }

    private var isCarouselStageNow: Bool {
        guard let label = store.telemetry.stage?.label else { return false }
        return ["1-1", "2-4", "3-4", "4-4", "5-4"].contains(label)
    }

    private func resolvedCarouselChips() -> [(api: String, nameVI: String)] {
        let proApis = !store.activePlaybook.carouselPriorityApis.isEmpty
            ? store.activePlaybook.carouselPriorityApis
            : (activeMetaComp?.carouselPriorityApis ?? [])
        let craftedNames = Set(bisChecklistEntries.filter { store.craftedItemKeys.contains($0.key) }.map(\.itemNameVI))
        let compNameMap = Dictionary(uniqueKeysWithValues: MetaDatabase.componentNameMap.map { ($0.api, $0.nameVI) })
        let itemsByApi = Dictionary(store.db.snapshot.items.map { ($0.apiName, $0) }, uniquingKeysWith: { a, _ in a })

        var out: [(api: String, nameVI: String)] = []
        for api in proApis {
            if let it = itemsByApi[api] {
                if craftedNames.contains(it.nameVI) { continue }
                out.append((api, it.nameVI))
            } else if let cName = compNameMap[api] {
                out.append((api, cName))
            }
            if out.count >= 4 { break }
        }
        if !out.isEmpty { return out }

        var compDemand: [String: Int] = [:]
        for entry in bisChecklistEntries where !store.craftedItemKeys.contains(entry.key) {
            for c in store.db.itemByNameVI[entry.itemNameVI]?.compositionVI ?? [] {
                compDemand[c, default: 0] += 1
            }
        }
        return MetaDatabase.componentNameMap
            .compactMap { entry -> (api: String, nameVI: String, cnt: Int)? in
                let cnt = compDemand[entry.nameVI] ?? 0
                return cnt > 0 ? (entry.api, entry.shortLabel, cnt) : nil
            }
            .sorted { $0.cnt > $1.cnt }
            .prefix(4)
            .map { ($0.api, $0.nameVI) }
    }

    private var isRerollPlaystyle: Bool {
        store.activePlaybook.playstyle == .reroll6
            || store.activePlaybook.playstyle == .reroll7
            || (activeMetaComp?.style.lowercased().contains("reroll") ?? false)
    }

    private var showAugmentsBanner: Bool {
        guard !store.recommendation.augmentAdvices.isEmpty else { return false }
        if let dismissed = store.dismissedAugmentsForStage,
           dismissed == (store.telemetry.stage?.label ?? "aug") {
            return false
        }
        return true
    }

    private var inShopApiSet: Set<String> {
        Set(store.recommendation.highlightedShopUnits.map(\.apiName))
    }

    private var effectiveOpacity: Double {
        if store.isGhostMode {
            return max(0.35, store.panelOpacity * 0.62)
        }
        if store.isCombatPhaseLikely && store.activeOverlayTab == 0 {
            return max(0.58, store.panelOpacity * 0.80)
        }
        return store.panelOpacity
    }

    private var bisChecklistEntries: [(key: String, holderApi: String, carryNameVI: String?, itemNameVI: String)] {
        let step = currentStep
        let sourceRows: [ItemHolderAssignment] = !step.itemHolders.isEmpty
            ? step.itemHolders
            : store.activePlaybook.carries.map {
                ItemHolderAssignment(holderApi: $0.unitApi, forCarryNameVI: nil, itemsVI: $0.itemsVI)
            }
        var out: [(key: String, holderApi: String, carryNameVI: String?, itemNameVI: String)] = []
        for row in sourceRows {
            for (idx, itemName) in row.itemsVI.prefix(3).enumerated() {
                let k = "\(row.holderApi)::\(idx)::\(itemName)"
                out.append((key: k, holderApi: row.holderApi, carryNameVI: row.forCarryNameVI, itemNameVI: itemName))
            }
        }
        return out
    }

    private var craftedBiSCount: Int {
        bisChecklistEntries.filter { store.craftedItemKeys.contains($0.key) }.count
    }

    private func isUnitThreeStarPriority(_ api: String, unitCost: Int, carrySet: Set<String>, holderMap: [String: [String]]) -> Bool {
        guard isRerollPlaystyle else { return false }
        if carrySet.contains(api) { return true }
        return unitCost <= 3 && !(holderMap[api]?.isEmpty ?? true)
    }

    private var isCuratedPlaybook: Bool {
        !store.activePlaybook.commitWhen.isEmpty || !store.activePlaybook.unlockSecrets.isEmpty
    }

    private func resolvedStageItems(for api: String, on boardApis: [String], step: CompStepPlan) -> [String] {
        Self.resolveStepUnitItems(for: api, on: boardApis, step: step, playbook: store.activePlaybook, db: store.db)
    }

    fileprivate static func resolveStepUnitItems(
        for api: String,
        on boardApis: [String],
        step: CompStepPlan,
        playbook: UserPlaybook,
        db: MetaDatabase
    ) -> [String] {
        if !step.itemHolders.isEmpty {
            if let explicit = step.itemHolders.first(where: { $0.holderApi == api }) {
                return explicit.itemsVI
            }
            if let carry = playbook.carries.first(where: { $0.unitApi == api }) {
                let unitNameVI = db.unitsByApi[api]?.nameVI
                let heldElsewhere = unitNameVI != nil && step.itemHolders.contains(where: { $0.forCarryNameVI == unitNameVI })
                if !heldElsewhere {
                    return Array(carry.itemsVI.prefix(3))
                }
            }
            return []
        }
        return playbook.resolvedItems(for: api, on: boardApis, db: db)
    }

    private func carriesFirstOrder(_ apis: [String], carries: [CarryBuild]) -> [String] {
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

    public var body: some View {
        Group {
            if store.isCollapsed {
                OverlayCollapsedPill(store: store, tier: activeCompTier, step: currentStep)
            } else {
                companionWindowView
            }
        }
        .opacity(effectiveOpacity)
        .onChange(of: store.selectedStageBoardIndex) { _, _ in
            selectedAltOpenerIndex = 0
            store.onLayoutHeightChanged?()
        }
        .onChange(of: store.activeOverlayTab) { _, _ in
            store.onLayoutHeightChanged?()
        }
        .onChange(of: itemsSubTab) { _, _ in
            store.onLayoutHeightChanged?()
        }
        .onChange(of: store.showHexBoardInPinned) { _, _ in
            store.onLayoutHeightChanged?()
        }
        .onChange(of: proSubTab) { _, _ in
            store.onLayoutHeightChanged?()
        }
        .onChange(of: store.currentBuyPlan) { _, _ in
            store.onLayoutHeightChanged?()
        }
    }

    // MARK: - Mobalytics Matte Obsidian Companion (428px)

    private var companionWindowView: some View {
        let step = currentStep
        return VStack(alignment: .leading, spacing: 7) {
            pinnedRow1Header(step: step)
            pinnedRow2BarAndHexes(step: step)

            if store.isGhostMode {
                ghostModeStrip
            }

            if isCarouselStageNow && store.activeOverlayTab == 0 {
                let chips = resolvedCarouselChips()
                if !chips.isEmpty {
                    HStack(spacing: 5) {
                        Label("Đi chợ:", systemImage: "cart.fill")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(UITheme.champagne)
                        ForEach(Array(chips.enumerated()), id: \.offset) { idx, chip in
                            if idx > 0 {
                                Text("›")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundColor(.white.opacity(0.35))
                            }
                            HStack(spacing: 3) {
                                CachedRemoteImage(
                                    url: MetaDatabase.cdnItemURL(apiName: chip.api),
                                    fallbackText: chip.nameVI,
                                    fallbackColor: UITheme.champagne,
                                    size: 14,
                                    cornerRadius: 3
                                )
                                Text(chip.nameVI)
                                    .font(.system(size: 8.8, weight: .semibold))
                                    .foregroundColor(.white.opacity(0.92))
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4.5)
                    .background(UITheme.champagne.opacity(0.11))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(UITheme.champagne.opacity(0.38), lineWidth: 0.65))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
            }

            if !store.hasScreenPermission && !store.demoController.isVisible {
                PermissionWarningStrip(store: store)
            }

            if showAugmentsBanner {
                VisualAugmentPopupView(store: store)
            }

            if let warn = store.recommendation.bailoutWarning, store.activeOverlayTab == 0 {
                BailoutWarningBanner(warning: warn) {
                    store.switchToEasyRecommendedComp()
                }
            }

            switch store.activeOverlayTab {
            case 1:
                drawerBoard4x7View(step: step)
            case 2:
                drawerCombinedItemsAndCarouselView(step: step)
            case 3:
                drawerChallengerPlaybookView(step: step)
            case 4:
                drawerCompsSwitcherView
            case 5:
                drawerProFlexView(step: step)
            default:
                EmptyView()
            }
        }
        .padding(10)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .macGlassSurface(
            material: .hudWindow,
            cornerRadius: 12,
            borderColor: store.isGhostMode ? UITheme.emerald.opacity(0.55) : UITheme.cardBorder
        )
        .overlay(alignment: .top) {
            LinearGradient(
                colors: [
                    UITheme.tierColor(activeCompTier).opacity(0.95),
                    UITheme.tierColor(activeCompTier).opacity(0.25),
                    .clear
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(height: 1.8)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .overlay(alignment: .top) {
            toastBannerView
        }
    }

    // MARK: - Row 1: Identity, Telemetry, Copy Code & Clean Utility Actions

    private func pinnedRow1Header(step: CompStepPlan) -> some View {
        let primaryCarryApi = store.activePlaybook.carries.first?.unitApi ?? step.unitApis.last ?? "DA_19_Ahri"
        let plannerCount = max(step.unitApis.count, store.currentBuyPlan.smartPlannerUnitApis.count)
        return HStack(spacing: 6) {
            TierBadgeView(tier: activeCompTier, size: 26)

            VStack(alignment: .leading, spacing: 2) {
                Text(store.activePlaybook.title)
                    .font(.system(size: 12.6, weight: .bold))
                    .foregroundColor(UITheme.platinum)
                    .shadow(color: .black.opacity(0.85), radius: 1.5)
                    .lineLimit(1)
                    .layoutPriority(1)

                HStack(spacing: 4) {
                    Circle()
                        .fill(store.targetGameCocoaFrame != nil || store.demoController.isVisible
                              ? UITheme.signalColor(store.recommendation.tempoSignal)
                              : UITheme.accentCyan.opacity(0.65))
                        .frame(width: 5.5, height: 5.5)

                    if store.telemetry.stage != nil || store.telemetry.playerHP != nil || store.telemetry.gold != nil {
                        Text(store.telemetry.stage?.label ?? step.stageHint)
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundColor(.white.opacity(0.92))
                        if let hp = store.telemetry.playerHP {
                            Text("· \(hp)HP")
                                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                .foregroundColor(UITheme.signalColor(store.recommendation.tempoSignal))
                        }
                        if let g = store.telemetry.gold {
                            Text("· \(g)v")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundColor(UITheme.champagne)
                        }
                    } else {
                        Text("\(store.activePlaybook.playstyle.rawValue) · \(UITheme.cleanText(step.rollAction))")
                            .font(.system(size: 9.4, weight: .medium))
                            .foregroundColor(rollColor(for: step.rollTone))
                            .lineLimit(1)
                    }

                    if isCuratedPlaybook {
                        Text("GIÁO ÁN")
                            .font(.system(size: 7.2, weight: .black))
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(UITheme.champagne.opacity(0.18))
                            .foregroundColor(UITheme.champagne)
                            .overlay(RoundedRectangle(cornerRadius: 3.5, style: .continuous).strokeBorder(UITheme.champagne.opacity(0.45), lineWidth: 0.6))
                            .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                    }
                    PatchTrendPill(trend: activePatchTrend, compact: true)
                }
            }

            Spacer(minLength: 4)

            HStack(spacing: 0) {
                Button(action: { store.copySmartTeamCode() }) {
                    HStack(spacing: 3) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 8.5, weight: .bold))
                        Text("Chép mã")
                            .font(.system(size: 9.5, weight: .bold))
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .padding(.leading, 6.5)
                    .padding(.trailing, 4.5)
                    .padding(.vertical, 4.5)
                }
                .buttonStyle(.plain)
                .help("Chép mã Thông Minh \(plannerCount) ô (Bàn hiện tại + Kẹp & Để dành Lv sau) vào Riot Team Planner")

                Rectangle()
                    .fill(UITheme.bgDark.opacity(0.24))
                    .frame(width: 0.7, height: 14)

                Menu {
                    Button("Mã Thông Minh \(plannerCount) ô (Bàn + Kẹp & Để dành)") {
                        store.copySmartTeamCode()
                    }
                    Button("Chỉ bàn \(step.title) hiện tại (\(step.unitApis.count) tướng)") {
                        store.copyTeamCode(for: step)
                    }
                    Button("Chỉ Đội hình Đích cuối trận") {
                        store.copyFinalCompTeamCode()
                    }
                    if !step.altOpeners.isEmpty {
                        Divider()
                        ForEach(step.altOpeners, id: \.label) { alt in
                            Button("Khung phụ: \(alt.label)") {
                                store.copyAltOpenerTeamCode(alt)
                            }
                        }
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 7.5, weight: .bold))
                        .frame(width: 14, height: 22)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Chọn kiểu mã Team Planner để chép")
            }
            .background(
                LinearGradient(colors: [Color(red: 1.0, green: 0.83, blue: 0.42), UITheme.champagne], startPoint: .top, endPoint: .bottom)
            )
            .foregroundColor(UITheme.bgDark)
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.white.opacity(0.35), lineWidth: 0.6))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

            HStack(spacing: 3.5) {
                MacToolbarIconButton(symbol: "magnifyingglass", helpText: "Tra nhanh Tướng / Đồ / Nổ Hũ (⌥K)") {
                    store.toggleQuickSearch()
                }
                MacToolbarIconButton(symbol: "macwindow", helpText: "Mở Kho Đội Hình Lớn (⌥M)") {
                    store.openHub(section: 1)
                }
                Menu {
                    Button(store.isGhostMode ? "✓ Đang bật Xuyên chuột (⌥G)" : "Bật Xuyên chuột (⌥G)") {
                        store.toggleGhostMode()
                    }
                    Button("Mở Web Tra Cứu trực tuyến") {
                        store.openWebPortal()
                    }
                    Divider()
                    Button("Cài đặt Overlay...") {
                        showSettingsPopover = true
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(store.isGhostMode ? UITheme.emerald : .white.opacity(0.78))
                        .frame(width: 24, height: 24)
                        .background(store.isGhostMode ? UITheme.emerald.opacity(0.16) : Color.white.opacity(0.055))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(store.isGhostMode ? UITheme.emerald.opacity(0.45) : Color.white.opacity(0.07), lineWidth: 0.6)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Xuyên chuột (⌥G), Web Portal & Cài đặt")
                .popover(isPresented: $showSettingsPopover, arrowEdge: .bottom) {
                    OverlaySettingsPopover(store: store, showSettingsPopover: $showSettingsPopover)
                }
                MacToolbarIconButton(symbol: "chevron.up", helpText: "Thu gọn thành thanh nhỏ (⌥T)") {
                    store.toggleCollapsed()
                }
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(alignment: .leading) {
            CachedSplashBannerView(
                apiName: primaryCarryApi,
                bannerWidth: 260,
                bannerHeight: 42,
                bannerOpacity: 0.30,
                cornerRadius: 8
            )
        }
    }

    // MARK: - Row 2: Stage Stepper + Carries-First Champion Strip + Clear 5-Tab Navigation

    private func pinnedRow2BarAndHexes(step: CompStepPlan) -> some View {
        let carrySet = Set(store.activePlaybook.carries.map(\.unitApi))
        let holderItemsMap: [String: [String]] = Dictionary(
            step.itemHolders.map { ($0.holderApi, $0.itemsVI) },
            uniquingKeysWith: { first, _ in first }
        )
        let orderedApis = carriesFirstOrder(step.unitApis, carries: store.activePlaybook.carries)
        let totalBiS = max(1, bisChecklistEntries.count)
        let isItemProgressVisible = bisChecklistEntries.count > 0

        return VStack(alignment: .leading, spacing: 6) {
            // Stage Phase Selector + Current Step Level Action
            HStack(spacing: 6) {
                HStack(spacing: 1.5) {
                    Text("Lv")
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundColor(UITheme.platinum.opacity(0.45))
                        .padding(.leading, 4)
                        .padding(.trailing, 1)
                        .fixedSize(horizontal: true, vertical: false)
                    ForEach(Array(store.activePlaybook.stages.enumerated()), id: \.element.id) { idx, stp in
                        let isSelected = idx == currentStepIndex
                        let isLive = idx == store.recommendation.recommendedStageIndex
                        Button(action: { store.selectedStageBoardIndex = idx }) {
                            HStack(spacing: 2) {
                                if isLive {
                                    Circle()
                                        .fill(UITheme.emerald)
                                        .frame(width: 4, height: 4)
                                }
                                Text("\(stp.targetLevel)")
                                    .font(.system(size: 9.5, weight: isSelected ? .bold : .semibold, design: .monospaced))
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 3)
                            .background(isSelected ? UITheme.appleBlue : Color.clear)
                            .foregroundColor(isSelected ? .white : UITheme.platinum.opacity(0.72))
                            .overlay(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .strokeBorder(isLive && !isSelected ? UITheme.emerald.opacity(0.55) : Color.clear, lineWidth: 0.7)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help("Cấp \(stp.targetLevel) (\(stp.stageHint)) — \(UITheme.cleanText(stp.levelAction))")
                    }
                }
                .padding(2)
                .background(UITheme.bgDark.opacity(0.85))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.6))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                Spacer(minLength: 4)

                Text(UITheme.cleanText(step.levelAction))
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundColor(UITheme.accentCyan)
                    .lineLimit(1)
            }

            // Carries-First Pointy-Top Hexagon Champion Strip
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(orderedApis, id: \.self) { api in
                        if let u = store.db.unitsByApi[api] {
                            let isOwned = store.ownedUnitApis.contains(api)
                            let inShop = inShopApiSet.contains(api)
                            let items = resolvedStageItems(for: api, on: step.unitApis, step: step)
                            let threeStar = isUnitThreeStarPriority(api, unitCost: u.cost, carrySet: carrySet, holderMap: holderItemsMap)
                            let subLabel = store.currentBuyPlan.temporaryBoardHolders[api]

                            Button(action: { store.toggleOwnedUnit(api) }) {
                                ZStack(alignment: .topLeading) {
                                    VisualUnitTile(
                                        unit: u,
                                        itemNamesVI: items,
                                        db: store.db,
                                        isInShop: inShop,
                                        highlightLabel: "MUA",
                                        avatarSize: 36,
                                        showName: true,
                                        isThreeStar: threeStar,
                                        roleSubLabel: subLabel
                                    )
                                    .opacity(isOwned ? 0.45 : 1.0)

                                    if isOwned {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundColor(UITheme.emerald)
                                            .background(Circle().fill(UITheme.bgDark).padding(1))
                                            .offset(x: 1, y: threeStar ? 5 : 1)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.top, 5)
                .padding(.bottom, 3)
                .padding(.horizontal, 2)
            }

            if !store.currentBuyPlan.splashUnits.isEmpty || !store.currentBuyPlan.holdUnits.isEmpty {
                BuyAndHoldRadarView(store: store, plan: store.currentBuyPlan)
            }

            // Trait Badges + Tempo Roll Summary
            let activeTraits = store.db.activeTraits(for: step.unitApis)
            HStack(spacing: 4) {
                if !activeTraits.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 3.5) {
                            ForEach(activeTraits.prefix(5)) { badge in
                                TraitHexBadgeView(badge: badge, showName: false)
                            }
                        }
                    }
                }
                Spacer(minLength: 4)
                Text(UITheme.cleanText(step.rollAction))
                    .font(.system(size: 9.2, weight: .semibold))
                    .foregroundColor(rollColor(for: step.rollTone))
                    .lineLimit(1)
            }

            // Full-Width 5-Tab Bar (Readable, Zero-Clutter Mobalytics Navigation)
            HStack(spacing: 3.5) {
                drawerTriggerButton(id: 1, symbol: "hexagon.fill", title: "Bàn 4×7")
                drawerTriggerButton(id: 2, symbol: "shield.lefthalf.filled", title: isItemProgressVisible ? "Đồ \(craftedBiSCount)/\(totalBiS)" : "Đồ & Chợ")
                drawerTriggerButton(id: 3, symbol: "book.pages.fill", title: "Giáo Án")
                drawerTriggerButton(id: 4, symbol: "arrow.triangle.2.circlepath", title: "Đổi Bài")
                drawerTriggerButton(id: 5, symbol: "sparkles", title: "Xoay Pro")
            }
            .padding(2.5)
            .background(UITheme.bgDark.opacity(0.9))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.6))
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .padding(8)
        .background(UITheme.cardBg.opacity(0.96))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.65))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func drawerTriggerButton(id: Int, symbol: String, title: String) -> some View {
        let active = store.activeOverlayTab == id
        return Button(action: { store.selectOverlayTab(id) }) {
            HStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 8.2, weight: .semibold))
                Text(title)
                    .font(.system(size: 9.2, weight: active ? .bold : .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4.5)
            .background(active ? UITheme.appleBlue : UITheme.sidebarBg.opacity(0.65))
            .foregroundColor(active ? .white : UITheme.platinum.opacity(0.76))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(active ? UITheme.accentCyan.opacity(0.55) : Color.clear, lineWidth: 0.6)
            )
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var ghostModeStrip: some View {
        HStack(spacing: 6) {
            Image(systemName: "hand.raised.slash.fill")
                .font(.system(size: 9.5))
                .foregroundColor(UITheme.emerald)
            Text("Chế độ xuyên chuột đang bật — Bấm ⌥G để thao tác lại")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundColor(.white.opacity(0.88))
            Spacer()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(UITheme.emerald.opacity(0.12))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(UITheme.emerald.opacity(0.32), lineWidth: 0.6))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    // MARK: - Drawer 1: Honeycomb 4×7 Hex Board + Bench Holds + Unlock Tasks

    private func drawerBoard4x7View(step: CompStepPlan) -> some View {
        let carrySet = Set(store.activePlaybook.carries.map(\.unitApi))
        return VStack(alignment: .leading, spacing: 7) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("Sơ đồ xếp bài Lục Giác 4×7 · Cấp \(step.targetLevel)", systemImage: "hexagon.fill")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(UITheme.platinum)
                    Spacer()
                    Button("Thu gọn") { store.selectOverlayTab(0) }
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(UITheme.accentCyan)
                        .buttonStyle(.plain)
                }

                Board4x7SectionView(
                    store: store,
                    step: step,
                    selectedAltIndex: $selectedAltOpenerIndex,
                    inShopApis: inShopApiSet,
                    carrySet: carrySet,
                    isRerollComp: isRerollPlaystyle
                )
            }
            .padding(8)
            .background(UITheme.cardBg)
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.65))
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

            if !step.transitionOutApis.isEmpty || !step.transitionInApis.isEmpty {
                StageTransitionStripView(store: store, step: step)
            }

            if !store.currentBuyPlan.holdUnits.isEmpty {
                BenchHoldStripView(store: store, holdUnits: store.currentBuyPlan.holdUnits)
            }

            if !store.recommendation.unlockTasks.isEmpty {
                UnlockMiniStripView(store: store)
            }

            if !store.activePlaybook.positioningTips.isEmpty {
                VStack(alignment: .leading, spacing: 3.5) {
                    Label("Mẹo xếp bài cao thủ", systemImage: "viewfinder")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(UITheme.accentCyan)
                    ForEach(store.activePlaybook.positioningTips.prefix(2), id: \.self) { tip in
                        Text("· \(UITheme.cleanText(tip))")
                            .font(.system(size: 9.2))
                            .foregroundColor(.white.opacity(0.84))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(7.5)
                .background(UITheme.cardBg)
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.6))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
    }

    // MARK: - Drawer 2: Đồ & Chợ (Combined Smart Item Tray + Carousel Priority)

    private func drawerCombinedItemsAndCarouselView(step: CompStepPlan) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 3) {
                itemsSubPill(0, symbol: "shield.lefthalf.filled", title: "Khay Đồ Chuẩn")
                itemsSubPill(1, symbol: "cart.fill", title: "Đi Chợ & Lịch Cấp")
            }
            .padding(2.5)
            .background(UITheme.bgDark)
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.5))
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

            if itemsSubTab == 0 {
                drawerSmartItemTrayView(step: step)
            } else {
                drawerCarouselAndLevelingView(step: step)
            }
        }
    }

    private func itemsSubPill(_ id: Int, symbol: String, title: String) -> some View {
        let active = itemsSubTab == id
        return Button(action: { itemsSubTab = id }) {
            HStack(spacing: 3.5) {
                Image(systemName: symbol).font(.system(size: 8.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 9.8, weight: active ? .bold : .medium))
                    .fixedSize(horizontal: true, vertical: false)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4.5)
            .background(active ? UITheme.appleBlue : Color.clear)
            .foregroundColor(active ? .white : .white.opacity(0.68))
            .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Drawer 3: Giáo Án Cao Thủ (Challenger Playbook Tactical Briefing)

    private func drawerChallengerPlaybookView(step: CompStepPlan) -> some View {
        let pb = store.activePlaybook
        let augPrio = !pb.augmentPriority.isEmpty ? pb.augmentPriority : (activeMetaComp?.augmentPriority ?? [])
        let recAugApis = !pb.recommendedAugmentApis.isEmpty ? pb.recommendedAugmentApis : (activeMetaComp?.recommendedAugmentApis ?? [])
        let recAugs = recAugApis.compactMap { api in store.db.snapshot.augments.first(where: { $0.apiName == api }) }
        let stageNotes = pb.stageNotes ?? activeMetaComp?.stageNotes
        let capSwaps = !pb.maxCapSwaps.isEmpty ? pb.maxCapSwaps : (activeMetaComp?.maxCapSwaps ?? [])
        let altBuilds = !pb.altBuilds.isEmpty ? pb.altBuilds : (activeMetaComp?.altBuilds ?? [])

        return ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 7) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        TierBadgeView(tier: activeCompTier, size: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 4) {
                                Text(pb.title)
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                                PatchTrendPill(trend: activePatchTrend, compact: true)
                            }
                            Text("\(pb.authorTag) · \(pb.playstyle.rawValue)")
                                .font(.system(size: 9.2, weight: .medium))
                                .foregroundColor(UITheme.champagne)
                                .lineLimit(1)
                        }
                        Spacer()
                    }
                    if !pb.generalNote.isEmpty {
                        Text(UITheme.cleanText(pb.generalNote))
                            .font(.system(size: 9.5))
                            .foregroundColor(.white.opacity(0.75))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(8)
                .background(UITheme.cardBg)
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(UITheme.champagne.opacity(0.32), lineWidth: 0.7))
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                if !augPrio.isEmpty || !recAugs.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 4) {
                            Label("Ưu tiên Lõi:", systemImage: "sparkles")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundColor(UITheme.champagne)
                            Text(augPrio.map { AugmentCategoryPriority.labelVI(for: $0) }.joined(separator: " › "))
                                .font(.system(size: 9.2, weight: .semibold))
                                .foregroundColor(.white.opacity(0.9))
                                .lineLimit(1)
                            Spacer()
                        }
                        if !recAugs.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 5) {
                                    ForEach(recAugs.prefix(6)) { aug in
                                        HStack(spacing: 4) {
                                            CachedRemoteImage(
                                                url: MetaDatabase.cdnAugmentURL(apiName: aug.apiName),
                                                fallbackText: aug.nameVI,
                                                fallbackColor: UITheme.indigo,
                                                size: 16,
                                                cornerRadius: 3.5
                                            )
                                            Text(aug.nameVI)
                                                .font(.system(size: 8.6, weight: .medium))
                                                .foregroundColor(.white.opacity(0.88))
                                                .lineLimit(1)
                                        }
                                        .padding(.horizontal, 5.5)
                                        .padding(.vertical, 3)
                                        .background(UITheme.sidebarBg)
                                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.5))
                                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                        .help(aug.descVI)
                                    }
                                }
                            }
                        }
                    }
                    .padding(7.5)
                    .background(UITheme.cardBg)
                    .overlay(RoundedRectangle(cornerRadius: 8.5, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.65))
                    .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
                }

                if let notes = stageNotes {
                    playbookBriefingBox(
                        title: "Kịch bản Stage 2 · Stage 3 · Stage 4",
                        symbol: "map.fill",
                        tint: UITheme.accentCyan,
                        bullets: [
                            notes.stage2VI.isEmpty ? nil : "Stage 2: \(notes.stage2VI)",
                            notes.stage3VI.isEmpty ? nil : "Stage 3: \(notes.stage3VI)",
                            notes.stage4VI.isEmpty ? nil : "Stage 4: \(notes.stage4VI)"
                        ].compactMap { $0 }
                    )
                }

                if !capSwaps.isEmpty {
                    let capLines = capSwaps.prefix(4).map { sw -> String in
                        let toNm = store.db.unitsByApi[sw.toUnitApi]?.nameVI ?? sw.toUnitApi
                        let itemStr = sw.itemsVI.isEmpty ? "" : " (\(sw.itemsVI.joined(separator: " + ")))"
                        if sw.fromUnitApis.isEmpty {
                            return "Lên Cấp 9/10 kẹp thêm \(toNm)\(itemStr)"
                        }
                        let fromNm = sw.fromUnitApis.compactMap { store.db.unitsByApi[$0]?.nameVI }.joined(separator: " / ")
                        return "Bỏ \(fromNm) ➔ Thay \(toNm)\(itemStr)"
                    }
                    playbookBriefingBox(
                        title: "Mở trần Cấp 9/10 (Max Cap)",
                        symbol: "arrow.up.forward.circle.fill",
                        tint: UITheme.champagne,
                        bullets: capLines
                    )
                }

                if !altBuilds.isEmpty {
                    let altLines = altBuilds.prefix(3).map { ab in
                        "\(ab.unitNameVI): \(ab.itemsVI.joined(separator: " + "))"
                    }
                    playbookBriefingBox(
                        title: "Biến thể Tạo Tác / Ấn (Alt Builds)",
                        symbol: "wand.and.stars",
                        tint: UITheme.appleBlue,
                        bullets: altLines
                    )
                }

                if !step.checklist.isEmpty {
                    playbookBriefingBox(
                        title: "Việc cần làm ở \(step.title) (\(step.stageHint))",
                        symbol: "checklist",
                        tint: UITheme.accentCyan,
                        bullets: step.checklist
                    )
                }

                if !pb.commitWhen.isEmpty {
                    playbookBriefingBox(
                        title: "Khi nào chốt bài (Commit)",
                        symbol: "checkmark.seal.fill",
                        tint: UITheme.emerald,
                        bullets: pb.commitWhen
                    )
                }

                if !pb.avoidWhen.isEmpty {
                    playbookBriefingBox(
                        title: "Bẫy phải né (Avoid)",
                        symbol: "exclamationmark.triangle.fill",
                        tint: UITheme.crimson,
                        bullets: pb.avoidWhen
                    )
                }

                if !pb.unlockSecrets.isEmpty {
                    playbookBriefingBox(
                        title: "Mẹo Mở Khóa Set 19",
                        symbol: "lock.open.fill",
                        tint: UITheme.champagne,
                        bullets: pb.unlockSecrets
                    )
                }

                if !pb.pivotRoutes.isEmpty {
                    playbookBriefingBox(
                        title: "Hướng xoay bài (Pivot)",
                        symbol: "arrow.triangle.branch",
                        tint: UITheme.appleBlue,
                        bullets: pb.pivotRoutes
                    )
                }
            }
        }
        .frame(maxHeight: 330)
    }

    private func playbookBriefingBox(title: String, symbol: String, tint: Color, bullets: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(tint)
            ForEach(bullets, id: \.self) { line in
                Text("· \(UITheme.cleanText(line))")
                    .font(.system(size: 9.5))
                    .foregroundColor(.white.opacity(0.88))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(tint.opacity(0.08))
        .overlay(RoundedRectangle(cornerRadius: 8.5, style: .continuous).strokeBorder(tint.opacity(0.32), lineWidth: 0.65))
        .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
    }

    private func drawerSmartItemTrayView(step: CompStepPlan) -> some View {
        let entries = bisChecklistEntries
        let ownedCounts = Dictionary(store.flexSelectedComponents.map { ($0, 1) }, uniquingKeysWith: +)
        var neededCounts: [String: Int] = [:]
        for entry in entries where !store.craftedItemKeys.contains(entry.key) {
            let comps = store.db.itemByNameVI[entry.itemNameVI]?.compositionVI ?? []
            for c in comps {
                neededCounts[c, default: 0] += 1
            }
        }

        return VStack(alignment: .leading, spacing: 7) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("Khay Trang Bị Chuẩn (\(craftedBiSCount)/\(max(1, entries.count)) hoàn thành)", systemImage: "shield.lefthalf.filled")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(UITheme.platinum)
                    Spacer()
                    if !store.craftedItemKeys.isEmpty {
                        Button("Đặt lại") { store.craftedItemKeys.removeAll() }
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(.white.opacity(0.62))
                            .buttonStyle(.plain)
                    }
                }

                // BiS Carry / Holder Item Toggle Strip
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(entries, id: \.key) { entry in
                            let done = store.craftedItemKeys.contains(entry.key)
                            let holder = store.db.unitsByApi[entry.holderApi]
                            Button(action: { store.toggleCraftedItem(entry.key) }) {
                                HStack(spacing: 4) {
                                    CachedRemoteImage(
                                        url: store.db.itemIconURL(forNameVI: entry.itemNameVI),
                                        fallbackText: entry.itemNameVI,
                                        fallbackColor: UITheme.champagne,
                                        size: 19,
                                        cornerRadius: 4
                                    )
                                    VStack(alignment: .leading, spacing: 0.5) {
                                        Text(entry.itemNameVI)
                                            .font(.system(size: 9, weight: .semibold))
                                            .foregroundColor(done ? UITheme.emerald : .white)
                                            .strikethrough(done)
                                            .lineLimit(1)
                                        Text(holder?.nameVI ?? "Chủ lực")
                                            .font(.system(size: 7.8))
                                            .foregroundColor(.white.opacity(0.56))
                                            .lineLimit(1)
                                    }
                                    Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 9.5))
                                        .foregroundColor(done ? UITheme.emerald : .white.opacity(0.35))
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                                .background(done ? UITheme.emerald.opacity(0.14) : UITheme.sidebarBg)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(done ? UITheme.emerald.opacity(0.55) : UITheme.cardBorder, lineWidth: 0.65)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Needed vs Owned Base Components Strip
                if !neededCounts.isEmpty {
                    HStack(spacing: 4) {
                        Text("Mảnh thiếu:")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(.white.opacity(0.68))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 4) {
                                ForEach(MetaDatabase.componentNameMap, id: \.api) { comp in
                                    let need = neededCounts[comp.nameVI] ?? 0
                                    if need > 0 {
                                        let have = ownedCounts[comp.nameVI] ?? 0
                                        let satisfied = have >= need
                                        Button(action: { store.addFlexComponent(comp.nameVI) }) {
                                            HStack(spacing: 3) {
                                                CachedRemoteImage(
                                                    url: MetaDatabase.cdnItemURL(apiName: comp.api),
                                                    fallbackText: comp.shortLabel,
                                                    fallbackColor: UITheme.amber,
                                                    size: 14,
                                                    cornerRadius: 3
                                                )
                                                Text("\(have)/\(need)")
                                                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                                    .foregroundColor(satisfied ? UITheme.emerald : UITheme.champagne)
                                            }
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2.5)
                                            .background(satisfied ? UITheme.emerald.opacity(0.14) : UITheme.sidebarBg)
                                            .overlay(RoundedRectangle(cornerRadius: 4.5, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.5))
                                            .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                                        }
                                        .buttonStyle(.plain)
                                        .help("Bấm để đánh dấu đang có \(comp.nameVI)")
                                    }
                                }
                            }
                        }
                        if !store.flexSelectedComponents.isEmpty {
                            Button("Xóa mảnh") { store.flexSelectedComponents.removeAll() }
                                .font(.system(size: 8.5, weight: .medium))
                                .foregroundColor(.white.opacity(0.52))
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(8)
            .background(UITheme.cardBg)
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.65))
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

            InGameLeftoverComponentCard(
                store: store,
                currentStep: step,
                selectedComponentFilter: $selectedComponentFilter
            )

            if let primaryCarry = store.activePlaybook.carries.first.flatMap({ store.db.unitsByApi[$0.unitApi] }),
               let bis = primaryCarry.curatedBIS,
               (!bis.radiantsVI.isEmpty || !bis.artifactsVI.isEmpty) {
                VStack(alignment: .leading, spacing: 5) {
                    Label("Đập Ánh Sáng & Tạo Tác Ornn cho \(primaryCarry.nameVI)", systemImage: "sparkles")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(UITheme.champagne)
                    HStack(spacing: 6) {
                        if !bis.radiantsVI.isEmpty {
                            HStack(spacing: 3) {
                                Text("Ánh sáng:")
                                    .font(.system(size: 8.5, weight: .semibold))
                                    .foregroundColor(.white.opacity(0.65))
                                ForEach(bis.radiantsVI.prefix(3), id: \.self) { rName in
                                    CachedRemoteImage(
                                        url: store.db.itemIconURL(forNameVI: rName),
                                        fallbackText: rName,
                                        fallbackColor: UITheme.champagne,
                                        size: 16,
                                        cornerRadius: 3.5
                                    )
                                    .help(rName)
                                }
                            }
                        }
                        if !bis.artifactsVI.isEmpty {
                            HStack(spacing: 3) {
                                Text("Ornn:")
                                    .font(.system(size: 8.5, weight: .semibold))
                                    .foregroundColor(.white.opacity(0.65))
                                ForEach(bis.artifactsVI.prefix(3), id: \.self) { aName in
                                    CachedRemoteImage(
                                        url: store.db.itemIconURL(forNameVI: aName),
                                        fallbackText: aName,
                                        fallbackColor: UITheme.accentCyan,
                                        size: 16,
                                        cornerRadius: 3.5
                                    )
                                    .help(aName)
                                }
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
                .padding(7.5)
                .background(UITheme.cardBg)
                .overlay(RoundedRectangle(cornerRadius: 8.5, style: .continuous).strokeBorder(UITheme.champagne.opacity(0.28), lineWidth: 0.6))
                .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
            }
        }
    }

    // MARK: - Drawer 3: Đi Chợ (Carousel Priority + Holders + Stage Leveling Schedule)

    private func drawerCarouselAndLevelingView(step: CompStepPlan) -> some View {
        let entries = bisChecklistEntries
        var compDemand: [String: (count: Int, items: [String])] = [:]
        for entry in entries where !store.craftedItemKeys.contains(entry.key) {
            let comps = store.db.itemByNameVI[entry.itemNameVI]?.compositionVI ?? []
            for c in comps {
                var cur = compDemand[c] ?? (0, [])
                cur.count += 1
                if !cur.items.contains(entry.itemNameVI) {
                    cur.items.append(entry.itemNameVI)
                }
                compDemand[c] = cur
            }
        }
        let rankedComps = MetaDatabase.componentNameMap
            .compactMap { entry -> (api: String, nameVI: String, shortLabel: String, count: Int, items: [String])? in
                guard let info = compDemand[entry.nameVI], info.count > 0 else { return nil }
                return (entry.api, entry.nameVI, entry.shortLabel, info.count, info.items)
            }
            .sorted { $0.count > $1.count }

        return VStack(alignment: .leading, spacing: 7) {
            // Carousel Priority Card
            let proCarouselChips = resolvedCarouselChips()
            VStack(alignment: .leading, spacing: 5.5) {
                HStack {
                    Label("Ưu tiên Đi Chợ (Thách Đấu & Đồ thiếu)", systemImage: "cart.fill")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(UITheme.champagne)
                    Spacer()
                    Text(!proCarouselChips.isEmpty && !store.activePlaybook.carouselPriorityApis.isEmpty ? "Theo Pro Priority" : "Xếp theo tần suất")
                        .font(.system(size: 8.5, design: .monospaced))
                        .foregroundColor(.white.opacity(0.45))
                }

                if !proCarouselChips.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(Array(proCarouselChips.enumerated()), id: \.offset) { idx, chip in
                                if idx > 0 {
                                    Text("›")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundColor(.white.opacity(0.4))
                                }
                                HStack(spacing: 4) {
                                    Text("#\(idx + 1)")
                                        .font(.system(size: 8.8, weight: .black, design: .monospaced))
                                        .foregroundColor(idx == 0 ? UITheme.champagne : UITheme.accentCyan)
                                    CachedRemoteImage(
                                        url: MetaDatabase.cdnItemURL(apiName: chip.api),
                                        fallbackText: chip.nameVI,
                                        fallbackColor: UITheme.champagne,
                                        size: 17,
                                        cornerRadius: 4
                                    )
                                    Text(chip.nameVI)
                                        .font(.system(size: 8.8, weight: .semibold))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 3.5)
                                .background(idx == 0 ? UITheme.champagne.opacity(0.14) : UITheme.sidebarBg)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(idx == 0 ? UITheme.champagne.opacity(0.5) : UITheme.cardBorder, lineWidth: 0.6)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                        }
                    }
                }

                if rankedComps.isEmpty && proCarouselChips.isEmpty {
                    Text("Đã đủ trang bị chuẩn cho giai đoạn hiện tại.")
                        .font(.system(size: 10))
                        .foregroundColor(UITheme.emerald)
                } else if !rankedComps.isEmpty {
                    HStack(spacing: 5) {
                        ForEach(Array(rankedComps.prefix(4).enumerated()), id: \.element.api) { idx, c in
                            HStack(spacing: 4) {
                                Text("#\(idx + 1)")
                                    .font(.system(size: 9, weight: .black, design: .monospaced))
                                    .foregroundColor(idx == 0 ? UITheme.champagne : UITheme.accentCyan)
                                CachedRemoteImage(
                                    url: MetaDatabase.cdnItemURL(apiName: c.api),
                                    fallbackText: c.shortLabel,
                                    fallbackColor: UITheme.champagne,
                                    size: 18,
                                    cornerRadius: 4
                                )
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(c.shortLabel)
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    Text("Cần ×\(c.count)")
                                        .font(.system(size: 8, design: .monospaced))
                                        .foregroundColor(.white.opacity(0.6))
                                }
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .background(idx == 0 ? UITheme.champagne.opacity(0.14) : UITheme.sidebarBg)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(idx == 0 ? UITheme.champagne.opacity(0.5) : UITheme.cardBorder, lineWidth: 0.6)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .help("\(c.nameVI) (Cần \(c.count)) → \(c.items.joined(separator: ", "))")
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(8)
            .background(UITheme.cardBg)
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.65))
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

            // Carry BiS + Cầm Đồ Hộ
            StepItemHoldersCard(store: store, step: step) {
                itemsSubTab = 0
            }

            // Stage Leveling Schedule
            VStack(alignment: .leading, spacing: 4.5) {
                Label("Lịch Lên Cấp & Roll chuẩn", systemImage: "calendar.badge.clock")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(UITheme.platinum)

                ForEach(Array(store.activePlaybook.stages.enumerated()), id: \.element.id) { idx, stp in
                    let isCur = idx == currentStepIndex
                    Button(action: { store.selectedStageBoardIndex = idx }) {
                        HStack(spacing: 6) {
                            Text("Lv.\(stp.targetLevel)")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundColor(isCur ? .white : UITheme.accentCyan)
                                .frame(width: 30, alignment: .leading)
                            Text(stp.stageHint)
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundColor(.white.opacity(0.6))
                                .frame(width: 52, alignment: .leading)
                            Text(UITheme.cleanText(stp.levelAction))
                                .font(.system(size: 9.5, weight: isCur ? .semibold : .regular))
                                .foregroundColor(.white.opacity(0.9))
                                .lineLimit(1)
                            Spacer(minLength: 2)
                            Text(UITheme.cleanText(stp.rollAction))
                                .font(.system(size: 8.8, weight: .medium))
                                .foregroundColor(rollColor(for: stp.rollTone))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 4)
                        .background(isCur ? UITheme.surfaceSelected : UITheme.sidebarBg.opacity(0.7))
                        .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(8)
            .background(UITheme.cardBg)
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.65))
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
    }

    // MARK: - Drawer 4: Comps Tier List & Curated Playbooks Switcher

    private var drawerCompsSwitcherView: some View {
        let q = MetaDatabase.normalize(compSearchQuery)
        let curatedPlaybooks = store.db.curatedPlaybooks.filter { pb in
            let styleMatch: Bool = {
                switch compFilterMode {
                case "curated", "all": return true
                case "S": return pb.tier.hasPrefix("S")
                case "A": return pb.tier.hasPrefix("A")
                case "Fast 8": return pb.playstyle == .fast8
                case "Fast 9": return pb.playstyle == .fast9
                case "Reroll": return pb.playstyle == .reroll6 || pb.playstyle == .reroll7
                default: return true
                }
            }()
            guard styleMatch else { return false }
            if q.isEmpty { return true }
            if let hay = store.db.curatedSearchHaystackById[pb.id] {
                return hay.contains(q)
            }
            return MetaDatabase.normalize(pb.title + " " + pb.authorTag).contains(q)
        }
        let curatedLinkedCompIds = Set(curatedPlaybooks.compactMap(\.linkedCompId))

        let filteredComps = store.db.snapshot.comps.filter { comp in
            if compFilterMode == "curated" { return false }
            if curatedLinkedCompIds.contains(comp.id) { return false }
            let filterMatch: Bool = {
                switch compFilterMode {
                case "S": return comp.tier == "S"
                case "A": return comp.tier == "A"
                case "X": return comp.tier == "X" || comp.proTier == "X"
                case "trend_up": return comp.patchTrend == .rising || comp.patchTrend == .new
                case "Fast 8": return comp.style.lowercased().contains("fast 8")
                case "Fast 9": return comp.style.lowercased().contains("fast 9")
                case "Reroll": return comp.style.lowercased().contains("reroll")
                default: return true
                }
            }()
            guard filterMatch else { return false }
            if q.isEmpty { return true }
            return store.db.compSearchHaystackById[comp.id]?.contains(q) ?? false
        }

        return VStack(alignment: .leading, spacing: 7) {
            MacSearchField("Tìm giáo án, tên đội hình, tướng...", text: $compSearchQuery, width: 436)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    compFilterChip("Tất cả", key: "all")
                    compFilterChip("★ Giáo Án", key: "curated")
                    compFilterChip("Tăng ↑ / Mới", key: "trend_up")
                    compFilterChip("Hạng S", key: "S")
                    compFilterChip("Hạng A", key: "A")
                    compFilterChip("Hạng X (ĐK)", key: "X")
                    compFilterChip("Fast 8", key: "Fast 8")
                    compFilterChip("Reroll", key: "Reroll")
                    compFilterChip("Fast 9", key: "Fast 9")
                }
            }

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 6) {
                    ForEach(curatedPlaybooks) { pb in
                        let isPinned = store.activePlaybook.id == pb.id || store.activePlaybook.title == pb.title
                        let carryMap = Dictionary(pb.carries.map { ($0.unitApi, $0.itemsVI) }, uniquingKeysWith: { a, _ in a })
                        let finalApis = carriesFirstOrder(pb.stages.last?.unitApis ?? [], carries: pb.carries)
                        let pbIsReroll = pb.playstyle == .reroll6 || pb.playstyle == .reroll7

                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 7) {
                                TierBadgeView(tier: pb.tier.hasPrefix("S") ? "S" : pb.tier, size: 22)

                                VStack(alignment: .leading, spacing: 1.5) {
                                    HStack(spacing: 4.5) {
                                        Text(pb.title)
                                            .font(.system(size: 11.2, weight: .bold))
                                            .foregroundColor(UITheme.platinum)
                                            .lineLimit(1)
                                        Text("★ GIÁO ÁN")
                                            .font(.system(size: 7.5, weight: .black))
                                            .padding(.horizontal, 4.5).padding(.vertical, 1.5)
                                            .background(UITheme.champagne.opacity(0.22))
                                            .foregroundColor(UITheme.champagne)
                                            .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                                    }
                                    Text("\(pb.playstyle.rawValue) · \(pb.authorTag)")
                                        .font(.system(size: 9))
                                        .foregroundColor(UITheme.champagne.opacity(0.86))
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 4)

                                Button(action: {
                                    store.savePlaybook(pb, activate: true)
                                    store.selectOverlayTab(0)
                                }) {
                                    Text(isPinned ? "Đang ghim" : "Ghim bài")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(isPinned ? UITheme.emerald.opacity(0.2) : UITheme.champagne)
                                        .foregroundColor(isPinned ? UITheme.emerald : UITheme.bgDark)
                                        .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }

                            HStack(spacing: 5) {
                                ForEach(finalApis.prefix(8), id: \.self) { api in
                                    if let u = store.db.unitsByApi[api] {
                                        let items = carryMap[api] ?? []
                                        VisualUnitTile(
                                            unit: u,
                                            itemNamesVI: items,
                                            db: store.db,
                                            isInShop: false,
                                            avatarSize: 31,
                                            showName: false,
                                            isThreeStar: pbIsReroll && carryMap[api] != nil
                                        )
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                        }
                        .padding(8)
                        .background(isPinned ? UITheme.emerald.opacity(0.08) : UITheme.cardBg)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                .strokeBorder(isPinned ? UITheme.emerald.opacity(0.45) : UITheme.champagne.opacity(0.32), lineWidth: 0.7)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
                    }

                    ForEach(filteredComps.prefix(32)) { comp in
                        let isPinned = store.activePlaybook.linkedCompId == comp.id || store.activePlaybook.title == comp.title
                        let carryMap = Dictionary(comp.carries.map { ($0.unitApi, $0.itemsVI) }, uniquingKeysWith: { a, _ in a })
                        let compIsReroll = comp.style.lowercased().contains("reroll")
                        let orderedUnits = carriesFirstOrder(comp.unitApis, carries: comp.carries)

                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 7) {
                                TierBadgeView(tier: comp.proTier == "X" ? "X" : comp.tier, size: 22)

                                VStack(alignment: .leading, spacing: 1) {
                                    HStack(spacing: 4) {
                                        Text(comp.title)
                                            .font(.system(size: 11.5, weight: .bold))
                                            .foregroundColor(UITheme.platinum)
                                            .lineLimit(1)
                                        PatchTrendPill(trend: comp.patchTrend, compact: true)
                                    }
                                    Text("\(comp.style) · TB \(String(format: "%.2f", comp.avgPlacement)) · Top4 \(Int(comp.top4Rate.rounded()))%")
                                        .font(.system(size: 9.2, design: .monospaced))
                                        .foregroundColor(.white.opacity(0.62))
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 4)

                                Button(action: {
                                    store.useMetaCompImmediately(comp)
                                    store.selectOverlayTab(0)
                                }) {
                                    Text(isPinned ? "Đang ghim" : "Ghim bài")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(isPinned ? UITheme.emerald.opacity(0.2) : UITheme.appleBlue)
                                        .foregroundColor(isPinned ? UITheme.emerald : .white)
                                        .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }

                            HStack(spacing: 5) {
                                ForEach(orderedUnits.prefix(8), id: \.self) { api in
                                    if let u = store.db.unitsByApi[api] {
                                        let items = carryMap[api] ?? []
                                        VisualUnitTile(
                                            unit: u,
                                            itemNamesVI: items,
                                            db: store.db,
                                            isInShop: false,
                                            avatarSize: 31,
                                            showName: false,
                                            isThreeStar: compIsReroll && carryMap[api] != nil
                                        )
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                        }
                        .padding(8)
                        .background(isPinned ? UITheme.emerald.opacity(0.08) : UITheme.cardBg)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                .strokeBorder(isPinned ? UITheme.emerald.opacity(0.45) : UITheme.cardBorder, lineWidth: 0.65)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
                    }
                }
            }
            .frame(height: 315)
        }
    }

    private func compFilterChip(_ title: String, key: String) -> some View {
        let active = compFilterMode == key
        return Button(action: { compFilterMode = key }) {
            Text(title)
                .font(.system(size: 10, weight: active ? .bold : .medium))
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(active ? UITheme.appleBlue : UITheme.cardBg)
                .foregroundColor(active ? .white : .white.opacity(0.72))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.5))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Drawer 5: Pro Flex & Calculators

    private func drawerProFlexView(step: CompStepPlan) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 3) {
                proSubPill(0, symbol: "wand.and.stars", title: "Gợi bài 2-1")
                proSubPill(1, symbol: "percent", title: "Tỉ lệ Roll & Bể")
                proSubPill(2, symbol: "person.2", title: "Soi Lobby")
            }
            .padding(2.5)
            .background(UITheme.bgDark)
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.5))
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

            if proSubTab == 0 {
                FlexLineFinderInlineView(store: store)
            } else if proSubTab == 1 {
                RolldownPoolCalculatorView(store: store, step: step)
            } else {
                lobbyTrackerCompactView
            }
        }
    }

    private func proSubPill(_ id: Int, symbol: String, title: String) -> some View {
        let active = proSubTab == id
        return Button(action: { proSubTab = id }) {
            HStack(spacing: 3.5) {
                Image(systemName: symbol).font(.system(size: 8.5, weight: .semibold))
                Text(title).font(.system(size: 10, weight: active ? .bold : .medium))
                    .fixedSize(horizontal: true, vertical: false)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4.5)
            .background(active ? UITheme.appleBlue : Color.clear)
            .foregroundColor(active ? .white : .white.opacity(0.68))
            .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var lobbyTrackerCompactView: some View {
        let nextIds = OpponentScoutEntry.nextLikelyOpponentIds(from: store.opponentEntries)
        let activeId = store.activePlaybook.linkedCompId ?? store.activePlaybook.id
        let quickTagComps = Array(store.db.snapshot.comps.filter { $0.tier == "S" || $0.tier == "A" }.prefix(10))

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Label("Soi Lobby (Khả dĩ: \(nextIds.count) nhà)", systemImage: "person.2")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.white.opacity(0.92))
                if !store.liveLobbyStatusText.isEmpty {
                    Text(store.liveLobbyStatusText)
                        .font(.system(size: 8.2, weight: .medium, design: .monospaced))
                        .foregroundColor(UITheme.emerald)
                        .lineLimit(1)
                }
                Spacer()
                Button(action: { store.scoutLiveLobbyManually() }) {
                    Label(store.isScoutingLobby ? "Đang soi..." : "Quét 7 nhà", systemImage: "antenna.radiowaves.left.and.right")
                        .font(.system(size: 8.8, weight: .semibold))
                        .foregroundColor(UITheme.champagne)
                }
                .buttonStyle(.plain)
                .disabled(store.isScoutingLobby)
                Text("·").font(.system(size: 9)).foregroundColor(.white.opacity(0.35))
                Button("Reset vòng") { store.resetOpponentPoolKeepTags() }
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(UITheme.accentCyan)
                    .buttonStyle(.plain)
                Text("·").font(.system(size: 9)).foregroundColor(.white.opacity(0.35))
                Button("Làm mới") { store.resetLobbyTracker() }
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(.white.opacity(0.6))
                    .buttonStyle(.plain)
            }

            ForEach(store.opponentEntries) { opp in
                let isLikelyNext = nextIds.contains(opp.id)
                let taggedComp = opp.taggedCompId.flatMap { tid in store.db.snapshot.comps.first(where: { $0.id == tid }) }
                let isContestingUs = opp.taggedCompId != nil && (opp.taggedCompId == activeId || opp.taggedCompId == store.activePlaybook.id)

                HStack(spacing: 5) {
                    Circle()
                        .fill(opp.isEliminated ? Color.gray.opacity(0.4) : (isLikelyNext ? UITheme.crimson : UITheme.emerald.opacity(0.65)))
                        .frame(width: 6, height: 6)

                    if let rid = opp.riotId, !rid.isEmpty {
                        Button(action: { store.openWebPlayerProfile(region: store.detectedRegion, riotId: rid) }) {
                            HStack(spacing: 3.5) {
                                Text(opp.name)
                                    .font(.system(size: 10, weight: isLikelyNext ? .semibold : .regular))
                                    .foregroundColor(opp.isEliminated ? .white.opacity(0.35) : .white)
                                    .strikethrough(opp.isEliminated)
                                    .lineLimit(1)
                                if let rb = opp.rankBadge, !rb.isEmpty, rb != "—" {
                                    Text(rb)
                                        .font(.system(size: 7.8, weight: .bold, design: .monospaced))
                                        .padding(.horizontal, 3.5).padding(.vertical, 1)
                                        .background(UITheme.accentCyan.opacity(0.18))
                                        .foregroundColor(UITheme.accentCyan)
                                        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .help("Bấm để mở hồ sơ \(rid) trên Web")
                    } else {
                        Text(opp.name)
                            .font(.system(size: 10, weight: isLikelyNext ? .semibold : .regular))
                            .foregroundColor(opp.isEliminated ? .white.opacity(0.35) : .white)
                            .strikethrough(opp.isEliminated)
                    }

                    if isLikelyNext && !opp.isEliminated {
                        Text("Sắp gặp")
                            .font(.system(size: 8, weight: .semibold))
                            .padding(.horizontal, 4.5).padding(.vertical, 1)
                            .background(UITheme.crimson.opacity(0.22))
                            .foregroundColor(UITheme.crimson)
                            .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                    } else if let st = opp.lastFoughtStage {
                        Text("(\(st))")
                            .font(.system(size: 8.5, design: .monospaced))
                            .foregroundColor(.white.opacity(0.5))
                    }

                    Menu {
                        if let rid = opp.riotId, !rid.isEmpty {
                            Button("Mở hồ sơ \(rid)") { store.openWebPlayerProfile(region: store.detectedRegion, riotId: rid) }
                            Divider()
                        }
                        Button("Bỏ gắn bài") { store.tagOpponentComp(slotId: opp.id, compId: nil) }
                        Divider()
                        ForEach(quickTagComps) { cmp in
                            Button("[\(cmp.tier)] \(cmp.title)") {
                                store.tagOpponentComp(slotId: opp.id, compId: cmp.id)
                            }
                        }
                    } label: {
                        Text(taggedComp?.title ?? opp.otpCompTitle ?? "+ Gắn bài")
                            .font(.system(size: 8.5, weight: isContestingUs ? .bold : .medium))
                            .lineLimit(1)
                            .frame(maxWidth: 102, alignment: .leading)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(isContestingUs ? UITheme.amber.opacity(0.22) : Color.white.opacity(0.06))
                            .foregroundColor(isContestingUs ? UITheme.amber : .white.opacity(0.72))
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .disabled(opp.isEliminated)

                    Spacer(minLength: 2)

                    Button(action: { store.markFoughtOpponent(opp.id) }) {
                        Text("Vừa gặp")
                            .font(.system(size: 8.5, weight: .medium))
                            .padding(.horizontal, 5.5).padding(.vertical, 2.5)
                            .background(Color.white.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(opp.isEliminated)

                    Button(action: { store.toggleOpponentEliminated(opp.id) }) {
                        Image(systemName: opp.isEliminated ? "arrow.uturn.backward" : "xmark")
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundColor(.white.opacity(0.55))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 6.5).padding(.vertical, 3.5)
                .background(isLikelyNext && !opp.isEliminated ? UITheme.crimson.opacity(0.09) : UITheme.sidebarBg.opacity(0.7))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
        .padding(8)
        .background(UITheme.cardBg)
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.6))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func rollColor(for tone: String) -> Color {
        switch tone {
        case "allin": return UITheme.emerald
        case "slow": return UITheme.amber
        default: return Color.white.opacity(0.68)
        }
    }

    @ViewBuilder
    private var toastBannerView: some View {
        if let toast = store.toastMessage {
            Text(toast)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(UITheme.bgDark)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(UITheme.platinum)
                .clipShape(Capsule())
                .padding(.top, 8)
        }
    }
}

// MARK: - Pool & Rolldown Probability Calculator (Pro)

private struct RolldownPoolCalculatorView: View {
    @ObservedObject var store: OverlayStateStore
    let step: CompStepPlan

    var body: some View {
        let liveLv = store.telemetry.level ?? step.targetLevel
        let shopOdds = ShopOddsAndMath.odds(forLevel: liveLv)

        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Tỉ lệ cửa hàng Lv.\(shopOdds.level)")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(.white)
                Spacer()
                ForEach(0..<5, id: \.self) { idx in
                    let pct = shopOdds.probabilities[idx]
                    if pct > 0 {
                        Text("\(idx + 1)v:\(pct)%")
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .foregroundColor(UITheme.costColor(idx + 1))
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 2)
                            .background(UITheme.sidebarBg)
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                }
            }

            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Text("Đang cầm:")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundColor(.white.opacity(0.65))
                    Button("-") { store.adjustOwnedCarryCopies(-1) }
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 20, height: 20).background(Color.white.opacity(0.08)).clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous)).buttonStyle(.plain)
                    Text("\(store.ownedCarryCopies)")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundColor(UITheme.emerald)
                        .frame(minWidth: 16)
                    Button("+") { store.adjustOwnedCarryCopies(1) }
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 20, height: 20).background(Color.white.opacity(0.08)).clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous)).buttonStyle(.plain)
                }

                Spacer()

                HStack(spacing: 3.5) {
                    Text(store.autoScoutContestedCarryCopies > 0 ? "Bị tranh (Soi):" : "Bị tranh:")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundColor(store.autoScoutContestedCarryCopies > 0 ? UITheme.amber : .white.opacity(0.65))
                    ForEach([0, 2, 4, 6], id: \.self) { cVal in
                        let act = store.effectiveContestedCarryCopies == cVal
                        Button("\(cVal)\(cVal == 6 ? "+" : "")") {
                            store.setContestedCarryCopies(cVal)
                        }
                        .font(.system(size: 9.5, weight: act ? .bold : .medium, design: .monospaced))
                        .padding(.horizontal, 5.5).padding(.vertical, 2.5)
                        .background(act ? UITheme.appleBlue : UITheme.sidebarBg)
                        .foregroundColor(act ? .white : .white.opacity(0.75))
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(7)
            .background(UITheme.bgDark.opacity(0.6))
            .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))

            if store.hasProAccess {
                if let est = store.recommendation.rolldownEstimate {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Mục tiêu: \(est.targetNameVI) (\(est.targetCost)v)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.white)
                            Spacer()
                            Text("Còn \(est.remainingPoolCopies) bản sao trong bể")
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundColor(est.remainingPoolCopies <= 3 ? UITheme.crimson : UITheme.emerald)
                        }

                        Text(UITheme.cleanText(est.summaryVI))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(.white.opacity(0.88))

                        if let advise = est.levelVsRollAdviceVI {
                            Text(UITheme.cleanText(advise))
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(est.shouldPushLevelFirst ? UITheme.accentCyan : UITheme.emerald)
                        }
                    }
                    .padding(8)
                    .background(UITheme.sidebarBg.opacity(0.8))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }

                if let econ = store.recommendation.economyProjection {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(UITheme.cleanText(econ.headlineVI))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(econ.isBrokeWarning ? UITheme.crimson : UITheme.champagne)
                        Text(UITheme.cleanText(econ.detailVI))
                            .font(.system(size: 9.5))
                            .foregroundColor(.white.opacity(0.7))
                    }
                    .padding(8)
                    .background(UITheme.sidebarBg.opacity(0.7))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Mở khóa Toán Siêu Bội Bể Tướng & Dự phóng Lãi kép", systemImage: "lock.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(UITheme.champagne)
                    Text("Tính xác suất ra tướng theo số bản sao bị nhà khác tranh & thời điểm bấm lên cấp tối ưu.")
                        .font(.system(size: 9.5))
                        .foregroundColor(.white.opacity(0.66))
                    Button(store.remainingFreeProSessionsToday > 0 ? "Dùng thử miễn phí 40p (\(store.remainingFreeProSessionsToday)/3)" : "Xem gói Pro") {
                        store.unlockFreeProMatchSession()
                    }
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(UITheme.champagne)
                    .foregroundColor(UITheme.bgDark)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .buttonStyle(.plain)
                }
                .padding(9)
                .background(UITheme.champagne.opacity(0.08))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(UITheme.champagne.opacity(0.32), lineWidth: 0.7))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .padding(8)
        .background(UITheme.cardBg)
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.6))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

// MARK: - Inline AI Flex Line Finder

private struct FlexLineFinderInlineView: View {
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
            limit: 4,
            contestedCompIds: store.effectiveContestedCompIds
        )
    }

    var body: some View {
        let matches = cachedMatches

        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Chọn mảnh trang bị đang có (bấm nhiều lần nếu trùng):")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.white.opacity(0.82))
                Spacer()
                if !store.flexSelectedComponents.isEmpty {
                    Button("Xóa hết") { store.flexSelectedComponents.removeAll() }
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundColor(.white.opacity(0.6))
                        .buttonStyle(.plain)
                }
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 5), spacing: 4) {
                ForEach(MetaDatabase.componentNameMap, id: \.api) { comp in
                    Button(action: { store.addFlexComponent(comp.nameVI) }) {
                        HStack(spacing: 3) {
                            CachedRemoteImage(url: MetaDatabase.cdnItemURL(apiName: comp.api), fallbackText: comp.shortLabel, fallbackColor: UITheme.amber, size: 15, cornerRadius: 3.5)
                            Text(comp.shortLabel).font(.system(size: 8.5, weight: .medium)).foregroundColor(.white).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 3.5)
                        .background(UITheme.sidebarBg)
                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.5))
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }

            if !store.flexSelectedComponents.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        Text("Đang cầm:").font(.system(size: 9.5, weight: .medium)).foregroundColor(.white.opacity(0.65))
                        ForEach(Array(store.flexSelectedComponents.enumerated()), id: \.offset) { idx, name in
                            Button(action: { store.removeFlexComponent(at: idx) }) {
                                HStack(spacing: 3) {
                                    CachedRemoteImage(url: store.db.itemIconURL(forNameVI: name), fallbackText: name, fallbackColor: UITheme.amber, size: 14, cornerRadius: 3)
                                    Image(systemName: "xmark").font(.system(size: 7.5, weight: .bold)).foregroundColor(.white.opacity(0.65))
                                }
                                .padding(.horizontal, 5).padding(.vertical, 2)
                                .background(UITheme.amber.opacity(0.14))
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if let topMatch = matches.first, let carousel = topMatch.carouselPriorityVI, store.hasProAccess {
                HStack(spacing: 6) {
                    Image(systemName: "target")
                        .font(.system(size: 10))
                        .foregroundColor(UITheme.champagne)
                    Text("Đi chợ ưu tiên: \(carousel)")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.white)
                    Spacer()
                }
                .padding(.horizontal, 8).padding(.vertical, 4.5)
                .background(UITheme.champagne.opacity(0.11))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(UITheme.champagne.opacity(0.3), lineWidth: 0.6))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }

            VStack(spacing: 5) {
                ForEach(Array(matches.enumerated()), id: \.element.id) { idx, m in
                    if idx == 0 && !store.hasProAccess {
                        HStack(spacing: 7) {
                            Text("\(m.matchScore)%")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundColor(UITheme.champagne)
                                .padding(.horizontal, 5).padding(.vertical, 3.5)
                                .background(UITheme.champagne.opacity(0.16))
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))

                            VStack(alignment: .leading, spacing: 1) {
                                Label("Bài #1 tối ưu nhất (Pro)", systemImage: "lock.fill")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundColor(UITheme.champagne)
                                    .lineLimit(1)
                                Text("Phân hoạch mảnh không trùng & đồ Đi Chợ")
                                    .font(.system(size: 9))
                                    .foregroundColor(.white.opacity(0.62))
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button(store.remainingFreeProSessionsToday > 0 ? "Thử (\(store.remainingFreeProSessionsToday)/3)" : "Mở Pro") {
                                store.unlockFreeProMatchSession()
                            }
                            .font(.system(size: 9.5, weight: .bold))
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(UITheme.champagne)
                            .foregroundColor(UITheme.bgDark)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 7).padding(.vertical, 6)
                        .background(UITheme.champagne.opacity(0.08))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(UITheme.champagne.opacity(0.35), lineWidth: 0.7))
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    } else {
                        HStack(spacing: 7) {
                            Text("\(m.matchScore)%")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundColor(m.matchScore >= 75 ? UITheme.emerald : .white)
                                .padding(.horizontal, 5).padding(.vertical, 3.5)
                                .background(m.matchScore >= 75 ? UITheme.emerald.opacity(0.16) : Color.white.opacity(0.08))
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))

                            VStack(alignment: .leading, spacing: 1) {
                                Text("[\(m.comp.tier)] \(m.comp.title)")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                                Text(UITheme.cleanText(m.reasonVI))
                                    .font(.system(size: 9))
                                    .foregroundColor(.white.opacity(0.65))
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button("Ghim") {
                                store.useMetaCompImmediately(m.comp)
                                store.selectOverlayTab(0)
                            }
                            .font(.system(size: 9.5, weight: .bold))
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(UITheme.appleBlue)
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 7).padding(.vertical, 5)
                        .background(UITheme.sidebarBg.opacity(0.8))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.5))
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                }
            }
        }
        .padding(8)
        .background(UITheme.cardBg)
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.6))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onAppear { recomputeMatches() }
        .onChange(of: flexInputKey) { _, _ in recomputeMatches() }
    }
}

// MARK: - Subviews

private struct OverlayCollapsedPill: View {
    @ObservedObject var store: OverlayStateStore
    let tier: String
    let step: CompStepPlan

    var body: some View {
        HStack(spacing: 6) {
            TierBadgeView(tier: tier, size: 19)

            Text(store.activePlaybook.title)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(UITheme.platinum)
                .lineLimit(1)

            if let st = store.telemetry.stage?.label {
                Text(st)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundColor(UITheme.emerald)
            }

            Spacer(minLength: 2)

            MacToolbarIconButton(symbol: "doc.on.doc", helpText: "Chép mã đội hình Thông Minh") {
                store.copySmartTeamCode()
            }
            MacToolbarIconButton(symbol: "chevron.down", helpText: "Mở rộng (⌥T)") {
                store.toggleCollapsed()
            }
        }
        .padding(.horizontal, 8)
        .frame(width: 260, height: 34)
        .macGlassSurface(material: .hudWindow, cornerRadius: 10)
    }
}

private struct Board4x7SectionView: View {
    @ObservedObject var store: OverlayStateStore
    let step: CompStepPlan
    @Binding var selectedAltIndex: Int
    let inShopApis: Set<String>
    let carrySet: Set<String>
    let isRerollComp: Bool

    private var activeUnitsAndPositions: (apis: [String], placed: [PlacedUnit]) {
        if selectedAltIndex > 0 && selectedAltIndex - 1 < step.altOpeners.count {
            let alt = step.altOpeners[selectedAltIndex - 1]
            let pos = alt.positions.isEmpty ? UserPlaybook.autoPositions(for: alt.unitApis, db: store.db) : alt.positions
            return (alt.unitApis, pos)
        }
        let pos = step.positions.isEmpty ? UserPlaybook.autoPositions(for: step.unitApis, db: store.db) : step.positions
        return (step.unitApis, pos)
    }

    var body: some View {
        let data = activeUnitsAndPositions
        let renderedPositions = store.isBoardMirrored ? data.placed.map { $0.mirrored() } : data.placed
        let cellMap: [Int: PlacedUnit] = Dictionary(
            renderedPositions.map { ($0.row * 7 + $0.col, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let holderItemsMap: [String: [String]] = Dictionary(
            step.itemHolders.map { ($0.holderApi, $0.itemsVI) },
            uniquingKeysWith: { first, _ in first }
        )
        let newUnitSet = Set(step.transitionInApis)
        let avatarSz: CGFloat = 42
        let hexH: CGFloat = 47
        let cellW: CGFloat = 46
        let cellH: CGFloat = 52
        let hexSpacing: CGFloat = 4
        let staggerOffset: CGFloat = (cellW + hexSpacing) * 0.5

        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                if !step.altOpeners.isEmpty {
                    Text("Khung:")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(.white.opacity(0.55))

                    openerPill("Chính", active: selectedAltIndex == 0) { selectedAltIndex = 0 }

                    ForEach(Array(step.altOpeners.enumerated()), id: \.offset) { idx, alt in
                        openerPill(alt.label, active: selectedAltIndex == idx + 1) { selectedAltIndex = idx + 1 }
                    }
                } else {
                    Text("Sơ đồ 4×7 · \(store.isBoardMirrored ? "Hướng lật gương" : "Hướng chuẩn")")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(.white.opacity(0.55))
                }
                Spacer(minLength: 0)
                Button(action: { store.toggleBoardMirrored() }) {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.left.and.right")
                            .font(.system(size: 8.5, weight: .bold))
                        Text("Lật bên")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .padding(.horizontal, 6.5).padding(.vertical, 2.5)
                    .background(store.isBoardMirrored ? UITheme.champagne : UITheme.sidebarBg)
                    .foregroundColor(store.isBoardMirrored ? UITheme.bgDark : .white.opacity(0.82))
                    .overlay(RoundedRectangle(cornerRadius: 4.5, style: .continuous).strokeBorder(store.isBoardMirrored ? UITheme.champagne : UITheme.cardBorder, lineWidth: 0.6))
                    .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Đảo ngược trái ↔ phải bàn cờ 4×7 để xếp né góc đối thủ")
            }

            VStack(alignment: .leading, spacing: 2) {
                ForEach(0..<4, id: \.self) { r in
                    HStack(spacing: hexSpacing) {
                        ForEach(0..<7, id: \.self) { c in
                            if let p = cellMap[r * 7 + c], let u = store.db.unitsByApi[p.unitApi] {
                                let items = OverlayRootView.resolveStepUnitItems(
                                    for: u.apiName,
                                    on: data.apis,
                                    step: step,
                                    playbook: store.activePlaybook,
                                    db: store.db
                                )
                                let inShop = inShopApis.contains(u.apiName)
                                let isNewlyAdded = newUnitSet.contains(u.apiName)
                                let isThreeStar = isRerollComp && (carrySet.contains(u.apiName) || (u.cost <= 3 && !(holderItemsMap[u.apiName]?.isEmpty ?? true)))

                                BoardHexCellView(
                                    unit: u,
                                    itemsVI: items,
                                    db: store.db,
                                    isInShop: inShop,
                                    isNewlyAdded: isNewlyAdded,
                                    isThreeStar: isThreeStar,
                                    hexWidth: avatarSz,
                                    hexHeight: hexH
                                )
                                .frame(width: cellW, height: cellH)
                            } else {
                                HexagonShape()
                                    .fill(
                                        LinearGradient(colors: [UITheme.sidebarBg.opacity(0.95), UITheme.bgDark.opacity(0.82)], startPoint: .top, endPoint: .bottom)
                                    )
                                    .overlay(
                                        HexagonShape()
                                            .strokeBorder(UITheme.cardBorder, lineWidth: 1.0)
                                    )
                                    .overlay(
                                        HexagonShape()
                                            .inset(by: 1.6)
                                            .strokeBorder(Color.white.opacity(0.05), lineWidth: 0.6)
                                    )
                                    .frame(width: avatarSz, height: hexH)
                                    .frame(width: cellW, height: cellH)
                            }
                        }
                    }
                    .padding(.leading, r % 2 == 1 ? staggerOffset : 0)
                }
            }
            .padding(.vertical, 3)
        }
    }

    private func openerPill(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 9, weight: active ? .bold : .medium))
                .lineLimit(1)
                .padding(.horizontal, 6.5).padding(.vertical, 2.5)
                .background(active ? UITheme.appleBlue : UITheme.sidebarBg)
                .foregroundColor(active ? .white : .white.opacity(0.68))
                .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// Compact Fixed-Size Pointy-Top Hexagon Cell for the 4×7 Honeycomb Arena.
private struct BoardHexCellView: View {
    let unit: UnitRecord
    let itemsVI: [String]
    let db: MetaDatabase
    let isInShop: Bool
    let isNewlyAdded: Bool
    let isThreeStar: Bool
    let hexWidth: CGFloat
    let hexHeight: CGFloat

    var body: some View {
        let shape = HexagonShape()
        let ringColor: Color = isInShop || isNewlyAdded
            ? UITheme.emerald
            : (isThreeStar ? UITheme.champagne : UITheme.costColor(unit.cost).opacity(0.95))

        ZStack(alignment: .center) {
            ZStack(alignment: .bottom) {
                CachedRemoteImage(
                    url: MetaDatabase.cdnUnitURL(apiName: unit.apiName),
                    fallbackText: unit.nameVI,
                    fallbackColor: UITheme.costColor(unit.cost),
                    size: hexHeight,
                    cornerRadius: 0
                )
                .frame(width: hexWidth, height: hexHeight)
                .clipShape(shape)

                LinearGradient(
                    colors: [.clear, Color.black.opacity(0.92)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: itemsVI.isEmpty ? 18 : 25)
                .clipShape(shape)

                Text(unit.nameVI)
                    .font(.system(size: 7.4, weight: .bold))
                    .foregroundColor(.white)
                    .shadow(color: .black, radius: 1.5)
                    .lineLimit(1)
                    .padding(.horizontal, 4)
                    .padding(.bottom, itemsVI.isEmpty ? 5 : 13)
            }
            .frame(width: hexWidth, height: hexHeight)
            .clipShape(shape)
            .background(shape.fill(UITheme.cardBg))
            .overlay(shape.inset(by: 1.8).strokeBorder(UITheme.bgDark.opacity(0.95), lineWidth: 0.7))
            .overlay(shape.strokeBorder(ringColor, lineWidth: (isInShop || isThreeStar) ? 2.1 : 1.7))

            if isThreeStar {
                Text("★★★")
                    .font(.system(size: 6.5, weight: .black))
                    .foregroundColor(UITheme.champagne)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 0.5)
                    .background(UITheme.bgDark.opacity(0.95))
                    .overlay(Capsule().strokeBorder(UITheme.champagne.opacity(0.75), lineWidth: 0.5))
                    .clipShape(Capsule())
                    .offset(y: -(hexHeight * 0.48))
            }

            if isInShop || isNewlyAdded {
                Text(isInShop ? "MUA" : "+MỚI")
                    .font(.system(size: 6.5, weight: .black))
                    .foregroundColor(UITheme.bgDark)
                    .padding(.horizontal, 3.5)
                    .padding(.vertical, 1)
                    .background(UITheme.emerald)
                    .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                    .offset(x: hexWidth * 0.24, y: -(hexHeight * 0.34))
            } else if unit.isUnlockable {
                Image(systemName: "lock.open.fill")
                    .font(.system(size: 6.5, weight: .bold))
                    .foregroundColor(UITheme.champagne)
                    .padding(2.5)
                    .background(UITheme.bgDark.opacity(0.92))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.5))
                    .clipShape(Circle())
                    .offset(x: hexWidth * 0.30, y: -(hexHeight * 0.32))
            }

            if !itemsVI.isEmpty {
                HStack(spacing: 1.2) {
                    ForEach(Array(itemsVI.prefix(3).enumerated()), id: \.offset) { _, itName in
                        CachedRemoteImage(
                            url: db.itemIconURL(forNameVI: itName),
                            fallbackText: itName,
                            fallbackColor: UITheme.champagne,
                            size: 12,
                            cornerRadius: 2.5
                        )
                        .overlay(RoundedRectangle(cornerRadius: 2.5).stroke(UITheme.bgDark, lineWidth: 0.7))
                    }
                }
                .padding(.horizontal, 1.5)
                .padding(.vertical, 1)
                .background(UITheme.bgDark.opacity(0.92))
                .cornerRadius(3.5)
                .offset(y: hexHeight * 0.44)
            }
        }
        .help("\(unit.nameVI) (\(unit.cost)v) • \(unit.traitsVI.joined(separator: ", "))\(itemsVI.isEmpty ? "" : "\nĐồ: \(itemsVI.joined(separator: ", "))")")
    }
}

private struct BuyAndHoldRadarView: View {
    @ObservedObject var store: OverlayStateStore
    let plan: StageBuyPlan

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !plan.splashUnits.isEmpty {
                trackRow(
                    symbol: "plus.square.fill",
                    title: "Kẹp",
                    tint: UITheme.accentCyan,
                    items: plan.splashUnits,
                    isHoldRow: false
                )
            }
            if !plan.holdUnits.isEmpty {
                trackRow(
                    symbol: "tray.and.arrow.down.fill",
                    title: "Để dành",
                    tint: UITheme.champagne,
                    items: plan.holdUnits,
                    isHoldRow: true
                )
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(UITheme.bgDark.opacity(0.68))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(UITheme.cardBorder.opacity(0.85), lineWidth: 0.55))
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private func trackRow(
        symbol: String,
        title: String,
        tint: Color,
        items: [TrackedBuyUnit],
        isHoldRow: Bool
    ) -> some View {
        HStack(spacing: 5) {
            HStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 8.5, weight: .bold))
                Text(title)
                    .font(.system(size: 8.8, weight: .bold))
                    .lineLimit(1)
            }
            .foregroundColor(tint)
            .frame(width: 58, alignment: .leading)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(items) { item in
                        MiniTrackUnitPill(store: store, item: item, isHoldRow: isHoldRow, accentTint: tint)
                    }
                }
            }
        }
    }
}

private struct MiniTrackUnitPill: View {
    @ObservedObject var store: OverlayStateStore
    let item: TrackedBuyUnit
    let isHoldRow: Bool
    let accentTint: Color

    var body: some View {
        let isOwned = store.ownedUnitApis.contains(item.unit.apiName)
        let warnGoldFloor = item.isInLiveShop && isHoldRow && item.holdOnlyAbove50Gold && (store.telemetry.gold ?? 50) < 50
        let subText: String = {
            if item.isInLiveShop {
                return warnGoldFloor ? "MUA ≥50v" : "MUA · \(item.badgeText)"
            }
            return item.badgeText
        }()
        let subColor: Color = {
            if item.isInLiveShop {
                return warnGoldFloor ? UITheme.amber : UITheme.emerald
            }
            return accentTint.opacity(0.92)
        }()
        let borderTint: Color = {
            if item.isInLiveShop {
                return warnGoldFloor ? UITheme.amber.opacity(0.75) : UITheme.emerald.opacity(0.85)
            }
            return UITheme.cardBorder
        }()

        return Button(action: { store.toggleOwnedUnit(item.unit.apiName) }) {
            HStack(spacing: 4) {
                ZStack(alignment: .topLeading) {
                    CachedRemoteImage(
                        url: MetaDatabase.cdnUnitURL(apiName: item.unit.apiName),
                        fallbackText: item.unit.nameVI,
                        fallbackColor: UITheme.costColor(item.unit.cost),
                        size: 20,
                        cornerRadius: 0
                    )
                    .frame(width: 18, height: 20)
                    .clipShape(HexagonShape())
                    .overlay(
                        HexagonShape()
                            .strokeBorder(item.isInLiveShop ? UITheme.emerald : UITheme.costColor(item.unit.cost), lineWidth: item.isInLiveShop ? 1.5 : 1.0)
                    )

                    if isOwned {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundColor(UITheme.emerald)
                            .background(Circle().fill(UITheme.bgDark))
                            .offset(x: -2, y: -2)
                    }
                }

                VStack(alignment: .leading, spacing: 0) {
                    Text(item.unit.nameVI)
                        .font(.system(size: 9, weight: item.isInLiveShop ? .bold : .semibold))
                        .foregroundColor(item.isInLiveShop ? .white : UITheme.platinum.opacity(0.92))
                        .lineLimit(1)
                    Text(subText)
                        .font(.system(size: 7.8, weight: .bold))
                        .foregroundColor(subColor)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 2.5)
            .background(item.isInLiveShop ? (warnGoldFloor ? UITheme.amber.opacity(0.14) : UITheme.emerald.opacity(0.16)) : UITheme.sidebarBg)
            .overlay(RoundedRectangle(cornerRadius: 5.5, style: .continuous).strokeBorder(borderTint, lineWidth: item.isInLiveShop ? 0.85 : 0.55))
            .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
            .opacity(isOwned ? 0.50 : 1.0)
        }
        .buttonStyle(.plain)
        .help(item.tooltipVI)
    }
}

private struct StageTransitionStripView: View {
    @ObservedObject var store: OverlayStateStore
    let step: CompStepPlan

    var body: some View {
        let outUnits = step.transitionOutApis.compactMap { store.db.unitsByApi[$0] }
        let inUnits = step.transitionInApis.compactMap { store.db.unitsByApi[$0] }
        return VStack(alignment: .leading, spacing: 4) {
            Label("Xoay bài \(step.title)", systemImage: "arrow.left.arrow.right")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundColor(UITheme.accentCyan)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    if !outUnits.isEmpty {
                        Text("Bán")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundColor(UITheme.crimson)
                        ForEach(outUnits) { u in
                            transitionChip(unit: u, tint: UITheme.crimson, strikethrough: true)
                        }
                    }

                    if !outUnits.isEmpty && !inUnits.isEmpty {
                        Image(systemName: "arrow.right")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundColor(.white.opacity(0.45))
                    }

                    if !inUnits.isEmpty {
                        Text("Vào")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundColor(UITheme.emerald)
                        ForEach(inUnits) { u in
                            transitionChip(unit: u, tint: UITheme.emerald, strikethrough: false)
                        }
                    }
                }
            }
        }
        .padding(7)
        .background(UITheme.cardBg)
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.6))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func transitionChip(unit: UnitRecord, tint: Color, strikethrough: Bool) -> some View {
        HStack(spacing: 3.5) {
            VisualUnitTile(unit: unit, itemNamesVI: [], db: store.db, isInShop: false, avatarSize: 19, showName: false)
            Text(unit.nameVI)
                .font(.system(size: 9, weight: strikethrough ? .medium : .semibold))
                .foregroundColor(.white.opacity(strikethrough ? 0.72 : 0.95))
                .strikethrough(strikethrough, color: tint.opacity(0.75))
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 2.5)
        .background(tint.opacity(strikethrough ? 0.10 : 0.11))
        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(tint.opacity(strikethrough ? 0.32 : 0.36), lineWidth: 0.55))
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}

private struct BenchHoldStripView: View {
    @ObservedObject var store: OverlayStateStore
    let holdUnits: [TrackedBuyUnit]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Để dành cho cấp sau (Hàng chờ)", systemImage: "tray.and.arrow.down")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundColor(UITheme.amber)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(holdUnits) { item in
                        let isOwned = store.ownedUnitApis.contains(item.unit.apiName)
                        Button(action: { store.toggleOwnedUnit(item.unit.apiName) }) {
                            HStack(spacing: 4) {
                                VisualUnitTile(
                                    unit: item.unit,
                                    itemNamesVI: [],
                                    db: store.db,
                                    isInShop: item.isInLiveShop,
                                    avatarSize: 22,
                                    showName: false
                                )
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(item.unit.nameVI + (item.isInLiveShop ? " · Mua" : ""))
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundColor(item.isInLiveShop ? UITheme.emerald : .white.opacity(0.92))
                                    Text(item.badgeText)
                                        .font(.system(size: 8, weight: .bold))
                                        .foregroundColor(UITheme.champagne)
                                }
                                if isOwned {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundColor(UITheme.emerald)
                                }
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(item.isInLiveShop ? UITheme.emerald.opacity(0.14) : UITheme.sidebarBg)
                            .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                            .opacity(isOwned ? 0.50 : 1.0)
                        }
                        .buttonStyle(.plain)
                        .help(item.tooltipVI)
                    }
                }
            }
        }
        .padding(7)
        .background(UITheme.cardBg)
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.6))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct StepItemHoldersCard: View {
    @ObservedObject var store: OverlayStateStore
    let step: CompStepPlan
    let onOpenComponentLookup: () -> Void

    var body: some View {
        let rows: [ItemHolderAssignment] = {
            if !step.itemHolders.isEmpty { return step.itemHolders }
            return store.activePlaybook.carries.map {
                ItemHolderAssignment(holderApi: $0.unitApi, forCarryNameVI: nil, itemsVI: $0.itemsVI)
            }
        }()

        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Label("Trang bị chủ lực & Cầm hộ", systemImage: "shippingbox")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(UITheme.platinum)
                Spacer()
                Button(action: onOpenComponentLookup) {
                    Text("Khay ghép đồ →")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(UITheme.accentCyan)
                }
                .buttonStyle(.plain)
            }

            ForEach(Array(rows.prefix(3).enumerated()), id: \.offset) { _, assign in
                if let u = store.db.unitsByApi[assign.holderApi] {
                    HStack(spacing: 5) {
                        HStack(spacing: 4.5) {
                            VisualUnitTile(
                                unit: u,
                                itemNamesVI: [],
                                db: store.db,
                                avatarSize: 22,
                                showName: false
                            )

                            VStack(alignment: .leading, spacing: 0) {
                                Text(u.nameVI)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                                if let targetName = assign.forCarryNameVI {
                                    Text("Cầm → \(targetName)")
                                        .font(.system(size: 8.2, weight: .medium))
                                        .foregroundColor(UITheme.amber)
                                        .lineLimit(1)
                                } else {
                                    Text("Chủ lực")
                                        .font(.system(size: 8.2, weight: .medium))
                                        .foregroundColor(UITheme.emerald)
                                }
                            }
                        }
                        .frame(width: 96, alignment: .leading)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 3.5) {
                                ForEach(Array(assign.itemsVI.prefix(3).enumerated()), id: \.offset) { _, itName in
                                    RecipeMiniPill(db: store.db, itemNameVI: itName)
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(8)
        .background(UITheme.cardBg)
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.6))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

struct RecipeMiniPill: View {
    let db: MetaDatabase
    let itemNameVI: String

    var body: some View {
        let rec = db.itemByNameVI[itemNameVI]
        let comps = rec?.compositionVI ?? []
        let tip = comps.count == 2 ? "\(comps[0]) + \(comps[1]) = \(itemNameVI)" : itemNameVI

        return HStack(spacing: 2) {
            if comps.count == 2 {
                CachedRemoteImage(url: db.itemIconURL(forNameVI: comps[0]), fallbackText: comps[0], fallbackColor: UITheme.amber, size: 13, cornerRadius: 3)
                Text("+").font(.system(size: 7.5, weight: .medium)).foregroundColor(.white.opacity(0.45))
                CachedRemoteImage(url: db.itemIconURL(forNameVI: comps[1]), fallbackText: comps[1], fallbackColor: UITheme.amber, size: 13, cornerRadius: 3)
                Image(systemName: "arrow.right").font(.system(size: 7)).foregroundColor(.white.opacity(0.45))
            }
            CachedRemoteImage(url: db.itemIconURL(forNameVI: itemNameVI), fallbackText: itemNameVI, fallbackColor: UITheme.champagne, size: 17, cornerRadius: 4)
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(UITheme.champagne.opacity(0.5), lineWidth: 0.75))
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(UITheme.bgDark.opacity(0.72))
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .help(tip)
    }
}

private struct InGameLeftoverComponentCard: View {
    @ObservedObject var store: OverlayStateStore
    let currentStep: CompStepPlan
    @Binding var selectedComponentFilter: String

    var body: some View {
        let compNeededItems: Set<String> = {
            var s = Set<String>()
            store.activePlaybook.carries.forEach { $0.itemsVI.forEach { s.insert($0) } }
            currentStep.itemHolders.forEach { $0.itemsVI.forEach { s.insert($0) } }
            return s
        }()

        let craftables = store.db.snapshot.items
            .filter { $0.compositionVI.count == 2 && !$0.apiName.lowercased().contains("radiant") }
            .filter { selectedComponentFilter == "Tất cả" || $0.compositionVI.contains(selectedComponentFilter) }
            .sorted { a, b in
                let aNeed = compNeededItems.contains(a.nameVI) ? 0 : 1
                let bNeed = compNeededItems.contains(b.nameVI) ? 0 : 1
                if aNeed != bNeed { return aNeed < bNeed }
                return a.avgPlacement < b.avgPlacement
            }

        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Chọn mảnh đồ để lọc công thức ghép:")
                    .font(.system(size: 10.5, weight: .semibold)).foregroundColor(.white)
                Spacer()
                if selectedComponentFilter != "Tất cả" {
                    Button("Hiện tất cả") { selectedComponentFilter = "Tất cả" }
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundColor(UITheme.accentCyan)
                        .buttonStyle(.plain)
                }
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 5), spacing: 4) {
                ForEach(MetaDatabase.componentNameMap, id: \.api) { comp in
                    let active = selectedComponentFilter == comp.nameVI
                    Button(action: { selectedComponentFilter = active ? "Tất cả" : comp.nameVI }) {
                        HStack(spacing: 3) {
                            CachedRemoteImage(url: MetaDatabase.cdnItemURL(apiName: comp.api), fallbackText: comp.shortLabel, fallbackColor: UITheme.amber, size: 15, cornerRadius: 3.5)
                            Text(comp.shortLabel).font(.system(size: 8.5, weight: active ? .bold : .medium)).foregroundColor(.white).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 3.5)
                        .background(active ? UITheme.appleBlue : UITheme.sidebarBg)
                        .overlay(RoundedRectangle(cornerRadius: 5.5, style: .continuous).strokeBorder(active ? UITheme.accentCyan.opacity(0.6) : UITheme.cardBorder, lineWidth: 0.6))
                        .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 4.5) {
                    ForEach(craftables.prefix(18)) { it in
                        let isNeeded = compNeededItems.contains(it.nameVI)
                        HStack(spacing: 6) {
                            RecipeMiniPill(db: store.db, itemNameVI: it.nameVI)
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 4.5) {
                                    Text(it.nameVI)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundColor(isNeeded ? UITheme.emerald : .white)
                                        .lineLimit(1)
                                    if isNeeded {
                                        Text("Chuẩn bài")
                                            .font(.system(size: 8, weight: .bold))
                                            .padding(.horizontal, 4).padding(.vertical, 1)
                                            .background(UITheme.emerald.opacity(0.18))
                                            .foregroundColor(UITheme.emerald)
                                            .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                                    }
                                }
                                Text("Hợp: \(it.topHoldersVI.prefix(3).joined(separator: ", "))")
                                    .font(.system(size: 9))
                                    .foregroundColor(.white.opacity(0.58))
                                    .lineLimit(1)
                            }
                            Spacer()
                            TierBadgeView(tier: it.tier, size: 19)
                        }
                        .padding(.horizontal, 6.5).padding(.vertical, 4.5)
                        .background(isNeeded ? UITheme.emerald.opacity(0.08) : UITheme.sidebarBg.opacity(0.75))
                        .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                    }
                }
            }
            .frame(height: 230)
        }
        .padding(8)
        .background(UITheme.cardBg)
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(UITheme.cardBorder, lineWidth: 0.6))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

private struct PermissionWarningStrip: View {
    @ObservedObject var store: OverlayStateStore
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.shield.fill")
                .font(.system(size: 10))
                .foregroundColor(UITheme.amber)
            Text("Cấp quyền Ghi màn hình để tự đọc ĐTCL")
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.white.opacity(0.88))
            Spacer()
            Button(action: { store.requestPermissionAndOpenSettings() }) {
                Text("Mở Cài đặt")
                    .font(.system(size: 9.5, weight: .bold))
                    .padding(.horizontal, 7.5).padding(.vertical, 3)
                    .background(UITheme.champagne).foregroundColor(UITheme.bgDark)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8).padding(.vertical, 5.5)
        .background(UITheme.amber.opacity(0.12))
        .overlay(RoundedRectangle(cornerRadius: 7.5, style: .continuous).strokeBorder(UITheme.amber.opacity(0.35), lineWidth: 0.7))
        .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
    }
}

private struct VisualAugmentPopupView: View {
    @ObservedObject var store: OverlayStateStore
    var body: some View {
        VStack(alignment: .leading, spacing: 4.5) {
            HStack {
                Label("Gợi ý chọn lõi nâng cấp", systemImage: "sparkles")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(UITheme.champagne)
                Spacer()
                Button(action: { store.dismissAugmentsForCurrentStage() }) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(.white.opacity(0.55))
                }
                .buttonStyle(.plain)
            }

            ForEach(store.recommendation.augmentAdvices) { adv in
                HStack(spacing: 7) {
                    TierBadgeView(tier: adv.record.tier, size: 21)
                    CachedRemoteImage(url: MetaDatabase.cdnAugmentURL(apiName: adv.record.apiName), fallbackText: adv.record.nameVI, fallbackColor: UITheme.indigo, size: 22, cornerRadius: 5)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4.5) {
                            Text(adv.record.nameVI).font(.system(size: 10.5, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                            if adv.isTrap {
                                Text("Bẫy")
                                    .font(.system(size: 8, weight: .semibold))
                                    .padding(.horizontal, 4).padding(.vertical, 1)
                                    .background(UITheme.crimson.opacity(0.2))
                                    .foregroundColor(UITheme.crimson)
                                    .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                            }
                        }
                        Text(UITheme.cleanText(adv.synergyNote ?? adv.statLineVI))
                            .font(.system(size: 9))
                            .foregroundColor(adv.isTrap ? UITheme.crimson : (adv.synergyNote != nil ? UITheme.emerald : .white.opacity(0.65)))
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .padding(4.5)
                .background(UITheme.sidebarBg.opacity(0.8))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
        .padding(7.5)
        .background(UITheme.champagne.opacity(0.08))
        .overlay(RoundedRectangle(cornerRadius: 8.5, style: .continuous).strokeBorder(UITheme.champagne.opacity(0.32), lineWidth: 0.7))
        .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
    }
}

private struct UnlockMiniStripView: View {
    @ObservedObject var store: OverlayStateStore
    var body: some View {
        let tasks = store.recommendation.unlockTasks
        let boxH: CGFloat = tasks.count <= 2 ? CGFloat(tasks.count * 34) : 84
        return ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 4) {
                ForEach(tasks) { task in
                    let done = store.completedUnlockApis.contains(task.unitApi)
                    Button(action: { store.toggleUnlockDone(task.unitApi) }) {
                        HStack(spacing: 5) {
                            CachedRemoteImage(url: MetaDatabase.cdnUnitURL(apiName: task.unitApi), fallbackText: task.unitNameVI, fallbackColor: UITheme.costColor(task.cost), size: 19, cornerRadius: 4)
                            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 9.5))
                                .foregroundColor(done ? UITheme.emerald : .white.opacity(0.45))
                            Text("\(task.unitNameVI): \(task.conditionVI)")
                                .font(.system(size: 9.2, weight: .medium))
                                .foregroundColor(done ? UITheme.emerald : .white.opacity(0.86))
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 6.5).padding(.vertical, 3.5)
                        .background(done ? UITheme.emerald.opacity(0.12) : UITheme.sidebarBg)
                        .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
        }
        .frame(height: boxH)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

private struct OverlaySettingsPopover: View {
    @ObservedObject var store: OverlayStateStore
    @Binding var showSettingsPopover: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("Cài đặt Overlay")
                .font(.system(size: 12.5, weight: .semibold))

            HStack {
                Text("Độ mờ nền:").font(.system(size: 11))
                Slider(value: $store.panelOpacity, in: 0.55...1.0).frame(width: 140)
            }

            Toggle("Hiện badge AR lên 3 Lõi Nâng Cấp", isOn: Binding(
                get: { store.enableSpatialOverlay },
                set: { val in
                    store.enableSpatialOverlay = val
                    store.refreshSpatialOverlayVisibility()
                }
            ))
            .font(.system(size: 11, weight: .medium))

            Toggle("Xuyên chuột Panel (⌥G)", isOn: Binding(
                get: { store.isGhostMode },
                set: { _ in store.toggleGhostMode() }
            ))
            .font(.system(size: 11))

            Toggle("Tự làm mờ khi giao tranh", isOn: $store.autoDimInCombat)
                .font(.system(size: 11))

            Toggle("Tự thu gọn khi giao tranh", isOn: $store.autoCollapseInCombat)
                .font(.system(size: 11))

            Toggle("Quét toàn màn hình (tỉ lệ lạ)", isOn: $store.allowFullScreenFallback)
                .font(.system(size: 11))

            Toggle("Báo âm thanh khi vào trận (1-1)", isOn: $store.enableMatchFoundAlert)
                .font(.system(size: 11))

            HStack(spacing: 6) {
                Text("Góc neo:").font(.system(size: 11)).foregroundColor(.secondary)
                Spacer()
                Button("Góc Trái") { store.onSnapCornerRequested?(true) }
                    .font(.system(size: 10.5))
                Button("Góc Phải") { store.onSnapCornerRequested?(false) }
                    .font(.system(size: 10.5))
            }

            Divider()
            HStack(spacing: 6) {
                Button("Căn khung Lõi") {
                    showSettingsPopover = false
                    store.toggleCalibrationMode()
                }
                Button(store.isSyncingMeta ? "Đang đồng bộ..." : "Cập nhật") {
                    Task { await store.syncLatestMetaNow(silent: false) }
                }
                Button("Web") {
                    showSettingsPopover = false
                    store.openWebPortal()
                }
                Button(store.demoController.isVisible ? "Đóng mẫu" : "Test OCR") {
                    showSettingsPopover = false
                    if store.demoController.isVisible { store.demoController.closeWindow() }
                    else {
                        store.demoController.showWindow()
                        Task {
                            try? await Task.sleep(nanoseconds: 350_000_000)
                            await store.performSingleScan()
                        }
                    }
                }
            }
            Divider()
            HStack {
                Text("⌥K Tìm · ⌥T Thu · ⌥G Xuyên · ⌥C Căn · ⌥M Kho").font(.system(size: 9.2)).foregroundColor(.secondary)
                Spacer()
                Button("Thoát") { NSApplication.shared.terminate(nil) }
                    .font(.system(size: 11, weight: .semibold)).foregroundColor(UITheme.crimson)
            }
        }
        .padding(14)
        .frame(width: 340)
    }
}

private struct BailoutWarningBanner: View {
    let warning: String
    let onSwitchEasy: () -> Void

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10.5))
                .foregroundColor(UITheme.amber)
            Text(UITheme.cleanText(warning))
                .font(.system(size: 9.5, weight: .medium))
                .foregroundColor(.white.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(action: onSwitchEasy) {
                Text("Đổi bài dễ")
                    .font(.system(size: 9.5, weight: .bold))
                    .padding(.horizontal, 7.5)
                    .padding(.vertical, 3.5)
                    .background(UITheme.champagne)
                    .foregroundColor(UITheme.bgDark)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(7)
        .background(UITheme.amber.opacity(0.11))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(UITheme.amber.opacity(0.35), lineWidth: 0.7))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
