import AppKit
import SwiftUI
import ZPasswordCore

@main
struct ZPasswordApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = VaultStore()

    var body: some Scene {
        WindowGroup("z-password") {
            RootContentView(store: store)
                .frame(minWidth: 960, minHeight: 640)
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 1140, height: 740)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("新建密码条目") {
                    guard store.state == .unlocked else { return }
                    store.prefilledPasswordForNewItem = ""
                    store.isPresentingNewItemSheet = true
                }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(store.state != .unlocked)

                Button("打开强密码生成器") {
                    guard store.state == .unlocked else { return }
                    store.sidebarSelection = .generator
                }
                .keyboardShortcut("g", modifiers: .command)
                .disabled(store.state != .unlocked)
            }

            CommandMenu("密码库") {
                Button("复制当前条目密码") {
                    if let item = store.selectedItem, !item.password.isEmpty {
                        store.copySecret(item.password, label: "密码", item: item)
                    }
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(store.state != .unlocked || store.selectedItem?.password.isEmpty ?? true)

                Button("复制当前条目用户名") {
                    if let item = store.selectedItem, !item.username.isEmpty {
                        store.copyPlain(item.username, label: "用户名", item: item)
                    }
                }
                .keyboardShortcut("u", modifiers: [.command, .shift])
                .disabled(store.state != .unlocked || store.selectedItem?.username.isEmpty ?? true)

                Divider()

                Button("立即清空剪贴板") {
                    store.clipboard.clearClipboardNow()
                }
                .keyboardShortcut("k", modifiers: [.command, .shift])

                Button("锁定密码库") {
                    store.lock()
                }
                .keyboardShortcut("l", modifiers: .command)
                .disabled(store.state != .unlocked)
            }

            CommandGroup(replacing: .appSettings) {
                Button("设置与备份…") {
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
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
