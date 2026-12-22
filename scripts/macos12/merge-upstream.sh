#!/bin/bash
# merge-upstream.sh [<upstream ref>]   (default: upstream/main)
# Brings a newer upstream Cra into the macOS 12 port, on the branch that is checked out, and leaves the result staged.
#
# Most of the port is the same mechanical rewrite for any version (scripts/macos12/codemod.py: Observation becomes
# swift-perception; wrap_perception.py: SwiftUI bodies tracked by it). So the rewrite goes over both the upstream commit
# merged last (scripts/macos12/UPSTREAM) and the new one, and only what changed between those two is applied here:
# a conflict is then a place where upstream and the port really changed the same lines, not every @Observable.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
[ -z "$(git status --porcelain)" ] || { echo "Commit or stash your changes first." >&2; exit 1; }
git remote get-url upstream >/dev/null 2>&1 || { echo "No remote named upstream (https://github.com/VictorKildahl/cra)." >&2; exit 1; }
BASE="$(sed -n 3p scripts/macos12/UPSTREAM)"
NEW="$(git rev-parse --verify "${1:-upstream/main}^{commit}")"
[ "$BASE" != "$NEW" ] || { echo "Already on $NEW."; exit 0; }
WORK="$(mktemp -d "${TMPDIR:-/tmp}/cra-merge.XXXXXX")"
cleanup() { for w in base new; do git worktree remove --force "$WORK/$w" 2>/dev/null || true; done; rm -rf "$WORK"; }
trap cleanup EXIT
cp scripts/macos12/codemod.py scripts/macos12/wrap_perception.py "$WORK/"
rewrite() {  # rewrite <base|new> <commit>: that upstream with the port's rewrites, as a commit id
  git worktree add -q --detach "$WORK/$1" "$2"
  python3 -I "$WORK/codemod.py" "$WORK/$1" >&2
  rm -f "$WORK/$1/.swiftui-files"
  (cd "$WORK/$1" && grep -rlE '^import SwiftUI' Sources/Cra --include='*.swift' | xargs python3 -I "$WORK/wrap_perception.py" | tail -1 >&2
   git add -A && git -c user.name=port -c user.email=port@localhost commit -q --no-verify -m rewrite && git rev-parse HEAD)
}
B="$(rewrite base "$BASE")"
N="$(rewrite new "$NEW")"
# Upstream's own machinery stays out: its workflows, its engine and the iPhone app's releases aren't this build's.
git diff --binary "$B" "$N" -- . ':!.github/workflows' ':!Tests/promises.lock' > "$WORK/upstream.patch"
echo "$(git diff --shortstat "$B" "$N")"
STATUS=0
git apply --3way --index "$WORK/upstream.patch" || STATUS=$?
printf 'The upstream commit this port was last merged from (scripts/macos12/merge-upstream.sh reads it).\nhttps://github.com/VictorKildahl/cra\n%s\n%s\n' \
  "$NEW" "$(git log -1 --format=%cs "$NEW")" > scripts/macos12/UPSTREAM
git add scripts/macos12/UPSTREAM
if [ "$STATUS" != 0 ]; then
  echo "Conflicts, to settle by hand (upstream's side is \"theirs\"):"; git diff --name-only --diff-filter=U
fi
echo "Then push to macos12-check: .github/workflows/port-check.yml lists every compile error, and newer names go in Support/Monterey."
exit "$STATUS"
