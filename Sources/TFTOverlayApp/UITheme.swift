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
                        Color(red: 0.086, green: 0.086, blue: 0.145).opacity(0.97),
                        UITheme.bgDark.opacity(0.98)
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
                            colors: [Color.white.opacity(0.14), UITheme.cardBorder],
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
    // Mobalytics Matte Obsidian Esports Palette (synced 1:1 with Web Portal #12121f)
    public static let bgDark = Color(red: 0.071, green: 0.071, blue: 0.122)       // #12121f
    public static let sidebarBg = Color(red: 0.094, green: 0.094, blue: 0.157)    // #181828
    public static let cardBg = Color(red: 0.122, green: 0.122, blue: 0.188)       // #1f1f30
    public static let surfaceSubtle = Color.white.opacity(0.05)
    public static let surfaceSelected = Color(red: 0.361, green: 0.424, blue: 1.0).opacity(0.22)
    public static let cardBorder = Color(red: 0.180, green: 0.180, blue: 0.275).opacity(0.95) // #2e2e46

    // Mobalytics Accents
    public static let accentCyan = Color(red: 0.227, green: 0.780, blue: 1.0)     // #3ac7ff
    public static let appleBlue = Color(red: 0.361, green: 0.424, blue: 1.0)      // #5c6cff
    public static let emerald = Color(red: 0.239, green: 0.839, blue: 0.549)      // #3dd68c
    public static let amber = Color(red: 0.949, green: 0.659, blue: 0.231)        // #f2a83b
    public static let crimson = Color(red: 1.0, green: 0.361, blue: 0.486)        // #ff5c7c
    public static let indigo = Color(red: 0.361, green: 0.424, blue: 1.0)         // #5c6cff
    public static let champagne = Color(red: 0.949, green: 0.749, blue: 0.263)    // #f2bf43
    public static let platinum = Color(red: 0.945, green: 0.953, blue: 1.0)       // #f1f3ff

    public static func costColor(_ cost: Int) -> Color {
        switch cost {
        case 1: return Color(red: 0.56, green: 0.62, blue: 0.75)
        case 2: return emerald
        case 3: return accentCyan
        case 4: return Color(red: 0.659, green: 0.392, blue: 1.0)                 // #A864FF
        case 5: return champagne
        default: return Color(red: 1.0, green: 0.369, blue: 0.494)
        }
    }

    public static func tierColor(_ tier: String) -> Color {
        switch tier {
        case "S": return Color(red: 1.0, green: 0.369, blue: 0.494)               // #FF5E7E
        case "A": return Color(red: 0.659, green: 0.392, blue: 1.0)               // #A864FF
        case "B": return accentCyan                                               // #3EC5FF
        case "C": return emerald                                                  // #56D364
        case "X": return Color(red: 0.78, green: 0.52, blue: 0.96)                // Situational Violet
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
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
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
            .foregroundColor(tier == "B" || tier == "C" ? UITheme.bgDark : .white)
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
