import SwiftUI
import ZPasswordCore

struct ItemEditorSheet: View {
    let existingItem: VaultItem?
    let initialPassword: String
    let onSave: (VaultItem) -> Void
    let onCancel: () -> Void

    @State private var title: String
    @State private var category: ItemCategory
    @State private var username: String
    @State private var password: String
    @State private var urlsText: String
    @State private var totpSecret: String
    @State private var tagsText: String
    @State private var notes: String
    @State private var customFields: [CustomField]
    @State private var isFavorite: Bool
    @State private var accentHex: String

    @State private var showPassword: Bool = true
    @State private var showQuickGenerator: Bool = false
    @State private var genOptions = RandomPasswordOptions(length: 20)
    @State private var validationError: String?

    init(
        existingItem: VaultItem? = nil,
        initialPassword: String = "",
        onSave: @escaping (VaultItem) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.existingItem = existingItem
        self.initialPassword = initialPassword
        self.onSave = onSave
        self.onCancel = onCancel

        let item = existingItem ?? VaultItem(password: initialPassword)
        _title = State(initialValue: item.title)
        _category = State(initialValue: item.category)
        _username = State(initialValue: item.username)
        _password = State(initialValue: item.password)
        _urlsText = State(initialValue: item.urls.joined(separator: "\n"))
        _totpSecret = State(initialValue: item.totpSecret)
        _tagsText = State(initialValue: item.tags.joined(separator: ", "))
        _notes = State(initialValue: item.notes)
        _customFields = State(initialValue: item.customFields)
        _isFavorite = State(initialValue: item.isFavorite)
        _accentHex = State(initialValue: item.effectiveAccentHex)
    }

    private var strengthReport: PasswordStrengthReport {
        PasswordGenerator.evaluateStrength(of: password)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(hex: accentHex))
                        .frame(width: 28, height: 28)
                        .overlay(
                            Image(systemName: category.sfSymbol)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                        )
                    Text(existingItem == nil ? L("新建密码条目", "New Vault Item") : L("编辑密码条目", "Edit Vault Item"))
                        .font(.headline)
                }
                Spacer()
                Toggle(isOn: $isFavorite) {
                    Label(L("收藏", "Favorite"), systemImage: isFavorite ? "star.fill" : "star")
                        .foregroundStyle(isFavorite ? .yellow : .secondary)
                }
                .toggleStyle(.button)
                .controlSize(.small)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    DetailCard(title: L("基本信息与标识", "Basic Info & Identity"), systemImage: "tag.fill") {
                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(L("清晰易懂的名称 *", "Clear Title *"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                TextField(L("例如：GitHub 开发者账号 / 招商银行信用卡 / AWS 生产密钥", "e.g. GitHub Main Account / Corporate Visa / AWS Prod Key"), text: $title)
                                    .textFieldStyle(.roundedBorder)
                            }

                            HStack(spacing: 14) {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(L("分类", "Category"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Picker(L("分类", "Category"), selection: $category) {
                                        ForEach(ItemCategory.allCases) { cat in
                                            Label(cat.localizedName, systemImage: cat.sfSymbol).tag(cat)
                                        }
                                    }
                                    .labelsHidden()
                                    .onChange(of: category) { _, newCat in
                                        if existingItem == nil {
                                            accentHex = newCat.defaultAccentHex
                                        }
                                    }
                                }

                                VStack(alignment: .leading, spacing: 5) {
                                    Text(L("标识颜色", "Accent Color"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    HStack(spacing: 6) {
                                        ForEach(AccentPalette.swatches, id: \.hex) { swatch in
                                            Circle()
                                                .fill(Color(hex: swatch.hex))
                                                .frame(width: 18, height: 18)
                                                .overlay(
                                                    Circle()
                                                        .strokeBorder(.white, lineWidth: accentHex == swatch.hex ? 2 : 0)
                                                )
                                                .overlay(
                                                    Circle()
                                                        .strokeBorder(Color(hex: swatch.hex), lineWidth: accentHex == swatch.hex ? 1.5 : 0)
                                                        .padding(-2)
                                                )
                                                .onTapGesture {
                                                    accentHex = swatch.hex
                                                }
                                                .help(swatch.name)
                                        }
                                    }
                                }
                            }

                            VStack(alignment: .leading, spacing: 5) {
                                Text(L("标签（逗号分隔，方便快速归类筛选）", "Tags (comma-separated for quick filtering)"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                TextField(L("例如：工作, 金融, 服务器", "e.g. work, finance, automation"), text: $tagsText)
                                    .textFieldStyle(.roundedBorder)
                            }
                        }
                    }

                    DetailCard(title: L("账号与密码", "Account & Password"), systemImage: "key.fill") {
                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(category == .card ? L("持卡人 / 卡号", "Cardholder / Number") : L("用户名 / 邮箱 / 账号", "Username / Email / Account"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                TextField(L("输入登录用户名、邮箱或手机号", "Enter username, email, or account ID"), text: $username)
                                    .textFieldStyle(.roundedBorder)
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(category == .apiKey
                                         ? L("密钥 / Token", "API Key / Token")
                                         : L("密码（支持手工输入或一键随机生成）", "Password (enter manually or generate)"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Button {
                                        password = PasswordGenerator.generateRandom(options: genOptions)
                                        showPassword = true
                                    } label: {
                                        Label(L("一键随机生成", "Quick Generate"), systemImage: "sparkles")
                                            .font(.caption)
                                    }
                                    .buttonStyle(.link)

                                    Button {
                                        showQuickGenerator.toggle()
                                    } label: {
                                        Label(L("高级生成选项", "Options"), systemImage: "slider.horizontal.3")
                                            .font(.caption)
                                    }
                                    .buttonStyle(.link)
                                    .popover(isPresented: $showQuickGenerator, arrowEdge: .bottom) {
                                        InlineQuickGeneratorPopover(options: $genOptions) { generated in
                                            password = generated
                                            showPassword = true
                                        }
                                    }
                                }

                                HStack(spacing: 6) {
                                    Group {
                                        if showPassword {
                                            TextField(L("输入或生成复杂密码", "Enter or generate strong password"), text: $password)
                                                .font(.system(size: 13, design: .monospaced))
                                        } else {
                                            SecureField(L("输入或生成复杂密码", "Enter or generate strong password"), text: $password)
                                        }
                                    }
                                    .textFieldStyle(.roundedBorder)

                                    Button {
                                        showPassword.toggle()
                                    } label: {
                                        Image(systemName: showPassword ? "eye.slash" : "eye")
                                    }
                                    .buttonStyle(.bordered)
                                    .help(showPassword ? L("隐藏", "Hide") : L("显示", "Show"))
                                }

                                if !password.isEmpty {
                                    PasswordStrengthBar(report: strengthReport, compact: false)
                                        .padding(.top, 2)
                                }
                            }

                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(L("两步验证 TOTP 密钥（可选）", "Two-Factor TOTP Secret (Optional)"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    if !totpSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                        if let preview = TOTPGenerator.generate(input: totpSecret) {
                                            Label(L("预览：\(preview.formattedCode)", "Preview: \(preview.formattedCode)"), systemImage: "checkmark.circle.fill")
                                                .font(.caption2)
                                                .foregroundStyle(Color.zpSuccess)
                                        } else {
                                            Label(L("格式无效", "Invalid format"), systemImage: "exclamationmark.triangle.fill")
                                                .font(.caption2)
                                                .foregroundStyle(.orange)
                                        }
                                    }
                                }
                                TextField(L("粘贴 Base32 密钥（如 JBSWY3DPEHPK3PXP）或 otpauth:// 链接", "Paste Base32 secret (e.g. JBSWY3DPEHPK3PXP) or otpauth:// URI"), text: $totpSecret)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 12.5, design: .monospaced))
                            }
                        }
                    }

                    DetailCard(title: L("网址与详细描述", "URLs & Detailed Notes"), systemImage: "doc.text.fill") {
                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(L("网站地址（每行一个 URL）", "Website URLs (one per line)"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                TextEditor(text: $urlsText)
                                    .font(.system(size: 12.5, design: .monospaced))
                                    .frame(height: 52)
                                    .padding(4)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(Color(nsColor: .textBackgroundColor))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                    .strokeBorder(Color.secondary.opacity(0.25), lineWidth: 1)
                                            )
                                    )
                            }

                            VStack(alignment: .leading, spacing: 5) {
                                Text(L("详细描述与安全备注", "Detailed Notes & Description"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                TextEditor(text: $notes)
                                    .font(.system(size: 13))
                                    .frame(minHeight: 96)
                                    .padding(4)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(Color(nsColor: .textBackgroundColor))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                    .strokeBorder(Color.secondary.opacity(0.25), lineWidth: 1)
                                            )
                                    )
                                Text(L("可记录账号用途、密保问题、绑定手机、恢复代码或操作说明，同样受端到端加密保护。", "Store account purpose, security questions, recovery codes, or instructions — end-to-end encrypted."))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    DetailCard(title: L("自定义字段", "Custom Fields"), systemImage: "plus.rectangle.on.rectangle") {
                        VStack(alignment: .leading, spacing: 10) {
                            if customFields.isEmpty {
                                Text(L("按需添加额外字段，例如：恢复邮箱、安全问题、PIN 码、有效日期、服务器 IP 等。", "Add extra fields such as recovery email, PIN, expiry date, or server IP."))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach($customFields) { $field in
                                    HStack(spacing: 8) {
                                        TextField(L("字段名称", "Label"), text: $field.label)
                                            .textFieldStyle(.roundedBorder)
                                            .frame(width: 130)

                                        TextField(L("字段内容", "Value"), text: $field.value)
                                            .textFieldStyle(.roundedBorder)

                                        Picker("", selection: $field.type) {
                                            ForEach(CustomFieldType.allCases) { t in
                                                Text(t.localizedName).tag(t)
                                            }
                                        }
                                        .labelsHidden()
                                        .frame(width: 100)

                                        Button(role: .destructive) {
                                            customFields.removeAll { $0.id == field.id }
                                        } label: {
                                            Image(systemName: "minus.circle.fill")
                                                .foregroundStyle(.red.opacity(0.8))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }

                            Button {
                                customFields.append(CustomField(label: "", value: "", type: .text))
                            } label: {
                                Label(L("添加自定义字段", "Add Custom Field"), systemImage: "plus.circle")
                                    .font(.caption)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }

                    if let validationError {
                        Label(validationError, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                .padding(20)
            }

            Divider()

            HStack {
                Text(L("保存后将立即通过 AES-256-GCM 原子加密落盘", "Saved atomically to disk with AES-256-GCM encryption"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(L("取消", "Cancel")) {
                    onCancel()
                }
                .keyboardShortcut(.cancelAction)

                Button(existingItem == nil ? L("保存条目", "Save Item") : L("保存修改", "Save Changes")) {
                    save()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("s", modifiers: .command)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(width: 620, height: 690)
    }

    private func save() {
        let cleanedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedTitle.isEmpty else {
            validationError = L("请填写一个清晰易懂的名称", "Please enter a clear title")
            return
        }

        let urls = urlsText
            .split(whereSeparator: { $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let tags = tagsText
            .split(whereSeparator: { $0 == "," || $0 == "，" || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let cleanedFields = customFields.filter {
            !$0.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }

        var item = existingItem ?? VaultItem()
        item.title = cleanedTitle
        item.category = category
        item.username = username.trimmingCharacters(in: .whitespacesAndNewlines)
        item.password = password
        item.urls = urls
        item.totpSecret = totpSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        item.tags = Array(NSOrderedSet(array: tags)) as? [String] ?? tags
        item.notes = notes
        item.customFields = cleanedFields
        item.isFavorite = isFavorite
        item.accentHex = accentHex

        onSave(item)
    }
}

// MARK: - Inline Quick Generator Popover

private struct InlineQuickGeneratorPopover: View {
    @Binding var options: RandomPasswordOptions
    let onApply: (String) -> Void

    @State private var preview: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(L("快速密码生成器", "Quick Generator"), systemImage: "wand.and.stars")
                    .font(.headline)
                Spacer()
                Button {
                    regenerate()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            ColoredPasswordText(password: preview, fontSize: 14, weight: .semibold)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.secondary.opacity(0.08))
                )

            HStack {
                Text(L("长度：\(options.length) 位", "Length: \(options.length)"))
                    .font(.caption)
                Slider(
                    value: Binding(
                        get: { Double(options.length) },
                        set: { options.length = Int($0); regenerate() }
                    ),
                    in: 8...48,
                    step: 1
                )
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 6) {
                Toggle(L("大写 (A-Z)", "Uppercase (A-Z)"), isOn: $options.includeUppercase)
                Toggle(L("小写 (a-z)", "Lowercase (a-z)"), isOn: $options.includeLowercase)
                Toggle(L("数字 (0-9)", "Digits (0-9)"), isOn: $options.includeDigits)
                Toggle(L("特殊符号", "Symbols"), isOn: $options.includeSymbols)
            }
            .font(.caption)
            .onChange(of: options) { _, _ in regenerate() }

            Toggle(L("排除易混淆字符 (0/O/1/l/I)", "Exclude ambiguous (0/O/1/l/I)"), isOn: $options.excludeAmbiguous)
                .font(.caption)

            HStack {
                Button(L("切换易记短语", "Passphrase")) {
                    preview = PasswordGenerator.generatePassphrase()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Button(L("填入此密码", "Use Password")) {
                    onApply(preview)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(16)
        .frame(width: 350)
        .onAppear {
            if preview.isEmpty { regenerate() }
        }
    }

    private func regenerate() {
        preview = PasswordGenerator.generateRandom(options: options)
    }
}
