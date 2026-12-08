import Foundation
import Testing
@testable import ZPasswordCore

@Suite("ZPasswordCore 安全与核心引擎测试")
struct ZPasswordCoreTests {
    // Use faster KDF iterations in unit tests while exercising the real PBKDF2-HMAC-SHA512 path.
    private let testIterations: UInt32 = 15_000

    // MARK: - Cryptography Tests

    @Test("加密与解密完整往返")
    func vaultEncryptAndDecryptRoundTrip() throws {
        var vault = VaultData(vaultName: "测试密码库")
        vault.items.append(
            VaultItem(
                title: "GitHub 开发者账号",
                category: .login,
                username: "dev@example.com",
                password: "S3cur3#Password!2026",
                urls: ["https://github.com"],
                notes: "包含个人开源项目与企业组织访问权限",
                totpSecret: "JBSWY3DPEHPK3PXP",
                tags: ["开发", "核心"],
                customFields: [
                    CustomField(label: "恢复邮箱", value: "backup@example.com", type: .email),
                    CustomField(label: "恢复码", value: "ABCD-EFGH-1234", type: .concealed)
                ],
                isFavorite: true
            )
        )

        let (envelope, session) = try CryptoEngine.createVaultEnvelope(
            vault: vault,
            masterPassword: "Master#Passphrase!99",
            iterations: testIterations
        )

        #expect(envelope.magic == EncryptedVaultEnvelope.expectedMagic)
        #expect(envelope.salt.count == 32)
        #expect(!session.isZeroized)

        let (decrypted, unlockedSession) = try CryptoEngine.unlockVault(
            envelope: envelope,
            masterPassword: "Master#Passphrase!99"
        )
        #expect(decrypted == vault)

        session.zeroize()
        unlockedSession.zeroize()
        #expect(session.isZeroized)
        #expect(throws: CryptoError.self) {
            _ = try session.symmetricKey()
        }
    }

    @Test("错误主密码应拒绝解锁")
    func wrongMasterPasswordFailsAuthentication() throws {
        let vault = VaultData(items: [VaultItem(title: "Bank", password: "TopSecretValue123!")])
        let (envelope, session) = try CryptoEngine.createVaultEnvelope(
            vault: vault,
            masterPassword: "CorrectMasterPassword!",
            iterations: testIterations
        )
        session.zeroize()

        #expect(throws: CryptoError.authenticationFailed) {
            _ = try CryptoEngine.unlockVault(envelope: envelope, masterPassword: "WrongMasterPassword!")
        }
        #expect(!CryptoEngine.verifyMasterPassword(envelope: envelope, masterPassword: "wrong"))
        #expect(CryptoEngine.verifyMasterPassword(envelope: envelope, masterPassword: "CorrectMasterPassword!"))
    }

    @Test("密文或认证头被篡改时 GCM 校验必须失败")
    func tamperedCiphertextOrHeaderFailsGCMVerification() throws {
        let vault = VaultData(items: [VaultItem(title: "Cloud", password: "MySecretPassword!@#")])
        let (envelope, session) = try CryptoEngine.createVaultEnvelope(
            vault: vault,
            masterPassword: "StrongMasterPassword!",
            iterations: testIterations
        )
        session.zeroize()

        var tamperedPayload = envelope
        var bytes = [UInt8](tamperedPayload.encryptedPayload)
        bytes[bytes.count - 1] ^= 0xFF
        tamperedPayload.encryptedPayload = Data(bytes)

        #expect(throws: CryptoError.authenticationFailed) {
            _ = try CryptoEngine.unlockVault(envelope: tamperedPayload, masterPassword: "StrongMasterPassword!")
        }

        var tamperedHeader = envelope
        tamperedHeader.kdfIterations += 1
        #expect(throws: CryptoError.authenticationFailed) {
            _ = try CryptoEngine.unlockVault(envelope: tamperedHeader, masterPassword: "StrongMasterPassword!")
        }
    }

    @Test("修改主密码重新封装 VEK 并完整保留数据")
    func changeMasterPasswordReWrapsVEKAndPreservesData() throws {
        let vault = VaultData(items: [VaultItem(title: "AWS Root", username: "root@corp.io", password: "OldCloudPassword!1")])
        let (initialEnvelope, session) = try CryptoEngine.createVaultEnvelope(
            vault: vault,
            masterPassword: "OldMasterPassword!1",
            iterations: testIterations
        )

        let rotatedEnvelope = try CryptoEngine.changeMasterPassword(
            vault: vault,
            session: session,
            newMasterPassword: "NewMasterPassword!2",
            iterations: testIterations
        )

        #expect(initialEnvelope.salt != rotatedEnvelope.salt)
        #expect(throws: CryptoError.authenticationFailed) {
            _ = try CryptoEngine.unlockVault(envelope: rotatedEnvelope, masterPassword: "OldMasterPassword!1")
        }
        let (unlocked, newSession) = try CryptoEngine.unlockVault(
            envelope: rotatedEnvelope,
            masterPassword: "NewMasterPassword!2"
        )
        #expect(unlocked == vault)
        session.zeroize()
        newSession.zeroize()
    }

    // MARK: - Vault Storage & Atomic Rolling Backups Tests

    @Test("原子落盘、0600 权限与滚动备份恢复")
    func atomicStoragePermissionsAndRollingBackups() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("zpassword-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let storage = VaultStorage(baseDirectory: tempDir)
        #expect(!storage.vaultExists)

        var vault = VaultData(items: [VaultItem(title: "Item 1", password: "Password!111")])
        let (env1, session) = try CryptoEngine.createVaultEnvelope(
            vault: vault,
            masterPassword: "StorageMasterPassword!",
            iterations: testIterations
        )
        try storage.saveEnvelope(env1, createRollingBackup: true, maxRollingBackups: 3)
        #expect(storage.vaultExists)

        let attrs = try FileManager.default.attributesOfItem(atPath: storage.vaultFileURL.path)
        let perms = attrs[.posixPermissions] as? Int
        #expect(perms == 0o600)

        for i in 2...5 {
            vault.items.append(VaultItem(title: "Item \(i)", password: "Password!\(i)\(i)\(i)"))
            let env = try CryptoEngine.sealVault(vault: vault, session: session)
            try storage.saveEnvelope(env, createRollingBackup: true, maxRollingBackups: 3)
            usleep(5_000)
        }

        let backups = storage.listBackups()
        #expect(backups.count == 3)

        let loadedEnv = try storage.loadEnvelope()
        let (loadedVault, s2) = try CryptoEngine.unlockVault(envelope: loadedEnv, masterPassword: "StorageMasterPassword!")
        #expect(loadedVault.items.count == 5)

        let oldestBackup = try #require(backups.last)
        let restoredEnv = try storage.restoreFromBackup(at: oldestBackup.url)
        let (restoredVault, s3) = try CryptoEngine.unlockVault(envelope: restoredEnv, masterPassword: "StorageMasterPassword!")
        #expect(restoredVault.items.count < 5)

        session.zeroize()
        s2.zeroize()
        s3.zeroize()
    }

    // MARK: - Password Generator & Strength Tests

    @Test("随机强密码满足所有字符集和去歧义约束")
    func randomPasswordSatisfiesConstraints() {
        let options = RandomPasswordOptions(
            length: 24,
            includeUppercase: true,
            includeLowercase: true,
            includeDigits: true,
            includeSymbols: true,
            excludeAmbiguous: true
        )
        let ambiguous = Set("0O1lI|`'\"")

        for _ in 0..<50 {
            let pwd = PasswordGenerator.generateRandom(options: options)
            #expect(pwd.count == 24)
            #expect(pwd.contains(where: { $0.isUppercase }))
            #expect(pwd.contains(where: { $0.isLowercase }))
            #expect(pwd.contains(where: { $0.isNumber }))
            #expect(pwd.contains(where: { !$0.isLetter && !$0.isNumber }))
            #expect(!pwd.contains(where: { ambiguous.contains($0) }))

            let strength = PasswordGenerator.evaluateStrength(of: pwd)
            #expect(strength.level >= .strong)
        }
    }

    @Test("易记短语密码生成")
    func passphraseGenerator() {
        let options = PassphraseOptions(wordCount: 5, separator: "-", capitalizeWords: true, includeNumber: true)
        let phrase = PasswordGenerator.generatePassphrase(options: options)
        let parts = phrase.split(separator: "-")
        #expect(parts.count == 5)
        #expect(phrase.contains(where: { $0.isNumber }))
        #expect(parts.allSatisfy { $0.first?.isUppercase == true })
    }

    @Test("密码强度评估准确区分弱密码与极强密码")
    func strengthEvaluatorDetectsWeakAndStrongPasswords() {
        let weak1 = PasswordGenerator.evaluateStrength(of: "123456")
        #expect(weak1.level == .veryWeak)
        #expect(!weak1.warnings.isEmpty)

        let weak2 = PasswordGenerator.evaluateStrength(of: "password")
        #expect(weak2.level == .veryWeak)

        let strong = PasswordGenerator.evaluateStrength(of: "K9$mP!vQ4xR#wZ7nL2@t")
        #expect(strong.level == .veryStrong)
        #expect(strong.warnings.isEmpty)
    }

    // MARK: - RFC 6238 TOTP Tests

    @Test("RFC 6238 官方测试向量验证")
    func totpRFC6238OfficialTestVectors() {
        let secret = Data("12345678901234567890".utf8)
        let config = TOTPConfig(secret: secret, digits: 8, period: 30, algorithm: .sha1)

        let t1 = TOTPGenerator.generate(config: config, at: Date(timeIntervalSince1970: 59))
        #expect(t1.code == "94287082")

        let t2 = TOTPGenerator.generate(config: config, at: Date(timeIntervalSince1970: 1111111109))
        #expect(t2.code == "07081804")

        let t3 = TOTPGenerator.generate(config: config, at: Date(timeIntervalSince1970: 1234567890))
        #expect(t3.code == "89005924")
    }

    @Test("otpauth URI 解析与验证码生成")
    func totpOtpAuthURIParsing() throws {
        let uri = "otpauth://totp/GitHub:alice@example.com?secret=JBSWY3DPEHPK3PXP&issuer=GitHub&digits=6&period=30"
        let config = try #require(TOTPGenerator.parse(uri))
        #expect(config.digits == 6)
        #expect(config.period == 30)
        #expect(config.issuer == "GitHub")
        #expect(TOTPGenerator.generate(input: uri) != nil)
    }

    // MARK: - Security Audit & CSV Tests

    @Test("安全体检识别弱密码、重复密码和过期密码")
    func securityAuditorFindsWeakReusedAndAgedPasswords() {
        let oldDate = Date().addingTimeInterval(-200 * 86_400)
        let items = [
            VaultItem(title: "Weak Account", password: "password", passwordUpdatedAt: Date()),
            VaultItem(title: "Reused A", password: "SameComplex#Password99!", passwordUpdatedAt: Date()),
            VaultItem(title: "Reused B", password: "SameComplex#Password99!", passwordUpdatedAt: oldDate),
            VaultItem(title: "Healthy Account", password: "Unique#9xK!mP2$vL8@qR4", totpSecret: "JBSWY3DPEHPK3PXP", passwordUpdatedAt: Date())
        ]

        let report = SecurityAuditor.audit(items: items)
        #expect(report.totalAuditedPasswords == 4)
        #expect(report.weakItems.count == 1)
        #expect(report.reusedGroups.count == 1)
        #expect(report.reusedItemCount == 2)
        #expect(report.agedItems.count == 1)
        #expect(report.overallScore < 90)
    }

    @Test("CSV 导出与导入完整保留含逗号、引号和换行的数据")
    func csvExportAndImportRoundTrip() throws {
        let items = [
            VaultItem(
                title: "公司邮箱, 主账号",
                category: .login,
                username: "alice@corp.com",
                password: "P@ss\"word,123!",
                urls: ["https://mail.corp.com"],
                notes: "第一行备注\n第二行“引号”备注",
                totpSecret: "JBSWY3DPEHPK3PXP",
                tags: ["工作", "邮箱"]
            ),
            VaultItem(
                title: "OpenAI API Key",
                category: .apiKey,
                username: "org-1234",
                password: "sk-proj-secretkey",
                notes: "生产环境密钥",
                tags: ["开发"]
            )
        ]

        let csv = CSVTransfer.exportCSV(items: items)
        let imported = try CSVTransfer.importCSV(string: csv)

        #expect(imported.count == 2)
        #expect(imported[0].title == "公司邮箱, 主账号")
        #expect(imported[0].password == "P@ss\"word,123!")
        #expect(imported[0].notes == "第一行备注\n第二行“引号”备注")
        #expect(imported[0].tags == ["工作", "邮箱"])
        #expect(imported[1].category == .apiKey)
    }
}
