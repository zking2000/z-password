#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="z-password"
BUNDLE_ID="com.zpassword.app"
VERSION="1.0.1"
BUILD_NUMBER="2"

DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
DMG_STAGING="/tmp/z-password-dmg-staging"
DMG_OUTPUT="${DIST_DIR}/${APP_NAME}-${VERSION}.dmg"
SCRATCH_DIR="/tmp/zp-build-26"
ICON_WORK="/tmp/zp-icon-work"

echo "==> [1/6] Locating compatible macOS SDK..."
if [ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]; then
    export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
elif [ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk" ]; then
    export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk"
else
    export SDKROOT="$(xcrun --show-sdk-path)"
fi
echo "    Using SDK: ${SDKROOT}"

export CLANG_MODULE_CACHE_PATH="/tmp/clang-module-cache-pkg"
export SWIFTPM_MODULECACHE_OVERRIDE="/tmp/swiftpm-modulecache-pkg"
export TMPDIR="/tmp"

echo "==> [2/6] Building Release binary..."
cd "${ROOT_DIR}"
swift build -c release --disable-sandbox --scratch-path "${SCRATCH_DIR}"

BINARY_PATH="$(find "${SCRATCH_DIR}" -type f -name "${APP_NAME}" -path "*/Release/*" -o -type f -name "${APP_NAME}" -path "*/release/*" | grep -v '\.dSYM' | head -n 1)"
if [ -z "${BINARY_PATH}" ] || [ ! -x "${BINARY_PATH}" ]; then
    echo "ERROR: Built executable '${APP_NAME}' not found under ${SCRATCH_DIR}" >&2
    exit 1
fi
echo "    Binary: ${BINARY_PATH}"

echo "==> [3/6] Generating high-resolution AppIcon.icns..."
rm -rf "${ICON_WORK}"
mkdir -p "${ICON_WORK}"
swift "${ROOT_DIR}/scripts/generate_icon.swift" "${ICON_WORK}/icon_1024.png" "${ICON_WORK}/AppIcon.icns"

echo "==> [4/6] Assembling ${APP_NAME}.app bundle..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" "${APP_BUNDLE}/Contents/Resources"

cp "${BINARY_PATH}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
chmod +x "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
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

echo "==> [5/6] Signing ${APP_NAME}.app (ad-hoc)..."
codesign --force --deep --sign - --identifier "${BUNDLE_ID}" "${APP_BUNDLE}"
codesign --verify --deep --strict "${APP_BUNDLE}"

echo "==> [6/6] Packaging compressed DMG installer..."
rm -rf "${DMG_STAGING}" "${DMG_OUTPUT}"
mkdir -p "${DMG_STAGING}"
cp -R "${APP_BUNDLE}" "${DMG_STAGING}/"
ln -s /Applications "${DMG_STAGING}/Applications"

cat > "${DMG_STAGING}/INSTALL.txt" <<TXT
z-password for macOS v${VERSION} — Installation Guide (安装说明)
===========================================================

[English]
1. Drag "z-password.app" into the "Applications" folder to install.
2. First Launch (Local Ad-hoc Signed Build):
   If macOS warns that the developer cannot be verified:
   - Control-click "z-password.app" in Applications -> choose "Open" -> click "Open";
   - Or run in Terminal: xattr -cr /Applications/z-password.app
3. Privacy & Encryption:
   All vault data is stored locally under ~/Library/Application Support/z-password/
   and protected with zero-knowledge AES-256-GCM encryption.

-----------------------------------------------------------

[简体中文]
1. 将「z-password.app」拖拽到「Applications（应用程序）」文件夹中即可完成安装。
2. 首次启动（本地 Ad-hoc 签名版本）：
   如 macOS 提示"无法验证开发者"：
   - 请在「应用程序」中按住 Control 键点击 z-password.app → 选择「打开」→ 点击「仍要打开」；
   - 或在终端执行：xattr -cr /Applications/z-password.app
3. 隐私与加密存储：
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

rm -rf "${DMG_STAGING}" "${ICON_WORK}"

echo ""
echo "✅ Packaging succeeded!"
echo "   App Bundle : ${APP_BUNDLE}"
echo "   DMG Package: ${DMG_OUTPUT}"
ls -lh "${DMG_OUTPUT}"
