import SwiftUI
import ZPasswordCore

struct MainVaultView: View {
    @Bindable var store: VaultStore
    @State private var showEmptyTrashConfirm: Bool = false

    var body: some View {
        ZStack(alignment: .bottom) {
            NavigationSplitView {
                sidebarView
                    .navigationSplitViewColumnWidth(min: 210, ideal: 230, max: 275)
            } content: {
                itemListView
                    .navigationSplitViewColumnWidth(min: 260, ideal: 300, max: 380)
            } detail: {
                detailPaneView
                    .frame(minWidth: 420)
            }
            .navigationSplitViewStyle(.balanced)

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
            L("确定要永久清空废纸篓中的 \(store.trashedItems.count) 个项目吗？",
              "Permanently empty \(store.trashedItems.count) item(s) from Trash?"),
            isPresented: $showEmptyTrashConfirm,
            titleVisibility: .visible
        ) {
            Button(L("永久清空", "Empty Trash"), role: .destructive) {
                store.emptyTrash()
            }
            Button(L("取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(L("此操作不可撤销，废纸篓中的所有条目将被彻底删除。", "This action cannot be undone. All items in Trash will be permanently deleted."))
        }
    }

    // MARK: - Left Sidebar

    private var sidebarView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                ZPasswordLogo(size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(store.vault.vaultName)
                        .font(.system(size: 13.5, weight: .bold))
                        .lineLimit(1)
                    Text(L("已解锁 · \(store.activeItems.count) 条加密记录", "Unlocked · \(store.activeItems.count) encrypted"))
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
                Section(L("常用视图", "Overview")) {
                    SidebarRow(title: L("全部项目", "All Items"), systemImage: "square.grid.2x2.fill", color: Color.zpAccent, count: store.activeItems.count)
                        .tag(SidebarSelection.allItems)

                    SidebarRow(title: L("收藏夹", "Favorites"), systemImage: "star.fill", color: .orange, count: store.activeItems.filter { $0.isFavorite }.count)
                        .tag(SidebarSelection.favorites)

                    SidebarWatchtowerRow(score: store.auditReport.overallScore)
                        .tag(SidebarSelection.watchtower)

                    SidebarRow(title: L("强密码生成器", "Generator"), systemImage: "wand.and.stars", color: Color(hex: "#7C3AED"), count: nil)
                        .tag(SidebarSelection.generator)
                }

                Section(L("密码分类", "Categories")) {
                    ForEach(ItemCategory.allCases) { category in
                        SidebarRow(
                            title: category.localizedName,
                            systemImage: category.sfSymbol,
                            color: Color(hex: category.defaultAccentHex),
                            count: store.count(for: category)
                        )
                        .tag(SidebarSelection.category(category))
                    }
                }

                if !store.allTags.isEmpty {
                    Section(L("标签", "Tags")) {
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
                    SidebarRow(title: L("废纸篓", "Trash"), systemImage: "trash", color: .red, count: store.trashedItems.count)
                        .tag(SidebarSelection.trash)
                }
            }
            .listStyle(.sidebar)

            Divider()

            HStack(spacing: 6) {
                Button {
                    store.lock()
                } label: {
                    Label(L("锁定", "Lock"), systemImage: "lock.fill")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(L("立即锁定密码库并清空内存密钥 (⌘L)", "Lock vault and wipe keys from memory (⌘L)"))

                Spacer()

                LanguageSwitcherButton()

                Button {
                    store.isPresentingSettings = true
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 13))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(L("安全设置与备份 (⌘,)", "Settings & Backup (⌘,)"))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
        }
    }

    // MARK: - Middle Item List

    private var itemListView: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                            .font(.system(size: 12))
                        TextField(L("搜索名称、账号、网址、备注…", "Search title, username, URL, notes…"), text: $store.searchQuery)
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
                    .help(L("新建密码条目 (⌘N)", "New Vault Item (⌘N)"))
                }

                HStack {
                    Text(currentListHeaderTitle)
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(.secondary)
                    Spacer()

                    if store.sidebarSelection == .trash && !store.trashedItems.isEmpty {
                        Button(L("清空废纸篓", "Empty Trash")) {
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
                                        Label(order.localizedName, systemImage: "checkmark")
                                    } else {
                                        Text(order.localizedName)
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(store.sortOrder.localizedName)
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
                            Label(L("新建密码条目", "New Item"), systemImage: "plus")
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
                                    store.copySecret(item.password, label: L("密码", "Password"), item: item)
                                } label: {
                                    Label(L("复制密码", "Copy Password"), systemImage: "key.fill")
                                }
                            }
                            if !item.username.isEmpty {
                                Button {
                                    store.copyPlain(item.username, label: L("用户名", "Username"), item: item)
                                } label: {
                                    Label(L("复制用户名", "Copy Username"), systemImage: "person.fill")
                                }
                            }
                            if !item.totpSecret.isEmpty, let totp = TOTPGenerator.generate(input: item.totpSecret) {
                                Button {
                                    store.copySecret(totp.code, label: L("两步验证码", "2FA Code"), item: item)
                                } label: {
                                    Label(L("复制两步验证码", "Copy 2FA Code"), systemImage: "checkmark.shield")
                                }
                            }
                            Divider()
                            if item.isTrashed {
                                Button {
                                    store.restoreFromTrash(item)
                                } label: {
                                    Label(L("恢复项目", "Restore Item"), systemImage: "arrow.uturn.backward")
                                }
                                Button(role: .destructive) {
                                    store.permanentlyDelete(item)
                                } label: {
                                    Label(L("永久删除", "Delete Permanently"), systemImage: "trash.slash")
                                }
                            } else {
                                Button {
                                    store.editingItem = item
                                } label: {
                                    Label(L("编辑条目", "Edit Item"), systemImage: "pencil")
                                }
                                Button {
                                    store.toggleFavorite(item)
                                } label: {
                                    Label(
                                        item.isFavorite ? L("取消收藏", "Remove Favorite") : L("加入收藏", "Add to Favorites"),
                                        systemImage: item.isFavorite ? "star.slash" : "star"
                                    )
                                }
                                Button {
                                    store.duplicateItem(item)
                                } label: {
                                    Label(L("创建副本", "Duplicate"), systemImage: "plus.square.on.square")
                                }
                                Divider()
                                Button(role: .destructive) {
                                    store.moveToTrash(item)
                                } label: {
                                    Label(L("移至废纸篓", "Move to Trash"), systemImage: "trash")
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
        case .allItems, .watchtower, .generator:
            return L("全部项目 (\(count))", "All Items (\(count))")
        case .favorites:
            return L("收藏夹 (\(count))", "Favorites (\(count))")
        case .category(let cat):
            return "\(cat.localizedName) (\(count))"
        case .tag(let tag):
            return "#\(tag) (\(count))"
        case .trash:
            return L("废纸篓 (\(count))", "Trash (\(count))")
        }
    }

    private var emptyListText: String {
        if !store.searchQuery.isEmpty {
            return L("未找到与「\(store.searchQuery)」匹配的条目", "No items matching \"\(store.searchQuery)\"")
        }
        if store.sidebarSelection == .trash {
            return L("废纸篓是空的", "Trash is empty")
        }
        return L("当前分类下还没有条目\n点击右上角 + 添加你的第一条密码", "No items here yet.\nClick + above to add your first password.")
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
            Text(L("安全体检", "Watchtower"))
                .font(.system(size: 13))
            Spacer()
            Text(L("\(score)分", "\(score)"))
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

                Text(item.localizedSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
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
                        .help(L("检测到弱密码", "Weak password detected"))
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
            Text(L("选择左侧条目查看详情", "Select an item to view details"))
                .font(.system(size: 18, weight: .semibold))
            Text(L("或者立即生成高强度复杂密码并加密保存到本地密码库", "Or generate a strong password and encrypt it directly into your local vault"))
                .font(.system(size: 13))
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                Button {
                    store.prefilledPasswordForNewItem = ""
                    store.isPresentingNewItemSheet = true
                } label: {
                    Label(L("新建密码条目", "New Item"), systemImage: "plus.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button {
                    store.sidebarSelection = .generator
                } label: {
                    Label(L("打开密码生成器", "Open Generator"), systemImage: "wand.and.stars")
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
                Text(L("· \(secondsRemaining)s 后自动清空剪贴板", "· Clearing clipboard in \(secondsRemaining)s"))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)

                Button(L("立即清空", "Clear Now")) {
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
