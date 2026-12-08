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

    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .short
        df.locale = Locale(identifier: "zh_CN")
        return df
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Trashed banner
                if item.isTrashed {
                    HStack(spacing: 12) {
                        Image(systemName: "trash.fill")
                            .foregroundStyle(.red)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("此条目位于废纸篓中")
                                .font(.system(size: 13, weight: .semibold))
                            Text("你可以随时将其恢复到密码库，或选择永久彻底删除。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("恢复项目") {
                            store.restoreFromTrash(item)
                        }
                        .buttonStyle(.borderedProminent)
                        Button("永久删除", role: .destructive) {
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

                // Header section
                headerSection

                // Primary Credentials Card
                if !item.username.isEmpty || !item.password.isEmpty {
                    credentialsCard
                }

                // Live TOTP 2FA Card
                if !item.totpSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    TOTPLiveCard(secret: item.totpSecret) { code in
                        store.copySecret(code, label: "两步验证码", item: item)
                    }
                }

                // URLs Card
                if !item.urls.isEmpty {
                    urlsCard
                }

                // Custom Fields Card
                if !item.customFields.isEmpty {
                    customFieldsCard
                }

                // Detailed Description / Notes Card
                if !item.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    DetailCard(title: "详细描述与备注", systemImage: "text.alignleft") {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(item.notes)
                                .font(.system(size: 13.5))
                                .lineSpacing(4)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            HStack {
                                Spacer()
                                Button {
                                    store.copyPlain(item.notes, label: "备注内容", item: item)
                                } label: {
                                    Label("复制备注", systemImage: "doc.on.doc")
                                        .font(.caption)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                }

                // Password History Card
                if !item.passwordHistory.isEmpty {
                    passwordHistoryCard
                }

                // Metadata Footer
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
            "确认永久删除「\(item.title)」？",
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("永久删除", role: .destructive) {
                store.permanentlyDelete(item)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("永久删除后，该条目将无法再从废纸篓恢复。")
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
                    Label(item.category.displayName, systemImage: item.category.sfSymbol)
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
                    .help(item.isFavorite ? "取消收藏" : "加入收藏")

                    Button {
                        store.editingItem = item
                    } label: {
                        Label("编辑", systemImage: "pencil")
                    }
                    .buttonStyle(.borderedProminent)

                    Menu {
                        Button {
                            store.duplicateItem(item)
                        } label: {
                            Label("创建副本", systemImage: "plus.square.on.square")
                        }
                        Divider()
                        Button(role: .destructive) {
                            store.moveToTrash(item)
                        } label: {
                            Label("移至废纸篓", systemImage: "trash")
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

        return DetailCard(title: "凭据信息", systemImage: "key.fill") {
            VStack(alignment: .leading, spacing: 14) {
                if !item.username.isEmpty {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.category == .card ? "持卡人 / 卡号" : "用户名 / 账号")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(item.username)
                                .font(.system(size: 14, weight: .medium))
                                .textSelection(.enabled)
                        }
                        Spacer()
                        Button {
                            store.copyPlain(item.username, label: "用户名", item: item)
                        } label: {
                            Label("复制", systemImage: "doc.on.doc")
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
                                Text(item.category == .apiKey ? "密钥 / Token" : (item.category == .card ? "安全码 / PIN" : "密码"))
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
                                .help(revealPassword ? "隐藏密码" : "显示密码")

                                Button {
                                    showLargeType.toggle()
                                } label: {
                                    Image(systemName: "textformat.size.larger")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .help("大字号清晰查看（区分 0/O 与 1/l）")

                                Button {
                                    store.copySecret(item.password, label: "密码", item: item)
                                } label: {
                                    Label("复制密码", systemImage: "doc.on.doc.fill")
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
        DetailCard(title: "关联网址", systemImage: "link") {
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
                            store.copyPlain(rawURL, label: "网址", item: item)
                        } label: {
                            Image(systemName: "doc.on.doc")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("复制网址")

                        Button {
                            openExternalURL(rawURL)
                        } label: {
                            Label("打开", systemImage: "arrow.up.right.square")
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
        DetailCard(title: "自定义字段", systemImage: "list.bullet.rectangle") {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(item.customFields.enumerated()), id: \.element.id) { idx, field in
                    if idx > 0 { Divider() }
                    let isRevealed = field.type != .concealed || revealedCustomFieldIDs.contains(field.id)
                    HStack(alignment: .center, spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(field.label.isEmpty ? "未命名字段" : field.label)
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
                                store.copySecret(field.value, label: field.label.isEmpty ? "密文字段" : field.label, item: item)
                            } else {
                                store.copyPlain(field.value, label: field.label.isEmpty ? "字段内容" : field.label, item: item)
                            }
                        } label: {
                            Image(systemName: "doc.on.doc")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("复制")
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
                                Text("变更于 \(Self.dateFormatter.string(from: entry.changedAt))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button {
                                store.copySecret(entry.password, label: "历史密码", item: item)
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
                Label("密码修改历史（共 \(item.passwordHistory.count) 条）", systemImage: "clock.arrow.circlepath")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Metadata Footer

    private var metadataFooter: some View {
        HStack(spacing: 16) {
            Label("创建：\(Self.dateFormatter.string(from: item.createdAt))", systemImage: "calendar")
            Label("修改：\(Self.dateFormatter.string(from: item.updatedAt))", systemImage: "pencil.circle")
            if let lastUsed = item.lastUsedAt {
                Label("最近使用：\(Self.dateFormatter.string(from: lastUsed))", systemImage: "hand.tap")
            }
            Spacer()
            Label("AES-256-GCM 已加密", systemImage: "lock.shield")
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
            DetailCard(title: "两步验证 (TOTP 动态码)", systemImage: "checkmark.shield.fill") {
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
                            Text("每 \(totp.period) 秒自动刷新一次")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Button {
                            onCopy(totp.code)
                        } label: {
                            Label("复制动态码", systemImage: "doc.on.doc")
                                .font(.caption)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                } else {
                    Label("TOTP 密钥格式无效，请检查 Base32 密钥或 otpauth:// 链接", systemImage: "exclamationmark.triangle")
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
                Label("大字号清晰显示", systemImage: "textformat.size.larger")
                    .font(.headline)
                Spacer()
                HStack(spacing: 10) {
                    Label("字母", systemImage: "circle.fill").foregroundStyle(.primary)
                    Label("数字", systemImage: "circle.fill").foregroundStyle(Color(hex: "#2563EB"))
                    Label("符号", systemImage: "circle.fill").foregroundStyle(Color(hex: "#E11D48"))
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
