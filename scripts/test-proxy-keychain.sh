#!/bin/bash
# The passwords of profiles' proxies over an update of Cra (Sources/Cra/Services/ProxyKeychain.swift): two programs that macOS takes
# for two builds, on a throwaway keychain. A build may write into the other's item but can't read or delete it.
set -euo pipefail
cd "$(dirname "$0")/.."
DIR="$(mktemp -d "${TMPDIR:-/tmp}/cra-proxy-keychain.XXXXXX")"
KEYCHAIN="$DIR/test.keychain-db"
trap 'security delete-keychain "$KEYCHAIN" 2>/dev/null; rm -rf "$DIR"' EXIT
sed '/^import CraCore$/d' Sources/Cra/Services/ProxyKeychain.swift > "$DIR/ProxyKeychain.swift"
for build in old new; do
  printf 'let thisBuild = "%s"\n' "$build" > "$DIR/$build.swift"
  xcrun swiftc -swift-version 5 -suppress-warnings -parse-as-library "$DIR/ProxyKeychain.swift" Tests/ProxyKeychainTests.swift "$DIR/$build.swift" -o "$DIR/$build" &
done
wait
for build in old new; do codesign -f -s - "$DIR/$build" 2>/dev/null; done
security create-keychain -p test "$KEYCHAIN"
A="Profile 6AA6D44A 203.0.113.7:7277"; B="Default 203.0.113.7:7277"
failed=0
is() {  # is <what> <expected> <build> <arguments…>
  local what="$1" want="$2" got; got="$("$DIR/$3" "$KEYCHAIN" "${@:4}")" || true
  if [ "$got" = "$want" ]; then echo "ok: $what"; else echo "FAILED: $what (wanted “$want”, got “$got”)"; failed=1; fi
}
is "nothing at first" nothing old read "$A"
is "a build saves a password" saved old save "$A" one
is "and reads it" one old read "$A"
is "it saves another in its place" saved old save "$A" two
is "and reads that" two old read "$A"
is "the next build can't read it unasked" nothing new read "$A"
is "typed again there, it is saved" saved new save "$A" three
is "and that build reads it from then on" three new read "$A"
is "the build before has the same" three old read "$A"
is "once more" saved new save "$A" four
is "which the new one reads" four new read "$A"
is "and the old one" four old read "$A"
is "one account, however many items" "$A" new accounts "$A"
is "another profile's is its own" nothing new read "$B"
is "removed by the new build" removed new remove "$A"
is "it is gone there" nothing new read "$A"
is "and for the old one" nothing old read "$A"
is "and no account is left" "" new accounts "$A"
is "saved once more after that" saved new save "$A" five
is "it is back" five new read "$A"
[ "$failed" = 0 ] && echo "ProxyKeychain: all passed" || { echo "ProxyKeychain: failed"; exit 1; }
