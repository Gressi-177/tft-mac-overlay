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

/// Exact Riot Unreal Engine (UMG) 1920×1080 reference HUD geometry for Teamfight Tactics.
/// Scales proportionally across 1920×1080, 2560×1440, 1280×720, 16:10 Retina, and ultrawide displays.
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

    /// Maps any normalized X inside a Shop Card (including left-aligned short names like "Zac" at x=500/1920)
    /// into its exact Shop Slot index (0...4).
    public static func shopSlotIndex(normX: Double, winW: Double, winH: Double) -> Int {
        let scale = hudScale(winW: winW, winH: winH)
        let obsX = normX * winW
        let shopLeftEdge = winW * 0.5 - 485.0 * scale // 475px on 1920x1080 (Slot 0 starts at ~479px)
        let slotStride = 200.0 * scale
        let rawSlot = Int(floor((obsX - shopLeftEdge) / max(1.0, slotStride)))
        return min(4, max(0, rawSlot))
    }

    public static func shopCardBox(normX: Double, normYTop: Double, winW: Double, winH: Double) -> SpatialCardBox {
        let scale = hudScale(winW: winW, winH: winH)
        let slot = shopSlotIndex(normX: normX, winW: winW, winH: winH)
        let centerX = winW * 0.5 + shopSlotCenterOffsets1080[slot] * scale

        let cardW = 192.0 * scale
        let cardH = 148.0 * scale
        let cardBottomY = winH - 8.0 * scale
        let cardCenterY = cardBottomY - cardH * 0.5
        // Straddles the top border of the shop card (926px on 1080p, cleanly below Gold at 883..909px)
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

    public static func augmentCardBox(normX: Double, normYTop: Double, winW: Double, winH: Double) -> SpatialCardBox {
        let scale = hudScale(winW: winW, winH: winH)
        let slot = augmentSlotIndex(normX: normX, winW: winW, winH: winH)
        let centerX = winW * 0.5 + augmentSlotCenterOffsets1080[slot] * scale

        // In 1920x1080: Augment card spans y = 288..798 (height = 510, width = 336, center Y = 543)
        let cardW = 336.0 * scale
        let cardH = 510.0 * scale
        let cardCenterY = winH * 0.5 + 3.0 * scale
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

    public static func hudTempoPillPosition(normX: Double, normYTop: Double, winW: Double, winH: Double) -> (x: Double, y: Double, uiScale: Double) {
        let scale = hudScale(winW: winW, winH: winH)
        // Anchored directly above the Buy XP [F] / Level bar in bottom-left of Shop HUD (x=380, y=862 on 1080p)
        let posX = max(170.0 * scale, winW * 0.5 - 560.0 * scale)
        let posY = winH - 216.0 * scale
        return (posX, posY, scale)
    }
}
