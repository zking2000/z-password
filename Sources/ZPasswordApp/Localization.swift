import Foundation
import SwiftUI
import ZPasswordCore

// MARK: - App Language

enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case zhHans = "zh-Hans"
    case en = "en"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }

    var shortLabel: String {
        switch self {
        case .zhHans: return "中文"
        case .en: return "EN"
        }
    }

    var locale: Locale {
        switch self {
        case .zhHans: return Locale(identifier: "zh_CN")
        case .en: return Locale(identifier: "en_US")
        }
    }
}

// MARK: - Live Observable Language Manager

@MainActor
@Observable
final class LanguageManager {
    static let shared = LanguageManager()

    private static let storageKey = "zp.appLanguage"

    var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: Self.storageKey)
        }
    }

    private init() {
        if let saved = UserDefaults.standard.string(forKey: Self.storageKey),
           let parsed = AppLanguage(rawValue: saved) {
            self.language = parsed
        } else {
            let preferred = Locale.preferredLanguages.first ?? "zh-Hans"
            self.language = preferred.lowercased().hasPrefix("zh") ? .zhHans : .en
        }
    }

    func toggle() {
        language = (language == .zhHans) ? .en : .zhHans
    }

    func text(_ zh: String, _ en: String) -> String {
        language == .zhHans ? zh : en
    }
}

@MainActor
func L(_ zh: String, _ en: String) -> String {
    LanguageManager.shared.text(zh, en)
}

// MARK: - Compact Language Switcher Pill

struct LanguageSwitcherButton: View {
    @State private var langManager = LanguageManager.shared

    var body: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                langManager.toggle()
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "globe")
                    .font(.system(size: 11.5))
                Text(langManager.language == .zhHans ? "中文 / EN" : "EN / 中文")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                Capsule()
                    .fill(.regularMaterial)
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
        .help(L("切换界面语言（简体中文 / English）", "Switch Interface Language (English / 简体中文)"))
    }
}

// MARK: - Localized Extensions for ZPasswordCore Types

extension ItemCategory {
    @MainActor
    var localizedName: String {
        switch self {
        case .login: return L("网站登录", "Logins")
        case .card: return L("银行与支付卡", "Payment Cards")
        case .secureNote: return L("安全笔记", "Secure Notes")
        case .apiKey: return L("密钥与令牌", "API & Licenses")
        case .identity: return L("身份与证件", "Identities")
        }
    }
}

extension CustomFieldType {
    @MainActor
    var localizedName: String {
        switch self {
        case .text: return L("文本", "Text")
        case .concealed: return L("隐藏密文", "Concealed")
        case .url: return L("网址", "URL")
        case .email: return L("邮箱", "Email")
        }
    }
}

extension ItemSortOrder {
    @MainActor
    var localizedName: String {
        switch self {
        case .updatedDescending: return L("最近修改", "Recently Modified")
        case .titleAscending: return L("名称 (A-Z)", "Name (A-Z)")
        case .createdDescending: return L("最近创建", "Recently Created")
        case .recentlyUsed: return L("最近使用", "Recently Used")
        }
    }
}

extension PasswordGeneratorMode {
    @MainActor
    var localizedName: String {
        switch self {
        case .random: return L("随机强密码", "Random Password")
        case .passphrase: return L("易记短语密码", "Passphrase")
        }
    }
}

extension PasswordStrengthLevel {
    @MainActor
    var localizedName: String {
        switch self {
        case .veryWeak: return L("极弱", "Very Weak")
        case .weak: return L("较弱", "Weak")
        case .fair: return L("中等", "Fair")
        case .strong: return L("强", "Strong")
        case .veryStrong: return L("极强", "Very Strong")
        }
    }
}

extension PasswordStrengthReport {
    @MainActor
    var localizedCrackTime: String {
        if LanguageManager.shared.language == .zhHans {
            return crackTimeDescription
        }
        if entropyBits <= 0 { return "Instant" }
        let log10Seconds = (entropyBits - 1.0) * log10(2.0) - 10.0
        if log10Seconds < 0 { return "< 1 second" }
        let seconds = pow(10.0, min(log10Seconds, 30.0))
        if seconds < 60 { return "~\(Int(max(1, seconds))) sec" }
        if seconds < 3600 { return "~\(Int(seconds / 60)) min" }
        if seconds < 86400 { return "~\(Int(seconds / 3600)) hr" }
        if seconds < 86400 * 30 { return "~\(Int(seconds / 86400)) days" }
        if seconds < 86400 * 365 { return "~\(Int(seconds / (86400 * 30))) months" }
        let years = seconds / (86400 * 365)
        if years < 1_000 { return "~\(Int(years)) years" }
        if years < 1_000_000 { return "~\(Int(years / 1_000))k years" }
        if years < 1_000_000_000 { return "~\(Int(years / 1_000_000))M years" }
        return "Centuries+"
    }
}

extension SecurityAuditReport {
    @MainActor
    var localizedSummaryLabel: String {
        switch overallScore {
        case 90...100: return L("极佳", "Excellent")
        case 75..<90: return L("良好", "Good")
        case 50..<75: return L("需改善", "Fair")
        default: return L("高风险", "At Risk")
        }
    }
}

extension VaultItem {
    @MainActor
    var localizedSubtitle: String {
        if !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return username
        }
        if let domain = displayDomain {
            return domain
        }
        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNotes.isEmpty {
            let firstLine = trimmedNotes.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? trimmedNotes
            return String(firstLine.prefix(48))
        }
        return category.localizedName
    }
}
