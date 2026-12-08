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
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("强密码生成器", "Password Generator"))
                            .font(.system(size: 24, weight: .bold))
                        Text(L("基于 macOS CSPRNG (SecRandomCopyBytes) 生成高熵复杂密码或易记短语", "Powered by macOS CSPRNG (SecRandomCopyBytes) for high-entropy passwords & passphrases"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker(L("模式", "Mode"), selection: $mode) {
                        ForEach(PasswordGeneratorMode.allCases) { m in
                            Text(m.localizedName).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 260)
                    .onChange(of: mode) { _, _ in
                        generate(recordHistory: false)
                    }
                }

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
                            .help(L("重新生成", "Regenerate"))
                        }

                        PasswordStrengthBar(report: strengthReport)

                        HStack(spacing: 10) {
                            Button {
                                store.recordGeneratedPassword(currentPassword)
                                store.copySecret(currentPassword, label: L("生成的密码", "Generated Password"))
                            } label: {
                                Label(L("复制密码", "Copy Password"), systemImage: "doc.on.doc.fill")
                                    .fontWeight(.medium)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)

                            Button {
                                store.recordGeneratedPassword(currentPassword)
                                store.openNewItemWithGeneratedPassword(currentPassword)
                            } label: {
                                Label(L("保存为新密码条目", "Save as New Item"), systemImage: "plus.circle.fill")
                                    .fontWeight(.medium)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)

                            Spacer()

                            HStack(spacing: 10) {
                                LegendDot(color: .primary, label: L("字母", "Letters"))
                                LegendDot(color: Color(hex: "#2563EB"), label: L("数字", "Digits"))
                                LegendDot(color: Color(hex: "#E11D48"), label: L("符号", "Symbols"))
                            }
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }
                    }
                }

                if mode == .random {
                    randomOptionsCard
                } else {
                    passphraseOptionsCard
                }

                if !store.generatorSessionHistory.isEmpty {
                    DetailCard(title: L("本次会话生成历史（锁定后自动清除）", "Session History (cleared on lock)"), systemImage: "clock.arrow.circlepath") {
                        VStack(spacing: 8) {
                            ForEach(Array(store.generatorSessionHistory.enumerated()), id: \.offset) { idx, pwd in
                                if idx > 0 { Divider() }
                                HStack {
                                    ColoredPasswordText(password: pwd, fontSize: 13)
                                        .lineLimit(1)
                                    Spacer()
                                    Button {
                                        store.copySecret(pwd, label: L("历史生成密码", "Password"))
                                    } label: {
                                        Image(systemName: "doc.on.doc")
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)

                                    Button {
                                        store.openNewItemWithGeneratedPassword(pwd)
                                    } label: {
                                        Label(L("保存", "Save"), systemImage: "plus")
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
        DetailCard(title: L("随机强密码配置", "Random Password Options"), systemImage: "slider.horizontal.3") {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(L("密码长度", "Length"))
                            .font(.system(size: 13, weight: .medium))
                        Spacer()
                        Text(L("\(randomOptions.length) 位", "\(randomOptions.length) chars"))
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
                            Button(L("\(preset)位", "\(preset)")) {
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
                    Toggle(L("包含大写字母 (A-Z)", "Uppercase (A-Z)"), isOn: $randomOptions.includeUppercase)
                    Toggle(L("包含小写字母 (a-z)", "Lowercase (a-z)"), isOn: $randomOptions.includeLowercase)
                    Toggle(L("包含数字 (0-9)", "Digits (0-9)"), isOn: $randomOptions.includeDigits)
                    Toggle(L("包含特殊符号 (!@#$…)", "Symbols (!@#$…)"), isOn: $randomOptions.includeSymbols)
                }
                .onChange(of: randomOptions) { _, _ in
                    generate(recordHistory: false)
                }

                Toggle(isOn: $randomOptions.excludeAmbiguous) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("排除易混淆字符 (0, O, 1, l, I, |)", "Exclude ambiguous characters (0, O, 1, l, I, |)"))
                            .font(.system(size: 13))
                        Text(L("人工抄写或手机端输入时不易看错", "Prevents misreading when typing manually"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var passphraseOptionsCard: some View {
        DetailCard(title: L("易记短语密码配置 (Diceware)", "Memorable Passphrase Options (Diceware)"), systemImage: "textformat.abc") {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(L("单词数量", "Word Count"))
                            .font(.system(size: 13, weight: .medium))
                        Spacer()
                        Text(L("\(passphraseOptions.wordCount) 个单词", "\(passphraseOptions.wordCount) words"))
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
                    Text(L("分隔符", "Separator"))
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    Picker(L("分隔符", "Separator"), selection: $passphraseOptions.separator) {
                        Text(L("连字符 ( - )", "Hyphen ( - )")).tag("-")
                        Text(L("句点 ( . )", "Period ( . )")).tag(".")
                        Text(L("下划线 ( _ )", "Underscore ( _ )")).tag("_")
                        Text(L("空格", "Space")).tag(" ")
                    }
                    .labelsHidden()
                    .frame(width: 160)
                }

                Toggle(L("每个单词首字母大写", "Capitalize each word"), isOn: $passphraseOptions.capitalizeWords)
                Toggle(L("随机附加数字 (增强复杂度)", "Include a random number"), isOn: $passphraseOptions.includeNumber)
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
