import AppKit
import Foundation

enum CLIInstallStatus: Equatable {
    case installed(path: String)
    case needsUpdate(path: String)
    case notInstalled
    case bundleMissing
}

/// Manages linking the bundled `zp` CLI binary into the user's macOS PATH.
enum CLIInstaller {
    private static let candidateDirs = [
        "/opt/homebrew/bin",
        "/usr/local/bin"
    ]

    static var bundledCLIPath: String? {
        let path = Bundle.main.bundleURL
            .appendingPathComponent("Contents/MacOS/zp").path
        guard FileManager.default.isExecutableFile(atPath: path) else {
            return nil
        }
        return path
    }

    static var isRunningFromDiskImage: Bool {
        Bundle.main.bundleURL.path.hasPrefix("/Volumes/")
    }

    static func currentStatus() -> CLIInstallStatus {
        guard let bundled = bundledCLIPath else {
            return .bundleMissing
        }
        let fm = FileManager.default
        for dir in candidateDirs {
            let linkPath = "\(dir)/zp"
            if fm.fileExists(atPath: linkPath) {
                if let dest = try? fm.destinationOfSymbolicLink(atPath: linkPath) {
                    if dest == bundled {
                        return .installed(path: linkPath)
                    } else {
                        return .needsUpdate(path: linkPath)
                    }
                } else {
                    return .installed(path: linkPath)
                }
            }
        }
        return .notInstalled
    }

    /// Silently installs or updates the `zp` symlink on app launch if a standard bin directory
    /// (`/opt/homebrew/bin` or `/usr/local/bin`) is writable by the current user.
    /// Never symlinks when launched directly from a mounted DMG (`/Volumes/...`).
    @discardableResult
    static func installSilentlyIfWritable() -> String? {
        guard !isRunningFromDiskImage, let bundled = bundledCLIPath else {
            return nil
        }
        let fm = FileManager.default

        // If already installed and up-to-date, do nothing
        if case .installed(let path) = currentStatus() {
            return path
        }

        for dir in candidateDirs {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: dir, isDirectory: &isDir),
                  isDir.boolValue,
                  fm.isWritableFile(atPath: dir)
            else {
                continue
            }

            let linkPath = "\(dir)/zp"
            // Only overwrite if missing or already a symlink (never clobber an unrelated regular binary)
            if fm.fileExists(atPath: linkPath) {
                guard (try? fm.destinationOfSymbolicLink(atPath: linkPath)) != nil else {
                    continue
                }
                try? fm.removeItem(atPath: linkPath)
            }

            do {
                try fm.createSymbolicLink(atPath: linkPath, withDestinationPath: bundled)
                return linkPath
            } catch {
                continue
            }
        }
        return nil
    }

    /// Installs `zp` into PATH interactively: uses a writable bin dir directly if available,
    /// otherwise prompts for macOS administrator privileges to create `/usr/local/bin/zp`.
    static func installInteractive() -> Result<String, Error> {
        guard let bundled = bundledCLIPath else {
            return .failure(NSError(
                domain: "ZPasswordCLIInstaller",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "未在应用包中找到 zp 命令行二进制文件"]
            ))
        }
        if isRunningFromDiskImage {
            return .failure(NSError(
                domain: "ZPasswordCLIInstaller",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "请先将 z-password.app 拖入「应用程序」文件夹后再安装 zp 命令"]
            ))
        }

        // 1. Try passwordless install into user-writable bin dir
        if let installed = installSilentlyIfWritable() {
            return .success(installed)
        }

        // 2. Fallback to standard /usr/local/bin/zp via macOS Administrator Privileges dialog
        let escapedBundled = bundled.replacingOccurrences(of: "'", with: "'\\''")
        let shellCmd = "mkdir -p /usr/local/bin && ln -sf '\(escapedBundled)' /usr/local/bin/zp"
        let appleScriptSource = "do shell script \"\(shellCmd.replacingOccurrences(of: "\"", with: "\\\""))\" with administrator privileges"

        var errorInfo: NSDictionary?
        guard let script = NSAppleScript(source: appleScriptSource) else {
            return .failure(NSError(
                domain: "ZPasswordCLIInstaller",
                code: 3,
                userInfo: [NSLocalizedDescriptionKey: "无法启动系统授权脚本"]
            ))
        }
        _ = script.executeAndReturnError(&errorInfo)
        if let errorInfo {
            let msg = (errorInfo[NSAppleScript.errorMessage] as? String) ?? "管理员授权已取消或失败"
            return .failure(NSError(
                domain: "ZPasswordCLIInstaller",
                code: 4,
                userInfo: [NSLocalizedDescriptionKey: msg]
            ))
        }
        return .success("/usr/local/bin/zp")
    }
}
