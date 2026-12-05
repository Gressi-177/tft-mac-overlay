import SwiftUI
import TFTDomain

public struct OverlayRootView: View {
    @ObservedObject var store: OverlayStateStore
    @State private var showSettingsPopover: Bool = false
    @State private var selectedAltOpenerIndex: Int = 0 // 0 = Main opener, 1..N = Alt openers
    @State private var selectedComponentFilter: String = "Tất cả"

    public init(store: OverlayStateStore) {
        self.store = store
    }

    private var currentStepIndex: Int {
        min(max(0, store.selectedStageBoardIndex), max(0, store.activePlaybook.stages.count - 1))
    }

    private var currentStep: CompStepPlan {
        store.activePlaybook.stages[currentStepIndex]
    }

    private var showAugmentsBanner: Bool {
        guard !store.recommendation.augmentAdvices.isEmpty else { return false }
        if let dismissed = store.dismissedAugmentsForStage,
           dismissed == (store.telemetry.stage?.label ?? "unknown") {
            return false
        }
        return true
    }

    private var inShopApiSet: Set<String> {
        Set(store.recommendation.highlightedShopUnits.map(\.apiName))
    }

    public var body: some View {
        Group {
            if store.isCollapsed {
                OverlayCollapsedPill(store: store, step: currentStep)
            } else {
                expandedCoachGPSView
            }
        }
        .opacity(store.panelOpacity)
        .onChange(of: store.selectedStageBoardIndex) { _, _ in
            selectedAltOpenerIndex = 0
            store.onLayoutHeightChanged?()
        }
    }

    private var expandedCoachGPSView: some View {
        VStack(alignment: .leading, spacing: 8) {
            OverlayHeaderBar(store: store, showSettingsPopover: $showSettingsPopover)

            StepTimelineNavigator(
                stages: store.activePlaybook.stages,
                selectedIndex: Binding(
                    get: { currentStepIndex },
                    set: { store.selectedStageBoardIndex = $0 }
                ),
                liveRecommendedIndex: store.recommendation.recommendedStageIndex
            )

            if !store.hasScreenPermission && !store.demoController.isVisible {
                PermissionWarningStrip(store: store)
            }

            if let warn = store.recommendation.bailoutWarning {
                BailoutWarningBanner(warning: warn) {
                    store.switchToEasyRecommendedComp()
                }
            }

            if showAugmentsBanner {
                VisualAugmentPopupView(store: store)
            }

            if store.overlayMode == 0 {
                StepCommandActionBox(
                    step: currentStep,
                    telemetry: store.telemetry,
                    recommendation: store.recommendation
                )

                Board4x7SectionView(
                    store: store,
                    step: currentStep,
                    selectedAltIndex: $selectedAltOpenerIndex,
                    inShopApis: inShopApiSet
                )

                if !currentStep.benchHoldApis.isEmpty {
                    BenchHoldStripView(store: store, benchApis: currentStep.benchHoldApis, inShopApis: inShopApiSet)
                }

                if !currentStep.transitionOutApis.isEmpty && currentStep.targetLevel >= 8 {
                    TransitionDiffStripView(
                        store: store,
                        outApis: currentStep.transitionOutApis,
                        inApis: currentStep.transitionInApis
                    )
                }

                StepItemHoldersCard(
                    store: store,
                    step: currentStep,
                    onOpenComponentLookup: {
                        store.overlayMode = 1
                        store.onLayoutHeightChanged?()
                    }
                )

                if !store.recommendation.unlockTasks.isEmpty {
                    UnlockMiniStripView(store: store)
                }
            } else {
                InGameLeftoverComponentCard(
                    store: store,
                    currentStep: currentStep,
                    selectedComponentFilter: $selectedComponentFilter,
                    onBack: {
                        store.overlayMode = 0
                        store.onLayoutHeightChanged?()
                    }
                )
            }
        }
        .padding(11)
        .frame(width: 422)
        .background(UITheme.bgDark.opacity(0.96))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(UITheme.cardBorder, lineWidth: 1))
        .cornerRadius(14)
        .overlay(alignment: .top) {
            if let toast = store.toastMessage {
                Text(toast)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Color(red: 0.30, green: 0.95, blue: 0.65))
                    .cornerRadius(8)
                    .shadow(radius: 4)
                    .padding(.top, 8)
            }
        }
    }
}

// MARK: - Subviews (Modular & Fast-Compiling)

private struct OverlayCollapsedPill: View {
    @ObservedObject var store: OverlayStateStore
    let step: CompStepPlan

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(UITheme.signalColor(store.recommendation.tempoSignal))
                .frame(width: 9, height: 9)

            Text(store.telemetry.stage?.label ?? step.stageHint)
                .font(.system(size: 12, weight: .black, design: .monospaced))
                .foregroundColor(.white)

            if let hp = store.telemetry.playerHP {
                Text("\(hp)❤️")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(UITheme.signalColor(store.recommendation.tempoSignal))
            }

            Text("\(step.title): \(step.rollAction)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white.opacity(0.9))
                .lineLimit(1)

            Spacer(minLength: 4)

            Button(action: { store.copyTeamCode(for: step) }) {
                Text("📋 Mã")
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(UITheme.accentCyan)
                    .foregroundColor(.black)
                    .cornerRadius(5)
            }
            .buttonStyle(.plain)

            Button(action: { store.toggleCollapsed() }) {
                Text("Mở")
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(Color.white.opacity(0.14))
                    .foregroundColor(.white)
                    .cornerRadius(5)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .frame(width: 422, height: 38)
        .background(UITheme.bgDark.opacity(0.96))
        .overlay(
            RoundedRectangle(cornerRadius: 11)
                .stroke(UITheme.signalColor(store.recommendation.tempoSignal).opacity(0.75), lineWidth: 1.5)
        )
        .cornerRadius(11)
    }
}

private struct OverlayHeaderBar: View {
    @ObservedObject var store: OverlayStateStore
    @Binding var showSettingsPopover: Bool

    var body: some View {
        HStack(spacing: 6) {
            Menu {
                Section("Bài Tủ Đã Lưu") {
                    ForEach(store.playbooks) { pb in
                        let diff = pb.difficulty(db: store.db).shortBadge
                        Button(action: { store.activatePlaybook(id: pb.id, alsoCopyCode: true) }) {
                            Text("\(pb.id == store.activePlaybookId ? "✓ " : "")[\(diff)] \(pb.title) (\(pb.playstyle.rawValue))")
                        }
                    }
                }
                Divider()
                Section("Đổi Nhanh Đội Hình Meta Hạng S") {
                    ForEach(store.db.snapshot.comps.prefix(14)) { comp in
                        let diff = comp.difficulty(db: store.db).shortBadge
                        Button(action: { store.useMetaCompImmediately(comp) }) {
                            Text("[\(comp.tier) • \(diff)] \(comp.title) (TB \(String(format: "%.2f", comp.avgPlacement)))")
                        }
                    }
                }
            } label: {
                Text("\(store.activePlaybook.difficulty(db: store.db).shortBadge) \(store.activePlaybook.title)")
                    .font(.system(size: 11, weight: .bold))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(UITheme.cardBg)
            .cornerRadius(7)

            Button(action: {
                store.enableSpatialOverlay.toggle()
                store.onSpatialFrameChanged?(store.enableSpatialOverlay ? store.targetGameCocoaFrame : nil)
                store.showToast(store.enableSpatialOverlay ? "Đã BẬT đè khung trực tiếp lên Shop & Lõi!" : "Đã TẮT lớp đè trực tiếp màn hình")
            }) {
                Text(store.enableSpatialOverlay ? "🎯 Đè:BẬT" : "🎯 Đè:TẮT")
                    .font(.system(size: 10, weight: .heavy))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 5)
                    .background(store.enableSpatialOverlay ? Color.green.opacity(0.24) : Color.white.opacity(0.08))
                    .foregroundColor(store.enableSpatialOverlay ? Color(red: 0.3, green: 0.96, blue: 0.58) : .white.opacity(0.65))
                    .cornerRadius(7)
            }
            .buttonStyle(.plain)

            Button(action: { store.openHub(section: 1) }) {
                Text("Kho Bài")
                    .font(.system(size: 11, weight: .bold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(UITheme.accentCyan.opacity(0.20))
                    .foregroundColor(UITheme.accentCyan)
                    .cornerRadius(7)
            }
            .buttonStyle(.plain)

            Button(action: { showSettingsPopover.toggle() }) {
                Text("⚙️")
                    .font(.system(size: 12))
                    .frame(width: 26, height: 26)
                    .background(Color.white.opacity(0.10))
                    .cornerRadius(7)
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showSettingsPopover, arrowEdge: .bottom) {
                OverlaySettingsPopover(store: store, showSettingsPopover: $showSettingsPopover)
            }

            Button(action: { store.toggleCollapsed() }) {
                Text("—")
                    .font(.system(size: 12, weight: .black))
                    .frame(width: 26, height: 26)
                    .background(Color.white.opacity(0.10))
                    .foregroundColor(.white)
                    .cornerRadius(7)
            }
            .buttonStyle(.plain)
        }
    }
}

private struct StepTimelineNavigator: View {
    let stages: [CompStepPlan]
    @Binding var selectedIndex: Int
    let liveRecommendedIndex: Int

    var body: some View {
        HStack(spacing: 4) {
            Button(action: {
                if selectedIndex > 0 { selectedIndex -= 1 }
            }) {
                Text("◀")
                    .font(.system(size: 10, weight: .black))
                    .frame(width: 22, height: 32)
                    .background(Color.white.opacity(selectedIndex > 0 ? 0.12 : 0.04))
                    .foregroundColor(.white.opacity(selectedIndex > 0 ? 0.9 : 0.3))
                    .cornerRadius(6)
            }
            .buttonStyle(.plain)

            HStack(spacing: 4) {
                ForEach(Array(stages.enumerated()), id: \.element.id) { idx, stp in
                    let isSelected = idx == selectedIndex
                    let isLive = idx == liveRecommendedIndex
                    Button(action: { selectedIndex = idx }) {
                        VStack(spacing: 1) {
                            HStack(spacing: 3) {
                                if isLive {
                                    Circle()
                                        .fill(isSelected ? Color.black : Color.green)
                                        .frame(width: 5, height: 5)
                                }
                                Text("Lv.\(stp.targetLevel)")
                                    .font(.system(size: 10.5, weight: .heavy))
                            }
                            Text(stp.stageHint.components(separatedBy: " ").first ?? stp.stageHint)
                                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                .opacity(0.8)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 3.5)
                        .background(isSelected ? UITheme.accentCyan : UITheme.cardBg)
                        .foregroundColor(isSelected ? .black : .white.opacity(0.88))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(isLive && !isSelected ? Color.green.opacity(0.7) : Color.clear, lineWidth: 1)
                        )
                        .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                }
            }

            Button(action: {
                if selectedIndex + 1 < stages.count { selectedIndex += 1 }
            }) {
                Text("▶")
                    .font(.system(size: 10, weight: .black))
                    .frame(width: 22, height: 32)
                    .background(Color.white.opacity(selectedIndex + 1 < stages.count ? 0.12 : 0.04))
                    .foregroundColor(.white.opacity(selectedIndex + 1 < stages.count ? 0.9 : 0.3))
                    .cornerRadius(6)
            }
            .buttonStyle(.plain)
        }
    }
}

private struct StepCommandActionBox: View {
    let step: CompStepPlan
    let telemetry: GameTelemetry
    let recommendation: CoachRecommendation

    private var rollToneColor: Color {
        switch step.rollTone {
        case "allin": return Color(red: 1.0, green: 0.44, blue: 0.36)
        case "slow": return Color(red: 1.0, green: 0.80, blue: 0.25)
        default: return UITheme.accentCyan
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Live OCR bar + Stage label
            HStack(spacing: 6) {
                Text("📍 BƯỚC HIỆN TẠI: \(step.title.uppercased()) (\(step.stageHint))")
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundColor(UITheme.accentCyan)
                Spacer()
                if telemetry.stage != nil || telemetry.playerHP != nil {
                    HStack(spacing: 5) {
                        if let st = telemetry.stage {
                            Text("Live \(st.label)").font(.system(size: 9.5, weight: .bold, design: .monospaced)).foregroundColor(.green)
                        }
                        if let hp = telemetry.playerHP {
                            Text("\(hp)❤️").font(.system(size: 9.5, weight: .bold)).foregroundColor(UITheme.signalColor(recommendation.tempoSignal))
                        }
                        if let g = telemetry.gold {
                            Text("\(g)💰").font(.system(size: 9.5, weight: .bold)).foregroundColor(.yellow)
                        }
                    }
                }
            }

            // 2 Crystal-clear Command Badges: LEVEL (F) & ROLL (D)
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("⬆️ PHÍM F (LÊN CẤP)")
                        .font(.system(size: 8.5, weight: .black))
                        .foregroundColor(.white.opacity(0.55))
                    Text(step.levelAction)
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.purple.opacity(0.20))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.purple.opacity(0.5), lineWidth: 1))
                .cornerRadius(7)

                VStack(alignment: .leading, spacing: 1) {
                    Text("🎲 PHÍM D (ROLL SHOP)")
                        .font(.system(size: 8.5, weight: .black))
                        .foregroundColor(.white.opacity(0.55))
                    Text(step.rollAction)
                        .font(.system(size: 10.5, weight: .heavy))
                        .foregroundColor(rollToneColor)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(rollToneColor.opacity(0.15))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(rollToneColor.opacity(0.6), lineWidth: 1))
                .cornerRadius(7)
            }

            // Concrete step-by-step instructions
            ForEach(Array(step.checklist.enumerated()), id: \.offset) { idx, line in
                HStack(alignment: .top, spacing: 5) {
                    Text("\(idx + 1).")
                        .font(.system(size: 10.5, weight: .black, design: .monospaced))
                        .foregroundColor(UITheme.accentCyan)
                    Text(line)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(.white.opacity(0.92))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(9)
        .background(UITheme.cardBg)
        .cornerRadius(9)
    }
}

// MARK: - Real 4x7 TFT Hex Positioning Board!

private struct Board4x7SectionView: View {
    @ObservedObject var store: OverlayStateStore
    let step: CompStepPlan
    @Binding var selectedAltIndex: Int
    let inShopApis: Set<String>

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
        let cellMap: [Int: PlacedUnit] = Dictionary(
            data.placed.map { ($0.row * 7 + $0.col, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let holderItemsMap: [String: [String]] = Dictionary(
            step.itemHolders.map { ($0.holderApi, $0.itemsVI) },
            uniquingKeysWith: { first, _ in first }
        )
        let newUnitSet = Set(step.transitionInApis)

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("♟️ SƠ ĐỒ BÀN CỜ (\(data.apis.count) TƯỚNG)")
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundColor(.white.opacity(0.75))
                    .lineLimit(1)

                Spacer(minLength: 4)

                Button(action: {
                    let combinedForPlanner = Array((data.apis + step.benchHoldApis).prefix(10))
                    let code = TeamCodeCodec.encode(unitApis: combinedForPlanner, snapshot: store.db.snapshot)
                    store.copyRawCode(code, label: step.title)
                }) {
                    Text("📋 Chép Mã Bước Này")
                        .font(.system(size: 10, weight: .bold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(UITheme.accentCyan)
                        .foregroundColor(.black)
                        .cornerRadius(6)
                }
                .buttonStyle(.plain)
            }

            if !step.altOpeners.isEmpty {
                HStack(spacing: 5) {
                    Text("Đổi khung giữ máu:")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(.white.opacity(0.55))

                    Button(action: { selectedAltIndex = 0 }) {
                        Text("Khung A (Chuẩn)")
                            .font(.system(size: 9.5, weight: .bold))
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(selectedAltIndex == 0 ? UITheme.accentCyan : Color.white.opacity(0.08))
                            .foregroundColor(selectedAltIndex == 0 ? .black : .white)
                            .cornerRadius(5)
                    }
                    .buttonStyle(.plain)

                    ForEach(Array(step.altOpeners.enumerated()), id: \.offset) { idx, alt in
                        Button(action: { selectedAltIndex = idx + 1 }) {
                            Text(alt.label)
                                .font(.system(size: 9.5, weight: .bold))
                                .lineLimit(1)
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .background(selectedAltIndex == idx + 1 ? UITheme.accentCyan : Color.white.opacity(0.08))
                                .foregroundColor(selectedAltIndex == idx + 1 ? .black : .white)
                                .cornerRadius(5)
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer(minLength: 0)
                }
            }

            // 4x7 Hex Grid (Row 0 = Hàng 1 Đầu ... Row 3 = Hàng 4 Góc Sau)
            VStack(alignment: .leading, spacing: 5) {
                ForEach(0..<4, id: \.self) { r in
                    HStack(spacing: 5) {
                        ForEach(0..<7, id: \.self) { c in
                            if let p = cellMap[r * 7 + c], let u = store.db.unitsByApi[p.unitApi] {
                                let items = holderItemsMap[u.apiName] ?? store.activePlaybook.resolvedItems(for: u.apiName, on: data.apis, db: store.db)
                                let inShop = inShopApis.contains(u.apiName)
                                let isNewlyAdded = newUnitSet.contains(u.apiName)
                                VisualUnitTile(
                                    unit: u,
                                    itemNamesVI: items,
                                    db: store.db,
                                    isInShop: inShop || isNewlyAdded,
                                    highlightLabel: inShop ? "MUA" : "+MỚI",
                                    avatarSize: 42,
                                    showName: true
                                )
                                .frame(width: 51)
                            } else {
                                VStack(spacing: 2) {
                                    RoundedRectangle(cornerRadius: 7)
                                        .fill(Color.white.opacity(0.035))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 7)
                                                .stroke(Color.white.opacity(0.08), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                                        )
                                        .frame(width: 42, height: 42)
                                    Text(" ")
                                        .font(.system(size: 9))
                                }
                                .frame(width: 51)
                            }
                        }
                    }
                    .padding(.leading, r % 2 == 1 ? 12 : 0)
                }
            }
        }
        .padding(9)
        .background(UITheme.cardBg)
        .cornerRadius(9)
    }
}

// MARK: - Bench Hold & Transition Strips

private struct BenchHoldStripView: View {
    @ObservedObject var store: OverlayStateStore
    let benchApis: [String]
    let inShopApis: Set<String>

    var body: some View {
        let units = benchApis.compactMap { store.db.unitsByApi[$0] }
        return VStack(alignment: .leading, spacing: 4) {
            Text("🪑 MUA CẤT HÀNG CHỜ (Chỉ mua khi còn ≥ 50v — CHƯA bỏ vào sân!):")
                .font(.system(size: 9.5, weight: .heavy))
                .foregroundColor(.orange)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(units) { u in
                        let inShop = inShopApis.contains(u.apiName)
                        HStack(spacing: 4) {
                            CachedRemoteImage(
                                url: MetaDatabase.cdnUnitURL(apiName: u.apiName),
                                fallbackText: u.nameVI,
                                fallbackColor: UITheme.costColor(u.cost),
                                size: 22,
                                cornerRadius: 5
                            )
                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(inShop ? Color.green : UITheme.costColor(u.cost), lineWidth: 1.5))
                            Text(u.nameVI + (inShop ? " (MUA!)" : ""))
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(inShop ? .green : .white)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(inShop ? Color.green.opacity(0.18) : Color.white.opacity(0.06))
                        .cornerRadius(6)
                    }
                }
            }
        }
        .padding(8)
        .background(UITheme.cardBg)
        .cornerRadius(8)
    }
}

private struct TransitionDiffStripView: View {
    @ObservedObject var store: OverlayStateStore
    let outApis: [String]
    let inApis: [String]

    var body: some View {
        let outUnits = outApis.compactMap { store.db.unitsByApi[$0] }
        let inUnits = inApis.compactMap { store.db.unitsByApi[$0] }
        return HStack(spacing: 6) {
            Text("🔄 XOAY BÀI:")
                .font(.system(size: 9.5, weight: .heavy))
                .foregroundColor(.yellow)
            Text("Bán \(outUnits.map(\.nameVI).joined(separator: ", "))")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(Color(red: 1.0, green: 0.50, blue: 0.50))
                .lineLimit(1)
            if !inUnits.isEmpty {
                Text("➔ Thay \(inUnits.prefix(4).map(\.nameVI).joined(separator: ", "))")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.green)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color.yellow.opacity(0.10))
        .cornerRadius(8)
    }
}

// MARK: - Explicit Early Item Holder -> Final Carry Recipe Card!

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
                Text("🎒 AI CẦM ĐỒ LÚC NÀY & CÔNG THỨC GHÉP")
                    .font(.system(size: 9.5, weight: .heavy))
                    .foregroundColor(.yellow)
                Spacer()
                Button(action: onOpenComponentLookup) {
                    Text("⚔️ Đang dư mảnh lẻ? ➔")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(UITheme.accentCyan)
                }
                .buttonStyle(.plain)
            }

            ForEach(Array(rows.prefix(3).enumerated()), id: \.offset) { _, assign in
                if let u = store.db.unitsByApi[assign.holderApi] {
                    HStack(spacing: 6) {
                        HStack(spacing: 5) {
                            CachedRemoteImage(
                                url: MetaDatabase.cdnUnitURL(apiName: u.apiName),
                                fallbackText: u.nameVI,
                                fallbackColor: UITheme.costColor(u.cost),
                                size: 24,
                                cornerRadius: 5
                            )
                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(UITheme.costColor(u.cost), lineWidth: 1.5))

                            VStack(alignment: .leading, spacing: 0) {
                                Text(u.nameVI)
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                                if let targetName = assign.forCarryNameVI {
                                    Text("Cầm hộ \(targetName)")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundColor(.orange)
                                        .lineLimit(1)
                                } else {
                                    Text("Chủ lực chính")
                                        .font(.system(size: 8.5, weight: .semibold))
                                        .foregroundColor(.green)
                                }
                            }
                        }
                        .frame(width: 108, alignment: .leading)

                        HStack(spacing: 4) {
                            ForEach(Array(assign.itemsVI.prefix(3).enumerated()), id: \.offset) { _, itName in
                                RecipeMiniPill(db: store.db, itemNameVI: itName)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .padding(8)
        .background(UITheme.cardBg)
        .cornerRadius(9)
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
                CachedRemoteImage(url: db.itemIconURL(forNameVI: comps[0]), fallbackText: comps[0], fallbackColor: .orange, size: 15, cornerRadius: 3)
                Text("+").font(.system(size: 8, weight: .bold)).foregroundColor(.white.opacity(0.5))
                CachedRemoteImage(url: db.itemIconURL(forNameVI: comps[1]), fallbackText: comps[1], fallbackColor: .orange, size: 15, cornerRadius: 3)
                Text("➔").font(.system(size: 8, weight: .bold)).foregroundColor(UITheme.accentCyan)
            }
            CachedRemoteImage(url: db.itemIconURL(forNameVI: itemNameVI), fallbackText: itemNameVI, fallbackColor: .yellow, size: 19, cornerRadius: 4)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.yellow.opacity(0.55), lineWidth: 1))
        }
        .padding(.horizontal, 4.5)
        .padding(.vertical, 2.5)
        .background(Color.black.opacity(0.38))
        .cornerRadius(5)
        .help(tip)
    }
}

// MARK: - Remaining Compact Helpers

private struct PermissionWarningStrip: View {
    @ObservedObject var store: OverlayStateStore
    var body: some View {
        HStack {
            Text("Chưa cấp quyền tự đọc màn hình ĐTCL")
                .font(.system(size: 10.5, weight: .semibold)).foregroundColor(.orange)
            Spacer()
            Button(action: { store.requestPermissionAndOpenSettings() }) {
                Text("Bật ngay")
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 8).padding(.vertical, 3.5)
                    .background(Color.orange).foregroundColor(.black).cornerRadius(5)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 9).padding(.vertical, 6)
        .background(Color.orange.opacity(0.14)).cornerRadius(8)
    }
}

private struct VisualAugmentPopupView: View {
    @ObservedObject var store: OverlayStateStore
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("⚡ GỢI Ý CHỌN LÕI NÂNG CẤP")
                    .font(.system(size: 10, weight: .heavy)).foregroundColor(.yellow)
                Spacer()
                Button(action: {
                    store.dismissedAugmentsForStage = store.telemetry.stage?.label ?? "unknown"
                    store.onLayoutHeightChanged?()
                }) {
                    Text("Đóng ✕").font(.system(size: 10, weight: .bold)).foregroundColor(.white.opacity(0.65))
                }
                .buttonStyle(.plain)
            }

            ForEach(store.recommendation.augmentAdvices) { adv in
                HStack(spacing: 8) {
                    TierBadgeView(tier: adv.record.tier, size: 24)
                    CachedRemoteImage(url: MetaDatabase.cdnAugmentURL(apiName: adv.record.apiName), fallbackText: adv.record.nameVI, fallbackColor: .purple, size: 26, cornerRadius: 5)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(adv.record.nameVI).font(.system(size: 11.5, weight: .bold)).foregroundColor(.white)
                        Text(adv.synergyNote ?? adv.record.descVI).font(.system(size: 10)).foregroundColor(adv.synergyNote != nil ? .green : .white.opacity(0.65)).lineLimit(1)
                    }
                    Spacer()
                }
                .padding(5).background(Color.white.opacity(0.06)).cornerRadius(7)
            }
        }
        .padding(8)
        .background(Color.yellow.opacity(0.10))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.yellow.opacity(0.45), lineWidth: 1))
        .cornerRadius(9)
    }
}

private struct UnlockMiniStripView: View {
    @ObservedObject var store: OverlayStateStore
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(store.recommendation.unlockTasks) { task in
                    let done = store.completedUnlockApis.contains(task.unitApi)
                    Button(action: { store.toggleUnlockDone(task.unitApi) }) {
                        HStack(spacing: 4) {
                            CachedRemoteImage(url: MetaDatabase.cdnUnitURL(apiName: task.unitApi), fallbackText: task.unitNameVI, fallbackColor: UITheme.costColor(task.cost), size: 20, cornerRadius: 4)
                            Text((done ? "✓ " : "🔓 ") + task.unitNameVI + ": " + task.conditionVI)
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundColor(done ? .green : .white.opacity(0.85))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 7).padding(.vertical, 4)
                        .frame(maxWidth: 220, alignment: .leading)
                        .background(done ? Color.green.opacity(0.18) : UITheme.cardBg)
                        .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                    .help("\(task.unitNameVI): \(task.conditionVI)")
                }
            }
        }
    }
}

private struct InGameLeftoverComponentCard: View {
    @ObservedObject var store: OverlayStateStore
    let currentStep: CompStepPlan
    @Binding var selectedComponentFilter: String
    let onBack: () -> Void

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

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Bấm vào mảnh đồ bạn đang dư trên hàng chờ:")
                    .font(.system(size: 11, weight: .bold)).foregroundColor(.white)
                Spacer()
                Button("← Quay lại bàn cờ", action: onBack)
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundColor(UITheme.accentCyan)
                    .buttonStyle(.plain)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 5), spacing: 5) {
                ForEach(MetaDatabase.componentNameMap, id: \.api) { comp in
                    let active = selectedComponentFilter == comp.nameVI
                    Button(action: { selectedComponentFilter = active ? "Tất cả" : comp.nameVI }) {
                        HStack(spacing: 4) {
                            CachedRemoteImage(url: MetaDatabase.cdnItemURL(apiName: comp.api), fallbackText: comp.shortLabel, fallbackColor: .orange, size: 19, cornerRadius: 4)
                            Text(comp.shortLabel).font(.system(size: 9.5, weight: .bold)).foregroundColor(active ? .black : .white).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 4)
                        .background(active ? UITheme.accentCyan : Color.white.opacity(0.08)).cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                }
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 5) {
                    ForEach(craftables.prefix(10)) { it in
                        let isNeeded = compNeededItems.contains(it.nameVI)
                        HStack(spacing: 7) {
                            RecipeMiniPill(db: store.db, itemNameVI: it.nameVI)
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 5) {
                                    Text(it.nameVI).font(.system(size: 11, weight: .bold)).foregroundColor(isNeeded ? .green : .white).lineLimit(1)
                                    if isNeeded {
                                        Text("ĐỒ BÀI NÀY").font(.system(size: 8, weight: .black)).padding(.horizontal, 4).padding(.vertical, 1).background(Color.green).foregroundColor(.black).cornerRadius(3)
                                    }
                                }
                                Text("Hợp: \(it.topHoldersVI.prefix(3).joined(separator: ", "))").font(.system(size: 9.5)).foregroundColor(.white.opacity(0.62)).lineLimit(1)
                            }
                            Spacer()
                            TierBadgeView(tier: it.tier, size: 20)
                        }
                        .padding(.horizontal, 7).padding(.vertical, 5)
                        .background(isNeeded ? Color.green.opacity(0.14) : Color.white.opacity(0.05))
                        .cornerRadius(7)
                    }
                }
            }
            .frame(height: 240)
        }
        .padding(9)
        .background(UITheme.cardBg)
        .cornerRadius(10)
    }
}

private struct OverlaySettingsPopover: View {
    @ObservedObject var store: OverlayStateStore
    @Binding var showSettingsPopover: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Cài Đặt Overlay").font(.system(size: 12, weight: .bold))
            HStack {
                Text("Độ trong suốt:").font(.system(size: 11))
                Slider(value: $store.panelOpacity, in: 0.55...1.0).frame(width: 110)
            }
            Toggle("🎯 Đè trực tiếp lên ô Shop & thẻ Lõi (Xuyên chuột)", isOn: Binding(
                get: { store.enableSpatialOverlay },
                set: { val in
                    store.enableSpatialOverlay = val
                    store.onSpatialFrameChanged?(val ? store.targetGameCocoaFrame : nil)
                }
            ))
            .font(.system(size: 11, weight: .semibold))
            Toggle("Quét toàn màn hình (nếu màn hình tỉ lệ lạ)", isOn: $store.allowFullScreenFallback)
                .font(.system(size: 11))
            Divider()
            HStack(spacing: 8) {
                Button(store.isSyncingMeta ? "⏳ Đang tải..." : "🔄 Cập nhật Meta") {
                    Task { await store.syncLatestMetaNow(silent: false) }
                }
                Button(store.demoController.isVisible ? "Đóng Giả Lập" : "🎮 Mở Giả Lập Test OCR") {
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
                Text("Phím tắt: ⌥T Ẩn/Hiện • ⌥M Kho Bài • ⌥S Quét").font(.system(size: 10)).foregroundColor(.secondary)
                Spacer()
                Button("Thoát App") { NSApplication.shared.terminate(nil) }
                    .font(.system(size: 11, weight: .bold)).foregroundColor(.red)
            }
        }
        .padding(12)
        .frame(width: 325)
    }
}

private struct BailoutWarningBanner: View {
    let warning: String
    let onSwitchEasy: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(warning)
                .font(.system(size: 10.5, weight: .bold))
                .foregroundColor(Color(red: 1.0, green: 0.86, blue: 0.35))
                .fixedSize(horizontal: false, vertical: true)
            Button(action: onSwitchEasy) {
                Text("⚡ Đổi ngay sang bài 🟢 Dễ leo rank (K/DA Ahri - Hạng S)")
                    .font(.system(size: 10.5, weight: .heavy))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4.5)
                    .background(Color(red: 0.16, green: 0.90, blue: 0.52))
                    .foregroundColor(.black)
                    .cornerRadius(6)
            }
            .buttonStyle(.plain)
        }
        .padding(8)
        .background(Color.orange.opacity(0.16))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.orange.opacity(0.65), lineWidth: 1))
        .cornerRadius(8)
    }
}
