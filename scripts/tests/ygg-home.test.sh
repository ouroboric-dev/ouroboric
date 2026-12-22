#!/usr/bin/env bash
# Tests for lib/ygg-home.sh.   scripts/tests/ygg-home.test.sh
# Every case runs in a subshell with HOME, YGG_HOME and YGG_FOLDER of its own: the real home is never read.
# shellcheck disable=SC2329 # check calls the helpers by name
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$HERE/.."
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() {
  local d="$1"; shift
  if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/out"; fi
}
# run CODE: the code under the lib, in a clean environment; out and err in $T/out, rc in $rc
run() { env -i PATH="$PATH" HOME="${H-$T/home}" ${YGG_HOME+YGG_HOME="$YGG_HOME"} ${OUROBORIC_HOME+OUROBORIC_HOME="$OUROBORIC_HOME"} ${YGG_FOLDER+YGG_FOLDER="$YGG_FOLDER"} XDG_CONFIG_HOME="$T/xdg" \
  bash -c ". '$S/lib/ygg-home.sh'; $1" >"$T/out" 2>&1; rc=$?; }
has() { grep -q -F -- "$1" "$T/out"; }
is() { [ "$(head -n 1 "$T/out")" = "$1" ]; }
mkdir -p "$T/home" "$T/xdg/ygg"
cfg() { mkdir -p "$T/home/.ygg"; printf '%s\n' "$1" >"$T/home/.ygg/config.yaml"; }

run ygg_home
check "ygg_home is ~/.ygg" bash -c "[ $rc = 0 ]" && check "  and says so" is "$T/home/.ygg"
YGG_HOME="$T/y" run ygg_home
check "YGG_HOME wins" is "$T/y"
YGG_HOME="rel/y" run ygg_home
check "a relative YGG_HOME stops, names it, and does not fall back to HOME" bash -c "[ $rc = 2 ] && grep -q YGG_HOME '$T/out' && ! grep -q '$T/home' '$T/out'"
H="rel" run ygg_home
check "a relative HOME stops and names YGG_HOME" bash -c "[ $rc = 2 ]" && has "YGG_HOME"
run ouroboric_home
check "ouroboric_home is ~/.ouroboric" is "$T/home/.ouroboric"
OUROBORIC_HOME="rel" run ouroboric_home
check "a relative OUROBORIC_HOME stops" bash -c "[ $rc = 2 ]" && has OUROBORIC_HOME
run ygg_home
check "XDG_CONFIG_HOME is not read" bash -c "! grep -q xdg '$T/out'"

# ygg_folder: flag, variable, file, in that order
cfg 'folder: /w/file'
run 'ygg_folder /w/flag'
check "the flag wins" is /w/flag
YGG_FOLDER=/w/var run 'ygg_folder ""'
check "then YGG_FOLDER" is /w/var
run 'ygg_folder ""'
check "then folder: of config.yaml" is /w/file
cfg "folder: '/w/with space'  # a comment"; run 'ygg_folder ""'
check "a single-quoted value with a space and a comment" is "/w/with space"
cfg 'folder: /w/plain value # a comment'; run 'ygg_folder ""'
check "an unquoted value stops at the comment" is "/w/plain value"
cfg "folder: '/w/a: b #c'"; run 'ygg_folder ""'
check "a quoted value keeps ': ' and ' #'" is "/w/a: b #c"
cfg "folder: '/w/it''s'"; run 'ygg_folder ""'
check "a doubled single quote is one" is "/w/it's"
cfg 'folder: "/w/q\"x\\y"'; run 'ygg_folder ""'
check "a double-quoted value with escapes" is '/w/q"x\y'
printf 'other: 1\nfolder: /w/second\n' >"$T/home/.ygg/config.yaml"; run 'ygg_folder ""'
check "the folder key may follow others" is /w/second

cfg 'folder: ~/work'; run 'ygg_folder ""'
check "a ~ value is refused, and says it is not expanded" bash -c "[ $rc = 2 ]" && has "not expanded"
cfg 'folder: relative/w'; run 'ygg_folder ""'
check "a relative value is refused" bash -c "[ $rc = 2 ]" && has "absolute"
run 'ygg_folder rel/x'
check "a relative flag value is refused" bash -c "[ $rc = 2 ]"
rm -f "$T/home/.ygg/config.yaml"; run 'ygg_folder ""'
check "no source: exit 2, names ygg init, prints nothing on stdout" bash -c "[ $rc = 2 ]" && has "ygg init"
check "  and guesses no path" bash -c "! grep -q 'ygg-it' '$T/out'"
YGG_HOME=rel run 'ygg_folder ""'
check "a relative YGG_HOME stops ygg_folder too" bash -c "[ $rc = 2 ]" && has YGG_HOME

[ "$fail" -eq 0 ] && echo "ygg-home.test.sh: all ok" || echo "ygg-home.test.sh: FAILURES"
exit "$fail"
