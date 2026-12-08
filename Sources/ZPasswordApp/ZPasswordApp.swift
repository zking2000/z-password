import AppKit
import SwiftUI
import ZPasswordCore

@main
struct ZPasswordApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = VaultStore()
    @State private var langManager = LanguageManager.shared

    var body: some Scene {
        WindowGroup("z-password") {
            RootContentView(store: store)
                .frame(minWidth: 960, minHeight: 640)
                .environment(\.locale, langManager.language.locale)
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 1140, height: 740)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(L("新建密码条目", "New Item")) {
                    guard store.state == .unlocked else { return }
                    store.prefilledPasswordForNewItem = ""
                    store.isPresentingNewItemSheet = true
                }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(store.state != .unlocked)

                Button(L("打开强密码生成器", "Open Password Generator")) {
                    guard store.state == .unlocked else { return }
                    store.sidebarSelection = .generator
                }
                .keyboardShortcut("g", modifiers: .command)
                .disabled(store.state != .unlocked)
            }

            CommandMenu(L("密码库", "Vault")) {
                Button(L("复制当前条目密码", "Copy Password")) {
                    if let item = store.selectedItem, !item.password.isEmpty {
                        store.copySecret(item.password, label: L("密码", "Password"), item: item)
                    }
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(store.state != .unlocked || store.selectedItem?.password.isEmpty ?? true)

                Button(L("复制当前条目用户名", "Copy Username")) {
                    if let item = store.selectedItem, !item.username.isEmpty {
                        store.copyPlain(item.username, label: L("用户名", "Username"), item: item)
                    }
                }
                .keyboardShortcut("u", modifiers: [.command, .shift])
                .disabled(store.state != .unlocked || store.selectedItem?.username.isEmpty ?? true)

                Divider()

                Button(L("立即清空剪贴板", "Clear Clipboard Now")) {
                    store.clipboard.clearClipboardNow()
                }
                .keyboardShortcut("k", modifiers: [.command, .shift])

                Button(L("锁定密码库", "Lock Vault")) {
                    store.lock()
                }
                .keyboardShortcut("l", modifiers: .command)
                .disabled(store.state != .unlocked)

                Divider()

                Menu(L("界面语言 / Language", "Language / 界面语言")) {
                    ForEach(AppLanguage.allCases) { lang in
                        Button {
                            langManager.language = lang
                        } label: {
                            if langManager.language == lang {
                                Label(lang.displayName, systemImage: "checkmark")
                            } else {
                                Text(lang.displayName)
                            }
                        }
                    }
                }
            }

            CommandGroup(replacing: .appSettings) {
                Button(L("设置与备份…", "Settings & Backup…")) {
                    if store.state == .unlocked {
                        store.isPresentingSettings = true
                    }
                }
                .keyboardShortcut(",", modifiers: .command)
                .disabled(store.state != .unlocked)
            }
        }
    }
}

private struct RootContentView: View {
    @Bindable var store: VaultStore

    var body: some View {
        Group {
            switch store.state {
            case .needsSetup:
                VaultSetupView(store: store)
            case .locked:
                VaultLockView(store: store)
            case .unlocked:
                MainVaultView(store: store)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: store.state)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        // Automatically link bundled `zp` CLI into user-writable PATH dir (e.g. /opt/homebrew/bin/zp)
        CLIInstaller.installSilentlyIfWritable()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
