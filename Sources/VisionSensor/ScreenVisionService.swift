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

    func stop() async {
        if let active = stream {
            stream = nil
            try? await active.stopCapture()
        }
        activeWindowID = nil
        cachedCocoaFrame = nil
        receiver.reset()
    }

    func grabFrame(allowFullDisplayFallback: Bool) async throws -> (image: CGImage, cocoaFrame: CGRect, sourceName: String)? {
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
            let ciImg = CIImage(cvPixelBuffer: pb)
            guard var cgImg = ciContext.createCGImage(ciImg, from: CGRect(x: 0, y: 0, width: pw, height: ph)) else {
                return nil
            }
            if cachedTitlebarPt > 0 && cachedWindowFrame.height > 100 {
                let trimPx = Int((cachedTitlebarPt / cachedWindowFrame.height * CGFloat(cgImg.height)).rounded())
                if trimPx > 0, cgImg.height > trimPx + 360,
                   let cropped = cgImg.cropping(to: CGRect(x: 0, y: trimPx, width: cgImg.width, height: cgImg.height - trimPx)) {
                    cgImg = cropped
                }
            }
            return (cgImg, cocoaFrame, cachedSourceName)
        }

        if allowFullDisplayFallback, let img = cachedDisplayImage, let frame = cachedDisplayFrame {
            return (img, frame, cachedDisplayName)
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
            let capW = max(1280, min(1600, Int(rawW.rounded())) & ~1)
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
                let capW = max(1280, min(1600, display.width) & ~1)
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
        if abs(winFrame.width - CGFloat(hostDisplay.width)) <= 4 && abs(winFrame.height - CGFloat(hostDisplay.height)) <= 4 {
            return 0
        }
        let rawRatio = Double(winFrame.width / max(1, winFrame.height))
        let trimmedRatio = Double(winFrame.width / max(1, winFrame.height - 28.0))
        let target16_9 = 16.0 / 9.0
        if abs(trimmedRatio - target16_9) + 0.008 < abs(rawRatio - target16_9) {
            return 28.0
        }
        return 0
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

    /// Runs Apple Vision OCR + lightweight Shop Grid Pixel Detector on any CGImage and parses TFT HUD telemetry.
    public func recognizeHUD(from cgImage: CGImage, sourceName: String) throws -> GameTelemetry {
        let observations = try performTextOCR(in: cgImage, regionOfInterest: nil)
        var telemetry = engine.parseObservations(observations, sourceName: sourceName)
        telemetry.detectedShopBounds = ShopGridPixelDetector.detectShopGrid(in: cgImage)
        return telemetry
    }

    /// Adaptive 3-tier HUD vision pipeline:
    /// - Path A (< 0.3ms): Skip Vision OCR when shop & center frame fingerprints did not change.
    /// - Path B (~70ms): Shop-Only ROI Vision OCR (`regionOfInterest`) when shop changed without Augment popup.
    /// - Path C: Full HUD scan every 4th keyframe (reusing pixel shop grid once locked >= 0.90 confidence).
    public func recognizeHUDAdaptive(
        from cgImage: CGImage,
        sourceName: String,
        state prevState: VisionScanState,
        forceFull: Bool = false
    ) throws -> AdaptiveHUDScanResult {
        var state = prevState
        let imgSize = CGSize(width: cgImage.width, height: cgImage.height)
        let sizeMatch = (state.lastImageSize == imgSize)
        let fp = ShopGridPixelDetector.computeFingerprint(in: cgImage)

        if !forceFull,
           sizeMatch,
           let fp,
           let prevFP = state.lastFingerprint,
           let prevTel = state.lastTelemetry,
           state.keyframesUntilFullScan > 0 {
            let shopDiff = HUDFrameFingerprint.meanAbsDiff(fp.shopBuckets, prevFP.shopBuckets)
            let centerDiff = HUDFrameFingerprint.meanAbsDiff(fp.centerBuckets, prevFP.centerBuckets)

            // Path A: Unchanged HUD -> zero ANE/Vision OCR cost
            if shopDiff < 1.8 && centerDiff < 2.2 {
                state.keyframesUntilFullScan -= 1
                return AdaptiveHUDScanResult(telemetry: prevTel, targetCocoaFrame: nil, didShopChange: false, skippedOCR: true, updatedState: state)
            }

            // Path B: Shop Strip changed while Center Augment modal did not pop -> Shop ROI only!
            if shopDiff >= 1.8 && centerDiff < 2.6 {
                let shopROI = CGRect(x: 0.10, y: 0.0, width: 0.82, height: 0.34)
                let roiObs = try performTextOCR(in: cgImage, regionOfInterest: shopROI)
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

        // Path C: Full HUD scan (keyframe or augment/resolution change)
        let observations = try performTextOCR(in: cgImage, regionOfInterest: nil)
        var telemetry = engine.parseObservations(observations, sourceName: sourceName)
        if state.calibrationConfidence >= 0.90, sizeMatch, let cachedBounds = state.lastTelemetry?.detectedShopBounds, state.keyframesUntilFullScan > 0 {
            telemetry.detectedShopBounds = cachedBounds
        } else {
            let detected = ShopGridPixelDetector.detectShopGrid(in: cgImage)
            telemetry.detectedShopBounds = detected
            state.calibrationConfidence = max(state.calibrationConfidence, detected?.confidence ?? 0)
        }

        let shopChanged: Bool = {
            guard sizeMatch, let fp, let prevFP = state.lastFingerprint else { return false }
            let shopDiff = HUDFrameFingerprint.meanAbsDiff(fp.shopBuckets, prevFP.shopBuckets)
            return shopDiff >= 1.8
        }()

        state.lastFingerprint = fp
        state.lastTelemetry = telemetry
        state.lastImageSize = imgSize
        state.keyframesUntilFullScan = 4

        return AdaptiveHUDScanResult(telemetry: telemetry, targetCocoaFrame: nil, didShopChange: shopChanged, skippedOCR: false, updatedState: state)
    }

    private func performTextOCR(in cgImage: CGImage, regionOfInterest: CGRect?) throws -> [TFTDomain.RecognizedTextObservation] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["vi-VN", "en-US"]
        request.minimumTextHeight = regionOfInterest != nil ? 0.018 : 0.008
        if let regionOfInterest {
            request.regionOfInterest = regionOfInterest
        }

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try handler.perform([request])

        let roi = regionOfInterest ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        let results = request.results ?? []
        return results.compactMap { item in
            guard let topCandidate = item.topCandidates(1).first else { return nil }
            let box = item.boundingBox
            let globalMidX = Double(roi.origin.x + box.midX * roi.width)
            let globalMaxYFromBottom = Double(roi.origin.y + (box.origin.y + box.height) * roi.height)
            let normYTop = max(0.0, min(1.0, 1.0 - globalMaxYFromBottom))
            return TFTDomain.RecognizedTextObservation(
                text: topCandidate.string,
                normX: globalMidX,
                normYTop: normYTop,
                width: Double(box.width * roi.width),
                height: Double(box.height * roi.height)
            )
        }
    }

    /// Captures live TFT (`TFTClient-Mac-Shipping`) via persistent 1 FPS ScreenCaptureKit stream and processes Vision OCR off `@MainActor`.
    public func captureAndRecognizeLiveTFTAdaptive(
        allowFullDisplayFallback: Bool = false,
        state: VisionScanState
    ) async throws -> AdaptiveHUDScanResult? {
        guard Self.hasScreenCapturePermission() else {
            return nil
        }

        guard let grabbed = try await captureCoordinator.grabFrame(allowFullDisplayFallback: allowFullDisplayFallback) else {
            return nil
        }

        let img = grabbed.image
        let sourceName = grabbed.sourceName
        let cocoaFrame = grabbed.cocoaFrame

        let res = try await Task.detached(priority: .utility) { [self] in
            try self.recognizeHUDAdaptive(from: img, sourceName: sourceName, state: state)
        }.value

        return AdaptiveHUDScanResult(
            telemetry: res.telemetry,
            targetCocoaFrame: cocoaFrame,
            didShopChange: res.didShopChange,
            skippedOCR: res.skippedOCR,
            updatedState: res.updatedState
        )
    }

    public func captureAndRecognizeLiveTFT(allowFullDisplayFallback: Bool = false) async throws -> CapturedHUDScan? {
        guard let res = try await captureAndRecognizeLiveTFTAdaptive(allowFullDisplayFallback: allowFullDisplayFallback, state: VisionScanState()) else {
            return nil
        }
        return CapturedHUDScan(telemetry: res.telemetry, targetCocoaFrame: res.targetCocoaFrame)
    }
}
