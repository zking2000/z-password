# z-password for macOS

**English** | [简体中文](./README.zh-CN.md)

**z-password** is a native, zero-knowledge encrypted password manager for macOS built with SwiftUI and Apple CryptoKit. Inspired by 1Password and Apple Passwords, it pairs a refined three-column macOS interface with strong password generation, security health auditing, and hardened local encryption.

---

## Key Features

### 1. Strong Password & Passphrase Generator
- **Cryptographically Secure Random Passwords**: Powered by `SecRandomCopyBytes`, unbiased rejection sampling, and CSPRNG Fisher-Yates shuffling. Supports 8–64 character length, guaranteed inclusion of every enabled character class (uppercase, lowercase, digits, symbols), and **ambiguous character exclusion** (`0/O/1/l/I/|`).
- **Memorable Passphrases (Diceware)**: Built-in curated 512-word unambiguous wordlist with 3–10 words, customizable separators, title-case capitalization, and optional random digit enhancement.
- **Real-Time Entropy & Strength Analysis**: Computes effective entropy (bits) and estimated offline cracking time, with **1Password-style color-coded character highlighting** (letters, digits, and symbols in distinct colors) and a one-click **"Save as New Item"** workflow.

### 2. Clear, Organized Password Management
- **Five Categories + Favorites + Custom Tags**: Logins, Payment Cards, Secure Notes, API Keys & Licenses, and Identities.
- **Clear Naming & Visual Badges**: Custom human-friendly titles, accent color swatches, and crisp category/monogram badges.
- **Rich Item Details**: Username/email, password (with reveal toggle, **Large Type** character-by-character viewer, and inline quick generator), clickable multi-URL links, **detailed notes & descriptions**, unlimited **custom fields** (text, concealed secret, URL, email), automatic **password history** (up to 20 previous versions), and a recoverable **Trash** bin.
- **Built-In Two-Factor Authentication (TOTP / 2FA)**: Supports raw Base32 secrets and `otpauth://totp/...` URIs with RFC 6238 live code generation and a 30-second countdown ring.

### 3. Zero-Knowledge Encryption & Runtime Protection
- **Two-Tier Key Architecture (KEK + VEK)**:
  - Master Password + 256-bit random salt → `PBKDF2-HMAC-SHA512` (600,000 iterations) derives a 256-bit Key Encryption Key (KEK).
  - The KEK wraps an independent 256-bit Vault Encryption Key (VEK) with `AES-256-GCM`, allowing instant atomic master password rotation.
  - Vault payloads are encrypted using the VEK with a **fresh random 96-bit nonce on every save** and `AES-256-GCM` authenticated encryption, binding envelope headers via AAD to detect any tampering.
- **Atomic Persistence & Rolling Encrypted Backups**: Writes to a temporary file (`0600` permissions), flushes with `F_FULLFSYNC`, and swaps atomically via `replaceItemAt` inside a `0700`-protected directory. Automatically retains the latest 15 encrypted snapshots for one-click recovery.
- **Touch ID & Auto-Lock Hygiene**: Optional Touch ID unlock storing the VEK in the local macOS Keychain (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`), configurable idle auto-lock, automatic lock on Mac sleep/screen lock, instant `⌘L` lock, and active memory zeroization (`memset_s`) on lock.
- **Concealed Auto-Clearing Clipboard**: Marks copied secrets with `org.nspasteboard.ConcealedType` and `org.nspasteboard.TransientType` so clipboard managers ignore them, and clears the pasteboard automatically after the countdown (only if unchanged).

### 4. Security Watchtower & Migration
- **Security Audit Dashboard (Watchtower)**: Real-time 0–100 vault health score scanning for weak passwords, reused password groups, aged passwords (>180 days), and logins missing 2FA—with one-click navigation to fix issues.
- **Backup, Export & Import**: Export/restore encrypted `.zpvault` backups, plus RFC 4180 CSV import/export compatible with 1Password, Chrome, and Bitwarden (plaintext CSV export requires master password re-verification).

### 5. `zp` Command-Line Interface (Automation CLI)
- **Bundled Native CLI**: Ships right inside `z-password.app/Contents/MacOS/zp` and shares the exact same `ZPasswordCore` encryption, atomic vault storage, and Touch ID Keychain unlock.
- **Zero-Disk Secret Injection (`zp run`)**: Resolves `zp://ItemTitle/field` environment references or `--map ENV=Item:field` bindings directly into child processes without ever writing plaintext secrets to disk (supports `--tag` scope restriction for least privilege).
- **Full Scriptable CRUD & JSON Output**: `init`, `list`, `get --field`, `totp`, `add`, `update`, `delete`, `generate --save`, `audit`, `export`, and `import` with `--json`, `--biometric`, `--password-stdin`, and custom `--vault` support.

---

## Project Structure

```text
z-password/
├── Package.swift                        # Swift 6 Package manifest
├── Sources/
│   ├── ZPasswordCore/                   # Core crypto & domain logic (UI-free, fully unit-tested)
│   │   ├── Models.swift                 # Vault, item, custom field, settings & sorting models
│   │   ├── CryptoEngine.swift           # PBKDF2-HMAC-SHA512 + AES-256-GCM two-tier crypto engine
│   │   ├── VaultStorage.swift           # Atomic persistence, 0600 permissions & rolling backups
│   │   ├── PasswordGenerator.swift      # CSPRNG password / Diceware passphrase generator & evaluator
│   │   ├── TOTPGenerator.swift          # RFC 6238 TOTP generator & otpauth URI parser
│   │   ├── SecurityAuditor.swift        # Watchtower password health auditor
│   │   └── CSVTransfer.swift            # RFC 4180 CSV import/export
│   └── ZPasswordApp/                    # Native macOS SwiftUI application
│       ├── ZPasswordApp.swift           # App entry point & menu commands
│       ├── VaultStore.swift             # Observable state store & persistence coordinator
│       ├── SecurityServices.swift       # ClipboardGuard, Touch ID Keychain & AutoLockMonitor
│       ├── Theme.swift                  # Colors, color-coded password text, badges & cards
│       ├── OnboardingAndLockView.swift  # First-run setup & lock screen
│       ├── MainVaultView.swift          # Three-column main interface & clipboard toast
│       ├── ItemDetailView.swift         # Item detail view, Large Type popover & live TOTP card
│       ├── ItemEditorSheet.swift        # Add/Edit sheet with inline quick generator
│       ├── PasswordGeneratorView.swift  # Standalone password generator studio
│       ├── WatchtowerView.swift         # Security Watchtower audit dashboard
│       └── SettingsView.swift           # Security settings, backups & crypto specs
│   └── ZPasswordCLI/                    # Native `zp` CLI for automation & secret injection
│       ├── ZPasswordCLI.swift           # Subcommands: init, list, get, totp, add, update, run, audit...
│       ├── CLIParser.swift              # Flag/option & passthrough `--` argument parser
│       └── CLIIO.swift                  # Hidden TTY prompt, concealed clipboard & Touch ID bridge
├── Tests/
│   └── ZPasswordCoreTests/
│       └── ZPasswordCoreTests.swift     # 12 Swift Testing unit tests covering crypto & core features
├── scripts/
│   ├── generate_icon.swift              # CoreGraphics multi-resolution .icns icon generator
│   ├── run_tests.sh                     # Test runner script
│   └── build_release.sh                 # One-step Release build, signing & .app/.dmg packager
└── dist/
    ├── z-password.app                   # Compiled & signed macOS application bundle (includes `zp` CLI)
    ├── zp                               # Standalone CLI binary
    └── z-password-1.1.0.dmg             # macOS drag-to-Applications installer image
```

---

## Installation & Building from Source

### Install Prebuilt Package (Recommended)
> **System Requirements**: macOS 14.0 (Sonoma) or later on Apple Silicon (`arm64`).

1. Double-click `dist/z-password-1.1.0.dmg`, then choose either:
   - **One-Step Installer (Recommended — installs App + `zp` CLI together)**: Double-click **`Install z-password.pkg`** to install both `/Applications/z-password.app` and `/usr/local/bin/zp` automatically.
   - **Drag & Drop**: Drag **z-password.app** into **Applications** and open it once—`z-password` automatically links `zp` into `/opt/homebrew/bin` or `/usr/local/bin` if writable (or click **Install zp CLI** in Settings).
2. **First Launch — Bypassing macOS Gatekeeper (Required once)**:
   Because the prebuilt package uses local ad-hoc code signing (not signed with a paid Apple Developer ID / notarized), macOS adds a quarantine flag to downloaded copies and may warn *"z-password cannot be opened because the developer cannot be verified"* or *"is damaged and can't be opened"*. You only need to allow it once using either method below:

   - **Method 1 — Terminal (Fastest & Most Reliable)**:
     ```bash
     xattr -cr /Applications/z-password.app
     ```
     Then double-click **z-password** in Applications to launch normally.

   - **Method 2 — System Settings (No Terminal Needed)**:
     1. Try opening **z-password.app** once and dismiss the warning dialog.
     2. Open **System Settings → Privacy & Security**.
     3. Scroll down to the **Security** section and click **Open Anyway** next to `z-password`, then authenticate with your Mac password or Touch ID.

### Build & Test from Source
Requires macOS 14+ and Apple Swift 6 toolchain (Xcode or Command Line Tools).

```bash
# Run all core unit tests
./scripts/run_tests.sh

# Build Release binary, generate AppIcon.icns, sign .app, and package .dmg
./scripts/build_release.sh
```

### Using the `zp` CLI for Automation
Link the bundled `zp` binary into your `PATH`:

```bash
sudo ln -sf /Applications/z-password.app/Contents/MacOS/zp /usr/local/bin/zp
```

Common automation workflows:

```bash
# Generate a 24-char strong password and copy (concealed)
zp generate --length 24 --copy

# Generate and save directly into the vault with an automation tag
zp generate --mode passphrase --words 5 --save "Prod DB" --tag automation

# Fetch a single field for shell scripts (stdout contains only the raw value)
TOKEN=$(zp get "OpenAI API" --field password)

# Output live TOTP 2FA code
zp totp "GitHub" --copy

# Zero-disk secret injection into child processes (restricted to #automation items)
zp run --tag automation --map API_KEY="OpenAI API:password" -- ./deploy.sh
API_KEY="zp://OpenAI API/password" zp run --tag automation -- python3 sync.py

# Use a dedicated isolated automation vault
zp --vault ~/automation.zpvault init --name "Automation Vault"

# Run Watchtower security audit in JSON format
zp audit --json
```

---

## Keyboard Shortcuts

| Shortcut | Action |
|---|---|
| `⌘N` | New vault item |
| `⌘G` | Open Password Generator |
| `⌘⇧C` | Copy selected item's password |
| `⌘⇧U` | Copy selected item's username |
| `⌘⇧K` | Clear clipboard immediately |
| `⌘L` | Lock vault and wipe keys from memory |
| `⌘,` | Open Settings & Backup |
