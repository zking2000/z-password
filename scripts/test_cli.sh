#!/bin/bash
set -euo pipefail

ZP="${1:-}"
if [ -z "${ZP}" ] || [ ! -x "${ZP}" ]; then
    echo "Usage: $0 <path-to-zp-binary>" >&2
    exit 1
fi

TEST_DIR="/tmp/zp-cli-e2e-$$"
VAULT="${TEST_DIR}/test.zpvault"
mkdir -p "${TEST_DIR}"
trap 'rm -rf "${TEST_DIR}"' EXIT

echo "==> Running zp CLI end-to-end integration tests against: ${ZP}"

echo "  [1/12] version & offline password generation"
"${ZP}" --version | grep -q "zp 1.1.0"
GEN_PW="$("${ZP}" generate --length 24)"
test "${#GEN_PW}" -eq 24

echo "  [2/12] init isolated encrypted vault via stdin"
printf '%s\n' "Master#TestPass!2026" | "${ZP}" --vault "${VAULT}" init \
    --name "CLI Test Vault" --iterations 15000 --password-stdin --json | grep -q "CLI Test Vault"

echo "  [3/12] wrong master password must fail"
if ZP_MASTER_PASSWORD="WrongPassword!" "${ZP}" --vault "${VAULT}" list 2>/dev/null; then
    echo "FAIL: wrong master password unexpectedly succeeded" >&2
    exit 1
fi

export ZP_MASTER_PASSWORD="Master#TestPass!2026"

echo "  [4/12] add item with custom field, TOTP & tags"
ZP_ITEM_PASSWORD="sk-live-super-secret-999" "${ZP}" --vault "${VAULT}" add \
    --title "OpenAI Prod" \
    --category apiKey \
    --username "org-prod" \
    --totp "JBSWY3DPEHPK3PXP" \
    --tag automation --tag dev \
    --field "region=us-west-2" \
    --notes "Production API key" >/dev/null

echo "  [5/12] add untagged personal item"
ZP_ITEM_PASSWORD="bank-pin-do-not-leak" "${ZP}" --vault "${VAULT}" add \
    --title "Personal Bank" \
    --category card \
    --username "card-4242" >/dev/null

echo "  [6/12] generate --save passphrase"
"${ZP}" --vault "${VAULT}" generate --mode passphrase --words 4 --save "Staging DB" --tag automation >/dev/null

echo "  [7/12] list, get --field, custom field & live TOTP"
"${ZP}" --vault "${VAULT}" list --tag automation --json | grep -q "OpenAI Prod"
test "$("${ZP}" --vault "${VAULT}" get "OpenAI Prod" --field password)" = "sk-live-super-secret-999"
test "$("${ZP}" --vault "${VAULT}" get "OpenAI Prod" --field region)" = "us-west-2"
GOT_TOTP="$("${ZP}" --vault "${VAULT}" totp "OpenAI Prod")"
test "${#GOT_TOTP}" -eq 6

echo "  [8/12] zp run secret injection + master password stripping"
INJECTED_OUT="$(API_KEY="zp://OpenAI Prod/password" "${ZP}" --vault "${VAULT}" run \
    --tag automation --map REGION="OpenAI Prod:region" \
    -- sh -c 'printf "%s|%s|%s" "$API_KEY" "$REGION" "${ZP_MASTER_PASSWORD:-STRIPPED}"')"
test "${INJECTED_OUT}" = "sk-live-super-secret-999|us-west-2|STRIPPED"

echo "  [9/12] zp run --tag scope isolation blocks untagged items"
if "${ZP}" --vault "${VAULT}" run --tag automation --map BANK="Personal Bank:password" -- sh -c 'echo "$BANK"' 2>/dev/null; then
    echo "FAIL: --tag scope should have blocked Personal Bank" >&2
    exit 1
fi

echo "  [10/12] update rotates password and preserves password history"
"${ZP}" --vault "${VAULT}" update "OpenAI Prod" --generate --length 28 >/dev/null
"${ZP}" --vault "${VAULT}" get "OpenAI Prod" --json | grep -q "sk-live-super-secret-999"

echo "  [11/12] audit, encrypted export, CSV export & CSV import into fresh vault"
"${ZP}" --vault "${VAULT}" audit --json | grep -q '"score"'
"${ZP}" --vault "${VAULT}" export --format zpvault --output "${TEST_DIR}/backup.zpvault" >/dev/null
test -f "${TEST_DIR}/backup.zpvault"
"${ZP}" --vault "${VAULT}" export --format csv --output "${TEST_DIR}/export.csv" >/dev/null
test -f "${TEST_DIR}/export.csv"
IMPORT_VAULT="${TEST_DIR}/imported.zpvault"
"${ZP}" --vault "${IMPORT_VAULT}" init --name "Import Target" --iterations 15000 >/dev/null
"${ZP}" --vault "${IMPORT_VAULT}" import --format csv --input "${TEST_DIR}/export.csv" >/dev/null
"${ZP}" --vault "${IMPORT_VAULT}" list --json | grep -q "OpenAI Prod"

echo "  [12/12] soft delete & permanent delete"
"${ZP}" --vault "${VAULT}" delete "Staging DB" >/dev/null
"${ZP}" --vault "${VAULT}" delete "Personal Bank" --permanent >/dev/null
if "${ZP}" --vault "${VAULT}" get "Personal Bank" 2>/dev/null; then
    echo "FAIL: permanently deleted item still found" >&2
    exit 1
fi

echo "✅ ALL 12 END-TO-END zp CLI TESTS PASSED!"
