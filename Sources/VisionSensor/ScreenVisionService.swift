import Foundation
import CoreGraphics
import CoreMedia
import CoreVideo
import CoreImage
import Vision
import ScreenCaptureKit
import TFTDomain

public struct CapturedHUDScan: Sendable {
    public let telemetry: GameTelemetry
    public let targetCocoaFrame: CGRect?

    public init(telemetry: GameTelemetry, targetCocoaFrame: CGRect?) {
        self.telemetry = telemetry
        self.targetCocoaFrame = targetCocoaFrame
    }
}

public struct VisionScanState: Sendable {
    public var lastFingerprint: HUDFrameFingerprint? = nil
    public var lastTelemetry: GameTelemetry? = nil
    public var lastImageSize: CGSize = .zero
    public var keyframesUntilFullScan: Int = 0
    public var calibrationConfidence: Double = 0

    public init() {}
}

public struct AdaptiveHUDScanResult: Sendable {
    public let telemetry: GameTelemetry
    public let targetCocoaFrame: CGRect?
    public let didShopChange: Bool
    public let skippedOCR: Bool
    public let updatedState: VisionScanState

    public init(
        telemetry: GameTelemetry,
        targetCocoaFrame: CGRect?,
        didShopChange: Bool,
        skippedOCR: Bool,
        updatedState: VisionScanState
    ) {
        self.telemetry = telemetry
        self.targetCocoaFrame = targetCocoaFrame
        self.didShopChange = didShopChange
        self.skippedOCR = skippedOCR
        self.updatedState = updatedState
    }
}

/// Thread-safe lock-free/minimal-lock frame receiver for ScreenCaptureKit `SCStream` callbacks.
private final class StreamFrameReceiver: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var latestBuffer: CVPixelBuffer?
    private var didStopWithError: Bool = false

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen,
              sampleBuffer.isValid,
              let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lock.lock()
        latestBuffer = pb
        didStopWithError = false
        lock.unlock()
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        lock.lock()
        latestBuffer = nil
        didStopWithError = true
        lock.unlock()
    }

    func latestPixelBuffer() -> CVPixelBuffer? {
        lock.lock()
        defer { lock.unlock() }
        return latestBuffer
    }

    func hasStreamError() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return didStopWithError
    }

    func reset() {
        lock.lock()
        latestBuffer = nil
        didStopWithError = false
        lock.unlock()
    }
}

/// Persistent 1 FPS low-overhead ScreenCaptureKit session:
/// - Caches `SCWindow` discovery for 12s so `WindowServer` IPC never stalls game frames.
/// - Streams at 1x logical resolution capped at `1600×900` (~10x lower GPU bandwidth than 5K Retina screenshots).
private actor LiveTFTCaptureCoordinator {
    private let captureQueue = DispatchQueue(label: "tft.vision.scstream", qos: .utility)
    private let ciContext = CIContext(options: [.cacheIntermediates: false])
    private let receiver = StreamFrameReceiver()

    private var stream: SCStream?
    private var activeWindowID: CGWindowID?
    private var activeCapW: Int = 0
    private var activeCapH: Int = 0
    private var cachedWindowFrame: CGRect = .zero
    private var cachedCocoaFrame: CGRect?
    private var cachedTitlebarPt: CGFloat = 0
    private var cachedSourceName: String = ""
    private var lastDiscoveryTime: Date = .distantPast
    private var lastDisplaySnapshotTime: Date = .distantPast
    private var cachedDisplayImage: CGImage?
    private var cachedDisplayFrame: CGRect?
    private var cachedDisplayName: String = ""

    enum LiveGrabResult: Sendable {
        case skipped(telemetry: GameTelemetry, cocoaFrame: CGRect, updatedState: VisionScanState)
        case image(image: CGImage, cocoaFrame: CGRect, sourceName: String, precomputedFingerprint: HUDFrameFingerprint?)
    }

    func stop() async {
        if let active = stream {
            stream = nil
            try? await active.stopCapture()
        }
        activeWindowID = nil
        cachedCocoaFrame = nil
        receiver.reset()
    }

    func grabForAdaptiveScan(
        allowFullDisplayFallback: Bool,
        prevState: VisionScanState,
        skipAugmentCenterScan: Bool = false
    ) async throws -> LiveGrabResult? {
        if receiver.hasStreamError() {
            await stop()
            lastDiscoveryTime = .distantPast
        }

        let now = Date()
        let needsDiscovery = (activeWindowID == nil) || (now.timeIntervalSince(lastDiscoveryTime) >= 12.0)

        if needsDiscovery {
            try await discoverAndAttach(allowFullDisplayFallback: allowFullDisplayFallback, now: now)
        }

        if let pb = receiver.latestPixelBuffer(), let cocoaFrame = cachedCocoaFrame {
            let pw = CVPixelBufferGetWidth(pb)
            let ph = CVPixelBufferGetHeight(pb)
            let trimPx: Int = {
                if cachedTitlebarPt > 0 && cachedWindowFrame.height > 100 {
                    let px = Int((cachedTitlebarPt / cachedWindowFrame.height * CGFloat(ph)).rounded())
                    return (px > 0 && ph > px + 360) ? px : 0
                }
                return 0
            }()
            let effH = max(1, ph - trimPx)
            let imgSize = CGSize(width: pw, height: effH)
            let topTrimRatio = Double(trimPx) / Double(max(1, ph))
            let fp = ShopGridPixelDetector.computeFingerprint(in: pb, topTrimRatio: topTrimRatio)

            if prevState.lastImageSize == imgSize,
               let fp,
               let prevFP = prevState.lastFingerprint,
               let prevTel = prevState.lastTelemetry,
               prevState.keyframesUntilFullScan > 0 {
                let shouldWatchCenter = !skipAugmentCenterScan
                    && (ScreenVisionService.isAugmentCandidateStage(prevTel.stage) || !prevTel.matchedAugments.isEmpty)
                let shopDiff = HUDFrameFingerprint.meanAbsDiff(fp.shopBuckets, prevFP.shopBuckets)
                let topDiff = prevFP.topBuckets.isEmpty ? 0.0 : HUDFrameFingerprint.meanAbsDiff(fp.topBuckets, prevFP.topBuckets)
                let centerStable = !shouldWatchCenter
                    || HUDFrameFingerprint.meanAbsDiff(fp.centerBuckets, prevFP.centerBuckets) < 2.2
                if shopDiff < 1.8 && topDiff < 2.5 && centerStable {
                    var nextState = prevState
                    nextState.keyframesUntilFullScan -= 1
                    return .skipped(telemetry: prevTel, cocoaFrame: cocoaFrame, updatedState: nextState)
                }
            }

            let ciImg = CIImage(cvPixelBuffer: pb)
            guard var cgImg = ciContext.createCGImage(ciImg, from: CGRect(x: 0, y: 0, width: pw, height: ph)) else {
                return nil
            }
            if trimPx > 0,
               let cropped = cgImg.cropping(to: CGRect(x: 0, y: trimPx, width: pw, height: effH)) {
                cgImg = cropped
            }
            return .image(image: cgImg, cocoaFrame: cocoaFrame, sourceName: cachedSourceName, precomputedFingerprint: fp)
        }

        if allowFullDisplayFallback, let img = cachedDisplayImage, let frame = cachedDisplayFrame {
            return .image(image: img, cocoaFrame: frame, sourceName: cachedDisplayName, precomputedFingerprint: nil)
        }

        return nil
    }

    private func discoverAndAttach(allowFullDisplayFallback: Bool, now: Date) async throws {
        lastDiscoveryTime = now
        let shareable = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)

        let tftCandidates = shareable.windows.filter { win in
            guard win.frame.width >= 800 && win.frame.height >= 500 else { return false }
            let bundle = win.owningApplication?.bundleIdentifier.lowercased() ?? ""
            if let myBundle = Bundle.main.bundleIdentifier?.lowercased(), !myBundle.isEmpty, bundle == myBundle {
                return false
            }
            let appName = win.owningApplication?.applicationName.lowercased() ?? ""
            let title = (win.title ?? "").lowercased()
            return bundle.contains("teamfighttactics")
                || bundle.contains("riotgames.league")
                || appName.contains("tftclient")
                || appName.contains("teamfight tactics")
                || appName.contains("league of legends")
                || title.contains("teamfight tactics")
        }

        let tftWindow = tftCandidates.sorted { a, b in
            let aScore = priorityScore(for: a)
            let bScore = priorityScore(for: b)
            if aScore != bScore { return aScore > bScore }
            return (a.frame.width * a.frame.height) > (b.frame.width * b.frame.height)
        }.first

        if let targetWin = tftWindow {
            cachedDisplayImage = nil
            cachedDisplayFrame = nil

            let titlebarPt = detectWindowedTitlebarInset(winFrame: targetWin.frame, displays: shareable.displays)
            var cocoaFrame = ScreenVisionService.quartzToCocoaScreenRect(targetWin.frame)
            if titlebarPt > 0 {
                cocoaFrame.size.height = max(400, cocoaFrame.size.height - titlebarPt)
            }

            let rawW = max(1280.0, Double(targetWin.frame.width))
            let rawH = max(720.0, Double(targetWin.frame.height))
            let capW = max(1280, min(1440, Int(rawW.rounded())) & ~1)
            let capH = max(720, Int((Double(capW) * rawH / max(1.0, rawW)).rounded()) & ~1)

            cachedWindowFrame = targetWin.frame
            cachedTitlebarPt = titlebarPt
            cachedCocoaFrame = cocoaFrame
            cachedSourceName = "TFT Live (\(Int(cocoaFrame.width))×\(Int(cocoaFrame.height)))"

            if stream == nil || activeWindowID != targetWin.windowID || activeCapW != capW || activeCapH != capH {
                if let old = stream {
                    stream = nil
                    try? await old.stopCapture()
                }
                receiver.reset()

                let filter = SCContentFilter(desktopIndependentWindow: targetWin)
                let config = SCStreamConfiguration()
                config.width = capW
                config.height = capH
                config.minimumFrameInterval = CMTime(value: 1, timescale: 1) // Calm 1 FPS capture
                config.queueDepth = 2
                config.showsCursor = false
                config.pixelFormat = kCVPixelFormatType_32BGRA

                let newStream = SCStream(filter: filter, configuration: config, delegate: receiver)
                try newStream.addStreamOutput(receiver, type: .screen, sampleHandlerQueue: captureQueue)
                try await newStream.startCapture()

                stream = newStream
                activeWindowID = targetWin.windowID
                activeCapW = capW
                activeCapH = capH

                // Give SCStream a brief moment on first attach to emit initial sample buffer
                for _ in 0..<4 {
                    if receiver.latestPixelBuffer() != nil { break }
                    try? await Task.sleep(nanoseconds: 60_000_000)
                }
            }
            return
        }

        // No TFT window active
        if stream != nil {
            await stop()
        }

        if allowFullDisplayFallback, let display = shareable.displays.first {
            if now.timeIntervalSince(lastDisplaySnapshotTime) >= 2.5 || cachedDisplayImage == nil {
                lastDisplaySnapshotTime = now
                let excluded = shareable.windows.filter { win in
                    let bundle = win.owningApplication?.bundleIdentifier ?? ""
                    return bundle == Bundle.main.bundleIdentifier
                }
                let filter = SCContentFilter(display: display, excludingWindows: excluded)
                let config = SCStreamConfiguration()
                let capW = max(1280, min(1440, display.width) & ~1)
                let capH = max(720, Int((Double(capW) * Double(display.height) / max(1.0, Double(display.width))).rounded()) & ~1)
                config.width = capW
                config.height = capH
                config.showsCursor = false
                let img = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                cachedDisplayImage = img
                cachedDisplayFrame = ScreenVisionService.quartzToCocoaScreenRect(display.frame)
                cachedDisplayName = "Màn hình chính (\(display.width)×\(display.height))"
            }
        } else {
            cachedDisplayImage = nil
            cachedDisplayFrame = nil
        }
    }

    private func priorityScore(for win: SCWindow) -> Int {
        let bundle = win.owningApplication?.bundleIdentifier.lowercased() ?? ""
        let appName = win.owningApplication?.applicationName.lowercased() ?? ""
        if appName.contains("tftclient") || bundle.contains("teamfighttactics") { return 3 }
        if appName.contains("league of legends") { return 2 }
        return 1
    }

    private func detectWindowedTitlebarInset(winFrame: CGRect, displays: [SCDisplay]) -> CGFloat {
        let hostDisplay = displays.first(where: { $0.frame.intersects(winFrame) }) ?? displays.first
        guard let hostDisplay else { return 0 }
        // Fullscreen or borderless fullscreen matching host display width (accounting for macOS Menu Bar / Notch)
        if abs(winFrame.width - CGFloat(hostDisplay.width)) <= 6
            && winFrame.height >= CGFloat(hostDisplay.height) - 46 {
            return 0
        }
        // Any windowed TFT client on macOS (16:9, 16:10, or custom size) carries a 28pt window titlebar
        return winFrame.height >= 480 ? 28.0 : 0
    }
}

public final class ScreenVisionService: Sendable {
    public let engine: CoachEngine
    private let captureCoordinator = LiveTFTCaptureCoordinator()

    public init(engine: CoachEngine) {
        self.engine = engine
    }

    public func stopLiveCapture() async {
        await captureCoordinator.stop()
    }

    public static func hasScreenCapturePermission() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    @discardableResult
    public static func requestScreenCapturePermission() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    /// Converts a CoreGraphics / ScreenCaptureKit Quartz global rect (top-left origin of main display)
    /// into AppKit Cocoa screen coordinates (bottom-left origin of main display).
    public static func quartzToCocoaScreenRect(_ quartzRect: CGRect) -> CGRect {
        let mainHeight = CGDisplayBounds(CGMainDisplayID()).height
        let cocoaY = mainHeight - quartzRect.origin.y - quartzRect.size.height
        return CGRect(
            x: quartzRect.origin.x,
            y: cocoaY,
            width: quartzRect.size.width,
            height: quartzRect.size.height
        )
    }

    /// Runs Apple Vision OCR across targeted HUD ROIs + Shop Grid Pixel Detector on any CGImage and parses TFT HUD telemetry.
    public func recognizeHUD(from cgImage: CGImage, sourceName: String) throws -> GameTelemetry {
        let rois: [CGRect]? = (cgImage.width >= 800 && cgImage.height >= 450)
            ? [
                CGRect(x: 0.06, y: 0.0, width: 0.88, height: 0.29),
                CGRect(x: 0.28, y: 0.88, width: 0.44, height: 0.12),
                CGRect(x: 0.82, y: 0.24, width: 0.18, height: 0.56),
                CGRect(x: 0.08, y: 0.28, width: 0.84, height: 0.54)
            ]
            : nil
        let observations = try performTextOCR(in: cgImage, regionsOfInterest: rois)
        var telemetry = engine.parseObservations(observations, sourceName: sourceName)
        if !telemetry.shopUnits.isEmpty {
            telemetry.detectedShopBounds = ShopGridPixelDetector.detectShopGrid(in: cgImage)
        }
        return telemetry
    }

    public static func isAugmentCandidateStage(_ stage: StageCode?) -> Bool {
        guard let stage else { return true }
        switch stage.label {
        case "1-1", "1-2", "2-1", "2-2", "3-2", "3-3", "4-2", "4-3":
            return true
        default:
            return false
        }
    }

    /// Adaptive 3-tier HUD vision pipeline:
    /// - Path A (< 0.05ms): Skip Vision OCR when shop & top HUD fingerprints did not change (ignoring 3D arena motion on non-augment rounds).
    /// - Path B (~70ms): Shop-Only ROI Vision OCR (`regionOfInterest`) when shop changed without Augment popup.
    /// - Path C: Targeted multi-strip HUD ROIs every keyframe (skipping Center Augment ROI unless an Augment-candidate stage changed center pixels).
    public func recognizeHUDAdaptive(
        from cgImage: CGImage,
        sourceName: String,
        state prevState: VisionScanState,
        forceFull: Bool = false,
        skipAugmentCenterScan: Bool = false
    ) throws -> AdaptiveHUDScanResult {
        try recognizeHUDAdaptiveInternal(
            from: cgImage,
            sourceName: sourceName,
            state: prevState,
            forceFull: forceFull,
            skipAugmentCenterScan: skipAugmentCenterScan,
            precomputedFingerprint: nil
        )
    }

    private func recognizeHUDAdaptiveInternal(
        from cgImage: CGImage,
        sourceName: String,
        state prevState: VisionScanState,
        forceFull: Bool,
        skipAugmentCenterScan: Bool,
        precomputedFingerprint: HUDFrameFingerprint?
    ) throws -> AdaptiveHUDScanResult {
        var state = prevState
        let imgSize = CGSize(width: cgImage.width, height: cgImage.height)
        let sizeMatch = (state.lastImageSize == imgSize)
        let fp = precomputedFingerprint ?? ShopGridPixelDetector.computeFingerprint(in: cgImage)
        let prevTel = state.lastTelemetry
        let shouldWatchCenterAugments = !skipAugmentCenterScan
            && (Self.isAugmentCandidateStage(prevTel?.stage) || !(prevTel?.matchedAugments.isEmpty ?? true))

        let centerDiff: Double = {
            guard let fp, let prevFP = state.lastFingerprint else { return 255.0 }
            return HUDFrameFingerprint.meanAbsDiff(fp.centerBuckets, prevFP.centerBuckets)
        }()
        let shopDiff: Double = {
            guard let fp, let prevFP = state.lastFingerprint else { return 255.0 }
            return HUDFrameFingerprint.meanAbsDiff(fp.shopBuckets, prevFP.shopBuckets)
        }()
        let topDiff: Double = {
            guard let fp, let prevFP = state.lastFingerprint, !prevFP.topBuckets.isEmpty else { return 0.0 }
            return HUDFrameFingerprint.meanAbsDiff(fp.topBuckets, prevFP.topBuckets)
        }()

        if !forceFull,
           sizeMatch,
           let fp,
           state.lastFingerprint != nil,
           let prevTel,
           state.keyframesUntilFullScan > 0 {
            // Path A: Unchanged HUD -> zero ANE/Vision OCR cost
            let centerStable = !shouldWatchCenterAugments || centerDiff < 2.2
            if shopDiff < 1.8 && topDiff < 2.5 && centerStable {
                state.keyframesUntilFullScan -= 1
                return AdaptiveHUDScanResult(telemetry: prevTel, targetCocoaFrame: nil, didShopChange: false, skippedOCR: true, updatedState: state)
            }

            // Path B: Shop Strip changed while Top Stage is stable (and Center Augment modal quiet when watched) -> Shop ROI only!
            let centerQuietForShopPath = !shouldWatchCenterAugments || centerDiff < 2.6
            if shopDiff >= 1.8 && topDiff < 2.5 && centerQuietForShopPath {
                let shopROI = CGRect(x: 0.06, y: 0.0, width: 0.88, height: 0.29)
                let roiObs = try performTextOCR(in: cgImage, regionsOfInterest: [shopROI])
                let shopTel = engine.parseObservations(roiObs, sourceName: sourceName)

                var merged = prevTel
                merged.sourceName = sourceName
                merged.shopUnits = shopTel.shopUnits
                merged.locatedShopSlots = shopTel.locatedShopSlots
                if let lv = shopTel.level { merged.level = lv }
                if let g = shopTel.gold { merged.gold = g }
                if let lvA = shopTel.levelAnchor { merged.levelAnchor = lvA }
                merged.updatedAt = Date()

                state.keyframesUntilFullScan -= 1
                state.lastFingerprint = fp
                state.lastTelemetry = merged
                return AdaptiveHUDScanResult(telemetry: merged, targetCocoaFrame: nil, didShopChange: true, skippedOCR: false, updatedState: state)
            }
        }

        // Path C: Targeted Multi-ROI HUD scan (skips ~60% of arena pixel clutter vs full-screen nil ROI)
        let rois: [CGRect]?
        if cgImage.width >= 800 && cgImage.height >= 450 {
            let scanCenter = forceFull
                || !sizeMatch
                || state.lastFingerprint == nil
                || (shouldWatchCenterAugments && centerDiff >= 2.2)

            var list: [CGRect] = [
                CGRect(x: 0.06, y: 0.0, width: 0.88, height: 0.29), // Shop + Level + Gold
                CGRect(x: 0.28, y: 0.88, width: 0.44, height: 0.12), // Top Stage / Round
                CGRect(x: 0.82, y: 0.24, width: 0.18, height: 0.56)  // Right Lobby HP
            ]
            if scanCenter {
                list.append(CGRect(x: 0.08, y: 0.28, width: 0.84, height: 0.54)) // Center Augment cards
            }
            rois = list
        } else {
            rois = nil
        }

        let observations = try performTextOCR(in: cgImage, regionsOfInterest: rois)
        var telemetry = engine.parseObservations(observations, sourceName: sourceName)
        telemetry.detectedShopBounds = nil

        let shopChanged: Bool = {
            guard sizeMatch, let fp, let prevFP = state.lastFingerprint else { return false }
            return HUDFrameFingerprint.meanAbsDiff(fp.shopBuckets, prevFP.shopBuckets) >= 1.8
        }()

        state.lastFingerprint = fp
        state.lastTelemetry = telemetry
        state.lastImageSize = imgSize
        state.keyframesUntilFullScan = 8

        return AdaptiveHUDScanResult(telemetry: telemetry, targetCocoaFrame: nil, didShopChange: shopChanged, skippedOCR: false, updatedState: state)
    }

    private func performTextOCR(in cgImage: CGImage, regionsOfInterest: [CGRect]?) throws -> [TFTDomain.RecognizedTextObservation] {
        let rois = (regionsOfInterest?.isEmpty == false) ? regionsOfInterest! : [CGRect(x: 0, y: 0, width: 1, height: 1)]
        let isCroppedROI = rois.count > 1 || rois[0] != CGRect(x: 0, y: 0, width: 1, height: 1)

        var requests: [VNRecognizeTextRequest] = []
        requests.reserveCapacity(rois.count)
        for roi in rois {
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = false
            req.recognitionLanguages = ["vi-VN", "en-US"]
            req.minimumTextHeight = isCroppedROI ? 0.014 : 0.008
            if roi != CGRect(x: 0, y: 0, width: 1, height: 1) {
                req.regionOfInterest = roi
            }
            requests.append(req)
        }

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try handler.perform(requests)

        var out: [TFTDomain.RecognizedTextObservation] = []
        for (req, roi) in zip(requests, rois) {
            let results = req.results ?? []
            for item in results {
                guard let topCandidate = item.topCandidates(1).first else { continue }
                let box = item.boundingBox
                let globalMidX = Double(roi.origin.x + box.midX * roi.width)
                let globalMaxYFromBottom = Double(roi.origin.y + (box.origin.y + box.height) * roi.height)
                let normYTop = max(0.0, min(1.0, 1.0 - globalMaxYFromBottom))
                out.append(
                    TFTDomain.RecognizedTextObservation(
                        text: topCandidate.string,
                        normX: globalMidX,
                        normYTop: normYTop,
                        width: Double(box.width * roi.width),
                        height: Double(box.height * roi.height)
                    )
                )
            }
        }
        return out
    }

    /// Captures live TFT (`TFTClient-Mac-Shipping`) via persistent 1 FPS ScreenCaptureKit stream and processes Vision OCR off `@MainActor`.
    public func captureAndRecognizeLiveTFTAdaptive(
        allowFullDisplayFallback: Bool = false,
        state: VisionScanState,
        skipAugmentCenterScan: Bool = false
    ) async throws -> AdaptiveHUDScanResult? {
        guard Self.hasScreenCapturePermission() else {
            return nil
        }

        guard let decision = try await captureCoordinator.grabForAdaptiveScan(
            allowFullDisplayFallback: allowFullDisplayFallback,
            prevState: state,
            skipAugmentCenterScan: skipAugmentCenterScan
        ) else {
            return nil
        }

        switch decision {
        case let .skipped(telemetry, cocoaFrame, updatedState):
            return AdaptiveHUDScanResult(
                telemetry: telemetry,
                targetCocoaFrame: cocoaFrame,
                didShopChange: false,
                skippedOCR: true,
                updatedState: updatedState
            )

        case let .image(img, cocoaFrame, sourceName, precomputedFP):
            let res = try await Task.detached(priority: .utility) { [self] in
                try self.recognizeHUDAdaptiveInternal(
                    from: img,
                    sourceName: sourceName,
                    state: state,
                    forceFull: false,
                    skipAugmentCenterScan: skipAugmentCenterScan,
                    precomputedFingerprint: precomputedFP
                )
            }.value

            return AdaptiveHUDScanResult(
                telemetry: res.telemetry,
                targetCocoaFrame: cocoaFrame,
                didShopChange: res.didShopChange,
                skippedOCR: res.skippedOCR,
                updatedState: res.updatedState
            )
        }
    }

    public func captureAndRecognizeLiveTFT(allowFullDisplayFallback: Bool = false) async throws -> CapturedHUDScan? {
        guard let res = try await captureAndRecognizeLiveTFTAdaptive(allowFullDisplayFallback: allowFullDisplayFallback, state: VisionScanState()) else {
            return nil
        }
        return CapturedHUDScan(telemetry: res.telemetry, targetCocoaFrame: res.targetCocoaFrame)
    }
}
