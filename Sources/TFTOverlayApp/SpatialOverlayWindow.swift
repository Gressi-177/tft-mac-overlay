import AppKit
import SwiftUI
import TFTDomain

/// A 100% click-through (temporarily interactive during `⌥C` calibration)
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
                        case .shopCard:
                            EmptyView()

                        case let .augmentCard(augment, rank, totalCount, synergyNote, statLine, isTrap):
                            if store.dismissedAugmentsForStage != (store.telemetry.stage?.label ?? "aug") {
                                SpatialAugmentCardOverlay(
                                    store: store,
                                    augment: augment,
                                    rank: rank,
                                    totalCount: totalCount,
                                    synergyNote: synergyNote,
                                    statLine: statLine,
                                    isTrap: isTrap,
                                    normX: marker.normX,
                                    normYTop: marker.normYTop,
                                    winW: w,
                                    winH: h
                                )
                            }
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

// MARK: - 1. In-Place Augment Card Verdict & Contextual Trap Detector

private struct SpatialAugmentCardOverlay: View {
    @ObservedObject var store: OverlayStateStore
    let augment: AugmentRecord
    let rank: Int
    let totalCount: Int
    let synergyNote: String?
    let statLine: String?
    let isTrap: Bool
    let normX: Double
    let normYTop: Double
    let winW: CGFloat
    let winH: CGFloat

    private var effTier: String {
        augment.effectiveTier(forStage: store.telemetry.stage?.label)
    }

    private var isBestPick: Bool {
        !isTrap && rank == 1 && (effTier == "S" || effTier == "A" || totalCount >= 2)
    }

    private var isAvoid: Bool {
        isTrap || effTier == "C" || effTier == "D"
    }

    private var accentColor: Color {
        if isBestPick { return UITheme.emerald }
        if isAvoid { return UITheme.crimson }
        return UITheme.tierColor(effTier)
    }

    private var symbolName: String {
        if isTrap { return "exclamationmark.triangle.fill" }
        if isBestPick { return "checkmark.seal.fill" }
        if isAvoid { return "xmark.circle.fill" }
        return "circle.inset.filled"
    }

    private var headlineText: String {
        if isTrap { return "BẪY LÕI · NÉ NGAY" }
        if isBestPick { return "#1 KHUYÊN CHỌN" }
        if isAvoid { return "ĐỔI LẠI" }
        return "HẠNG #\(rank)"
    }

    var body: some View {
        let box = TFTSpatialLayout.augmentCardBox(
            normX: normX,
            normYTop: normYTop,
            winW: Double(winW),
            winH: Double(winH),
            profile: store.calibrationProfile
        )
        let fontScale = CGFloat(max(0.85, min(1.32, box.uiScale)))
        let cardShape = RoundedRectangle(cornerRadius: 12 * fontScale, style: .continuous)
        let stageLabel = store.telemetry.stage?.label ?? ""
        let tierPillText = stageLabel.isEmpty ? effTier : "\(stageLabel) · \(effTier)"

        ZStack {
            if isBestPick || isTrap {
                cardShape
                    .stroke(accentColor.opacity(0.95), lineWidth: 2.5 * fontScale)
                    .background(cardShape.fill(accentColor.opacity(0.045)))
                    .frame(width: box.frameWidth, height: box.frameHeight)
                    .position(x: box.frameCenterX, y: box.frameCenterY)
            }

            VStack(spacing: 3) {
                VStack(alignment: .center, spacing: 3) {
                    HStack(spacing: 5 * fontScale) {
                        Text(tierPillText)
                            .font(.system(size: 9.2 * fontScale, weight: .black, design: .monospaced))
                            .foregroundColor(UITheme.bgDark)
                            .padding(.horizontal, 5.5 * fontScale)
                            .padding(.vertical, 1.5 * fontScale)
                            .background(accentColor)
                            .clipShape(RoundedRectangle(cornerRadius: 4 * fontScale, style: .continuous))

                        Image(systemName: symbolName)
                            .font(.system(size: 10.2 * fontScale, weight: .bold))
                            .foregroundColor(accentColor)
                        Text(headlineText)
                            .font(.system(size: 11 * fontScale, weight: .heavy))
                            .foregroundColor(.white)
                            .lineLimit(1)
                    }

                    if let statLine, !statLine.isEmpty {
                        Text(UITheme.cleanText(statLine))
                            .font(.system(size: 9.2 * fontScale, weight: .semibold, design: .monospaced))
                            .foregroundColor(.white.opacity(0.80))
                            .lineLimit(1)
                    }

                    if let synergyNote, !synergyNote.isEmpty {
                        Text(UITheme.cleanText(synergyNote))
                            .font(.system(size: 9.5 * fontScale, weight: .semibold))
                            .foregroundColor(isAvoid ? Color(red: 1.0, green: 0.65, blue: 0.65) : UITheme.emerald)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 11 * fontScale)
                .padding(.vertical, 6.5 * fontScale)
                .background(
                    LinearGradient(
                        colors: [Color(red: 0.08, green: 0.095, blue: 0.145).opacity(0.98), Color(red: 0.04, green: 0.045, blue: 0.075).opacity(0.98)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10 * fontScale, style: .continuous)
                        .strokeBorder(accentColor.opacity(0.90), lineWidth: 1.15 * fontScale)
                )
                .clipShape(RoundedRectangle(cornerRadius: 10 * fontScale, style: .continuous))

                Image(systemName: "arrowtriangle.down.fill")
                    .font(.system(size: 7.5 * fontScale))
                    .foregroundColor(accentColor)
                    .offset(y: -1)
            }
            .fixedSize()
            .position(x: box.badgeX, y: box.badgeY)
        }
    }
}

// MARK: - 2. Interactive Augment Calibration Mode (⌥ + C)

private struct SpatialCalibrationInteractiveLayer: View {
    @ObservedObject var store: OverlayStateStore
    let winW: CGFloat
    let winH: CGFloat
    @State private var dragAugStart: (x: Double, y: Double)? = nil

    var body: some View {
        let profile = store.calibrationProfile
        let hudScale = Double(TFTSpatialLayout.hudScale(winW: Double(winW), winH: Double(winH)))

        ZStack {
            ForEach(0..<3, id: \.self) { idx in
                let refX = 0.5 + (TFTSpatialLayout.augmentSlotCenterOffsets1080[idx] * hudScale) / max(1.0, Double(winW))
                let b = TFTSpatialLayout.augmentCardBox(normX: refX, normYTop: 555.0 / 1080.0, winW: Double(winW), winH: Double(winH), profile: profile)
                calibFrame(box: b, title: "LÕI #\(idx + 1) · Kéo", color: UITheme.champagne)
                    .gesture(
                        DragGesture(minimumDistance: 1)
                            .onChanged { val in
                                let scale = max(0.35, hudScale)
                                if dragAugStart == nil {
                                    dragAugStart = (store.calibrationProfile.augmentOffsetX, store.calibrationProfile.augmentOffsetY)
                                }
                                if let start = dragAugStart {
                                    store.calibrationProfile.augmentOffsetX = min(180, max(-180, start.x + Double(val.translation.width) / scale))
                                    store.calibrationProfile.augmentOffsetY = min(140, max(-140, start.y + Double(val.translation.height) / scale))
                                }
                            }
                            .onEnded { _ in dragAugStart = nil }
                    )
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 7) {
                    Image(systemName: "viewfinder")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(UITheme.champagne)
                    Text("Căn chỉnh khung 3 Lõi Nâng Cấp (\(profile.resolutionKey))")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(.white)
                    Spacer()
                    Button(action: { store.saveCalibrationProfile() }) {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.white.opacity(0.65))
                            .frame(width: 22, height: 22)
                            .background(Color.white.opacity(0.08))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }

                Text("Kéo trực tiếp khung 3 Lõi (vàng) hoặc chỉnh thanh trượt. Mua tướng ở Shop đã chuyển sang Team Planner 0ms (Chép mã) + báo MUA trên HUD.")
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.75))

                HStack(spacing: 12) {
                    calibSlider(title: "Lõi X", value: Binding(
                        get: { store.calibrationProfile.augmentOffsetX },
                        set: { store.calibrationProfile.augmentOffsetX = $0 }
                    ), range: -140...140)

                    calibSlider(title: "Lõi Y", value: Binding(
                        get: { store.calibrationProfile.augmentOffsetY },
                        set: { store.calibrationProfile.augmentOffsetY = $0 }
                    ), range: -120...120)
                }

                HStack(spacing: 8) {
                    Button(action: {
                        Task { await store.autoLockCalibrationFromCurrentFrame() }
                    }) {
                        Label("Căn chuẩn theo game", systemImage: "scope")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.bordered)

                    Button("Mặc định") {
                        store.resetCalibrationProfile()
                    }
                    .font(.system(size: 11, weight: .medium))
                    .buttonStyle(.bordered)

                    Spacer()

                    Button(action: { store.saveCalibrationProfile() }) {
                        Text("Lưu & Khóa")
                            .font(.system(size: 11, weight: .bold))
                            .padding(.horizontal, 13)
                            .padding(.vertical, 5.5)
                            .background(UITheme.champagne)
                            .foregroundColor(UITheme.bgDark)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
            .frame(width: 470)
            .macGlassSurface(material: .hudWindow, cornerRadius: 13)
            .position(x: winW * 0.5, y: max(180, winH * 0.25))
        }
    }

    private func calibFrame(box: SpatialCardBox, title: String, color: Color) -> some View {
        ZStack(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(color.opacity(0.9), style: StrokeStyle(lineWidth: 1.75, dash: [6, 3]))
                .background(color.opacity(0.08))
                .frame(width: box.frameWidth, height: box.frameHeight)
            Text(title)
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundColor(.white)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(Color(red: 0.08, green: 0.08, blue: 0.095).opacity(0.92))
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(color.opacity(0.7), lineWidth: 0.75))
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .padding(4)
        }
        .position(x: box.frameCenterX, y: box.frameCenterY)
    }

    private func calibSlider(title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.system(size: 10, weight: .medium)).foregroundColor(.white.opacity(0.8))
                Spacer()
                Text(String(format: range.upperBound <= 2 ? "%.2f" : "%.0f", value.wrappedValue))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.white.opacity(0.6))
            }
            Slider(value: value, in: range)
                .controlSize(.small)
        }
    }
}
