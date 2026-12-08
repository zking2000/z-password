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
            // Top Header Bar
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
                    Text(existingItem == nil ? "新建密码条目" : "编辑密码条目")
                        .font(.headline)
                }
                Spacer()
                Toggle(isOn: $isFavorite) {
                    Label("收藏", systemImage: isFavorite ? "star.fill" : "star")
                        .foregroundStyle(isFavorite ? .yellow : .secondary)
                }
                .toggleStyle(.button)
                .controlSize(.small)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            // Main Form Content
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Section 1: Clear Name, Category & Color
                    DetailCard(title: "基本信息与标识", systemImage: "tag.fill") {
                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text("清晰易懂的名称 *")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                TextField("例如：GitHub 开发者账号 / 招商银行信用卡 / AWS 生产密钥", text: $title)
                                    .textFieldStyle(.roundedBorder)
                            }

                            HStack(spacing: 14) {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text("分类")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Picker("分类", selection: $category) {
                                        ForEach(ItemCategory.allCases) { cat in
                                            Label(cat.displayName, systemImage: cat.sfSymbol).tag(cat)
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
                                    Text("标识颜色")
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
                                Text("标签（逗号分隔，方便快速归类筛选）")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                TextField("例如：工作, 金融, 服务器", text: $tagsText)
                                    .textFieldStyle(.roundedBorder)
                            }
                        }
                    }

                    // Section 2: Credentials & Quick Password Generator
                    DetailCard(title: "账号与密码", systemImage: "key.fill") {
                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(category == .card ? "持卡人 / 卡号" : "用户名 / 邮箱 / 账号")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                TextField("输入登录用户名、邮箱或手机号", text: $username)
                                    .textFieldStyle(.roundedBorder)
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(category == .apiKey ? "密钥 / Token" : "密码（支持手工输入或一键随机生成）")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Button {
                                        password = PasswordGenerator.generateRandom(options: genOptions)
                                        showPassword = true
                                    } label: {
                                        Label("一键随机生成", systemImage: "sparkles")
                                            .font(.caption)
                                    }
                                    .buttonStyle(.link)

                                    Button {
                                        showQuickGenerator.toggle()
                                    } label: {
                                        Label("高级生成选项", systemImage: "slider.horizontal.3")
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
                                            TextField("输入或生成复杂密码", text: $password)
                                                .font(.system(size: 13, design: .monospaced))
                                        } else {
                                            SecureField("输入或生成复杂密码", text: $password)
                                        }
                                    }
                                    .textFieldStyle(.roundedBorder)

                                    Button {
                                        showPassword.toggle()
                                    } label: {
                                        Image(systemName: showPassword ? "eye.slash" : "eye")
                                    }
                                    .buttonStyle(.bordered)
                                    .help(showPassword ? "隐藏" : "显示")
                                }

                                if !password.isEmpty {
                                    PasswordStrengthBar(report: strengthReport, compact: false)
                                        .padding(.top, 2)
                                }
                            }

                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text("两步验证 TOTP 密钥（可选）")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    if !totpSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                        if let preview = TOTPGenerator.generate(input: totpSecret) {
                                            Label("预览：\(preview.formattedCode)", systemImage: "checkmark.circle.fill")
                                                .font(.caption2)
                                                .foregroundStyle(Color.zpSuccess)
                                        } else {
                                            Label("格式无效", systemImage: "exclamationmark.triangle.fill")
                                                .font(.caption2)
                                                .foregroundStyle(.orange)
                                        }
                                    }
                                }
                                TextField("粘贴 Base32 密钥（如 JBSWY3DPEHPK3PXP）或 otpauth:// 链接", text: $totpSecret)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 12.5, design: .monospaced))
                            }
                        }
                    }

                    // Section 3: URLs & Detailed Notes
                    DetailCard(title: "网址与详细描述", systemImage: "doc.text.fill") {
                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text("网站地址（每行一个 URL）")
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
                                Text("详细描述与安全备注")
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
                                Text("可记录账号用途、密保问题、绑定手机、恢复代码或操作说明，同样受端到端加密保护。")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    // Section 4: Custom Fields
                    DetailCard(title: "自定义字段", systemImage: "plus.rectangle.on.rectangle") {
                        VStack(alignment: .leading, spacing: 10) {
                            if customFields.isEmpty {
                                Text("按需添加额外字段，例如：恢复邮箱、安全问题、PIN 码、有效日期、服务器 IP 等。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach($customFields) { $field in
                                    HStack(spacing: 8) {
                                        TextField("字段名称", text: $field.label)
                                            .textFieldStyle(.roundedBorder)
                                            .frame(width: 130)

                                        TextField("字段内容", text: $field.value)
                                            .textFieldStyle(.roundedBorder)

                                        Picker("", selection: $field.type) {
                                            ForEach(CustomFieldType.allCases) { t in
                                                Text(t.displayName).tag(t)
                                            }
                                        }
                                        .labelsHidden()
                                        .frame(width: 90)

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
                                Label("添加自定义字段", systemImage: "plus.circle")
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

            // Footer Action Bar
            HStack {
                Text("保存后将立即通过 AES-256-GCM 原子加密落盘")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("取消") {
                    onCancel()
                }
                .keyboardShortcut(.cancelAction)

                Button(existingItem == nil ? "保存条目" : "保存修改") {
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
            validationError = "请填写一个清晰易懂的名称"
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
                Label("快速密码生成器", systemImage: "wand.and.stars")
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
                Text("长度：\(options.length) 位")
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
                Toggle("大写 (A-Z)", isOn: $options.includeUppercase)
                Toggle("小写 (a-z)", isOn: $options.includeLowercase)
                Toggle("数字 (0-9)", isOn: $options.includeDigits)
                Toggle("特殊符号", isOn: $options.includeSymbols)
            }
            .font(.caption)
            .onChange(of: options) { _, _ in regenerate() }

            Toggle("排除易混淆字符 (0/O/1/l/I)", isOn: $options.excludeAmbiguous)
                .font(.caption)

            HStack {
                Button("切换易记短语") {
                    preview = PasswordGenerator.generatePassphrase()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Button("填入此密码") {
                    onApply(preview)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(16)
        .frame(width: 340)
        .onAppear {
            if preview.isEmpty { regenerate() }
        }
    }

    private func regenerate() {
        preview = PasswordGenerator.generateRandom(options: options)
    }
}
