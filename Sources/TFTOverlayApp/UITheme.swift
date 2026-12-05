import SwiftUI
import TFTDomain

public enum UITheme {
    public static let bgDark = Color(red: 0.055, green: 0.070, blue: 0.115)
    public static let cardBg = Color(red: 0.10, green: 0.125, blue: 0.19)
    public static let cardBorder = Color.white.opacity(0.12)
    public static let accentCyan = Color(red: 0.22, green: 0.82, blue: 0.98)

    public static func costColor(_ cost: Int) -> Color {
        switch cost {
        case 1: return Color(red: 0.62, green: 0.68, blue: 0.78)
        case 2: return Color(red: 0.20, green: 0.84, blue: 0.52)
        case 3: return Color(red: 0.24, green: 0.72, blue: 0.98)
        case 4: return Color(red: 0.78, green: 0.44, blue: 0.98)
        case 5: return Color(red: 0.98, green: 0.76, blue: 0.20)
        default: return Color(red: 0.99, green: 0.42, blue: 0.54) // 7-cost
        }
    }

    public static func tierColor(_ tier: String) -> Color {
        switch tier {
        case "S": return Color(red: 1.0, green: 0.44, blue: 0.50)
        case "A": return Color(red: 0.99, green: 0.74, blue: 0.28)
        case "B": return Color(red: 0.72, green: 0.88, blue: 0.36)
        case "C": return Color(red: 0.45, green: 0.76, blue: 0.95)
        default: return Color(red: 0.55, green: 0.60, blue: 0.70)
        }
    }

    public static func signalColor(_ sig: TempoSignal) -> Color {
        switch sig {
        case .green: return Color(red: 0.25, green: 0.92, blue: 0.56)
        case .yellow: return Color(red: 1.0, green: 0.80, blue: 0.24)
        case .red: return Color(red: 1.0, green: 0.38, blue: 0.44)
        case .neutral: return accentCyan
        }
    }

    public static func rarityBadge(_ rarity: String) -> (String, Color) {
        switch rarity {
        case "Prismatic": return ("Kim Cương", Color(red: 0.85, green: 0.55, blue: 1.0))
        case "Silver": return ("Bạc", Color(red: 0.75, green: 0.80, blue: 0.88))
        default: return ("Vàng", Color(red: 0.98, green: 0.78, blue: 0.28))
        }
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
        Text(tier)
            .font(.system(size: size * 0.54, weight: .black, design: .rounded))
            .frame(width: size, height: size)
            .background(UITheme.tierColor(tier))
            .foregroundColor(.black)
            .cornerRadius(size * 0.25)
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
        HStack(spacing: 4) {
            Circle()
                .fill(UITheme.costColor(unit.cost))
                .frame(width: 6, height: 6)
            Text(unit.nameVI + (unit.isUnlockable ? " 🔓" : ""))
                .font(.system(size: compact ? 10 : 11, weight: .semibold))
                .foregroundColor(.white)
                .lineLimit(1)
            if !compact {
                Text("\(unit.cost)v")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundColor(UITheme.costColor(unit.cost))
            }
        }
        .padding(.horizontal, compact ? 6 : 8)
        .padding(.vertical, compact ? 3 : 4)
        .background(UITheme.costColor(unit.cost).opacity(0.14))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(UITheme.costColor(unit.cost).opacity(0.55), lineWidth: 1)
        )
        .cornerRadius(6)
    }
}
