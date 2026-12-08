# z-password for macOS

[English](./README.md) | **简体中文**

**z-password** 是一款面向 macOS 的原生零知识加密密码管理工具（SwiftUI + CryptoKit），参考 1Password / Apple Passwords 等业界最佳实践设计，提供精美的三栏式原生界面、强大的密码生成与体检能力，以及军工级本地端到端加密存储。

---

## 核心功能特性

### 1. 强密码与短语生成器
- **随机复杂密码**：基于 macOS 密码学安全随机数生成器（`SecRandomCopyBytes`）和无偏拒绝采样，支持 8–64 位自定义长度，强制覆盖所有已选字符集（大写、小写、数字、符号），支持**排除易混淆字符**（`0/O/1/l/I/|`）。
- **易记短语密码（Diceware）**：内置 512 词精选无歧义词库，支持 3–10 词、自定义分隔符、首字母大写与随机数字增强。
- **实时熵值与破解预估**：实时计算有效熵值（bits）与离线暴力破解预计耗时，提供**颜色高亮字符渲染**（字母/数字/符号分色，轻松辨别 `0` 与 `O`、`1` 与 `l`）。
- **一键保存**：生成后可直接点击「保存为新密码条目」进入编辑页，也可在新增/编辑条目弹窗中内联生成。

### 2. 清晰易懂的密码管理与详细描述
- **五大分类 + 收藏 + 自定义标签**：网站登录、银行与支付卡、安全笔记、密钥与令牌（API Keys / License）、身份与证件。
- **清晰命名与个性化标识**：支持自定义条目名称、标识颜色徽章与首字母图标。
- **完整字段与详细描述**：用户名/邮箱、密码（支持 1Password 同款**大字号逐位清晰查看**）、多网址一键跳转、**详细描述与安全备注**、无限**自定义字段**（支持隐藏密文/文本/网址/邮箱）。
- **内置两步验证（TOTP / 2FA）**：支持标准 Base32 密钥与 `otpauth://totp/...` 链接，实时生成 RFC 6238 动态验证码与 30 秒倒计时圆环。
- **密码历史自动归档**：修改密码时自动保存历史版本（最多保留 20 条），防止误改导致旧密码丢失。
- **废纸篓安全回收站**：删除条目先进入废纸篓，可随时恢复或手动永久删除。

### 3. 零知识端到端加密与运行时防护
- **双层密钥体系（KEK + VEK）**：
  - 主密码 + 256-bit 随机盐 → `PBKDF2-HMAC-SHA512`（600,000 次迭代）派生 256-bit 密钥加密密钥（KEK）。
  - KEK 使用 `AES-256-GCM` 封装独立的 256-bit 密码库加密密钥（VEK），更换主密码仅需原子重封装 VEK。
  - 所有密码库数据使用 VEK + **每次保存全新随机 96-bit Nonce** + `AES-256-GCM` 认证加密，头部元数据通过 AAD 绑定防篡改。
- **原子持久化与滚动加密备份**：采用「临时文件 → `F_FULLFSYNC` 落盘 → `replaceItemAt` 原子替换」机制防止断电损坏，文件权限严格锁定为 `0600`（目录 `0700`），并自动保留最近 15 份本地加密快照。
- **触控 ID（Touch ID）解锁**：可选开启，VEK 存储于本机系统钥匙串（`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`）。
- **自动锁定与内存擦除**：支持无操作自动锁定、Mac 睡眠/锁屏立即锁定、快捷键 `⌘L` 一键锁定，锁定时通过 `memset_s` 主动清零内存密钥。
- **安全剪贴板保护**：复制密码/TOTP 时自动写入 `ConcealedType` / `TransientType` 标记防止第三方剪贴板历史工具抓取，并在倒计时结束后仅当剪贴板内容未变更时自动清空。

### 4. 安全体检（Watchtower）与数据迁移
- **安全体检仪表盘**：实时计算 0–100 安全评分，自动扫描弱密码、重复使用的密码组、超期（>180 天）未更换密码及未配置 2FA 的网站登录项。
- **导入导出**：支持 `.zpvault` 加密备份导出与一键恢复，以及兼容 1Password / Chrome / Bitwarden 的 RFC 4180 CSV 导入导出（导出明文 CSV 需二次验证主密码）。

### 5. `zp` 命令行自动化工具（CLI）
- **随应用内置**：原生编译并内置于 `z-password.app/Contents/MacOS/zp`，与桌面应用共享同一套 `ZPasswordCore` 加密引擎、原子落盘存储及触控 ID 钥匙串解锁。
- **密文不落盘的环境变量注入（`zp run`）**：支持 `zp://条目名称/字段` 环境变量引用或 `--map ENV=条目:字段` 映射，直接把密钥注入子进程并自动过滤主密码环境变量；支持 `--tag` 标签白名单实现最小权限隔离。
- **全量脚本化管理与 JSON 输出**：支持 `init`、`list`、`get --field`、`totp`、`add`、`update`、`delete`、`generate --save`、`audit`、`export`、`import`，全面支持 `--json`、`--biometric`、`--password-stdin` 和 `--vault` 独立自动化子库。

---

## 目录结构

```text
z-password/
├── Package.swift                        # Swift 6 Package 清单
├── Sources/
│   ├── ZPasswordCore/                   # 核心安全与业务逻辑库（零 UI 依赖，100% 可单测）
│   │   ├── Models.swift                 # 密码库、条目、自定义字段、设置与排序模型
│   │   ├── CryptoEngine.swift           # PBKDF2-HMAC-SHA512 + AES-256-GCM 双层加密引擎
│   │   ├── VaultStorage.swift           # 原子写盘、0600 权限与滚动加密备份管理
│   │   ├── PasswordGenerator.swift      # CSPRNG 强密码 / Diceware 短语生成与强度评估
│   │   ├── TOTPGenerator.swift          # RFC 6238 TOTP 动态验证码与 otpauth 解析
│   │   ├── SecurityAuditor.swift        # Watchtower 密码安全体检引擎
│   │   └── CSVTransfer.swift            # RFC 4180 CSV 兼容导入导出
│   └── ZPasswordApp/                    # 原生 macOS SwiftUI 应用
│       ├── ZPasswordApp.swift           # 应用入口与快捷键菜单
│       ├── VaultStore.swift             # 全局状态管理与数据持久化调度
│       ├── SecurityServices.swift       # 安全剪贴板守护、触控 ID 钥匙串、自动锁定监控
│       ├── Theme.swift                  # 配色、分色密码渲染、徽章与组件
│       ├── OnboardingAndLockView.swift  # 首次引导创建与锁屏解锁界面
│       ├── MainVaultView.swift          # 三栏式主界面与剪贴板倒计时浮条
│       ├── ItemDetailView.swift         # 条目详情、大字号查看与实时 TOTP 卡片
│       ├── ItemEditorSheet.swift        # 新增/编辑表单与内联快速密码生成器
│       ├── PasswordGeneratorView.swift  # 独立强密码生成器工作台
│       ├── WatchtowerView.swift         # 安全体检仪表盘
│       └── SettingsView.swift           # 安全设置、备份恢复与加密架构说明
│   └── ZPasswordCLI/                    # 原生 `zp` 命令行工具（自动化与密钥注入）
│       ├── ZPasswordCLI.swift           # init/list/get/totp/add/update/run/audit 等子命令
│       ├── CLIParser.swift              # 参数、多值选项与 `--` 透传解析器
│       └── CLIIO.swift                  # 终端无回显密码读取、安全剪贴板与触控 ID 桥接
├── Tests/
│   └── ZPasswordCoreTests/
│       └── ZPasswordCoreTests.swift     # 12 项核心安全与功能单元测试
├── scripts/
│   ├── generate_icon.swift              # CoreGraphics 高清多分辨率 .icns 图标生成器
│   ├── run_tests.sh                     # 一键运行核心单元测试脚本
│   └── build_release.sh                 # 一键编译 Release、签名并打包 .app / .dmg 脚本
└── dist/
    ├── z-password.app                   # 已编译签名的 macOS 应用程序（内置 `zp` CLI）
    ├── zp                               # 独立 `zp` 命令行可执行文件
    └── z-password-1.1.0.dmg             # macOS 拖拽安装包
```

---

## 安装与使用

### 直接安装（推荐）
> **系统要求**：macOS 14.0（Sonoma）及以上，Apple Silicon（M1 / M2 / M3 / M4，`arm64`）。

1. 双击打开 `dist/z-password-1.1.0.dmg`，任选以下一种安装方式：
   - **一键安装向导（推荐，自动同时安装 App + `zp` 命令）**：双击 **`Install z-password.pkg`**，安装完成后 `/Applications/z-password.app` 与 `/usr/local/bin/zp` 将全部就绪。
   - **拖拽安装**：将 **z-password.app** 拖入 **Applications（应用程序）** 并打开一次，应用启动时会自动将 `zp` 软链接到可写的 `/opt/homebrew/bin` 或 `/usr/local/bin`（或在「设置」中点击「一键安装 zp 命令」）。
2. **首次打开手动放行（仅需操作一次）**：
   由于预编译安装包采用本地 Ad-hoc 签名（未经 Apple 付费开发者证书签名与公证），从网络下载后 macOS 会附加隔离属性，首次双击可能会提示 **“无法验证开发者”** 或 **“应用已损坏，无法打开”**。任选以下一种方式放行即可永久正常使用：

   - **方式一：终端一键放行（推荐，最稳妥）**：
     打开「终端（Terminal）」，执行以下命令清除隔离属性：
     ```bash
     xattr -cr /Applications/z-password.app
     ```
     执行完成后，直接双击「应用程序」中的 **z-password** 即可正常打开。

   - **方式二：系统设置图形界面放行（无需终端）**：
     1. 先尝试双击打开 **z-password.app**，看到拦截提示后点击「完成 / 取消」。
     2. 打开 **系统设置 → 隐私与安全性**。
     3. 向下滚动到「安全性」区域，找到 `z-password` 旁的 **「仍要打开」** 按钮，输入 Mac 密码或验证触控 ID 即可。

### 从源码自行构建与测试
要求：macOS 14+ 与 Apple Swift 6 工具链（Xcode 或 Command Line Tools）。

```bash
# 运行全部核心单元测试
./scripts/run_tests.sh

# 一键编译 Release 并重新生成 dist/z-password.app 和 dist/z-password-1.0.1.dmg
./scripts/build_release.sh
```

### 使用 `zp` 命令行工具进行自动化
将应用内置的 `zp` 软链接到 `PATH`：

```bash
sudo ln -sf /Applications/z-password.app/Contents/MacOS/zp /usr/local/bin/zp
```

常用自动化示例：

```bash
# 生成 24 位随机强密码并安全复制到剪贴板
zp generate --length 24 --copy

# 生成易记短语并直接保存到密码库
zp generate --mode passphrase --words 5 --save "生产数据库" --tag automation

# 在 Shell 脚本中安全读取单个字段（stdout 仅输出纯值）
TOKEN=$(zp get "OpenAI API" --field password)

# 获取实时 TOTP 两步验证码
zp totp "GitHub" --copy

# 密文不落盘地注入子进程环境变量（仅允许访问带 #automation 标签的条目）
zp run --tag automation --map API_KEY="OpenAI API:password" -- ./deploy.sh
API_KEY="zp://OpenAI API/password" zp run --tag automation -- python3 sync.py

# 创建与个人主库隔离的独立自动化子库
zp --vault ~/automation.zpvault init --name "自动化专用库"

# 在终端输出 JSON 格式的安全体检报告
zp audit --json
```

---

## 常用快捷键

| 快捷键 | 功能 |
|---|---|
| `⌘N` | 新建密码条目 |
| `⌘G` | 打开强密码生成器 |
| `⌘⇧C` | 复制当前选中条目的密码 |
| `⌘⇧U` | 复制当前选中条目的用户名 |
| `⌘⇧K` | 立即清空剪贴板 |
| `⌘L` | 立即锁定密码库并清空内存密钥 |
| `⌘,` | 打开安全设置与备份管理 |
