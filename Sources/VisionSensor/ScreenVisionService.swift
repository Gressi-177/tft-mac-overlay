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

    /// Runs Apple Vision OCR directly on any CGImage and parses TFT HUD telemetry.
    public func recognizeHUD(from cgImage: CGImage, sourceName: String) throws -> GameTelemetry {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["vi-VN", "en-US"]
        request.minimumTextHeight = 0.012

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

        return engine.parseObservations(observations, sourceName: sourceName)
    }

    /// Captures the live Teamfight Tactics (`TFTClient-Mac-Shipping`) window via ScreenCaptureKit,
    /// returning both parsed HUD telemetry and the exact Cocoa screen frame for the Spatial AR Overlay.
    public func captureAndRecognizeLiveTFT(allowFullDisplayFallback: Bool = false) async throws -> CapturedHUDScan? {
        guard Self.hasScreenCapturePermission() else {
            return nil
        }

        let shareable = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)

        let tftWindow = shareable.windows.first { win in
            guard win.frame.width >= 640 && win.frame.height >= 400 else { return false }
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

        if let targetWin = tftWindow {
            let filter = SCContentFilter(desktopIndependentWindow: targetWin)
            let config = SCStreamConfiguration()
            let scale = 2
            config.width = max(1280, Int(targetWin.frame.width) * scale / 2)
            config.height = max(720, Int(targetWin.frame.height) * scale / 2)
            config.showsCursor = false
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            let tel = try recognizeHUD(from: image, sourceName: "TFT Live (\(Int(targetWin.frame.width))×\(Int(targetWin.frame.height)))")
            let cocoaFrame = Self.quartzToCocoaScreenRect(targetWin.frame)
            return CapturedHUDScan(telemetry: tel, targetCocoaFrame: cocoaFrame)
        }

        if allowFullDisplayFallback, let display = shareable.displays.first {
            let excluded = shareable.windows.filter { win in
                let bundle = win.owningApplication?.bundleIdentifier ?? ""
                return bundle == Bundle.main.bundleIdentifier
            }
            let filter = SCContentFilter(display: display, excludingWindows: excluded)
            let config = SCStreamConfiguration()
            config.width = Int(display.width)
            config.height = Int(display.height)
            config.showsCursor = false
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            let tel = try recognizeHUD(from: image, sourceName: "Màn hình chính (\(display.width)×\(display.height))")
            let cocoaFrame = Self.quartzToCocoaScreenRect(display.frame)
            return CapturedHUDScan(telemetry: tel, targetCocoaFrame: cocoaFrame)
        }

        return nil
    }
}
