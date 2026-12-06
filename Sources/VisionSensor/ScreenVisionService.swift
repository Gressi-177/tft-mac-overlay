import Foundation
import CoreGraphics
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

public final class ScreenVisionService: Sendable {
    public let engine: CoachEngine

    public init(engine: CoachEngine) {
        self.engine = engine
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
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["vi-VN", "en-US"]
        request.minimumTextHeight = 0.008

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try handler.perform([request])

        let results = request.results ?? []
        let observations: [TFTDomain.RecognizedTextObservation] = results.compactMap { item in
            guard let topCandidate = item.topCandidates(1).first else { return nil }
            let box = item.boundingBox
            let normYTop = max(0.0, min(1.0, 1.0 - Double(box.origin.y + box.height)))
            return TFTDomain.RecognizedTextObservation(
                text: topCandidate.string,
                normX: Double(box.midX),
                normYTop: normYTop,
                width: Double(box.width),
                height: Double(box.height)
            )
        }

        var telemetry = engine.parseObservations(observations, sourceName: sourceName)
        telemetry.detectedShopBounds = ShopGridPixelDetector.detectShopGrid(in: cgImage)
        return telemetry
    }

    /// Captures the live Teamfight Tactics (`TFTClient-Mac-Shipping`) window via ScreenCaptureKit,
    /// handling Retina 2x backing scale and Windowed titlebar inset so Spatial AR aligns 1:1.
    public func captureAndRecognizeLiveTFT(allowFullDisplayFallback: Bool = false) async throws -> CapturedHUDScan? {
        guard Self.hasScreenCapturePermission() else {
            return nil
        }

        let shareable = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)

        let tftCandidates = shareable.windows.filter { win in
            guard win.frame.width >= 800 && win.frame.height >= 500 else { return false }
            let bundle = win.owningApplication?.bundleIdentifier.lowercased() ?? ""
            let appName = win.owningApplication?.applicationName.lowercased() ?? ""
            let title = (win.title ?? "").lowercased()
            return bundle.contains("teamfighttactics")
                || bundle.contains("riotgames.league")
                || appName.contains("tftclient")
                || appName.contains("teamfight tactics")
                || appName.contains("league of legends")
                || title.contains("teamfight tactics")
        }

        // Prefer standalone TFTClient-Mac-Shipping over Riot Client / auxiliary windows
        let tftWindow = tftCandidates.sorted { a, b in
            let aScore = priorityScore(for: a)
            let bScore = priorityScore(for: b)
            if aScore != bScore { return aScore > bScore }
            return (a.frame.width * a.frame.height) > (b.frame.width * b.frame.height)
        }.first

        if let targetWin = tftWindow {
            let backingScale = displayBackingScale(for: targetWin.frame)
            let filter = SCContentFilter(desktopIndependentWindow: targetWin)
            let config = SCStreamConfiguration()
            config.width = max(1280, Int((targetWin.frame.width * backingScale).rounded()))
            config.height = max(720, Int((targetWin.frame.height * backingScale).rounded()))
            config.showsCursor = false

            var image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            var cocoaFrame = Self.quartzToCocoaScreenRect(targetWin.frame)

            // Detect Windowed mode with macOS 28pt titlebar and crop to inner game viewport
            let titlebarPt = detectWindowedTitlebarInset(winFrame: targetWin.frame, displays: shareable.displays)
            if titlebarPt > 0 {
                let trimPx = Int((titlebarPt * backingScale).rounded())
                if image.height > trimPx + 400,
                   let cropped = image.cropping(to: CGRect(x: 0, y: trimPx, width: image.width, height: image.height - trimPx)) {
                    image = cropped
                    cocoaFrame.size.height = max(400, cocoaFrame.size.height - titlebarPt)
                }
            }

            let tel = try recognizeHUD(from: image, sourceName: "TFT Live (\(Int(cocoaFrame.width))×\(Int(cocoaFrame.height)))")
            return CapturedHUDScan(telemetry: tel, targetCocoaFrame: cocoaFrame)
        }

        if allowFullDisplayFallback, let display = shareable.displays.first {
            let excluded = shareable.windows.filter { win in
                let bundle = win.owningApplication?.bundleIdentifier ?? ""
                return bundle == Bundle.main.bundleIdentifier
            }
            let filter = SCContentFilter(display: display, excludingWindows: excluded)
            let config = SCStreamConfiguration()
            let backingScale = displayBackingScale(for: display.frame)
            config.width = Int((Double(display.width) * backingScale).rounded())
            config.height = Int((Double(display.height) * backingScale).rounded())
            config.showsCursor = false
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            let tel = try recognizeHUD(from: image, sourceName: "Màn hình chính (\(display.width)×\(display.height))")
            let cocoaFrame = Self.quartzToCocoaScreenRect(display.frame)
            return CapturedHUDScan(telemetry: tel, targetCocoaFrame: cocoaFrame)
        }

        return nil
    }

    private func priorityScore(for win: SCWindow) -> Int {
        let bundle = win.owningApplication?.bundleIdentifier.lowercased() ?? ""
        let appName = win.owningApplication?.applicationName.lowercased() ?? ""
        if appName.contains("tftclient") || bundle.contains("teamfighttactics") { return 3 }
        if appName.contains("league of legends") { return 2 }
        return 1
    }

    private func displayBackingScale(for quartzFrame: CGRect) -> Double {
        var displayID = CGMainDisplayID()
        var count: UInt32 = 0
        CGGetDisplaysWithRect(quartzFrame, 1, &displayID, &count)
        let bounds = CGDisplayBounds(displayID)
        if let mode = CGDisplayCopyDisplayMode(displayID), bounds.width > 0 {
            let ratio = Double(mode.pixelWidth) / Double(bounds.width)
            return min(2.0, max(1.0, ratio.rounded()))
        }
        return 1.0
    }

    private func detectWindowedTitlebarInset(winFrame: CGRect, displays: [SCDisplay]) -> CGFloat {
        let hostDisplay = displays.first(where: { $0.frame.intersects(winFrame) }) ?? displays.first
        guard let hostDisplay else { return 0 }
        // Borderless fullscreen matches full display bounds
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
