import Foundation

// MARK: - Item Category

public enum ItemCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case login
    case card
    case secureNote
    case apiKey
    case identity

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .login: return "网站登录"
        case .card: return "银行与支付卡"
        case .secureNote: return "安全笔记"
        case .apiKey: return "密钥与令牌"
        case .identity: return "身份与证件"
        }
    }

    public var englishSubtitle: String {
        switch self {
        case .login: return "Login"
        case .card: return "Payment Card"
        case .secureNote: return "Secure Note"
        case .apiKey: return "API & License"
        case .identity: return "Identity"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .login: return "globe"
        case .card: return "creditcard.fill"
        case .secureNote: return "doc.text.fill"
        case .apiKey: return "key.horizontal.fill"
        case .identity: return "person.text.rectangle.fill"
        }
    }

    public var defaultAccentHex: String {
        switch self {
        case .login: return "#2563EB"
        case .card: return "#059669"
        case .secureNote: return "#D97706"
        case .apiKey: return "#7C3AED"
        case .identity: return "#0891B2"
        }
    }
}

// MARK: - Custom Field

public enum CustomFieldType: String, Codable, CaseIterable, Identifiable, Sendable {
    case text
    case concealed
    case url
    case email

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .text: return "文本"
        case .concealed: return "隐藏密文"
        case .url: return "网址"
        case .email: return "邮箱"
        }
    }
}

public struct CustomField: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var label: String
    public var value: String
    public var type: CustomFieldType

    public init(
        id: UUID = UUID(),
        label: String = "",
        value: String = "",
        type: CustomFieldType = .text
    ) {
        self.id = id
        self.label = label
        self.value = value
        self.type = type
    }
}

// MARK: - Password History

public struct PasswordHistoryEntry: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var password: String
    public var changedAt: Date

    public init(id: UUID = UUID(), password: String, changedAt: Date = Date()) {
        self.id = id
        self.password = password
        self.changedAt = changedAt
    }
}

// MARK: - Vault Item

public struct VaultItem: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var category: ItemCategory
    public var username: String
    public var password: String
    public var urls: [String]
    public var notes: String
    public var totpSecret: String
    public var tags: [String]
    public var customFields: [CustomField]
    public var isFavorite: Bool
    public var accentHex: String?
    public var passwordHistory: [PasswordHistoryEntry]
    public var passwordUpdatedAt: Date
    public var createdAt: Date
    public var updatedAt: Date
    public var lastUsedAt: Date?
    public var trashedAt: Date?

    public init(
        id: UUID = UUID(),
        title: String = "",
        category: ItemCategory = .login,
        username: String = "",
        password: String = "",
        urls: [String] = [],
        notes: String = "",
        totpSecret: String = "",
        tags: [String] = [],
        customFields: [CustomField] = [],
        isFavorite: Bool = false,
        accentHex: String? = nil,
        passwordHistory: [PasswordHistoryEntry] = [],
        passwordUpdatedAt: Date = Date(),
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        lastUsedAt: Date? = nil,
        trashedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.category = category
        self.username = username
        self.password = password
        self.urls = urls
        self.notes = notes
        self.totpSecret = totpSecret
        self.tags = tags
        self.customFields = customFields
        self.isFavorite = isFavorite
        self.accentHex = accentHex
        self.passwordHistory = passwordHistory
        self.passwordUpdatedAt = passwordUpdatedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lastUsedAt = lastUsedAt
        self.trashedAt = trashedAt
    }

    public var isTrashed: Bool {
        trashedAt != nil
    }

    public var primaryURL: String? {
        urls.first(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
    }

    public var displayDomain: String? {
        guard let raw = primaryURL else { return nil }
        let normalized = raw.contains("://") ? raw : "https://\(raw)"
        guard let url = URL(string: normalized), let host = url.host else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    public var subtitle: String {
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
        return category.displayName
    }

    public var effectiveAccentHex: String {
        accentHex ?? category.defaultAccentHex
    }

    public var monogram: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "Z" }
        return String(first).uppercased()
    }

    public func matches(query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return true }
        let terms = q.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let haystack = ([
            title,
            username,
            notes,
            category.displayName,
            category.englishSubtitle
        ] + urls + tags + customFields.flatMap { [$0.label, $0.type == .concealed ? "" : $0.value] })
            .joined(separator: " ")
            .lowercased()
        return terms.allSatisfy { haystack.contains($0) }
    }
}

// MARK: - Vault Settings

public struct VaultSettings: Codable, Equatable, Sendable {
    /// Auto-lock timeout in minutes. 0 means never.
    public var autoLockMinutes: Int
    /// Lock automatically when Mac sleeps or screen locks.
    public var lockOnSleep: Bool
    /// Seconds before automatically clearing copied secret from clipboard. 0 means disabled.
    public var clipboardClearSeconds: Int
    /// Enable Touch ID unlock (when supported by hardware and keychain).
    public var touchIDEnabled: Bool
    /// Number of rolling encrypted backups to retain.
    public var maxRollingBackups: Int

    public init(
        autoLockMinutes: Int = 5,
        lockOnSleep: Bool = true,
        clipboardClearSeconds: Int = 30,
        touchIDEnabled: Bool = false,
        maxRollingBackups: Int = 15
    ) {
        self.autoLockMinutes = autoLockMinutes
        self.lockOnSleep = lockOnSleep
        self.clipboardClearSeconds = clipboardClearSeconds
        self.touchIDEnabled = touchIDEnabled
        self.maxRollingBackups = maxRollingBackups
    }
}

// MARK: - Vault Data (Decrypted Payload)

public struct VaultData: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var vaultId: UUID
    public var vaultName: String
    public var items: [VaultItem]
    public var settings: VaultSettings
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        schemaVersion: Int = VaultData.currentSchemaVersion,
        vaultId: UUID = UUID(),
        vaultName: String = "我的密码库",
        items: [VaultItem] = [],
        settings: VaultSettings = VaultSettings(),
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.schemaVersion = schemaVersion
        self.vaultId = vaultId
        self.vaultName = vaultName
        self.items = items
        self.settings = settings
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var activeItems: [VaultItem] {
        items.filter { !$0.isTrashed }
    }

    public var trashedItems: [VaultItem] {
        items.filter { $0.isTrashed }
    }

    public var allTags: [String] {
        var counts: [String: Int] = [:]
        for item in activeItems {
            for tag in item.tags {
                let cleaned = tag.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleaned.isEmpty {
                    counts[cleaned, default: 0] += 1
                }
            }
        }
        return counts.keys.sorted { lhs, rhs in
            if counts[lhs] != counts[rhs] {
                return (counts[lhs] ?? 0) > (counts[rhs] ?? 0)
            }
            return lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
        }
    }
}

// MARK: - Sort Order

public enum ItemSortOrder: String, CaseIterable, Identifiable, Sendable {
    case updatedDescending
    case titleAscending
    case createdDescending
    case recentlyUsed

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .updatedDescending: return "最近修改"
        case .titleAscending: return "名称 (A-Z)"
        case .createdDescending: return "最近创建"
        case .recentlyUsed: return "最近使用"
        }
    }

    public func sort(_ items: [VaultItem]) -> [VaultItem] {
        items.sorted { lhs, rhs in
            switch self {
            case .updatedDescending:
                return lhs.updatedAt > rhs.updatedAt
            case .titleAscending:
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            case .createdDescending:
                return lhs.createdAt > rhs.createdAt
            case .recentlyUsed:
                let lDate = lhs.lastUsedAt ?? lhs.updatedAt
                let rDate = rhs.lastUsedAt ?? rhs.updatedAt
                return lDate > rDate
            }
        }
    }
}
