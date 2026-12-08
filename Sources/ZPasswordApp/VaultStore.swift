import AppKit
import Foundation
import SwiftUI
import ZPasswordCore

// MARK: - Sidebar Navigation

enum SidebarSelection: Hashable {
    case allItems
    case favorites
    case watchtower
    case generator
    case category(ItemCategory)
    case tag(String)
    case trash
}

enum VaultState: Equatable {
    case needsSetup
    case locked
    case unlocked
}

// MARK: - Main Vault Store

@MainActor
@Observable
final class VaultStore {
    let storage: VaultStorage
    let clipboard = ClipboardGuard()
    private let autoLockMonitor = AutoLockMonitor()

    private(set) var state: VaultState
    private(set) var vault: VaultData = VaultData()
    private var keySession: VaultKeySession?

    var sidebarSelection: SidebarSelection = .allItems
    var selectedItemID: UUID?
    var searchQuery: String = ""
    var sortOrder: ItemSortOrder = .updatedDescending

    var isBusy: Bool = false
    var lastError: String?

    // Sheet presentation state
    var isPresentingNewItemSheet: Bool = false
    var editingItem: VaultItem?
    var prefilledPasswordForNewItem: String = ""
    var isPresentingSettings: Bool = false
    var generatorSessionHistory: [String] = []

    init(storage: VaultStorage = VaultStorage()) {
        self.storage = storage
        self.state = storage.vaultExists ? .locked : .needsSetup
    }

    // MARK: - Computed Views & Metrics

    var canUseTouchIDToUnlock: Bool {
        state == .locked && BiometricKeychainService.isBiometricsAvailable && BiometricKeychainService.hasStoredVEK
    }

    var activeItems: [VaultItem] {
        vault.activeItems
    }

    var trashedItems: [VaultItem] {
        vault.trashedItems
    }

    var allTags: [String] {
        vault.allTags
    }

    var auditReport: SecurityAuditReport {
        SecurityAuditor.audit(items: vault.items)
    }

    var filteredItems: [VaultItem] {
        let base: [VaultItem]
        switch sidebarSelection {
        case .allItems, .watchtower, .generator:
            base = activeItems
        case .favorites:
            base = activeItems.filter { $0.isFavorite }
        case .category(let category):
            base = activeItems.filter { $0.category == category }
        case .tag(let tag):
            base = activeItems.filter { $0.tags.contains(tag) }
        case .trash:
            base = trashedItems
        }

        let searched = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? base
            : base.filter { $0.matches(query: searchQuery) }

        return sortOrder.sort(searched)
    }

    var selectedItem: VaultItem? {
        guard let id = selectedItemID else { return nil }
        return vault.items.first(where: { $0.id == id })
    }

    func count(for category: ItemCategory) -> Int {
        activeItems.filter { $0.category == category }.count
    }

    func count(forTag tag: String) -> Int {
        activeItems.filter { $0.tags.contains(tag) }.count
    }

    // MARK: - Vault Lifecycle (Setup, Unlock, Lock)

    func createNewVault(vaultName: String, masterPassword: String, includeSampleItems: Bool) async {
        isBusy = true
        lastError = nil
        let cleanName = vaultName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? L("我的密码库", "My Vault")
            : vaultName.trimmingCharacters(in: .whitespacesAndNewlines)

        var newVault = VaultData(vaultName: cleanName)
        if includeSampleItems {
            newVault.items = Self.makeStarterItems()
        }

        let storageRef = storage
        let vaultSnapshot = newVault
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                let (envelope, session) = try CryptoEngine.createVaultEnvelope(
                    vault: vaultSnapshot,
                    masterPassword: masterPassword
                )
                try storageRef.saveEnvelope(envelope, createRollingBackup: false)
                return session
            }.value

            self.vault = newVault
            self.keySession = result
            self.state = .unlocked
            self.selectedItemID = newVault.items.first?.id
            self.startAutoLock()
            self.clipboard.showNotice(L("已创建加密密码库（AES-256-GCM）", "Encrypted vault created (AES-256-GCM)"))
        } catch {
            self.lastError = error.localizedDescription
        }
        isBusy = false
    }

    func unlock(masterPassword: String) async -> Bool {
        isBusy = true
        lastError = nil
        let storageRef = storage

        do {
            let (decrypted, session) = try await Task.detached(priority: .userInitiated) {
                let envelope = try storageRef.loadEnvelope()
                return try CryptoEngine.unlockVault(envelope: envelope, masterPassword: masterPassword)
            }.value

            self.vault = decrypted
            self.keySession = session
            self.state = .unlocked
            self.sidebarSelection = .allItems
            self.selectedItemID = self.filteredItems.first?.id
            self.startAutoLock()
            self.isBusy = false
            return true
        } catch {
            self.lastError = error.localizedDescription
            self.isBusy = false
            return false
        }
    }

    func unlockWithTouchID() async -> Bool {
        isBusy = true
        lastError = nil
        do {
            let vek = try await BiometricKeychainService.authenticateAndLoadVEK()
            let storageRef = storage
            let (decrypted, session) = try await Task.detached(priority: .userInitiated) {
                let envelope = try storageRef.loadEnvelope()
                return try CryptoEngine.unlockVaultWithVEK(envelope: envelope, vekBytes: vek)
            }.value

            self.vault = decrypted
            self.keySession = session
            self.state = .unlocked
            self.sidebarSelection = .allItems
            self.selectedItemID = self.filteredItems.first?.id
            self.startAutoLock()
            self.isBusy = false
            return true
        } catch {
            self.lastError = error.localizedDescription
            self.isBusy = false
            return false
        }
    }

    func lock() {
        autoLockMonitor.stop()
        keySession?.zeroize()
        keySession = nil
        vault = VaultData()
        selectedItemID = nil
        searchQuery = ""
        editingItem = nil
        isPresentingNewItemSheet = false
        isPresentingSettings = false
        generatorSessionHistory.removeAll()
        state = storage.vaultExists ? .locked : .needsSetup
    }

    // MARK: - Item CRUD Operations

    func addItem(_ item: VaultItem) {
        var newItem = item
        let now = Date()
        newItem.createdAt = now
        newItem.updatedAt = now
        newItem.passwordUpdatedAt = now
        vault.items.insert(newItem, at: 0)
        vault.updatedAt = now
        selectedItemID = newItem.id
        if sidebarSelection == .trash || sidebarSelection == .generator || sidebarSelection == .watchtower {
            sidebarSelection = .allItems
        }
        persistVault()
        clipboard.showNotice(L("已保存「\(newItem.title)」", "Saved \"\(newItem.title)\""))
    }

    func updateItem(_ updated: VaultItem) {
        guard let idx = vault.items.firstIndex(where: { $0.id == updated.id }) else { return }
        var item = updated
        let previous = vault.items[idx]
        let now = Date()

        // Preserve password history automatically when password changes
        if previous.password != item.password && !previous.password.isEmpty {
            let historyEntry = PasswordHistoryEntry(password: previous.password, changedAt: now)
            item.passwordHistory.insert(historyEntry, at: 0)
            if item.passwordHistory.count > 20 {
                item.passwordHistory = Array(item.passwordHistory.prefix(20))
            }
            item.passwordUpdatedAt = now
        }

        item.updatedAt = now
        vault.items[idx] = item
        vault.updatedAt = now
        persistVault()
        clipboard.showNotice(L("已更新「\(item.title)」", "Updated \"\(item.title)\""))
    }

    func toggleFavorite(_ item: VaultItem) {
        guard let idx = vault.items.firstIndex(where: { $0.id == item.id }) else { return }
        vault.items[idx].isFavorite.toggle()
        vault.items[idx].updatedAt = Date()
        vault.updatedAt = Date()
        persistVault()
    }

    func duplicateItem(_ item: VaultItem) {
        var copy = item
        copy.id = UUID()
        copy.title = "\(item.title) \(L("(副本)", "(Copy)"))"
        copy.isFavorite = false
        copy.trashedAt = nil
        copy.createdAt = Date()
        copy.updatedAt = Date()
        copy.passwordUpdatedAt = Date()
        copy.passwordHistory = []
        addItem(copy)
    }

    func moveToTrash(_ item: VaultItem) {
        guard let idx = vault.items.firstIndex(where: { $0.id == item.id }) else { return }
        vault.items[idx].trashedAt = Date()
        vault.items[idx].updatedAt = Date()
        vault.updatedAt = Date()
        if selectedItemID == item.id {
            selectedItemID = filteredItems.first?.id
        }
        persistVault()
        clipboard.showNotice(L("已移至废纸篓，可随时恢复", "Moved to Trash (recoverable)"))
    }

    func restoreFromTrash(_ item: VaultItem) {
        guard let idx = vault.items.firstIndex(where: { $0.id == item.id }) else { return }
        vault.items[idx].trashedAt = nil
        vault.items[idx].updatedAt = Date()
        vault.updatedAt = Date()
        persistVault()
        clipboard.showNotice(L("已恢复「\(item.title)」", "Restored \"\(item.title)\""))
    }

    func permanentlyDelete(_ item: VaultItem) {
        vault.items.removeAll { $0.id == item.id }
        vault.updatedAt = Date()
        if selectedItemID == item.id {
            selectedItemID = filteredItems.first?.id
        }
        persistVault()
        clipboard.showNotice(L("已永久删除「\(item.title)」", "Permanently deleted \"\(item.title)\""))
    }

    func emptyTrash() {
        vault.items.removeAll { $0.isTrashed }
        vault.updatedAt = Date()
        selectedItemID = nil
        persistVault()
        clipboard.showNotice(L("已清空废纸篓", "Trash emptied"))
    }

    func markItemUsed(_ item: VaultItem) {
        guard let idx = vault.items.firstIndex(where: { $0.id == item.id }) else { return }
        vault.items[idx].lastUsedAt = Date()
        persistVault(createBackup: false)
    }

    func copySecret(_ value: String, label: String, item: VaultItem? = nil) {
        clipboard.copy(value, label: label, isSecret: true, clearAfterSeconds: vault.settings.clipboardClearSeconds)
        if let item {
            markItemUsed(item)
        }
    }

    func copyPlain(_ value: String, label: String, item: VaultItem? = nil) {
        clipboard.copy(value, label: label, isSecret: false, clearAfterSeconds: 0)
        if let item {
            markItemUsed(item)
        }
    }

    func openNewItemWithGeneratedPassword(_ password: String) {
        prefilledPasswordForNewItem = password
        isPresentingNewItemSheet = true
    }

    func recordGeneratedPassword(_ password: String) {
        guard !password.isEmpty else { return }
        if generatorSessionHistory.first != password {
            generatorSessionHistory.insert(password, at: 0)
            if generatorSessionHistory.count > 15 {
                generatorSessionHistory = Array(generatorSessionHistory.prefix(15))
            }
        }
    }

    // MARK: - Settings & Security Management

    func updateSettings(_ newSettings: VaultSettings) {
        vault.settings = newSettings
        vault.updatedAt = Date()
        autoLockMonitor.updateConfig(
            timeoutMinutes: newSettings.autoLockMinutes,
            lockOnSleep: newSettings.lockOnSleep
        )
        persistVault(createBackup: false)
    }

    func setTouchIDEnabled(_ enabled: Bool) -> String? {
        if enabled {
            guard let session = keySession else { return L("密码库尚未解锁", "Vault is locked") }
            do {
                try BiometricKeychainService.storeVEK(session.rawVEKData())
                vault.settings.touchIDEnabled = true
                persistVault(createBackup: false)
                clipboard.showNotice(L("已启用触控 ID 快速解锁", "Touch ID unlock enabled"))
                return nil
            } catch {
                return error.localizedDescription
            }
        } else {
            BiometricKeychainService.deleteStoredVEK()
            vault.settings.touchIDEnabled = false
            persistVault(createBackup: false)
            clipboard.showNotice(L("已关闭触控 ID 解锁", "Touch ID unlock disabled"))
            return nil
        }
    }

    func changeMasterPassword(currentPassword: String, newPassword: String) async -> String? {
        guard let session = keySession else { return L("密码库未解锁", "Vault is locked") }
        let storageRef = storage
        let vaultSnapshot = vault

        do {
            try await Task.detached(priority: .userInitiated) {
                let currentEnv = try storageRef.loadEnvelope()
                guard CryptoEngine.verifyMasterPassword(envelope: currentEnv, masterPassword: currentPassword) else {
                    throw CryptoError.authenticationFailed
                }
                let updatedEnv = try CryptoEngine.changeMasterPassword(
                    vault: vaultSnapshot,
                    session: session,
                    newMasterPassword: newPassword
                )
                try storageRef.saveEnvelope(updatedEnv, createRollingBackup: true, maxRollingBackups: vaultSnapshot.settings.maxRollingBackups)
            }.value

            clipboard.showNotice(L("主密码已安全更换", "Master password updated"))
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func verifyCurrentMasterPassword(_ password: String) async -> Bool {
        let storageRef = storage
        return await Task.detached(priority: .userInitiated) {
            guard let env = try? storageRef.loadEnvelope() else { return false }
            return CryptoEngine.verifyMasterPassword(envelope: env, masterPassword: password)
        }.value
    }

    // MARK: - Backup, Export & Import

    func exportEncryptedBackup(to url: URL) throws {
        guard let session = keySession else { throw CryptoError.authenticationFailed }
        let envelope = try CryptoEngine.sealVault(vault: vault, session: session)
        try storage.exportEnvelope(envelope, to: url)
        clipboard.showNotice(L("已导出加密备份：\(url.lastPathComponent)", "Exported encrypted backup: \(url.lastPathComponent)"))
    }

    func restoreEncryptedBackup(from url: URL, masterPassword: String) async -> String? {
        let storageRef = storage
        do {
            let (restoredVault, newSession) = try await Task.detached(priority: .userInitiated) {
                let candidateEnv = try storageRef.loadEnvelope(from: url)
                let (v, s) = try CryptoEngine.unlockVault(envelope: candidateEnv, masterPassword: masterPassword)
                try storageRef.saveEnvelope(candidateEnv, createRollingBackup: true)
                return (v, s)
            }.value

            self.keySession?.zeroize()
            self.keySession = newSession
            self.vault = restoredVault
            self.state = .unlocked
            self.sidebarSelection = .allItems
            self.selectedItemID = self.filteredItems.first?.id
            if restoredVault.settings.touchIDEnabled {
                try? BiometricKeychainService.storeVEK(newSession.rawVEKData())
            }
            self.startAutoLock()
            self.clipboard.showNotice(L("已成功恢复加密密码库（共 \(restoredVault.activeItems.count) 条）", "Vault restored (\(restoredVault.activeItems.count) items)"))
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func importCSV(from url: URL) throws -> Int {
        let data = try Data(contentsOf: url)
        let imported = try CSVTransfer.importCSV(data: data)
        vault.items.insert(contentsOf: imported, at: 0)
        vault.updatedAt = Date()
        persistVault()
        clipboard.showNotice(L("已成功导入 \(imported.count) 条密码记录", "Imported \(imported.count) items"))
        return imported.count
    }

    func exportCSV(to url: URL) throws {
        let csv = CSVTransfer.exportCSV(items: vault.items)
        try csv.write(to: url, atomically: true, encoding: .utf8)
        clipboard.showNotice(L("已导出 CSV 文件，请妥善保管并及时清理明文副本", "Exported CSV — keep secure and delete plaintext copy after use"))
    }

    func listLocalBackups() -> [VaultBackupInfo] {
        storage.listBackups()
    }

    // MARK: - Persistence & AutoLock Helpers

    private func persistVault(createBackup: Bool = true) {
        guard let session = keySession else { return }
        do {
            let envelope = try CryptoEngine.sealVault(vault: vault, session: session)
            try storage.saveEnvelope(
                envelope,
                createRollingBackup: createBackup,
                maxRollingBackups: vault.settings.maxRollingBackups
            )
        } catch {
            lastError = L("保存失败：\(error.localizedDescription)", "Save failed: \(error.localizedDescription)")
        }
    }

    private func startAutoLock() {
        autoLockMonitor.start(
            timeoutMinutes: vault.settings.autoLockMinutes,
            lockOnSleep: vault.settings.lockOnSleep
        ) { [weak self] in
            self?.lock()
        }
    }

    // MARK: - Starter Sample Items

    private static func makeStarterItems() -> [VaultItem] {
        let now = Date()
        return [
            VaultItem(
                title: "GitHub 开发者主账号",
                category: .login,
                username: "developer@example.com",
                password: PasswordGenerator.generateRandom(options: RandomPasswordOptions(length: 22)),
                urls: ["https://github.com/login"],
                notes: "示例条目：支持一键复制账号密码、颜色高亮区分易混淆字符、两步验证 TOTP 实时动态码以及历史密码自动归档。你可以直接编辑或删除此条目。",
                totpSecret: "JBSWY3DPEHPK3PXP",
                tags: ["示例", "开发"],
                customFields: [
                    CustomField(label: "备用恢复邮箱", value: "recovery@example.com", type: .email),
                    CustomField(label: "SSH 密钥口令", value: "Passphrase-Demo-2026!", type: .concealed)
                ],
                isFavorite: true,
                accentHex: "#2563EB",
                passwordUpdatedAt: now,
                createdAt: now,
                updatedAt: now
            ),
            VaultItem(
                title: "云服务器生产 API 密钥",
                category: .apiKey,
                username: "prod-service-account",
                password: "sk-live-\(PasswordGenerator.generateRandom(options: RandomPasswordOptions(length: 24, includeSymbols: false)))",
                urls: ["https://console.cloud.example.com"],
                notes: "示例 API 密钥：用于演示“密钥与令牌”分类和自定义字段功能。",
                tags: ["示例", "工作"],
                customFields: [
                    CustomField(label: "环境", value: "Production (ap-east-1)", type: .text),
                    CustomField(label: "Access Key ID", value: "AKIA-DEMO-982716", type: .text)
                ],
                isFavorite: false,
                accentHex: "#7C3AED",
                passwordUpdatedAt: now,
                createdAt: now,
                updatedAt: now
            ),
            VaultItem(
                title: "家庭 Wi-Fi 与路由器管理",
                category: .secureNote,
                username: "admin",
                password: PasswordGenerator.generatePassphrase(options: PassphraseOptions(wordCount: 4, separator: "-", capitalizeWords: true, includeNumber: true)),
                urls: ["http://192.168.1.1"],
                notes: "示例安全笔记：\n• 5GHz Wi-Fi 名称：Home-Studio-5G\n• 访客网络限速 50Mbps\n• 路由器放在客厅电视柜右侧",
                tags: ["示例", "生活"],
                isFavorite: false,
                accentHex: "#D97706",
                passwordUpdatedAt: now,
                createdAt: now,
                updatedAt: now
            )
        ]
    }
}
