#!/usr/bin/env bash
# Tests that every script that needs the work folder resolves it the same way.   scripts/tests/ygg-folder.test.sh
# Each script is run with no arguments, no YGG_FOLDER and a HOME of its own that holds no config: it stops with exit 2
# and a message that names `ygg init`, and never names a folder it made up. Then YGG_FOLDER names a folder with no
# factory.yaml, and the script goes past the resolver: its message no longer says to run ygg init.
# No engine, no ygg and no network are reached: the resolver is the first thing each script does after its flags.
# shellcheck disable=SC2329 # check calls the helpers by name
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$HERE/.."
YGG_SCRIPTS_FROM="$S"
# shellcheck source-path=SCRIPTDIR/.. source=yggdrasil-scripts.sh
. "$S/yggdrasil-scripts.sh" # sets YGG_SCRIPTS: the helpers moved to yggdrasil (B-541, B-567)
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() {
  local d="$1"; shift
  if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/out"; fi
}
mkdir -p "$T/home" "$T/work"
bare() { env -i PATH=/usr/bin:/bin HOME="$T/home" YGG_SCRIPTS="$YGG_SCRIPTS" "$@" >"$T/out" 2>&1 </dev/null; rc=$?; }

# The scripts that take a work folder: the ones that source the resolver.
scripts=()
while IFS= read -r f; do scripts+=("$f"); done < <(cd "$S" && grep -l 'ygg_folder' ./*.sh | sed 's|^\./||' | grep -v '^lib/' | sort)
check "there are scripts that resolve the work folder" test "${#scripts[@]}" -ge 6
for f in "${scripts[@]}"; do
  args=(); case "$f" in ygg-engine.sh | ygg-gpu.sh) args=(check) ;; esac # their mode comes first
  bare bash "$S/$f" "${args[@]}"
  check "$f: no folder anywhere is exit 2 and says ygg init" bash -c "[ $rc = 2 ] && grep -q 'ygg init' '$T/out' && ! grep -q 'ygg-it' '$T/out'"
  bare env YGG_FOLDER="$T/work" bash "$S/$f" "${args[@]}"
  check "$f: YGG_FOLDER is read (no ygg init message)" bash -c "! grep -q 'ygg init' '$T/out'"
done
[ "$fail" -eq 0 ] && echo "ygg-folder.test.sh: all ok" || echo "ygg-folder.test.sh: FAILURES"
exit "$fail"
