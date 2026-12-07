import AppKit
import SwiftUI
import TFTDomain

// MARK: - Native AppKit Vibrancy Backing

public struct MacVisualEffectView: NSViewRepresentable {
    public let material: NSVisualEffectView.Material
    public let blendingMode: NSVisualEffectView.BlendingMode
    public let state: NSVisualEffectView.State

    public init(
        material: NSVisualEffectView.Material = .hudWindow,
        blendingMode: NSVisualEffectView.BlendingMode = .behindWindow,
        state: NSVisualEffectView.State = .active
    ) {
        self.material = material
        self.blendingMode = blendingMode
        self.state = state
    }

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = state
    }
}

public extension View {
    /// Crisp Mobalytics Matte Obsidian floating surface (zero behindWindow blur overhead over 120FPS Metal games).
    func macGlassSurface(
        material: NSVisualEffectView.Material = .hudWindow,
        cornerRadius: CGFloat = 13,
        borderColor: Color? = nil
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self
            .background(
                LinearGradient(
                    colors: [
                        Color(red: 0.067, green: 0.078, blue: 0.125).opacity(0.98),
                        UITheme.bgDark.opacity(0.99)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(
                    borderColor.map { AnyShapeStyle($0) } ?? AnyShapeStyle(
                        LinearGradient(
                            colors: [Color.white.opacity(0.16), UITheme.cardBorder],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    ),
                    lineWidth: 0.85
                )
            )
    }
}

// MARK: - Mobalytics Midnight Navy Design System & Pointy-Top Hexagon

public struct HexagonShape: InsettableShape, Sendable {
    public var insetAmount: CGFloat = 0

    public init(insetAmount: CGFloat = 0) {
        self.insetAmount = insetAmount
    }

    public func inset(by amount: CGFloat) -> some InsettableShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    public func path(in rect: CGRect) -> Path {
        let insetRect = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let midX = insetRect.midX
        let midY = insetRect.midY
        let ry = max(1, insetRect.height * 0.5)
        var path = Path()
        path.move(to: CGPoint(x: midX, y: insetRect.minY))
        path.addLine(to: CGPoint(x: insetRect.maxX, y: midY - ry * 0.5))
        path.addLine(to: CGPoint(x: insetRect.maxX, y: midY + ry * 0.5))
        path.addLine(to: CGPoint(x: midX, y: insetRect.maxY))
        path.addLine(to: CGPoint(x: insetRect.minX, y: midY + ry * 0.5))
        path.addLine(to: CGPoint(x: insetRect.minX, y: midY - ry * 0.5))
        path.closeSubpath()
        return path
    }
}

public enum UITheme {
    // Challenger Obsidian Esports Palette (synced 1:1 with Web Portal #090a0f)
    public static let bgDark = Color(red: 0.035, green: 0.039, blue: 0.059)       // #090a0f
    public static let sidebarBg = Color(red: 0.059, green: 0.071, blue: 0.110)    // #0f121c
    public static let cardBg = Color(red: 0.082, green: 0.094, blue: 0.141)       // #151824
    public static let surfaceSubtle = Color.white.opacity(0.055)
    public static let surfaceSelected = Color(red: 0.388, green: 0.400, blue: 0.945).opacity(0.24)
    public static let cardBorder = Color(red: 0.141, green: 0.161, blue: 0.239).opacity(0.95) // #24293d

    // Challenger Accents & Warm-to-Cool Tier Spectrum
    public static let accentCyan = Color(red: 0.220, green: 0.741, blue: 0.973)     // #38bdf8
    public static let appleBlue = Color(red: 0.388, green: 0.400, blue: 0.945)      // #6366f1
    public static let emerald = Color(red: 0.204, green: 0.827, blue: 0.600)        // #34d399
    public static let amber = Color(red: 0.976, green: 0.451, blue: 0.086)          // #f97316
    public static let crimson = Color(red: 0.937, green: 0.267, blue: 0.267)        // #ef4444
    public static let indigo = Color(red: 0.388, green: 0.400, blue: 0.945)         // #6366f1
    public static let champagne = Color(red: 0.961, green: 0.769, blue: 0.318)      // #f5c451
    public static let platinum = Color(red: 0.953, green: 0.961, blue: 0.988)       // #f3f5fc

    public static func costColor(_ cost: Int) -> Color {
        switch cost {
        case 1: return Color(red: 0.431, green: 0.471, blue: 0.569)                 // #6e7891
        case 2: return Color(red: 0.133, green: 0.773, blue: 0.369)                 // #22c55e
        case 3: return accentCyan                                                   // #38bdf8
        case 4: return Color(red: 0.753, green: 0.337, blue: 1.000)                 // #c056ff
        case 5: return champagne                                                    // #f5c451
        default: return Color(red: 1.000, green: 0.435, blue: 0.710)                // 7v Exodia Prism
        }
    }

    public static func tierColor(_ tier: String) -> Color {
        switch tier {
        case "S": return Color(red: 0.937, green: 0.267, blue: 0.267)               // #ef4444 Crimson
        case "A": return Color(red: 0.976, green: 0.451, blue: 0.086)               // #f97316 Orange
        case "B": return Color(red: 0.918, green: 0.702, blue: 0.031)               // #eab308 Gold
        case "C": return Color(red: 0.518, green: 0.800, blue: 0.086)               // #84cc16 Lime
        case "X": return Color(red: 0.220, green: 0.741, blue: 0.973)               // #38bdf8 Sky Cyan
        default: return Color(white: 0.55)
        }
    }

    public static func signalColor(_ sig: TempoSignal) -> Color {
        switch sig {
        case .green: return emerald
        case .yellow: return amber
        case .red: return crimson
        case .neutral: return Color(white: 0.72)
        }
    }

    public static func rarityBadge(_ rarity: String) -> (String, Color) {
        switch rarity {
        case "Prismatic": return ("Kim cương", Color(red: 0.78, green: 0.52, blue: 0.96))
        case "Silver": return ("Bạc", Color(white: 0.72))
        default: return ("Vàng", champagne)
        }
    }

    public static func traitColor(_ tierStyle: String) -> Color {
        switch tierStyle {
        case "prismatic": return Color(red: 0.85, green: 0.48, blue: 1.0)
        case "gold": return Color(red: 1.0, green: 0.81, blue: 0.34)
        case "silver": return Color(red: 0.72, green: 0.80, blue: 0.90)
        case "unique": return Color(red: 1.0, green: 0.56, blue: 0.25)
        default: return Color(red: 0.76, green: 0.50, blue: 0.30) // bronze
        }
    }

    public static func traitGradient(_ tierStyle: String) -> LinearGradient {
        switch tierStyle {
        case "prismatic":
            return LinearGradient(colors: [Color(red: 1.0, green: 0.49, blue: 0.91), Color(red: 0.41, green: 0.93, blue: 1.0), Color(red: 0.65, green: 0.51, blue: 1.0)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case "gold":
            return LinearGradient(colors: [Color(red: 1.0, green: 0.89, blue: 0.48), Color(red: 0.77, green: 0.52, blue: 0.07)], startPoint: .top, endPoint: .bottom)
        case "silver":
            return LinearGradient(colors: [Color(red: 0.80, green: 0.85, blue: 0.92), Color(red: 0.43, green: 0.51, blue: 0.61)], startPoint: .top, endPoint: .bottom)
        case "unique":
            return LinearGradient(colors: [Color(red: 1.0, green: 0.60, blue: 0.31), Color(red: 0.81, green: 0.28, blue: 0.13)], startPoint: .top, endPoint: .bottom)
        default:
            return LinearGradient(colors: [Color(red: 0.78, green: 0.51, blue: 0.31), Color(red: 0.46, green: 0.27, blue: 0.13)], startPoint: .top, endPoint: .bottom)
        }
    }

    public static func difficultyColor(_ diff: CompDifficulty) -> Color {
        switch diff {
        case .easy: return emerald
        case .medium: return amber
        case .hard: return crimson
        }
    }

    /// Strips decorative leading/inline emojis and F/D hotkey hints so native iconography owns the UI.
    public static func cleanText(_ raw: String) -> String {
        let tokens = ["🚫 ", "🔥 ", "♻️ ", "🟢 ", "🟡 ", "🔴 ", "💡 ", "⭐ ", "⚠️ ", "🎯 ", "💎 ", "🪤 ", "⬆️ ", "🎲 ", "🔒 ", "🛡️ ", "⚔️ ", "🏆 ", "📈 ", "📉 ", "🩸 ", "💰 ", "✓ "]
        var out = raw
        for t in tokens {
            out = out.replacingOccurrences(of: t, with: "")
        }
        let hotkeyReplacements: [(String, String)] = [
            ("Bấm F lên ", "Lên "),
            ("bấm F lên ", "lên "),
            ("Bấm F ngay ", "Lên cấp ngay "),
            ("bấm F ngay ", "lên cấp ngay "),
            ("Bấm F giờ ", "Lên cấp giờ "),
            ("bấm F giờ ", "lên cấp giờ "),
            ("Bấm F ", "Lên cấp "),
            ("bấm F ", "lên cấp "),
            ("Bấm D ", "Roll "),
            ("bấm D ", "roll "),
            ("[F] ", ""),
            ("[D] ", ""),
            ("[F]", ""),
            ("[D]", "")
        ]
        for (src, dst) in hotkeyReplacements {
            out = out.replacingOccurrences(of: src, with: dst)
        }
        out = out.replacingOccurrences(of: "\\{[A-Za-z0-9_.]+\\}", with: "", options: .regularExpression)
        out = out.replacingOccurrences(of: "Tactician's Crown Bước Vào Arcane, 2025", with: "")
        out = out.replacingOccurrences(of: "Tactician's Crown Bước Vào Arcane,2025", with: "")
        return out.replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Native macOS & Mobalytics UI Primitives

public struct ShieldBadgeShape: InsettableShape, Sendable {
    public var insetAmount: CGFloat = 0

    public init(insetAmount: CGFloat = 0) {
        self.insetAmount = insetAmount
    }

    public func inset(by amount: CGFloat) -> some InsettableShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    public func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let midX = r.midX
        let bevelX = r.width * 0.14
        let bevelY = r.height * 0.10
        let shoulderY = r.minY + r.height * 0.66
        var path = Path()
        path.move(to: CGPoint(x: r.minX + bevelX, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX - bevelX, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX, y: r.minY + bevelY))
        path.addLine(to: CGPoint(x: r.maxX, y: shoulderY))
        path.addLine(to: CGPoint(x: midX, y: r.maxY))
        path.addLine(to: CGPoint(x: r.minX, y: shoulderY))
        path.addLine(to: CGPoint(x: r.minX, y: r.minY + bevelY))
        path.closeSubpath()
        return path
    }
}

public struct TierBadgeView: View {
    public let tier: String
    public var size: CGFloat = 24

    public init(tier: String, size: CGFloat = 24) {
        self.tier = tier
        self.size = size
    }

    public var body: some View {
        let c = UITheme.tierColor(tier)
        let shape = ShieldBadgeShape()
        Text(tier)
            .font(.system(size: size * 0.48, weight: .black, design: .rounded))
            .padding(.bottom, size * 0.08)
            .frame(width: size, height: (size * 1.08).rounded())
            .background(
                LinearGradient(colors: [c.opacity(0.95), c.opacity(0.60)], startPoint: .top, endPoint: .bottom)
            )
            .foregroundColor(tier == "B" || tier == "C" || tier == "X" ? UITheme.bgDark : .white)
            .overlay(shape.strokeBorder(Color.white.opacity(0.45), lineWidth: 0.9))
            .clipShape(shape)
    }
}

public struct DifficultyDotBadge: View {
    public let difficulty: CompDifficulty

    public init(_ difficulty: CompDifficulty) {
        self.difficulty = difficulty
    }

    public var body: some View {
        let c = UITheme.difficultyColor(difficulty)
        HStack(spacing: 4) {
            Circle()
                .fill(c)
                .frame(width: 6, height: 6)
            Text(difficulty.shortBadge)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.white.opacity(0.84))
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(UITheme.surfaceSubtle)
        .overlay(
            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                .strokeBorder(UITheme.cardBorder, lineWidth: 0.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
    }
}

public struct MacKbdCap: View {
    public let text: String
    public var size: CGFloat = 10
    public var tint: Color? = nil

    public init(_ text: String, size: CGFloat = 10, tint: Color? = nil) {
        self.text = text
        self.size = size
        self.tint = tint
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4.5, style: .continuous)
        Text(text)
            .font(.system(size: size, weight: .semibold, design: .monospaced))
            .foregroundColor(tint ?? .white.opacity(0.92))
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background((tint ?? .white).opacity(tint == nil ? 0.09 : 0.16))
            .overlay(shape.strokeBorder((tint ?? .white).opacity(0.22), lineWidth: 0.75))
            .clipShape(shape)
    }
}

public struct MacToolbarIconButton: View {
    public let symbol: String
    public var isActive: Bool = false
    public var activeColor: Color = UITheme.emerald
    public var helpText: String = ""
    public let action: () -> Void

    public init(symbol: String, isActive: Bool = false, activeColor: Color = UITheme.emerald, helpText: String = "", action: @escaping () -> Void) {
        self.symbol = symbol
        self.isActive = isActive
        self.activeColor = activeColor
        self.helpText = helpText
        self.action = action
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(isActive ? activeColor : .white.opacity(0.78))
                .frame(width: 24, height: 24)
                .background(isActive ? activeColor.opacity(0.16) : Color.white.opacity(0.055))
                .overlay(shape.strokeBorder(isActive ? activeColor.opacity(0.42) : Color.white.opacity(0.07), lineWidth: 0.6))
                .clipShape(shape)
        }
        .buttonStyle(.plain)
        .help(helpText)
    }
}

public struct MacSearchField: View {
    public let placeholder: String
    @Binding public var text: String
    public var width: CGFloat = 220

    public init(_ placeholder: String, text: Binding<String>, width: CGFloat = 220) {
        self.placeholder = placeholder
        self._text = text
        self.width = width
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.white.opacity(0.42))
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundColor(.white)
            if !text.isEmpty {
                Button(action: { text = "" }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.45))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5.5)
        .frame(width: width)
        .background(Color.black.opacity(0.32))
        .overlay(shape.strokeBorder(Color.white.opacity(0.10), lineWidth: 0.75))
        .clipShape(shape)
    }
}

public struct UnitChipView: View {
    public let unit: UnitRecord
    public var compact: Bool = false

    public init(unit: UnitRecord, compact: Bool = false) {
        self.unit = unit
        self.compact = compact
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        HStack(spacing: 4) {
            Circle()
                .fill(UITheme.costColor(unit.cost))
                .frame(width: 5.5, height: 5.5)
            Text(unit.nameVI)
                .font(.system(size: compact ? 10 : 11, weight: .medium))
                .foregroundColor(.white)
                .lineLimit(1)
            if unit.isUnlockable {
                Image(systemName: "lock.open.fill")
                    .font(.system(size: 8.5))
                    .foregroundColor(UITheme.champagne)
            }
            if !compact {
                Text("\(unit.cost)v")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundColor(UITheme.costColor(unit.cost))
            }
        }
        .padding(.horizontal, compact ? 6 : 8)
        .padding(.vertical, compact ? 3 : 4)
        .background(UITheme.surfaceSubtle)
        .overlay(shape.strokeBorder(UITheme.costColor(unit.cost).opacity(0.45), lineWidth: 0.75))
        .clipShape(shape)
    }
}

public struct PatchTrendPill: View {
    public let trend: CompPatchTrend
    public var compact: Bool = false

    public init(trend: CompPatchTrend, compact: Bool = false) {
        self.trend = trend
        self.compact = compact
    }

    public var body: some View {
        if let label = trend.badgeLabelVI {
            let tint: Color = {
                switch trend {
                case .new: return UITheme.accentCyan
                case .rising: return UITheme.emerald
                case .falling: return UITheme.amber
                case .situationalPrismatic, .situationalGold, .situationalSilver:
                    return Color(red: 0.78, green: 0.52, blue: 0.96)
                case .stable:
                    return .white
                }
            }()
            Text(label)
                .font(.system(size: compact ? 7.5 : 8.5, weight: .black))
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, compact ? 4.5 : 5.5)
                .padding(.vertical, compact ? 1.5 : 2)
                .background(tint.opacity(0.18))
                .foregroundColor(tint)
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(tint.opacity(0.5), lineWidth: 0.6))
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
    }
}
