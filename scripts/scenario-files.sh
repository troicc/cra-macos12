#!/bin/bash
# Run each scenario containing a snapshot. Keep the first output when a retry is needed.
run_snapshots() {
  local directory="$1" output="$2" runner="$3" file name
  while IFS= read -r -d '' file; do
    name=${file##*/}
    name=${name%.scenario}
    if "$runner" "$name" </dev/null > "$output/$name.out" 2>&1; then
      passed+=("$name")
    else
      cp "$output/$name.out" "$output/$name.first.out"
      if "$runner" "$name" </dev/null > "$output/$name.out" 2>&1; then
        passed+=("$name"); flaky+=("$name")
      else
        failed+=("$name")
      fi
    fi
  done < <(grep --null -l '^snapshot ' "$directory"/*.scenario)
}

# Keep reports written since this run started for its processes and their children.
collect_crash_reports() {
  local directory="$1" started="$2" output="$3" file pid
  shift 3
  while IFS= read -r -d '' file; do
    for pid in "$@"; do
      if grep -Eq "\"(pid|parentPid)\" *: *${pid}[^0-9]" "$file"; then
        cp "$file" "$output/"
        # A fault macOS logged in its own code (os_log_fault: a simulated report, the process went on) is kept and named,
        # not a crash: macOS 27's IconServices wrote one each time Chromium set a web app's icon (13 Nightly failures,
        # 7 Dec 2026). Cra's own faults still count.
        if head -1 "$file" | grep -q '"is_simulated" *: *1' && grep -Eq '"subsystem" *: *"com\.apple\.' "$file"; then
          echo "  note: macOS logged a fault in its own code, not a crash: ${file##*/}"
        else
          problem "crash report ${file##*/}"
        fi
        break
      fi
    done
  done < <(find "$directory" -name '*.ips' -newer "$started" -print0 2>/dev/null)
}

# A scenario's requirements: the `requires` lines in its file, then the row Tests/scenario-requires.tsv has for it (what
# upstream's scenarios need that the macOS 12 build lacks, kept out of upstream's files). CRA_SCENARIO_REQUIRES names
# another list (tests).
scenario_requires() {
  local list="${CRA_SCENARIO_REQUIRES:-Tests/scenario-requires.tsv}" name="${1##*/}"
  sed -n 's/^requires  *//p' "$1"
  [ ! -f "$list" ] || awk -F'\t' -v name="${name%.scenario}" '$1 == name { print $2 " " $3 }' "$list"
}

# A scenario that can't pass on GitHub's virtual Mac says why ("requires real-mac <why>"): on it (CRA_SCENARIO_VM=1, the
# Nightly) this prints the why and the scenario is skipped; on a Mac it runs. Victor, 7 Dec 2026: no reason to run what
# never passes there.
real_mac_reason() {
  [ "${CRA_SCENARIO_VM:-}" = "1" ] || return 1
  sed -n 's/^requires real-mac  *//p' "$1" | head -1 | grep .
}

# "requires layer-backdrop <why>": what it reads exists only on the CABackdropLayer path, so a run with
# CRA_FLAGS=backdrop=material (the Nightly's other half) skips it and prints the reason; any other run takes it.
layer_backdrop_reason() {
  [[ "&${CRA_FLAGS:-}&" == *"&backdrop=material&"* ]] || return 1
  sed -n 's/^requires layer-backdrop  *//p' "$1" | head -1 | grep .
}

# "requires macos <major> <why>": what it checks only that macOS and later do (#1318: ⌘N's bar takes keys during the
# slide into full screen only on macOS 27, where Cra draws that slide itself). On an older macOS this prints the why and
# the scenario is skipped. CRA_SCENARIO_MACOS stands in for this Mac's major version (tests).
older_macos_reason() {
  local needed why have
  needed=$(scenario_requires "$1" | sed -n 's/^macos  *\([0-9][0-9]*\).*/\1/p' | head -1)
  [ -n "$needed" ] || return 1
  have=${CRA_SCENARIO_MACOS:-$(sw_vers -productVersion | cut -d. -f1)}
  [ "$have" -lt "$needed" ] || return 1
  why=$(scenario_requires "$1" | sed -n 's/^macos  *[0-9][0-9]*  *//p' | head -1)
  echo "needs macOS $needed${why:+: $why}"
}

# "requires macos-before <major> <why>": what it checks only an older macOS does (the Library without Media, macOS 12).
# On that one and later, GitHub's Macs among them, this prints the why and the scenario is skipped.
newer_macos_reason() {
  local before why have
  before=$(scenario_requires "$1" | sed -n 's/^macos-before  *\([0-9][0-9]*\).*/\1/p' | head -1)
  [ -n "$before" ] || return 1
  have=${CRA_SCENARIO_MACOS:-$(sw_vers -productVersion | cut -d. -f1)}
  [ "$have" -ge "$before" ] || return 1
  why=$(scenario_requires "$1" | sed -n 's/^macos-before  *[0-9][0-9]*  *//p' | head -1)
  echo "only below macOS $before${why:+: $why}"
}

# The engine a Cra.app is built on: cef (CRA_ENGINE=cef, the macOS 12 build), or chromium, Cra's own (engine/chromium).
app_engine() {
  if [ -d "$1/Contents/Frameworks/Chromium Embedded Framework.framework" ]; then echo cef; else echo chromium; fi
}

# "requires engine <chromium|cef> <why>": what it checks only that engine does. On an app of the other one ($2) this prints
# the why and the scenario is skipped. CRA_SCENARIO_ENGINE stands in for the app's engine (tests).
other_engine_reason() {
  local needed why name
  needed=$(scenario_requires "$1" | sed -n 's/^engine  *\([a-z][a-z]*\).*/\1/p' | head -1)
  [ -n "$needed" ] || return 1
  [ "${CRA_SCENARIO_ENGINE:-$(app_engine "${2:-}")}" != "$needed" ] || return 1
  case "$needed" in chromium) name="Cra's own Chromium" ;; cef) name="the CEF build" ;; *) name="$needed" ;; esac
  why=$(scenario_requires "$1" | sed -n 's/^engine  *[a-z][a-z]*  *//p' | head -1)
  echo "needs $name${why:+: $why}"
}

# Whether this Mac draws as the one Tests/Snapshots was drawn on, macOS 26 or later. An older one smooths every letter's edge
# differently and has other system symbols (on macOS 12.6, 16 pictures of 16 differed), so there a picture that differs is
# noted and says nothing about Cra. CRA_SNAPSHOTS=strict fails on it all the same.
draws_as_references() {
  [ "${CRA_SCENARIO_MACOS:-$(sw_vers -productVersion | cut -d. -f1)}" -ge 26 ]
}

# Whether `scenario.sh all` may run it beside others (CRA_LANES): not one that takes the screen, serves a fixed port or
# compares snapshots, nor one that "requires alone <why>": what it measures (frames, helpers reaped, a core's worth of
# CPU, focus) goes wrong while two other Cras share GitHub's virtual Mac, though it passes there by itself.
runs_in_lane() {
  ! grep -qE '^(requires screen|requires alone |port |snapshot)' "$1"
}
