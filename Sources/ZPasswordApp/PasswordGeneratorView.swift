import SwiftUI
import ZPasswordCore

struct PasswordGeneratorView: View {
    @Bindable var store: VaultStore

    @State private var mode: PasswordGeneratorMode = .random
    @State private var randomOptions = RandomPasswordOptions(length: 20)
    @State private var passphraseOptions = PassphraseOptions(wordCount: 5, separator: "-", capitalizeWords: true, includeNumber: true)
    @State private var currentPassword: String = ""

    private var strengthReport: PasswordStrengthReport {
        PasswordGenerator.evaluateStrength(of: currentPassword)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Header
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("强密码生成器")
                            .font(.system(size: 24, weight: .bold))
                        Text("基于 macOS CSPRNG (SecRandomCopyBytes) 生成高熵复杂密码或易记短语")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("模式", selection: $mode) {
                        ForEach(PasswordGeneratorMode.allCases) { m in
                            Text(m.displayName).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 240)
                    .onChange(of: mode) { _, _ in
                        generate(recordHistory: false)
                    }
                }

                // Generated Password Hero Card
                DetailCard {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(alignment: .center, spacing: 12) {
                            ColoredPasswordText(password: currentPassword, fontSize: 22, weight: .semibold)
                                .lineLimit(3)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color.secondary.opacity(0.07))
                                )

                            Button {
                                generate(recordHistory: true)
                            } label: {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 16, weight: .semibold))
                                    .frame(width: 36, height: 36)
                            }
                            .buttonStyle(.bordered)
                            .help("重新生成")
                        }

                        PasswordStrengthBar(report: strengthReport)

                        HStack(spacing: 10) {
                            Button {
                                store.recordGeneratedPassword(currentPassword)
                                store.copySecret(currentPassword, label: "生成的密码")
                            } label: {
                                Label("复制密码", systemImage: "doc.on.doc.fill")
                                    .fontWeight(.medium)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)

                            Button {
                                store.recordGeneratedPassword(currentPassword)
                                store.openNewItemWithGeneratedPassword(currentPassword)
                            } label: {
                                Label("保存为新密码条目", systemImage: "plus.circle.fill")
                                    .fontWeight(.medium)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)

                            Spacer()

                            HStack(spacing: 10) {
                                LegendDot(color: .primary, label: "字母")
                                LegendDot(color: Color(hex: "#2563EB"), label: "数字")
                                LegendDot(color: Color(hex: "#E11D48"), label: "符号")
                            }
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }
                    }
                }

                // Configuration Controls
                if mode == .random {
                    randomOptionsCard
                } else {
                    passphraseOptionsCard
                }

                // Session Generation History
                if !store.generatorSessionHistory.isEmpty {
                    DetailCard(title: "本次会话生成历史（锁定后自动清除）", systemImage: "clock.arrow.circlepath") {
                        VStack(spacing: 8) {
                            ForEach(Array(store.generatorSessionHistory.enumerated()), id: \.offset) { idx, pwd in
                                if idx > 0 { Divider() }
                                HStack {
                                    ColoredPasswordText(password: pwd, fontSize: 13)
                                        .lineLimit(1)
                                    Spacer()
                                    Button {
                                        store.copySecret(pwd, label: "历史生成密码")
                                    } label: {
                                        Image(systemName: "doc.on.doc")
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)

                                    Button {
                                        store.openNewItemWithGeneratedPassword(pwd)
                                    } label: {
                                        Label("保存", systemImage: "plus")
                                            .font(.caption)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                            }
                        }
                    }
                }
            }
            .padding(24)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            if currentPassword.isEmpty {
                generate(recordHistory: false)
            }
        }
    }

    private var randomOptionsCard: some View {
        DetailCard(title: "随机强密码配置", systemImage: "slider.horizontal.3") {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("密码长度")
                            .font(.system(size: 13, weight: .medium))
                        Spacer()
                        Text("\(randomOptions.length) 位")
                            .font(.system(size: 14, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color.zpAccent)
                    }
                    Slider(
                        value: Binding(
                            get: { Double(randomOptions.length) },
                            set: { randomOptions.length = Int($0); generate(recordHistory: false) }
                        ),
                        in: 8...64,
                        step: 1
                    )
                    HStack {
                        ForEach([12, 16, 20, 24, 32], id: \.self) { preset in
                            Button("\(preset)位") {
                                randomOptions.length = preset
                                generate(recordHistory: false)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                        Spacer()
                    }
                }

                Divider()

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 12) {
                    Toggle("包含大写字母 (A-Z)", isOn: $randomOptions.includeUppercase)
                    Toggle("包含小写字母 (a-z)", isOn: $randomOptions.includeLowercase)
                    Toggle("包含数字 (0-9)", isOn: $randomOptions.includeDigits)
                    Toggle("包含特殊符号 (!@#$…)", isOn: $randomOptions.includeSymbols)
                }
                .onChange(of: randomOptions) { _, _ in
                    generate(recordHistory: false)
                }

                Toggle(isOn: $randomOptions.excludeAmbiguous) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("排除易混淆字符 (0, O, 1, l, I, |)")
                            .font(.system(size: 13))
                        Text("人工抄写或手机端输入时不易看错")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var passphraseOptionsCard: some View {
        DetailCard(title: "易记短语密码配置 (Diceware)", systemImage: "textformat.abc") {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("单词数量")
                            .font(.system(size: 13, weight: .medium))
                        Spacer()
                        Text("\(passphraseOptions.wordCount) 个单词")
                            .font(.system(size: 14, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color.zpAccent)
                    }
                    Slider(
                        value: Binding(
                            get: { Double(passphraseOptions.wordCount) },
                            set: { passphraseOptions.wordCount = Int($0); generate(recordHistory: false) }
                        ),
                        in: 3...10,
                        step: 1
                    )
                }

                HStack {
                    Text("分隔符")
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    Picker("分隔符", selection: $passphraseOptions.separator) {
                        Text("连字符 ( - )").tag("-")
                        Text("句点 ( . )").tag(".")
                        Text("下划线 ( _ )").tag("_")
                        Text("空格").tag(" ")
                    }
                    .labelsHidden()
                    .frame(width: 160)
                }

                Toggle("每个单词首字母大写", isOn: $passphraseOptions.capitalizeWords)
                Toggle("随机附加数字 (增强复杂度)", isOn: $passphraseOptions.includeNumber)
            }
            .onChange(of: passphraseOptions) { _, _ in
                generate(recordHistory: false)
            }
        }
    }

    private func generate(recordHistory: Bool) {
        if recordHistory && !currentPassword.isEmpty {
            store.recordGeneratedPassword(currentPassword)
        }
        switch mode {
        case .random:
            currentPassword = PasswordGenerator.generateRandom(options: randomOptions)
        case .passphrase:
            currentPassword = PasswordGenerator.generatePassphrase(options: passphraseOptions)
        }
    }
}

private struct LegendDot: View {
    let color: Color
    let label: String

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label)
        }
    }
}
