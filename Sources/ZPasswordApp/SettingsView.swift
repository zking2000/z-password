import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ZPasswordCore

struct SettingsView: View {
    @Bindable var store: VaultStore
    @Environment(\.dismiss) private var dismiss

    @State private var showChangePasswordSheet: Bool = false
    @State private var showExportCSVVerifySheet: Bool = false
    @State private var touchIDError: String?
    @State private var statusBanner: String?
    @State private var localBackups: [VaultBackupInfo] = []

    @State private var restoreCandidateURL: URL?
    @State private var restorePassword: String = ""
    @State private var showRestoreSheet: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("z-password 设置", systemImage: "gearshape.fill")
                    .font(.headline)
                Spacer()
                Button("完成") {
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
                        Label("安全与锁定", systemImage: "lock.shield")
                    }

                backupTab
                    .tabItem {
                        Label("备份与迁移", systemImage: "externaldrive.badge.checkmark")
                    }

                aboutTab
                    .tabItem {
                        Label("加密架构", systemImage: "cpu")
                    }
            }
            .padding(16)
        }
        .frame(width: 600, height: 520)
        .onAppear {
            localBackups = store.listLocalBackups()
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

    // MARK: - Security Tab

    private var securityTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                DetailCard(title: "自动锁定保护", systemImage: "timer") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("无操作自动锁定时间")
                            Spacer()
                            Picker("", selection: Binding(
                                get: { store.vault.settings.autoLockMinutes },
                                set: { val in
                                    var s = store.vault.settings
                                    s.autoLockMinutes = val
                                    store.updateSettings(s)
                                }
                            )) {
                                Text("1 分钟").tag(1)
                                Text("5 分钟（推荐）").tag(5)
                                Text("15 分钟").tag(15)
                                Text("30 分钟").tag(30)
                                Text("永不自动锁定").tag(0)
                            }
                            .labelsHidden()
                            .frame(width: 170)
                        }

                        Toggle("Mac 睡眠或锁屏时立即锁定密码库", isOn: Binding(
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
                                Text("剪贴板密码自动清空")
                                Text("复制密码或 TOTP 动态码后自动清除剪贴板，且已标记隐藏属性防第三方工具记录")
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
                                Text("15 秒").tag(15)
                                Text("30 秒（推荐）").tag(30)
                                Text("60 秒").tag(60)
                                Text("不自动清空").tag(0)
                            }
                            .labelsHidden()
                            .frame(width: 150)
                        }
                    }
                }

                DetailCard(title: "解锁方式与主密码", systemImage: "touchid") {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle(isOn: Binding(
                            get: { store.vault.settings.touchIDEnabled },
                            set: { newVal in
                                touchIDError = store.setTouchIDEnabled(newVal)
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("启用 \(BiometricKeychainService.biometryDisplayName) 快速解锁")
                                Text(BiometricKeychainService.isBiometricsAvailable
                                     ? "将加密密钥安全存储于本机系统钥匙串，仅本设备可用"
                                     : "当前 Mac 未检测到可用的生物识别硬件")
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
                                Text("更换主密码")
                                Text("重新派生 256 位密钥并原子重封装 VEK，无需重新录入任何条目")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("修改主密码…") {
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
                DetailCard(title: "加密备份与数据迁移", systemImage: "arrow.triangle.2.circlepath.circle") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 10) {
                            Button {
                                exportEncryptedVault()
                            } label: {
                                Label("导出加密备份 (.zpvault)", systemImage: "lock.doc.fill")
                            }
                            .buttonStyle(.borderedProminent)

                            Button {
                                importEncryptedVault()
                            } label: {
                                Label("从 .zpvault 恢复", systemImage: "arrow.counterclockwise")
                            }
                            .buttonStyle(.bordered)
                        }

                        Divider()

                        HStack(spacing: 10) {
                            Button {
                                importCSVFile()
                            } label: {
                                Label("导入 CSV (1Password/Chrome/Bitwarden)", systemImage: "square.and.arrow.down")
                            }
                            .buttonStyle(.bordered)

                            Button {
                                showExportCSVVerifySheet = true
                            } label: {
                                Label("导出明文 CSV…", systemImage: "square.and.arrow.up")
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

                DetailCard(title: "本地自动滚动加密备份（保留最近 \(store.vault.settings.maxRollingBackups) 份）", systemImage: "clock.arrow.2.circlepath") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("每次修改保存时，z-password 会自动在受保护目录保留历史加密快照，防止误操作导致数据丢失。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("在访达中打开") {
                                NSWorkspace.shared.activateFileViewerSelecting([store.storage.vaultFileURL])
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }

                        if localBackups.isEmpty {
                            Text("暂无历史滚动快照（编辑条目后将自动生成）。")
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
                                        Button("恢复") {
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

    // MARK: - Crypto & About Tab

    private var aboutTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 16) {
                    ZPasswordLogo(size: 56)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("z-password for macOS")
                            .font(.system(size: 18, weight: .bold))
                        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.1"
                        Text("版本 \(appVersion) · 原生 SwiftUI / CryptoKit 安全密码管理器")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.bottom, 4)

                DetailCard(title: "安全与加密规格", systemImage: "checkmark.shield.fill") {
                    VStack(alignment: .leading, spacing: 8) {
                        SpecRow(label: "数据加密算法", value: "AES-256-GCM（认证加密，每次保存生成全新 96-bit 随机 Nonce）")
                        Divider()
                        SpecRow(label: "主密钥派生 (KDF)", value: "PBKDF2-HMAC-SHA512 · 600,000 次迭代 · 256-bit 随机盐")
                        Divider()
                        SpecRow(label: "双层密钥封装", value: "KEK 封装独立 256-bit VEK + AAD 头部完整性认证防篡改")
                        Divider()
                        SpecRow(label: "磁盘持久化", value: "原子写盘 (F_FULLFSYNC + replaceItemAt) · 严格 POSIX 0600 权限")
                        Divider()
                        SpecRow(label: "内存与剪贴板", value: "锁定时 memset_s 擦除内存密钥 · 剪贴板防历史工具抓取并自动清空")
                        Divider()
                        SpecRow(label: "密码库路径", value: store.storage.vaultFileURL.path)
                    }
                }
            }
            .padding(4)
        }
    }

    // MARK: - Actions

    private func exportEncryptedVault() {
        let panel = NSSavePanel()
        panel.title = "导出 z-password 加密备份"
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd-HHmm"
        panel.nameFieldStringValue = "z-password-backup-\(df.string(from: Date())).zpvault"
        panel.allowedContentTypes = [UTType(filenameExtension: "zpvault") ?? .data]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try store.exportEncryptedBackup(to: url)
                statusBanner = "已成功导出加密备份到：\(url.lastPathComponent)"
            } catch {
                statusBanner = "导出失败：\(error.localizedDescription)"
            }
        }
    }

    private func importEncryptedVault() {
        let panel = NSOpenPanel()
        panel.title = "选择要恢复的 .zpvault 加密备份"
        panel.allowedContentTypes = [UTType(filenameExtension: "zpvault") ?? .data]
        if panel.runModal() == .OK, let url = panel.url {
            restoreCandidateURL = url
            restorePassword = ""
            showRestoreSheet = true
        }
    }

    private func importCSVFile() {
        let panel = NSOpenPanel()
        panel.title = "选择 CSV 密码导出文件（支持 1Password / Chrome / Bitwarden / 通用格式）"
        panel.allowedContentTypes = [.commaSeparatedText, .plainText]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let count = try store.importCSV(from: url)
                statusBanner = "已成功从 CSV 导入 \(count) 条密码条目并加密保存"
                localBackups = store.listLocalBackups()
            } catch {
                statusBanner = "CSV 导入失败：\(error.localizedDescription)"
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
                .frame(width: 110, alignment: .leading)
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
            Text("修改主密码")
                .font(.headline)

            SecureField("当前主密码", text: $currentPassword)
                .textFieldStyle(.roundedBorder)

            SecureField("新主密码（至少 8 位）", text: $newPassword)
                .textFieldStyle(.roundedBorder)

            if !newPassword.isEmpty {
                PasswordStrengthBar(report: strength, compact: true)
            }

            SecureField("确认新主密码", text: $confirmPassword)
                .textFieldStyle(.roundedBorder)

            if let errorMsg {
                Label(errorMsg, systemImage: "xmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button(isWorking ? "正在重加密…" : "确认修改") {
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
                Text("安全确认：导出明文 CSV")
                    .font(.headline)
            }

            Text("CSV 文件为未加密明文格式，仅建议用于临时迁移。请重新输入主密码以确认操作，导出完成后请务必及时删除明文文件。")
                .font(.caption)
                .foregroundStyle(.secondary)

            SecureField("输入当前主密码", text: $password)
                .textFieldStyle(.roundedBorder)
                .onSubmit { verifyAndExport() }

            if let errorMsg {
                Text(errorMsg)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button(isVerifying ? "验证中…" : "验证并导出") {
                    verifyAndExport()
                }
                .buttonStyle(.borderedProminent)
                .disabled(password.isEmpty || isVerifying)
            }
        }
        .padding(20)
        .frame(width: 400)
    }

    private func verifyAndExport() {
        isVerifying = true
        errorMsg = nil
        Task {
            let valid = await store.verifyCurrentMasterPassword(password)
            isVerifying = false
            guard valid else {
                errorMsg = "主密码验证失败"
                return
            }
            let panel = NSSavePanel()
            panel.title = "导出明文 CSV 文件"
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
