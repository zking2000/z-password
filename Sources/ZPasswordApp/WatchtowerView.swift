import SwiftUI
import ZPasswordCore

struct WatchtowerView: View {
    @Bindable var store: VaultStore

    private var report: SecurityAuditReport {
        store.auditReport
    }

    private var scoreColor: Color {
        switch report.overallScore {
        case 90...100: return Color.zpSuccess
        case 75..<90: return Color(hex: "#2563EB")
        case 50..<75: return Color.zpWarning
        default: return Color.zpDanger
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Header + Score Hero Card
                DetailCard {
                    HStack(spacing: 24) {
                        ZStack {
                            Circle()
                                .stroke(Color.secondary.opacity(0.14), lineWidth: 12)
                            Circle()
                                .trim(from: 0, to: Double(report.overallScore) / 100.0)
                                .stroke(scoreColor, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .animation(.spring(response: 0.6, dampingFraction: 0.8), value: report.overallScore)
                            VStack(spacing: 2) {
                                Text("\(report.overallScore)")
                                    .font(.system(size: 32, weight: .bold, design: .rounded))
                                    .foregroundStyle(scoreColor)
                                Text(report.summaryLabel)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: 112, height: 112)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("密码安全体检 · Watchtower")
                                .font(.system(size: 22, weight: .bold))
                            Text("实时扫描密码库中的弱密码、重复使用的密码、长期未更换密码以及未开启两步验证的重要登录项。")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)

                            HStack(spacing: 12) {
                                StatPill(title: "已检测密码", value: "\(report.totalAuditedPasswords)", color: Color.zpAccent)
                                StatPill(title: "弱密码", value: "\(report.weakItems.count)", color: report.weakItems.isEmpty ? Color.zpSuccess : Color.zpDanger)
                                StatPill(title: "重复使用", value: "\(report.reusedItemCount)", color: report.reusedItemCount == 0 ? Color.zpSuccess : Color.zpWarning)
                                StatPill(title: "超期未换", value: "\(report.agedItems.count)", color: report.agedItems.isEmpty ? Color.zpSuccess : Color.orange)
                            }
                            .padding(.top, 4)
                        }
                        Spacer()
                    }
                }

                // Weak Passwords Section
                AuditIssueSection(
                    title: "弱密码风险",
                    subtitle: "熵值过低、长度不足或包含常见规律，容易被暴力破解",
                    systemImage: "exclamationmark.octagon.fill",
                    accentColor: Color.zpDanger,
                    items: report.weakItems,
                    emptyMessage: "太棒了！当前没有检测到弱密码。",
                    onSelect: jumpToItem
                )

                // Reused Passwords Section
                DetailCard(title: "重复使用的密码", systemImage: "square.on.square.badge.person.crop") {
                    if report.reusedGroups.isEmpty {
                        Label("所有账号均使用彼此独立的唯一密码，安全性极佳！", systemImage: "checkmark.seal.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(Color.zpSuccess)
                    } else {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("在多个网站复用相同密码会导致“撞库”风险，建议为每个重要账号生成独立强密码。")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            ForEach(Array(report.reusedGroups.enumerated()), id: \.offset) { idx, group in
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("重复密码组 #\(idx + 1) · 共 \(group.count) 个条目共用同一密码")
                                        .font(.caption)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(Color.zpWarning)

                                    ForEach(group) { item in
                                        AuditItemRow(item: item, badgeText: "重复密码", badgeColor: Color.zpWarning) {
                                            jumpToItem(item)
                                        }
                                    }
                                }
                                .padding(10)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color.zpWarning.opacity(0.06))
                                )
                            }
                        }
                    }
                }

                // Aged Passwords Section
                AuditIssueSection(
                    title: "长期未更换密码（超过 \(SecurityAuditor.agedThresholdDays) 天）",
                    subtitle: "对于银行、邮箱及核心云服务账号，定期轮换密码可进一步降低泄露风险",
                    systemImage: "clock.badge.exclamationmark",
                    accentColor: .orange,
                    items: report.agedItems,
                    emptyMessage: "所有密码均为近期更新，无需轮换。",
                    onSelect: jumpToItem
                )

                // Logins Without 2FA
                AuditIssueSection(
                    title: "未配置两步验证 (TOTP) 的网站登录",
                    subtitle: "为重要账号开启 TOTP 动态验证码，即使密码泄露也能守住第二道防线",
                    systemImage: "shield.slash",
                    accentColor: Color.zpAccent,
                    items: report.loginsWithout2FA,
                    emptyMessage: "所有网站登录条目均已配置两步验证！",
                    onSelect: jumpToItem
                )
            }
            .padding(24)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func jumpToItem(_ item: VaultItem) {
        store.sidebarSelection = .allItems
        store.selectedItemID = item.id
    }
}

private struct StatPill: View {
    let title: String
    let value: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(color)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(color.opacity(0.08))
        )
    }
}

private struct AuditIssueSection: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let accentColor: Color
    let items: [VaultItem]
    let emptyMessage: String
    let onSelect: (VaultItem) -> Void

    var body: some View {
        DetailCard(title: title, systemImage: systemImage) {
            if items.isEmpty {
                Label(emptyMessage, systemImage: "checkmark.seal.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.zpSuccess)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    ForEach(items) { item in
                        AuditItemRow(item: item, badgeText: "查看并修复", badgeColor: accentColor) {
                            onSelect(item)
                        }
                    }
                }
            }
        }
    }
}

private struct AuditItemRow: View {
    let item: VaultItem
    let badgeText: String
    let badgeColor: Color
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ItemAvatarBadge(item: item, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 13.5, weight: .semibold))
                Text(item.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(badgeText) {
                action()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(badgeColor)
        }
        .padding(.vertical, 4)
    }
}
