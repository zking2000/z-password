import Foundation

struct ParsedCommand {
    let command: String
    let positionals: [String]
    let flags: Set<String>
    let options: [String: [String]]
    let passthroughArgs: [String]

    func hasFlag(_ names: String...) -> Bool {
        names.contains { flags.contains($0) }
    }

    func option(_ names: String...) -> String? {
        for name in names {
            if let last = options[name]?.last {
                return last
            }
        }
        return nil
    }

    func multiOption(_ names: String...) -> [String] {
        var result: [String] = []
        for name in names {
            if let vals = options[name] {
                result.append(contentsOf: vals)
            }
        }
        return result
    }
}

enum CLIParser {
    /// Options that always consume a following value argument.
    private static let valueOptions: Set<String> = [
        "--vault", "-v",
        "--name",
        "--title", "-t",
        "--category", "-c",
        "--username", "-u",
        "--url",
        "--totp",
        "--notes", "-n",
        "--tag",
        "--field", "-f",
        "--search", "-s",
        "--mode", "-m",
        "--length", "-l",
        "--words", "-w",
        "--separator",
        "--save",
        "--format",
        "--output", "-o",
        "--input", "-i",
        "--map",
        "--favorite",
        "--iterations"
    ]

    static func parse(_ rawArgs: [String]) throws -> ParsedCommand {
        let args = Array(rawArgs.dropFirst())
        if args.isEmpty {
            return ParsedCommand(command: "help", positionals: [], flags: [], options: [:], passthroughArgs: [])
        }

        var flags: Set<String> = []
        var options: [String: [String]] = [:]
        var positionals: [String] = []
        var passthrough: [String] = []
        var command: String?

        var i = 0
        while i < args.count {
            let arg = args[i]

            if arg == "--" {
                if i + 1 < args.count {
                    passthrough = Array(args[(i + 1)...])
                }
                break
            }

            if arg.hasPrefix("--"), let eqIdx = arg.firstIndex(of: "=") {
                let key = String(arg[..<eqIdx])
                let val = String(arg[arg.index(after: eqIdx)...])
                options[key, default: []].append(val)
                i += 1
                continue
            }

            if valueOptions.contains(arg) {
                guard i + 1 < args.count else {
                    throw CLIError.usage("Missing value for option '\(arg)'")
                }
                options[arg, default: []].append(args[i + 1])
                i += 2
                continue
            }

            if arg.hasPrefix("-") && arg != "-" {
                flags.insert(arg)
                i += 1
                continue
            }

            if command == nil {
                command = arg
            } else {
                positionals.append(arg)
            }
            i += 1
        }

        if flags.contains("--version") || flags.contains("-V") {
            return ParsedCommand(command: "version", positionals: [], flags: flags, options: options, passthroughArgs: passthrough)
        }
        if command == nil || flags.contains("--help") || flags.contains("-h") {
            return ParsedCommand(
                command: "help",
                positionals: command.map { [$0] } ?? [],
                flags: flags,
                options: options,
                passthroughArgs: passthrough
            )
        }

        return ParsedCommand(
            command: command!,
            positionals: positionals,
            flags: flags,
            options: options,
            passthroughArgs: passthrough
        )
    }
}
