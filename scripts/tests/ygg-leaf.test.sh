#!/usr/bin/env bash
# Tests for lib/ygg-leaf.sh.   scripts/tests/ygg-leaf.test.sh
# Fixture umbrellas in a fresh mktemp -d: with and without a .gitmodules, and with the leaf in a grouped folder.
# shellcheck disable=SC2329 # check calls leaf_is by name
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$HERE/.."
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() {
  local d="$1"; shift
  if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi
}
# shellcheck source-path=SCRIPTDIR source=../lib/ygg-leaf.sh
. "$S/lib/ygg-leaf.sh" || { echo "FAIL lib/ygg-leaf.sh cannot be sourced"; exit 1; }
leaf_is() { # UMBRELLA NAME WANT
  local got; got="$(ygg_leaf "$1" "$2")"; local rc=$?
  [ "$rc" = 0 ] && [ "$got" = "$3" ]
}

U="$T/a"; mkdir -p "$U"
printf '[submodule "odin"]\n\tpath = engine/odin\n\turl = x\n' > "$U/.gitmodules"
check "a grouped path in .gitmodules" leaf_is "$U" odin "$U/engine/odin"

U="$T/b"; mkdir -p "$U"
check "no .gitmodules: the flat folder" leaf_is "$U" odin "$U/odin"

U="$T/c"; mkdir -p "$U"
printf '[submodule "gleipnir"]\n\tpath = engine/gleipnir\n' > "$U/.gitmodules"
check ".gitmodules without the name: the flat folder" leaf_is "$U" odin "$U/odin"

U="$T/d"; mkdir -p "$U"
printf '[submodule "odin-x"]\n\tpath = x/odin-x\n[submodule "odin"]\n\tpath = engine/odin\n' > "$U/.gitmodules"
check "a name that is a prefix of another is read exactly" leaf_is "$U" odin "$U/engine/odin"

U="$T/e"; mkdir -p "$U"
printf '[submodule "voluspa"]\n\tpath = libraries/voluspa\n' > "$U/.gitmodules"
check "a tab-indented path" leaf_is "$U" voluspa "$U/libraries/voluspa"

exit "$fail"
