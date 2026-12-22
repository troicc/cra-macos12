#!/bin/bash
# Picks the Xcode the macOS 12 build is made with on GitHub's Macs, which have several: 16.4 (Swift 6.1), else the newest 16.
# Sorted by name, 16.0 came first, whose compiler crashes on CraCore's tests.
for app in /Applications/Xcode_16.4*.app $(ls -d /Applications/Xcode_16*.app 2>/dev/null | sort -rV); do
  [ -d "$app" ] || continue
  sudo xcode-select -s "$app" && swift --version 2>&1 | head -1
  exit
done
echo "No Xcode 16 on this Mac" >&2; exit 1
