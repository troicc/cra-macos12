#!/bin/bash
# StockPage, the page class of a stock CEF (docs/macos12.md), against the bridge's own header with a stand-in for Chromium:
# Back and Forward over a relaunch, sound, and what it answers for the Cra.* methods. No window, no engine.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/cra-stock-page.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
# CraCore from its package's own build (`swift test` leaves it): the port's CraCore has the Perception package under it, which
# upstream's harness-cracore.sh doesn't know.
BUILT=Packages/CraCore/.build/debug
[ -e "$BUILT/CraCore.build" ] || swift build --package-path Packages/CraCore -Xswiftc -suppress-warnings >/dev/null
MODULES="$BUILT/Modules"; [ -d "$MODULES" ] || MODULES="$BUILT"
OBJECTS=()
for t in CraCore Perception PerceptionCore IssueReporting IssueReportingPackageSupport; do
  while IFS= read -r o; do OBJECTS+=("$o"); done < <(find -L "$BUILT/$t.build" -name '*.o' 2>/dev/null)
done
CRACORE=(-I "$MODULES" Sources/Cra/App/CraCoreExports.swift "${OBJECTS[@]}")
cat > "$TEST_DIR/module.modulemap" <<MAP
module CraEngine {
  header "$PWD/Sources/CraEngine/include/CraEngine.h"
  header "$PWD/Tests/StockPageSupport/StubEngine.h"
  export *
}
MAP
xcrun clang -fobjc-arc -c Tests/StockPageSupport/StubEngine.m -o "$TEST_DIR/stub.o"
xcrun swiftc -swift-version 5 -parse-as-library ${CRA_TEST_SWIFTC_FLAGS:-} -I "$TEST_DIR" \
  "${CRACORE[@]}" Sources/Cra/Services/CEF/StockPage.swift Tests/StockPageTests.swift "$TEST_DIR/stub.o" -o "$TEST_DIR/stock-page-tests"
"$TEST_DIR/stock-page-tests"
[ -z "${CRA_TEST_KEEP:-}" ] || cp "$TEST_DIR/stock-page-tests" "$CRA_TEST_KEEP/"
