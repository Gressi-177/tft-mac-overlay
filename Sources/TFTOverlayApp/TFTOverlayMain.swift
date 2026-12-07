import AppKit
import SwiftUI
import TFTDomain

@MainActor
private final class AutoSizingOverlayHostingView<Content: View>: NSHostingView<Content> {
    var onIntrinsicSizeChanged: ((NSSize) -> Void)?
    private var notifyScheduled: Bool = false

    required init(rootView: Content) {
        super.init(rootView: rootView)
        self.sizingOptions = [.intrinsicContentSize]
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        scheduleNotify()
    }

    func scheduleNotify() {
        guard !notifyScheduled else { return }
        notifyScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.notifyScheduled = false
            self.layoutSubtreeIfNeeded()
            let sz = self.fittingSize
            if sz.width > 50 && sz.height > 30 {
                self.onIntrinsicSizeChanged?(sz)
            }
        }
    }
}

@MainActor
final class OverlayAppDelegate: NSObject, NSApplicationDelegate {
    private var panel: FloatingOverlayPanel?
    private var hostingView: AutoSizingOverlayHostingView<OverlayRootView>?
    private var spatialPanel: SpatialOverlayPanel?
    private var spatialHostingView: NSHostingView<SpatialOverlayRootView>?
    private var quickPaletteController: QuickCommandPaletteController?
    private var hubController: MetaHubWindowController?
    private var statusItem: NSStatusItem?
    private var store: OverlayStateStore?
    private var panelMoveObserver: Any?

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let store else { return }
        var handledAny = false
        for url in urls {
            if store.handleDeepLink(url) {
                handledAny = true
            }
        }
        if handledAny {
            panel?.orderFrontRegardless()
        }
    }

    private static let savedOriginXKey = "tft.overlay.savedOriginX"
    private static let savedOriginYKey = "tft.overlay.savedOriginY"

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        if let hIdx = args.firstIndex(of: "--headless-verify-2k"), hIdx + 2 < args.count {
            NSApp.setActivationPolicy(.prohibited)
            runHeadless2KVerification(augOutPath: args[hIdx + 1], shopOutPath: args[hIdx + 2])
            return
        }
        if let oIdx = args.firstIndex(of: "--headless-verify-overlay"), oIdx + 2 < args.count {
            NSApp.setActivationPolicy(.prohibited)
            runHeadlessOverlayVerification(tab0OutPath: args[oIdx + 1], tab1OutPath: args[oIdx + 2])
            return
        }

        NSApp.setActivationPolicy(.accessory)
        var logPath: String? = nil
        if let idx = args.firstIndex(of: "--log"), idx + 1 < args.count {
            logPath = args[idx + 1]
        }

        do {
            let db = try MetaDatabase.loadBestAvailable()
            let stateStore = OverlayStateStore(db: db, logPath: logPath)
            self.store = stateStore

            let hub = MetaHubWindowController(store: stateStore)
            self.hubController = hub

            let quickPalette = QuickCommandPaletteController(store: stateStore)
            self.quickPaletteController = quickPalette
            stateStore.onQuickSearchVisibilityChanged = { [weak quickPalette] visible in
                quickPalette?.setVisible(visible)
            }

            let host = AutoSizingOverlayHostingView(rootView: OverlayRootView(store: stateStore))
            self.hostingView = host

            host.layoutSubtreeIfNeeded()
            let fitted = host.fittingSize
            let screenRect = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            let w = max(428, fitted.width)
            let h = max(130, fitted.height)

            // Default to Top-Left so TFT's right-side 8-player HP scoreboard is never covered;
            // restore saved user-dragged coordinates when inside visible desktop bounds.
            let defaults = UserDefaults.standard
            let defaultOrigin = NSPoint(x: screenRect.minX + 14, y: max(screenRect.minY + 12, screenRect.maxY - h - 14))
            let initialOrigin: NSPoint = {
                if defaults.object(forKey: Self.savedOriginXKey) != nil,
                   defaults.object(forKey: Self.savedOriginYKey) != nil {
                    let sx = defaults.double(forKey: Self.savedOriginXKey)
                    let sy = defaults.double(forKey: Self.savedOriginYKey)
                    let candidate = NSRect(x: sx, y: sy, width: w, height: h)
                    let onAnyScreen = NSScreen.screens.contains { $0.visibleFrame.intersects(candidate.insetBy(dx: 40, dy: 24)) }
                    if onAnyScreen {
                        return NSPoint(x: sx, y: sy)
                    }
                }
                return defaultOrigin
            }()
            let initialRect = NSRect(origin: initialOrigin, size: NSSize(width: w, height: h))

            let overlayPanel = FloatingOverlayPanel(contentRect: initialRect)
            overlayPanel.contentView = host
            host.onIntrinsicSizeChanged = { [weak overlayPanel] sz in
                overlayPanel?.updateSizePreservingTopRight(
                    width: sz.width,
                    height: sz.height,
                    animated: false
                )
            }
            overlayPanel.orderFrontRegardless()
            self.panel = overlayPanel
            host.scheduleNotify()

            self.panelMoveObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didMoveNotification,
                object: overlayPanel,
                queue: .main
            ) { [weak overlayPanel] _ in
                Task { @MainActor in
                    guard let frame = overlayPanel?.frame else { return }
                    UserDefaults.standard.set(Double(frame.origin.x), forKey: Self.savedOriginXKey)
                    UserDefaults.standard.set(Double(frame.origin.y), forKey: Self.savedOriginYKey)
                }
            }

            stateStore.onSnapCornerRequested = { [weak overlayPanel] left in
                overlayPanel?.snapToCorner(left: left)
            }

            // Click-through Spatial AR Overlay Panel (aligned 1:1 with live TFT window)
            let spHost = NSHostingView(rootView: SpatialOverlayRootView(store: stateStore))
            self.spatialHostingView = spHost
            let spPanel = SpatialOverlayPanel(contentRect: NSRect(x: 0, y: 0, width: 1020, height: 630))
            spPanel.contentView = spHost
            self.spatialPanel = spPanel

            stateStore.onSpatialFrameChanged = { [weak self] targetRect in
                guard let self, let spPanel = self.spatialPanel else { return }
                if let rect = targetRect, rect.width >= 320, rect.height >= 240 {
                    if spPanel.frame != rect {
                        spPanel.setFrame(rect, display: true, animate: false)
                    }
                    if !spPanel.isVisible {
                        spPanel.orderFrontRegardless()
                    }
                    if self.panel?.isVisible == false {
                        self.panel?.orderFrontRegardless()
                    }
                } else {
                    if spPanel.isVisible {
                        spPanel.orderOut(nil)
                    }
                }
            }

            stateStore.onGhostModeChanged = { [weak self] enabled in
                self?.panel?.setGhostMode(enabled)
            }

            stateStore.onCalibrationModeChanged = { [weak self] calibrating in
                guard let self else { return }
                self.spatialPanel?.setInteractive(calibrating)
                if calibrating {
                    let frame = stateStore.targetGameCocoaFrame ?? NSScreen.main?.frame
                    if let frame {
                        self.spatialPanel?.setFrame(frame, display: true, animate: false)
                        self.spatialPanel?.orderFrontRegardless()
                    }
                }
            }

            let resizeToFit: @MainActor () -> Void = { [weak self] in
                guard let self, let panel = self.panel, let host = self.hostingView else { return }
                host.layoutSubtreeIfNeeded()
                let target = host.fittingSize
                if target.width > 50 && target.height > 30 {
                    panel.updateSizePreservingTopRight(
                        width: target.width,
                        height: target.height,
                        animated: false
                    )
                }
            }

            stateStore.onCollapseChanged = { [weak host] _ in
                host?.scheduleNotify()
            }

            stateStore.onLayoutHeightChanged = { [weak host] in
                host?.scheduleNotify()
            }

            stateStore.onRequestOpenHub = { [weak hub] _ in
                hub?.showWindow()
            }

            let isVerifyRun = args.contains("--verify-demo")
            if !isVerifyRun {
                setupMenuBarItem()

                GlobalHotKeyManager.shared.register(
                    onToggle: { [weak self] in
                        guard let self, let panel = self.panel, let store = self.store else { return }
                        if !panel.isVisible {
                            panel.orderFrontRegardless()
                        } else {
                            store.toggleCollapsed()
                        }
                    },
                    onScan: { [weak stateStore] in
                        Task {
                            await stateStore?.performSingleScan()
                            resizeToFit()
                        }
                    },
                    onOpenHub: { [weak stateStore] in
                        stateStore?.openHub(section: 1)
                    },
                    onToggleGhost: { [weak stateStore] in
                        stateStore?.toggleGhostMode()
                    },
                    onToggleCalib: { [weak stateStore] in
                        stateStore?.toggleCalibrationMode()
                    },
                    onToggleQuickSearch: { [weak stateStore] in
                        stateStore?.toggleQuickSearch()
                    }
                )
            }

            stateStore.startBackgroundLoops(enableAutoMetaSync: !isVerifyRun)

            if isVerifyRun {
                runAutomatedVerification(args: args, stateStore: stateStore, overlayPanel: overlayPanel, resizeToFit: resizeToFit)
            } else if args.contains("--open-hub") {
                stateStore.openHub(section: 1)
            }
        } catch {
            fputs("Failed to initialize TFTOverlay: \(error)\n", stderr)
            NSApp.terminate(nil)
        }
    }

    private func setupMenuBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let img = NSImage(systemSymbolName: "square.grid.2x2.fill", accessibilityDescription: "TFT Overlay")
        img?.isTemplate = true
        item.button?.image = img
        item.button?.imagePosition = .imageLeading
        item.button?.title = " TFT"
        let menu = NSMenu()
        menu.addItem(withTitle: "Tra Nhanh Tướng / Đồ / Nổ Hũ (⌥K)", action: #selector(menuToggleQuickSearch), keyEquivalent: "")
        menu.addItem(withTitle: "Ẩn / Thu gọn Overlay (⌥T)", action: #selector(menuToggleOverlay), keyEquivalent: "")
        menu.addItem(withTitle: "Bật / Tắt Xuyên chuột Panel (⌥G)", action: #selector(menuToggleGhost), keyEquivalent: "")
        menu.addItem(withTitle: "Căn Khung 3 Lõi Nâng Cấp (⌥C)", action: #selector(menuToggleCalib), keyEquivalent: "")
        menu.addItem(withTitle: "Bật / Tắt Đè Badge Lên 3 Lõi", action: #selector(menuToggleSpatial), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Kho Đội Hình Meta & Bài Tủ (⌥M)", action: #selector(menuOpenHub), keyEquivalent: "")
        menu.addItem(withTitle: "AI Gợi Bài Theo Đồ 2-1 (Flex)", action: #selector(menuOpenFlex), keyEquivalent: "")
        menu.addItem(withTitle: "Phân Tích Ván Đấu Sau Trận", action: #selector(menuOpenPostGame), keyEquivalent: "")
        menu.addItem(withTitle: "Bản Quyền Pro & Tài Khoản", action: #selector(menuOpenProLicense), keyEquivalent: "")
        menu.addItem(withTitle: "Cập Nhật Dữ Liệu Meta", action: #selector(menuSyncMeta), keyEquivalent: "")
        menu.addItem(withTitle: "Cửa Sổ Test Vision OCR", action: #selector(menuToggleDemo), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Thoát TFT Overlay", action: #selector(menuQuit), keyEquivalent: "q")
        menu.items.forEach { $0.target = self }
        item.menu = menu
        self.statusItem = item
    }

    @objc private func menuToggleQuickSearch() { store?.toggleQuickSearch() }

    @objc private func menuToggleOverlay() {
        guard let panel, let store else { return }
        if !panel.isVisible { panel.orderFrontRegardless() }
        else { store.toggleCollapsed() }
    }

    @objc private func menuToggleGhost() { store?.toggleGhostMode() }
    @objc private func menuToggleCalib() { store?.toggleCalibrationMode() }

    @objc private func menuToggleSpatial() {
        guard let store else { return }
        store.enableSpatialOverlay.toggle()
        store.refreshSpatialOverlayVisibility()
    }

    @objc private func menuOpenHub() { store?.openHub(section: 1) }
    @objc private func menuOpenFlex() { store?.openHub(section: 5) }
    @objc private func menuOpenPostGame() {
        store?.reloadPostGameStatsFromDisk(silent: true)
        store?.openHub(section: 6)
    }
    @objc private func menuOpenProLicense() { store?.openHub(section: 7) }
    @objc private func menuSyncMeta() { Task { await store?.syncLatestMetaNow(silent: false) } }
    @objc private func menuToggleDemo() {
        guard let store else { return }
        if store.demoController.isVisible { store.demoController.closeWindow() }
        else { store.demoController.showWindow() }
    }
    @objc private func menuQuit() { NSApp.terminate(nil) }

    private func runAutomatedVerification(
        args: [String],
        stateStore: OverlayStateStore,
        overlayPanel: FloatingOverlayPanel,
        resizeToFit: @escaping @MainActor () -> Void
    ) {
        Task { @MainActor in
            stateStore.demoController.showWindow()
            stateStore.openHub(section: 1)
            stateStore.activatePlaybook(id: stateStore.playbooks[0].id)

            // Early game check (2-1)
            stateStore.demoController.activeScenarioIndex = 0
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await stateStore.performSingleScan()
            try? await Task.sleep(nanoseconds: 500_000_000)
            if let saIdx = args.firstIndex(of: "--spatial-aug-screenshot"), saIdx + 1 < args.count {
                Self.saveCompositePNG(
                    baseView: stateStore.demoController.window?.contentView,
                    stateStore: stateStore,
                    to: args[saIdx + 1]
                )
            }
            if let eIdx = args.firstIndex(of: "--early-screenshot"), eIdx + 1 < args.count {
                stateStore.dismissedAugmentsForStage = "2-1"
                stateStore.selectOverlayTab(0) // Compact 2-row Pinned Bar
                try? await Task.sleep(nanoseconds: 350_000_000)
                resizeToFit()
                try? await Task.sleep(nanoseconds: 250_000_000)
                Self.saveViewPNG(view: overlayPanel.contentView, to: args[eIdx + 1])
            }

            // Smart Item Tray Drawer check
            if let mIdx = args.firstIndex(of: "--mid-screenshot"), mIdx + 1 < args.count {
                stateStore.selectOverlayTab(2) // Smart Item Tray drawer
                try? await Task.sleep(nanoseconds: 350_000_000)
                resizeToFit()
                try? await Task.sleep(nanoseconds: 250_000_000)
                Self.saveViewPNG(view: overlayPanel.contentView, to: args[mIdx + 1])
            }

            // Final Pinned Comp + 4x7 Honeycomb check (5-1 Lv.10)
            stateStore.demoController.activeScenarioIndex = 3
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            await stateStore.performSingleScan()
            if stateStore.activeOverlayTab != 1 {
                stateStore.selectOverlayTab(1) // Honeycomb 4x7 Drawer
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
            resizeToFit()
            try? await Task.sleep(nanoseconds: 300_000_000)

            if let ssIdx = args.firstIndex(of: "--spatial-shop-screenshot"), ssIdx + 1 < args.count {
                Self.saveCompositePNG(
                    baseView: stateStore.demoController.window?.contentView,
                    stateStore: stateStore,
                    to: args[ssIdx + 1]
                )
            }

            if let sIdx = args.firstIndex(of: "--screenshot"), sIdx + 1 < args.count {
                Self.saveViewPNG(view: overlayPanel.contentView, to: args[sIdx + 1])
            }
            if let hIdx = args.firstIndex(of: "--hub-screenshot"), hIdx + 1 < args.count {
                if let hubWin = NSApp.windows.first(where: { $0.title.contains("Kho Đội Hình") }) {
                    Self.saveViewPNG(view: hubWin.contentView, to: args[hIdx + 1])
                }
            }
            if let bIdx = args.firstIndex(of: "--builder-screenshot"), bIdx + 1 < args.count {
                stateStore.openHub(section: 0)
                try? await Task.sleep(nanoseconds: 700_000_000)
                if let hubWin = NSApp.windows.first(where: { $0.title.contains("Kho Đội Hình") }) {
                    Self.saveViewPNG(view: hubWin.contentView, to: args[bIdx + 1])
                }
            }

            if args.contains("--auto-exit") {
                NSApp.terminate(nil)
            }
        }
    }

    private static func saveViewPNG(view: NSView?, to path: String) {
        guard let view else { return }
        let bounds = view.bounds
        guard bounds.width > 10, bounds.height > 10,
              let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else { return }
        view.cacheDisplay(in: bounds, to: rep)
        if let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: path))
        }
    }

    @MainActor
    private static func saveCompositePNG(baseView: NSView?, stateStore: OverlayStateStore, to path: String) {
        guard let baseView else { return }
        baseView.layoutSubtreeIfNeeded()
        let bounds = baseView.bounds
        guard bounds.width > 10, bounds.height > 10,
              let baseRep = baseView.bitmapImageRepForCachingDisplay(in: bounds) else { return }
        baseView.cacheDisplay(in: bounds, to: baseRep)

        let renderer = ImageRenderer(
            content: SpatialOverlayRootView(store: stateStore)
                .frame(width: bounds.width, height: bounds.height)
        )
        renderer.scale = 2.0

        let composite = NSImage(size: bounds.size)
        composite.lockFocus()
        let baseImg = NSImage(size: bounds.size)
        baseImg.addRepresentation(baseRep)
        baseImg.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1.0)
        if let overImg = renderer.nsImage {
            overImg.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1.0)
        }
        composite.unlockFocus()

        if let tiff = composite.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: path))
        }
    }

    @MainActor
    private func runHeadless2KVerification(augOutPath: String, shopOutPath: String) {
        Task { @MainActor in
            do {
                let db = try MetaDatabase.loadBestAvailable()
                let store = OverlayStateStore(db: db)
                store.activatePlaybook(id: store.playbooks[0].id)
                let size = CGSize(width: 2560, height: 1440)

                for (scenarioIdx, outPath) in [(0, augOutPath), (3, shopOutPath)] {
                    store.demoController.activeScenarioIndex = scenarioIdx
                    let simRenderer = ImageRenderer(
                        content: DemoSimulatorView(controller: store.demoController)
                            .frame(width: size.width, height: size.height)
                    )
                    simRenderer.scale = 1.0
                    guard let cgImg = simRenderer.cgImage,
                          let baseImg = simRenderer.nsImage else { continue }

                    let parsed = try store.visionService.recognizeHUD(from: cgImg, sourceName: "Headless2K")
                    store.calibrationProfile = HUDGeometryResolver.refine(
                        profile: HUDCalibrationProfile.unrealDefault(winW: size.width, winH: size.height, uiScale: 1.0),
                        telemetry: parsed,
                        winW: size.width,
                        winH: size.height
                    )
                    store.telemetry = parsed
                    store.recommendation = store.engine.evaluate(telemetry: parsed, playbook: store.activePlaybook)

                    let overRenderer = ImageRenderer(
                        content: SpatialOverlayRootView(store: store)
                            .frame(width: size.width, height: size.height)
                    )
                    overRenderer.scale = 1.0

                    let bounds = NSRect(origin: .zero, size: size)
                    let composite = NSImage(size: size)
                    composite.lockFocus()
                    baseImg.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1.0)
                    overRenderer.nsImage?.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1.0)
                    composite.unlockFocus()

                    if let tiff = composite.tiffRepresentation,
                       let rep = NSBitmapImageRep(data: tiff),
                       let png = rep.representation(using: .png, properties: [:]) {
                        try png.write(to: URL(fileURLWithPath: outPath))
                    }
                }
            } catch {
                fputs("Headless 2K verify error: \(error)\n", stderr)
            }
            NSApp.terminate(nil)
        }
    }

    @MainActor
    private func runHeadlessOverlayVerification(tab0OutPath: String, tab1OutPath: String) {
        Task { @MainActor in
            do {
                let db = try MetaDatabase.loadBestAvailable()
                let store = OverlayStateStore(db: db)
                store.activatePlaybook(id: store.playbooks[0].id)
                let host = AutoSizingOverlayHostingView(rootView: OverlayRootView(store: store))
                host.layoutSubtreeIfNeeded()
                let offWin = FloatingOverlayPanel(contentRect: NSRect(origin: .zero, size: host.fittingSize))
                offWin.contentView = host
                store.toastMessage = nil

                @MainActor
                func measureAndRender(to outPath: String?) async -> NSSize {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    store.toastMessage = nil
                    host.layoutSubtreeIfNeeded()
                    let sz = host.fittingSize
                    if sz.width > 50 && sz.height > 30 {
                        offWin.setContentSize(sz)
                        host.frame = NSRect(origin: .zero, size: sz)
                        host.layoutSubtreeIfNeeded()
                        if let outPath {
                            Self.saveViewPNG(view: host, to: outPath)
                        }
                    }
                    return sz
                }

                // 1) Expanded default Tab 0
                store.isCollapsed = false
                store.selectOverlayTab(0)
                let tab0Sz = await measureAndRender(to: tab0OutPath)
                print("TAB0_SIZE=\(Int(tab0Sz.width))x\(Int(tab0Sz.height))")

                // 2) Collapsed Pill
                store.isCollapsed = true
                let colSz = await measureAndRender(to: nil)
                print("COLLAPSED_SIZE=\(Int(colSz.width))x\(Int(colSz.height))")

                // 3) Tab 1: Bàn 4x7
                store.isCollapsed = false
                store.selectOverlayTab(1)
                let tab1Sz = await measureAndRender(to: tab1OutPath)
                print("TAB1_SIZE=\(Int(tab1Sz.width))x\(Int(tab1Sz.height))")

                // 4) Tab 4: Đổi Bài
                store.selectOverlayTab(4)
                let tab4Sz = await measureAndRender(to: nil)
                print("TAB4_SIZE=\(Int(tab4Sz.width))x\(Int(tab4Sz.height))")
                fflush(stdout)
            } catch {
                fputs("Headless overlay verify error: \(error)\n", stderr)
            }
            NSApp.terminate(nil)
        }
    }
}

@main
struct TFTOverlayMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = OverlayAppDelegate()
        app.delegate = delegate
        app.run()
    }
}
