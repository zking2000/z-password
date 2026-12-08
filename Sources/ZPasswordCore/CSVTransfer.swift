import Foundation

public enum CSVTransferError: Error, LocalizedError, Sendable {
    case emptyFile
    case invalidEncoding

    public var errorDescription: String? {
        switch self {
        case .emptyFile: return "CSV 文件为空或没有可导入的数据行"
        case .invalidEncoding: return "无法以 UTF-8 解码该 CSV 文件"
        }
    }
}

/// RFC 4180 compliant CSV importer and exporter compatible with 1Password, Chrome, Bitwarden, and generic CSV files.
public enum CSVTransfer {
    public static func exportCSV(items: [VaultItem]) -> String {
        let headers = ["title", "category", "username", "password", "url", "totp", "tags", "notes"]
        var lines: [String] = [headers.joined(separator: ",")]

        for item in items where !item.isTrashed {
            let row = [
                escapeField(item.title),
                escapeField(item.category.rawValue),
                escapeField(item.username),
                escapeField(item.password),
                escapeField(item.urls.joined(separator: "; ")),
                escapeField(item.totpSecret),
                escapeField(item.tags.joined(separator: "; ")),
                escapeField(item.notes)
            ]
            lines.append(row.joined(separator: ","))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    public static func importCSV(data: Data) throws -> [VaultItem] {
        guard let content = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) else {
            throw CSVTransferError.invalidEncoding
        }
        return try importCSV(string: content)
    }

    public static func importCSV(string: String) throws -> [VaultItem] {
        // Strip UTF-8 BOM if present
        let cleaned = string.hasPrefix("\u{FEFF}") ? String(string.dropFirst()) : string
        let rows = parseCSVRows(cleaned)
        guard rows.count >= 2 else {
            throw CSVTransferError.emptyFile
        }

        let headerRow = rows[0].map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

        func findColumn(_ candidates: [String]) -> Int? {
            for candidate in candidates {
                if let idx = headerRow.firstIndex(of: candidate) {
                    return idx
                }
            }
            for candidate in candidates {
                if let idx = headerRow.firstIndex(where: { $0.contains(candidate) }) {
                    return idx
                }
            }
            return nil
        }

        let titleIdx = findColumn(["title", "name", "名称", "标题", "account", "service"])
        let categoryIdx = findColumn(["category", "type", "分类", "类型"])
        let usernameIdx = findColumn(["username", "login_username", "user", "email", "用户名", "账号", "邮箱"])
        let passwordIdx = findColumn(["password", "login_password", "pass", "secret", "密码"])
        let urlIdx = findColumn(["url", "urls", "login_uri", "website", "uri", "网址", "链接"])
        let totpIdx = findColumn(["totp", "login_totp", "otp", "2fa", "twofactor"])
        let tagsIdx = findColumn(["tags", "folder", "group", "标签", "分组"])
        let notesIdx = findColumn(["notes", "note", "description", "comment", "备注", "描述"])

        var imported: [VaultItem] = []
        let now = Date()

        for row in rows.dropFirst() {
            if row.allSatisfy({ $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                continue
            }

            func value(at index: Int?) -> String {
                guard let idx = index, idx < row.count else { return "" }
                return row[idx].trimmingCharacters(in: .whitespacesAndNewlines)
            }

            let rawTitle = value(at: titleIdx)
            let rawUsername = value(at: usernameIdx)
            let rawPassword = value(at: passwordIdx)
            let rawURL = value(at: urlIdx)
            let rawTOTP = value(at: totpIdx)
            let rawTags = value(at: tagsIdx)
            let rawNotes = value(at: notesIdx)
            let rawCategory = value(at: categoryIdx).lowercased()

            let urls = rawURL
                .split(whereSeparator: { $0 == ";" || $0 == "\n" })
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }

            let tags = rawTags
                .split(whereSeparator: { $0 == ";" || $0 == "," })
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }

            let title: String
            if !rawTitle.isEmpty {
                title = rawTitle
            } else if let firstURL = urls.first, !firstURL.isEmpty {
                title = firstURL
            } else if !rawUsername.isEmpty {
                title = rawUsername
            } else {
                title = "导入项目"
            }

            let category = parseCategory(rawCategory)

            let item = VaultItem(
                title: title,
                category: category,
                username: rawUsername,
                password: rawPassword,
                urls: urls,
                notes: rawNotes,
                totpSecret: rawTOTP,
                tags: tags,
                passwordUpdatedAt: now,
                createdAt: now,
                updatedAt: now
            )
            imported.append(item)
        }

        if imported.isEmpty {
            throw CSVTransferError.emptyFile
        }
        return imported
    }

    // MARK: - Helpers

    private static func parseCategory(_ raw: String) -> ItemCategory {
        if let exact = ItemCategory(rawValue: raw) {
            return exact
        }
        if raw.contains("card") || raw.contains("bank") || raw.contains("卡") {
            return .card
        }
        if raw.contains("note") || raw.contains("笔记") {
            return .secureNote
        }
        if raw.contains("api") || raw.contains("key") || raw.contains("license") || raw.contains("密钥") || raw.contains("令牌") {
            return .apiKey
        }
        if raw.contains("identity") || raw.contains("id") || raw.contains("身份") || raw.contains("证件") {
            return .identity
        }
        return .login
    }

    private static func escapeField(_ field: String) -> String {
        let needsQuotes = field.contains(",") || field.contains("\"") || field.contains("\n") || field.contains("\r")
        if !needsQuotes {
            return field
        }
        let escaped = field.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }

    private static func parseCSVRows(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var currentRow: [String] = []
        var currentField = ""
        var inQuotes = false
        let chars = Array(text)
        var i = 0

        while i < chars.count {
            let ch = chars[i]
            if inQuotes {
                if ch == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" {
                        currentField.append("\"")
                        i += 2
                        continue
                    } else {
                        inQuotes = false
                    }
                } else {
                    currentField.append(ch)
                }
            } else {
                if ch == "\"" && currentField.isEmpty {
                    inQuotes = true
                } else if ch == "," {
                    currentRow.append(currentField)
                    currentField = ""
                } else if ch == "\r\n" || ch == "\r" || ch == "\n" {
                    currentRow.append(currentField)
                    currentField = ""
                    rows.append(currentRow)
                    currentRow = []
                } else {
                    currentField.append(ch)
                }
            }
            i += 1
        }

        if !currentField.isEmpty || !currentRow.isEmpty {
            currentRow.append(currentField)
            rows.append(currentRow)
        }
        return rows
    }
}
