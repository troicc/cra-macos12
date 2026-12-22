#!/bin/bash
# check.sh <Cra.app>: what only a Mac on macOS 12 can show, on a throwaway copy of the app, in under a minute.
#
# GitHub's runners are macOS 14 and newer, so what Monterey does differently is checked here, on real pixels and real
# menus (check/probe.m): whole traffic lights on the buttons' line, buttons in the title bar's band that take a press,
# a page menu that opens, round window corners, and the Library button's motion at the screen's own rate.
# The copy has a data folder and a home of its own, stays behind other windows and is the only process this ends:
# a Cra already running isn't touched. Pictures and logs stay in build/macos12-check.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
APP="${1:-$ROOT/build/Cra.app}"; EXE="$APP/Contents/MacOS/Cra"
[ -x "$EXE" ] || { echo "No Cra at $APP"; exit 2; }
RUN="${CRA_CHECK_DIR:-$ROOT/build/macos12-check}"; rm -rf "$RUN"; mkdir -p "$RUN/data" "$RUN/out" "$RUN/home/Downloads"; RUN="$(cd "$RUN" && pwd -P)"
clang -fobjc-arc -dynamiclib -arch arm64 -mmacosx-version-min=12.0 -framework Cocoa -framework QuartzCore \
  -Wno-deprecated-declarations -o "$RUN/probe.dylib" "$ROOT/scripts/macos12/check/probe.m" || exit 2
clang -fobjc-arc -arch arm64 -mmacosx-version-min=12.0 -framework Cocoa -framework QuartzCore -framework CoreServices -I "$ROOT/Sources/CraEngine/include" \
  -Wno-deprecated-declarations -o "$RUN/appkit" "$ROOT/scripts/macos12/check/appkit.m" "$ROOT/Sources/CraEngine/CraMonterey.m" || exit 2
"$RUN/appkit"; APPKIT=$?
: > "$RUN/cmd"; : > "$RUN/probe.cmd"
echo '{"hasSeenImportPrompt": true, "toolbarDefaultMigrated": true, "showToolbar": false, "warnBeforeQuitting": true, "disabledDefaultDeveloperHosts": ["127.0.0.1"]}' > "$RUN/data/settings.json"
python3 -I -u -m http.server 0 --bind 127.0.0.1 --directory "$ROOT/Tests/Fixtures/Pages" > "$RUN/server.log" 2>&1 & SERVER=$!
env CRA_DATA_DIR="$RUN/data" CRA_COMMAND_FILE="$RUN/cmd" CRA_TEST_BACKGROUND=1 CRA_ARC_DIR="$ROOT/Tests/Fixtures/Arc" \
  CFFIXED_USER_HOME="$RUN/home" CRA_PROBE_CMD="$RUN/probe.cmd" CRA_PROBE_OUT="$RUN/out" DYLD_INSERT_LIBRARIES="$RUN/probe.dylib" \
  "$EXE" -ApplePersistenceIgnoreState YES > "$RUN/stdout.log" 2>&1 & PID=$!
disown "$PID" "$SERVER"
trap 'kill "$PID" "$SERVER" 2>/dev/null; sleep 1; kill -KILL "$PID" 2>/dev/null' EXIT
LOG="$RUN/out/probe.log"; FAILED=$APPKIT
pass() { echo "✓ $1"; }
fail() { echo "✗ $1"; FAILED=1; }
app() { echo "$1" >> "$RUN/cmd"; }
probe() { echo "$1" >> "$RUN/probe.cmd"; }
# until <seconds> <regex> <file…>: the last matching line, once there is one
until_line() { local n=$(($1 * 10)) re="$2"; shift 2; for _ in $(seq 1 "$n"); do grep -hE "$re" "$@" 2>/dev/null | tail -1 | grep . && return 0; sleep 0.1; done; return 1; }
until_line 30 "pid $PID reads commands" "$RUN"/data/cra*.log > /dev/null && until_line 5 "probe ready" "$LOG" > /dev/null || { fail "Cra starts"; tail -5 "$RUN/stdout.log"; exit 1; }
pass "Cra starts"
PORT="$(sed -n 's/.*port \([0-9]*\).*/\1/p' "$RUN/server.log" | head -1)"
app "cra://open?url=http://127.0.0.1:$PORT/page.html"; sleep 2.5
picture() { probe "shot $1 $2"; until_line 5 "shot .*/$1.png" "$LOG" > /dev/null; }

picture main main
python3 -I "$ROOT/scripts/macos12/check/look.py" lights "$RUN/out/main.png" 23 && pass "the browser window's traffic lights" || fail "the browser window's traffic lights"
python3 -I "$ROOT/scripts/macos12/check/look.py" corners "$RUN/out/main.png" > "$RUN/corners.txt" && pass "round window corners" || { fail "round window corners"; cat "$RUN/corners.txt"; }

band="$(app "cra://debug?titleBand=main"; until_line 4 "title band main:" "$RUN"/data/cra*.log)"
[[ "$band" == *"lost 0"* ]] && pass "presses in the title band reach the buttons (${band##*: })" || fail "presses in the title band reach the buttons (${band##*: })"

probe "rclick 700 300 main"
if until_line 4 "NSMenu|menu " /dev/null >/dev/null; then :; fi
sleep 1; probe "menu"; menu="$(until_line 3 "^menu [^n]" "$LOG")"
[ -n "$menu" ] && pass "a right click in a page opens its menu ($(grep -cE '^menu ' "$LOG") rows)" || fail "a right click in a page opens its menu"
probe "menuclose"

# A pointer in the page is on nothing in the sidebar: AppKit 12's visible rects, and hover areas with them, must stay cut.
probe "hover 700 500 main"; sleep .4; probe "unhover 700 500 main"; sleep .2
stray="$(grep -E '^entered Cra\.(Sidebar|Tab|New|Favorite|Library|Space[A-Z])' "$LOG" | sed -E 's/^entered (Cra\.[A-Za-z]+).*/\1/' | sort -u | tr '\n' ' ')"
[ -z "$stray" ] && pass "hovering the page lights nothing in the sidebar" || fail "hovering the page lights $stray"

# The Library button: the frames its glyph drew while the pointer was on it, at this screen's rate.
probe "film library main 0 820 60 60 12 40"; probe "hover 24 856 main"; sleep 1.4; probe "unhover 24 856 main"
app "cra://debug?libraryHover=1"; glyph="$(until_line 4 "library glyph: hover=on" "$RUN"/data/cra*.log)"
frames="$(sed -E 's/.*frames=([0-9]+).*/\1/' <<< "$glyph")"
[ "${frames:-0}" -ge 40 ] && pass "the Library button turns, over $frames frames" || fail "the Library button turns (${glyph:-no answer})"
app "cra://debug?libraryHover=0"

app "cra://open?url=http://127.0.0.1:$PORT/page.html&little=1"; sleep 2.5
picture little LittleWindow
python3 -I "$ROOT/scripts/macos12/check/look.py" lights "$RUN/out/little.png" 23 && pass "the Little Window's traffic lights" || fail "the Little Window's traffic lights"
python3 -I "$ROOT/scripts/macos12/check/look.py" corners "$RUN/out/little.png" > "$RUN/corners-little.txt" && pass "round Little Window corners" || { fail "round Little Window corners"; cat "$RUN/corners-little.txt"; }
# Settings keeps its own size: a hosting controller on macOS 12 stretched the window to its longest pane.
app "cra://action/settings"; sleep 1.5; probe "windows"; sleep .3
size="$(grep -E '^win .*SettingsWindow' "$LOG" | tail -1 | sed -E 's/.* ([0-9.]+)x([0-9.]+)\).*/\1 \2/')"
read -r w h <<< "${size:-0 0}"
[ "${w%.*}" -ge 600 ] && [ "${h%.*}" -ge 500 ] && [ "${h%.*}" -le 760 ] && pass "Settings is ${w%.*}x${h%.*} pt" || fail "Settings is ${w:-?}x${h:-?} pt"
picture settings SettingsWindow

# Last, since it is modal: a dialog's icon, title and message, and its card's own corners with nothing white in them.
app "cra://action/quit"; sleep 1.2
picture dialog DialogPanel
python3 -I "$ROOT/scripts/macos12/check/look.py" dialog "$RUN/out/dialog.png" 16 && pass "a dialog shows its text, with clean corners" || fail "a dialog shows its text, with clean corners"
grep -h " fault: " "$RUN"/data/cra*.log && fail "no faults in cra.log" || pass "no faults in cra.log"
kill -0 "$PID" 2>/dev/null && pass "still running" || fail "still running"
exit "$FAILED"
