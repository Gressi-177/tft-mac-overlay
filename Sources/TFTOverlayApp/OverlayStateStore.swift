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
    @Published public var selectedStageBoardIndex: Int = 0
    @Published public var completedUnlockApis: Set<String> = []
    @Published public var dismissedAugmentsForStage: String? = nil

    // Live Telemetry & Coach Output
    @Published public var telemetry: GameTelemetry
    @Published public var recommendation: CoachRecommendation

    // Sync & UI State
    @Published public var isSyncingMeta: Bool = false
    @Published public var syncStatusText: String = ""
    @Published public var isCollapsed: Bool = false
    @Published public var enableSpatialOverlay: Bool = true
    @Published public var targetGameCocoaFrame: CGRect? = nil
    @Published public var panelOpacity: Double = 0.95
    @Published public var overlayMode: Int = 0 // 0 = Chiến thuật, 1 = Tra nhanh
    @Published public var quickSearchQuery: String = ""
    @Published public var hasScreenPermission: Bool
    @Published public var allowFullScreenFallback: Bool = false
    @Published public var toastMessage: String? = nil

    // Hub Navigation State
    @Published public var hubSection: Int = 1 // Default to visual Top Meta Comps!
    @Published public var editingPlaybook: UserPlaybook? = nil

    public var onLayoutHeightChanged: (() -> Void)?
    public var onCollapseChanged: ((Bool) -> Void)?
    public var onRequestOpenHub: ((Int) -> Void)?
    public var onSpatialFrameChanged: ((CGRect?) -> Void)?

    private var pollingTask: Task<Void, Never>?
    private var autoSyncTask: Task<Void, Never>?
    private let logPath: String?

    public var activePlaybook: UserPlaybook {
        playbooks.first(where: { $0.id == activePlaybookId }) ?? playbooks[0]
    }

    public init(db: MetaDatabase, logPath: String? = nil) {
        self.db = db
        self.engine = CoachEngine(db: db)
        self.visionService = ScreenVisionService(engine: engine)
        self.demoController = DemoSimulatorController(snapshot: db.snapshot)
        self.logPath = logPath

        let loadedPlaybooks = PlaybookStore.loadOrSeedDefault(snapshot: db.snapshot)
        self.playbooks = loadedPlaybooks
        self.activePlaybookId = loadedPlaybooks[0].id

        let initialTelemetry = GameTelemetry(sourceName: "Đang chờ cửa sổ ĐTCL...")
        self.telemetry = initialTelemetry
        self.recommendation = engine.evaluate(telemetry: initialTelemetry, playbook: loadedPlaybooks[0])
        self.hasScreenPermission = ScreenVisionService.hasScreenCapturePermission()
        self.syncStatusText = Self.formatSyncSummary(snapshot: db.snapshot)
    }

    public func startBackgroundLoops(enableAutoMetaSync: Bool = true) {
        pollingTask?.cancel()
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.performSingleScan()
                try? await Task.sleep(nanoseconds: 1_200_000_000)
            }
        }

        if enableAutoMetaSync {
            autoSyncTask?.cancel()
            autoSyncTask = Task { [weak self] in
                // Refresh live Meta data shortly after launch and every 2 hours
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
            self.db = newDB
            self.engine = CoachEngine(db: newDB)
            self.visionService = ScreenVisionService(engine: self.engine)
            self.demoController.rebuildScenarios(snapshot: freshSnapshot)
            self.recommendation = self.engine.evaluate(telemetry: self.telemetry, playbook: self.activePlaybook)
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

    // MARK: - Playbook Management (Multi-Strategy CRUD)

    public func activatePlaybook(id: String, alsoCopyCode: Bool = false) {
        guard playbooks.contains(where: { $0.id == id }) else { return }
        activePlaybookId = id
        selectedStageBoardIndex = 0
        completedUnlockApis.removeAll()
        recommendation = engine.evaluate(telemetry: telemetry, playbook: activePlaybook)
        selectedStageBoardIndex = recommendation.recommendedStageIndex
        onSpatialFrameChanged?(enableSpatialOverlay ? targetGameCocoaFrame : nil)
        if alsoCopyCode, let stg = activePlaybook.stages.indices.contains(selectedStageBoardIndex) ? activePlaybook.stages[selectedStageBoardIndex] : activePlaybook.stages.first {
            let code = TeamCodeCodec.encode(unitApis: stg.unitApis, snapshot: db.snapshot)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(code, forType: .string)
            showToast("Đã bật bài & Chép mã vào Clipboard!")
        } else {
            showToast("Đang đánh: \(activePlaybook.title)")
        }
        onLayoutHeightChanged?()
    }

    public func useMetaCompImmediately(_ comp: MetaCompRecord) {
        if let existing = playbooks.first(where: { $0.title == comp.title }) {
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

    // MARK: - Overlay Actions & OCR Loop

    public func toggleCollapsed() {
        isCollapsed.toggle()
        onCollapseChanged?(isCollapsed)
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

    public func performSingleScan() async {
        hasScreenPermission = ScreenVisionService.hasScreenCapturePermission()

        if demoController.isVisible, let cgImg = demoController.captureRenderedCGImage() {
            let demoFrame = demoController.contentScreenFrame()
            let service = visionService
            if let parsed = try? await Task.detached(priority: .userInitiated, operation: {
                try service.recognizeHUD(from: cgImg, sourceName: "Mô phỏng ĐTCL (Vision OCR)")
            }).value {
                applyScannedTelemetry(parsed, targetFrame: demoFrame)
                return
            }
        }

        guard hasScreenPermission else {
            updateSpatialTargetFrame(nil)
            return
        }
        let allowFallback = allowFullScreenFallback
        if let liveScan = try? await visionService.captureAndRecognizeLiveTFT(allowFullDisplayFallback: allowFallback) {
            applyScannedTelemetry(liveScan.telemetry, targetFrame: liveScan.targetCocoaFrame)
        } else {
            updateSpatialTargetFrame(nil)
        }
    }

    private func updateSpatialTargetFrame(_ frame: CGRect?) {
        let effective = enableSpatialOverlay ? frame : nil
        if targetGameCocoaFrame != frame {
            targetGameCocoaFrame = frame
        }
        onSpatialFrameChanged?(effective)
    }

    private func applyScannedTelemetry(_ incoming: GameTelemetry, targetFrame: CGRect?) {
        updateSpatialTargetFrame(targetFrame)
        let prevStage = telemetry.stage
        var merged = incoming
        if merged.stage == nil { merged.stage = telemetry.stage }
        if merged.playerHP == nil { merged.playerHP = telemetry.playerHP }
        if merged.level == nil { merged.level = telemetry.level }
        if merged.gold == nil { merged.gold = telemetry.gold }

        if merged.stage != prevStage {
            dismissedAugmentsForStage = nil
        }

        let hadAugs = !self.recommendation.augmentAdvices.isEmpty
        self.telemetry = merged
        let rec = engine.evaluate(telemetry: merged, playbook: activePlaybook)
        self.recommendation = rec
        if merged.stage != prevStage {
            self.selectedStageBoardIndex = rec.recommendedStageIndex
        }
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
            try? await Task.sleep(nanoseconds: 2_000_000_000)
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
