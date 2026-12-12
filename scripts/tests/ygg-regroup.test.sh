#!/usr/bin/env bash
# Tests for ygg-regroup.sh.   scripts/tests/ygg-regroup.test.sh
# Made-up umbrellas in the test's own folder: upstream leaf repos, and an upstream umbrella with two commits, flat
# and then grouped with `git mv`. Each local umbrella is a clone at the flat commit, lived in: its leaves on branch
# main with a local commit, a linked worktree outside the umbrella, a linked worktree nested inside a leaf, a
# prunable worktree, untracked and changed files, and a local change to a superproject file that upstream keeps.
# The test checks the moved umbrella itself, not only what the script says. A process with its cwd in a leaf is a
# `sleep` started there and killed after. The whole test runs under env -i (hermetic.sh): no real umbrella, no
# global git config, nothing outside its folder.
# shellcheck disable=SC2329 # check calls the predicates by name
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=hermetic.sh
. "$HERE/hermetic.sh"
HERMETIC_TOOLS="git" hermetic_enter "$@"
S="$HERE/.."
sleeper=""
trap '[ -z "$sleeper" ] || kill "$sleeper" 2>/dev/null; rm -rf -- "$T"' EXIT
fail=0
check() {
  local d="$1"; shift
  if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/out"; fi
}
# run CMD...: a case. Its PATH must stay in T (and /usr/bin:/bin), or the test stops before anything runs.
run() {
  hermetic_path_ok "$PATH" || { echo "FAIL the test's PATH leaves its folder: $PATH"; exit 3; }
  "$@" >"$T/out" 2>&1; rc=$?
}
has() { grep -q -F -- "$1" "$T/out"; }
hasnt() { ! grep -q -F -- "$1" "$T/out"; }
rc_is() { [ "$rc" = "$1" ]; }
same() { [ "$1" = "$2" ]; }
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
REGROUP="$S/ygg-regroup.sh"
G=(git -c protocol.file.allow=always)

# --- Fixtures ------------------------------------------------------------------------------------------------------
# upstream D: D/up/{odin,voluspa,midgard-react,mimir} and D/up/yggdrasil at its flat commit. mimir is never moved.
upstream() {
  local d="$1" n u="$1/up/yggdrasil"
  for n in odin voluspa midgard-react mimir; do
    git init -q -b main "$d/up/$n"
    printf '%s\n' "$n" >"$d/up/$n/README"
    git -C "$d/up/$n" add README && git -C "$d/up/$n" commit -qm "$n: first"
  done
  git init -q -b main "$u"
  for n in odin voluspa midgard-react mimir; do "${G[@]}" -C "$u" submodule add -q "$d/up/$n" "$n"; done
  printf 'sum v1\n' >"$u/go.work.sum"
  printf 'doc v1\n' >"$u/docs.txt"
  git -C "$u" add go.work.sum docs.txt && git -C "$u" commit -qm flat
}
# grouped D: the upstream umbrella's second commit: the leaves moved with git mv, docs.txt changed, a new
# engine/README.md.
grouped() {
  local u="$1/up/yggdrasil"
  mkdir -p "$u/engine" "$u/libraries" "$u/realms"
  git -C "$u" mv odin engine/odin
  git -C "$u" mv voluspa libraries/voluspa
  git -C "$u" mv midgard-react realms/midgard-react
  printf 'doc v2\n' >"$u/docs.txt"
  printf 'engine\n' >"$u/engine/README.md"
  git -C "$u" add docs.txt engine/README.md && git -C "$u" commit -qm grouped
}
# lived_in L OUT: the local umbrella L lived in; its outside worktrees go in OUT.
lived_in() {
  local l="$1" out="$2" n
  for n in odin voluspa midgard-react mimir; do
    git -C "$l/$n" checkout -q -B main
    printf 'local\n' >"$l/$n/local.txt"
    git -C "$l/$n" add local.txt && git -C "$l/$n" commit -qm "$n: local"
  done
  mkdir -p "$out"
  git -C "$l/odin" worktree add -q -b side "$out/odin-side"
  printf 'wip\n' >"$out/odin-side/wip.txt"
  git -C "$l/odin" worktree add -q -b gone "$out/odin-gone"
  mv "$out/odin-gone" "$out/odin-gone-moved" # odin has a prunable worktree before the run
  (cd "$l/midgard-react" && git worktree add -q -b nested .claude/worktrees/one)
  printf 'scratch\n' >"$l/midgard-react/.claude/worktrees/one/scratch.txt"
  printf 'notes\n' >"$l/voluspa/notes.txt"
  printf 'changed\n' >>"$l/voluspa/README"
  printf 'staged\n' >"$l/voluspa/staged.txt" && git -C "$l/voluspa" add staged.txt
  printf 'sum local\n' >>"$l/go.work.sum"
  mkdir -p "$l/.superpowers" && printf 'plan\n' >"$l/.superpowers/plan.md"
}
# fixture D: upstream, the local umbrella D/local/yggdrasil cloned at the flat commit and lived in, then upstream's
# grouped commit (so the script has to fetch it).
fixture() {
  local d="$1"
  upstream "$d"
  git clone -q "$d/up/yggdrasil" "$d/local/yggdrasil"
  "${G[@]}" -C "$d/local/yggdrasil" submodule update -q --init
  lived_in "$d/local/yggdrasil" "$d/outside"
  grouped "$d"
}
# snap U: the state a run that changes nothing must leave as it was (remote-tracking refs aside).
snap() {
  local u="$1" gd f
  gd="$(git -C "$u" rev-parse --absolute-git-dir)"
  git -C "$u" rev-parse HEAD
  git -C "$u" status --porcelain
  git -C "$u" diff
  git -C "$u" ls-files -s | grep '^160000'
  (cd "$u" && find . -path ./.git -prune -o -printf '%y %p\n' | sort)
  for f in "$u"/*/.git "$gd"/modules/*/config "$gd"/modules/*/gitdir "$gd"/modules/*/worktrees/*/gitdir; do
    [ -f "$f" ] && { echo "== $f"; cat "$f"; }
  done
}
# leafstate LEAF: what must be the same before and after a move, whatever its path.
leafstate() {
  git -C "$1" symbolic-ref HEAD
  git -C "$1" rev-parse HEAD
  git -C "$1" status --porcelain
}
prunables() { git -C "$1" worktree list --porcelain | grep -c '^prunable' || true; }
toplevel_is() { [ "$(git -C "$1" rev-parse --show-toplevel 2>/dev/null)" = "$1" ]; }
gone() { [ ! -e "$1" ] && [ ! -L "$1" ]; }
super_clean_of() { # U PATH...: the superproject's status shows none of PATHs deleted or untracked
  local u="$1" p st; shift
  st="$(git -C "$u" status --porcelain)"
  for p in "$@"; do
    if printf '%s\n' "$st" | grep -E -q "^(\?\?|.D|D.) ${p}/?\$"; then return 1; fi
  done
}
sub_status_ok() { # U PATH: `git submodule status` sees an initialised leaf at PATH
  git -C "$1" submodule status -- "$2" 2>/dev/null | grep -E -q "^[ +][0-9a-f]+ $2( |\$)"
}

# --- The checks before any run ---------------------------------------------------------------------------------------
run "$REGROUP"
check "no UMBRELLA: usage, exit 2" rc_is 2
mkdir -p "$T/plain"
run "$REGROUP" "$T/plain"
check "a folder that is not a git superproject is refused (exit 2)" rc_is 2

# --- The main run --------------------------------------------------------------------------------------------------
D="$T/main"; fixture "$D"
L="$D/local/yggdrasil"
mkdir -p "$L/libraries/voluspa" # an empty folder at a new path is allowed
git -C "$L/voluspa" remote set-url origin "$D/elsewhere" # git submodule sync will set it back
upstream_grouped="$(git -C "$D/up/yggdrasil" rev-parse HEAD)"
flat="$(git -C "$L" rev-parse HEAD)"
for n in odin voluspa midgard-react mimir; do leafstate "$L/$n" >"$T/before.$n"; done
git -C "$L" diff -- go.work.sum >"$T/before.sum"
pr_odin_before="$(prunables "$L/odin")"
snap "$L" >"$T/snap.0"

# --dry-run: the plan, and nothing changes.
run "$REGROUP" --dry-run "$L"
check "--dry-run exits 0" rc_is 0
check "--dry-run prints the plan line of odin" has "odin: odin -> engine/odin"
check "--dry-run prints the plan line of voluspa" has "voluspa: voluspa -> libraries/voluspa"
check "--dry-run prints the plan line of midgard-react" has "midgard-react: midgard-react -> realms/midgard-react"
check "--dry-run plans no move for mimir, whose path is the same" hasnt "mimir:"
snap "$L" >"$T/snap.1"
check "--dry-run changes nothing in the umbrella, its leaves or their module dirs" same "$(cat "$T/snap.0")" "$(cat "$T/snap.1")"

# The run.
run "$REGROUP" "$L"
check "the run exits 0" rc_is 0
check "the run prints the plan" has "odin: odin -> engine/odin"
check "the run says its verification passed" has "verification passed"
check "the run names the URL git submodule sync changed, with its old value" has "voluspa: remote.origin.url $D/elsewhere"
check "the superproject is fast-forwarded to upstream's grouped commit" same "$(git -C "$L" rev-parse HEAD)" "$upstream_grouped"
for p in odin:engine/odin voluspa:libraries/voluspa midgard-react:realms/midgard-react; do
  n="${p%%:*}" new="$L/${p#*:}"
  check "$n: the old folder is gone" gone "$L/$n"
  check "$n: the branch, HEAD and status are as before (git status --porcelain lists the same entries)" \
    same "$(leafstate "$new" 2>&1)" "$(cat "$T/before.$n")"
  check "$n: rev-parse --show-toplevel is the new path" toplevel_is "$new"
  check "$n: git submodule status sees the leaf at its new path" sub_status_ok "$L" "${p#*:}"
done
check "odin: no worktree became prunable" same "$(prunables "$L/engine/odin")" "$pr_odin_before"
check "odin: the prunable worktree it had is still the one prunable entry" same "$pr_odin_before" 1
check "odin: the worktree outside the umbrella still resolves" toplevel_is "$D/outside/odin-side"
check "odin: the outside worktree keeps its branch" same "$(git -C "$D/outside/odin-side" symbolic-ref --short HEAD)" side
check "odin: the outside worktree keeps its untracked file" same "$(git -C "$D/outside/odin-side" status --porcelain)" "?? wip.txt"
nested="$L/realms/midgard-react/.claude/worktrees/one"
check "midgard-react: the nested worktree moved with its leaf and resolves" toplevel_is "$nested"
check "midgard-react: the nested worktree keeps its branch" same "$(git -C "$nested" symbolic-ref --short HEAD 2>&1)" nested
check "midgard-react: the nested worktree keeps its untracked file" same "$(git -C "$nested" status --porcelain 2>&1)" "?? scratch.txt"
check "midgard-react: no worktree is prunable" same "$(prunables "$L/realms/midgard-react")" 0
check "midgard-react: the worktree list names the nested worktree at its new path" \
  grep -q -x -F "worktree $nested" <(git -C "$L/realms/midgard-react" worktree list --porcelain)
for n in odin voluspa midgard-react; do
  # git 2.34 takes a submodule's module dir for its main worktree, so a bare `worktree repair` in the leaf writes a
  # stray gitdir file there.
  check "$n: no stray gitdir file in the module dir" gone "$L/.git/modules/$n/gitdir"
done
check "mimir, not moved, is as before" same "$(leafstate "$L/mimir")" "$(cat "$T/before.mimir")"
check "the superproject's status shows no deleted or untracked leaf folder" super_clean_of "$L" \
  odin voluspa midgard-react engine/odin libraries/voluspa realms/midgard-react mimir
check "go.work.sum's local change is kept" same "$(git -C "$L" diff -- go.work.sum)" "$(cat "$T/before.sum")"
check "the untracked .superpowers/ is kept" same "$(git -C "$L" status --porcelain -- .superpowers)" "?? .superpowers/"
check "docs.txt is upstream's" same "$(cat "$L/docs.txt")" "doc v2"
check "the leaves' pins are not checked out (no submodule update ran)" \
  same "$(git -C "$L/engine/odin" log -1 --format=%s)" "odin: local"
snap "$L" >"$T/snap.2"

# A second run: nothing to move, nothing changes.
run "$REGROUP" "$L"
check "a second run exits 0" rc_is 0
check "a second run says nothing to move" has "nothing to move"
snap "$L" >"$T/snap.3"
check "a second run changes nothing" same "$(cat "$T/snap.2")" "$(cat "$T/snap.3")"

# A third run after upstream moves on with no move: it fast-forwards, and moves nothing.
printf 'doc v3\n' >"$D/up/yggdrasil/docs.txt"
git -C "$D/up/yggdrasil" commit -qam "docs v3"
run "$REGROUP" "$L"
check "a run with nothing to move still fast-forwards (exit 0)" rc_is 0
check "  and says nothing to move" has "nothing to move"
check "  and HEAD is upstream's new commit" same "$(git -C "$L" rev-parse HEAD)" "$(git -C "$D/up/yggdrasil" rev-parse HEAD)"
check "  and go.work.sum's local change is still kept" same "$(git -C "$L" diff -- go.work.sum)" "$(cat "$T/before.sum")"
check "  and the flat commit is an ancestor (no history rewritten)" git -C "$L" merge-base --is-ancestor "$flat" HEAD

# --- Refusals: exit 2, a reason, and nothing changed -------------------------------------------------------------------
R="$T/refuse"; fixture "$R"
RL="$R/local/yggdrasil"
snap "$RL" >"$T/rsnap.0"
unchanged() { snap "$RL" >"$T/rsnap.x"; same "$(cat "$T/rsnap.0")" "$(cat "$T/rsnap.x")"; }

printf 'doc local\n' >"$RL/docs.txt"
snap "$RL" >"$T/rsnap.0"
run "$REGROUP" "$RL"
check "a local change to a file REF changes is refused (exit 2)" rc_is 2
check "  the reason names the file" has "docs.txt"
check "  the reason is the script's own check, not git's" has "commit, stash or revert them first"
check "  nothing changed" unchanged
git -C "$RL" checkout -q -- docs.txt
snap "$RL" >"$T/rsnap.0"

git -C "$RL" add go.work.sum
snap "$RL" >"$T/rsnap.0"
run "$REGROUP" "$RL"
check "a staged change is refused (exit 2)" rc_is 2
check "  the reason says staged" has "staged"
check "  nothing changed" unchanged
git -C "$RL" reset -q -- go.work.sum
snap "$RL" >"$T/rsnap.0"

mkdir -p "$RL/engine/odin" && printf 'x\n' >"$RL/engine/odin/keep"
snap "$RL" >"$T/rsnap.0"
run "$REGROUP" "$RL"
check "a new path that is a folder with files is refused (exit 2)" rc_is 2
check "  the reason names the path" has "engine/odin"
check "  nothing changed" unchanged
mv "$RL/engine" "$R/engine-aside"
snap "$RL" >"$T/rsnap.0"

(cd "$RL/voluspa" && exec sleep 300) &
sleeper=$!
for _ in $(seq 50); do [ "$(readlink "/proc/$sleeper/cwd" 2>/dev/null)" = "$RL/voluspa" ] && break; sleep 0.1; done
run "$REGROUP" "$RL"
check "a process with its cwd in a leaf is refused (exit 2)" rc_is 2
check "  the reason names its PID" has "$sleeper"
check "  nothing changed" unchanged
run "$REGROUP" --force-cwd --dry-run "$RL"
check "--force-cwd skips that check (dry run, exit 0)" rc_is 0
kill "$sleeper" 2>/dev/null; wait "$sleeper" 2>/dev/null; sleeper=""

run "$REGROUP" "$RL" origin/nope
check "a REF that does not exist is refused (exit 2)" rc_is 2
check "  nothing changed" unchanged

mkdir -p "$RL/engine" && printf 'mine\n' >"$RL/engine/README.md"
snap "$RL" >"$T/rsnap.0"
run "$REGROUP" "$RL"
check "an untracked file where REF adds one is refused (exit 2)" rc_is 2
check "  the reason names the file" has "engine/README.md"
check "  nothing changed" unchanged
mv "$RL/engine" "$R/engine-aside-2"
snap "$RL" >"$T/rsnap.0"

printf 'mine\n' >"$RL/mine.txt" && git -C "$RL" add mine.txt && git -C "$RL" commit -qm mine
snap "$RL" >"$T/rsnap.0"
run "$REGROUP" "$RL"
check "a HEAD that REF does not contain is refused (exit 2)" rc_is 2
check "  the reason says a fast-forward is not possible" has "fast-forward"
check "  nothing changed" unchanged

# --- A failure after the moves: everything is moved back -----------------------------------------------------------------
B="$T/back"; fixture "$B"
BL="$B/local/yggdrasil"
for n in odin voluspa midgard-react; do leafstate "$BL/$n" >"$T/bback.$n"; done
snap "$BL" >"$T/bsnap.0"
YGG_REGROUP_TEST_FAIL=merge run "$REGROUP" "$BL"
check "a failed merge exits 1" rc_is 1
check "  and says the moves were rolled back" has "rolled back"
snap "$BL" >"$T/bsnap.1"
check "  the umbrella, leaves and module dirs are as before" same "$(cat "$T/bsnap.0")" "$(cat "$T/bsnap.1")"
for n in odin voluspa midgard-react; do
  check "  $n is back at its old path with its branch and status" same "$(leafstate "$BL/$n" 2>&1)" "$(cat "$T/bback.$n")"
  check "  $n: rev-parse --show-toplevel is the old path" toplevel_is "$BL/$n"
done
check "  the nested worktree resolves at its old path" toplevel_is "$BL/midgard-react/.claude/worktrees/one"
check "  no new prunable worktree in midgard-react" same "$(prunables "$BL/midgard-react")" 0

# --- A failure in the middle of the moves: the leaves moved so far are moved back -------------------------------------
M="$T/mid"; fixture "$M"
ML="$M/local/yggdrasil"
mkdir -p "$ML/libraries" && chmod 555 "$ML/libraries" # odin moves, then voluspa's mv fails
for n in odin voluspa; do leafstate "$ML/$n" >"$T/mback.$n"; done
snap "$ML" >"$T/msnap.0"
run "$REGROUP" "$ML"
chmod 755 "$ML/libraries"
check "a failed mv exits 1" rc_is 1
check "  and says which leaf failed" has "moving voluspa failed"
check "  and says the moves were rolled back" has "rolled back"
snap "$ML" >"$T/msnap.1"
check "  the umbrella, leaves and module dirs are as before" same "$(cat "$T/msnap.0")" "$(cat "$T/msnap.1")"
check "  odin, moved first, is back with its branch and status" same "$(leafstate "$ML/odin" 2>&1)" "$(cat "$T/mback.odin")"
check "  odin: rev-parse --show-toplevel is the old path" toplevel_is "$ML/odin"
check "  odin: the outside worktree resolves" toplevel_is "$M/outside/odin-side"

# --- An umbrella that is itself a submodule (its leaves' git dirs are in the outer repo's .git/modules) --------------------
N="$T/nested"
upstream "$N"
git init -q -b main "$N/up/top"
"${G[@]}" -C "$N/up/top" submodule add -q "$N/up/yggdrasil" yggdrasil
git -C "$N/up/top" commit -qm top
git clone -q "$N/up/top" "$N/local/top"
"${G[@]}" -C "$N/local/top" submodule update -q --init --recursive
NL="$N/local/top/yggdrasil"
lived_in "$NL" "$N/outside"
grouped "$N"
for n in odin midgard-react; do leafstate "$NL/$n" >"$T/nbefore.$n"; done
run "$REGROUP" "$NL"
check "an umbrella that is a submodule is regrouped (exit 0)" rc_is 0
check "  its leaves' git dirs are in the outer repo" test -d "$N/local/top/.git/modules/yggdrasil/modules/odin"
check "  odin: branch, HEAD and status as before" same "$(leafstate "$NL/engine/odin" 2>&1)" "$(cat "$T/nbefore.odin")"
check "  odin: rev-parse --show-toplevel is the new path" toplevel_is "$NL/engine/odin"
check "  odin: the outside worktree resolves" toplevel_is "$N/outside/odin-side"
check "  midgard-react: the nested worktree resolves" toplevel_is "$NL/realms/midgard-react/.claude/worktrees/one"
check "  the umbrella's status shows no deleted or untracked leaf folder" super_clean_of "$NL" \
  odin voluspa midgard-react engine/odin libraries/voluspa realms/midgard-react

hermetic_done
exit "$fail"
