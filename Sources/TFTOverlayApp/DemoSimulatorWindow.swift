import AppKit
import SwiftUI
import TFTDomain

public struct DemoScenario: Identifiable, Sendable {
    public let id: Int
    public let name: String
    public let stage: String
    public let hp: Int
    public let level: Int
    public let gold: Int
    public let augments: [String]
    public let shopUnits: [String]
}

@MainActor
public final class DemoSimulatorController: ObservableObject {
    @Published public var activeScenarioIndex: Int = 0
    public private(set) var scenarios: [DemoScenario] = []
    public private(set) var window: NSWindow?

    public init(snapshot: MetaSnapshot) {
        rebuildScenarios(snapshot: snapshot)
    }

    public func rebuildScenarios(snapshot: MetaSnapshot) {
        let augS = snapshot.augments.first(where: { $0.tier == "S" && $0.nameVI.count >= 6 })?.nameVI ?? "Kim Long Lấp Lánh"
        let augA = snapshot.augments.first(where: { $0.tier == "A" && $0.nameVI.count >= 6 })?.nameVI ?? "Vay Tạm Ứng"
        let augC = snapshot.augments.first(where: { $0.tier == "C" && $0.nameVI.count >= 6 })?.nameVI ?? "Nhân Bản"

        self.scenarios = [
            DemoScenario(id: 0, name: "1. Vòng 2-1: Chọn 3 Lõi", stage: "2-1", hp: 100, level: 4, gold: 10, augments: [augS, augA, augC], shopUnits: ["Lillia", "Neeko", "Gragas", "Jhin", "Zac"]),
            DemoScenario(id: 1, name: "2. Vòng 4-1: 52 Máu", stage: "4-1", hp: 52, level: 8, gold: 54, augments: [], shopUnits: ["Leona", "Galio", "K'Sante", "Ahri", "Thresh"]),
            DemoScenario(id: 2, name: "3. Vòng 4-5: 74 Máu", stage: "4-5", hp: 74, level: 9, gold: 42, augments: [], shopUnits: ["Bard", "Ekko", "Mel", "Leona", "Dr. Mundo"]),
            DemoScenario(id: 3, name: "4. Vòng 5-1: Cấp 10 Shop 7v", stage: "5-1", hp: 18, level: 10, gold: 36, augments: [], shopUnits: ["Smeech", "Sona", "Rakan", "Rell", "Viego"])
        ]
    }

    public var isVisible: Bool { window?.isVisible == true }

    public func showWindow() {
        if let win = window {
            win.makeKeyAndOrderFront(nil)
            return
        }
        let rect = NSRect(x: 60, y: 80, width: 1280, height: 720)
        let win = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = "Teamfight Tactics — Cửa Sổ Giả Lập Kiểm Thử Vision OCR"
        win.isReleasedWhenClosed = false
        win.contentView = NSHostingView(rootView: DemoSimulatorView(controller: self))
        win.makeKeyAndOrderFront(nil)
        self.window = win
    }

    public func closeWindow() { window?.close() }

    public func contentScreenFrame() -> CGRect? {
        guard let win = window, win.isVisible else { return nil }
        return win.convertToScreen(win.contentLayoutRect)
    }

    public func captureRenderedCGImage() -> CGImage? {
        guard let win = window, win.isVisible, let view = win.contentView else { return nil }
        let bounds = view.bounds
        guard bounds.width > 100, bounds.height > 100,
              let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        view.cacheDisplay(in: bounds, to: rep)
        return rep.cgImage
    }
}

struct DemoSimulatorView: View {
    @ObservedObject var controller: DemoSimulatorController

    var current: DemoScenario {
        controller.scenarios[min(controller.activeScenarioIndex, max(0, controller.scenarios.count - 1))]
    }

    var body: some View {
        GeometryReader { geo in
            let winW = max(640, geo.size.width)
            let winH = max(360, geo.size.height)
            let scale = min(winW / 1920.0, winH / 1080.0)

            ZStack(alignment: .topLeading) {
                LinearGradient(
                    colors: [Color(red: 0.08, green: 0.11, blue: 0.18), Color(red: 0.05, green: 0.07, blue: 0.12)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                // Top Stage Bar
                HStack {
                    Text("MÔ PHỎNG MÀN HÌNH ĐTCL")
                        .font(.system(size: 14 * scale, weight: .bold))
                        .foregroundColor(.white.opacity(0.5))
                    Spacer()
                    Text(current.stage)
                        .font(.system(size: 28 * scale, weight: .heavy, design: .rounded))
                        .foregroundColor(.white)
                        .padding(.horizontal, 18 * scale)
                        .padding(.vertical, 6 * scale)
                        .background(Color.black.opacity(0.65))
                        .cornerRadius(8 * scale)
                    Spacer()
                    HStack(spacing: 6) {
                        ForEach(controller.scenarios) { sc in
                            Button(action: { controller.activeScenarioIndex = sc.id }) {
                                Text("\(sc.id + 1)")
                                    .font(.system(size: 13 * scale, weight: .bold))
                                    .padding(.horizontal, 8 * scale)
                                    .padding(.vertical, 4 * scale)
                                    .background(controller.activeScenarioIndex == sc.id ? Color.orange : Color.white.opacity(0.15))
                                    .foregroundColor(.white)
                                    .cornerRadius(6 * scale)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 24 * scale)
                .padding(.top, 12 * scale)

                // Exact Riot UMG Augment Cards (centered at winW*0.5 + [-408, 0, +405]*scale, y = winH*0.5 + 3*scale)
                if !current.augments.isEmpty {
                    Text("CHỌN MỘT NÂNG CẤP")
                        .font(.system(size: 22 * scale, weight: .bold))
                        .foregroundColor(.white.opacity(0.8))
                        .position(x: winW * 0.5, y: 205 * scale)

                    ForEach(Array(current.augments.prefix(3).enumerated()), id: \.offset) { idx, augName in
                        let cx = winW * 0.5 + CGFloat(TFTSpatialLayout.augmentSlotCenterOffsets1080[idx]) * scale
                        let cy = winH * 0.5 + 3 * scale
                        let icons = ["sparkles", "book.closed.fill", "theatermasks.fill"]
                        VStack(spacing: 20 * scale) {
                            ZStack {
                                HexagonShape()
                                    .fill(
                                        LinearGradient(
                                            colors: [Color(red: 0.42, green: 0.25, blue: 0.78), Color(red: 0.14, green: 0.48, blue: 0.76)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .overlay(HexagonShape().stroke(Color(red: 0.96, green: 0.78, blue: 0.34).opacity(0.9), lineWidth: 2))
                                    .frame(width: 92 * scale, height: 102 * scale)
                                Image(systemName: icons[idx % icons.count])
                                    .font(.system(size: 34 * scale, weight: .bold))
                                    .foregroundColor(.white)
                            }
                            Text(augName)
                                .font(.system(size: 24 * scale, weight: .bold))
                                .foregroundColor(.white)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 14 * scale)
                        }
                        .frame(width: 336 * scale, height: 510 * scale)
                        .background(
                            LinearGradient(
                                colors: [Color(red: 0.08, green: 0.10, blue: 0.17), Color(red: 0.05, green: 0.06, blue: 0.10)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(RoundedRectangle(cornerRadius: 12 * scale).stroke(Color(red: 0.85, green: 0.68, blue: 0.28).opacity(0.65), lineWidth: 1.8))
                        .cornerRadius(12 * scale)
                        .position(x: cx, y: cy)
                    }
                } else {
                    VStack(spacing: 10 * scale) {
                        Text("Đang phát: \(current.name)")
                            .font(.system(size: 22 * scale, weight: .semibold))
                            .foregroundColor(.white.opacity(0.82))
                        Text("Bấm 1 • 2 • 3 • 4 góc trên để đổi vòng đấu hoặc đổi Chiến Thuật trên Overlay!")
                            .font(.system(size: 16 * scale))
                            .foregroundColor(.white.opacity(0.55))
                    }
                    .position(x: winW * 0.5, y: winH * 0.45)
                }

                // Right Sidebar Player HP
                HStack(spacing: 8 * scale) {
                    Text("Bạn")
                        .font(.system(size: 16 * scale, weight: .semibold))
                        .foregroundColor(.green)
                    Text("\(current.hp)")
                        .font(.system(size: 28 * scale, weight: .heavy))
                        .foregroundColor(.white)
                }
                .padding(.horizontal, 14 * scale)
                .padding(.vertical, 8 * scale)
                .background(Color.black.opacity(0.78))
                .overlay(RoundedRectangle(cornerRadius: 8 * scale).stroke(Color.green, lineWidth: 2))
                .cornerRadius(8 * scale)
                .position(x: winW - 92 * scale, y: winH * 0.48)

                // Exact Riot UMG Level, Buy XP [F], Reroll [D], Gold & 5 Left-Aligned Shop Cards
                Text("Lv. \(current.level)")
                    .font(.system(size: 22 * scale, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 14 * scale)
                    .padding(.vertical, 5 * scale)
                    .background(Color.black.opacity(0.7))
                    .cornerRadius(7 * scale)
                    .position(x: winW * 0.5 - 596 * scale, y: winH - 182 * scale)

                let slot0 = TFTSpatialLayout.shopCardBox(slotIndex: 0, winW: Double(winW), winH: Double(winH))
                let btnW = 174.0 * slot0.uiScale
                let btnH = 60.0 * slot0.uiScale
                let btnCenterX = slot0.frameCenterX - slot0.frameWidth * 0.5 - btnW * 0.5 - 16.0 * slot0.uiScale
                let shopBottomY = slot0.frameCenterY + slot0.frameHeight * 0.5
                let xpCenterY = shopBottomY - 116.0 * slot0.uiScale
                let rollCenterY = xpCenterY + 72.0 * slot0.uiScale

                HStack {
                    Text("Mua ĐKN [F]")
                        .font(.system(size: 16 * scale, weight: .bold))
                        .foregroundColor(.white)
                    Spacer()
                    Text("4v")
                        .font(.system(size: 15 * scale, weight: .heavy))
                        .foregroundColor(.cyan)
                }
                .padding(.horizontal, 12 * scale)
                .frame(width: btnW, height: btnH)
                .background(Color(red: 0.11, green: 0.19, blue: 0.34))
                .overlay(RoundedRectangle(cornerRadius: 7 * scale).stroke(Color.blue.opacity(0.6), lineWidth: 1.5))
                .cornerRadius(7 * scale)
                .position(x: btnCenterX, y: xpCenterY)

                HStack {
                    Text("Đổi lại [D]")
                        .font(.system(size: 16 * scale, weight: .bold))
                        .foregroundColor(Color(red: 1.0, green: 0.88, blue: 0.45))
                    Spacer()
                    Text("2v")
                        .font(.system(size: 15 * scale, weight: .heavy))
                        .foregroundColor(.yellow)
                }
                .padding(.horizontal, 12 * scale)
                .frame(width: btnW, height: 62.0 * slot0.uiScale)
                .background(Color(red: 0.25, green: 0.17, blue: 0.08))
                .overlay(RoundedRectangle(cornerRadius: 7 * scale).stroke(Color.orange.opacity(0.65), lineWidth: 1.5))
                .cornerRadius(7 * scale)
                .position(x: btnCenterX, y: rollCenterY)

                Text("\(current.gold)")
                    .font(.system(size: 26 * scale, weight: .heavy))
                    .foregroundColor(Color(red: 1.0, green: 0.85, blue: 0.3))
                    .padding(.horizontal, 18 * scale)
                    .padding(.vertical, 5 * scale)
                    .background(Color.black.opacity(0.7))
                    .cornerRadius(7 * scale)
                    .position(x: winW * 0.5 - 65 * scale, y: winH - 184 * scale)

                ForEach(Array(current.shopUnits.prefix(5).enumerated()), id: \.offset) { idx, uName in
                    let cx = winW * 0.5 + CGFloat(TFTSpatialLayout.shopSlotCenterOffsets1080[idx]) * scale
                    let cy = winH - 82 * scale
                    VStack(spacing: 0) {
                        ZStack {
                            LinearGradient(
                                colors: [Color(red: 0.12, green: 0.16, blue: 0.28), Color(red: 0.08, green: 0.10, blue: 0.17)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            HexagonShape()
                                .stroke(Color(red: 0.35, green: 0.62, blue: 0.95).opacity(0.35), lineWidth: 1.5)
                                .frame(width: 58 * scale, height: 64 * scale)
                        }
                        HStack {
                            Text(uName)
                                .font(.system(size: 19 * scale, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.leading, 8 * scale)
                            Spacer()
                        }
                        .padding(.vertical, 5 * scale)
                        .frame(maxWidth: .infinity)
                        .background(Color.black.opacity(0.88))
                    }
                    .frame(width: 192 * scale, height: 148 * scale)
                    .background(Color(red: 0.10, green: 0.13, blue: 0.22))
                    .overlay(RoundedRectangle(cornerRadius: 8 * scale).stroke(Color(red: 0.38, green: 0.72, blue: 0.95).opacity(0.45), lineWidth: 1.5))
                    .cornerRadius(8 * scale)
                    .position(x: cx, y: cy)
                }
            }
            .frame(width: winW, height: winH)
        }
    }
}
