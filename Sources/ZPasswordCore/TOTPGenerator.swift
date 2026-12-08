import CryptoKit
import Foundation

public enum TOTPAlgorithm: String, Codable, Sendable {
    case sha1 = "SHA1"
    case sha256 = "SHA256"
    case sha512 = "SHA512"
}

public struct TOTPConfig: Equatable, Sendable {
    public let secret: Data
    public let digits: Int
    public let period: Int
    public let algorithm: TOTPAlgorithm
    public let issuer: String?
    public let account: String?

    public init(
        secret: Data,
        digits: Int = 6,
        period: Int = 30,
        algorithm: TOTPAlgorithm = .sha1,
        issuer: String? = nil,
        account: String? = nil
    ) {
        self.secret = secret
        self.digits = digits
        self.period = max(period, 1)
        self.algorithm = algorithm
        self.issuer = issuer
        self.account = account
    }
}

public struct TOTPCode: Equatable, Sendable {
    public let code: String
    public let formattedCode: String
    public let secondsRemaining: Int
    public let period: Int

    public var progress: Double {
        Double(secondsRemaining) / Double(max(period, 1))
    }
}

public enum TOTPGenerator {
    /// Parses either a raw Base32 secret (with optional spaces/dashes) or a full `otpauth://totp/...` URI.
    public static func parse(_ input: String) -> TOTPConfig? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.lowercased().hasPrefix("otpauth://") {
            guard let components = URLComponents(string: trimmed),
                  components.host?.lowercased() == "totp",
                  let queryItems = components.queryItems,
                  let secretStr = queryItems.first(where: { $0.name.lowercased() == "secret" })?.value,
                  let secretData = decodeBase32(secretStr)
            else {
                return nil
            }

            let digits = queryItems.first(where: { $0.name.lowercased() == "digits" })?.value.flatMap(Int.init) ?? 6
            let period = queryItems.first(where: { $0.name.lowercased() == "period" })?.value.flatMap(Int.init) ?? 30
            let algoStr = queryItems.first(where: { $0.name.lowercased() == "algorithm" })?.value?.uppercased() ?? "SHA1"
            let algorithm = TOTPAlgorithm(rawValue: algoStr) ?? .sha1
            let issuer = queryItems.first(where: { $0.name.lowercased() == "issuer" })?.value
            let label = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

            return TOTPConfig(
                secret: secretData,
                digits: (6...8).contains(digits) ? digits : 6,
                period: period > 0 ? period : 30,
                algorithm: algorithm,
                issuer: issuer,
                account: label.isEmpty ? nil : label
            )
        } else {
            guard let secretData = decodeBase32(trimmed) else { return nil }
            return TOTPConfig(secret: secretData)
        }
    }

    /// Generates an RFC 6238 TOTP code at the specified timestamp.
    public static func generate(input: String, at date: Date = Date()) -> TOTPCode? {
        guard let config = parse(input) else { return nil }
        return generate(config: config, at: date)
    }

    public static func generate(config: TOTPConfig, at date: Date = Date()) -> TOTPCode {
        let epochSeconds = Int64(floor(date.timeIntervalSince1970))
        let period = Int64(config.period)
        let counter = UInt64(max(0, epochSeconds / period))
        let elapsed = Int(epochSeconds % period)
        let remaining = Int(period) - (elapsed >= 0 ? elapsed : elapsed + Int(period))

        var bigEndianCounter = counter.bigEndian
        let counterData = Data(bytes: &bigEndianCounter, count: MemoryLayout<UInt64>.size)
        let key = SymmetricKey(data: config.secret)

        let hmacBytes: [UInt8]
        switch config.algorithm {
        case .sha1:
            let mac = HMAC<Insecure.SHA1>.authenticationCode(for: counterData, using: key)
            hmacBytes = Array(mac)
        case .sha256:
            let mac = HMAC<SHA256>.authenticationCode(for: counterData, using: key)
            hmacBytes = Array(mac)
        case .sha512:
            let mac = HMAC<SHA512>.authenticationCode(for: counterData, using: key)
            hmacBytes = Array(mac)
        }

        let offset = Int(hmacBytes[hmacBytes.count - 1] & 0x0f)
        let truncated =
            ((UInt32(hmacBytes[offset]) & 0x7f) << 24) |
            ((UInt32(hmacBytes[offset + 1]) & 0xff) << 16) |
            ((UInt32(hmacBytes[offset + 2]) & 0xff) << 8) |
            (UInt32(hmacBytes[offset + 3]) & 0xff)

        var modulus: UInt32 = 1
        for _ in 0..<config.digits { modulus *= 10 }
        let otpValue = truncated % modulus
        let code = String(format: "%0\(config.digits)u", otpValue)

        let formatted: String
        if config.digits == 6 {
            formatted = "\(code.prefix(3)) \(code.suffix(3))"
        } else if config.digits == 8 {
            formatted = "\(code.prefix(4)) \(code.suffix(4))"
        } else {
            formatted = code
        }

        return TOTPCode(
            code: code,
            formattedCode: formatted,
            secondsRemaining: remaining,
            period: config.period
        )
    }

    /// Decodes RFC 4648 Base32 strings (case-insensitive, ignores spaces/hyphens and optional '=' padding).
    public static func decodeBase32(_ string: String) -> Data? {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        var lookup: [Character: UInt8] = [:]
        for (idx, ch) in alphabet.enumerated() {
            lookup[ch] = UInt8(idx)
        }

        let cleaned = string
            .uppercased()
            .filter { $0 != " " && $0 != "-" && $0 != "=" }

        guard !cleaned.isEmpty else { return nil }

        var buffer: UInt32 = 0
        var bitsLeft = 0
        var output = Data()

        for ch in cleaned {
            guard let val = lookup[ch] else { return nil }
            buffer = (buffer << 5) | UInt32(val)
            bitsLeft += 5
            if bitsLeft >= 8 {
                bitsLeft -= 8
                let byte = UInt8((buffer >> bitsLeft) & 0xff)
                output.append(byte)
            }
        }
        return output.isEmpty ? nil : output
    }
}
