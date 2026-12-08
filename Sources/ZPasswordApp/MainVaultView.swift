import SwiftUI
import ZPasswordCore

struct MainVaultView: View {
    @Bindable var store: VaultStore
    @State private var showEmptyTrashConfirm: Bool = false

    var body: some View {
        ZStack(alignment: .bottom) {
            NavigationSplitView {
                sidebarView
                    .navigationSplitViewColumnWidth(min: 205, ideal: 225, max: 270)
            } content: {
                itemListView
                    .navigationSplitViewColumnWidth(min: 260, ideal: 300, max: 380)
            } detail: {
                detailPaneView
                    .frame(minWidth: 420)
            }
            .navigationSplitViewStyle(.balanced)

            // Floating Secure Clipboard & Status Toast
            if let message = store.clipboard.activeMessage {
                ClipboardToastView(
                    message: message,
                    secondsRemaining: store.clipboard.secondsRemaining,
                    isSecret: store.clipboard.isSecretToast,
                    onClearNow: { store.clipboard.clearClipboardNow() }
                )
                .padding(.bottom, 18)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.85), value: store.clipboard.activeMessage)
        .sheet(isPresented: $store.isPresentingNewItemSheet) {
            ItemEditorSheet(
                existingItem: nil,
                initialPassword: store.prefilledPasswordForNewItem,
                onSave: { newItem in
                    store.addItem(newItem)
                    store.prefilledPasswordForNewItem = ""
                    store.isPresentingNewItemSheet = false
                },
                onCancel: {
                    store.prefilledPasswordForNewItem = ""
                    store.isPresentingNewItemSheet = false
                }
            )
        }
        .sheet(item: $store.editingItem) { item in
            ItemEditorSheet(
                existingItem: item,
                onSave: { updated in
                    store.updateItem(updated)
                    store.editingItem = nil
                },
                onCancel: {
                    store.editingItem = nil
                }
            )
        }
        .sheet(isPresented: $store.isPresentingSettings) {
            SettingsView(store: store)
        }
        .confirmationDialog(
            "确定要永久清空废纸篓中的 \(store.trashedItems.count) 个项目吗？",
            isPresented: $showEmptyTrashConfirm,
            titleVisibility: .visible
        ) {
            Button("永久清空", role: .destructive) {
                store.emptyTrash()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("此操作不可撤销，废纸篓中的所有条目将被彻底删除。")
        }
    }

    // MARK: - Left Sidebar

    private var sidebarView: some View {
        VStack(spacing: 0) {
            // Vault Header
            HStack(spacing: 10) {
                ZPasswordLogo(size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(store.vault.vaultName)
                        .font(.system(size: 13.5, weight: .bold))
                        .lineLimit(1)
                    Text("已解锁 · \(store.activeItems.count) 条加密记录")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            List(selection: Binding(
                get: { store.sidebarSelection },
                set: { newVal in
                    store.sidebarSelection = newVal
                    if newVal != .generator && newVal != .watchtower {
                        if let current = store.selectedItemID,
                           store.filteredItems.contains(where: { $0.id == current }) {
                            // Keep current selection
                        } else {
                            store.selectedItemID = store.filteredItems.first?.id
                        }
                    }
                }
            )) {
                Section("常用视图") {
                    SidebarRow(title: "全部项目", systemImage: "square.grid.2x2.fill", color: Color.zpAccent, count: store.activeItems.count)
                        .tag(SidebarSelection.allItems)

                    SidebarRow(title: "收藏夹", systemImage: "star.fill", color: .orange, count: store.activeItems.filter { $0.isFavorite }.count)
                        .tag(SidebarSelection.favorites)

                    SidebarWatchtowerRow(score: store.auditReport.overallScore)
                        .tag(SidebarSelection.watchtower)

                    SidebarRow(title: "强密码生成器", systemImage: "wand.and.stars", color: Color(hex: "#7C3AED"), count: nil)
                        .tag(SidebarSelection.generator)
                }

                Section("密码分类") {
                    ForEach(ItemCategory.allCases) { category in
                        SidebarRow(
                            title: category.displayName,
                            systemImage: category.sfSymbol,
                            color: Color(hex: category.defaultAccentHex),
                            count: store.count(for: category)
                        )
                        .tag(SidebarSelection.category(category))
                    }
                }

                if !store.allTags.isEmpty {
                    Section("标签") {
                        ForEach(store.allTags, id: \.self) { tag in
                            SidebarRow(
                                title: tag,
                                systemImage: "number",
                                color: .secondary,
                                count: store.count(forTag: tag)
                            )
                            .tag(SidebarSelection.tag(tag))
                        }
                    }
                }

                Section {
                    SidebarRow(title: "废纸篓", systemImage: "trash", color: .red, count: store.trashedItems.count)
                        .tag(SidebarSelection.trash)
                }
            }
            .listStyle(.sidebar)

            Divider()

            // Bottom Quick Actions Footer
            HStack(spacing: 8) {
                Button {
                    store.lock()
                } label: {
                    Label("锁定", systemImage: "lock.fill")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("立即锁定密码库并清空内存密钥 (⌘L)")

                Spacer()

                Button {
                    store.isPresentingSettings = true
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 13))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("安全设置与备份 (⌘,)")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
    }

    // MARK: - Middle Item List

    private var itemListView: some View {
        VStack(spacing: 0) {
            // Search & Toolbar Header
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                            .font(.system(size: 12))
                        TextField("搜索名称、账号、网址、备注…", text: $store.searchQuery)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13))
                        if !store.searchQuery.isEmpty {
                            Button {
                                store.searchQuery = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                                    .font(.system(size: 12))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.secondary.opacity(0.1))
                    )

                    Button {
                        store.prefilledPasswordForNewItem = ""
                        store.isPresentingNewItemSheet = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                    .help("新建密码条目 (⌘N)")
                }

                HStack {
                    Text(currentListHeaderTitle)
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(.secondary)
                    Spacer()

                    if store.sidebarSelection == .trash && !store.trashedItems.isEmpty {
                        Button("清空废纸篓") {
                            showEmptyTrashConfirm = true
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                        .foregroundStyle(.red)
                    } else {
                        Menu {
                            ForEach(ItemSortOrder.allCases) { order in
                                Button {
                                    store.sortOrder = order
                                } label: {
                                    if store.sortOrder == order {
                                        Label(order.displayName, systemImage: "checkmark")
                                    } else {
                                        Text(order.displayName)
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(store.sortOrder.displayName)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 9))
                            }
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider()

            // List Body
            if store.filteredItems.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: store.sidebarSelection == .trash ? "trash" : "key.viewfinder")
                        .font(.system(size: 34))
                        .foregroundStyle(.secondary.opacity(0.6))
                    Text(emptyListText)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    if store.sidebarSelection != .trash {
                        Button {
                            store.prefilledPasswordForNewItem = ""
                            store.isPresentingNewItemSheet = true
                        } label: {
                            Label("新建密码条目", systemImage: "plus")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    Spacer()
                }
                .padding(20)
                .frame(maxWidth: .infinity)
            } else {
                List(store.filteredItems, selection: Binding(
                    get: { store.selectedItemID },
                    set: { newID in
                        store.selectedItemID = newID
                        if newID != nil && (store.sidebarSelection == .generator || store.sidebarSelection == .watchtower) {
                            store.sidebarSelection = .allItems
                        }
                    }
                )) { item in
                    VaultItemListRow(item: item)
                        .tag(item.id)
                        .contextMenu {
                            if !item.password.isEmpty {
                                Button {
                                    store.copySecret(item.password, label: "密码", item: item)
                                } label: {
                                    Label("复制密码", systemImage: "key.fill")
                                }
                            }
                            if !item.username.isEmpty {
                                Button {
                                    store.copyPlain(item.username, label: "用户名", item: item)
                                } label: {
                                    Label("复制用户名", systemImage: "person.fill")
                                }
                            }
                            if !item.totpSecret.isEmpty, let totp = TOTPGenerator.generate(input: item.totpSecret) {
                                Button {
                                    store.copySecret(totp.code, label: "两步验证码", item: item)
                                } label: {
                                    Label("复制两步验证码", systemImage: "checkmark.shield")
                                }
                            }
                            Divider()
                            if item.isTrashed {
                                Button {
                                    store.restoreFromTrash(item)
                                } label: {
                                    Label("恢复项目", systemImage: "arrow.uturn.backward")
                                }
                                Button(role: .destructive) {
                                    store.permanentlyDelete(item)
                                } label: {
                                    Label("永久删除", systemImage: "trash.slash")
                                }
                            } else {
                                Button {
                                    store.editingItem = item
                                } label: {
                                    Label("编辑条目", systemImage: "pencil")
                                }
                                Button {
                                    store.toggleFavorite(item)
                                } label: {
                                    Label(item.isFavorite ? "取消收藏" : "加入收藏", systemImage: item.isFavorite ? "star.slash" : "star")
                                }
                                Button {
                                    store.duplicateItem(item)
                                } label: {
                                    Label("创建副本", systemImage: "plus.square.on.square")
                                }
                                Divider()
                                Button(role: .destructive) {
                                    store.moveToTrash(item)
                                } label: {
                                    Label("移至废纸篓", systemImage: "trash")
                                }
                            }
                        }
                }
                .listStyle(.inset)
            }
        }
    }

    // MARK: - Right Detail Pane

    @ViewBuilder
    private var detailPaneView: some View {
        switch store.sidebarSelection {
        case .generator:
            PasswordGeneratorView(store: store)
        case .watchtower:
            WatchtowerView(store: store)
        default:
            if let item = store.selectedItem {
                ItemDetailView(item: item, store: store)
            } else {
                EmptyDetailView(store: store)
            }
        }
    }

    private var currentListHeaderTitle: String {
        let count = store.filteredItems.count
        switch store.sidebarSelection {
        case .allItems: return "全部项目 (\(count))"
        case .favorites: return "收藏夹 (\(count))"
        case .watchtower: return "全部项目 (\(count))"
        case .generator: return "全部项目 (\(count))"
        case .category(let cat): return "\(cat.displayName) (\(count))"
        case .tag(let tag): return "#\(tag) (\(count))"
        case .trash: return "废纸篓 (\(count))"
        }
    }

    private var emptyListText: String {
        if !store.searchQuery.isEmpty {
            return "未找到与「\(store.searchQuery)」匹配的条目"
        }
        if store.sidebarSelection == .trash {
            return "废纸篓是空的"
        }
        return "当前分类下还没有条目\n点击右上角 + 添加你的第一条密码"
    }
}

// MARK: - Sidebar Row Components

private struct SidebarRow: View {
    let title: String
    let systemImage: String
    let color: Color
    let count: Int?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 20)
            Text(title)
                .font(.system(size: 13))
                .lineLimit(1)
            Spacer()
            if let count, count > 0 {
                Text("\(count)")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.secondary.opacity(0.14)))
            }
        }
    }
}

private struct SidebarWatchtowerRow: View {
    let score: Int

    private var badgeColor: Color {
        switch score {
        case 90...100: return Color.zpSuccess
        case 75..<90: return Color.zpAccent
        case 50..<75: return Color.zpWarning
        default: return Color.zpDanger
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "shield.checkered")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(badgeColor)
                .frame(width: 20)
            Text("安全体检")
                .font(.system(size: 13))
            Spacer()
            Text("\(score)分")
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .foregroundStyle(badgeColor)
                .padding(.horizontal, 6)
                .padding(.vertical, 1.5)
                .background(Capsule().fill(badgeColor.opacity(0.14)))
        }
    }
}

// MARK: - Item List Row

private struct VaultItemListRow: View {
    let item: VaultItem

    private var isWeak: Bool {
        guard !item.password.isEmpty && !item.isTrashed else { return false }
        return PasswordGenerator.evaluateStrength(of: item.password).level <= .weak
    }

    var body: some View {
        HStack(spacing: 11) {
            ItemAvatarBadge(item: item, size: 34)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(item.title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(1)
                    if item.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.yellow)
                    }
                }

                HStack(spacing: 6) {
                    Text(item.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            VStack(alignment: .trailing, spacing: 4) {
                if !item.totpSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("2FA")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.zpAccent)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(Color.zpAccent.opacity(0.12)))
                }
                if isWeak {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.zpDanger)
                        .help("检测到弱密码")
                }
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Empty Detail State

private struct EmptyDetailView: View {
    @Bindable var store: VaultStore

    var body: some View {
        VStack(spacing: 16) {
            ZPasswordLogo(size: 64)
            Text("选择左侧条目查看详情")
                .font(.system(size: 18, weight: .semibold))
            Text("或者立即生成高强度复杂密码并加密保存到本地密码库")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                Button {
                    store.prefilledPasswordForNewItem = ""
                    store.isPresentingNewItemSheet = true
                } label: {
                    Label("新建密码条目", systemImage: "plus.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button {
                    store.sidebarSelection = .generator
                } label: {
                    Label("打开密码生成器", systemImage: "wand.and.stars")
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

// MARK: - Floating Clipboard Toast

private struct ClipboardToastView: View {
    let message: String
    let secondsRemaining: Int
    let isSecret: Bool
    let onClearNow: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isSecret ? "checkmark.shield.fill" : "checkmark.circle.fill")
                .foregroundStyle(Color.zpSuccess)
                .font(.system(size: 15))

            Text(message)
                .font(.system(size: 13, weight: .medium))

            if isSecret && secondsRemaining > 0 {
                Text("· \(secondsRemaining)s 后自动清空剪贴板")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)

                Button("立即清空") {
                    onClearNow()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(
            Capsule()
                .fill(.regularMaterial)
                .overlay(
                    Capsule()
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.18), radius: 14, x: 0, y: 6)
        )
    }
}
