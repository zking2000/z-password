import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ZPasswordCore

// MARK: - Ambient Backdrop

private struct LockBackdropView: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(hex: "#0B1120"), Color(hex: "#0F172A"), Color(hex: "#111827")]
                    : [Color(hex: "#F1F5F9"), Color(hex: "#EFF6FF"), Color(hex: "#F8FAFC")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            Circle()
                .fill(Color(hex: "#2563EB").opacity(colorScheme == .dark ? 0.16 : 0.10))
                .frame(width: 520, height: 520)
                .blur(radius: 90)
                .offset(x: -240, y: -160)

            Circle()
                .fill(Color(hex: "#06B6D4").opacity(colorScheme == .dark ? 0.12 : 0.08))
                .frame(width: 460, height: 460)
                .blur(radius: 90)
                .offset(x: 240, y: 180)
        }
    }
}

// MARK: - First-Run Onboarding Setup View

struct VaultSetupView: View {
    @Bindable var store: VaultStore

    @State private var vaultName: String = "我的密码库"
    @State private var masterPassword: String = ""
    @State private var confirmPassword: String = ""
    @State private var showPassword: Bool = false
    @State private var includeSamples: Bool = true
    @State private var localError: String?
    @State private var isImportingBackup: Bool = false
    @State private var restoreBackupURL: URL?
    @State private var restorePassword: String = ""

    private var strengthReport: PasswordStrengthReport {
        PasswordGenerator.evaluateStrength(of: masterPassword)
    }

    private var canCreate: Bool {
        masterPassword.count >= 8 && masterPassword == confirmPassword && !store.isBusy
    }

    var body: some View {
        ZStack {
            LockBackdropView()

            ScrollView {
                VStack(spacing: 22) {
                    VStack(spacing: 12) {
                        ZPasswordLogo(size: 72)
                        Text("欢迎使用 z-password")
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                        Text("创建你的零知识加密密码库。所有密码仅在本地使用 AES-256-GCM 加密存储。")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 420)
                    }

                    VStack(alignment: .leading, spacing: 16) {
                        // Vault Name
                        VStack(alignment: .leading, spacing: 6) {
                            Text("密码库名称")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.secondary)
                            TextField("例如：个人密码库 / 工作密码库", text: $vaultName)
                                .textFieldStyle(.roundedBorder)
                                .controlSize(.large)
                        }

                        // Master Password
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("设置主密码")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button {
                                    masterPassword = PasswordGenerator.generatePassphrase(
                                        options: PassphraseOptions(wordCount: 4, separator: "-", capitalizeWords: true, includeNumber: true)
                                    )
                                    confirmPassword = masterPassword
                                    showPassword = true
                                } label: {
                                    Label("生成易记强短语", systemImage: "wand.and.stars")
                                        .font(.caption)
                                }
                                .buttonStyle(.link)
                            }

                            HStack(spacing: 6) {
                                Group {
                                    if showPassword {
                                        TextField("至少 8 位，建议使用强短语或复杂密码", text: $masterPassword)
                                    } else {
                                        SecureField("至少 8 位，建议使用强短语或复杂密码", text: $masterPassword)
                                    }
                                }
                                .textFieldStyle(.roundedBorder)
                                .controlSize(.large)

                                Button {
                                    showPassword.toggle()
                                } label: {
                                    Image(systemName: showPassword ? "eye.slash" : "eye")
                                        .frame(width: 24)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.large)
                                .help(showPassword ? "隐藏密码" : "显示密码")
                            }

                            if !masterPassword.isEmpty {
                                PasswordStrengthBar(report: strengthReport)
                                    .padding(.top, 2)
                            }
                        }

                        // Confirm Password
                        VStack(alignment: .leading, spacing: 6) {
                            Text("确认主密码")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Group {
                                if showPassword {
                                    TextField("再次输入主密码", text: $confirmPassword)
                                } else {
                                    SecureField("再次输入主密码", text: $confirmPassword)
                                }
                            }
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.large)
                            .onSubmit {
                                if canCreate { submitCreate() }
                            }

                            if !confirmPassword.isEmpty && confirmPassword != masterPassword {
                                Label("两次输入的主密码不一致", systemImage: "exclamationmark.triangle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }
                        }

                        // Starter items toggle
                        Toggle(isOn: $includeSamples) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("创建 3 条示例条目（推荐）")
                                    .font(.system(size: 13, weight: .medium))
                                Text("帮助你快速体验网站登录、API 密钥、两步验证与安全笔记功能，随时可删除")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .toggleStyle(.checkbox)

                        // Important Zero-Knowledge reminder
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "exclamationmark.shield.fill")
                                .foregroundStyle(Color.zpWarning)
                                .font(.system(size: 16))
                            Text("重要提示：z-password 采用纯本地零知识加密，不会向任何服务器上传主密码。请务必牢记你的主密码，一旦遗忘将无法找回。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.zpWarning.opacity(0.08))
                        )

                        if let err = localError ?? store.lastError {
                            Label(err, systemImage: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.red)
                        }

                        Button {
                            submitCreate()
                        } label: {
                            HStack {
                                if store.isBusy {
                                    ProgressView()
                                        .controlSize(.small)
                                }
                                Text(store.isBusy ? "正在初始化 AES-256-GCM 密码库…" : "创建加密密码库")
                                    .fontWeight(.semibold)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(!canCreate)

                        HStack {
                            Spacer()
                            Button("已有备份？从 .zpvault 文件恢复") {
                                pickBackupToRestore()
                            }
                            .buttonStyle(.link)
                            .font(.caption)
                            Spacer()
                        }
                    }
                    .padding(24)
                    .frame(width: 470)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(.regularMaterial)
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
                            )
                            .shadow(color: .black.opacity(0.12), radius: 24, x: 0, y: 12)
                    )
                }
                .padding(.vertical, 36)
                .frame(maxWidth: .infinity)
            }
        }
        .sheet(isPresented: $isImportingBackup) {
            RestoreBackupPasswordSheet(
                backupURL: restoreBackupURL,
                password: $restorePassword,
                store: store,
                onDismiss: { isImportingBackup = false }
            )
        }
    }

    private func submitCreate() {
        guard masterPassword.count >= 8 else {
            localError = "为了你的资产安全，主密码长度至少需要 8 位"
            return
        }
        guard masterPassword == confirmPassword else {
            localError = "两次输入的主密码不一致"
            return
        }
        localError = nil
        Task {
            await store.createNewVault(
                vaultName: vaultName,
                masterPassword: masterPassword,
                includeSampleItems: includeSamples
            )
        }
    }

    private func pickBackupToRestore() {
        let panel = NSOpenPanel()
        panel.title = "选择 z-password 加密备份文件 (.zpvault)"
        panel.allowedContentTypes = [UTType(filenameExtension: "zpvault") ?? .data]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            restoreBackupURL = url
            restorePassword = ""
            isImportingBackup = true
        }
    }
}

// MARK: - Vault Lock Screen View

struct VaultLockView: View {
    @Bindable var store: VaultStore

    @State private var masterPassword: String = ""
    @State private var showPassword: Bool = false
    @State private var shakeAttempts: CGFloat = 0
    @State private var isRestoringBackup: Bool = false
    @State private var restoreURL: URL?
    @State private var restorePassword: String = ""
    @FocusState private var isPasswordFocused: Bool

    var body: some View {
        ZStack {
            LockBackdropView()

            VStack(spacing: 22) {
                VStack(spacing: 12) {
                    ZPasswordLogo(size: 76)
                    Text("z-password")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                    Text("密码库已锁定 · 本地 AES-256-GCM 加密保护中")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }

                VStack(spacing: 16) {
                    HStack(spacing: 8) {
                        Group {
                            if showPassword {
                                TextField("输入主密码解锁", text: $masterPassword)
                            } else {
                                SecureField("输入主密码解锁", text: $masterPassword)
                            }
                        }
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.large)
                        .focused($isPasswordFocused)
                        .onSubmit {
                            attemptUnlock()
                        }

                        Button {
                            showPassword.toggle()
                        } label: {
                            Image(systemName: showPassword ? "eye.slash" : "eye")
                                .frame(width: 22)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                    }

                    if let error = store.lastError {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                            Text(error)
                        }
                        .font(.caption)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Button {
                        attemptUnlock()
                    } label: {
                        HStack(spacing: 8) {
                            if store.isBusy {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "lock.open.fill")
                            }
                            Text(store.isBusy ? "正在验证密钥…" : "解锁密码库")
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(masterPassword.isEmpty || store.isBusy)

                    if store.canUseTouchIDToUnlock {
                        Divider()
                            .padding(.vertical, 2)

                        Button {
                            Task {
                                _ = await store.unlockWithTouchID()
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "touchid")
                                    .font(.system(size: 16))
                                Text("使用 \(BiometricKeychainService.biometryDisplayName) 解锁")
                                    .fontWeight(.medium)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .disabled(store.isBusy)
                    }
                }
                .padding(24)
                .frame(width: 400)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(.regularMaterial)
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.12), radius: 24, x: 0, y: 12)
                )
                .modifier(ShakeEffect(animatableData: shakeAttempts))

                HStack(spacing: 16) {
                    Label("PBKDF2-HMAC-SHA512 (600,000次)", systemImage: "cpu")
                    Text("·")
                    Button("从备份文件恢复") {
                        pickBackup()
                    }
                    .buttonStyle(.link)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(32)
        }
        .onAppear {
            isPasswordFocused = true
        }
        .sheet(isPresented: $isRestoringBackup) {
            RestoreBackupPasswordSheet(
                backupURL: restoreURL,
                password: $restorePassword,
                store: store,
                onDismiss: { isRestoringBackup = false }
            )
        }
    }

    private func attemptUnlock() {
        guard !masterPassword.isEmpty && !store.isBusy else { return }
        let candidate = masterPassword
        Task {
            let ok = await store.unlock(masterPassword: candidate)
            if ok {
                masterPassword = ""
            } else {
                withAnimation(.default) {
                    shakeAttempts += 1
                }
            }
        }
    }

    private func pickBackup() {
        let panel = NSOpenPanel()
        panel.title = "选择要恢复的加密备份 (.zpvault)"
        panel.allowedContentTypes = [UTType(filenameExtension: "zpvault") ?? .data]
        if panel.runModal() == .OK, let url = panel.url {
            restoreURL = url
            restorePassword = ""
            isRestoringBackup = true
        }
    }
}

// MARK: - Restore Backup Sheet

struct RestoreBackupPasswordSheet: View {
    let backupURL: URL?
    @Binding var password: String
    @Bindable var store: VaultStore
    let onDismiss: () -> Void

    @State private var errorMsg: String?
    @State private var isRestoring: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.counterclockwise.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Color.zpAccent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("从加密备份恢复密码库")
                        .font(.headline)
                    if let name = backupURL?.lastPathComponent {
                        Text(name)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Text("请输入创建该备份时所使用的主密码。验证通过后，当前密码库将被安全替换（原文件会自动保留一份滚动备份）。")
                .font(.caption)
                .foregroundStyle(.secondary)

            SecureField("输入该备份的主密码", text: $password)
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .onSubmit { performRestore() }

            if let errorMsg {
                Label(errorMsg, systemImage: "xmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("取消") { onDismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("验证并恢复") { performRestore() }
                    .buttonStyle(.borderedProminent)
                    .disabled(password.isEmpty || isRestoring)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 400)
    }

    private func performRestore() {
        guard let url = backupURL else { return }
        isRestoring = true
        errorMsg = nil
        Task {
            if let err = await store.restoreEncryptedBackup(from: url, masterPassword: password) {
                errorMsg = err
            } else {
                onDismiss()
            }
            isRestoring = false
        }
    }
}

// MARK: - Shake Animation

private struct ShakeEffect: GeometryEffect {
    var amount: CGFloat = 8
    var shakesPerUnit = 3
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(
            CGAffineTransform(translationX: amount * sin(animatableData * .pi * CGFloat(shakesPerUnit)), y: 0)
        )
    }
}
