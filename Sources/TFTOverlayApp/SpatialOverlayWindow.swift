import AppKit
import SwiftUI
import TFTDomain

/// A 100% click-through (`ignoresMouseEvents = true`), ScreenCaptureKit-invisible (`sharingType = .none`)
/// transparent AR overlay window aligned 1:1 over the live Teamfight Tactics game window.
@MainActor
public final class SpatialOverlayPanel: NSPanel {
    public init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.isFloatingPanel = true
        self.level = .statusBar
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        self.hidesOnDeactivate = false
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.ignoresMouseEvents = true
        self.sharingType = .none
        self.titleVisibility = .hidden
        self.titlebarAppearsTransparent = true
    }

    override public var canBecomeKey: Bool { false }
    override public var canBecomeMain: Bool { false }

    /// Never let macOS AppKit clamp or shift the overlay frame below the Menu Bar or Notch.
    override public func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

public struct SpatialOverlayRootView: View {
    @ObservedObject var store: OverlayStateStore

    public init(store: OverlayStateStore) {
        self.store = store
    }

    public var body: some View {
        GeometryReader { geo in
            let w = max(320, geo.size.width)
            let h = max(240, geo.size.height)

            if store.enableSpatialOverlay {
                ZStack(alignment: .topLeading) {
                    Color.clear

                    ForEach(store.recommendation.spatialMarkers) { marker in
                        switch marker.payload {
                        case let .shopCard(unit, role, itemsVI):
                            SpatialShopCardOverlay(
                                store: store,
                                unit: unit,
                                role: role,
                                itemsVI: itemsVI,
                                normX: marker.normX,
                                normYTop: marker.normYTop,
                                winW: w,
                                winH: h
                            )

                        case let .augmentCard(augment, rank, totalCount, synergyNote):
                            if store.dismissedAugmentsForStage != (store.telemetry.stage?.label ?? "aug") {
                                SpatialAugmentCardOverlay(
                                    augment: augment,
                                    rank: rank,
                                    totalCount: totalCount,
                                    synergyNote: synergyNote,
                                    normX: marker.normX,
                                    normYTop: marker.normYTop,
                                    winW: w,
                                    winH: h
                                )
                            }

                        case let .hudActionCallout(fLabel, dLabel, rollTone):
                            SpatialHUDTempoPill(
                                fLabel: fLabel,
                                dLabel: dLabel,
                                rollTone: rollTone,
                                normX: marker.normX,
                                normYTop: marker.normYTop,
                                winW: w,
                                winH: h
                            )
                        }
                    }
                }
                .frame(width: w, height: h)
                .allowsHitTesting(false)
            }
        }
    }
}

// MARK: - 1. In-Place Shop Slot Highlight & Buy Role Badge

private struct SpatialShopCardOverlay: View {
    @ObservedObject var store: OverlayStateStore
    let unit: UnitRecord
    let role: SpatialShopBuyRole
    let itemsVI: [String]
    let normX: Double
    let normYTop: Double
    let winW: CGFloat
    let winH: CGFloat

    private var accentColor: Color {
        switch role {
        case .coreCarry:
            return Color(red: 1.0, green: 0.84, blue: 0.18)
        case .itemHolder:
            return Color(red: 1.0, green: 0.62, blue: 0.15)
        case .boardNow:
            return Color(red: 0.14, green: 0.94, blue: 0.50)
        case .benchHold:
            return Color(red: 0.22, green: 0.84, blue: 1.0)
        }
    }

    var body: some View {
        let box = TFTSpatialLayout.shopCardBox(
            normX: normX,
            normYTop: normYTop,
            winW: Double(winW),
            winH: Double(winH)
        )
        let fontScale = CGFloat(max(0.85, min(1.35, box.uiScale)))

        ZStack {
            // Glowing border frame snapped 1:1 to the exact Riot UMG Shop Slot
            RoundedRectangle(cornerRadius: 8 * fontScale)
                .stroke(accentColor, lineWidth: 3.0 * fontScale)
                .background(
                    RoundedRectangle(cornerRadius: 8 * fontScale)
                        .fill(accentColor.opacity(0.07))
                )
                .shadow(color: accentColor.opacity(0.85), radius: 8 * fontScale, x: 0, y: 0)
                .frame(width: box.frameWidth, height: box.frameHeight)
                .position(x: box.frameCenterX, y: box.frameCenterY)

            // Crisp Role Pill straddling the top border of the Shop card
            Text(role.rawValue)
                .font(.system(size: 11 * fontScale, weight: .black))
                .foregroundColor(.black)
                .lineLimit(1)
                .padding(.horizontal, 9 * fontScale)
                .padding(.vertical, 3 * fontScale)
                .background(accentColor)
                .cornerRadius(6 * fontScale)
                .shadow(color: Color.black.opacity(0.85), radius: 4, x: 0, y: 1)
                .fixedSize()
                .position(x: box.badgeX, y: box.badgeY)
        }
    }
}

// MARK: - 2. In-Place Augment Card Tier & #1 Pick Verdict

private struct SpatialAugmentCardOverlay: View {
    let augment: AugmentRecord
    let rank: Int
    let totalCount: Int
    let synergyNote: String?
    let normX: Double
    let normYTop: Double
    let winW: CGFloat
    let winH: CGFloat

    private var isBestPick: Bool {
        rank == 1 && (augment.tier == "S" || augment.tier == "A" || totalCount >= 2)
    }

    private var isAvoid: Bool {
        augment.tier == "C" || augment.tier == "D"
    }

    private var bannerColor: Color {
        if isBestPick {
            return Color(red: 0.14, green: 0.92, blue: 0.52)
        }
        if isAvoid {
            return Color(red: 0.94, green: 0.30, blue: 0.32)
        }
        return UITheme.tierColor(augment.tier)
    }

    private var headlineText: String {
        if isBestPick {
            return "👑 CHỐT LÕI NÀY! • HẠNG \(augment.tier)"
        }
        if isAvoid {
            return "❌ NÉ / ĐỔI LẠI • HẠNG \(augment.tier)"
        }
        return "#\(rank) DÙNG ĐƯỢC • HẠNG \(augment.tier)"
    }

    var body: some View {
        let box = TFTSpatialLayout.augmentCardBox(
            normX: normX,
            normYTop: normYTop,
            winW: Double(winW),
            winH: Double(winH)
        )
        let fontScale = CGFloat(max(0.85, min(1.35, box.uiScale)))

        ZStack {
            if isBestPick {
                RoundedRectangle(cornerRadius: 12 * fontScale)
                    .stroke(bannerColor, lineWidth: 3.5 * fontScale)
                    .background(
                        RoundedRectangle(cornerRadius: 12 * fontScale)
                            .fill(bannerColor.opacity(0.06))
                    )
                    .shadow(color: bannerColor.opacity(0.9), radius: 10 * fontScale, x: 0, y: 0)
                    .frame(width: box.frameWidth, height: box.frameHeight)
                    .position(x: box.frameCenterX, y: box.frameCenterY)
            }

            VStack(spacing: 2) {
                VStack(spacing: 2) {
                    Text(headlineText)
                        .font(.system(size: (isBestPick ? 12.0 : 11.0) * fontScale, weight: .black))
                        .foregroundColor(isAvoid ? .white : .black)
                        .lineLimit(1)

                    if let synergyNote, !synergyNote.isEmpty {
                        Text(synergyNote)
                            .font(.system(size: 10.0 * fontScale, weight: .bold))
                            .foregroundColor(isAvoid ? .white.opacity(0.9) : .black.opacity(0.85))
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 11 * fontScale)
                .padding(.vertical, 5 * fontScale)
                .background(bannerColor)
                .cornerRadius(8 * fontScale)
                .shadow(color: Color.black.opacity(0.85), radius: 6, x: 0, y: 2)

                Text("▼")
                    .font(.system(size: 10 * fontScale, weight: .black))
                    .foregroundColor(bannerColor)
                    .offset(y: -3)
            }
            .fixedSize()
            .position(x: box.badgeX, y: box.badgeY)
        }
    }
}

// MARK: - 3. In-Place Bottom-Left F / D Tempo Pill

private struct SpatialHUDTempoPill: View {
    let fLabel: String
    let dLabel: String
    let rollTone: String
    let normX: Double
    let normYTop: Double
    let winW: CGFloat
    let winH: CGFloat

    private var rollColor: Color {
        switch rollTone {
        case "allin": return Color(red: 1.0, green: 0.42, blue: 0.36)
        case "slow": return Color(red: 1.0, green: 0.84, blue: 0.26)
        default: return UITheme.accentCyan
        }
    }

    var body: some View {
        let pos = TFTSpatialLayout.hudTempoPillPosition(
            normX: normX,
            normYTop: normYTop,
            winW: Double(winW),
            winH: Double(winH)
        )
        let fontScale = CGFloat(max(0.85, min(1.30, pos.uiScale)))

        HStack(spacing: 6 * fontScale) {
            HStack(spacing: 3 * fontScale) {
                Text("F")
                    .font(.system(size: 10 * fontScale, weight: .black, design: .monospaced))
                    .padding(.horizontal, 4.5 * fontScale).padding(.vertical, 1.5 * fontScale)
                    .background(Color.purple)
                    .foregroundColor(.white)
                    .cornerRadius(3.5 * fontScale)
                Text(fLabel)
                    .font(.system(size: 10.5 * fontScale, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
            }

            Divider().frame(height: 13 * fontScale).background(Color.white.opacity(0.25))

            HStack(spacing: 3 * fontScale) {
                Text("D")
                    .font(.system(size: 10 * fontScale, weight: .black, design: .monospaced))
                    .padding(.horizontal, 4.5 * fontScale).padding(.vertical, 1.5 * fontScale)
                    .background(rollColor)
                    .foregroundColor(.black)
                    .cornerRadius(3.5 * fontScale)
                Text(dLabel)
                    .font(.system(size: 10.5 * fontScale, weight: .heavy))
                    .foregroundColor(rollColor)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 10 * fontScale)
        .padding(.vertical, 5 * fontScale)
        .background(Color(red: 0.06, green: 0.08, blue: 0.13).opacity(0.92))
        .overlay(
            RoundedRectangle(cornerRadius: 7 * fontScale)
                .stroke(rollColor.opacity(0.65), lineWidth: 1.3)
        )
        .cornerRadius(7 * fontScale)
        .shadow(color: Color.black.opacity(0.75), radius: 5, x: 0, y: 2)
        .fixedSize()
        .position(x: pos.x, y: pos.y)
    }
}
