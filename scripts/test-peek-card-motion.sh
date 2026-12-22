#!/bin/bash
# The Peek's own card moving with its page in it (PeekCardMotion), its host views (PeekInWindowHost) and shadow (PeekDimPanel).
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/cra-peek-motion.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
source scripts/harness-cracore.sh
W=Sources/Cra/UI/Windows
xcrun swiftc -swift-version 5 -parse-as-library ${CRA_TEST_SWIFTC_FLAGS:-} \
  "${CRACORE[@]}" $W/PeekMotion.swift $W/PeekCardMotion.swift $W/PeekInWindowHost.swift $W/PeekDimPanel.swift \
  Sources/Cra/UI/ReduceMotion.swift Tests/PeekCardMotionTests.swift \
  -o "$TEST_DIR/peek-motion-tests"
"$TEST_DIR/peek-motion-tests"
[ -z "${CRA_TEST_KEEP:-}" ] || cp "$TEST_DIR/peek-motion-tests" "$CRA_TEST_KEEP/"
