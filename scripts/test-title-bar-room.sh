#!/bin/bash
# The traffic lights in a title row taller than AppKit's title bar (TitleBarRoom, CraMonterey): whole, pressed and hovered,
# with the row's own buttons beside them. Only macOS 12 and 13 need it: run it on such a Mac (scripts/macos12/check.sh does).
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d /tmp/cra-title-bar-room.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
clang -fobjc-arc -mmacosx-version-min=12.0 -Wno-deprecated-declarations -I Sources/CraEngine/include \
  -c -o "$TEST_DIR/monterey.o" Sources/CraEngine/CraMonterey.m
xcrun swiftc -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macosx12.0" -import-objc-header Sources/CraEngine/include/CraMonterey.h \
  Sources/Cra/UI/Windows/TitleBarRoom.swift Tests/TitleBarRoomTests.swift "$TEST_DIR/monterey.o" -framework CoreServices -o "$TEST_DIR/room"
"$TEST_DIR/room"
