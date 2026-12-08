import SwiftUI
import ZPasswordCore

// MARK: - Brand Colors & Helpers

extension Color {
    static let zpAccent = Color(hex: "#2563EB")
    static let zpAccentDeep = Color(hex: "#1D4ED8")
    static let zpIndigo = Color(hex: "#4F46E5")
    static let zpSuccess = Color(hex: "#10B981")
    static let zpWarning = Color(hex: "#F59E0B")
    static let zpDanger = Color(hex: "#EF4444")

    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (37, 99, 235)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }
}

extension PasswordStrengthLevel {
    var swiftUIColor: Color {
        switch self {
        case .veryWeak: return Color(hex: "#EF4444")
        case .weak: return Color(hex: "#F97316")
        case .fair: return Color(hex: "#EAB308")
        case .strong: return Color(hex: "#22C55E")
        case .veryStrong: return Color(hex: "#059669")
        }
    }
}

enum AccentPalette {
    @MainActor
    static var swatches: [(name: String, hex: String)] {
        [
            (L("宝石蓝", "Sapphire"), "#2563EB"),
            (L("靛青紫", "Indigo"), "#6366F1"),
            (L("翡翠绿", "Emerald"), "#059669"),
            (L("琥珀金", "Amber"), "#D97706"),
            (L("珊瑚红", "Rose"), "#E11D48"),
            (L("深海青", "Cyan"), "#0891B2"),
            (L("紫罗兰", "Violet"), "#7C3AED"),
            (L("石墨灰", "Slate"), "#475569")
        ]
    }
}

// MARK: - 1Password-Style Color-Coded Password Display

/// Renders passwords with distinct colors for letters, digits (blue), and symbols (rose)
/// so visually similar characters like `0`/`O` and `1`/`l` are immediately distinguishable.
struct ColoredPasswordText: View {
    let password: String
    var fontSize: CGFloat = 14
    var weight: Font.Weight = .medium

    var body: some View {
        Text(attributedPassword)
            .font(.system(size: fontSize, weight: weight, design: .monospaced))
            .textSelection(.enabled)
    }

    private var attributedPassword: AttributedString {
        var result = AttributedString()
        for ch in password {
            var segment = AttributedString(String(ch))
            if ch.isNumber {
                segment.foregroundColor = Color(hex: "#2563EB")
            } else if !ch.isLetter && !ch.isWhitespace {
                segment.foregroundColor = Color(hex: "#E11D48")
            } else {
                segment.foregroundColor = .primary
            }
            result.append(segment)
        }
        return result
    }
}

// MARK: - Item Avatar Badge

struct ItemAvatarBadge: View {
    let item: VaultItem
    var size: CGFloat = 36

    var body: some View {
        let baseColor = Color(hex: item.effectiveAccentHex)
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [baseColor.opacity(0.92), baseColor.opacity(0.72)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .shadow(color: baseColor.opacity(0.22), radius: 3, x: 0, y: 1.5)

            if item.category == .login {
                Text(item.monogram)
                    .font(.system(size: size * 0.44, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            } else {
                Image(systemName: item.category.sfSymbol)
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Strength Bar Component

struct PasswordStrengthBar: View {
    let report: PasswordStrengthReport
    var compact: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 6) {
            HStack(spacing: 8) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.secondary.opacity(0.16))
                        Capsule()
                            .fill(report.level.swiftUIColor)
                            .frame(width: max(6, geo.size.width * report.level.scoreFraction))
                            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: report.level.scoreFraction)
                    }
                }
                .frame(height: compact ? 5 : 6)

                Text(report.level.localizedName)
                    .font(.system(size: compact ? 11 : 12, weight: .semibold))
                    .foregroundStyle(report.level.swiftUIColor)
                    .frame(minWidth: 32, alignment: .trailing)
            }

            if !compact {
                HStack(spacing: 12) {
                    Label(L("\(Int(report.entropyBits.rounded())) bits 熵值", "\(Int(report.entropyBits.rounded())) bits entropy"), systemImage: "cpu")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Label(L("暴力破解预计：\(report.localizedCrackTime)", "Crack time: \(report.localizedCrackTime)"), systemImage: "shield.lefthalf.filled")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - Brand Shield Logo

struct ZPasswordLogo: View {
    var size: CGFloat = 64

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: "#1E3A8A"), Color(hex: "#2563EB"), Color(hex: "#06B6D4")],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .shadow(color: Color(hex: "#2563EB").opacity(0.35), radius: size * 0.2, x: 0, y: size * 0.08)

            Image(systemName: "lock.shield.fill")
                .font(.system(size: size * 0.52, weight: .semibold))
                .foregroundStyle(
                    LinearGradient(
                        colors: [.white, Color.white.opacity(0.85)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Reusable Section Card

struct DetailCard<Content: View>: View {
    let title: String?
    let systemImage: String?
    @ViewBuilder let content: () -> Content

    init(title: String? = nil, systemImage: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.systemImage = systemImage
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                HStack(spacing: 6) {
                    if let systemImage {
                        Image(systemName: systemImage)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                }
            }
            content()
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
                )
        )
    }
}
