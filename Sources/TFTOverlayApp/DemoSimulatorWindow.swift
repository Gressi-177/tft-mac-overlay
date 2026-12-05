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
        let rect = NSRect(x: 60, y: 100, width: 1020, height: 630)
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
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.08, green: 0.11, blue: 0.18), Color(red: 0.05, green: 0.07, blue: 0.12)],
                startPoint: .top,
                endPoint: .bottom
            )

            VStack(spacing: 0) {
                HStack {
                    Text("MÔ PHỎNG MÀN HÌNH ĐTCL")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white.opacity(0.5))
                    Spacer()
                    Text(current.stage)
                        .font(.system(size: 26, weight: .heavy, design: .rounded))
                        .foregroundColor(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.65))
                        .cornerRadius(8)
                    Spacer()
                    HStack(spacing: 6) {
                        ForEach(controller.scenarios) { sc in
                            Button(action: { controller.activeScenarioIndex = sc.id }) {
                                Text("\(sc.id + 1)")
                                    .font(.system(size: 12, weight: .bold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(controller.activeScenarioIndex == sc.id ? Color.orange : Color.white.opacity(0.15))
                                    .foregroundColor(.white)
                                    .cornerRadius(6)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)

                Spacer()

                if !current.augments.isEmpty {
                    VStack(spacing: 12) {
                        Text("CHỌN MỘT NÂNG CẤP")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white.opacity(0.7))
                        HStack(spacing: 22) {
                            ForEach(current.augments, id: \.self) { augName in
                                VStack(spacing: 10) {
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(Color.purple.opacity(0.35))
                                        .frame(width: 52, height: 52)
                                    Text(augName)
                                        .font(.system(size: 20, weight: .bold))
                                        .foregroundColor(.white)
                                        .multilineTextAlignment(.center)
                                }
                                .frame(width: 230, height: 175)
                                .background(Color(red: 0.14, green: 0.17, blue: 0.26))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.yellow.opacity(0.6), lineWidth: 2))
                                .cornerRadius(12)
                            }
                        }
                    }
                } else {
                    VStack(spacing: 8) {
                        Text("Đang phát: \(current.name)")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.white.opacity(0.8))
                        Text("Bấm 1 • 2 • 3 • 4 góc trên để đổi vòng đấu hoặc đổi Chiến Thuật trên Overlay để xem gợi ý tự thích ứng!")
                            .font(.system(size: 13))
                            .foregroundColor(.white.opacity(0.55))
                    }
                }

                Spacer()

                VStack(spacing: 8) {
                    HStack {
                        Text("Lv. \(current.level)")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 5)
                            .background(Color.black.opacity(0.6))
                            .cornerRadius(8)
                        Spacer()
                        Text("\(current.gold)")
                            .font(.system(size: 24, weight: .heavy))
                            .foregroundColor(Color(red: 1.0, green: 0.85, blue: 0.3))
                            .padding(.horizontal, 18)
                            .padding(.vertical, 5)
                            .background(Color.black.opacity(0.65))
                            .cornerRadius(8)
                        Spacer()
                        Spacer().frame(width: 110)
                    }
                    .padding(.horizontal, 28)

                    HStack(spacing: 12) {
                        ForEach(current.shopUnits, id: \.self) { uName in
                            VStack {
                                Spacer()
                                Text(uName)
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundColor(.white)
                                    .padding(.vertical, 8)
                                    .frame(maxWidth: .infinity)
                                    .background(Color.black.opacity(0.75))
                            }
                            .frame(width: 165, height: 94)
                            .background(Color(red: 0.16, green: 0.22, blue: 0.34))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.cyan.opacity(0.45), lineWidth: 1.5))
                            .cornerRadius(8)
                        }
                    }
                    .padding(.bottom, 16)
                }
            }

            HStack {
                Spacer()
                VStack(alignment: .trailing, spacing: 10) {
                    HStack(spacing: 8) {
                        Text("Bạn")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.green)
                        Text("\(current.hp)")
                            .font(.system(size: 24, weight: .heavy))
                            .foregroundColor(.white)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.black.opacity(0.75))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.green, lineWidth: 2))
                    .cornerRadius(8)
                }
                .padding(.trailing, 16)
            }
        }
    }
}
