import Darwin
import Foundation

public struct VaultBackupInfo: Identifiable, Equatable, Sendable {
    public let id: String
    public let url: URL
    public let createdAt: Date
    public let fileSizeBytes: Int64

    public init(url: URL, createdAt: Date, fileSizeBytes: Int64) {
        self.id = url.lastPathComponent
        self.url = url
        self.createdAt = createdAt
        self.fileSizeBytes = fileSizeBytes
    }
}

public enum VaultStorageError: Error, LocalizedError, Sendable {
    case vaultNotFound
    case directoryCreationFailed(String)
    case writeFailed(String)
    case readFailed(String)
    case corruptedEnvelope

    public var errorDescription: String? {
        switch self {
        case .vaultNotFound:
            return "未找到密码库文件"
        case .directoryCreationFailed(let reason):
            return "无法创建安全存储目录：\(reason)"
        case .writeFailed(let reason):
            return "保存加密密码库失败：\(reason)"
        case .readFailed(let reason):
            return "读取密码库失败：\(reason)"
        case .corruptedEnvelope:
            return "密码库文件已损坏或格式不受支持"
        }
    }
}

/// Manages atomic, permission-hardened encrypted vault persistence and rolling backups.
public final class VaultStorage: Sendable {
    public let baseDirectory: URL
    public let vaultFileURL: URL
    public let backupsDirectory: URL

    public init(baseDirectory: URL? = nil) {
        let dir: URL
        if let custom = baseDirectory {
            dir = custom
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
            dir = appSupport.appendingPathComponent("z-password", isDirectory: true)
        }
        self.baseDirectory = dir
        self.vaultFileURL = dir.appendingPathComponent("vault.zpvault")
        self.backupsDirectory = dir.appendingPathComponent("Backups", isDirectory: true)
    }

    public init(vaultFileURL: URL) {
        let resolved = vaultFileURL.standardizedFileURL
        self.baseDirectory = resolved.deletingLastPathComponent()
        self.vaultFileURL = resolved
        self.backupsDirectory = resolved.deletingLastPathComponent().appendingPathComponent("Backups", isDirectory: true)
    }

    public var vaultExists: Bool {
        FileManager.default.fileExists(atPath: vaultFileURL.path)
    }

    public func ensureDirectoriesExist() throws {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
            try fm.createDirectory(at: backupsDirectory, withIntermediateDirectories: true)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: baseDirectory.path)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: backupsDirectory.path)
        } catch {
            throw VaultStorageError.directoryCreationFailed(error.localizedDescription)
        }
    }

    /// Loads and decodes an encrypted envelope from disk (defaults to primary vault file).
    public func loadEnvelope(from url: URL? = nil) throws -> EncryptedVaultEnvelope {
        let target = url ?? vaultFileURL
        guard FileManager.default.fileExists(atPath: target.path) else {
            throw VaultStorageError.vaultNotFound
        }
        let data: Data
        do {
            data = try Data(contentsOf: target)
        } catch {
            throw VaultStorageError.readFailed(error.localizedDescription)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            let envelope = try decoder.decode(EncryptedVaultEnvelope.self, from: data)
            guard envelope.magic == EncryptedVaultEnvelope.expectedMagic else {
                throw VaultStorageError.corruptedEnvelope
            }
            return envelope
        } catch let err as VaultStorageError {
            throw err
        } catch {
            throw VaultStorageError.corruptedEnvelope
        }
    }

    /// Atomically saves the encrypted envelope using temp file -> fsync -> atomic rename,
    /// with strict 0600 permissions and optional automatic rolling encrypted backup.
    public func saveEnvelope(
        _ envelope: EncryptedVaultEnvelope,
        createRollingBackup: Bool = true,
        maxRollingBackups: Int = 15
    ) throws {
        try ensureDirectoriesExist()

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]

        let data: Data
        do {
            data = try encoder.encode(envelope)
        } catch {
            throw VaultStorageError.writeFailed(error.localizedDescription)
        }

        // Snapshot current file into rolling encrypted backup before replacing
        if createRollingBackup, FileManager.default.fileExists(atPath: vaultFileURL.path), maxRollingBackups > 0 {
            createBackupSnapshot(maxKeep: maxRollingBackups)
        }

        try writeAtomically(data: data, to: vaultFileURL)
    }

    /// Exports the encrypted envelope directly to a user-selected file path (`.zpvault`).
    public func exportEnvelope(_ envelope: EncryptedVaultEnvelope, to destinationURL: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data: Data
        do {
            data = try encoder.encode(envelope)
        } catch {
            throw VaultStorageError.writeFailed(error.localizedDescription)
        }
        try writeAtomically(data: data, to: destinationURL)
    }

    /// Lists available local rolling encrypted backups sorted newest-first.
    public func listBackups() -> [VaultBackupInfo] {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: backupsDirectory,
            includingPropertiesForKeys: [.creationDateKey, .contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return urls
            .filter { $0.pathExtension == "zpvault" }
            .compactMap { url -> VaultBackupInfo? in
                let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .creationDateKey, .fileSizeKey])
                let date = values?.contentModificationDate ?? values?.creationDate ?? Date.distantPast
                let size = Int64(values?.fileSize ?? 0)
                return VaultBackupInfo(url: url, createdAt: date, fileSizeBytes: size)
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    /// Replaces the primary vault file with a verified backup file (after backing up the current state).
    public func restoreFromBackup(at backupURL: URL) throws -> EncryptedVaultEnvelope {
        let envelope = try loadEnvelope(from: backupURL)
        try saveEnvelope(envelope, createRollingBackup: true)
        return envelope
    }

    // MARK: - Private Atomic Write & Backup Rotation

    private func writeAtomically(data: Data, to targetURL: URL) throws {
        let fm = FileManager.default
        let dir = targetURL.deletingLastPathComponent()
        let tempURL = dir.appendingPathComponent(".tmp-\(UUID().uuidString).zpvault")

        do {
            if !fm.fileExists(atPath: dir.path) {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            }

            // Create temp file with 0600 permissions before writing bytes
            let fd = open(tempURL.path, O_WRONLY | O_CREAT | O_TRUNC, S_IRUSR | S_IWUSR)
            guard fd >= 0 else {
                throw VaultStorageError.writeFailed(String(cString: strerror(errno)))
            }
            defer { close(fd) }

            let writeSucceeded = data.withUnsafeBytes { rawBuffer -> Bool in
                guard let base = rawBuffer.baseAddress else { return true }
                var totalWritten = 0
                while totalWritten < rawBuffer.count {
                    let written = Darwin.write(fd, base.advanced(by: totalWritten), rawBuffer.count - totalWritten)
                    if written < 0 {
                        if errno == EINTR { continue }
                        return false
                    }
                    totalWritten += written
                }
                return true
            }

            guard writeSucceeded else {
                let errMsg = String(cString: strerror(errno))
                try? fm.removeItem(at: tempURL)
                throw VaultStorageError.writeFailed(errMsg)
            }

            // Flush to physical disk before atomic swap
            _ = fcntl(fd, F_FULLFSYNC)
            _ = fsync(fd)
        } catch let err as VaultStorageError {
            throw err
        } catch {
            try? fm.removeItem(at: tempURL)
            throw VaultStorageError.writeFailed(error.localizedDescription)
        }

        do {
            if fm.fileExists(atPath: targetURL.path) {
                _ = try fm.replaceItemAt(targetURL, withItemAt: tempURL, backupItemName: nil, options: [])
            } else {
                try fm.moveItem(at: tempURL, to: targetURL)
            }
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: targetURL.path)
        } catch {
            try? fm.removeItem(at: tempURL)
            throw VaultStorageError.writeFailed(error.localizedDescription)
        }
    }

    private func createBackupSnapshot(maxKeep: Int) {
        let fm = FileManager.default
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let timestamp = formatter.string(from: Date())
        let backupURL = backupsDirectory.appendingPathComponent("vault-\(timestamp).zpvault")

        do {
            try fm.copyItem(at: vaultFileURL, to: backupURL)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backupURL.path)
        } catch {
            return
        }

        let existing = listBackups()
        if existing.count > maxKeep {
            for old in existing.dropFirst(maxKeep) {
                try? fm.removeItem(at: old.url)
            }
        }
    }
}
