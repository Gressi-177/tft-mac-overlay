import AppKit
import SwiftUI
import TFTDomain
import VisionSensor

@MainActor
public final class OverlayStateStore: ObservableObject {
    @Published public private(set) var db: MetaDatabase
    public private(set) var engine: CoachEngine
    public private(set) var visionService: ScreenVisionService
    public let demoController: DemoSimulatorController

    // User Playbooks (Custom + Imported Strategies)
    @Published public var playbooks: [UserPlaybook]
    @Published public var activePlaybookId: String
    @Published public var selectedStageBoardIndex: Int = 0 {
        didSet {
            if selectedStageBoardIndex != oldValue {
                refreshCurrentBuyPlan()
            }
        }
    }
    @Published public var completedUnlockApis: Set<String> = []
    @Published public var dismissedAugmentsForStage: String? = nil

    // Live Telemetry & Coach Output
    @Published public var telemetry: GameTelemetry
    @Published public var recommendation: CoachRecommendation
    @Published public private(set) var currentBuyPlan: StageBuyPlan

    // Overlay Companion UX State (MetaTFT / TFTactics Dockable Corner Companion)
    @Published public var isSyncingMeta: Bool = false
    @Published public var syncStatusText: String = ""
    @Published public var isCollapsed: Bool = false
    @Published public var enableSpatialOverlay: Bool = true
    @Published public var targetGameCocoaFrame: CGRect? = nil
    @Published public var panelOpacity: Double = 0.94
    @Published public var activeOverlayTab: Int = 0       // 0 = Pinned 2-Row Bar, 1 = Bàn 4×7, 2 = Khay đồ, 3 = Đi chợ, 4 = Đổi bài, 5 = Pro Flex
    @Published public var ownedUnitApis: Set<String> = []
    @Published public var craftedItemKeys: Set<String> = []
    @Published public var showHexBoardInPinned: Bool = true
    @Published public var isBoardMirrored: Bool = false
    @Published public var isQuickSearchVisible: Bool = false
    @Published public var isGhostMode: Bool = false
    @Published public var isCalibratingHUD: Bool = false
    @Published public var calibrationProfile: HUDCalibrationProfile
    @Published public var autoDimInCombat: Bool = true
    @Published public var autoCollapseInCombat: Bool = false
    @Published public var enableMatchFoundAlert: Bool {
        didSet {
            UserDefaults.standard.set(enableMatchFoundAlert, forKey: "tft.overlay.matchFoundAlert")
        }
    }
    @Published public var isCombatPhaseLikely: Bool = false
    @Published public var hasScreenPermission: Bool
    @Published public var allowFullScreenFallback: Bool = false
    @Published public var toastMessage: String? = nil

    // Pro Features State (AI Flex 2-1, Matchup Tracker, Post-Game Coach, Live Lobby & Player Lookup)
    @Published public var flexSelectedComponents: [String] = []
    @Published public var opponentEntries: [OpponentScoutEntry] = OpponentScoutEntry.defaultLobby()
    @Published public var matchRoundCounter: Int = 0
    @Published public var postGameHistory: [PostGameReport]
    @Published public private(set) var matchAnalyticsSummary: MatchAnalyticsSummary
    @Published public private(set) var personalStatsProfile: PersonalStatsProfile
    @Published public private(set) var recentPersonalStatsProfile: PersonalStatsProfile
    @Published public var preferredRiotName: String = ""
    @Published public var personalSyncedRiotProfile: CloudPlayerProfile? = nil
    @Published public var isSyncingPersonalRiot: Bool = false
    @Published public var currentMatchTimeline: [MatchRoundSample] = []
    @Published public var detectedRegion: String = "VN2"
    @Published public var isScoutingLobby: Bool = false
    @Published public var liveLobbyStatusText: String = ""

    // Player Lookup & Leaderboard State (MetaHub Section 8 + ⌥K)
    @Published public var playerLookupRegion: String = "VN2"
    @Published public var playerLookupQuery: String = ""
    @Published public var playerLookupProfile: CloudPlayerProfile? = nil
    @Published public var playerLeaderboard: CloudLeaderboardResponse? = nil
    @Published public var isLoadingPlayerProfile: Bool = false
    @Published public var isLoadingLeaderboard: Bool = false
    @Published public var playerLookupError: String? = nil
    @Published public var playerLeaderboardError: String? = nil

    // Cloud Licensing, Freemium Gate & Rolldown Math State
    @Published public var licenseStatus: LicenseStatus? = nil
    @Published public var cloudServerURL: String = "http://tftoverlay.189.31.41.118.sslip.io"
    @Published public var isActivatingLicense: Bool = false
    @Published public var isSyncingWebGPI: Bool = false
    @Published public var proTrialState: DailyProTrialState
    @Published public var ownedCarryCopies: Int = 0
    @Published public var contestedCarryCopies: Int = 0

    // Hub Navigation State
    @Published public var hubSection: Int = 1 // 0=MyPlaybooks, 1=MetaComps, 2=Units, 3=Items, 4=Augments, 5=Flex, 6=PostGame, 7=ProLicense
    @Published public var editingPlaybook: UserPlaybook? = nil

    public var onLayoutHeightChanged: (() -> Void)?
    public var onCollapseChanged: ((Bool) -> Void)?
    public var onRequestOpenHub: ((Int) -> Void)?
    public var onSpatialFrameChanged: ((CGRect?) -> Void)?
    public var onGhostModeChanged: ((Bool) -> Void)?
    public var onCalibrationModeChanged: ((Bool) -> Void)?
    public var onQuickSearchVisibilityChanged: ((Bool) -> Void)?
    public var onSnapCornerRequested: ((Bool) -> Void)?

    private var pollingTask: Task<Void, Never>?
    private var autoSyncTask: Task<Void, Never>?
    private let logPath: String?
    private let unrealUIScale: Double
    private var scanCycleCounter: Int = 0
    private var lastEoGModDate: Date? = nil
    private var lastEoGGameId: String? = nil
    private var lastTFTLogModDate: Date? = nil
    private var lastScoutedGameId: String? = nil
    private var visionScanState = VisionScanState()

    public var isProLicensed: Bool { licenseStatus?.isValid == true }
    public var isProTrialActiveNow: Bool { ProTrialQuotaStore.isSessionActive(proTrialState) }
    public var hasProAccess: Bool { isProLicensed || isProTrialActiveNow }
    public var remainingFreeProSessionsToday: Int { ProTrialQuotaStore.remainingSessions(state: proTrialState) }

    /// Only show fullscreen click-through SpatialOverlayPanel when calibrating or when Augment cards are actively visible;
    /// otherwise `orderOut(nil)` restores macOS Direct-to-Display bypass mode for maximum game FPS.
    public var shouldShowSpatialPanel: Bool {
        guard enableSpatialOverlay else { return false }
        if isCalibratingHUD { return true }
        let activeStage = telemetry.stage?.label ?? "aug"
        guard dismissedAugmentsForStage != activeStage else { return false }
        return recommendation.spatialMarkers.contains { marker in
            if case .augmentCard = marker.payload { return true }
            return false
        }
    }

    public var activePlaybook: UserPlaybook {
        playbooks.first(where: { $0.id == activePlaybookId }) ?? playbooks[0]
    }

    public init(db: MetaDatabase, logPath: String? = nil) {
        self.db = db
        self.engine = CoachEngine(db: db)
        self.visionService = ScreenVisionService(engine: engine)
        self.demoController = DemoSimulatorController(snapshot: db.snapshot)
        self.logPath = logPath
        self.unrealUIScale = HUDCalibrationStore.readUnrealUIScale()

        let loadedPlaybooks = PlaybookStore.loadOrSeedDefault(snapshot: db.snapshot)
        self.playbooks = loadedPlaybooks
        self.activePlaybookId = loadedPlaybooks[0].id
        self.calibrationProfile = HUDCalibrationStore.loadProfile(winW: 2560, winH: 1440, uiScale: unrealUIScale)

        let history = PostGameAnalyzer.loadHistory()
        self.postGameHistory = history
        self.matchAnalyticsSummary = PostGameAnalyzer.analyticsSummary()
        self.personalStatsProfile = PostGameAnalyzer.personalProfile(from: history, limit: nil)
        self.recentPersonalStatsProfile = PostGameAnalyzer.personalProfile(from: history, limit: 20)
        self.lastEoGGameId = history.first?.id
        self.proTrialState = ProTrialQuotaStore.load()
        if let savedLic = CloudLicenseClient.loadSaved() {
            self.licenseStatus = savedLic
            self.cloudServerURL = savedLic.serverURL
        }

        let initialTelemetry = GameTelemetry(sourceName: "Đang chờ cửa sổ ĐTCL...")
        self.telemetry = initialTelemetry
        self.recommendation = engine.evaluate(telemetry: initialTelemetry, playbook: loadedPlaybooks[0])
        self.currentBuyPlan = engine.buildStageBuyPlan(
            playbook: loadedPlaybooks[0],
            stageIndex: 0,
            shopUnits: initialTelemetry.shopUnits
        )
        self.hasScreenPermission = ScreenVisionService.hasScreenCapturePermission()
        if UserDefaults.standard.object(forKey: "tft.overlay.matchFoundAlert") != nil {
            self.enableMatchFoundAlert = UserDefaults.standard.bool(forKey: "tft.overlay.matchFoundAlert")
        } else {
            self.enableMatchFoundAlert = true
        }
        self.syncStatusText = Self.formatSyncSummary(snapshot: db.snapshot)
    }

    public func startBackgroundLoops(enableAutoMetaSync: Bool = true) {
        Task { [weak self] in
            let verified = await CloudLicenseClient.shared.verifySavedLicense()
            self?.licenseStatus = verified
        }
        checkLiveLobbyLogIfNeeded(force: true)

        pollingTask?.cancel()
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.performSingleScan()
                let sleepNs: UInt64
                if let self {
                    sleepNs = (self.isCombatPhaseLikely || self.targetGameCocoaFrame == nil)
                        ? 2_200_000_000 // 2.2s low-power idle/combat cadence
                        : 1_100_000_000 // 1.1s crisp planning cadence (unchanged frames hit 0ms Path A)
                } else {
                    sleepNs = 1_500_000_000
                }
                try? await Task.sleep(nanoseconds: sleepNs)
            }
        }

        if enableAutoMetaSync {
            autoSyncTask?.cancel()
            autoSyncTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                while !Task.isCancelled {
                    await self?.syncLatestMetaNow(silent: true)
                    try? await Task.sleep(nanoseconds: 7_200 * 1_000_000_000)
                }
            }
        }
    }

    // MARK: - Live Meta Crawler Action

    public func syncLatestMetaNow(silent: Bool = false) async {
        guard !isSyncingMeta else { return }
        isSyncingMeta = true
        if !silent {
            syncStatusText = "Đang crawl dữ liệu mới nhất từ MetaTFT..."
        }
        let fallback = db.snapshot
        do {
            let freshSnapshot = try await LiveMetaSyncService.shared.syncLatestMeta(existingFallback: fallback)
            let newDB = MetaDatabase(snapshot: freshSnapshot)
            await self.visionService.stopLiveCapture()
            self.db = newDB
            self.engine = CoachEngine(db: newDB)
            self.visionService = ScreenVisionService(engine: self.engine)
            self.demoController.rebuildScenarios(snapshot: freshSnapshot)
            self.visionScanState = VisionScanState()
            self.reEvaluateCoach()
            self.syncStatusText = Self.formatSyncSummary(snapshot: freshSnapshot)
            if !silent {
                showToast("Đã cập nhật \(freshSnapshot.comps.count) đội hình & \(freshSnapshot.augments.count) lõi!")
            }
        } catch {
            self.syncStatusText = Self.formatSyncSummary(snapshot: db.snapshot) + " (Offline cache)"
            if !silent {
                showToast("Không thể kết nối mạng — đang dùng bản lưu gần nhất")
            }
        }
        isSyncingMeta = false
    }

    // MARK: - Contested Pool & Evaluation Helpers

    public var effectiveContestedCompIds: Set<String> {
        Set(opponentEntries.filter { !$0.isEliminated }.compactMap(\.taggedCompId))
    }

    public var autoScoutContestedCarryCopies: Int {
        let activeLinked = activePlaybook.linkedCompId
        let activeId = activePlaybook.id
        let primaryCarryApi = activePlaybook.carries.first?.unitApi
        var contestingOpponents = 0
        for opp in opponentEntries where !opp.isEliminated {
            guard let tagId = opp.taggedCompId else { continue }
            if tagId == activeId || tagId == activeLinked {
                contestingOpponents += 1
            } else if let primaryCarryApi,
                      let taggedComp = db.snapshot.comps.first(where: { $0.id == tagId }),
                      taggedComp.carries.contains(where: { $0.unitApi == primaryCarryApi }) {
                contestingOpponents += 1
            }
        }
        return contestingOpponents * 3
    }

    public var effectiveContestedCarryCopies: Int {
        max(contestedCarryCopies, autoScoutContestedCarryCopies)
    }

    private func reEvaluateCoach() {
        recommendation = engine.evaluate(
            telemetry: telemetry,
            playbook: activePlaybook,
            ownedCarryCopies: ownedCarryCopies,
            contestedCarryCopies: effectiveContestedCarryCopies
        )
        refreshCurrentBuyPlan()
    }

    private func refreshCurrentBuyPlan() {
        let nextPlan = engine.buildStageBuyPlan(
            playbook: activePlaybook,
            stageIndex: selectedStageBoardIndex,
            shopUnits: telemetry.shopUnits
        )
        if currentBuyPlan != nextPlan {
            currentBuyPlan = nextPlan
        }
    }

    // MARK: - Playbook & Deep Link Sync Management

    public func pinCompByIdOrPlaybook(_ id: String, alsoCopyCode: Bool = true) {
        if let pb = playbooks.first(where: { $0.id == id || $0.linkedCompId == id }) {
            activatePlaybook(id: pb.id, alsoCopyCode: alsoCopyCode)
            return
        }
        if let curated = db.curatedPlaybooks.first(where: { $0.id == id || $0.linkedCompId == id }) {
            var copy = curated
            copy.updatedAt = Date()
            savePlaybook(copy, activate: true)
            if alsoCopyCode {
                copySmartTeamCode()
            }
            return
        }
        if let meta = db.snapshot.comps.first(where: { $0.id == id }) {
            useMetaCompImmediately(meta)
        } else {
            showToast("Không tìm thấy bài \(id) trong dữ liệu mùa hiện tại")
        }
    }

    @discardableResult
    public func handleDeepLink(_ url: URL) -> Bool {
        guard let action = DeepLinkCodec.parse(url, snapshot: db.snapshot) else {
            return false
        }
        if isCollapsed {
            isCollapsed = false
            onCollapseChanged?(false)
        }
        switch action {
        case .pinComp(let id):
            pinCompByIdOrPlaybook(id, alsoCopyCode: true)
            showToast("⚡ Đã đẩy đội hình từ Web vào Overlay!")
            return true
        case .importPlaybook(let pb):
            savePlaybook(pb, activate: true)
            copySmartTeamCode()
            showToast("⚡ Đã đồng bộ từ Web Builder: \(pb.title)")
            return true
        case .importTeamCode(let title, let code, let style):
            return importPlaybookFromCode(title: title, code: code, playstyle: style, note: "Đồng bộ qua liên kết Web")
        }
    }

    public func activatePlaybook(id: String, alsoCopyCode: Bool = false) {
        guard playbooks.contains(where: { $0.id == id }) else { return }
        activePlaybookId = id
        selectedStageBoardIndex = 0
        ownedCarryCopies = 0
        contestedCarryCopies = 0
        ownedUnitApis.removeAll()
        completedUnlockApis.removeAll()
        reEvaluateCoach()
        selectedStageBoardIndex = recommendation.recommendedStageIndex
        refreshCurrentBuyPlan()
        refreshSpatialOverlayVisibility()
        if alsoCopyCode {
            copySmartTeamCode()
        } else {
            showToast("Đang đánh: \(activePlaybook.title)")
        }
        onLayoutHeightChanged?()
    }

    public func useMetaCompImmediately(_ comp: MetaCompRecord) {
        if let existing = playbooks.first(where: { $0.linkedCompId == comp.id || $0.title == comp.title }) {
            activatePlaybook(id: existing.id, alsoCopyCode: true)
            return
        }
        let pb = PlaybookStore.makePlaybook(from: comp)
        playbooks.insert(pb, at: 0)
        persistPlaybooks()
        activatePlaybook(id: pb.id, alsoCopyCode: true)
    }

    public func savePlaybook(_ updated: UserPlaybook, activate: Bool = true) {
        var copy = updated
        copy.updatedAt = Date()
        if copy.stages.isEmpty {
            copy.stages = [CompStepPlan(targetLevel: 8, title: "Cấp 8", stageHint: "Stage 4+", levelAction: "Lên Cấp 8", rollAction: "Roll nâng 2★", unitApis: [])]
        }
        if let idx = playbooks.firstIndex(where: { $0.id == copy.id }) {
            playbooks[idx] = copy
        } else {
            playbooks.insert(copy, at: 0)
        }
        persistPlaybooks()
        editingPlaybook = copy
        if activate || activePlaybookId == copy.id {
            activatePlaybook(id: copy.id)
        } else {
            showToast("Đã lưu chiến thuật: \(copy.title)")
        }
    }

    public func deletePlaybook(id: String) {
        guard playbooks.count > 1 else {
            showToast("Cần giữ lại ít nhất 1 chiến thuật")
            return
        }
        playbooks.removeAll { $0.id == id }
        if activePlaybookId == id {
            activePlaybookId = playbooks[0].id
        }
        if editingPlaybook?.id == id {
            editingPlaybook = playbooks.first
        }
        persistPlaybooks()
        recommendation = engine.evaluate(telemetry: telemetry, playbook: activePlaybook)
        refreshCurrentBuyPlan()
    }

    public func importPlaybookFromCode(title: String, code: String, playstyle: PlaystyleKind, note: String) -> Bool {
        guard let pb = PlaybookStore.makePlaybookFromTeamCode(
            title: title,
            teamCode: code,
            playstyle: playstyle,
            note: note,
            snapshot: db.snapshot
        ) else {
            showToast("Mã đội hình không hợp lệ (cần dạng 02...TFTSet19)")
            return false
        }
        savePlaybook(pb, activate: true)
        return true
    }

    private func persistPlaybooks() {
        try? PlaybookStore.saveAll(playbooks)
    }

    // MARK: - MetaTFT / TFTactics Overlay UX Controls

    public func toggleCollapsed() {
        isCollapsed.toggle()
        onCollapseChanged?(isCollapsed)
    }

    public func toggleBoardMirrored() {
        isBoardMirrored.toggle()
        showToast(isBoardMirrored ? "⇄ Đã lật gương bàn cờ (Trái ↔ Phải)" : "⇄ Đã trả bàn cờ về hướng gốc")
    }

    public func toggleQuickSearch() {
        isQuickSearchVisible.toggle()
        onQuickSearchVisibilityChanged?(isQuickSearchVisible)
    }

    public func selectOverlayTab(_ tab: Int) {
        if activeOverlayTab == tab && tab != 0 {
            activeOverlayTab = 0
        } else {
            activeOverlayTab = tab
        }
        onLayoutHeightChanged?()
    }

    public func toggleCraftedItem(_ key: String) {
        if craftedItemKeys.contains(key) {
            craftedItemKeys.remove(key)
        } else {
            craftedItemKeys.insert(key)
        }
    }

    public func toggleOwnedUnit(_ api: String) {
        if ownedUnitApis.contains(api) {
            ownedUnitApis.remove(api)
        } else {
            ownedUnitApis.insert(api)
        }
    }

    public func dismissAugmentsForCurrentStage() {
        dismissedAugmentsForStage = telemetry.stage?.label ?? "aug"
        refreshSpatialOverlayVisibility()
        onLayoutHeightChanged?()
    }

    public func refreshSpatialOverlayVisibility() {
        onSpatialFrameChanged?(effectiveSpatialFrame())
    }

    public func toggleGhostMode() {
        isGhostMode.toggle()
        onGhostModeChanged?(isGhostMode)
        showToast(isGhostMode ? "Đã bật xuyên chuột Panel (⌥G để tắt)" : "Đã tắt xuyên chuột — Tương tác bình thường")
    }

    public func toggleCalibrationMode() {
        isCalibratingHUD.toggle()
        if isCalibratingHUD && !enableSpatialOverlay {
            enableSpatialOverlay = true
        }
        onCalibrationModeChanged?(isCalibratingHUD)
        refreshSpatialOverlayVisibility()
        if isCalibratingHUD {
            showToast("Đang mở khung căn chỉnh 3 Lõi Nâng Cấp (⌥C)")
        }
    }

    public func saveCalibrationProfile() {
        HUDCalibrationStore.saveProfile(calibrationProfile)
        if isCalibratingHUD {
            isCalibratingHUD = false
            onCalibrationModeChanged?(false)
        }
        refreshSpatialOverlayVisibility()
        showToast("Đã lưu vị trí khung Lõi (\(calibrationProfile.resolutionKey))")
    }

    public func resetCalibrationProfile() {
        let w = Double(targetGameCocoaFrame?.width ?? 2560)
        let h = Double(targetGameCocoaFrame?.height ?? 1440)
        var fresh = HUDCalibrationProfile.unrealDefault(winW: w, winH: h, uiScale: unrealUIScale)
        fresh.lockedShopBounds = nil
        calibrationProfile = fresh
        HUDCalibrationStore.saveProfile(fresh)
        showToast("Đã đặt lại vị trí 3 Lõi chuẩn cho \(fresh.resolutionKey)")
    }

    public func autoLockCalibrationFromCurrentFrame() async {
        await performSingleScan()
        let w = Double(targetGameCocoaFrame?.width ?? 2560)
        let h = Double(targetGameCocoaFrame?.height ?? 1440)
        var fresh = HUDCalibrationProfile.unrealDefault(winW: w, winH: h, uiScale: unrealUIScale)
        fresh.lockedShopBounds = nil
        calibrationProfile = fresh
        HUDCalibrationStore.saveProfile(fresh)
        showToast("Đã căn chuẩn 3 Lõi theo khung game (\(fresh.resolutionKey))")
    }

    public func activateLicenseKey(_ rawKey: String) async {
        guard !isActivatingLicense else { return }
        isActivatingLicense = true
        defer { isActivatingLicense = false }
        do {
            let status = try await CloudLicenseClient.shared.activate(
                licenseKey: rawKey,
                serverBaseURL: cloudServerURL
            )
            self.licenseStatus = status
            showToast("Đã kích hoạt \(status.planName) (\(status.activeDevices)/\(status.maxDevices) máy)")
        } catch {
            showToast("\(error.localizedDescription)")
        }
    }

    public func deactivateLocalLicense() {
        CloudLicenseClient.clearSaved()
        licenseStatus = nil
        showToast("Đã gỡ mã bản quyền khỏi máy Mac này")
    }

    public func openWebPortal() {
        let clean = cloudServerURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: clean.isEmpty ? "http://tftoverlay.189.31.41.118.sslip.io" : clean) {
            NSWorkspace.shared.open(url)
        }
    }

    public func unlockFreeProMatchSession() {
        if isProLicensed {
            showToast("Bạn đã kích hoạt bản quyền Pro vĩnh viễn")
            return
        }
        if let updated = ProTrialQuotaStore.startFreeMatchSession() {
            proTrialState = updated
            reEvaluateCoach()
            let rem = ProTrialQuotaStore.remainingSessions(state: updated)
            showToast("Đã bật Pro 40 phút cho ván này (Còn \(rem)/3 lượt)")
        } else {
            showToast("Đã hết 3 lượt dùng thử Pro hôm nay")
            openHub(section: 7)
        }
    }

    public func adjustOwnedCarryCopies(_ delta: Int) {
        ownedCarryCopies = max(0, min(9, ownedCarryCopies + delta))
        reEvaluateCoach()
    }

    public func setContestedCarryCopies(_ count: Int) {
        contestedCarryCopies = max(0, min(15, count))
        reEvaluateCoach()
    }

    public func addFlexComponent(_ compNameVI: String) {
        if flexSelectedComponents.count >= 6 {
            flexSelectedComponents.removeFirst()
        }
        flexSelectedComponents.append(compNameVI)
    }

    public func removeFlexComponent(at index: Int) {
        guard flexSelectedComponents.indices.contains(index) else { return }
        flexSelectedComponents.remove(at: index)
    }

    public func markFoughtOpponent(_ slotId: Int) {
        matchRoundCounter += 1
        if let idx = opponentEntries.firstIndex(where: { $0.id == slotId }) {
            opponentEntries[idx].lastFoughtRoundOrder = matchRoundCounter
            opponentEntries[idx].lastFoughtStage = telemetry.stage?.label ?? "R\(matchRoundCounter)"
        }
    }

    public func toggleOpponentEliminated(_ slotId: Int) {
        if let idx = opponentEntries.firstIndex(where: { $0.id == slotId }) {
            opponentEntries[idx].isEliminated.toggle()
            reEvaluateCoach()
        }
    }

    public func tagOpponentComp(slotId: Int, compId: String?) {
        if let idx = opponentEntries.firstIndex(where: { $0.id == slotId }) {
            opponentEntries[idx].taggedCompId = compId
            reEvaluateCoach()
        }
    }

    public func resetOpponentPoolKeepTags() {
        matchRoundCounter = 0
        for i in opponentEntries.indices {
            opponentEntries[i].lastFoughtRoundOrder = 0
            opponentEntries[i].lastFoughtStage = nil
        }
        showToast("Đã reset lịch sử vòng đấu (giữ nguyên tag bài địch)")
    }

    public func resetLobbyTracker() {
        matchRoundCounter = 0
        opponentEntries = OpponentScoutEntry.defaultLobby()
        liveLobbyStatusText = ""
        reEvaluateCoach()
        showToast("Đã làm mới danh sách 7 đối thủ")
    }

    public func openWebPlayerProfile(region: String? = nil, riotId: String) {
        let base = cloudServerURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "http://tftoverlay.189.31.41.118.sslip.io"
            : cloudServerURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let reg = (region ?? detectedRegion).uppercased()
        let encReg = reg.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? reg
        let encId = riotId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? riotId
        if let url = URL(string: "\(base)/#player/\(encReg)/\(encId)") {
            NSWorkspace.shared.open(url)
        }
    }

    public func lookupPlayerInHub(region: String? = nil, riotId: String, forceRefresh: Bool = false) {
        let cleanId = riotId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanId.isEmpty else { return }
        let reg = (region ?? playerLookupRegion).uppercased()
        playerLookupRegion = reg
        playerLookupQuery = cleanId
        playerLookupError = nil
        isLoadingPlayerProfile = true
        let base = cloudServerURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "http://tftoverlay.189.31.41.118.sslip.io"
            : cloudServerURL

        Task { [weak self] in
            guard let self else { return }
            let metaDb = await MainActor.run { self.db }
            do {
                let prof = try await LivePlayerCloudClient.lookupPlayer(
                    region: reg,
                    riotId: cleanId,
                    serverURL: base,
                    forceRefresh: forceRefresh,
                    db: metaDb
                )
                await MainActor.run {
                    self.playerLookupProfile = prof
                    self.isLoadingPlayerProfile = false
                }
            } catch {
                await MainActor.run {
                    self.playerLookupError = error.localizedDescription
                    self.isLoadingPlayerProfile = false
                }
            }
        }
    }

    public func loadLeaderboardInHub(region: String? = nil, forceRefresh: Bool = false) {
        let reg = (region ?? playerLookupRegion).uppercased()
        playerLookupRegion = reg
        playerLeaderboardError = nil
        isLoadingLeaderboard = true
        let base = cloudServerURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "http://tftoverlay.189.31.41.118.sslip.io"
            : cloudServerURL

        Task { [weak self] in
            guard let self else { return }
            let metaDb = await MainActor.run { self.db }
            do {
                let lb = try await LivePlayerCloudClient.fetchLeaderboard(
                    region: reg,
                    limit: 80,
                    serverURL: base,
                    forceRefresh: forceRefresh,
                    db: metaDb
                )
                await MainActor.run {
                    self.playerLeaderboard = lb
                    self.isLoadingLeaderboard = false
                }
            } catch {
                await MainActor.run {
                    self.playerLeaderboardError = error.localizedDescription
                    self.isLoadingLeaderboard = false
                }
            }
        }
    }

    public func scoutLiveLobbyManually() {
        checkLiveLobbyLogIfNeeded(force: true)
    }

    private func checkLiveLobbyLogIfNeeded(force: Bool = false) {
        let url = LiveLobbyLogWatcher.defaultLogFileURL
        let prevMod = lastTFTLogModDate
        let prevGameId = lastScoutedGameId

        Task.detached(priority: .utility) { [weak self] in
            guard FileManager.default.fileExists(atPath: url.path),
                  let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else {
                if force {
                    await MainActor.run { [weak self] in
                        self?.showToast("Chưa tìm thấy log TFT.log (hãy vào 1 trận ĐTCL)")
                    }
                }
                return
            }
            let modDate = attrs[.modificationDate] as? Date
            if !force, let modDate, modDate == prevMod {
                return
            }
            guard let snap = LiveLobbyLogWatcher.inspectTail(logURL: url) else { return }

            await MainActor.run { [weak self] in
                guard let self else { return }
                self.lastTFTLogModDate = modDate
                if !snap.region.isEmpty {
                    self.detectedRegion = snap.region
                    if self.playerLookupRegion == "VN2" && snap.region != "VN2" {
                        self.playerLookupRegion = snap.region
                    }
                }
                if self.preferredRiotName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   let selfId = snap.selfRiotId {
                    self.preferredRiotName = selfId
                }
                guard !snap.opponents.isEmpty else {
                    if force { self.showToast("Chưa thấy sảnh 8 người mới nhất trong TFT.log") }
                    return
                }
                let gameKey = snap.gameId ?? snap.opponents.map(\.riotId).joined(separator: "|")
                if !force, gameKey == prevGameId {
                    return
                }
                self.lastScoutedGameId = gameKey
                self.applyLiveLobbyOpponentsAndScout(snap, announce: force)
            }
        }
    }

    private func applyLiveLobbyOpponentsAndScout(_ snap: TFTLogLobbySnapshot, announce: Bool) {
        var nextEntries = snap.opponents.enumerated().map { idx, player in
            let old = opponentEntries.indices.contains(idx) ? opponentEntries[idx] : nil
            let samePlayer = old?.riotId?.lowercased() == player.riotId.lowercased()
            return OpponentScoutEntry(
                id: idx + 1,
                name: player.gameName,
                riotId: player.riotId,
                rankBadge: samePlayer ? old?.rankBadge : nil,
                avgPlace: samePlayer ? old?.avgPlace : nil,
                top4Rate: samePlayer ? old?.top4Rate : nil,
                otpCompTitle: samePlayer ? old?.otpCompTitle : nil,
                topUnitApis: samePlayer ? (old?.topUnitApis ?? []) : [],
                lastFoughtRoundOrder: samePlayer ? (old?.lastFoughtRoundOrder ?? 0) : 0,
                lastFoughtStage: samePlayer ? old?.lastFoughtStage : nil,
                isEliminated: samePlayer ? (old?.isEliminated ?? false) : false,
                taggedCompId: samePlayer ? old?.taggedCompId : nil
            )
        }
        while nextEntries.count < 7 {
            let slotId = nextEntries.count + 1
            nextEntries.append(OpponentScoutEntry(id: slotId, name: "Nhà \(slotId)"))
        }
        opponentEntries = nextEntries
        liveLobbyStatusText = "\(snap.region) · Đang soi \(snap.opponents.count) đối thủ..."
        isScoutingLobby = true

        let base = cloudServerURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "http://tftoverlay.189.31.41.118.sslip.io"
            : cloudServerURL
        let activeId = activePlaybook.linkedCompId ?? activePlaybook.id
        let myId = activePlaybook.id

        Task { [weak self] in
            guard let self else { return }
            let metaDb = await MainActor.run { self.db }
            do {
                let scouted = try await LivePlayerCloudClient.scoutLobby(
                    region: snap.region,
                    players: snap.opponents,
                    serverURL: base,
                    db: metaDb
                )
                await MainActor.run {
                    var updated = self.opponentEntries
                    var contestedAlerts = 0
                    for (idx, sp) in scouted.players.enumerated() where updated.indices.contains(idx) {
                        updated[idx].name = sp.gameName
                        updated[idx].riotId = sp.riotId
                        updated[idx].rankBadge = sp.rankShortBadge
                        updated[idx].avgPlace = sp.avgPlace
                        updated[idx].top4Rate = sp.top4Rate
                        updated[idx].otpCompTitle = sp.otpCompTitle
                        updated[idx].topUnitApis = sp.topUnits.map(\.apiName)
                        if updated[idx].taggedCompId == nil, let otpId = sp.otpCompId {
                            updated[idx].taggedCompId = otpId
                        }
                        if updated[idx].taggedCompId == activeId || updated[idx].taggedCompId == myId {
                            contestedAlerts += 1
                        }
                    }
                    self.opponentEntries = updated
                    self.isScoutingLobby = false
                    self.liveLobbyStatusText = "\(scouted.region) · \(scouted.players.filter(\.found).count)/\(scouted.players.count) hồ sơ"
                    self.reEvaluateCoach()
                    if contestedAlerts > 0 {
                        self.showToast("⚠️ Phát hiện \(contestedAlerts) nhà hay spam bài trùng bạn!")
                    } else if announce {
                        self.showToast("✓ Đã nhận diện \(scouted.players.count) đối thủ từ TFT.log (\(scouted.region))")
                    }
                }
            } catch {
                await MainActor.run {
                    self.isScoutingLobby = false
                    self.liveLobbyStatusText = "\(snap.region) · \(snap.opponents.count) tên từ TFT.log"
                }
            }
        }
    }

    public func syncPersonalRiotSeasonProfile(forceRefresh: Bool = false) {
        let candidateName = preferredRiotName.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetRiotId: String = {
            if candidateName.contains("#") { return candidateName }
            if let fromHist = postGameHistory.first(where: { $0.playerName.contains("#") })?.playerName {
                return fromHist
            }
            return candidateName
        }()
        guard !targetRiotId.isEmpty else {
            showToast("Hãy nhập Riot ID (VD: Tên#TAG) trong tab Tra cứu hoặc Cài đặt trước")
            return
        }
        isSyncingPersonalRiot = true
        let reg = detectedRegion
        let base = cloudServerURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "http://tftoverlay.189.31.41.118.sslip.io"
            : cloudServerURL
        Task { [weak self] in
            guard let self else { return }
            let metaDb = await MainActor.run { self.db }
            do {
                let prof = try await LivePlayerCloudClient.lookupPlayer(
                    region: reg,
                    riotId: targetRiotId,
                    serverURL: base,
                    forceRefresh: forceRefresh,
                    db: metaDb
                )
                await MainActor.run {
                    self.personalSyncedRiotProfile = prof
                    self.isSyncingPersonalRiot = false
                    self.showToast("✓ Đã đồng bộ \(prof.riotId): \(prof.seasonStats.games) trận Mùa 19")
                }
            } catch {
                await MainActor.run {
                    self.isSyncingPersonalRiot = false
                    self.showToast("Không đồng bộ được Riot ID: \(error.localizedDescription)")
                }
            }
        }
    }

    public func pushPostGameProfileToWeb(report: PostGameReport? = nil) async {
        guard !isSyncingWebGPI else { return }
        isSyncingWebGPI = true
        defer { isSyncingWebGPI = false }

        let targetReport = report ?? postGameHistory.first
        let profile = PostGameAnalyzer.personalProfile(from: postGameHistory, limit: nil)
        let cleanBase = cloudServerURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "http://tftoverlay.189.31.41.118.sslip.io"
            : cloudServerURL.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let endpoint = URL(string: "\(cleanBase)/api/v1/client/gpi-reports") else {
            showToast("URL máy chủ Web không hợp lệ")
            return
        }

        struct UploadPayload: Encodable {
            let playerName: String
            let profile: PersonalStatsProfile
            let report: PostGameReport?
        }
        struct UploadResp: Decodable {
            let ok: Bool?
            let id: String?
            let error: String?
        }

        do {
            var req = URLRequest(url: endpoint)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.timeoutInterval = 12
            let enc = JSONEncoder()
            enc.dateEncodingStrategy = .iso8601
            let pName = targetReport?.playerName ?? (preferredRiotName.isEmpty ? "Tactician" : preferredRiotName)
            req.httpBody = try enc.encode(UploadPayload(playerName: pName, profile: profile, report: targetReport))

            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let parsed = try? JSONDecoder().decode(UploadResp.self, from: data),
                  let repId = parsed.id else {
                showToast("Không đồng bộ được hồ sơ GPI lên Web")
                return
            }
            if let openURL = URL(string: "\(cleanBase)/#gpi/\(repId)") {
                NSWorkspace.shared.open(openURL)
                showToast("✓ Đã đồng bộ hồ sơ GPI lên Web!")
            }
        } catch {
            showToast("Lỗi kết nối Web GPI: \(error.localizedDescription)")
        }
    }

    public func reloadPostGameStatsFromDisk(silent: Bool = false) {
        let url = PostGameAnalyzer.defaultEoGFileURL
        guard FileManager.default.fileExists(atPath: url.path),
              let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else {
            if !silent { showToast("Chưa tìm thấy file TFTEoGStats.json") }
            return
        }

        let modDate = attrs[.modificationDate] as? Date
        if silent, let modDate, modDate == lastEoGModDate {
            return
        }
        lastEoGModDate = modDate

        guard let data = try? Data(contentsOf: url),
              let report = PostGameAnalyzer.parseEoGFile(
                data: data,
                preferredRiotName: preferredRiotName,
                activePlaybook: activePlaybook,
                timeline: currentMatchTimeline,
                db: db
              ) else {
            if !silent { showToast("Không đọc được dữ liệu TFTEoGStats.json") }
            return
        }

        if report.id == lastEoGGameId && silent {
            return
        }
        lastEoGGameId = report.id
        postGameHistory.removeAll { $0.id == report.id }
        postGameHistory.insert(report, at: 0)
        PostGameAnalyzer.saveHistory(postGameHistory)
        refreshPostGameCaches()

        if !silent || !postGameHistory.isEmpty {
            showToast("🏁 Đã chấm điểm ván đấu: Top \(report.placement) • Hạng \(report.grade)")
        }
    }

    public func openHub(section: Int = 0) {
        hubSection = section
        if section == 0 && editingPlaybook == nil {
            editingPlaybook = activePlaybook
        }
        onRequestOpenHub?(section)
    }

    public func copyTeamCode(for stageBoard: PlaybookStageBoard) {
        let code = TeamCodeCodec.encode(unitApis: stageBoard.unitApis, snapshot: db.snapshot)
        copyRawCode(code, label: stageBoard.title)
    }

    public func copySmartTeamCode() {
        let apis = currentBuyPlan.smartPlannerUnitApis.isEmpty
            ? (activePlaybook.stages.last?.unitApis ?? [])
            : currentBuyPlan.smartPlannerUnitApis
        let code = TeamCodeCodec.encode(unitApis: apis, snapshot: db.snapshot)
        copyRawCode(code, label: "Thông Minh \(apis.count) ô (Bàn + Kẹp & Để dành)")
    }

    public func copyFinalCompTeamCode() {
        let apis = activePlaybook.stages.last?.unitApis ?? []
        let code = TeamCodeCodec.encode(unitApis: apis, snapshot: db.snapshot)
        copyRawCode(code, label: "Đội hình Đích cuối trận")
    }

    public func copyAltOpenerTeamCode(_ alt: AltOpenerBoard) {
        let code = TeamCodeCodec.encode(unitApis: alt.unitApis, snapshot: db.snapshot)
        copyRawCode(code, label: "Khung phụ \(alt.label)")
    }

    public func copyRawCode(_ code: String, label: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)
        showToast("Đã chép mã: \(label)")
    }

    public func toggleUnlockDone(_ api: String) {
        if completedUnlockApis.contains(api) {
            completedUnlockApis.remove(api)
        } else {
            completedUnlockApis.insert(api)
        }
    }

    public func requestPermissionAndOpenSettings() {
        hasScreenPermission = ScreenVisionService.requestScreenCapturePermission()
        if !hasScreenPermission,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    public func switchToEasyRecommendedComp() {
        if let easyPB = playbooks.first(where: { $0.difficulty(db: db) == .easy }) {
            activatePlaybook(id: easyPB.id, alsoCopyCode: true)
            return
        }
        if let easyComp = db.snapshot.comps.first(where: { $0.difficulty(db: db) == .easy }) {
            useMetaCompImmediately(easyComp)
        }
    }

    private func effectiveSpatialFrame() -> CGRect? {
        guard shouldShowSpatialPanel else { return nil }
        if let frame = targetGameCocoaFrame { return frame }
        if isCalibratingHUD { return NSScreen.main?.frame }
        return nil
    }

    // MARK: - OCR Scan & Live Geometry Refinement

    private func refreshPostGameCaches() {
        matchAnalyticsSummary = PostGameAnalyzer.analyticsSummary()
        personalStatsProfile = PostGameAnalyzer.personalProfile(from: postGameHistory, limit: nil)
        recentPersonalStatsProfile = PostGameAnalyzer.personalProfile(from: postGameHistory, limit: 20)
    }

    private func checkPostGameStatsIfNeededSilent() {
        let url = PostGameAnalyzer.defaultEoGFileURL
        let prevMod = lastEoGModDate
        let prevGameId = lastEoGGameId
        let prefName = preferredRiotName
        let pb = activePlaybook
        let timeline = currentMatchTimeline
        let database = db

        Task.detached(priority: .utility) { [weak self] in
            guard FileManager.default.fileExists(atPath: url.path),
                  let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else {
                return
            }
            let modDate = attrs[.modificationDate] as? Date
            if let modDate, modDate == prevMod {
                return
            }
            guard let data = try? Data(contentsOf: url),
                  let report = PostGameAnalyzer.parseEoGFile(
                    data: data,
                    preferredRiotName: prefName,
                    activePlaybook: pb,
                    timeline: timeline,
                    db: database
                  ) else {
                return
            }
            if report.id == prevGameId {
                await MainActor.run { [weak self] in
                    self?.lastEoGModDate = modDate
                }
                return
            }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.lastEoGModDate = modDate
                self.lastEoGGameId = report.id
                self.postGameHistory.removeAll { $0.id == report.id }
                self.postGameHistory.insert(report, at: 0)
                PostGameAnalyzer.saveHistory(self.postGameHistory)
                self.refreshPostGameCaches()
                if !self.postGameHistory.isEmpty {
                    self.showToast("Đã chấm điểm ván đấu: Top \(report.placement) • Hạng \(report.grade)")
                }
            }
        }
    }

    public func performSingleScan() async {
        scanCycleCounter += 1
        if !hasScreenPermission || scanCycleCounter % 15 == 1 {
            let perm = ScreenVisionService.hasScreenCapturePermission()
            if hasScreenPermission != perm {
                hasScreenPermission = perm
            }
        }
        if scanCycleCounter % 5 == 0 {
            checkPostGameStatsIfNeededSilent()
            checkLiveLobbyLogIfNeeded()
        }

        let skipAugScan = (telemetry.stage != nil && dismissedAugmentsForStage == telemetry.stage?.label)
        if demoController.isVisible, let cgImg = demoController.captureRenderedCGImage() {
            let demoFrame = demoController.contentScreenFrame()
            let service = visionService
            let curState = visionScanState
            if let res = try? await Task.detached(priority: .utility, operation: {
                try service.recognizeHUDAdaptive(
                    from: cgImg,
                    sourceName: "Mô phỏng ĐTCL (Vision OCR)",
                    state: curState,
                    skipAugmentCenterScan: skipAugScan
                )
            }).value {
                visionScanState = res.updatedState
                if res.skippedOCR {
                    updateSpatialTargetFrame(demoFrame)
                } else {
                    applyScannedTelemetry(res.telemetry, targetFrame: demoFrame)
                }
                return
            }
        }

        guard hasScreenPermission else {
            updateSpatialTargetFrame(nil)
            return
        }
        let allowFallback = allowFullScreenFallback
        if let liveScan = try? await visionService.captureAndRecognizeLiveTFTAdaptive(
            allowFullDisplayFallback: allowFallback,
            state: visionScanState,
            skipAugmentCenterScan: skipAugScan
        ) {
            visionScanState = liveScan.updatedState
            if liveScan.skippedOCR {
                updateSpatialTargetFrame(liveScan.targetCocoaFrame)
            } else {
                applyScannedTelemetry(liveScan.telemetry, targetFrame: liveScan.targetCocoaFrame)
            }
        } else {
            isCombatPhaseLikely = false
            updateSpatialTargetFrame(nil)
        }
    }

    private func updateSpatialTargetFrame(_ frame: CGRect?) {
        if targetGameCocoaFrame != frame {
            targetGameCocoaFrame = frame
            if let frame {
                let targetKey = HUDCalibrationProfile.resolutionKey(
                    winW: Double(frame.width),
                    winH: Double(frame.height),
                    uiScale: unrealUIScale
                )
                if calibrationProfile.resolutionKey != targetKey {
                    calibrationProfile = HUDCalibrationStore.loadProfile(
                        winW: Double(frame.width),
                        winH: Double(frame.height),
                        uiScale: unrealUIScale
                    )
                }
            }
        }
        refreshSpatialOverlayVisibility()
    }

    private func applyScannedTelemetry(_ incoming: GameTelemetry, targetFrame: CGRect?) {
        let prevStage = telemetry.stage
        var merged = incoming
        if merged.stage == nil { merged.stage = telemetry.stage }
        if merged.playerHP == nil { merged.playerHP = telemetry.playerHP }
        if merged.level == nil { merged.level = telemetry.level }
        if merged.gold == nil { merged.gold = telemetry.gold }

        let shopVisibleInFrame = !incoming.shopUnits.isEmpty || incoming.detectedShopBounds != nil
        let prevCombat = isCombatPhaseLikely
        let nextCombat = autoDimInCombat && targetFrame != nil && !shopVisibleInFrame && incoming.matchedAugments.isEmpty
        if prevCombat != nextCombat {
            isCombatPhaseLikely = nextCombat
            if autoCollapseInCombat && nextCombat != isCollapsed {
                isCollapsed = nextCombat
                onCollapseChanged?(nextCombat)
            }
        }

        if merged.isSemanticallyEqual(to: telemetry) {
            updateSpatialTargetFrame(targetFrame)
            return
        }

        if merged.stage != prevStage {
            dismissedAugmentsForStage = nil
            if let st = merged.stage {
                let enteringStageOne = (st.label == "1-1" || st.label == "1-2") && (prevStage?.major != 1)
                if enteringStageOne {
                    currentMatchTimeline.removeAll()
                    ownedCarryCopies = 0
                    contestedCarryCopies = 0
                    ownedUnitApis.removeAll()
                    resetLobbyTracker()
                    if enableMatchFoundAlert {
                        NSSound(named: NSSound.Name("Glass"))?.play()
                        showToast("🔔 Đã vào trận ĐTCL (\(st.label)) — Chúc bạn Top 1!")
                    }
                } else if st.major == 2 && st.minor == 1 && (prevStage?.major ?? 0) >= 4 {
                    currentMatchTimeline.removeAll()
                    ownedCarryCopies = 0
                    contestedCarryCopies = 0
                    ownedUnitApis.removeAll()
                }
                currentMatchTimeline.append(
                    MatchRoundSample(stageLabel: st.label, hp: merged.playerHP, level: merged.level, gold: merged.gold)
                )
            }
        }

        let hadAugs = !self.recommendation.augmentAdvices.isEmpty
        self.telemetry = merged
        let rec = engine.evaluate(
            telemetry: merged,
            playbook: activePlaybook,
            ownedCarryCopies: ownedCarryCopies,
            contestedCarryCopies: effectiveContestedCarryCopies
        )
        if self.recommendation != rec {
            self.recommendation = rec
        }
        updateSpatialTargetFrame(targetFrame)

        if merged.stage != prevStage {
            self.selectedStageBoardIndex = rec.recommendedStageIndex
        }
        refreshCurrentBuyPlan()
        if hadAugs != !rec.augmentAdvices.isEmpty || merged.stage != prevStage {
            onLayoutHeightChanged?()
        }

        if let logPath {
            let augStr = rec.augmentAdvices.map { "\($0.record.nameVI)[\($0.record.tier)]" }.joined(separator: ", ")
            let shopStr = rec.highlightedShopUnits.map(\.nameVI).joined(separator: ", ")
            let line = "[\(ISO8601DateFormatter().string(from: Date()))] pb=\(activePlaybook.title) style=\(activePlaybook.playstyle.rawValue) stage=\(merged.stage?.label ?? "-") hp=\(merged.playerHP.map(String.init) ?? "-") lv=\(merged.level.map(String.init) ?? "-") gold=\(merged.gold.map(String.init) ?? "-") signal=\(rec.tempoSignal.rawValue) augs=[\(augStr)] buyShop=[\(shopStr)]\n"
            if let data = line.data(using: .utf8) {
                if FileManager.default.fileExists(atPath: logPath),
                   let fh = try? FileHandle(forWritingTo: URL(fileURLWithPath: logPath)) {
                    _ = try? fh.seekToEnd()
                    try? fh.write(contentsOf: data)
                    try? fh.close()
                } else {
                    try? data.write(to: URL(fileURLWithPath: logPath))
                }
            }
        }
    }

    public func showToast(_ msg: String) {
        toastMessage = msg
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if self.toastMessage == msg {
                self.toastMessage = nil
            }
        }
    }

    private static func formatSyncSummary(snapshot: MetaSnapshot) -> String {
        let setNum = snapshot.tftSet.replacingOccurrences(of: "TFTSet", with: "Mùa ")
        let mCount = NumberFormatter.localizedString(from: NSNumber(value: snapshot.totalMatchesAnalyzed), number: .decimal)
        return "\(setNum) • \(snapshot.comps.count) Đội hình • \(snapshot.units.count) Tướng • \(snapshot.items.count) Đồ • \(snapshot.augments.count) Lõi (\(mCount) trận)"
    }
}
