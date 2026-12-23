#!/usr/bin/env bash
# Tests for guardrails-map.sh.   scripts/tests/guardrails-map.test.sh
# The script runs gungnir's `guardrails check` from the umbrella's gungnir leaf, found through .gitmodules. The test
# needs a gungnir with cmd/guardrails: GUARDRAILS_GUNGNIR (a folder), else the yggdrasil umbrella beside this repo
# (ygg_leaf). With neither it prints one `skip` line and exits 0 (ouroboric's CI has no gungnir).
# shellcheck disable=SC2329 # check calls has by name
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
YGG_SCRIPTS_FROM="$HERE/.." # the umbrella's scripts folder
# shellcheck source-path=SCRIPTDIR/.. source=yggdrasil-scripts.sh
. "$HERE/../yggdrasil-scripts.sh" # sets YGG_SCRIPTS: the helpers moved to yggdrasil (B-541, B-567)
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YGG_SCRIPTS/lib/ygg-leaf.sh"
# Needs no gungnir, so CI checks it too: no repo folder is a usage error.
"$HERE/../guardrails-map.sh" >/dev/null 2>&1; rc=$?
if [ "$rc" = 2 ]; then echo "ok   no arguments: usage, exit 2 (needs no gungnir)"; else echo "FAIL no arguments: exit $rc, want 2"; usage_fail=1; fi
G="${GUARDRAILS_GUNGNIR:-$(ygg_leaf "$HERE/../../../yggdrasil" gungnir)}"
if [ ! -d "$G/cmd/guardrails" ] || ! command -v go >/dev/null 2>&1 || ! command -v git >/dev/null 2>&1; then
  echo "skip guardrails-map: no gungnir with cmd/guardrails (set GUARDRAILS_GUNGNIR) or no go or git"
  exit "${usage_fail:-0}"
fi
G="$(cd "$G" && pwd)"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/out"; fi; }
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
run() { "$@" >"$T/out" 2>&1; rc=$?; }
has() { grep -q -F -- "$1" "$T/out"; }

# The umbrella: a grouped one, its .gitmodules naming gungnir at engine/gungnir, which is a link to the real one.
U="$T/ygg"; mkdir -p "$U/engine"
printf '[submodule "gungnir"]\n\tpath = engine/gungnir\n\turl = x\n' >"$U/.gitmodules"
ln -s "$G" "$U/engine/gungnir"

mkrepo() { # NAME YAML-LINES: a repo with guardrails.yaml and the files gate.go and README.md
  mkdir -p "$T/$1"; git -C "$T/$1" init -q -b main
  printf '%b' "$2" >"$T/$1/guardrails.yaml"; echo x >"$T/$1/gate.go"; echo x >"$T/$1/README.md"
  git -C "$T/$1" add guardrails.yaml gate.go README.md
}
mkrepo good 'version: 1\nguarded:\n  - path: gate.go\n    why: the gate\n'
mkrepo bad 'version: 1\nguarded:\n  - path: gate.go\n    why: the gate\n  - path: nothing/**\n    why: gone\n'

run "$HERE/../guardrails-map.sh" --yggdrasil "$U" "$T/good"
check "a repo whose patterns all match: exit 0" [ "$rc" = 0 ]
check "  its line is DIR, PATTERN, N files, WHY" has "$(printf '%s\tgate.go\t1 files\tthe gate' "$T/good")"

run "$HERE/../guardrails-map.sh" --yggdrasil "$U" "$T/bad"
check "a repo with a pattern that matches nothing: exit 1" [ "$rc" = 1 ]
check "  the line ends UNMATCHED" has "$(printf 'nothing/**\t0 files\tgone\tUNMATCHED')"

run "$HERE/../guardrails-map.sh" --yggdrasil "$U" "$T/good" "$T/bad"
check "two repos, one bad: both are listed, exit 1" [ "$rc" = 1 ]
check "  the good one is listed" has "$(printf '%s\tgate.go' "$T/good")"

(cd "$T" && "$HERE/../guardrails-map.sh" --yggdrasil "$U" good >"$T/out" 2>&1); rc=$?
check "a relative repo folder works from another folder: exit 0" [ "$rc" = 0 ]

mkrepo "with space" 'version: 1\nguarded:\n  - path: gate.go\n    why: the gate\n'
run "$HERE/../guardrails-map.sh" --yggdrasil "$U" "$T/with space"
check "a repo path with a space: exit 0" [ "$rc" = 0 ]
check "  its line names the whole path" has "$(printf '%s\tgate.go\t1 files' "$T/with space")"

# A gungnir that does not build is a refusal (2), not the 1 of an unmatched pattern.
mkdir -p "$T/broken/cmd/guardrails" "$T/ybroken"
printf 'module broken\n\ngo 1.26\n' >"$T/broken/go.mod"; printf 'package main\n\nfunc main() { undefined() }\n' >"$T/broken/cmd/guardrails/main.go"
printf '[submodule "gungnir"]\n\tpath = gungnir\n\turl = x\n' >"$T/ybroken/.gitmodules"; ln -s "$T/broken" "$T/ybroken/gungnir"
run "$HERE/../guardrails-map.sh" --yggdrasil "$T/ybroken" "$T/good"
check "gungnir does not build: exit 2, not 1" [ "$rc" = 2 ]
check "  and it says so" has "does not build"

run "$HERE/../guardrails-map.sh" --yggdrasil "$U"
check "no repo folder: usage, exit 2" [ "$rc" = 2 ]
run "$HERE/../guardrails-map.sh" --yggdrasil "$T/nowhere" "$T/good"
check "no umbrella: exit 2" [ "$rc" = 2 ]
run "$HERE/../guardrails-map.sh" --yggdrasil "$U" "$T/missing"
check "a repo folder that is missing: exit 2" [ "$rc" = 2 ]

[ "$fail" = 0 ] && echo "guardrails-map tests: all passed"
exit "$fail"
