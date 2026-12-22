#!/bin/bash
# A window Chromium draws a page in shows it where its clicks land, however it was laid out before: real windows, never on
# screen, no Chromium (ChromiumOwnWindow).
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/cra-own-window.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library ${CRA_TEST_SWIFTC_FLAGS:-} \
  Sources/Cra/UI/Windows/ChromiumOwnWindow.swift Tests/ChromiumOwnWindowTests.swift \
  -o "$TEST_DIR/chromium-own-window-tests"
"$TEST_DIR/chromium-own-window-tests"
[ -z "${CRA_TEST_KEEP:-}" ] || cp "$TEST_DIR/chromium-own-window-tests" "$CRA_TEST_KEEP/"
