import Foundation

public struct SecurityAuditReport: Equatable, Sendable {
    public let overallScore: Int
    public let totalAuditedPasswords: Int
    public let weakItems: [VaultItem]
    public let reusedGroups: [[VaultItem]]
    public let agedItems: [VaultItem]
    public let loginsWithout2FA: [VaultItem]

    public var reusedItemCount: Int {
        reusedGroups.reduce(0) { $0 + $1.count }
    }

    public var summaryLabel: String {
        switch overallScore {
        case 90...100: return "极佳"
        case 75..<90: return "良好"
        case 50..<75: return "需改善"
        default: return "高风险"
        }
    }
}

public enum SecurityAuditor {
    /// Default age threshold (180 days) to flag stale passwords.
    public static let agedThresholdDays = 180

    public static func audit(items: [VaultItem], now: Date = Date()) -> SecurityAuditReport {
        let active = items.filter { !$0.isTrashed }
        let itemsWithPassword = active.filter { !$0.password.isEmpty }

        if itemsWithPassword.isEmpty {
            return SecurityAuditReport(
                overallScore: 100,
                totalAuditedPasswords: 0,
                weakItems: [],
                reusedGroups: [],
                agedItems: [],
                loginsWithout2FA: []
            )
        }

        // Weak passwords
        let weakItems = itemsWithPassword.filter { item in
            let strength = PasswordGenerator.evaluateStrength(of: item.password)
            return strength.level <= .weak
        }

        // Reused passwords (exact match across multiple active items)
        var byPassword: [String: [VaultItem]] = [:]
        for item in itemsWithPassword {
            byPassword[item.password, default: []].append(item)
        }
        let reusedGroups = byPassword.values
            .filter { $0.count > 1 }
            .sorted { $0.count > $1.count }

        // Aged passwords (> 180 days since last password change)
        let thresholdInterval = TimeInterval(agedThresholdDays * 86_400)
        let agedItems = itemsWithPassword.filter { item in
            now.timeIntervalSince(item.passwordUpdatedAt) > thresholdInterval
        }

        // Logins without 2FA
        let loginsWithout2FA = active.filter { item in
            item.category == .login && item.totpSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }

        // Compute weighted security score (0-100)
        let total = Double(itemsWithPassword.count)
        let weakPenalty = (Double(weakItems.count) / total) * 45.0
        let reusedCount = reusedGroups.reduce(0) { $0 + $1.count }
        let reusedPenalty = (Double(reusedCount) / total) * 35.0
        let agedPenalty = (Double(agedItems.count) / total) * 12.0
        let twoFactorRatio = active.filter { $0.category == .login }.isEmpty
            ? 0.0
            : Double(loginsWithout2FA.count) / Double(active.filter { $0.category == .login }.count)
        let twoFactorPenalty = twoFactorRatio * 8.0

        let rawScore = 100.0 - weakPenalty - reusedPenalty - agedPenalty - twoFactorPenalty
        let clampedScore = max(0, min(100, Int(rawScore.rounded())))

        return SecurityAuditReport(
            overallScore: clampedScore,
            totalAuditedPasswords: itemsWithPassword.count,
            weakItems: weakItems,
            reusedGroups: reusedGroups,
            agedItems: agedItems,
            loginsWithout2FA: loginsWithout2FA
        )
    }
}
