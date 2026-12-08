#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"

if [ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]; then
    export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
elif [ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk" ]; then
    export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk"
fi

EXTRA_FLAGS=()
if [ -f "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib" ]; then
    EXTRA_FLAGS+=(-Xswiftc -load-plugin-library -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib)
fi

cd "${ROOT_DIR}"
swift test --disable-sandbox --scratch-path /tmp/zp-test-26 "${EXTRA_FLAGS[@]}"

ZP_BIN="$(find /tmp/zp-test-26 -type f -name "zp" \( -path "*/Debug/*" -o -path "*/debug/*" \) | grep -v '\.dSYM' | head -n 1)"
if [ -n "${ZP_BIN}" ] && [ -x "${ZP_BIN}" ]; then
    bash "${ROOT_DIR}/scripts/test_cli.sh" "${ZP_BIN}"
fi
