import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ZPasswordCore

struct SettingsView: View {
    @Bindable var store: VaultStore
    @Environment(\.dismiss) private var dismiss
    @State private var langManager = LanguageManager.shared

    @State private var showChangePasswordSheet: Bool = false
    @State private var showExportCSVVerifySheet: Bool = false
    @State private var touchIDError: String?
    @State private var statusBanner: String?
    @State private var localBackups: [VaultBackupInfo] = []

    @State private var restoreCandidateURL: URL?
    @State private var restorePassword: String = ""
    @State private var showRestoreSheet: Bool = false
    @State private var cliStatus: CLIInstallStatus = CLIInstaller.currentStatus()
    @State private var cliActionMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label(L("z-password 设置", "z-password Settings"), systemImage: "gearshape.fill")
                    .font(.headline)
                Spacer()
                Button(L("完成", "Done")) {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            Divider()

            TabView {
                securityTab
                    .tabItem {
                        Label(L("安全与通用", "Security & General"), systemImage: "lock.shield")
                    }

                backupTab
                    .tabItem {
                        Label(L("备份与迁移", "Backup & Transfer"), systemImage: "externaldrive.badge.checkmark")
                    }

                aboutTab
                    .tabItem {
                        Label(L("加密与 CLI", "Crypto & CLI"), systemImage: "cpu")
                    }
            }
            .padding(16)
        }
        .frame(width: 620, height: 560)
        .onAppear {
            localBackups = store.listLocalBackups()
            cliStatus = CLIInstaller.currentStatus()
        }
        .sheet(isPresented: $showChangePasswordSheet) {
            ChangeMasterPasswordSheet(store: store)
        }
        .sheet(isPresented: $showExportCSVVerifySheet) {
            VerifyPasswordForCSVExportSheet(store: store)
        }
        .sheet(isPresented: $showRestoreSheet) {
            RestoreBackupPasswordSheet(
                backupURL: restoreCandidateURL,
                password: $restorePassword,
                store: store,
                onDismiss: {
                    showRestoreSheet = false
                    localBackups = store.listLocalBackups()
                }
            )
        }
    }

    // MARK: - Security & General Tab

    private var securityTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                DetailCard(title: L("界面语言 / Language", "Language / 界面语言"), systemImage: "globe") {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("显示语言", "Display Language"))
                            Text(L("切换后立即生效，无需重启应用", "Takes effect immediately without restarting"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker("", selection: $langManager.language) {
                            ForEach(AppLanguage.allCases) { lang in
                                Text(lang.displayName).tag(lang)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 210)
                    }
                }

                DetailCard(title: L("自动锁定保护", "Auto-Lock Protection"), systemImage: "timer") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(L("无操作自动锁定时间", "Auto-lock after inactivity"))
                            Spacer()
                            Picker("", selection: Binding(
                                get: { store.vault.settings.autoLockMinutes },
                                set: { val in
                                    var s = store.vault.settings
                                    s.autoLockMinutes = val
                                    store.updateSettings(s)
                                }
                            )) {
                                Text(L("1 分钟", "1 minute")).tag(1)
                                Text(L("5 分钟（推荐）", "5 minutes (Recommended)")).tag(5)
                                Text(L("15 分钟", "15 minutes")).tag(15)
                                Text(L("30 分钟", "30 minutes")).tag(30)
                                Text(L("永不自动锁定", "Never")).tag(0)
                            }
                            .labelsHidden()
                            .frame(width: 195)
                        }

                        Toggle(L("Mac 睡眠或锁屏时立即锁定密码库", "Lock vault when Mac sleeps or screen locks"), isOn: Binding(
                            get: { store.vault.settings.lockOnSleep },
                            set: { val in
                                var s = store.vault.settings
                                s.lockOnSleep = val
                                store.updateSettings(s)
                            }
                        ))

                        Divider()

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L("剪贴板密码自动清空", "Auto-clear copied secrets"))
                                Text(L("复制密码或 TOTP 动态码后自动清除剪贴板，且已标记隐藏属性防第三方工具记录", "Auto-clears pasteboard after timeout and marks secrets concealed from clipboard history managers"))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Picker("", selection: Binding(
                                get: { store.vault.settings.clipboardClearSeconds },
                                set: { val in
                                    var s = store.vault.settings
                                    s.clipboardClearSeconds = val
                                    store.updateSettings(s)
                                }
                            )) {
                                Text(L("15 秒", "15 seconds")).tag(15)
                                Text(L("30 秒（推荐）", "30 seconds (Recommended)")).tag(30)
                                Text(L("60 秒", "60 seconds")).tag(60)
                                Text(L("不自动清空", "Never")).tag(0)
                            }
                            .labelsHidden()
                            .frame(width: 195)
                        }
                    }
                }

                DetailCard(title: L("解锁方式与主密码", "Unlock & Master Password"), systemImage: "touchid") {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle(isOn: Binding(
                            get: { store.vault.settings.touchIDEnabled },
                            set: { newVal in
                                touchIDError = store.setTouchIDEnabled(newVal)
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L("启用 \(BiometricKeychainService.biometryDisplayName) 快速解锁", "Enable \(BiometricKeychainService.biometryDisplayName) Unlock"))
                                Text(BiometricKeychainService.isBiometricsAvailable
                                     ? L("将加密密钥安全存储于本机系统钥匙串，仅本设备可用", "Stores vault key securely in the local macOS Keychain (this device only)")
                                     : L("当前 Mac 未检测到可用的生物识别硬件", "No compatible biometric hardware detected on this Mac"))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .disabled(!BiometricKeychainService.isBiometricsAvailable)

                        if let touchIDError {
                            Label(touchIDError, systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.red)
                        }

                        Divider()

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L("更换主密码", "Change Master Password"))
                                Text(L("重新派生 256 位密钥并原子重封装 VEK，无需重新录入任何条目", "Re-derives KEK and atomically re-wraps the 256-bit VEK"))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(L("修改主密码…", "Change…")) {
                                showChangePasswordSheet = true
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            }
            .padding(4)
        }
    }

    // MARK: - Backup & Migration Tab

    private var backupTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                DetailCard(title: L("加密备份与数据迁移", "Encrypted Backups & Migration"), systemImage: "arrow.triangle.2.circlepath.circle") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 10) {
                            Button {
                                exportEncryptedVault()
                            } label: {
                                Label(L("导出加密备份 (.zpvault)", "Export Backup (.zpvault)"), systemImage: "lock.doc.fill")
                            }
                            .buttonStyle(.borderedProminent)

                            Button {
                                importEncryptedVault()
                            } label: {
                                Label(L("从 .zpvault 恢复", "Restore .zpvault"), systemImage: "arrow.counterclockwise")
                            }
                            .buttonStyle(.bordered)
                        }

                        Divider()

                        HStack(spacing: 10) {
                            Button {
                                importCSVFile()
                            } label: {
                                Label(L("导入 CSV (1Password/Chrome/Bitwarden)", "Import CSV (1Password/Chrome/Bitwarden)"), systemImage: "square.and.arrow.down")
                            }
                            .buttonStyle(.bordered)

                            Button {
                                showExportCSVVerifySheet = true
                            } label: {
                                Label(L("导出明文 CSV…", "Export Plaintext CSV…"), systemImage: "square.and.arrow.up")
                            }
                            .buttonStyle(.bordered)
                        }

                        if let statusBanner {
                            Text(statusBanner)
                                .font(.caption)
                                .foregroundStyle(Color.zpAccent)
                        }
                    }
                }

                DetailCard(
                    title: L("本地自动滚动加密备份（保留最近 \(store.vault.settings.maxRollingBackups) 份）", "Automatic Rolling Encrypted Backups (last \(store.vault.settings.maxRollingBackups))"),
                    systemImage: "clock.arrow.2.circlepath"
                ) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(L("每次修改保存时，z-password 会自动在受保护目录保留历史加密快照，防止误操作导致数据丢失。", "Every save keeps a timestamped encrypted snapshot so you can roll back anytime."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button(L("在访达中打开", "Reveal in Finder")) {
                                NSWorkspace.shared.activateFileViewerSelecting([store.storage.vaultFileURL])
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }

                        if localBackups.isEmpty {
                            Text(L("暂无历史滚动快照（编辑条目后将自动生成）。", "No rolling snapshots yet (created automatically on edits)."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 6)
                        } else {
                            VStack(spacing: 6) {
                                ForEach(localBackups.prefix(6)) { backup in
                                    HStack {
                                        Image(systemName: "doc.badge.gearshape")
                                            .foregroundStyle(.secondary)
                                        Text(backup.id)
                                            .font(.system(size: 12, design: .monospaced))
                                        Spacer()
                                        Text(ByteCountFormatter.string(fromByteCount: backup.fileSizeBytes, countStyle: .file))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                        Button(L("恢复", "Restore")) {
                                            restoreCandidateURL = backup.url
                                            restorePassword = ""
                                            showRestoreSheet = true
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.mini)
                                    }
                                    .padding(.vertical, 2)
                                }
                            }
                        }
                    }
                }
            }
            .padding(4)
        }
    }

    // MARK: - Crypto & CLI Tab

    private var aboutTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 16) {
                    ZPasswordLogo(size: 56)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("z-password for macOS")
                            .font(.system(size: 18, weight: .bold))
                        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1.0"
                        Text(L("版本 \(appVersion) · 原生 SwiftUI / CryptoKit 安全密码管理器", "Version \(appVersion) · Native SwiftUI & CryptoKit Password Manager"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.bottom, 4)

                DetailCard(title: L("安全与加密规格", "Cryptographic Architecture"), systemImage: "checkmark.shield.fill") {
                    VStack(alignment: .leading, spacing: 8) {
                        SpecRow(label: L("数据加密算法", "Encryption"), value: L("AES-256-GCM（认证加密，每次保存生成全新 96-bit 随机 Nonce）", "AES-256-GCM authenticated encryption with fresh 96-bit random nonce per save"))
                        Divider()
                        SpecRow(label: L("主密钥派生 (KDF)", "Key Derivation"), value: L("PBKDF2-HMAC-SHA512 · 600,000 次迭代 · 256-bit 随机盐", "PBKDF2-HMAC-SHA512 · 600,000 iterations · 256-bit random salt"))
                        Divider()
                        SpecRow(label: L("双层密钥封装", "Key Hierarchy"), value: L("KEK 封装独立 256-bit VEK + AAD 头部完整性认证防篡改", "KEK wraps independent 256-bit VEK + AAD header authentication"))
                        Divider()
                        SpecRow(label: L("磁盘持久化", "Persistence"), value: L("原子写盘 (F_FULLFSYNC + replaceItemAt) · 严格 POSIX 0600 权限", "Atomic writes (F_FULLFSYNC + replaceItemAt) · strict POSIX 0600 permissions"))
                        Divider()
                        SpecRow(label: L("内存与剪贴板", "Memory & Clipboard"), value: L("锁定时 memset_s 擦除内存密钥 · 剪贴板防历史工具抓取并自动清空", "memset_s key zeroization on lock · concealed auto-clearing clipboard"))
                        Divider()
                        SpecRow(label: L("密码库路径", "Vault Path"), value: store.storage.vaultFileURL.path)
                    }
                }

                DetailCard(title: L("命令行自动化工具 (zp CLI)", "Command-Line Tool (zp CLI)"), systemImage: "terminal.fill") {
                    let cliPath = CLIInstaller.bundledCLIPath ?? "/Applications/z-password.app/Contents/MacOS/zp"
                    let installCmd = "sudo ln -sf \"\(cliPath)\" /usr/local/bin/zp"
                    VStack(alignment: .leading, spacing: 10) {
                        Text(L(
                            "z-password 已内置原生命令行工具 zp，与桌面端共享同一加密密码库和触控 ID 钥匙串，适合 Shell / Python / CI 自动化脚本安全读取密钥与注入环境变量。",
                            "z-password bundles the native `zp` CLI sharing your encrypted vault and Touch ID Keychain for secure Shell/Python automation and zero-disk secret injection."
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                        HStack(spacing: 10) {
                            switch cliStatus {
                            case .installed(let path):
                                Label(L("已安装到系统路径：\(path)", "Installed at: \(path)"), systemImage: "checkmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(Color.zpSuccess)
                            case .needsUpdate(let path):
                                Label(L("检测到旧路径软链接（\(path)），建议更新", "Outdated symlink at \(path) — update recommended"), systemImage: "exclamationmark.triangle.fill")
                                    .font(.caption)
                                    .foregroundStyle(Color.zpWarning)
                            case .notInstalled:
                                Label(L("尚未链接到系统 PATH", "Not linked in PATH yet"), systemImage: "terminal")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            case .bundleMissing:
                                Label(L("仅在打包后的 z-password.app 中提供自动安装", "Auto-install is available inside packaged z-password.app"), systemImage: "info.circle")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Button {
                                switch CLIInstaller.installInteractive() {
                                case .success(let path):
                                    cliStatus = CLIInstaller.currentStatus()
                                    cliActionMessage = L("已成功安装 zp 命令到 \(path)", "Installed zp command at \(path)")
                                    store.clipboard.showNotice(L("已安装 zp 命令到 \(path)", "Installed zp at \(path)"))
                                case .failure(let err):
                                    cliActionMessage = err.localizedDescription
                                }
                            } label: {
                                Label(
                                    cliStatus == .notInstalled ? L("一键安装 zp 命令", "Install zp CLI") : L("更新链接", "Update Link"),
                                    systemImage: "arrow.down.circle.fill"
                                )
                                .font(.caption)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(cliStatus == .bundleMissing)
                        }

                        if let cliActionMessage {
                            Text(cliActionMessage)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        HStack(spacing: 8) {
                            Text(installCmd)
                                .font(.system(size: 11, design: .monospaced))
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(Color.secondary.opacity(0.1))
                                )
                                .textSelection(.enabled)

                            Button {
                                store.copyPlain(installCmd, label: L("zp 手动安装命令", "zp Install Command"))
                            } label: {
                                Label(L("复制手动命令", "Copy Command"), systemImage: "doc.on.doc")
                                    .font(.caption)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
            }
            .padding(4)
        }
    }

    // MARK: - Actions

    private func exportEncryptedVault() {
        let panel = NSSavePanel()
        panel.title = L("导出 z-password 加密备份", "Export Encrypted z-password Backup")
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd-HHmm"
        panel.nameFieldStringValue = "z-password-backup-\(df.string(from: Date())).zpvault"
        panel.allowedContentTypes = [UTType(filenameExtension: "zpvault") ?? .data]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try store.exportEncryptedBackup(to: url)
                statusBanner = L("已成功导出加密备份到：\(url.lastPathComponent)", "Exported encrypted backup: \(url.lastPathComponent)")
            } catch {
                statusBanner = L("导出失败：\(error.localizedDescription)", "Export failed: \(error.localizedDescription)")
            }
        }
    }

    private func importEncryptedVault() {
        let panel = NSOpenPanel()
        panel.title = L("选择要恢复的 .zpvault 加密备份", "Select .zpvault Backup to Restore")
        panel.allowedContentTypes = [UTType(filenameExtension: "zpvault") ?? .data]
        if panel.runModal() == .OK, let url = panel.url {
            restoreCandidateURL = url
            restorePassword = ""
            showRestoreSheet = true
        }
    }

    private func importCSVFile() {
        let panel = NSOpenPanel()
        panel.title = L("选择 CSV 密码导出文件（支持 1Password / Chrome / Bitwarden / 通用格式）", "Select CSV Password File (1Password / Chrome / Bitwarden)")
        panel.allowedContentTypes = [.commaSeparatedText, .plainText]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let count = try store.importCSV(from: url)
                statusBanner = L("已成功从 CSV 导入 \(count) 条密码条目并加密保存", "Imported \(count) items from CSV")
                localBackups = store.listLocalBackups()
            } catch {
                statusBanner = L("CSV 导入失败：\(error.localizedDescription)", "CSV import failed: \(error.localizedDescription)")
            }
        }
    }
}

private struct SpecRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .top) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 120, alignment: .leading)
            Text(value)
                .font(.system(size: 12))
                .textSelection(.enabled)
            Spacer()
        }
    }
}

// MARK: - Change Master Password Sheet

private struct ChangeMasterPasswordSheet: View {
    @Bindable var store: VaultStore
    @Environment(\.dismiss) private var dismiss

    @State private var currentPassword: String = ""
    @State private var newPassword: String = ""
    @State private var confirmPassword: String = ""
    @State private var errorMsg: String?
    @State private var isWorking: Bool = false

    private var strength: PasswordStrengthReport {
        PasswordGenerator.evaluateStrength(of: newPassword)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("修改主密码", "Change Master Password"))
                .font(.headline)

            SecureField(L("当前主密码", "Current master password"), text: $currentPassword)
                .textFieldStyle(.roundedBorder)

            SecureField(L("新主密码（至少 8 位）", "New master password (min 8 chars)"), text: $newPassword)
                .textFieldStyle(.roundedBorder)

            if !newPassword.isEmpty {
                PasswordStrengthBar(report: strength, compact: true)
            }

            SecureField(L("确认新主密码", "Confirm new master password"), text: $confirmPassword)
                .textFieldStyle(.roundedBorder)

            if let errorMsg {
                Label(errorMsg, systemImage: "xmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button(L("取消", "Cancel")) { dismiss() }
                Button(isWorking ? L("正在重加密…", "Re-encrypting…") : L("确认修改", "Update Password")) {
                    submit()
                }
                .buttonStyle(.borderedProminent)
                .disabled(currentPassword.isEmpty || newPassword.count < 8 || newPassword != confirmPassword || isWorking)
            }
        }
        .padding(20)
        .frame(width: 400)
    }

    private func submit() {
        isWorking = true
        errorMsg = nil
        Task {
            if let err = await store.changeMasterPassword(currentPassword: currentPassword, newPassword: newPassword) {
                errorMsg = err
            } else {
                dismiss()
            }
            isWorking = false
        }
    }
}

// MARK: - Verify Master Password before Plaintext CSV Export

private struct VerifyPasswordForCSVExportSheet: View {
    @Bindable var store: VaultStore
    @Environment(\.dismiss) private var dismiss

    @State private var password: String = ""
    @State private var errorMsg: String?
    @State private var isVerifying: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Color.zpWarning)
                Text(L("安全确认：导出明文 CSV", "Confirm Plaintext CSV Export"))
                    .font(.headline)
            }

            Text(L(
                "CSV 文件为未加密明文格式，仅建议用于临时迁移。请重新输入主密码以确认操作，导出完成后请务必及时删除明文文件。",
                "CSV exports are unencrypted plaintext. Re-enter your master password to confirm, and delete the file promptly after migration."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)

            SecureField(L("输入当前主密码", "Current master password"), text: $password)
                .textFieldStyle(.roundedBorder)
                .onSubmit { verifyAndExport() }

            if let errorMsg {
                Text(errorMsg)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button(L("取消", "Cancel")) { dismiss() }
                Button(isVerifying ? L("验证中…", "Verifying…") : L("验证并导出", "Verify & Export")) {
                    verifyAndExport()
                }
                .buttonStyle(.borderedProminent)
                .disabled(password.isEmpty || isVerifying)
            }
        }
        .padding(20)
        .frame(width: 410)
    }

    private func verifyAndExport() {
        isVerifying = true
        errorMsg = nil
        Task {
            let valid = await store.verifyCurrentMasterPassword(password)
            isVerifying = false
            guard valid else {
                errorMsg = L("主密码验证失败", "Master password verification failed")
                return
            }
            let panel = NSSavePanel()
            panel.title = L("导出明文 CSV 文件", "Export Plaintext CSV")
            panel.nameFieldStringValue = "z-password-export.csv"
            panel.allowedContentTypes = [.commaSeparatedText]
            if panel.runModal() == .OK, let url = panel.url {
                do {
                    try store.exportCSV(to: url)
                    dismiss()
                } catch {
                    errorMsg = error.localizedDescription
                }
            }
        }
    }
}
