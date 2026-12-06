import Foundation
import CoreGraphics

public struct SpatialCardBox: Equatable, Sendable {
    public let slotIndex: Int
    public let frameCenterX: Double
    public let frameCenterY: Double
    public let frameWidth: Double
    public let frameHeight: Double
    public let badgeX: Double
    public let badgeY: Double
    public let uiScale: Double

    public init(
        slotIndex: Int,
        frameCenterX: Double,
        frameCenterY: Double,
        frameWidth: Double,
        frameHeight: Double,
        badgeX: Double,
        badgeY: Double,
        uiScale: Double
    ) {
        self.slotIndex = slotIndex
        self.frameCenterX = frameCenterX
        self.frameCenterY = frameCenterY
        self.frameWidth = frameWidth
        self.frameHeight = frameHeight
        self.badgeX = badgeX
        self.badgeY = badgeY
        self.uiScale = uiScale
    }
}

public struct HUDCalibrationProfile: Codable, Equatable, Sendable {
    public var resolutionKey: String
    public var uiScale: Double
    public var safeZoneInsetRatio: Double

    // Manual fine-tuning offsets (in 1080p reference coordinates, scaled by hudScale)
    public var shopOffsetX: Double
    public var shopOffsetY: Double
    public var shopWidthScale: Double
    public var augmentOffsetX: Double
    public var augmentOffsetY: Double

    // Auto-locked live geometry from OCR multi-anchor + pixel edge detector
    public var lockedShopBounds: DetectedShopGridBounds?

    enum CodingKeys: String, CodingKey {
        case resolutionKey, uiScale, safeZoneInsetRatio
        case shopOffsetX, shopOffsetY, shopWidthScale, augmentOffsetX, augmentOffsetY
        case lockedShopBounds
    }

    public init(
        resolutionKey: String = "default_16_9",
        uiScale: Double = 1.0,
        safeZoneInsetRatio: Double = 0.0,
        shopOffsetX: Double = 0.0,
        shopOffsetY: Double = 0.0,
        shopWidthScale: Double = 1.0,
        augmentOffsetX: Double = 0.0,
        augmentOffsetY: Double = 0.0,
        lockedShopBounds: DetectedShopGridBounds? = nil
    ) {
        self.resolutionKey = resolutionKey
        self.uiScale = uiScale
        self.safeZoneInsetRatio = safeZoneInsetRatio
        self.shopOffsetX = shopOffsetX
        self.shopOffsetY = shopOffsetY
        self.shopWidthScale = shopWidthScale
        self.augmentOffsetX = augmentOffsetX
        self.augmentOffsetY = augmentOffsetY
        self.lockedShopBounds = lockedShopBounds
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        resolutionKey = (try? c.decodeIfPresent(String.self, forKey: .resolutionKey)) ?? "default_16_9"
        uiScale = (try? c.decodeIfPresent(Double.self, forKey: .uiScale)) ?? 1.0
        safeZoneInsetRatio = (try? c.decodeIfPresent(Double.self, forKey: .safeZoneInsetRatio)) ?? 0.0
        shopOffsetX = (try? c.decodeIfPresent(Double.self, forKey: .shopOffsetX)) ?? 0.0
        shopOffsetY = (try? c.decodeIfPresent(Double.self, forKey: .shopOffsetY)) ?? 0.0
        shopWidthScale = (try? c.decodeIfPresent(Double.self, forKey: .shopWidthScale)) ?? 1.0
        augmentOffsetX = (try? c.decodeIfPresent(Double.self, forKey: .augmentOffsetX)) ?? 0.0
        augmentOffsetY = (try? c.decodeIfPresent(Double.self, forKey: .augmentOffsetY)) ?? 0.0
        lockedShopBounds = try? c.decodeIfPresent(DetectedShopGridBounds.self, forKey: .lockedShopBounds)
    }

    public static let `default` = HUDCalibrationProfile()

    public static func unrealDefault(winW: Double, winH: Double, uiScale: Double) -> HUDCalibrationProfile {
        let key = resolutionKey(winW: winW, winH: winH, uiScale: uiScale)
        return HUDCalibrationProfile(
            resolutionKey: key,
            uiScale: uiScale,
            safeZoneInsetRatio: 0.0
        )
    }

    public static func resolutionKey(winW: Double, winH: Double, uiScale: Double) -> String {
        "\(Int(winW.rounded()))x\(Int(winH.rounded()))_ui\(Int((uiScale * 100).rounded()))"
    }
}

public enum HUDCalibrationStore {
    public static var calibrationFileURL: URL {
        MetaDatabase.appSupportDirectory.appendingPathComponent("hud_calibration.json")
    }

    public static var otaLayoutFileURL: URL {
        MetaDatabase.appSupportDirectory.appendingPathComponent("hud_layouts_ota.json")
    }

    public static func loadAll() -> [String: HUDCalibrationProfile] {
        TFTLocalDatabase.shared.loadHUDCalibrations()
    }

    public static func loadProfile(winW: Double, winH: Double, uiScale: Double) -> HUDCalibrationProfile {
        let key = HUDCalibrationProfile.resolutionKey(winW: winW, winH: winH, uiScale: uiScale)
        let map = loadAll()
        if let hit = map[key] {
            return hit
        }
        return HUDCalibrationProfile.unrealDefault(winW: winW, winH: winH, uiScale: uiScale)
    }

    public static func saveProfile(_ profile: HUDCalibrationProfile) {
        try? TFTLocalDatabase.shared.saveHUDCalibration(profile, isOTA: false)
    }

    public static func saveOTALayouts(_ layouts: [String: HUDCalibrationProfile]) {
        for (_, profile) in layouts {
            try? TFTLocalDatabase.shared.saveHUDCalibration(profile, isOTA: true)
        }
    }

    /// Reads UIScale & display settings from Riot's Unreal Engine GameUserSettings.ini or macOS League/TFT Config.
    public static func readUnrealUIScale() -> Double {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let iniURL = home.appendingPathComponent("Library/Application Support/Epic/TFT/Saved/Config/MacClient/GameUserSettings.ini")
        if let text = try? String(contentsOf: iniURL, encoding: .utf8),
           let val = extractRegexDouble(#"UIScale=([0-9]+(?:\.[0-9]+)?)"#, in: text),
           (0.5...1.6).contains(val) {
            return val
        }

        // Check Riot macOS League/TFT config paths (PersistedSettings.json & game.cfg)
        let lolConfigDirs = [
            URL(fileURLWithPath: "/Applications/League of Legends.app/Contents/LoL/Config"),
            home.appendingPathComponent("Library/Application Support/Riot Games/League of Legends/Config")
        ]
        for dir in lolConfigDirs {
            let persistedURL = dir.appendingPathComponent("PersistedSettings.json")
            if let text = try? String(contentsOf: persistedURL, encoding: .utf8),
               let globalScale = extractRegexDouble(#""name"\s*:\s*"GlobalScale"[^}]*?"value"\s*:\s*"([0-9]+(?:\.[0-9]+)?)"#, in: text),
               (0.5...1.6).contains(globalScale),
               abs(globalScale - 1.0) > 0.005 {
                return globalScale
            }
            let gameCfgURL = dir.appendingPathComponent("game.cfg")
            if let text = try? String(contentsOf: gameCfgURL, encoding: .utf8),
               let globalScale = extractRegexDouble(#"GlobalScale=([0-9]+(?:\.[0-9]+)?)"#, in: text),
               (0.5...1.6).contains(globalScale),
               abs(globalScale - 1.0) > 0.005 {
                return globalScale
            }
        }
        return 1.0
    }

    /// Reads Riot `HUDScale` (`0.0...1.0`) from macOS `PersistedSettings.json` or `game.cfg`, normalized to `[0.78...1.0]`.
    public static func readRiotHUDScale() -> Double {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let lolConfigDirs = [
            URL(fileURLWithPath: "/Applications/League of Legends.app/Contents/LoL/Config"),
            home.appendingPathComponent("Library/Application Support/Riot Games/League of Legends/Config")
        ]
        for dir in lolConfigDirs {
            let persistedURL = dir.appendingPathComponent("PersistedSettings.json")
            if let text = try? String(contentsOf: persistedURL, encoding: .utf8),
               let hud = extractRegexDouble(#""name"\s*:\s*"HUDScale"[^}]*?"value"\s*:\s*"([0-9]+(?:\.[0-9]+)?)"#, in: text),
               (0.0...1.0).contains(hud) {
                return hud >= 0.995 ? 1.0 : (0.78 + 0.22 * hud)
            }
            let gameCfgURL = dir.appendingPathComponent("game.cfg")
            if let text = try? String(contentsOf: gameCfgURL, encoding: .utf8),
               let hud = extractRegexDouble(#"HUDScale=([0-9]+(?:\.[0-9]+)?)"#, in: text),
               (0.0...1.0).contains(hud) {
                return hud >= 0.995 ? 1.0 : (0.78 + 0.22 * hud)
            }
        }
        return 1.0
    }

    private static func extractRegexDouble(_ pattern: String, in text: String) -> Double? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return Double(text[range])
    }
}

public enum HUDGeometryResolver {
    /// Fits a linear 1D Shop Grid (`X_i = X_0 + i * Stride`) directly from >= 2 OCR shop observations.
    /// Because TFT shop names are left-aligned inside each equal-width slot, even short names like "Zac"
    /// obey exact horizontal spacing across their left text edges (`obs.normX - obs.width * 0.5`).
    public static func solveShopGridFromOCR(
        slots: [LocatedShopSlot],
        winW: Double,
        winH: Double
    ) -> DetectedShopGridBounds? {
        let sorted = slots.sorted { ($0.normX - $0.normWidth * 0.5) < ($1.normX - $1.normWidth * 0.5) }
        guard sorted.count >= 2, winW > 100, winH > 100 else { return nil }

        let scale = TFTSpatialLayout.hudScale(winW: winW, winH: winH)
        let refStrideNorm = (200.0 * scale) / winW
        let refFirstLeftNorm = (winW * 0.5 - 485.0 * scale) / winW

        let leftEdges = sorted.map { max(0.10, $0.normX - $0.normWidth * 0.5) }
        let k = leftEdges.count
        var combinations: [[Int]] = []

        func backtrack(start: Int, current: [Int]) {
            if current.count == k {
                combinations.append(current)
                return
            }
            if start > 4 { return }
            let remaining = k - current.count
            guard 5 - start >= remaining else { return }
            for idx in start..<5 {
                backtrack(start: idx + 1, current: current + [idx])
            }
        }
        backtrack(start: 0, current: [])

        var bestFit: (cost: Double, x0: Double, stride: Double, mse: Double)?
        for combo in combinations {
            let s0 = Double(combo[0])
            let sLast = Double(combo[k - 1])
            let sSpan = sLast - s0
            guard sSpan >= 1.0 else { continue }

            let stride = (leftEdges[k - 1] - leftEdges[0]) / sSpan
            guard stride >= refStrideNorm * 0.72 && stride <= refStrideNorm * 1.32 else { continue }

            let x0 = leftEdges[0] - s0 * stride
            guard x0 >= 0.14 && x0 <= 0.42 else { continue }
            guard x0 + 5.0 * stride <= 0.90 else { continue }

            var mse = 0.0
            for i in 0..<k {
                let pred = x0 + Double(combo[i]) * stride
                let err = leftEdges[i] - pred
                mse += err * err
            }
            mse /= Double(k)
            guard mse <= 0.00035 else { continue }

            // Regularize tie-breaks (especially when k == 2) toward reference stride & origin
            let stridePenalty = abs(stride - refStrideNorm) / max(0.001, refStrideNorm)
            let originPenalty = abs(x0 - refFirstLeftNorm)
            let totalCost = mse * 1200.0 + stridePenalty * 0.28 + originPenalty * 0.22

            if bestFit == nil || totalCost < bestFit!.cost {
                bestFit = (totalCost, x0, stride, mse)
            }
        }

        guard let fit = bestFit else { return nil }

        let cardWidthNorm = fit.stride * 0.96
        let paddingLeftNorm = fit.stride * 0.025
        let firstCenterNormX = (fit.x0 - paddingLeftNorm) + cardWidthNorm * 0.5
        let avgTextBottomNormY = sorted.map { $0.normYTop + $0.normHeight }.reduce(0.0, +) / Double(k)
        let cardBottomNormY = min(0.996, max(0.88, avgTextBottomNormY + 0.006))
        let cardHeightNorm = cardWidthNorm * (148.0 / 192.0) * (winW / winH)
        let cardTopNormY = max(0.75, cardBottomNormY - cardHeightNorm)
        let confidence = min(0.98, 0.72 + Double(k) * 0.05 - fit.mse * 300.0)

        return DetectedShopGridBounds(
            firstSlotCenterNormX: firstCenterNormX,
            slotStrideNormX: fit.stride,
            cardWidthNorm: cardWidthNorm,
            cardTopNormY: cardTopNormY,
            cardBottomNormY: cardBottomNormY,
            confidence: max(0.65, confidence)
        )
    }

    /// Blends live OCR + Pixel Grid detections into the active calibration profile smoothly without jitter.
    public static func refine(
        profile: HUDCalibrationProfile,
        telemetry: GameTelemetry,
        winW: Double,
        winH: Double
    ) -> HUDCalibrationProfile {
        var next = profile
        guard winW > 100, winH > 100 else { return next }

        let ocrBounds = solveShopGridFromOCR(slots: telemetry.locatedShopSlots, winW: winW, winH: winH)
        let refStrideNorm = (200.0 * TFTSpatialLayout.hudScale(winW: winW, winH: winH)) / winW

        // Prefer OCR linear fit whenever >= 2 shop slots align cleanly; only use pixel detector
        // when shop units are actually visible (never drift during combat/empty-shop frames).
        let candidateBounds: DetectedShopGridBounds? = {
            if let ocrBounds {
                return ocrBounds
            }
            if !telemetry.shopUnits.isEmpty,
               let pix = telemetry.detectedShopBounds,
               pix.confidence >= 0.74 {
                return pix
            }
            return nil
        }()

        if let cand = candidateBounds {
            // Reject outlier stride jumps (> 28% off expected HUD stride)
            let strideDeltaRatio = abs(cand.slotStrideNormX - refStrideNorm) / max(0.0001, refStrideNorm)
            guard strideDeltaRatio <= 0.28 else { return next }

            if let prev = next.lockedShopBounds {
                let alpha = ocrBounds != nil ? 0.35 : 0.20
                next.lockedShopBounds = DetectedShopGridBounds(
                    firstSlotCenterNormX: prev.firstSlotCenterNormX * (1 - alpha) + cand.firstSlotCenterNormX * alpha,
                    slotStrideNormX: prev.slotStrideNormX * (1 - alpha) + cand.slotStrideNormX * alpha,
                    cardWidthNorm: prev.cardWidthNorm * (1 - alpha) + cand.cardWidthNorm * alpha,
                    cardTopNormY: prev.cardTopNormY * (1 - alpha) + cand.cardTopNormY * alpha,
                    cardBottomNormY: prev.cardBottomNormY * (1 - alpha) + cand.cardBottomNormY * alpha,
                    confidence: max(prev.confidence, cand.confidence)
                )
            } else {
                next.lockedShopBounds = cand
            }
        }

        return next
    }
}

/// Self-calibrating Riot UMG 1920×1080 reference & live-locked HUD geometry for Teamfight Tactics.
public enum TFTSpatialLayout {
    /// Reference 1920×1080 horizontal offsets from screen center (x = 960) for the 5 Shop Cards:
    /// Card centers in 1080p: [575, 775, 975, 1175, 1375] -> offsets [-385, -185, +15, +215, +415]
    public static let shopSlotCenterOffsets1080: [Double] = [-385.0, -185.0, 15.0, 215.0, 415.0]

    /// Reference 1920×1080 horizontal offsets from screen center (x = 960) for the 3 Augment Cards:
    /// Card centers in 1080p: [552, 960, 1365] -> offsets [-408, 0, +405]
    public static let augmentSlotCenterOffsets1080: [Double] = [-408.0, 0.0, 405.0]

    public static func hudScale(winW: Double, winH: Double) -> Double {
        min(winW / 1920.0, winH / 1080.0)
    }

    /// Maps any normalized X inside a Shop Card into its Shop Slot index (0...4), respecting calibrated bounds when available.
    public static func shopSlotIndex(
        normX: Double,
        winW: Double,
        winH: Double,
        profile: HUDCalibrationProfile = .default
    ) -> Int {
        if let locked = profile.lockedShopBounds {
            let leftEdge0 = locked.firstSlotCenterNormX - locked.slotStrideNormX * 0.5
            let rawSlot = Int(floor((normX - leftEdge0) / max(0.01, locked.slotStrideNormX)))
            return min(4, max(0, rawSlot))
        }
        let scale = hudScale(winW: winW, winH: winH) * profile.uiScale * (1.0 - profile.safeZoneInsetRatio)
        let obsX = normX * winW - profile.shopOffsetX * hudScale(winW: winW, winH: winH)
        let shopLeftEdge = winW * 0.5 - 485.0 * scale * profile.shopWidthScale
        let slotStride = 200.0 * scale * profile.shopWidthScale
        let rawSlot = Int(floor((obsX - shopLeftEdge) / max(1.0, slotStride)))
        return min(4, max(0, rawSlot))
    }

    public static func shopCardBox(
        normX: Double,
        normYTop: Double,
        winW: Double,
        winH: Double,
        profile: HUDCalibrationProfile = .default
    ) -> SpatialCardBox {
        let slot = shopSlotIndex(normX: normX, winW: winW, winH: winH, profile: profile)
        let base = shopCardBox(slotIndex: slot, winW: winW, winH: winH, profile: profile)
        if profile.lockedShopBounds == nil, (0.76...0.992).contains(normYTop) {
            let baseScale = hudScale(winW: winW, winH: winH)
            let measuredBottomY = min(
                winH - 2.0,
                max(winH * 0.82, normYTop * winH + 26.0 * base.uiScale + profile.shopOffsetY * baseScale)
            )
            let cardCenterY = measuredBottomY - base.frameHeight * 0.5
            let badgeY = measuredBottomY - base.frameHeight + 2.0 * base.uiScale
            return SpatialCardBox(
                slotIndex: base.slotIndex,
                frameCenterX: base.frameCenterX,
                frameCenterY: cardCenterY,
                frameWidth: base.frameWidth,
                frameHeight: base.frameHeight,
                badgeX: base.badgeX,
                badgeY: badgeY,
                uiScale: base.uiScale
            )
        }
        return base
    }

    public static func shopCardBox(
        slotIndex: Int,
        winW: Double,
        winH: Double,
        profile: HUDCalibrationProfile = .default
    ) -> SpatialCardBox {
        let slot = min(4, max(0, slotIndex))
        let baseScale = hudScale(winW: winW, winH: winH)

        if let locked = profile.lockedShopBounds {
            let centerX = (locked.firstSlotCenterNormX + Double(slot) * locked.slotStrideNormX) * winW
                + profile.shopOffsetX * baseScale
            let cardW = locked.cardWidthNorm * winW * profile.shopWidthScale
            let cardBottomY = locked.cardBottomNormY * winH + profile.shopOffsetY * baseScale
            let cardTopY = locked.cardTopNormY * winH + profile.shopOffsetY * baseScale
            let cardH = max(40.0, cardBottomY - cardTopY)
            let cardCenterY = cardBottomY - cardH * 0.5
            let badgeY = cardTopY + 2.0 * baseScale

            return SpatialCardBox(
                slotIndex: slot,
                frameCenterX: centerX,
                frameCenterY: cardCenterY,
                frameWidth: cardW,
                frameHeight: cardH,
                badgeX: centerX,
                badgeY: badgeY,
                uiScale: baseScale * profile.uiScale
            )
        }

        let scale = baseScale * profile.uiScale * (1.0 - profile.safeZoneInsetRatio)
        let centerX = winW * 0.5
            + shopSlotCenterOffsets1080[slot] * scale * profile.shopWidthScale
            + profile.shopOffsetX * baseScale

        let cardW = 192.0 * scale * profile.shopWidthScale
        let cardH = 148.0 * scale
        let cardBottomY = winH - 8.0 * scale + profile.shopOffsetY * baseScale
        let cardCenterY = cardBottomY - cardH * 0.5
        let badgeY = cardBottomY - cardH + 2.0 * scale

        return SpatialCardBox(
            slotIndex: slot,
            frameCenterX: centerX,
            frameCenterY: cardCenterY,
            frameWidth: cardW,
            frameHeight: cardH,
            badgeX: centerX,
            badgeY: badgeY,
            uiScale: scale
        )
    }

    public static func augmentSlotIndex(normX: Double, winW: Double, winH: Double) -> Int {
        let scale = hudScale(winW: winW, winH: winH)
        let obsX = normX * winW
        var bestSlot = 1
        var bestDist = Double.greatestFiniteMagnitude
        for (i, offset) in augmentSlotCenterOffsets1080.enumerated() {
            let cx = winW * 0.5 + offset * scale
            let d = abs(obsX - cx)
            if d < bestDist {
                bestDist = d
                bestSlot = i
            }
        }
        return bestSlot
    }

    public static func augmentCardBox(
        normX: Double,
        normYTop: Double,
        winW: Double,
        winH: Double,
        profile: HUDCalibrationProfile = .default
    ) -> SpatialCardBox {
        let baseScale = hudScale(winW: winW, winH: winH)
        let scale = baseScale * profile.uiScale
        let slot = augmentSlotIndex(normX: normX, winW: winW, winH: winH)
        let refCenterX = winW * 0.5 + augmentSlotCenterOffsets1080[slot] * scale
        let obsCenterX = normX * winW
        let blendedBaseX = abs(obsCenterX - refCenterX) <= 60.0 * scale
            ? (0.65 * refCenterX + 0.35 * obsCenterX)
            : refCenterX
        let centerX = blendedBaseX + profile.augmentOffsetX * baseScale

        let cardW = 336.0 * scale
        let cardH = 510.0 * scale
        let cardCenterY = winH * 0.5 + 3.0 * scale + profile.augmentOffsetY * baseScale
        let cardTopY = cardCenterY - cardH * 0.5
        let badgeY = max(28.0 * scale, cardTopY - 26.0 * scale)

        return SpatialCardBox(
            slotIndex: slot,
            frameCenterX: centerX,
            frameCenterY: cardCenterY,
            frameWidth: cardW,
            frameHeight: cardH,
            badgeX: centerX,
            badgeY: badgeY,
            uiScale: scale
        )
    }
}
