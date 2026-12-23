#!/usr/bin/env bash
# Tests for yggdrasil-scripts.sh: how a script of the umbrella finds the helpers that live in yggdrasil's scripts/ (B-567),
# also in a fresh `git worktree add`, where the submodule folder products/yggdrasil is empty.
# shellcheck disable=SC2016 # the bash -c bodies are single-quoted on purpose: their $1 is the argument after `_`
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$(cd "$HERE/.." && pwd)"
unset YGG_SCRIPTS YGG_SCRIPTS_FROM # the cases below set what they test
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

# A made-up umbrella: its scripts/ holds a copy of yggdrasil-scripts.sh and a probe that prints the folder it resolved; its
# products/yggdrasil is untracked, as an empty submodule folder is in a fresh worktree (the folder has the helpers only in
# the main checkout).
mk() { # DIR: an umbrella with a commit, the scripts and (in the main checkout) the helpers
  mkdir -p "$1/scripts" && git -C "$1" init -q -b main
  cp "$S/yggdrasil-scripts.sh" "$1/scripts/"
  cat >"$1/scripts/probe.sh" <<'P'
#!/usr/bin/env bash
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/yggdrasil-scripts.sh"
echo "$YGG_SCRIPTS"
P
  chmod +x "$1/scripts/probe.sh"
  printf 'products/yggdrasil/\n' >"$1/.gitignore"
  git -C "$1" add -A && git -C "$1" commit -q -m init
}
helpers() { mkdir -p "$1/products/yggdrasil/scripts/lib"; : >"$1/products/yggdrasil/scripts/lib/ygg-home.sh"; }

M="$T/main"; mk "$M"; helpers "$M"
out="$("$M/scripts/probe.sh" 2>&1)"; rc=$?
check "in the main checkout the folder is products/yggdrasil/scripts" bash -c '[ "$1" = 0 ] && [ "$(cd "$2" && pwd)" = "$(cd "$3/products/yggdrasil/scripts" && pwd)" ]' _ "$rc" "$out" "$M"

git -C "$M" worktree add -q "$T/wt" -b other 2>/dev/null
check "a fresh worktree has no products/yggdrasil of its own" test ! -d "$T/wt/products/yggdrasil/scripts"
out="$("$T/wt/scripts/probe.sh" 2>&1)"; rc=$?
check "in a fresh worktree it falls back to the main checkout's" bash -c '[ "$1" = 0 ] && [ "$(cd "$2" && pwd)" = "$(cd "$3/products/yggdrasil/scripts" && pwd)" ]' _ "$rc" "$out" "$M"

helpers "$T/wt"
out="$("$T/wt/scripts/probe.sh" 2>&1)"
check "a worktree's own products/yggdrasil wins over the main checkout's" bash -c '[ "$(cd "$1" && pwd)" = "$(cd "$2/products/yggdrasil/scripts" && pwd)" ]' _ "$out" "$T/wt"

mkdir -p "$T/elsewhere/lib"
out="$(YGG_SCRIPTS="$T/elsewhere" "$T/wt/scripts/probe.sh" 2>&1)"; rc=$?
check "YGG_SCRIPTS wins over both" bash -c '[ "$1" = 0 ] && [ "$2" = "$3" ]' _ "$rc" "$out" "$T/elsewhere"

N="$T/none"; mk "$N"
out="$("$N/scripts/probe.sh" 2>&1)"; rc=$?
check "with no helpers anywhere it exits 2" test "$rc" -eq 2
check "and says where they are and how to get them" bash -c 'grep -q "products/yggdrasil/scripts" <<<"$1" && grep -q "git submodule update --init" <<<"$1" && grep -q "YGG_SCRIPTS" <<<"$1"' _ "$out"

[ "$fail" -eq 0 ] && echo "yggdrasil-scripts.test: ok" || echo "yggdrasil-scripts.test: FAILED"
exit "$fail"
