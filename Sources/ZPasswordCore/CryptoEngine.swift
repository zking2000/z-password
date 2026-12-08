import CommonCrypto
import CryptoKit
import Foundation
import Security

// MARK: - Errors

public enum CryptoError: Error, LocalizedError, Equatable, Sendable {
    case randomGenerationFailed(Int32)
    case keyDerivationFailed(Int32)
    case invalidEnvelopeFormat
    case unsupportedFormatVersion(Int)
    case authenticationFailed
    case emptyMasterPassword
    case encodingFailed
    case decodingFailed

    public var errorDescription: String? {
        switch self {
        case .randomGenerationFailed(let code):
            return "安全随机数生成失败 (错误码: \(code))"
        case .keyDerivationFailed(let code):
            return "密钥派生失败 (错误码: \(code))"
        case .invalidEnvelopeFormat:
            return "密码库文件格式无效或已损坏"
        case .unsupportedFormatVersion(let v):
            return "不支持的密码库版本 (v\(v))，请升级 z-password"
        case .authenticationFailed:
            return "主密码错误，或密码库文件已被篡改"
        case .emptyMasterPassword:
            return "主密码不能为空"
        case .encodingFailed:
            return "密码库序列化失败"
        case .decodingFailed:
            return "密码库数据解析失败"
        }
    }
}

// MARK: - Encrypted Envelope Format

/// On-disk zero-knowledge encrypted container (`vault.zpvault`).
/// Uses two-tier encryption:
///   Master Password + Salt -> PBKDF2-HMAC-SHA512 -> KEK (256-bit)
///   KEK wraps random VEK (256-bit) with AES-256-GCM + AAD(header)
///   VEK encrypts VaultData JSON with AES-256-GCM + fresh 96-bit nonce + AAD(header)
public struct EncryptedVaultEnvelope: Codable, Equatable, Sendable {
    public static let expectedMagic = "ZPV1"
    public static let currentFormatVersion = 1
    public static let defaultKdfAlgorithm = "PBKDF2-HMAC-SHA512"
    public static let defaultKdfIterations: UInt32 = 600_000

    public var magic: String
    public var formatVersion: Int
    public var vaultId: UUID
    public var kdfAlgorithm: String
    public var kdfIterations: UInt32
    public var salt: Data

    /// AES-256-GCM sealed box (combined: 12-byte nonce + ciphertext + 16-byte tag) wrapping the 32-byte VEK.
    public var wrappedVaultKey: Data

    /// AES-256-GCM sealed box (combined: 12-byte nonce + ciphertext + 16-byte tag) encrypting the VaultData JSON.
    public var encryptedPayload: Data

    public var updatedAt: Date

    public init(
        magic: String = EncryptedVaultEnvelope.expectedMagic,
        formatVersion: Int = EncryptedVaultEnvelope.currentFormatVersion,
        vaultId: UUID,
        kdfAlgorithm: String = EncryptedVaultEnvelope.defaultKdfAlgorithm,
        kdfIterations: UInt32 = EncryptedVaultEnvelope.defaultKdfIterations,
        salt: Data,
        wrappedVaultKey: Data,
        encryptedPayload: Data,
        updatedAt: Date = Date()
    ) {
        self.magic = magic
        self.formatVersion = formatVersion
        self.vaultId = vaultId
        self.kdfAlgorithm = kdfAlgorithm
        self.kdfIterations = kdfIterations
        self.salt = salt
        self.wrappedVaultKey = wrappedVaultKey
        self.encryptedPayload = encryptedPayload
        self.updatedAt = updatedAt
    }

    /// Canonical Associated Authenticated Data binding header metadata to both GCM tags.
    public var authenticatedHeaderData: Data {
        let headerString = "\(magic)|\(formatVersion)|\(vaultId.uuidString)|\(kdfAlgorithm)|\(kdfIterations)|\(salt.base64EncodedString())"
        return Data(headerString.utf8)
    }
}

// MARK: - Unlocked Key Session

/// Holds the active 256-bit Vault Encryption Key (VEK) and envelope KDF metadata while unlocked.
public final class VaultKeySession: @unchecked Sendable {
    private var vekBytes: Data
    public private(set) var salt: Data
    public private(set) var kdfIterations: UInt32
    public private(set) var wrappedVaultKey: Data
    public let vaultId: UUID

    public init(
        vaultId: UUID,
        vekBytes: Data,
        salt: Data,
        kdfIterations: UInt32,
        wrappedVaultKey: Data
    ) {
        self.vaultId = vaultId
        self.vekBytes = vekBytes
        self.salt = salt
        self.kdfIterations = kdfIterations
        self.wrappedVaultKey = wrappedVaultKey
    }

    deinit {
        zeroize()
    }

    public var isZeroized: Bool {
        vekBytes.isEmpty
    }

    public func symmetricKey() throws -> SymmetricKey {
        guard vekBytes.count == 32 else {
            throw CryptoError.authenticationFailed
        }
        return SymmetricKey(data: vekBytes)
    }

    public func rawVEKData() -> Data {
        vekBytes
    }

    public func updateKeyWrap(salt: Data, kdfIterations: UInt32, wrappedVaultKey: Data) {
        self.salt = salt
        self.kdfIterations = kdfIterations
        self.wrappedVaultKey = wrappedVaultKey
    }

    /// Securely wipes the VEK from memory using `memset_s`.
    public func zeroize() {
        CryptoEngine.zeroize(&vekBytes)
    }
}

// MARK: - Crypto Engine

public enum CryptoEngine {
    public static let keyLengthBytes = 32
    public static let saltLengthBytes = 32

    public static func randomBytes(count: Int) throws -> Data {
        var bytes = Data(count: count)
        let status = bytes.withUnsafeMutableBytes { ptr -> Int32 in
            guard let baseAddress = ptr.baseAddress else { return errSecParam }
            return SecRandomCopyBytes(kSecRandomDefault, count, baseAddress)
        }
        guard status == errSecSuccess else {
            throw CryptoError.randomGenerationFailed(status)
        }
        return bytes
    }

    public static func zeroize(_ data: inout Data) {
        guard !data.isEmpty else { return }
        let count = data.count
        data.withUnsafeMutableBytes { ptr in
            if let base = ptr.baseAddress {
                _ = memset_s(base, count, 0, count)
            }
        }
        data = Data()
    }

    /// Derives a 256-bit Key Encryption Key (KEK) using PBKDF2-HMAC-SHA512.
    public static func deriveKey(
        masterPassword: String,
        salt: Data,
        iterations: UInt32 = EncryptedVaultEnvelope.defaultKdfIterations
    ) throws -> Data {
        guard !masterPassword.isEmpty else {
            throw CryptoError.emptyMasterPassword
        }
        let passwordData = Data(masterPassword.utf8)
        var derived = Data(count: keyLengthBytes)

        let status: Int32 = derived.withUnsafeMutableBytes { derivedPtr in
            salt.withUnsafeBytes { saltPtr in
                passwordData.withUnsafeBytes { passPtr in
                    guard
                        let derivedBase = derivedPtr.baseAddress?.assumingMemoryBound(to: UInt8.self),
                        let saltBase = saltPtr.baseAddress?.assumingMemoryBound(to: UInt8.self),
                        let passBase = passPtr.baseAddress?.assumingMemoryBound(to: Int8.self)
                    else {
                        return Int32(kCCParamError)
                    }
                    return CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passBase,
                        passwordData.count,
                        saltBase,
                        salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA512),
                        iterations,
                        derivedBase,
                        keyLengthBytes
                    )
                }
            }
        }

        guard status == kCCSuccess else {
            zeroize(&derived)
            throw CryptoError.keyDerivationFailed(status)
        }
        return derived
    }

    /// Creates a brand-new encrypted envelope and active key session for a new vault.
    public static func createVaultEnvelope(
        vault: VaultData,
        masterPassword: String,
        iterations: UInt32 = EncryptedVaultEnvelope.defaultKdfIterations
    ) throws -> (envelope: EncryptedVaultEnvelope, session: VaultKeySession) {
        let salt = try randomBytes(count: saltLengthBytes)
        let vekBytes = try randomBytes(count: keyLengthBytes)
        var kekBytes = try deriveKey(masterPassword: masterPassword, salt: salt, iterations: iterations)
        defer { zeroize(&kekBytes) }

        let tempEnvelope = EncryptedVaultEnvelope(
            vaultId: vault.vaultId,
            kdfIterations: iterations,
            salt: salt,
            wrappedVaultKey: Data(),
            encryptedPayload: Data()
        )
        let aad = tempEnvelope.authenticatedHeaderData

        let kek = SymmetricKey(data: kekBytes)
        let wrappedBox = try AES.GCM.seal(vekBytes, using: kek, authenticating: aad)
        guard let wrappedCombined = wrappedBox.combined else {
            throw CryptoError.encodingFailed
        }

        let session = VaultKeySession(
            vaultId: vault.vaultId,
            vekBytes: vekBytes,
            salt: salt,
            kdfIterations: iterations,
            wrappedVaultKey: wrappedCombined
        )

        let envelope = try sealVault(vault: vault, session: session)
        return (envelope, session)
    }

    /// Encrypts the updated `VaultData` using the active VEK session with a fresh random GCM nonce.
    public static func sealVault(
        vault: VaultData,
        session: VaultKeySession
    ) throws -> EncryptedVaultEnvelope {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .deferredToDate
        let plaintext: Data
        do {
            plaintext = try encoder.encode(vault)
        } catch {
            throw CryptoError.encodingFailed
        }

        var envelope = EncryptedVaultEnvelope(
            vaultId: session.vaultId,
            kdfIterations: session.kdfIterations,
            salt: session.salt,
            wrappedVaultKey: session.wrappedVaultKey,
            encryptedPayload: Data(),
            updatedAt: Date()
        )
        let aad = envelope.authenticatedHeaderData
        let vek = try session.symmetricKey()

        let payloadBox = try AES.GCM.seal(plaintext, using: vek, authenticating: aad)
        guard let payloadCombined = payloadBox.combined else {
            throw CryptoError.encodingFailed
        }
        envelope.encryptedPayload = payloadCombined
        return envelope
    }

    /// Unlocks an encrypted envelope with the master password.
    public static func unlockVault(
        envelope: EncryptedVaultEnvelope,
        masterPassword: String
    ) throws -> (vault: VaultData, session: VaultKeySession) {
        try validateEnvelopeHeader(envelope)

        var kekBytes = try deriveKey(
            masterPassword: masterPassword,
            salt: envelope.salt,
            iterations: envelope.kdfIterations
        )
        defer { zeroize(&kekBytes) }

        let kek = SymmetricKey(data: kekBytes)
        let aad = envelope.authenticatedHeaderData

        let vekBytes: Data
        do {
            let wrappedBox = try AES.GCM.SealedBox(combined: envelope.wrappedVaultKey)
            vekBytes = try AES.GCM.open(wrappedBox, using: kek, authenticating: aad)
        } catch {
            throw CryptoError.authenticationFailed
        }

        let session = VaultKeySession(
            vaultId: envelope.vaultId,
            vekBytes: vekBytes,
            salt: envelope.salt,
            kdfIterations: envelope.kdfIterations,
            wrappedVaultKey: envelope.wrappedVaultKey
        )

        let vault = try decryptPayload(envelope: envelope, session: session)
        return (vault, session)
    }

    /// Unlocks an encrypted envelope using a stored VEK (e.g., retrieved from Touch ID Keychain).
    public static func unlockVaultWithVEK(
        envelope: EncryptedVaultEnvelope,
        vekBytes: Data
    ) throws -> (vault: VaultData, session: VaultKeySession) {
        try validateEnvelopeHeader(envelope)
        let session = VaultKeySession(
            vaultId: envelope.vaultId,
            vekBytes: vekBytes,
            salt: envelope.salt,
            kdfIterations: envelope.kdfIterations,
            wrappedVaultKey: envelope.wrappedVaultKey
        )
        do {
            let vault = try decryptPayload(envelope: envelope, session: session)
            return (vault, session)
        } catch {
            session.zeroize()
            throw error
        }
    }

    /// Re-wraps the existing VEK under a new master password with a fresh salt, and re-seals the vault.
    public static func changeMasterPassword(
        vault: VaultData,
        session: VaultKeySession,
        newMasterPassword: String,
        iterations: UInt32 = EncryptedVaultEnvelope.defaultKdfIterations
    ) throws -> EncryptedVaultEnvelope {
        let newSalt = try randomBytes(count: saltLengthBytes)
        var newKEKBytes = try deriveKey(
            masterPassword: newMasterPassword,
            salt: newSalt,
            iterations: iterations
        )
        defer { zeroize(&newKEKBytes) }

        let tempEnvelope = EncryptedVaultEnvelope(
            vaultId: session.vaultId,
            kdfIterations: iterations,
            salt: newSalt,
            wrappedVaultKey: Data(),
            encryptedPayload: Data()
        )
        let aad = tempEnvelope.authenticatedHeaderData
        let newKEK = SymmetricKey(data: newKEKBytes)

        let wrappedBox = try AES.GCM.seal(session.rawVEKData(), using: newKEK, authenticating: aad)
        guard let wrappedCombined = wrappedBox.combined else {
            throw CryptoError.encodingFailed
        }

        session.updateKeyWrap(salt: newSalt, kdfIterations: iterations, wrappedVaultKey: wrappedCombined)
        return try sealVault(vault: vault, session: session)
    }

    /// Verifies whether a candidate master password matches the current envelope.
    public static func verifyMasterPassword(
        envelope: EncryptedVaultEnvelope,
        masterPassword: String
    ) -> Bool {
        do {
            let (_, session) = try unlockVault(envelope: envelope, masterPassword: masterPassword)
            session.zeroize()
            return true
        } catch {
            return false
        }
    }

    // MARK: - Private Helpers

    private static func validateEnvelopeHeader(_ envelope: EncryptedVaultEnvelope) throws {
        guard envelope.magic == EncryptedVaultEnvelope.expectedMagic else {
            throw CryptoError.invalidEnvelopeFormat
        }
        guard envelope.formatVersion == EncryptedVaultEnvelope.currentFormatVersion else {
            throw CryptoError.unsupportedFormatVersion(envelope.formatVersion)
        }
        guard envelope.salt.count >= 16, envelope.kdfIterations >= 10_000 else {
            throw CryptoError.invalidEnvelopeFormat
        }
    }

    private static func decryptPayload(
        envelope: EncryptedVaultEnvelope,
        session: VaultKeySession
    ) throws -> VaultData {
        let vek = try session.symmetricKey()
        let aad = envelope.authenticatedHeaderData

        let plaintext: Data
        do {
            let payloadBox = try AES.GCM.SealedBox(combined: envelope.encryptedPayload)
            plaintext = try AES.GCM.open(payloadBox, using: vek, authenticating: aad)
        } catch {
            throw CryptoError.authenticationFailed
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .deferredToDate
        do {
            return try decoder.decode(VaultData.self, from: plaintext)
        } catch {
            throw CryptoError.decodingFailed
        }
    }
}
