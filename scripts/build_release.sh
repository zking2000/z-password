#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="z-password"
BUNDLE_ID="com.zpassword.app"
VERSION="1.1.0"
BUILD_NUMBER="3"

DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
PKG_OUTPUT="${DIST_DIR}/Install-${APP_NAME}-${VERSION}.pkg"
PKG_ROOT="/tmp/z-password-pkg-root"
PKG_SCRIPTS="/tmp/z-password-pkg-scripts"
DMG_STAGING="/tmp/z-password-dmg-staging"
DMG_OUTPUT="${DIST_DIR}/${APP_NAME}-${VERSION}.dmg"
ZIP_OUTPUT="${DIST_DIR}/${APP_NAME}-${VERSION}.zip"
SCRATCH_DIR="/tmp/zp-build-26"
ICON_WORK="/tmp/zp-icon-work"

echo "==> [1/7] Locating compatible macOS SDK..."
if [ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]; then
    export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
elif [ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk" ]; then
    export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk"
else
    export SDKROOT="$(xcrun --show-sdk-path)"
fi
echo "    Using SDK: ${SDKROOT}"

export CLANG_MODULE_CACHE_PATH="/tmp/clang-module-cache-26"
export SWIFTPM_MODULECACHE_OVERRIDE="/tmp/swiftpm-modulecache-26"
export TMPDIR="/tmp"

echo "==> [2/7] Building Release binaries (z-password + zp)..."
cd "${ROOT_DIR}"
swift build -c release --disable-sandbox --scratch-path "${SCRATCH_DIR}"

BINARY_PATH="$(find "${SCRATCH_DIR}" -type f -name "${APP_NAME}" \( -path "*/Release/*" -o -path "*/release/*" \) | grep -v '\.dSYM' | head -n 1)"
CLI_BINARY_PATH="$(find "${SCRATCH_DIR}" -type f -name "zp" \( -path "*/Release/*" -o -path "*/release/*" \) | grep -v '\.dSYM' | head -n 1)"
if [ -z "${BINARY_PATH}" ] || [ ! -x "${BINARY_PATH}" ]; then
    echo "ERROR: Built executable '${APP_NAME}' not found under ${SCRATCH_DIR}" >&2
    exit 1
fi
if [ -z "${CLI_BINARY_PATH}" ] || [ ! -x "${CLI_BINARY_PATH}" ]; then
    echo "ERROR: Built CLI executable 'zp' not found under ${SCRATCH_DIR}" >&2
    exit 1
fi
echo "    App Binary: ${BINARY_PATH}"
echo "    CLI Binary: ${CLI_BINARY_PATH}"

echo "==> [3/7] Generating high-resolution AppIcon.icns..."
rm -rf "${ICON_WORK}"
mkdir -p "${ICON_WORK}"
swift "${ROOT_DIR}/scripts/generate_icon.swift" "${ICON_WORK}/icon_1024.png" "${ICON_WORK}/AppIcon.icns"

echo "==> [4/7] Assembling ${APP_NAME}.app bundle (with bundled zp CLI)..."
mkdir -p "${DIST_DIR}"
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" "${APP_BUNDLE}/Contents/Resources"

cp "${BINARY_PATH}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
chmod +x "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
cp "${CLI_BINARY_PATH}" "${APP_BUNDLE}/Contents/MacOS/zp"
chmod +x "${APP_BUNDLE}/Contents/MacOS/zp"
cp "${CLI_BINARY_PATH}" "${DIST_DIR}/zp"
chmod +x "${DIST_DIR}/zp"
cp "${ICON_WORK}/AppIcon.icns" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"

cat > "${APP_BUNDLE}/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh-Hans</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © 2026 z-password. All rights reserved.</string>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeExtensions</key>
            <array>
                <string>zpvault</string>
            </array>
            <key>CFBundleTypeName</key>
            <string>z-password Encrypted Vault</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
        </dict>
    </array>
</dict>
</plist>
EOF

echo -n "APPL????" > "${APP_BUNDLE}/Contents/PkgInfo"

echo "==> [5/7] Signing ${APP_NAME}.app and zp (ad-hoc)..."
codesign --force --deep --sign - --identifier "${BUNDLE_ID}" "${APP_BUNDLE}"
codesign --verify --deep --strict "${APP_BUNDLE}"
codesign --force --sign - --identifier "${BUNDLE_ID}.cli" "${DIST_DIR}/zp"

echo "==> [6/7] Building macOS .pkg installer (installs App + /usr/local/bin/zp)..."
rm -rf "${PKG_ROOT}" "${PKG_SCRIPTS}" "${PKG_OUTPUT}"
mkdir -p "${PKG_ROOT}/Applications" "${PKG_SCRIPTS}"
cp -R "${APP_BUNDLE}" "${PKG_ROOT}/Applications/"

cat > "${PKG_SCRIPTS}/postinstall" <<'POST'
#!/bin/bash
set -e
mkdir -p /usr/local/bin
ln -sf /Applications/z-password.app/Contents/MacOS/zp /usr/local/bin/zp
if [ -d /opt/homebrew/bin ] && [ -L /opt/homebrew/bin/zp ]; then
    ln -sf /Applications/z-password.app/Contents/MacOS/zp /opt/homebrew/bin/zp
fi
exit 0
POST
chmod +x "${PKG_SCRIPTS}/postinstall"

pkgbuild \
    --root "${PKG_ROOT}" \
    --scripts "${PKG_SCRIPTS}" \
    --identifier "${BUNDLE_ID}.pkg" \
    --version "${VERSION}" \
    --install-location "/" \
    "${PKG_OUTPUT}"

echo "==> [7/7] Packaging compressed DMG & ZIP installer..."
rm -rf "${DMG_STAGING}" "${DMG_OUTPUT}" "${ZIP_OUTPUT}"
mkdir -p "${DMG_STAGING}"
cp "${PKG_OUTPUT}" "${DMG_STAGING}/Install z-password.pkg"
cp -R "${APP_BUNDLE}" "${DMG_STAGING}/"
ln -s /Applications "${DMG_STAGING}/Applications"

cat > "${DMG_STAGING}/INSTALL.txt" <<TXT
z-password for macOS v${VERSION} — Installation Guide (安装说明)
===========================================================

[English]
Option A — One-Step Installer (App + zp CLI automatically installed):
  Double-click "Install z-password.pkg" to install BOTH:
  - /Applications/z-password.app
  - /usr/local/bin/zp  (ready to use immediately in Terminal!)

Option B — Classic Drag & Drop:
  Drag "z-password.app" into "Applications" and launch it once.
  On launch, z-password automatically links "zp" into /opt/homebrew/bin or
  /usr/local/bin if writable, or you can click "Install zp CLI" in Settings.

First Launch (Local Ad-hoc Signed Build):
  If macOS warns that the developer cannot be verified:
  - Control-click the installer/app -> choose "Open" -> click "Open";
  - Or after installing, run: xattr -cr /Applications/z-password.app

Privacy & Encryption:
  All vault data is stored locally under ~/Library/Application Support/z-password/
  and protected with zero-knowledge AES-256-GCM encryption.

-----------------------------------------------------------

[简体中文]
方式 A — 一键安装向导（同时自动安装 App + zp 命令行工具，推荐）：
  双击「Install z-password.pkg」按提示完成安装，将同时部署：
  - /Applications/z-password.app
  - /usr/local/bin/zp（安装完即可直接在终端运行 zp 命令！）

方式 B — 经典拖拽安装：
  将「z-password.app」拖入「Applications（应用程序）」并打开一次。
  启动时应用会自动将 zp 软链接到可写的 /opt/homebrew/bin 或 /usr/local/bin，
  也可以在「设置 → 加密架构」中点击「一键安装 zp 命令」。

首次启动（本地 Ad-hoc 签名版本）：
  如 macOS 提示"无法验证开发者"：
  - 按住 Control 键点击安装包或应用图标 → 选择「打开」→ 点击「仍要打开」；
  - 或安装完成后在终端执行：xattr -cr /Applications/z-password.app

隐私与加密存储：
  所有密码数据仅保存在本机 ~/Library/Application Support/z-password/ 目录，
  采用零知识 AES-256-GCM 端到端加密。
TXT

hdiutil create \
    -volname "z-password ${VERSION}" \
    -srcfolder "${DMG_STAGING}" \
    -ov \
    -format UDZO \
    -imagekey zlib-level=9 \
    "${DMG_OUTPUT}"

(cd "${DIST_DIR}" && zip -9 "$(basename "${ZIP_OUTPUT}")" "$(basename "${DMG_OUTPUT}")")

rm -rf "${DMG_STAGING}" "${PKG_ROOT}" "${PKG_SCRIPTS}" "${ICON_WORK}"

echo ""
echo "✅ Packaging succeeded!"
echo "   App Bundle : ${APP_BUNDLE}"
echo "   PKG        : ${PKG_OUTPUT}"
echo "   DMG        : ${DMG_OUTPUT}"
echo "   ZIP        : ${ZIP_OUTPUT}"
ls -lh "${DIST_DIR}"
