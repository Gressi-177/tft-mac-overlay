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
    public var buttonOffsetX: Double
    public var buttonOffsetY: Double
    public var augmentOffsetY: Double

    // Auto-locked live geometry from OCR multi-anchor + pixel edge detector
    public var lockedShopBounds: DetectedShopGridBounds?
    public var lockedXPButton: NormalizedRect?
    public var lockedRerollButton: NormalizedRect?

    public init(
        resolutionKey: String = "default_16_9",
        uiScale: Double = 1.0,
        safeZoneInsetRatio: Double = 0.0,
        shopOffsetX: Double = 0.0,
        shopOffsetY: Double = 0.0,
        shopWidthScale: Double = 1.0,
        buttonOffsetX: Double = 0.0,
        buttonOffsetY: Double = 0.0,
        augmentOffsetY: Double = 0.0,
        lockedShopBounds: DetectedShopGridBounds? = nil,
        lockedXPButton: NormalizedRect? = nil,
        lockedRerollButton: NormalizedRect? = nil
    ) {
        self.resolutionKey = resolutionKey
        self.uiScale = uiScale
        self.safeZoneInsetRatio = safeZoneInsetRatio
        self.shopOffsetX = shopOffsetX
        self.shopOffsetY = shopOffsetY
        self.shopWidthScale = shopWidthScale
        self.buttonOffsetX = buttonOffsetX
        self.buttonOffsetY = buttonOffsetY
        self.augmentOffsetY = augmentOffsetY
        self.lockedShopBounds = lockedShopBounds
        self.lockedXPButton = lockedXPButton
        self.lockedRerollButton = lockedRerollButton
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
        for url in [calibrationFileURL, otaLayoutFileURL] {
            if let data = try? Data(contentsOf: url),
               let map = try? JSONDecoder().decode([String: HUDCalibrationProfile].self, from: data) {
                return map
            }
        }
        return [:]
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
        var map = loadAll()
        map[profile.resolutionKey] = profile
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(map) {
            try? data.write(to: calibrationFileURL, options: .atomic)
        }
    }

    /// Reads UIScale & display settings directly from Riot's Unreal Engine GameUserSettings.ini on macOS.
    public static func readUnrealUIScale() -> Double {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let iniURL = home.appendingPathComponent("Library/Application Support/Epic/TFT/Saved/Config/MacClient/GameUserSettings.ini")
        guard let text = try? String(contentsOf: iniURL, encoding: .utf8) else {
            return 1.0
        }
        let pattern = #"UIScale=([0-9]+(?:\.[0-9]+)?)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text),
              let val = Double(text[range]),
              (0.5...1.6).contains(val) else {
            return 1.0
        }
        return val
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
        let ocrBounds = solveShopGridFromOCR(slots: telemetry.locatedShopSlots, winW: winW, winH: winH)

        // Prefer OCR linear fit when >= 3 shop cards are matched; otherwise use pixel grid detector
        let candidateBounds: DetectedShopGridBounds? = {
            if let ocrBounds, telemetry.locatedShopSlots.count >= 3 {
                return ocrBounds
            }
            if let pix = telemetry.detectedShopBounds, pix.confidence >= 0.65 {
                return pix
            }
            return ocrBounds
        }()

        if let cand = candidateBounds {
            if let prev = next.lockedShopBounds {
                let alpha = 0.35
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

        let scale = TFTSpatialLayout.hudScale(winW: winW, winH: winH)
        let refBtnW = (176.0 * scale) / max(1.0, winW)
        let refBtnH = (62.0 * scale) / max(1.0, winH)
        let stackStepY = (74.0 * scale) / max(1.0, winH)

        if let xp = telemetry.xpButtonAnchor {
            let expanded = NormalizedRect(
                x: xp.x,
                yTop: xp.yTop,
                width: max(refBtnW, xp.width),
                height: max(refBtnH, xp.height)
            )
            next.lockedXPButton = blendRect(prev: next.lockedXPButton, incoming: expanded)
        }
        if let roll = telemetry.rerollButtonAnchor {
            let expanded = NormalizedRect(
                x: roll.x,
                yTop: roll.yTop,
                width: max(refBtnW, roll.width),
                height: max(refBtnH, roll.height)
            )
            next.lockedRerollButton = blendRect(prev: next.lockedRerollButton, incoming: expanded)
        }

        // Cross-derive sibling button if only one of [F] / [D] was observed
        if let xp = next.lockedXPButton, next.lockedRerollButton == nil {
            next.lockedRerollButton = NormalizedRect(
                x: xp.x,
                yTop: min(0.98, xp.yTop + stackStepY),
                width: xp.width,
                height: xp.height
            )
        } else if let roll = next.lockedRerollButton, next.lockedXPButton == nil {
            next.lockedXPButton = NormalizedRect(
                x: roll.x,
                yTop: max(0.75, roll.yTop - stackStepY),
                width: roll.width,
                height: roll.height
            )
        }

        return next
    }

    private static func blendRect(prev: NormalizedRect?, incoming: NormalizedRect) -> NormalizedRect {
        guard let prev else { return incoming }
        let alpha = 0.35
        return NormalizedRect(
            x: prev.x * (1 - alpha) + incoming.x * alpha,
            yTop: prev.yTop * (1 - alpha) + incoming.yTop * alpha,
            width: prev.width * (1 - alpha) + incoming.width * alpha,
            height: prev.height * (1 - alpha) + incoming.height * alpha
        )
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
        return shopCardBox(slotIndex: slot, winW: winW, winH: winH, profile: profile)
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
        let centerX = winW * 0.5 + augmentSlotCenterOffsets1080[slot] * scale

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

    /// Exact bounding box for the Buy XP [F] button ("Mua ĐKN") anchored to live OCR or the left edge of Shop Slot 0.
    public static func xpButtonBox(
        winW: Double,
        winH: Double,
        profile: HUDCalibrationProfile = .default
    ) -> SpatialCardBox {
        let baseScale = hudScale(winW: winW, winH: winH)
        if let locked = profile.lockedXPButton {
            let cx = locked.x * winW + profile.buttonOffsetX * baseScale
            let cy = locked.yTop * winH + profile.buttonOffsetY * baseScale
            let w = max(110.0 * baseScale, locked.width * winW)
            let h = max(40.0 * baseScale, locked.height * winH)
            return SpatialCardBox(
                slotIndex: 0,
                frameCenterX: cx,
                frameCenterY: cy,
                frameWidth: w,
                frameHeight: h,
                badgeX: max(12.0 * baseScale, cx - w * 0.5 - 8.0 * baseScale),
                badgeY: cy,
                uiScale: baseScale * profile.uiScale
            )
        }

        // Derive directly relative to Slot 0 left edge and bottom so it follows Shop geometry cleanly
        let slot0 = shopCardBox(slotIndex: 0, winW: winW, winH: winH, profile: profile)
        let scale = slot0.uiScale
        let btnW = 174.0 * scale
        let btnH = 60.0 * scale
        let cx = slot0.frameCenterX - slot0.frameWidth * 0.5 - btnW * 0.5 - 16.0 * scale + profile.buttonOffsetX * baseScale
        let shopBottomY = slot0.frameCenterY + slot0.frameHeight * 0.5
        let cy = shopBottomY - 116.0 * scale + profile.buttonOffsetY * baseScale

        return SpatialCardBox(
            slotIndex: 0,
            frameCenterX: cx,
            frameCenterY: cy,
            frameWidth: btnW,
            frameHeight: btnH,
            badgeX: max(12.0 * baseScale, cx - btnW * 0.5 - 8.0 * scale),
            badgeY: cy,
            uiScale: scale
        )
    }

    /// Exact bounding box for the Reroll [D] button ("Đổi lại") anchored to live OCR or directly below Buy XP [F].
    public static func rerollButtonBox(
        winW: Double,
        winH: Double,
        profile: HUDCalibrationProfile = .default
    ) -> SpatialCardBox {
        let baseScale = hudScale(winW: winW, winH: winH)
        if let locked = profile.lockedRerollButton {
            let cx = locked.x * winW + profile.buttonOffsetX * baseScale
            let cy = locked.yTop * winH + profile.buttonOffsetY * baseScale
            let w = max(110.0 * baseScale, locked.width * winW)
            let h = max(40.0 * baseScale, locked.height * winH)
            return SpatialCardBox(
                slotIndex: 1,
                frameCenterX: cx,
                frameCenterY: cy,
                frameWidth: w,
                frameHeight: h,
                badgeX: max(12.0 * baseScale, cx - w * 0.5 - 8.0 * baseScale),
                badgeY: cy,
                uiScale: baseScale * profile.uiScale
            )
        }

        let xp = xpButtonBox(winW: winW, winH: winH, profile: profile)
        let scale = xp.uiScale
        let btnH = 62.0 * scale
        let cy = xp.frameCenterY + 72.0 * scale
        return SpatialCardBox(
            slotIndex: 1,
            frameCenterX: xp.frameCenterX,
            frameCenterY: cy,
            frameWidth: xp.frameWidth,
            frameHeight: btnH,
            badgeX: max(12.0 * baseScale, xp.frameCenterX - xp.frameWidth * 0.5 - 8.0 * scale),
            badgeY: cy,
            uiScale: scale
        )
    }
}
