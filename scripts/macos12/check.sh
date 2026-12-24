#!/bin/bash
# check.sh <Cra.app>: what only a Mac on macOS 12 can show, on a throwaway copy of the app, in about a minute.
#
# What runs where: GitHub has no Mac on macOS 12. Its Macs (macOS 15, .github/workflows/build-macos12.yml) run CraCore's
# tests on every push and Tests/Scenarios for a commit that says [scenarios]; what they check there is right on any macOS,
# and what this port does on macOS 12 and 13 alone is asleep. That is checked here, on real pixels and real menus
# (check/probe.m): whole traffic lights on their row's line in every place they have, buttons in the title bar's band and in a
# Little Window's strip that keep their press, a page menu that opens, pages and DevTools drawn where their clicks land,
# shadows that aren't cut off, round corners, and the Library button's motion at the screen's own rate. A scenario marked
# `requires macos-before` runs only on such a Mac too: scripts/scenario.sh <name>.
# The copy has a data folder and a home of its own, stays behind other windows and is the only process this ends:
# a Cra already running isn't touched. Pictures and logs stay in build/macos12-check. Needs Python's Pillow.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
APP="${1:-$ROOT/build/Cra.app}"; EXE="$APP/Contents/MacOS/Cra"
[ -x "$EXE" ] || { echo "No Cra at $APP"; exit 2; }
python3 -I -c 'import PIL' 2>/dev/null || { echo "check.sh reads its pictures with Pillow: python3 -m pip install pillow"; exit 2; }
ioreg -n Root -d1 | grep -q '"IOConsoleLocked" = Yes' && { echo "The screen is locked, and a locked screen draws no windows: unlock it first"; exit 2; }
RUN="${CRA_CHECK_DIR:-$ROOT/build/macos12-check}"; rm -rf "$RUN"; mkdir -p "$RUN/data" "$RUN/out" "$RUN/home/Downloads"; RUN="$(cd "$RUN" && pwd -P)"
clang -fobjc-arc -dynamiclib -arch arm64 -mmacosx-version-min=12.0 -framework Cocoa -framework QuartzCore \
  -Wno-deprecated-declarations -o "$RUN/probe.dylib" "$ROOT/scripts/macos12/check/probe.m" || exit 2
clang -fobjc-arc -arch arm64 -mmacosx-version-min=12.0 -framework Cocoa -framework QuartzCore -framework CoreServices -I "$ROOT/Sources/CraEngine/include" \
  -Wno-deprecated-declarations -o "$RUN/appkit" "$ROOT/scripts/macos12/check/appkit.m" "$ROOT/Sources/CraEngine/CraMonterey.m" || exit 2
"$RUN/appkit"; APPKIT=$?
if "$ROOT/scripts/test-title-bar-room.sh" > "$RUN/title-bar-room.txt" 2>&1; then echo "✓ the traffic lights' room in a taller title row"
else echo "✗ the traffic lights' room in a taller title row"; grep -v "^ok" "$RUN/title-bar-room.txt" | tail -5; APPKIT=1; fi
: > "$RUN/cmd"; : > "$RUN/probe.cmd"
echo '{"hasSeenImportPrompt": true, "toolbarDefaultMigrated": true, "showToolbar": false, "warnBeforeQuitting": true, "disabledDefaultDeveloperHosts": ["127.0.0.1"]}' > "$RUN/data/settings.json"
python3 -I -u -m http.server 0 --bind 127.0.0.1 --directory "$ROOT/Tests/Fixtures/Pages" > "$RUN/server.log" 2>&1 & SERVER=$!
env CRA_DATA_DIR="$RUN/data" CRA_COMMAND_FILE="$RUN/cmd" CRA_TEST_BACKGROUND=1 CRA_ARC_DIR="$ROOT/Tests/Fixtures/Arc" \
  CFFIXED_USER_HOME="$RUN/home" CRA_PROBE_CMD="$RUN/probe.cmd" CRA_PROBE_OUT="$RUN/out" DYLD_INSERT_LIBRARIES="$RUN/probe.dylib" \
  "$EXE" -ApplePersistenceIgnoreState YES > "$RUN/stdout.log" 2>&1 & PID=$!
disown "$PID" "$SERVER"
trap 'kill "$PID" "$SERVER" 2>/dev/null; sleep 1; kill -KILL "$PID" 2>/dev/null' EXIT
LOG="$RUN/out/probe.log"; CRALOG="$RUN/data/cra.log"; FAILED=$APPKIT
pass() { echo "✓ $1"; }
fail() { echo "✗ $1"; FAILED=1; }
app() { echo "$1" >> "$RUN/cmd"; }
probe() { echo "$1" >> "$RUN/probe.cmd"; }
# until <seconds> <regex> <file…>: the last matching line, once there is one
until_line() { local n=$(($1 * 10)) re="$2"; shift 2; for _ in $(seq 1 "$n"); do grep -hE "$re" "$@" 2>/dev/null | tail -1 | grep . && return 0; sleep 0.1; done; return 1; }
# says <command> <its answer's start> <what the answer must hold> <what that means>: a cra://debug? readout in cra.log
says() {
  local line said; app "cra://debug?$1"; line="$(until_line 5 "$2" "$CRALOG")"; said="${line##*: }"
  if grep -qE "$3" <<< "$line"; then pass "$4 ($said)"; else fail "$4 (${said:-no answer})"; fi
}
look() { [ -s "$2" ] || { echo "  no picture ${2##*/}"; return 1; }; python3 -I "$ROOT/scripts/macos12/check/look.py" "$@"; }
until_line 30 "pid $PID reads commands" "$CRALOG" > /dev/null && until_line 5 "probe ready" "$LOG" > /dev/null || { fail "Cra starts"; tail -5 "$RUN/stdout.log"; exit 1; }
pass "Cra starts"
PORT="$(until_line 10 "port [0-9]+" "$RUN/server.log" | sed -E 's/.* port ([0-9]+).*/\1/')"
app "cra://open?url=http://127.0.0.1:$PORT/page.html"; sleep 2.5
picture() { probe "shot $1 $2"; until_line 5 "shot .*/$1.png" "$LOG" > /dev/null; }

picture main main
look lights "$RUN/out/main.png" 24 && pass "the browser window's traffic lights" || fail "the browser window's traffic lights"
look corners "$RUN/out/main.png" > "$RUN/corners.txt" && pass "round window corners" || { fail "round window corners"; cat "$RUN/corners.txt"; }

# What no screenshot shows: the page's own empty window, over the card and left out of screen capture, must draw nothing.
probe "share"; until_line 3 "^shared" "$LOG" > /dev/null; sleep 1   # the window server takes a moment
unseen() {
  local said; picture "$1-screen" all; probe "pagewindows 0"; said="$(until_line 3 "^pagewindows 0 n=" "$LOG")"; sleep .4; picture "$1-bare" all; probe "pagewindows 1"; sleep .3
  if look same "$RUN/out/$1-screen.png" "$RUN/out/$1-bare.png" > "$RUN/unseen-$1.txt" && grep -qE "n=[1-9][0-9]* lines=0$" <<< "$said"; then pass "$2"
  else fail "$2 (${said:-no answer})"; cat "$RUN/unseen-$1.txt"; fi
}
app "cra://open?url=http://127.0.0.1:$PORT/page.html?2"; sleep 2.5   # the first tab's window doesn't draw that line, later ones do
unseen main "the page's empty window draws nothing over its card"

says titleBand=main "title band main:" "reached [1-9][0-9]* lost 0$" "presses in the title band reach the buttons"

probe "rclick 700 300 main"; sleep 1; probe "menu"; until_line 3 "^menu " "$LOG" > /dev/null
rows="$(grep -E '^menu ' "$LOG" | grep -vcE '^menu (---|none$)')"
[ "$rows" -ge 5 ] && pass "a right click in a page opens its menu ($rows rows)" || fail "a right click in a page opens its menu ($rows rows)"
probe "menuclose"

# A pointer in the page is on nothing in the sidebar: AppKit 12's visible rects, and hover areas with them, must stay cut.
probe "hover 700 500 main"; sleep .4; probe "unhover 700 500 main"; sleep .2
stray="$(grep -E '^entered Cra\.(Sidebar|Tab|New|Favorite|Library|Space[A-Z])' "$LOG" | sed -E 's/^entered (Cra\.[A-Za-z]+).*/\1/' | sort -u | tr '\n' ' ')"
[ -z "$stray" ] && pass "hovering the page lights nothing in the sidebar" || fail "hovering the page lights $stray"

# The Library button: the frames its glyph drew while the pointer was on it, at this screen's rate, and a film to look at.
probe "windows"; high="$(until_line 3 '^win .*Cra\.CraWindow' "$LOG" | sed -E 's/.* [0-9.]+x([0-9]+)[0-9.]*\).*/\1/')"; high="${high:-880}"
probe "film library main 0 $((high - 60)) 60 60 12 40"; probe "hover 24 $((high - 24)) main"; sleep 1.4; probe "unhover 24 $((high - 24)) main"
app "cra://debug?libraryHover=1"; glyph="$(until_line 4 "library glyph: hover=on" "$CRALOG")"
frames="$(sed -E 's/.*frames=([0-9]+).*/\1/' <<< "$glyph")"
[ "${frames:-0}" -ge 40 ] && pass "the Library button turns, over $frames frames" || fail "the Library button turns (${glyph:-no answer})"
app "cra://debug?libraryHover=0"

# DevTools docked: a window of Chromium's under the page's own, both drawn where their clicks land.
app "cra://action/devTools"; until_line 10 "tab [0-9A-F]+ DevTools docked$" "$CRALOG" > /dev/null; sleep 1.2
says chromiumFits=docked "chromium fits docked:" "windows=[2-9] off=0$" "docked DevTools and their page are drawn where their clicks land"
says devToolsShown=docked "tab devtools docked:" "docked=1 .*hits=1,1,1 " "docked DevTools take their clicks"
app "cra://action/devTools"; sleep 1

# The sidebar out over a white, empty page: its lights, and its shadow on the page. Then the Library, whose row is taller.
app "cra://open?url=http://127.0.0.1:$PORT/untitled.html"; app "cra://action/toggleSidebar"; sleep 1.5
app "cra://debug?floatingSidebar=hold"; sleep 1
picture floating main
look lights "$RUN/out/floating.png" 29 && pass "the floating sidebar's traffic lights" || fail "the floating sidebar's traffic lights"
says floatingSidebarEdge=out "floating sidebar edge out:" "beside=(E[0-9A-F]|F[0-8]){3} page=(F[C-F]){3}$" "the floating sidebar's shadow falls on the page"
app "cra://debug?floatingSidebar=0"; app "cra://action/toggleSidebar"; sleep .8
app "cra://action/openLibrary"; sleep 1.2
picture library main
look lights "$RUN/out/library.png" 28 && pass "the Library's traffic lights" || fail "the Library's traffic lights"
app "cra://action/openLibrary"; sleep .5

app "cra://open?url=http://127.0.0.1:$PORT/page.html&little=1"; sleep 2.5
picture little LittleWindow
says littlePage=little "little page little: (embedded|no page)" "embedded=1 off=0 " "a Little Window's page is in its card"
says pressArea=little "press area little:" "pill=whole open=whole back=(-|whole) strip=moves$" "a Little Window's address and button keep their press"
look lights "$RUN/out/little.png" 23 && pass "the Little Window's traffic lights" || fail "the Little Window's traffic lights"
look corners "$RUN/out/little.png" > "$RUN/corners-little.txt" && pass "round Little Window corners" || { fail "round Little Window corners"; cat "$RUN/corners-little.txt"; }
unseen little "a Little Window's empty page window draws nothing over it"
# Settings keeps its own size: a hosting controller on macOS 12 stretched the window to its longest pane.
app "cra://action/settings"; sleep 1.5; probe "windows"
size="$(until_line 6 '^win .*SettingsWindow' "$LOG" | sed -E 's/.* ([0-9.]+)x([0-9.]+)\).*/\1 \2/')"
read -r w h <<< "${size:-0 0}"
[ "${w%.*}" -ge 600 ] && [ "${h%.*}" -ge 500 ] && [ "${h%.*}" -le 760 ] && pass "Settings is ${w%.*}x${h%.*} pt" || fail "Settings is ${w:-?}x${h:-?} pt"
picture settings SettingsWindow

# Last, since it is modal: a dialog's icon, title and message, and its card's own corners with nothing white in them.
app "cra://debug?quit=menu"; sleep 1.2
picture dialog DialogPanel
look dialog "$RUN/out/dialog.png" 16 && pass "a dialog shows its text, with clean corners" || fail "a dialog shows its text, with clean corners"
grep -h " fault: " "$CRALOG" && fail "no faults in cra.log" || pass "no faults in cra.log"
kill -0 "$PID" 2>/dev/null && pass "still running" || fail "still running"
exit "$FAILED"
