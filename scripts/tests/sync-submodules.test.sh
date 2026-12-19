#!/usr/bin/env bash
# Tests for sync-submodules.sh (make sync).   scripts/tests/sync-submodules.test.sh
# A made-up umbrella with nested submodules, pinned at old commits while their remotes' main moved on.
# shellcheck disable=SC2329,SC2016 # check calls the helpers by name; the $ in bash -c text is literal
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$HERE/../sync-submodules.sh"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || { sed 's/^/     | /' "$T/out"; sed 's/^/     ! /' "$T/err"; }; fi; }
run() { "$@" >"$T/out" 2>"$T/err"; rc=$?; }
has() { grep -q -F -- "$1" "$T/out"; }
export HOME="$T/home" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=protocol.file.allow GIT_CONFIG_VALUE_0=always
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
mkdir -p "$HOME"
g() { git "$@"; }
commit() { echo "$2" >"$1/$2.txt"; git -C "$1" add -A; git -C "$1" commit -q -m "$2"; }
# remote NAME: a work repo W/NAME with a first commit, and its bare remote R/NAME.git
W="$T/w"; R="$T/r"; mkdir -p "$W" "$R"
mkrepo() { git init -q -b main "$W/$1"; commit "$W/$1" "$1-1"; git clone -q --bare "$W/$1" "$R/$1.git"; git -C "$W/$1" remote add origin "$R/$1.git"; git -C "$W/$1" fetch -q origin; }
push() { git -C "$W/$1" push -q origin main; }
mkrepo leaf; mkrepo other; mkrepo mid
git -C "$W/mid" submodule add -q "$R/leaf.git" leaf >/dev/null 2>&1; git -C "$W/mid" commit -q -m "mid pins leaf"; push mid
# the umbrella: a clone-like repo U with submodules mid (which holds leaf) and other, pinned at their first commits
U="$T/u"; git init -q -b main "$U"; commit "$U" top-1
git -C "$U" submodule add -q "$R/mid.git" mid >/dev/null 2>&1; git -C "$U" submodule add -q "$R/other.git" other >/dev/null 2>&1
git -C "$U" submodule update --init --recursive -q 2>/dev/null; git -C "$U" commit -q -m "pins"
# upstream moves on: leaf, other and mid each get a newer main
commit "$W/leaf" leaf-2; push leaf; commit "$W/other" other-2; push other
git -C "$W/mid" submodule update --init -q 2>/dev/null; commit "$W/mid" mid-2; push mid
refs() { for r in leaf other mid; do git -C "$R/$r.git" for-each-ref; done | md5sum; }
REFS0="$(refs)"
tip() { git -C "$R/$1.git" rev-parse refs/heads/main; }
branch() { git -C "$1" symbolic-ref -q --short HEAD; }
at() { [ "$(git -C "$1" rev-parse HEAD)" = "$2" ]; }
snapshot() { git -C "$1" rev-parse HEAD; }

# --- a dry run changes nothing
H0="$(snapshot "$U/mid"):$(snapshot "$U/other")"
run "$S" --dry-run "$U"
check "dry run: exit 0" [ "$rc" -eq 0 ]
check "dry run: it says what it would do" has "would"
check "dry run: no checkout moved" bash -c '[ "$(git -C "$1/mid" rev-parse HEAD):$(git -C "$1/other" rev-parse HEAD)" = "$2" ]' _ "$U" "$H0"

# --- the sync: detached at old pins -> main at the latest, nested too
run "$S" "$U"
check "sync: exit 0" [ "$rc" -eq 0 ]
check "sync: a submodule goes to origin/main" at "$U/other" "$(tip other)"
check "sync: and onto a branch main" bash -c '[ "$(git -C "$1/other" symbolic-ref -q --short HEAD)" = main ]' _ "$U"
check "sync: a nested submodule too" at "$U/mid/leaf" "$(tip leaf)"
check "sync: the middle one" at "$U/mid" "$(tip mid)"
check "sync: it names what it updated" has "updated"
check "sync: the summary counts them" has "3 updated"
check "sync: the remotes are untouched (it never pushes)" bash -c '[ "$(cd "$1" && for r in leaf other mid; do git -C "$2/$r.git" for-each-ref; done | md5sum)" = "$3" ]' _ "$T" "$R" "$REFS0"
run "$S" "$U"
check "again: nothing to do, exit 0" bash -c '[ "$1" -eq 0 ] && grep -q "0 updated" "$2" && grep -q "3 already" "$2"' _ "$rc" "$T/out"

# --- what it will not touch
commit "$W/other" other-3; push other
echo dirt >"$U/other/dirty.txt"
run "$S" "$U"
check "a submodule with uncommitted changes: skipped, exit 1" bash -c '[ "$1" -eq 1 ] && grep -q "SKIPPED other" "$2" && grep -q "uncommitted" "$2"' _ "$rc" "$T/out"
check "...and its file and commit are as they were" bash -c '[ -f "$1/other/dirty.txt" ] && [ "$(git -C "$1/other" rev-parse HEAD)" != "$2" ]' _ "$U" "$(tip other)"
rm -f "$U/other/dirty.txt"
git -C "$U/other" checkout -q -b feature
run "$S" "$U"
check "a submodule on another branch: skipped, not switched" bash -c '[ "$1" -eq 1 ] && grep -q "SKIPPED other" "$2" && grep -q "feature" "$2" && [ "$(git -C "$3/other" symbolic-ref --short HEAD)" = feature ]' _ "$rc" "$T/out" "$U"
git -C "$U/other" checkout -q main
echo local >"$U/other/local.txt"; git -C "$U/other" add -A; git -C "$U/other" commit -q -m "a local commit on main"
run "$S" "$U"
check "a local main with commits origin lacks: skipped" bash -c '[ "$1" -eq 1 ] && grep -q "SKIPPED other" "$2" && grep -q "commits" "$2"' _ "$rc" "$T/out"
git -C "$U/other" reset -q --hard "$(git -C "$U/other" rev-parse origin/main)"
git -C "$U/other" checkout -q --detach; echo off >"$U/other/off.txt"; git -C "$U/other" add -A; git -C "$U/other" commit -q -m "a commit on a detached HEAD"; rm -f "$U/other/off.txt"
run "$S" "$U"
check "a detached HEAD at a commit not on origin/main: skipped, the commit kept" bash -c '[ "$1" -eq 1 ] && grep -q "SKIPPED other" "$2" && git -C "$3/other" log -1 --format=%s | grep -q "detached HEAD"' _ "$rc" "$T/out" "$U"
git -C "$U/other" checkout -q main
check "the other submodules were still synced in that run" at "$U/mid/leaf" "$(tip leaf)"

# --- an uninitialised submodule is initialised, then synced
rm -rf "$T/u2"; git clone -q "$U" "$T/u2" 2>/dev/null
run "$S" "$T/u2"
check "an uninitialised submodule: initialised and synced, nested too" bash -c 'git -C "$1/mid/leaf" rev-parse HEAD | grep -q "$2"' _ "$T/u2" "$(tip leaf)"
# a repo whose remote has no main
git init -q -b trunk "$W/odd"; commit "$W/odd" odd-1; git clone -q --bare "$W/odd" "$R/odd.git"
git -C "$U" submodule add -q "$R/odd.git" odd >/dev/null 2>&1
run "$S" "$U"
check "a remote with no main: skipped, with the reason" bash -c 'grep -q "SKIPPED odd" "$1" && grep -q "no origin/main" "$1"' _ "$T/out"

# --- refusals
run "$S" "$T/not-a-repo"
check "a folder that is not a git repo: exit 2" [ "$rc" -eq 2 ]
run "$S" --nonsense
check "an unknown option: usage, exit 2" bash -c '[ "$1" -eq 2 ] && grep -q usage "$2"' _ "$rc" "$T/err"

if [ "$fail" -ne 0 ]; then echo "sync-submodules.test: FAILED"; exit 1; fi
echo "sync-submodules.test: ok"
