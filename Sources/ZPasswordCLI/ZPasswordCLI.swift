import Darwin
import Foundation
import ZPasswordCore

@main
struct ZPasswordCLI {
    static let version = "1.1.0"

    static func main() {
        do {
            let parsed = try CLIParser.parse(CommandLine.arguments)
            let code = try execute(parsed)
            exit(code)
        } catch {
            CLIIO.writeStderr("Error: \(error.localizedDescription)")
            exit(1)
        }
    }

    // MARK: - Command Dispatch

    private static func execute(_ cmd: ParsedCommand) throws -> Int32 {
        switch cmd.command {
        case "version":
            CLIIO.writeStdout("zp \(version)")
            return 0
        case "help":
            printHelp(topic: cmd.positionals.first)
            return 0
        case "init":
            try handleInit(cmd)
            return 0
        case "generate", "gen":
            try handleGenerate(cmd)
            return 0
        case "list", "ls":
            try handleList(cmd)
            return 0
        case "get":
            try handleGet(cmd)
            return 0
        case "totp":
            try handleTOTP(cmd)
            return 0
        case "add":
            try handleAdd(cmd)
            return 0
        case "update":
            try handleUpdate(cmd)
            return 0
        case "delete", "rm":
            try handleDelete(cmd)
            return 0
        case "audit":
            try handleAudit(cmd)
            return 0
        case "run":
            return try handleRun(cmd)
        case "export":
            try handleExport(cmd)
            return 0
        case "import":
            try handleImport(cmd)
            return 0
        default:
            throw CLIError.usage("Unknown command '\(cmd.command)'. Run 'zp help' to see available commands.")
        }
    }

    // MARK: - Vault Resolution & Unlocking

    private static func resolveStorage(_ cmd: ParsedCommand) -> VaultStorage {
        let rawPath = cmd.option("--vault", "-v") ?? ProcessInfo.processInfo.environment["ZP_VAULT_PATH"]
        guard let rawPath, !rawPath.isEmpty else {
            return VaultStorage()
        }
        let expanded = (rawPath as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded)
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
            return VaultStorage(baseDirectory: url)
        }
        if url.pathExtension == "zpvault" {
            return VaultStorage(vaultFileURL: url)
        }
        return VaultStorage(baseDirectory: url)
    }

    private static func unlockVault(_ cmd: ParsedCommand, storage: VaultStorage) throws -> (VaultData, VaultKeySession) {
        let envelope = try storage.loadEnvelope()
        let isDefaultVault = (cmd.option("--vault", "-v") == nil && ProcessInfo.processInfo.environment["ZP_VAULT_PATH"] == nil)

        // 1. Explicit --biometric or automatic Touch ID on default vault when no env/stdin password provided
        let hasEnvPassword = !(ProcessInfo.processInfo.environment["ZP_MASTER_PASSWORD"] ?? "").isEmpty
        if cmd.hasFlag("--biometric") {
            let vek = try CLIBiometricBridge.unlockVEKWithTouchID()
            return try CryptoEngine.unlockVaultWithVEK(envelope: envelope, vekBytes: vek)
        }
        if isDefaultVault && !cmd.hasFlag("--password-stdin") && !hasEnvPassword && CLIBiometricBridge.isAvailable {
            if let vek = try? CLIBiometricBridge.unlockVEKWithTouchID() {
                if let unlocked = try? CryptoEngine.unlockVaultWithVEK(envelope: envelope, vekBytes: vek) {
                    return unlocked
                }
            }
        }

        // 2. Master password via stdin, environment variable, or hidden TTY prompt
        let masterPassword = try obtainMasterPassword(cmd, prompt: "Master password: ")
        return try CryptoEngine.unlockVault(envelope: envelope, masterPassword: masterPassword)
    }

    private static func obtainMasterPassword(_ cmd: ParsedCommand, prompt: String) throws -> String {
        if cmd.hasFlag("--password-stdin") {
            guard let pw = CLIIO.readLineFromStdin(), !pw.isEmpty else {
                throw CLIError.authFailed("Failed to read master password from stdin.")
            }
            return pw
        }
        if let envPW = ProcessInfo.processInfo.environment["ZP_MASTER_PASSWORD"], !envPW.isEmpty {
            return envPW
        }
        guard let pw = CLIIO.readHiddenPassword(prompt: prompt), !pw.isEmpty else {
            throw CLIError.authFailed("Master password cannot be empty.")
        }
        return pw
    }

    private static func saveVault(_ vault: VaultData, session: VaultKeySession, storage: VaultStorage) throws {
        let envelope = try CryptoEngine.sealVault(vault: vault, session: session)
        try storage.saveEnvelope(
            envelope,
            createRollingBackup: true,
            maxRollingBackups: vault.settings.maxRollingBackups
        )
    }

    // MARK: - Item Lookup Helper

    private static func findItem(in vault: VaultData, query: String, includeTrashed: Bool = false) throws -> VaultItem {
        let pool = includeTrashed ? vault.items : vault.activeItems

        if let uuid = UUID(uuidString: query), let exactID = pool.first(where: { $0.id == uuid }) {
            return exactID
        }

        let exactMatches = pool.filter { $0.title.caseInsensitiveCompare(query) == .orderedSame }
        if exactMatches.count == 1 {
            return exactMatches[0]
        }
        if exactMatches.count > 1 {
            throw CLIError.ambiguousMatch(query, exactMatches.map { "\($0.title) (\($0.id.uuidString))" })
        }

        let partial = pool.filter { $0.title.localizedCaseInsensitiveContains(query) }
        if partial.count == 1 {
            return partial[0]
        }
        if partial.count > 1 {
            throw CLIError.ambiguousMatch(query, partial.map { $0.title })
        }

        throw CLIError.notFound("No vault item found matching '\(query)'.")
    }

    private static func parseCategory(_ raw: String?) -> ItemCategory {
        guard let raw = raw?.lowercased(), !raw.isEmpty else { return .login }
        if let exact = ItemCategory(rawValue: raw) { return exact }
        switch raw {
        case "login", "web", "website": return .login
        case "card", "bank", "payment": return .card
        case "note", "notes", "securenote": return .secureNote
        case "api", "apikey", "key", "token", "license": return .apiKey
        case "id", "identity": return .identity
        default: return .login
        }
    }

    // MARK: - Subcommand: init

    private static func handleInit(_ cmd: ParsedCommand) throws {
        let storage = resolveStorage(cmd)
        if storage.vaultExists && !cmd.hasFlag("--force") {
            throw CLIError.usage("Vault already exists at \(storage.vaultFileURL.path). Pass --force to overwrite.")
        }

        let vaultName = cmd.option("--name") ?? "我的密码库"
        let password = try obtainMasterPassword(cmd, prompt: "New master password (min 8 chars): ")
        guard password.count >= 8 else {
            throw CLIError.usage("Master password must be at least 8 characters long.")
        }

        if !cmd.hasFlag("--password-stdin") && (ProcessInfo.processInfo.environment["ZP_MASTER_PASSWORD"] ?? "").isEmpty {
            let confirm = CLIIO.readHiddenPassword(prompt: "Confirm master password: ")
            guard confirm == password else {
                throw CLIError.usage("Master passwords do not match.")
            }
        }

        let iterations: UInt32
        if let customIter = cmd.option("--iterations").flatMap(UInt32.init), customIter >= 10_000 {
            iterations = customIter
        } else {
            iterations = EncryptedVaultEnvelope.defaultKdfIterations
        }

        let vault = VaultData(vaultName: vaultName)
        let (envelope, session) = try CryptoEngine.createVaultEnvelope(
            vault: vault,
            masterPassword: password,
            iterations: iterations
        )
        defer { session.zeroize() }

        try storage.saveEnvelope(envelope, createRollingBackup: false)

        if cmd.hasFlag("--json") {
            struct InitOut: Encodable {
                let vaultId: UUID
                let vaultName: String
                let path: String
            }
            try CLIIO.writeJSON(InitOut(vaultId: vault.vaultId, vaultName: vault.vaultName, path: storage.vaultFileURL.path))
        } else {
            CLIIO.writeStdout("Initialized AES-256-GCM vault '\(vault.vaultName)' at \(storage.vaultFileURL.path)")
        }
    }

    // MARK: - Subcommand: generate

    private static func handleGenerate(_ cmd: ParsedCommand) throws {
        let modeStr = (cmd.option("--mode", "-m") ?? "random").lowercased()
        let password: String

        if modeStr == "passphrase" || modeStr == "phrase" {
            let words = cmd.option("--words", "-w").flatMap(Int.init) ?? 5
            let sep = cmd.option("--separator") ?? "-"
            let opts = PassphraseOptions(
                wordCount: words,
                separator: sep,
                capitalizeWords: !cmd.hasFlag("--no-capitalize"),
                includeNumber: !cmd.hasFlag("--no-digits")
            )
            password = PasswordGenerator.generatePassphrase(options: opts)
        } else {
            let length = cmd.option("--length", "-l").flatMap(Int.init) ?? 20
            let opts = RandomPasswordOptions(
                length: length,
                includeUppercase: !cmd.hasFlag("--no-upper"),
                includeLowercase: !cmd.hasFlag("--no-lower"),
                includeDigits: !cmd.hasFlag("--no-digits"),
                includeSymbols: !cmd.hasFlag("--no-symbols"),
                excludeAmbiguous: !cmd.hasFlag("--allow-ambiguous")
            )
            password = PasswordGenerator.generateRandom(options: opts)
        }

        let report = PasswordGenerator.evaluateStrength(of: password)

        if cmd.hasFlag("--copy") {
            CLIIO.copySecretToClipboard(password)
            CLIIO.writeStderr("Copied generated password to clipboard (concealed).")
        }

        var savedItemID: UUID?
        if let saveTitle = cmd.option("--save") {
            let storage = resolveStorage(cmd)
            var (vault, session) = try unlockVault(cmd, storage: storage)
            defer { session.zeroize() }

            let now = Date()
            let newItem = VaultItem(
                title: saveTitle,
                category: parseCategory(cmd.option("--category", "-c")),
                username: cmd.option("--username", "-u") ?? "",
                password: password,
                urls: cmd.multiOption("--url"),
                notes: cmd.option("--notes", "-n") ?? "",
                tags: cmd.multiOption("--tag"),
                isFavorite: cmd.hasFlag("--favorite"),
                passwordUpdatedAt: now,
                createdAt: now,
                updatedAt: now
            )
            vault.items.insert(newItem, at: 0)
            vault.updatedAt = now
            try saveVault(vault, session: session, storage: storage)
            savedItemID = newItem.id
            CLIIO.writeStderr("Saved generated password to vault item '\(saveTitle)' (\(newItem.id.uuidString)).")
        }

        if cmd.hasFlag("--json") {
            struct GenOut: Encodable {
                let password: String
                let strength: String
                let entropyBits: Double
                let crackTime: String
                let savedItemId: UUID?
            }
            try CLIIO.writeJSON(GenOut(
                password: password,
                strength: report.level.displayName,
                entropyBits: report.entropyBits,
                crackTime: report.crackTimeDescription,
                savedItemId: savedItemID
            ))
        } else {
            CLIIO.writeStdout(password)
        }
    }

    // MARK: - Subcommand: list

    private static func handleList(_ cmd: ParsedCommand) throws {
        let storage = resolveStorage(cmd)
        let (vault, session) = try unlockVault(cmd, storage: storage)
        defer { session.zeroize() }

        var items = cmd.hasFlag("--trash") ? vault.trashedItems : vault.activeItems

        if let catRaw = cmd.option("--category", "-c") {
            let cat = parseCategory(catRaw)
            items = items.filter { $0.category == cat }
        }
        if let tag = cmd.option("--tag") {
            items = items.filter { $0.tags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) }
        }
        if cmd.hasFlag("--favorites") {
            items = items.filter { $0.isFavorite }
        }
        if let search = cmd.option("--search", "-s") {
            items = items.filter { $0.matches(query: search) }
        }

        items = ItemSortOrder.updatedDescending.sort(items)

        if cmd.hasFlag("--json") {
            struct Summary: Encodable {
                let id: UUID
                let title: String
                let category: String
                let username: String
                let urls: [String]
                let tags: [String]
                let isFavorite: Bool
                let hasTOTP: Bool
                let updatedAt: Date
            }
            let summaries = items.map {
                Summary(
                    id: $0.id,
                    title: $0.title,
                    category: $0.category.rawValue,
                    username: $0.username,
                    urls: $0.urls,
                    tags: $0.tags,
                    isFavorite: $0.isFavorite,
                    hasTOTP: !$0.totpSecret.isEmpty,
                    updatedAt: $0.updatedAt
                )
            }
            try CLIIO.writeJSON(summaries)
        } else {
            if items.isEmpty {
                CLIIO.writeStderr("No matching items.")
                return
            }
            for item in items {
                let star = item.isFavorite ? "★" : " "
                let totpTag = item.totpSecret.isEmpty ? "" : " [2FA]"
                let tagsStr = item.tags.isEmpty ? "" : " (\(item.tags.map { "#\($0)" }.joined(separator: " ")))"
                CLIIO.writeStdout("\(star) [\(item.category.rawValue)] \(item.title)  |  \(item.username.isEmpty ? "-" : item.username)\(totpTag)\(tagsStr)  |  \(item.id.uuidString)")
            }
        }
    }

    // MARK: - Subcommand: get

    private static func handleGet(_ cmd: ParsedCommand) throws {
        guard let query = cmd.positionals.first else {
            throw CLIError.usage("Usage: zp get <title-or-id> [--field <name>] [--reveal] [--copy] [--json]")
        }
        let storage = resolveStorage(cmd)
        let (vault, session) = try unlockVault(cmd, storage: storage)
        defer { session.zeroize() }

        let item = try findItem(in: vault, query: query, includeTrashed: cmd.hasFlag("--trash"))

        if let fieldName = cmd.option("--field", "-f") {
            let value = try extractField(fieldName, from: item)
            if cmd.hasFlag("--copy") {
                CLIIO.copySecretToClipboard(value)
                CLIIO.writeStderr("Copied '\(fieldName)' of '\(item.title)' to clipboard (concealed).")
            }
            CLIIO.writeStdout(value)
            return
        }

        if cmd.hasFlag("--copy") {
            CLIIO.copySecretToClipboard(item.password)
            CLIIO.writeStderr("Copied password of '\(item.title)' to clipboard (concealed).")
        }

        if cmd.hasFlag("--json") {
            try CLIIO.writeJSON(item)
            return
        }

        let reveal = cmd.hasFlag("--reveal")
        CLIIO.writeStdout("Title:      \(item.title)")
        CLIIO.writeStdout("ID:         \(item.id.uuidString)")
        CLIIO.writeStdout("Category:   \(item.category.displayName) (\(item.category.rawValue))")
        if !item.username.isEmpty {
            CLIIO.writeStdout("Username:   \(item.username)")
        }
        if !item.password.isEmpty {
            let pwDisplay = reveal ? item.password : String(repeating: "•", count: min(max(item.password.count, 8), 16))
            CLIIO.writeStdout("Password:   \(pwDisplay)")
        }
        if !item.totpSecret.isEmpty, let code = TOTPGenerator.generate(input: item.totpSecret) {
            CLIIO.writeStdout("TOTP:       \(code.formattedCode) (\(code.secondsRemaining)s remaining)")
        }
        if !item.urls.isEmpty {
            CLIIO.writeStdout("URLs:       \(item.urls.joined(separator: ", "))")
        }
        if !item.tags.isEmpty {
            CLIIO.writeStdout("Tags:       \(item.tags.joined(separator: ", "))")
        }
        for field in item.customFields {
            let val = (field.type == .concealed && !reveal) ? "••••••••" : field.value
            CLIIO.writeStdout("Field[\(field.label)]: \(val)")
        }
        if !item.notes.isEmpty {
            CLIIO.writeStdout("Notes:\n\(item.notes)")
        }
    }

    private static func extractField(_ fieldName: String, from item: VaultItem) throws -> String {
        switch fieldName.lowercased() {
        case "password", "pass", "secret":
            return item.password
        case "username", "user", "account":
            return item.username
        case "title", "name":
            return item.title
        case "url", "uri":
            return item.primaryURL ?? ""
        case "notes", "note":
            return item.notes
        case "totp", "otp", "2fa":
            guard let totp = TOTPGenerator.generate(input: item.totpSecret) else {
                throw CLIError.notFound("Item '\(item.title)' does not have a valid TOTP secret.")
            }
            return totp.code
        default:
            if let custom = item.customFields.first(where: { $0.label.caseInsensitiveCompare(fieldName) == .orderedSame }) {
                return custom.value
            }
            throw CLIError.notFound("Field '\(fieldName)' not found on item '\(item.title)'.")
        }
    }

    // MARK: - Subcommand: totp

    private static func handleTOTP(_ cmd: ParsedCommand) throws {
        guard let query = cmd.positionals.first else {
            throw CLIError.usage("Usage: zp totp <title-or-id> [--copy] [--json]")
        }
        let storage = resolveStorage(cmd)
        let (vault, session) = try unlockVault(cmd, storage: storage)
        defer { session.zeroize() }

        let item = try findItem(in: vault, query: query)
        guard let totp = TOTPGenerator.generate(input: item.totpSecret) else {
            throw CLIError.notFound("Item '\(item.title)' has no valid TOTP secret.")
        }

        if cmd.hasFlag("--copy") {
            CLIIO.copySecretToClipboard(totp.code)
            CLIIO.writeStderr("Copied TOTP code to clipboard (concealed).")
        }

        if cmd.hasFlag("--json") {
            struct TOTPOut: Encodable {
                let item: String
                let code: String
                let formatted: String
                let secondsRemaining: Int
                let period: Int
            }
            try CLIIO.writeJSON(TOTPOut(
                item: item.title,
                code: totp.code,
                formatted: totp.formattedCode,
                secondsRemaining: totp.secondsRemaining,
                period: totp.period
            ))
        } else {
            CLIIO.writeStdout(totp.code)
        }
    }

    // MARK: - Subcommand: add

    private static func handleAdd(_ cmd: ParsedCommand) throws {
        guard let title = cmd.option("--title", "-t") ?? cmd.positionals.first, !title.isEmpty else {
            throw CLIError.usage("Usage: zp add --title <name> [--category <cat>] [--username <u>] [--generate | --item-password-stdin] [--url <url>] [--totp <secret>] [--notes <text>] [--tag <tag>]... [--field key=value]...")
        }

        let storage = resolveStorage(cmd)
        var (vault, session) = try unlockVault(cmd, storage: storage)
        defer { session.zeroize() }

        let itemPassword: String
        if cmd.hasFlag("--generate") {
            let length = cmd.option("--length", "-l").flatMap(Int.init) ?? 20
            itemPassword = PasswordGenerator.generateRandom(options: RandomPasswordOptions(length: length))
        } else if let envItemPW = ProcessInfo.processInfo.environment["ZP_ITEM_PASSWORD"] {
            itemPassword = envItemPW
        } else if !cmd.hasFlag("--no-password") {
            itemPassword = CLIIO.readHiddenPassword(prompt: "Item password (leave empty for none): ") ?? ""
        } else {
            itemPassword = ""
        }

        let customFields = cmd.multiOption("--field", "-f").compactMap { raw -> CustomField? in
            guard let eq = raw.firstIndex(of: "=") else { return nil }
            let k = String(raw[..<eq]).trimmingCharacters(in: .whitespaces)
            let v = String(raw[raw.index(after: eq)...])
            return CustomField(label: k, value: v, type: .text)
        }

        let now = Date()
        let item = VaultItem(
            title: title,
            category: parseCategory(cmd.option("--category", "-c")),
            username: cmd.option("--username", "-u") ?? "",
            password: itemPassword,
            urls: cmd.multiOption("--url"),
            notes: cmd.option("--notes", "-n") ?? "",
            totpSecret: cmd.option("--totp") ?? "",
            tags: cmd.multiOption("--tag"),
            customFields: customFields,
            isFavorite: cmd.hasFlag("--favorite"),
            passwordUpdatedAt: now,
            createdAt: now,
            updatedAt: now
        )

        vault.items.insert(item, at: 0)
        vault.updatedAt = now
        try saveVault(vault, session: session, storage: storage)

        if cmd.hasFlag("--json") {
            try CLIIO.writeJSON(item)
        } else {
            CLIIO.writeStdout("Created item '\(item.title)' (\(item.id.uuidString))")
        }
    }

    // MARK: - Subcommand: update

    private static func handleUpdate(_ cmd: ParsedCommand) throws {
        guard let query = cmd.positionals.first else {
            throw CLIError.usage("Usage: zp update <title-or-id> [--title <new>] [--username <u>] [--generate] [--url <url>] [--totp <secret>] [--notes <text>] [--tag <t>]...")
        }

        let storage = resolveStorage(cmd)
        var (vault, session) = try unlockVault(cmd, storage: storage)
        defer { session.zeroize() }

        let target = try findItem(in: vault, query: query)
        guard let idx = vault.items.firstIndex(where: { $0.id == target.id }) else {
            throw CLIError.notFound("Item not found.")
        }

        var updated = vault.items[idx]
        let previousPassword = updated.password
        let now = Date()

        if let newTitle = cmd.option("--title", "-t") { updated.title = newTitle }
        if let newCat = cmd.option("--category", "-c") { updated.category = parseCategory(newCat) }
        if let newUser = cmd.option("--username", "-u") { updated.username = newUser }
        if let newNotes = cmd.option("--notes", "-n") { updated.notes = newNotes }
        if let newTOTP = cmd.option("--totp") { updated.totpSecret = newTOTP }

        let newURLs = cmd.multiOption("--url")
        if !newURLs.isEmpty { updated.urls = newURLs }

        let newTags = cmd.multiOption("--tag")
        if !newTags.isEmpty { updated.tags = newTags }

        if let favStr = cmd.option("--favorite")?.lowercased() {
            updated.isFavorite = (favStr == "true" || favStr == "1" || favStr == "yes")
        }

        if cmd.hasFlag("--generate") {
            let length = cmd.option("--length", "-l").flatMap(Int.init) ?? 20
            updated.password = PasswordGenerator.generateRandom(options: RandomPasswordOptions(length: length))
        } else if let envItemPW = ProcessInfo.processInfo.environment["ZP_ITEM_PASSWORD"] {
            updated.password = envItemPW
        }

        if updated.password != previousPassword && !previousPassword.isEmpty {
            updated.passwordHistory.insert(PasswordHistoryEntry(password: previousPassword, changedAt: now), at: 0)
            if updated.passwordHistory.count > 20 {
                updated.passwordHistory = Array(updated.passwordHistory.prefix(20))
            }
            updated.passwordUpdatedAt = now
        }

        updated.updatedAt = now
        vault.items[idx] = updated
        vault.updatedAt = now
        try saveVault(vault, session: session, storage: storage)

        if cmd.hasFlag("--json") {
            try CLIIO.writeJSON(updated)
        } else {
            CLIIO.writeStdout("Updated item '\(updated.title)' (\(updated.id.uuidString))")
        }
    }

    // MARK: - Subcommand: delete

    private static func handleDelete(_ cmd: ParsedCommand) throws {
        guard let query = cmd.positionals.first else {
            throw CLIError.usage("Usage: zp delete <title-or-id> [--permanent]")
        }

        let storage = resolveStorage(cmd)
        var (vault, session) = try unlockVault(cmd, storage: storage)
        defer { session.zeroize() }

        let target = try findItem(in: vault, query: query, includeTrashed: cmd.hasFlag("--permanent"))
        if cmd.hasFlag("--permanent") {
            vault.items.removeAll { $0.id == target.id }
            vault.updatedAt = Date()
            try saveVault(vault, session: session, storage: storage)
            CLIIO.writeStdout("Permanently deleted '\(target.title)'.")
        } else if let idx = vault.items.firstIndex(where: { $0.id == target.id }) {
            vault.items[idx].trashedAt = Date()
            vault.items[idx].updatedAt = Date()
            vault.updatedAt = Date()
            try saveVault(vault, session: session, storage: storage)
            CLIIO.writeStdout("Moved '\(target.title)' to Trash.")
        }
    }

    // MARK: - Subcommand: audit

    private static func handleAudit(_ cmd: ParsedCommand) throws {
        let storage = resolveStorage(cmd)
        let (vault, session) = try unlockVault(cmd, storage: storage)
        defer { session.zeroize() }

        let report = SecurityAuditor.audit(items: vault.items)

        if cmd.hasFlag("--json") {
            struct AuditOut: Encodable {
                let score: Int
                let summary: String
                let totalAuditedPasswords: Int
                let weakItems: [String]
                let reusedGroups: [[String]]
                let agedItems: [String]
                let loginsWithout2FA: [String]
            }
            try CLIIO.writeJSON(AuditOut(
                score: report.overallScore,
                summary: report.summaryLabel,
                totalAuditedPasswords: report.totalAuditedPasswords,
                weakItems: report.weakItems.map(\.title),
                reusedGroups: report.reusedGroups.map { $0.map(\.title) },
                agedItems: report.agedItems.map(\.title),
                loginsWithout2FA: report.loginsWithout2FA.map(\.title)
            ))
        } else {
            CLIIO.writeStdout("Watchtower Security Score: \(report.overallScore)/100 (\(report.summaryLabel))")
            CLIIO.writeStdout("Audited Passwords:         \(report.totalAuditedPasswords)")
            CLIIO.writeStdout("Weak Passwords:            \(report.weakItems.count)")
            CLIIO.writeStdout("Reused Passwords:          \(report.reusedItemCount) across \(report.reusedGroups.count) group(s)")
            CLIIO.writeStdout("Aged (>180 days):          \(report.agedItems.count)")
            CLIIO.writeStdout("Logins Missing 2FA:        \(report.loginsWithout2FA.count)")
        }
    }

    // MARK: - Subcommand: run (Zero-Disk Secret Injection)

    private static func handleRun(_ cmd: ParsedCommand) throws -> Int32 {
        let execArgs = cmd.passthroughArgs.isEmpty ? cmd.positionals : cmd.passthroughArgs
        guard let executable = execArgs.first else {
            throw CLIError.usage("Usage: zp run [--tag <allowed-tag>] [--map ENV_VAR=ItemTitle[:field]]... -- <command> [args...]")
        }

        let storage = resolveStorage(cmd)
        let (vault, session) = try unlockVault(cmd, storage: storage)
        defer { session.zeroize() }

        // Optional scope filter: restrict secret lookup to items carrying --tag (principle of least privilege)
        let allowedTag = cmd.option("--tag")
        let scopedVault: VaultData
        if let allowedTag {
            var filtered = vault
            filtered.items = vault.activeItems.filter {
                $0.tags.contains(where: { $0.caseInsensitiveCompare(allowedTag) == .orderedSame })
            }
            scopedVault = filtered
        } else {
            scopedVault = vault
        }

        var childEnv = ProcessInfo.processInfo.environment
        // Never leak the master password env var into the child process!
        childEnv.removeValue(forKey: "ZP_MASTER_PASSWORD")
        childEnv.removeValue(forKey: "ZP_ITEM_PASSWORD")

        // 1. Resolve any `zp://ItemTitle/field` references already present in env vars
        for (envKey, envVal) in childEnv where envVal.hasPrefix("zp://") {
            let ref = String(envVal.dropFirst("zp://".count))
            let parts = ref.split(separator: "/", maxSplits: 1).map(String.init)
            let itemQuery = parts[0]
            let field = parts.count > 1 ? parts[1] : "password"
            let item = try findItem(in: scopedVault, query: itemQuery)
            childEnv[envKey] = try extractField(field, from: item)
        }

        // 2. Apply explicit --map ENV_VAR=ItemTitle[:field] mappings
        for mapping in cmd.multiOption("--map") {
            guard let eq = mapping.firstIndex(of: "=") else {
                throw CLIError.usage("Invalid --map syntax '\(mapping)'. Expected ENV_VAR=ItemTitle[:field].")
            }
            let envKey = String(mapping[..<eq]).trimmingCharacters(in: .whitespaces)
            let spec = String(mapping[mapping.index(after: eq)...])
            let parts = spec.split(separator: ":", maxSplits: 1).map(String.init)
            let itemQuery = parts[0]
            let field = parts.count > 1 ? parts[1] : "password"
            let item = try findItem(in: scopedVault, query: itemQuery)
            childEnv[envKey] = try extractField(field, from: item)
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [executable] + Array(execArgs.dropFirst())
        process.environment = childEnv
        process.standardInput = FileHandle.standardInput
        process.standardOutput = FileHandle.standardOutput
        process.standardError = FileHandle.standardError

        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }

    // MARK: - Subcommand: export / import

    private static func handleExport(_ cmd: ParsedCommand) throws {
        guard let outputPath = cmd.option("--output", "-o") else {
            throw CLIError.usage("Usage: zp export --format zpvault|csv --output <path>")
        }
        let format = (cmd.option("--format") ?? "zpvault").lowercased()
        let outURL = URL(fileURLWithPath: (outputPath as NSString).expandingTildeInPath)

        let storage = resolveStorage(cmd)
        let (vault, session) = try unlockVault(cmd, storage: storage)
        defer { session.zeroize() }

        switch format {
        case "zpvault":
            let envelope = try CryptoEngine.sealVault(vault: vault, session: session)
            try storage.exportEnvelope(envelope, to: outURL)
            CLIIO.writeStdout("Exported encrypted backup to \(outURL.path)")
        case "csv":
            let csv = CSVTransfer.exportCSV(items: vault.items)
            try csv.write(to: outURL, atomically: true, encoding: .utf8)
            CLIIO.writeStdout("Exported plaintext CSV to \(outURL.path) (remember to delete after migration!)")
        default:
            throw CLIError.usage("Unsupported export format '\(format)'. Use 'zpvault' or 'csv'.")
        }
    }

    private static func handleImport(_ cmd: ParsedCommand) throws {
        guard let inputPath = cmd.option("--input", "-i") else {
            throw CLIError.usage("Usage: zp import --format csv --input <path>")
        }
        let format = (cmd.option("--format") ?? "csv").lowercased()
        guard format == "csv" else {
            throw CLIError.usage("Unsupported import format '\(format)'. Currently supported: 'csv'.")
        }

        let inURL = URL(fileURLWithPath: (inputPath as NSString).expandingTildeInPath)
        let data = try Data(contentsOf: inURL)
        let imported = try CSVTransfer.importCSV(data: data)

        let storage = resolveStorage(cmd)
        var (vault, session) = try unlockVault(cmd, storage: storage)
        defer { session.zeroize() }

        vault.items.insert(contentsOf: imported, at: 0)
        vault.updatedAt = Date()
        try saveVault(vault, session: session, storage: storage)
        CLIIO.writeStdout("Imported \(imported.count) items into vault.")
    }

    // MARK: - Help

    private static func printHelp(topic: String?) {
        CLIIO.writeStdout("""
        zp \(version) — Command-Line Interface for z-password (macOS)

        USAGE:
          zp <command> [options]

        COMMANDS:
          init        Create a new AES-256-GCM encrypted vault
          list        List vault items (supports --category, --tag, --favorites, --search, --json)
          get         Read an item or single field (--field password|username|url|notes|totp|<custom>)
          totp        Generate live 6-digit RFC 6238 TOTP code for an item
          add         Create a new vault item (--generate or ZP_ITEM_PASSWORD / interactive prompt)
          update      Update an existing item (auto-archives previous password to history)
          delete      Move an item to Trash (or --permanent to permanently delete)
          generate    Generate random strong passwords or Diceware passphrases (--save <title> optional)
          audit       Run Watchtower password health audit
          run         Inject secrets into a child process environment without writing to disk
          export      Export encrypted .zpvault backup or plaintext CSV
          import      Import items from CSV (1Password / Chrome / Bitwarden compatible)
          version     Show zp version

        GLOBAL OPTIONS:
          --vault, -v <path>   Use a custom .zpvault file or directory (or set ZP_VAULT_PATH)
          --biometric          Unlock using Touch ID (requires Touch ID enabled in z-password.app)
          --password-stdin     Read master password from stdin (or set ZP_MASTER_PASSWORD)
          --json               Output machine-readable JSON

        EXAMPLES:
          zp generate --length 24 --copy
          zp generate --mode passphrase --words 5 --save "Prod DB" --tag automation
          zp list --tag automation --json
          TOKEN=$(zp get "OpenAI API" --field password)
          zp totp "GitHub 开发者主账号" --copy
          zp run --tag automation --map API_KEY="OpenAI API:password" -- ./deploy.sh
          API_KEY="zp://OpenAI API/password" zp run --tag automation -- python3 sync.py
        """)
    }
}
