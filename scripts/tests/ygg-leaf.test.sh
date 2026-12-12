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

# ygg_default_umbrella HERE: HERE is a scripts folder. The sibling yggdrasil clone when it has a .gitmodules, else
# HERE/../products/yggdrasil when that has one, else the sibling path (so the error names the usual place).
default_is() { # HERE WANT
  local got; got="$(ygg_default_umbrella "$1")"; local rc=$?
  [ "$rc" = 0 ] && [ "$got" = "$2" ]
}

W="$T/side"; mkdir -p "$W/ouroboric/scripts" "$W/yggdrasil"
touch "$W/yggdrasil/.gitmodules"
check "a sibling clone with .gitmodules" default_is "$W/ouroboric/scripts" "$W/ouroboric/scripts/../../yggdrasil"

W="$T/single"; mkdir -p "$W/ouroboric/scripts" "$W/ouroboric/products/yggdrasil"
touch "$W/ouroboric/products/yggdrasil/.gitmodules"
check "a single clone: products/yggdrasil" default_is "$W/ouroboric/scripts" "$W/ouroboric/scripts/../products/yggdrasil"

W="$T/both"; mkdir -p "$W/ouroboric/scripts" "$W/ouroboric/products/yggdrasil" "$W/yggdrasil"
touch "$W/ouroboric/products/yggdrasil/.gitmodules" "$W/yggdrasil/.gitmodules"
check "both: the sibling wins" default_is "$W/ouroboric/scripts" "$W/ouroboric/scripts/../../yggdrasil"

W="$T/none"; mkdir -p "$W/ouroboric/scripts" "$W/ouroboric/products/yggdrasil" "$W/yggdrasil"
check "neither has .gitmodules: the sibling path" default_is "$W/ouroboric/scripts" "$W/ouroboric/scripts/../../yggdrasil"

exit "$fail"
