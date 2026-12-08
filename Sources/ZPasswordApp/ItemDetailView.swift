import AppKit
import SwiftUI
import ZPasswordCore

struct ItemDetailView: View {
    let item: VaultItem
    @Bindable var store: VaultStore

    @State private var revealPassword: Bool = false
    @State private var revealedCustomFieldIDs: Set<UUID> = []
    @State private var showLargeType: Bool = false
    @State private var showHistory: Bool = false
    @State private var showDeleteConfirm: Bool = false

    private func formatDate(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .short
        df.locale = LanguageManager.shared.language.locale
        return df.string(from: date)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if item.isTrashed {
                    HStack(spacing: 12) {
                        Image(systemName: "trash.fill")
                            .foregroundStyle(.red)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("此条目位于废纸篓中", "This item is in the Trash"))
                                .font(.system(size: 13, weight: .semibold))
                            Text(L("你可以随时将其恢复到密码库，或选择永久彻底删除。", "You can restore it to your vault anytime, or delete it permanently."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(L("恢复项目", "Restore")) {
                            store.restoreFromTrash(item)
                        }
                        .buttonStyle(.borderedProminent)
                        Button(L("永久删除", "Delete Forever"), role: .destructive) {
                            showDeleteConfirm = true
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.red.opacity(0.08))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color.red.opacity(0.25), lineWidth: 1)
                            )
                    )
                }

                headerSection

                if !item.username.isEmpty || !item.password.isEmpty {
                    credentialsCard
                }

                if !item.totpSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    TOTPLiveCard(secret: item.totpSecret) { code in
                        store.copySecret(code, label: L("两步验证码", "2FA Code"), item: item)
                    }
                }

                if !item.urls.isEmpty {
                    urlsCard
                }

                if !item.customFields.isEmpty {
                    customFieldsCard
                }

                if !item.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    DetailCard(title: L("详细描述与备注", "Notes & Description"), systemImage: "text.alignleft") {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(item.notes)
                                .font(.system(size: 13.5))
                                .lineSpacing(4)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            HStack {
                                Spacer()
                                Button {
                                    store.copyPlain(item.notes, label: L("备注内容", "Notes"), item: item)
                                } label: {
                                    Label(L("复制备注", "Copy Notes"), systemImage: "doc.on.doc")
                                        .font(.caption)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                }

                if !item.passwordHistory.isEmpty {
                    passwordHistoryCard
                }

                metadataFooter
            }
            .padding(24)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onChange(of: item.id) { _, _ in
            revealPassword = false
            revealedCustomFieldIDs.removeAll()
            showHistory = false
        }
        .popover(isPresented: $showLargeType, arrowEdge: .bottom) {
            LargeTypePasswordPopover(password: item.password)
        }
        .confirmationDialog(
            L("确认永久删除「\(item.title)」？", "Permanently delete \"\(item.title)\"?"),
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button(L("永久删除", "Delete Forever"), role: .destructive) {
                store.permanentlyDelete(item)
            }
            Button(L("取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(L("永久删除后，该条目将无法再从废纸篓恢复。", "Once deleted permanently, this item cannot be recovered."))
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(alignment: .center, spacing: 16) {
            ItemAvatarBadge(item: item, size: 54)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(item.title)
                        .font(.system(size: 22, weight: .bold))
                        .lineLimit(2)

                    if item.isFavorite {
                        Image(systemName: "star.fill")
                            .foregroundStyle(.yellow)
                            .font(.system(size: 14))
                    }
                }

                HStack(spacing: 8) {
                    Label(item.category.localizedName, systemImage: item.category.sfSymbol)
                        .font(.system(size: 11.5, weight: .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color(hex: item.effectiveAccentHex).opacity(0.12)))
                        .foregroundStyle(Color(hex: item.effectiveAccentHex))

                    ForEach(item.tags, id: \.self) { tag in
                        Text("#\(tag)")
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.secondary.opacity(0.12)))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer()

            if !item.isTrashed {
                HStack(spacing: 8) {
                    Button {
                        store.toggleFavorite(item)
                    } label: {
                        Image(systemName: item.isFavorite ? "star.fill" : "star")
                            .foregroundStyle(item.isFavorite ? .yellow : .secondary)
                    }
                    .buttonStyle(.bordered)
                    .help(item.isFavorite ? L("取消收藏", "Remove Favorite") : L("加入收藏", "Add to Favorites"))

                    Button {
                        store.editingItem = item
                    } label: {
                        Label(L("编辑", "Edit"), systemImage: "pencil")
                    }
                    .buttonStyle(.borderedProminent)

                    Menu {
                        Button {
                            store.duplicateItem(item)
                        } label: {
                            Label(L("创建副本", "Duplicate"), systemImage: "plus.square.on.square")
                        }
                        Divider()
                        Button(role: .destructive) {
                            store.moveToTrash(item)
                        } label: {
                            Label(L("移至废纸篓", "Move to Trash"), systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .frame(width: 28)
                }
            }
        }
    }

    // MARK: - Credentials Card

    private var credentialsCard: some View {
        let strength = PasswordGenerator.evaluateStrength(of: item.password)

        return DetailCard(title: L("凭据信息", "Credentials"), systemImage: "key.fill") {
            VStack(alignment: .leading, spacing: 14) {
                if !item.username.isEmpty {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.category == .card ? L("持卡人 / 卡号", "Cardholder / Number") : L("用户名 / 账号", "Username / Account"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(item.username)
                                .font(.system(size: 14, weight: .medium))
                                .textSelection(.enabled)
                        }
                        Spacer()
                        Button {
                            store.copyPlain(item.username, label: L("用户名", "Username"), item: item)
                        } label: {
                            Label(L("复制", "Copy"), systemImage: "doc.on.doc")
                                .font(.caption)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }

                if !item.username.isEmpty && !item.password.isEmpty {
                    Divider()
                }

                if !item.password.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .center, spacing: 8) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.category == .apiKey
                                     ? L("密钥 / Token", "API Key / Token")
                                     : (item.category == .card ? L("安全码 / PIN", "CVV / PIN") : L("密码", "Password")))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)

                                if revealPassword {
                                    ColoredPasswordText(password: item.password, fontSize: 15, weight: .semibold)
                                } else {
                                    Text(String(repeating: "•", count: min(max(item.password.count, 10), 22)))
                                        .font(.system(size: 16, weight: .bold, design: .monospaced))
                                        .tracking(2)
                                        .foregroundStyle(.primary)
                                }
                            }

                            Spacer()

                            HStack(spacing: 6) {
                                Button {
                                    revealPassword.toggle()
                                } label: {
                                    Image(systemName: revealPassword ? "eye.slash" : "eye")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .help(revealPassword ? L("隐藏密码", "Hide Password") : L("显示密码", "Reveal Password"))

                                Button {
                                    showLargeType.toggle()
                                } label: {
                                    Image(systemName: "textformat.size.larger")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .help(L("大字号清晰查看（区分 0/O 与 1/l）", "Large Type Viewer (distinguish 0/O and 1/l)"))

                                Button {
                                    store.copySecret(item.password, label: L("密码", "Password"), item: item)
                                } label: {
                                    Label(L("复制密码", "Copy"), systemImage: "doc.on.doc.fill")
                                        .font(.caption)
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }
                        }

                        PasswordStrengthBar(report: strength)
                    }
                }
            }
        }
    }

    // MARK: - URLs Card

    private var urlsCard: some View {
        DetailCard(title: L("关联网址", "Websites & URLs"), systemImage: "link") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(item.urls.enumerated()), id: \.offset) { idx, rawURL in
                    if idx > 0 { Divider() }
                    HStack {
                        Text(rawURL)
                            .font(.system(size: 13.5))
                            .foregroundStyle(Color.zpAccent)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                        Spacer()
                        Button {
                            store.copyPlain(rawURL, label: L("网址", "URL"), item: item)
                        } label: {
                            Image(systemName: "doc.on.doc")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help(L("复制网址", "Copy URL"))

                        Button {
                            openExternalURL(rawURL)
                        } label: {
                            Label(L("打开", "Open"), systemImage: "arrow.up.right.square")
                                .font(.caption)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    // MARK: - Custom Fields Card

    private var customFieldsCard: some View {
        DetailCard(title: L("自定义字段", "Custom Fields"), systemImage: "list.bullet.rectangle") {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(item.customFields.enumerated()), id: \.element.id) { idx, field in
                    if idx > 0 { Divider() }
                    let isRevealed = field.type != .concealed || revealedCustomFieldIDs.contains(field.id)
                    HStack(alignment: .center, spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(field.label.isEmpty ? L("未命名字段", "Untitled Field") : field.label)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if isRevealed {
                                if field.type == .concealed {
                                    ColoredPasswordText(password: field.value, fontSize: 13.5)
                                } else {
                                    Text(field.value)
                                        .font(.system(size: 13.5))
                                        .textSelection(.enabled)
                                }
                            } else {
                                Text(String(repeating: "•", count: min(max(field.value.count, 8), 18)))
                                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                            }
                        }

                        Spacer()

                        if field.type == .concealed {
                            Button {
                                if revealedCustomFieldIDs.contains(field.id) {
                                    revealedCustomFieldIDs.remove(field.id)
                                } else {
                                    revealedCustomFieldIDs.insert(field.id)
                                }
                            } label: {
                                Image(systemName: isRevealed ? "eye.slash" : "eye")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }

                        Button {
                            if field.type == .concealed {
                                store.copySecret(field.value, label: field.label.isEmpty ? L("密文字段", "Secret") : field.label, item: item)
                            } else {
                                store.copyPlain(field.value, label: field.label.isEmpty ? L("字段内容", "Field") : field.label, item: item)
                            }
                        } label: {
                            Image(systemName: "doc.on.doc")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help(L("复制", "Copy"))
                    }
                }
            }
        }
    }

    // MARK: - Password History Card

    private var passwordHistoryCard: some View {
        DetailCard(title: nil) {
            DisclosureGroup(isExpanded: $showHistory) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(item.passwordHistory) { entry in
                        Divider()
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                ColoredPasswordText(password: entry.password, fontSize: 12.5)
                                Text(L("变更于 \(formatDate(entry.changedAt))", "Changed \(formatDate(entry.changedAt))"))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button {
                                store.copySecret(entry.password, label: L("历史密码", "Previous Password"), item: item)
                            } label: {
                                Image(systemName: "doc.on.doc")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
                .padding(.top, 8)
            } label: {
                Label(
                    L("密码修改历史（共 \(item.passwordHistory.count) 条）", "Password History (\(item.passwordHistory.count))"),
                    systemImage: "clock.arrow.circlepath"
                )
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Metadata Footer

    private var metadataFooter: some View {
        HStack(spacing: 16) {
            Label(L("创建：\(formatDate(item.createdAt))", "Created: \(formatDate(item.createdAt))"), systemImage: "calendar")
            Label(L("修改：\(formatDate(item.updatedAt))", "Modified: \(formatDate(item.updatedAt))"), systemImage: "pencil.circle")
            if let lastUsed = item.lastUsedAt {
                Label(L("最近使用：\(formatDate(lastUsed))", "Last Used: \(formatDate(lastUsed))"), systemImage: "hand.tap")
            }
            Spacer()
            Label(L("AES-256-GCM 已加密", "AES-256-GCM Encrypted"), systemImage: "lock.shield")
                .foregroundStyle(Color.zpSuccess)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .padding(.top, 4)
    }

    private func openExternalURL(_ raw: String) {
        let normalized = raw.contains("://") ? raw : "https://\(raw)"
        if let url = URL(string: normalized) {
            NSWorkspace.shared.open(url)
            store.markItemUsed(item)
        }
    }
}

// MARK: - Live TOTP Card

private struct TOTPLiveCard: View {
    let secret: String
    let onCopy: (String) -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { context in
            DetailCard(title: L("两步验证 (TOTP 动态码)", "Two-Factor Authentication (TOTP)"), systemImage: "checkmark.shield.fill") {
                if let totp = TOTPGenerator.generate(input: secret, at: context.date) {
                    HStack(spacing: 14) {
                        ZStack {
                            Circle()
                                .stroke(Color.secondary.opacity(0.18), lineWidth: 3.5)
                            Circle()
                                .trim(from: 0, to: totp.progress)
                                .stroke(
                                    totp.secondsRemaining <= 5 ? Color.red : Color.zpAccent,
                                    style: StrokeStyle(lineWidth: 3.5, lineCap: .round)
                                )
                                .rotationEffect(.degrees(-90))
                                .animation(.linear(duration: 0.9), value: totp.secondsRemaining)
                            Text("\(totp.secondsRemaining)")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(totp.secondsRemaining <= 5 ? .red : .primary)
                        }
                        .frame(width: 34, height: 34)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(totp.formattedCode)
                                .font(.system(size: 24, weight: .bold, design: .monospaced))
                                .foregroundStyle(totp.secondsRemaining <= 5 ? Color.red : Color.primary)
                            Text(L("每 \(totp.period) 秒自动刷新一次", "Refreshes every \(totp.period) seconds"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Button {
                            onCopy(totp.code)
                        } label: {
                            Label(L("复制动态码", "Copy Code"), systemImage: "doc.on.doc")
                                .font(.caption)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                } else {
                    Label(L("TOTP 密钥格式无效，请检查 Base32 密钥或 otpauth:// 链接", "Invalid TOTP secret. Please check the Base32 key or otpauth:// URI."), systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
    }
}

// MARK: - 1Password-Style Large Type Popover

private struct LargeTypePasswordPopover: View {
    let password: String

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(L("大字号清晰显示", "Large Type"), systemImage: "textformat.size.larger")
                    .font(.headline)
                Spacer()
                HStack(spacing: 10) {
                    Label(L("字母", "Letters"), systemImage: "circle.fill").foregroundStyle(.primary)
                    Label(L("数字", "Digits"), systemImage: "circle.fill").foregroundStyle(Color(hex: "#2563EB"))
                    Label(L("符号", "Symbols"), systemImage: "circle.fill").foregroundStyle(Color(hex: "#E11D48"))
                }
                .font(.caption2)
            }

            let chars = Array(password)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 34), spacing: 6)], spacing: 8) {
                ForEach(Array(chars.enumerated()), id: \.offset) { idx, ch in
                    VStack(spacing: 2) {
                        Text(String(ch))
                            .font(.system(size: 20, weight: .bold, design: .monospaced))
                            .foregroundStyle(colorFor(ch))
                        Text("\(idx + 1)")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .frame(width: 34, height: 44)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.secondary.opacity(0.08))
                    )
                }
            }
        }
        .padding(18)
        .frame(width: 440)
    }

    private func colorFor(_ ch: Character) -> Color {
        if ch.isNumber { return Color(hex: "#2563EB") }
        if !ch.isLetter && !ch.isWhitespace { return Color(hex: "#E11D48") }
        return .primary
    }
}
