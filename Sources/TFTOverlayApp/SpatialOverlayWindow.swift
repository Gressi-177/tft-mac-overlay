import AppKit
import SwiftUI
import TFTDomain

/// A 100% click-through (by default, temporarily interactive during `⌥C` calibration)
/// and ScreenCaptureKit-invisible (`sharingType = .none`) AR overlay panel aligned 1:1 over TFT.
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

    override public var canBecomeKey: Bool { !ignoresMouseEvents }
    override public var canBecomeMain: Bool { false }

    public func setInteractive(_ interactive: Bool) {
        self.ignoresMouseEvents = !interactive
        if interactive {
            self.makeKeyAndOrderFront(nil)
        }
    }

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
                        case let .shopCard(unit, role, itemsVI, copiesHint):
                            SpatialShopCardOverlay(
                                store: store,
                                unit: unit,
                                role: role,
                                itemsVI: itemsVI,
                                copiesHint: copiesHint,
                                normX: marker.normX,
                                normYTop: marker.normYTop,
                                winW: w,
                                winH: h
                            )

                        case let .augmentCard(augment, rank, totalCount, synergyNote, statLine):
                            if store.dismissedAugmentsForStage != (store.telemetry.stage?.label ?? "aug") {
                                SpatialAugmentCardOverlay(
                                    store: store,
                                    augment: augment,
                                    rank: rank,
                                    totalCount: totalCount,
                                    synergyNote: synergyNote,
                                    statLine: statLine,
                                    normX: marker.normX,
                                    normYTop: marker.normYTop,
                                    winW: w,
                                    winH: h
                                )
                            }

                        case let .xpButtonCallout(fLabel, highlight):
                            SpatialXPButtonOverlay(
                                store: store,
                                fLabel: fLabel,
                                highlight: highlight,
                                winW: w,
                                winH: h
                            )

                        case let .rerollButtonCallout(dLabel, rollTone, mathHint):
                            SpatialRerollButtonOverlay(
                                store: store,
                                dLabel: dLabel,
                                rollTone: rollTone,
                                mathHint: mathHint,
                                winW: w,
                                winH: h
                            )
                        }
                    }

                    if store.isCalibratingHUD {
                        SpatialCalibrationInteractiveLayer(store: store, winW: w, winH: h)
                    }
                }
                .frame(width: w, height: h)
                .allowsHitTesting(store.isCalibratingHUD)
            }
        }
    }
}

// MARK: - 1. In-Place Shop Slot Highlight, BiS Items & Buy Role Badge

private struct SpatialShopCardOverlay: View {
    @ObservedObject var store: OverlayStateStore
    let unit: UnitRecord
    let role: SpatialShopBuyRole
    let itemsVI: [String]
    let copiesHint: String?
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
            winH: Double(winH),
            profile: store.calibrationProfile
        )
        let fontScale = CGFloat(max(0.85, min(1.35, box.uiScale)))

        ZStack {
            RoundedRectangle(cornerRadius: 8 * fontScale)
                .stroke(accentColor, lineWidth: 3.0 * fontScale)
                .background(
                    RoundedRectangle(cornerRadius: 8 * fontScale)
                        .fill(accentColor.opacity(0.08))
                )
                .shadow(color: accentColor.opacity(0.85), radius: 8 * fontScale, x: 0, y: 0)
                .frame(width: box.frameWidth, height: box.frameHeight)
                .position(x: box.frameCenterX, y: box.frameCenterY)

            // Mini BiS Item Icons + Copies Hint tucked neatly inside top of card (never blocks name/gold)
            if !itemsVI.isEmpty || copiesHint != nil {
                HStack(spacing: 3 * fontScale) {
                    ForEach(Array(itemsVI.prefix(3).enumerated()), id: \.offset) { _, itName in
                        CachedRemoteImage(
                            url: store.db.itemIconURL(forNameVI: itName),
                            fallbackText: itName,
                            fallbackColor: accentColor,
                            size: 16 * fontScale,
                            cornerRadius: 3.5 * fontScale
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 3.5 * fontScale)
                                .stroke(Color.black.opacity(0.85), lineWidth: 1)
                        )
                    }
                    if let copiesHint, !copiesHint.isEmpty {
                        Text(copiesHint)
                            .font(.system(size: 8.5 * fontScale, weight: .heavy))
                            .foregroundColor(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 4 * fontScale)
                            .padding(.vertical, 1.5 * fontScale)
                            .background(Color.black.opacity(0.75))
                            .cornerRadius(3.5 * fontScale)
                    }
                }
                .padding(3 * fontScale)
                .background(Color.black.opacity(0.55))
                .cornerRadius(5 * fontScale)
                .fixedSize()
                .position(
                    x: box.frameCenterX,
                    y: box.frameCenterY - box.frameHeight * 0.5 + 21 * fontScale
                )
            }

            // Crisp Role Pill straddling the top border of the Shop card
            Text(role.rawValue)
                .font(.system(size: 10.5 * fontScale, weight: .black))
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

// MARK: - 2. In-Place Augment Card Tier, AVP Delta & #1 Pick Verdict

private struct SpatialAugmentCardOverlay: View {
    @ObservedObject var store: OverlayStateStore
    let augment: AugmentRecord
    let rank: Int
    let totalCount: Int
    let synergyNote: String?
    let statLine: String?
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
            winH: Double(winH),
            profile: store.calibrationProfile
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

                    if let statLine, !statLine.isEmpty {
                        Text(statLine)
                            .font(.system(size: 9.5 * fontScale, weight: .bold, design: .monospaced))
                            .foregroundColor(isAvoid ? .white.opacity(0.92) : .black.opacity(0.8))
                            .lineLimit(1)
                    }

                    if let synergyNote, !synergyNote.isEmpty {
                        Text(synergyNote)
                            .font(.system(size: 10.0 * fontScale, weight: .bold))
                            .foregroundColor(isAvoid ? .white.opacity(0.9) : .black.opacity(0.88))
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

// MARK: - 3. Separate Buy XP [F] Button Highlight & Compact Left Callout

private struct SpatialXPButtonOverlay: View {
    @ObservedObject var store: OverlayStateStore
    let fLabel: String
    let highlight: Bool
    let winW: CGFloat
    let winH: CGFloat

    var body: some View {
        let box = TFTSpatialLayout.xpButtonBox(
            winW: Double(winW),
            winH: Double(winH),
            profile: store.calibrationProfile
        )
        let fontScale = CGFloat(max(0.82, min(1.30, box.uiScale)))
        let badgeContainerW = min(225 * fontScale, max(120, CGFloat(box.badgeX) - 6))

        ZStack {
            RoundedRectangle(cornerRadius: 7 * fontScale)
                .stroke(highlight ? Color.purple : Color.purple.opacity(0.45), lineWidth: (highlight ? 2.5 : 1.4) * fontScale)
                .background(
                    RoundedRectangle(cornerRadius: 7 * fontScale)
                        .fill(highlight ? Color.purple.opacity(0.10) : Color.clear)
                )
                .shadow(color: highlight ? Color.purple.opacity(0.75) : .clear, radius: 6 * fontScale)
                .frame(width: box.frameWidth, height: box.frameHeight)
                .position(x: box.frameCenterX, y: box.frameCenterY)

            HStack(spacing: 4 * fontScale) {
                Spacer(minLength: 0)
                HStack(spacing: 4 * fontScale) {
                    Text("F")
                        .font(.system(size: 10 * fontScale, weight: .black, design: .monospaced))
                        .padding(.horizontal, 4.5 * fontScale).padding(.vertical, 1.5 * fontScale)
                        .background(Color.purple)
                        .foregroundColor(.white)
                        .cornerRadius(3.5 * fontScale)
                    Text(fLabel)
                        .font(.system(size: 10 * fontScale, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.trailing)
                }
                .padding(.horizontal, 7 * fontScale)
                .padding(.vertical, 4 * fontScale)
                .background(Color(red: 0.06, green: 0.08, blue: 0.14).opacity(0.93))
                .overlay(RoundedRectangle(cornerRadius: 6 * fontScale).stroke(Color.purple.opacity(0.7), lineWidth: 1.2))
                .cornerRadius(6 * fontScale)
                .shadow(color: Color.black.opacity(0.75), radius: 4, x: 0, y: 1)
            }
            .frame(width: badgeContainerW, alignment: .trailing)
            .position(x: CGFloat(box.badgeX) - badgeContainerW * 0.5, y: box.badgeY)
        }
    }
}

// MARK: - 4. Separate Reroll [D] Button Highlight, Lock Guard & Rolldown Math Callout

private struct SpatialRerollButtonOverlay: View {
    @ObservedObject var store: OverlayStateStore
    let dLabel: String
    let rollTone: String
    let mathHint: String?
    let winW: CGFloat
    let winH: CGFloat

    private var rollColor: Color {
        switch rollTone {
        case "allin": return Color(red: 0.18, green: 0.94, blue: 0.54) // Bright Go-Roll Green!
        case "slow": return Color(red: 1.0, green: 0.80, blue: 0.22)
        default: return Color(red: 0.98, green: 0.40, blue: 0.38)     // Hold / Do Not Roll Red
        }
    }

    private var shortActionTag: String {
        switch rollTone {
        case "allin": return "ROLL!"
        case "slow": return "SLOW"
        default: return "GIỮ V"
        }
    }

    var body: some View {
        let box = TFTSpatialLayout.rerollButtonBox(
            winW: Double(winW),
            winH: Double(winH),
            profile: store.calibrationProfile
        )
        let fontScale = CGFloat(max(0.82, min(1.30, box.uiScale)))
        let badgeContainerW = min(230 * fontScale, max(120, CGFloat(box.badgeX) - 6))

        ZStack {
            RoundedRectangle(cornerRadius: 7 * fontScale)
                .stroke(rollColor, lineWidth: (rollTone == "hold" ? 1.8 : 3.0) * fontScale)
                .background(
                    RoundedRectangle(cornerRadius: 7 * fontScale)
                        .fill(rollColor.opacity(rollTone == "hold" ? 0.05 : 0.12))
                )
                .shadow(color: rollColor.opacity(0.8), radius: 7 * fontScale)
                .frame(width: box.frameWidth, height: box.frameHeight)
                .position(x: box.frameCenterX, y: box.frameCenterY)

            // Compact tag directly on top-right corner of the Reroll button itself
            Text(shortActionTag)
                .font(.system(size: 8.5 * fontScale, weight: .black))
                .foregroundColor(.black)
                .padding(.horizontal, 5 * fontScale)
                .padding(.vertical, 1.5 * fontScale)
                .background(rollColor)
                .cornerRadius(4 * fontScale)
                .position(
                    x: box.frameCenterX + box.frameWidth * 0.5 - 18 * fontScale,
                    y: box.frameCenterY - box.frameHeight * 0.5
                )

            // Crisp detailed pill anchored immediately to the LEFT of the Reroll button (zero overlap!)
            HStack(spacing: 4 * fontScale) {
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 1.5) {
                    HStack(spacing: 4 * fontScale) {
                        Text("D")
                            .font(.system(size: 10 * fontScale, weight: .black, design: .monospaced))
                            .padding(.horizontal, 4.5 * fontScale).padding(.vertical, 1.5 * fontScale)
                            .background(rollColor)
                            .foregroundColor(.black)
                            .cornerRadius(3.5 * fontScale)
                        Text(dLabel)
                            .font(.system(size: 10 * fontScale, weight: .heavy))
                            .foregroundColor(rollColor)
                            .lineLimit(2)
                            .multilineTextAlignment(.trailing)
                    }
                    if let mathHint, !mathHint.isEmpty {
                        Text(mathHint)
                            .font(.system(size: 8.8 * fontScale, weight: .bold, design: .monospaced))
                            .foregroundColor(.white.opacity(0.88))
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 7 * fontScale)
                .padding(.vertical, 4 * fontScale)
                .background(Color(red: 0.06, green: 0.08, blue: 0.14).opacity(0.94))
                .overlay(RoundedRectangle(cornerRadius: 6 * fontScale).stroke(rollColor.opacity(0.85), lineWidth: 1.3))
                .cornerRadius(6 * fontScale)
                .shadow(color: Color.black.opacity(0.78), radius: 4, x: 0, y: 1)
            }
            .frame(width: badgeContainerW, alignment: .trailing)
            .position(x: CGFloat(box.badgeX) - badgeContainerW * 0.5, y: box.badgeY)
        }
    }
}

// MARK: - 5. Interactive HUD Calibration Mode (⌥ + C)

private struct SpatialCalibrationInteractiveLayer: View {
    @ObservedObject var store: OverlayStateStore
    let winW: CGFloat
    let winH: CGFloat

    var body: some View {
        let profile = store.calibrationProfile
        let xpBox = TFTSpatialLayout.xpButtonBox(winW: Double(winW), winH: Double(winH), profile: profile)
        let rollBox = TFTSpatialLayout.rerollButtonBox(winW: Double(winW), winH: Double(winH), profile: profile)

        ZStack {
            // Draw all 5 Shop Slots
            ForEach(0..<5, id: \.self) { idx in
                let b = TFTSpatialLayout.shopCardBox(slotIndex: idx, winW: Double(winW), winH: Double(winH), profile: profile)
                calibFrame(box: b, title: "SHOP #\(idx + 1)", color: UITheme.accentCyan)
            }

            // Draw [F] XP and [D] Reroll button boxes
            calibFrame(box: xpBox, title: "[F] MUA ĐKN", color: .purple)
            calibFrame(box: rollBox, title: "[D] ĐỔI LẠI", color: .green)

            // Calibration Control Card
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text("📐 CĂN KHUNG TRỰC QUAN (\(profile.resolutionKey))")
                        .font(.system(size: 12.5, weight: .black))
                        .foregroundColor(UITheme.accentCyan)
                    Spacer()
                    Button("✕") {
                        store.saveCalibrationProfile()
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.white.opacity(0.7))
                }

                Text("Kéo thanh trượt tới khi các khung nét đứt trùng khít 5 ô Shop, nút [F] Mua ĐKN & [D] Đổi lại.")
                    .font(.system(size: 10.5))
                    .foregroundColor(.white.opacity(0.75))

                HStack(spacing: 12) {
                    calibSlider(title: "Shop X", value: Binding(
                        get: { store.calibrationProfile.shopOffsetX },
                        set: { store.calibrationProfile.shopOffsetX = $0 }
                    ), range: -120...120)

                    calibSlider(title: "Shop Y", value: Binding(
                        get: { store.calibrationProfile.shopOffsetY },
                        set: { store.calibrationProfile.shopOffsetY = $0 }
                    ), range: -80...80)
                }

                HStack(spacing: 12) {
                    calibSlider(title: "Rộng Shop", value: Binding(
                        get: { store.calibrationProfile.shopWidthScale },
                        set: { store.calibrationProfile.shopWidthScale = $0 }
                    ), range: 0.75...1.25)

                    calibSlider(title: "Lõi Y", value: Binding(
                        get: { store.calibrationProfile.augmentOffsetY },
                        set: { store.calibrationProfile.augmentOffsetY = $0 }
                    ), range: -100...100)
                }

                HStack(spacing: 12) {
                    calibSlider(title: "Nút F/D X", value: Binding(
                        get: { store.calibrationProfile.buttonOffsetX },
                        set: { store.calibrationProfile.buttonOffsetX = $0 }
                    ), range: -140...140)

                    calibSlider(title: "Nút F/D Y", value: Binding(
                        get: { store.calibrationProfile.buttonOffsetY },
                        set: { store.calibrationProfile.buttonOffsetY = $0 }
                    ), range: -100...100)
                }

                HStack(spacing: 8) {
                    Button("⚡ Tự Bắt Khung") {
                        Task { await store.autoLockCalibrationFromCurrentFrame() }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.cyan)

                    Button("↺ Mặc Định") {
                        store.resetCalibrationProfile()
                    }
                    .buttonStyle(.bordered)

                    Spacer()

                    Button("✓ Lưu & Khóa Xuyên Chuột") {
                        store.saveCalibrationProfile()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                }
            }
            .padding(14)
            .frame(width: 450)
            .background(Color(red: 0.06, green: 0.08, blue: 0.14).opacity(0.96))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(UITheme.accentCyan, lineWidth: 1.5))
            .cornerRadius(12)
            .shadow(radius: 16)
            .position(x: winW * 0.5, y: max(180, winH * 0.36))
        }
    }

    private func calibFrame(box: SpatialCardBox, title: String, color: Color) -> some View {
        ZStack(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: 6)
                .stroke(color, style: StrokeStyle(lineWidth: 2, dash: [6, 3]))
                .background(color.opacity(0.10))
                .frame(width: box.frameWidth, height: box.frameHeight)
            Text(title)
                .font(.system(size: 9, weight: .black))
                .foregroundColor(.black)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(color)
                .cornerRadius(4)
                .padding(3)
        }
        .position(x: box.frameCenterX, y: box.frameCenterY)
    }

    private func calibSlider(title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.system(size: 10, weight: .bold)).foregroundColor(.white.opacity(0.85))
                Spacer()
                Text(String(format: range.upperBound <= 2 ? "%.2f" : "%.0f", value.wrappedValue))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(UITheme.accentCyan)
            }
            Slider(value: value, in: range)
                .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
    }
}
