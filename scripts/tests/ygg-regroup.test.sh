#!/usr/bin/env bash
# Tests for ygg-regroup.sh.   scripts/tests/ygg-regroup.test.sh
# Made-up umbrellas in the test's own folder: upstream leaf repos, and an upstream umbrella with two commits, flat
# and then grouped with `git mv`. Each local umbrella is a clone at the flat commit, lived in: its leaves on branch
# main with a local commit, a linked worktree outside the umbrella, a linked worktree nested inside a leaf, a
# prunable worktree, untracked and changed files, and a local change to a superproject file that upstream keeps.
# The test checks the moved umbrella itself, not only what the script says. A process with its cwd in a leaf is a
# `sleep` started there and killed after. The whole test runs under env -i (hermetic.sh): no real umbrella, no
# global git config, nothing outside its folder.
# SHARD=<name>[,<name>…] runs only that section; unset runs all. A selection matching nothing fails at the end.
# Sections: main refusals back mid kill nine full fullkill nested. Each section builds its own fixture folder
# and keeps its internal sequence; the checks before any run always run.
# shellcheck disable=SC2329 # check calls the predicates by name
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
YGG_SCRIPTS_FROM="$HERE/.." # the umbrella's scripts folder
# shellcheck source-path=SCRIPTDIR/.. source=yggdrasil-scripts.sh
. "$HERE/../yggdrasil-scripts.sh" # sets YGG_SCRIPTS: the helpers moved to yggdrasil (B-541, B-567)
YT="$YGG_SCRIPTS/tests"
HERMETIC_PASS="${HERMETIC_PASS:+$HERMETIC_PASS }YGG_SCRIPTS" # the second, env -i run finds the helpers where the first did
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YT/hermetic.sh"
HERMETIC_TOOLS="git" hermetic_enter "$@"
S="$HERE/.."
sleeper=""
trap '[ -z "$sleeper" ] || kill "$sleeper" 2>/dev/null; rm -rf -- "$T"' EXIT
fail=0
SHARD_MATCHED=0
shard() { # NAME: true when SHARD is unset or names NAME; a match is recorded for the no-match failure at the end
  [ -z "${SHARD:-}" ] && return 0
  case ",$SHARD," in *",$1,"*) SHARD_MATCHED=1; return 0 ;; *) return 1 ;; esac
}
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
fails() { ! "$@"; }
# block AFTER: the indented `( set -e` ... `)` block printed after the first output line holding AFTER, unindented.
block() {
  awk -v k="$1" 'index($0, k) { f = 1; next } f && $0 == "    ( set -e" { b = 1 } b { sub(/^    /, ""); print } b && $0 == ")" { exit }' "$T/out"
}
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
REGROUP="$S/ygg-regroup.sh"
G=(git -c protocol.file.allow=always)
mkdir -p "$T/tmp" && export TMPDIR="$T/tmp" # the script's own temp folder, which a killed run leaves behind
commands() { # the commands the script printed, which are indented with four spaces and nothing else
  grep -E '^    [^ |]' "$T/out" | sed 's/^    //'
}
# paste_in SHELL FILE: FILE run as an operator pastes it: by bash, or by zsh -f (bash when zsh is not installed), with
# no -e of the test's own: each printed recipe stops at its first failure by itself.
ZSH="$(command -v zsh || true)"
if [ -n "$ZSH" ]; then echo "ok   zsh is installed ($ZSH): the zsh cases run in zsh -f"
else echo "ok   zsh is not installed: the zsh cases run in bash"; fi
paste_in() {
  case "$1" in
    bash) bash "$2" ;;
    zsh) if [ -n "$ZSH" ]; then "$ZSH" -f "$2"; else bash "$2"; fi ;;
  esac
}
admin_of() { # WORKTREE: the admin dir its git dir resolves to
  git -C "$1" rev-parse --absolute-git-dir 2>/dev/null
}

# --- Fixtures ------------------------------------------------------------------------------------------------------
# LEAVES are the upstream leaves of the next fixture; group_of NAME is the folder grouped() moves NAME into ("" for
# none). mimir is never moved. REL_URLS=1 makes the umbrella's .gitmodules use relative URLs (../NAME).
LEAVES=(odin voluspa midgard-react mimir)
REL_URLS=0
group_of() {
  case "$1" in
    gungnir | odin | gleipnir | jormungandr) echo engine ;;
    voluspa | havamal) echo libraries ;;
    helheim-go | midgard-react | niflheim-local) echo realms ;;
    *) echo "" ;;
  esac
}
# upstream D: D/up/<leaf> for each of LEAVES, and D/up/yggdrasil at its flat commit.
upstream() {
  local d="$1" n u="$1/up/yggdrasil"
  for n in "${LEAVES[@]}"; do
    git init -q -b main "$d/up/$n"
    printf '%s\n' "$n" >"$d/up/$n/README"
    git -C "$d/up/$n" add README && git -C "$d/up/$n" commit -qm "$n: first"
  done
  git init -q -b main "$u"
  for n in "${LEAVES[@]}"; do
    if [ "$REL_URLS" = 1 ]; then (cd "$u" && "${G[@]}" submodule add -q "../$n" "$n")
    else "${G[@]}" -C "$u" submodule add -q "$d/up/$n" "$n"; fi
  done
  printf 'sum v1\n' >"$u/go.work.sum"
  printf 'doc v1\n' >"$u/docs.txt"
  git -C "$u" add go.work.sum docs.txt && git -C "$u" commit -qm flat
}
# grouped D: the upstream umbrella's next commit: the leaves moved with git mv, docs.txt changed, a new
# engine/README.md.
grouped() {
  local u="$1/up/yggdrasil" n g
  for n in "${LEAVES[@]}"; do
    g="$(group_of "$n")"; [ -n "$g" ] || continue
    mkdir -p "$u/$g" && git -C "$u" mv "$n" "$g/$n"
  done
  printf 'doc v2\n' >"$u/docs.txt"
  mkdir -p "$u/engine" && printf 'engine\n' >"$u/engine/README.md"
  git -C "$u" add docs.txt engine/README.md && git -C "$u" commit -qm grouped
}
# bump D NAME PATH: upstream NAME gets a commit, and the upstream umbrella pins it at PATH in a commit of its own.
bump() {
  local d="$1" u="$1/up/yggdrasil"
  printf 'more\n' >>"$d/up/$2/README"
  git -C "$d/up/$2" commit -qam "$2: second"
  git -C "$u/$3" pull -q
  git -C "$u" add "$3" && git -C "$u" commit -qm "bump $2"
}
# lived_in L OUT: the local umbrella L lived in; its outside worktrees go in OUT.
lived_in() {
  local l="$1" out="$2" n
  for n in "${LEAVES[@]}"; do
    git -C "$l/$n" checkout -q -B main
    printf 'local\n' >"$l/$n/local.txt"
    git -C "$l/$n" add local.txt && git -C "$l/$n" commit -qm "$n: local"
  done
  mkdir -p "$out"
  git -C "$l/odin" worktree add -q -b side "$out/odin-side"
  printf 'wip\n' >"$out/odin-side/wip.txt"
  git -C "$l/odin" worktree add -q -b gone "$out/odin-gone"
  mv "$out/odin-gone" "$out/odin-gone-moved" # odin has a prunable worktree before the run
  git -C "$l/odin" worktree add -q -b locked "$out/odin-locked"
  git -C "$l/odin" worktree lock "$out/odin-locked"
  mv "$out/odin-locked" "$out/odin-locked-moved" # and a locked one whose folder is missing (not prunable)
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
# fixture_full D FULL...: as fixture, but each leaf in FULL is a full clone inside the umbrella (its .git a folder,
# no module dir), with a worktree outside the umbrella (D/outside/NAME-out, with an untracked file) and one nested in
# the leaf (.claude/worktrees/f); and two whose folder is missing: one locked and moved by hand to
# D/outside/NAME-locked-moved, one prunable (moved to D/attic).
fixture_full() {
  local d="$1" n l="$1/local/yggdrasil"; shift
  local -a rest=()
  upstream "$d"
  git clone -q "$d/up/yggdrasil" "$l"
  for n in "${LEAVES[@]}"; do
    if printf '%s\n' "$@" | grep -q -x -F -- "$n"; then
      git -C "$l" submodule --quiet init -- "$n"
      git clone -q "$d/up/$n" "$l/$n"
    else rest+=("$n"); fi
  done
  "${G[@]}" -C "$l" submodule update -q --init -- "${rest[@]}"
  lived_in "$l" "$d/outside"
  for n in "$@"; do
    git -C "$l/$n" worktree add -q -b full-out "$d/outside/$n-out"
    printf 'wip\n' >"$d/outside/$n-out/wip.txt"
    (cd "$l/$n" && git worktree add -q -b full-in .claude/worktrees/f)
    git -C "$l/$n" worktree add -q -b full-locked "$d/outside/$n-locked"
    git -C "$l/$n" worktree lock "$d/outside/$n-locked"
    mv "$d/outside/$n-locked" "$d/outside/$n-locked-moved"
    git -C "$l/$n" worktree add -q -b full-gone "$d/outside/$n-gone"
    mkdir -p "$d/attic" && mv "$d/outside/$n-gone" "$d/attic/$n-gone"
  done
  grouped "$d"
}
# snap U [OUT]: the state a run that changes nothing must leave as it was (remote-tracking refs aside); with OUT, the
# .git files of the worktrees in OUT too.
snap() {
  local u="$1" gd f
  gd="$(git -C "$u" rev-parse --absolute-git-dir)"
  git -C "$u" rev-parse HEAD
  git -C "$u" status --porcelain
  git -C "$u" diff
  git -C "$u" ls-files -s | grep '^160000'
  (cd "$u" && find . -path ./.git -prune -o -printf '%y %p\n' | sort)
  for f in "$u"/*/.git "$u"/*/.claude/worktrees/*/.git "$gd"/modules/*/config "$gd"/modules/*/gitdir \
    "$gd"/modules/*/worktrees/*/gitdir "$u"/*/.git/config "$u"/*/.git/worktrees/*/gitdir \
    ${2:+"$2"/*/.git} ${2:+"$2"/*/.git.ygg-regroup}; do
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
if shard main; then
D="$T/main"; fixture "$D"
L="$D/local/yggdrasil"
mkdir -p "$L/libraries/voluspa" # an empty folder at a new path is allowed
git -C "$L/voluspa" remote set-url origin "$D/elsewhere" # a deliberate origin; the run must keep it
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
check "the run keeps voluspa's deliberate origin URL (no git submodule sync)" \
  same "$(git -C "$L/libraries/voluspa" config remote.origin.url)" "$D/elsewhere"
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
check "odin: the outside worktree's git dir is odin's admin entry" \
  same "$(admin_of "$D/outside/odin-side")" "$L/.git/modules/odin/worktrees/odin-side"
check "odin: the locked worktree with a missing folder is still listed and locked" \
  grep -q -x -F "locked" <(git -C "$L/engine/odin" worktree list --porcelain)
check "odin: the outside worktree keeps its branch" same "$(git -C "$D/outside/odin-side" symbolic-ref --short HEAD)" side
check "odin: the outside worktree keeps its untracked file" same "$(git -C "$D/outside/odin-side" status --porcelain)" "?? wip.txt"
nested="$L/realms/midgard-react/.claude/worktrees/one"
check "midgard-react: the nested worktree moved with its leaf and resolves" toplevel_is "$nested"
check "midgard-react: the nested worktree's git dir is midgard-react's admin entry" \
  same "$(admin_of "$nested")" "$L/.git/modules/midgard-react/worktrees/one"
check "midgard-react: the admin entry points at the nested worktree's new path" \
  same "$(cat "$L/.git/modules/midgard-react/worktrees/one/gitdir")" "$nested/.git"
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
fi
if shard refusals; then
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

# A process named ygg that keeps others out of its /proc folder (PR_SET_NAME, then PR_SET_DUMPABLE 0): it may run a
# run in a folder that moves, and nothing tells.
(cd / && exec python3 -I -c 'import ctypes, time; c = ctypes.CDLL(None); c.prctl(15, b"ygg", 0, 0, 0); c.prctl(4, 0, 0, 0, 0); time.sleep(300)') &
sleeper=$!
for _ in $(seq 50); do [ "$(cat "/proc/$sleeper/comm" 2>/dev/null)" = ygg ] && ! readlink "/proc/$sleeper/cwd" >/dev/null 2>&1 && break; sleep 0.1; done
if ! readlink "/proc/$sleeper/cwd" >/dev/null 2>&1; then
  run "$REGROUP" "$RL"
  check "a process named ygg whose cwd cannot be read is refused (exit 2)" rc_is 2
  check "  the reason names its PID" has "$sleeper (ygg"
  check "  and says that its cwd cannot be read" has "whose cwd cannot be read"
  check "  nothing changed" unchanged
  run "$REGROUP" --force-cwd --dry-run "$RL"
  check "--force-cwd goes on past it (dry run, exit 0)" rc_is 0
else
  echo "skip an unreadable cwd: this user reads every process"
fi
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

# C1: a stale entry of voluspa whose path is now odin's live worktree.
git -C "$RL/voluspa" worktree add -q -b stale "$R/outside/shared"
mv "$R/outside/shared" "$R/outside/shared-old"
git -C "$RL/odin" worktree add -q -b live "$R/outside/shared"
snap "$RL" >"$T/rsnap.0"
run "$REGROUP" "$RL"
check "a stale worktree entry whose path is another module's live worktree is refused (exit 2)" rc_is 2
check "  the reason names the path" has "$R/outside/shared"
check "  nothing changed" unchanged
check "  the live worktree still belongs to odin" same "$(admin_of "$R/outside/shared")" "$RL/.git/modules/odin/worktrees/shared"
check "  the reason names the stale entry" has "the stale entry is $RL/.git/modules/voluspa/worktrees/shared"
check "  and does not send the operator to git worktree prune" hasnt "git worktree prune removes"
check "  and says when to run git worktree repair instead" has "run git worktree repair <its new path> instead"
commands >"$T/fix.sh"
check "  the printed fix deletes nothing" hasnt "rm -r"
check "  the printed fix moves exactly the stale entry to a backup outside the worktrees folder" \
  grep -q -E "^mv -- $RL/.git/modules/voluspa/worktrees/shared $RL/.git/regroup-stale-[0-9-]+/voluspa-shared\$" "$T/fix.sh"
check "  the printed fix is one block that stops at a failure" same "$(head -n 1 "$T/fix.sh") $(tail -n 1 "$T/fix.sh")" "( set -e )"
paste_in bash "$T/fix.sh"
check "  after it, the entry is gone from voluspa's worktrees" gone "$RL/.git/modules/voluspa/worktrees/shared"
check "  and kept, whole, in the backup" test -f "$(echo "$RL"/.git/regroup-stale-*/voluspa-shared)/HEAD"
run "$REGROUP" --dry-run "$RL"
check "  after the printed fix, the preflight passes" rc_is 0
check "  and odin's live worktree is untouched" same "$(admin_of "$R/outside/shared")" "$RL/.git/modules/odin/worktrees/shared"
git -C "$RL/odin" worktree remove "$R/outside/shared"
mv "$R/outside/shared-old" "$R/shared-old-aside"
snap "$RL" >"$T/rsnap.0"

# I2: a worktree of another moved leaf nested in a leaf.
git -C "$RL/voluspa" worktree add -q -b inodin "$RL/odin/.claude/worktrees/v"
snap "$RL" >"$T/rsnap.0"
run "$REGROUP" "$RL"
check "a worktree of another leaf nested in a leaf is refused (exit 2)" rc_is 2
check "  the reason names it" has "$RL/odin/.claude/worktrees/v"
check "  and names the fix" has "worktree move $RL/odin/.claude/worktrees/v"
check "  nothing changed" unchanged
commands | sed "s|DEST\$|$R/v-moved|" >"$T/fix.sh"
check "  the printed fix, with a destination, moves it out" bash -e "$T/fix.sh"
check "  where it still belongs to voluspa" same "$(admin_of "$R/v-moved")" "$RL/.git/modules/voluspa/worktrees/v"
git -C "$RL/voluspa" worktree remove "$R/v-moved"
snap "$RL" >"$T/rsnap.0"

# I2: a worktree of a repo outside the umbrella nested in a leaf.
git init -q -b main "$R/ext" && printf 'x\n' >"$R/ext/x" && git -C "$R/ext" add x && git -C "$R/ext" commit -qm x
git -C "$R/ext" worktree add -q -b inside "$RL/voluspa/ext-wt"
snap "$RL" >"$T/rsnap.0"
run "$REGROUP" "$RL"
check "a worktree of an outside repo nested in a leaf is refused (exit 2)" rc_is 2
check "  the reason names it" has "$RL/voluspa/ext-wt"
check "  nothing changed" unchanged
git -C "$R/ext" worktree remove "$RL/voluspa/ext-wt"
snap "$RL" >"$T/rsnap.0"

# A nested worktree whose .git file holds a relative gitdir would break when it moves.
nwt="$RL/midgard-react/.claude/worktrees/one"
cp "$nwt/.git" "$R/one.git.orig"
printf 'gitdir: ../../../../.git/modules/midgard-react/worktrees/one\n' >"$nwt/.git"
snap "$RL" >"$T/rsnap.0"
run "$REGROUP" "$RL"
check "a nested worktree with a relative gitdir is refused (exit 2)" rc_is 2
check "  the reason names it" has "$nwt"
check "  nothing changed" unchanged
cp "$R/one.git.orig" "$nwt/.git"
snap "$RL" >"$T/rsnap.0"

printf 'mine\n' >"$RL/mine.txt" && git -C "$RL" add mine.txt && git -C "$RL" commit -qm mine
snap "$RL" >"$T/rsnap.0"
run "$REGROUP" "$RL"
check "a HEAD that REF does not contain is refused (exit 2)" rc_is 2
check "  the reason says a fast-forward is not possible" has "fast-forward"
check "  nothing changed" unchanged

# --- A failure after the moves: everything is moved back -----------------------------------------------------------------
fi
if shard back; then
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

# A SIGKILL in the rollback itself, after midgard-react is moved back but before its links are: a rerun names every
# leaf's state and prints the commands that fix it.
YGG_REGROUP_TEST_FAIL=merge YGG_REGROUP_TEST_KILL_IN_ROLLBACK=1 run bash -c '"$@"; exit $?' _ "$REGROUP" "$BL"
check "a SIGKILL in the rollback leaves midgard-react at its old path" test -d "$BL/midgard-react/.git" -o -f "$BL/midgard-react/.git"
run "$REGROUP" "$BL"
check "  a rerun refuses (exit 2)" rc_is 2
check "  and says midgard-react's links name another path" has "midgard-react: midgard-react holds the leaf, but its links name another path"
check "  and says odin is at its new path" has "engine/odin already holds the leaf"
commands >"$T/recipe.sh"
check "  the printed commands paste as they are (no prompt prefix)" hasnt '     $ '
check "  the printed commands, pasted into zsh -f, fix all three" paste_in zsh "$T/recipe.sh"
snap "$BL" >"$T/bsnap.2"
check "  after them, everything is as before" same "$(cat "$T/bsnap.0")" "$(cat "$T/bsnap.2")"

# A reader that goes away just after the fast-forward: the umbrella is at REF, so the leaves stay at their new paths.
YGG_REGROUP_TEST_KILL_AFTER=merge YGG_REGROUP_TEST_PAUSE=1 YGG_REGROUP_TEST_ECHO=1 "$REGROUP" "$BL" 2>"$T/out" |
  { while IFS= read -r l; do case "$l" in *"fast-forwarding"*) break ;; esac; done; }
check "a broken pipe after the fast-forward does not roll the leaves back" hasnt "rolled back"
check "  HEAD is REF" same "$(git -C "$BL" rev-parse HEAD)" "$(git -C "$BL" rev-parse origin/main)"
check "  odin resolves at its new path" toplevel_is "$BL/engine/odin"
check "  midgard-react's nested worktree resolves at its new path" toplevel_is "$BL/realms/midgard-react/.claude/worktrees/one"
run "$REGROUP" "$BL"
check "  a rerun has nothing to move and verifies (exit 0)" rc_is 0

# --- A failure in the middle of the moves: the leaves moved so far are moved back -------------------------------------
fi
if shard mid; then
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

# --- An abnormal stop in the middle of the moves (test hook: after N moves) --------------------------------------------
fi
if shard kill; then
K="$T/kill"; fixture "$K"
KL="$K/local/yggdrasil"
snap "$KL" >"$T/ksnap.0"
back_as_before() { snap "$KL" >"$T/ksnap.x"; same "$(cat "$T/ksnap.0")" "$(cat "$T/ksnap.x")"; }

# SIGPIPE: the reader goes away after "moving odin"; the next line the script writes fails.
YGG_REGROUP_TEST_KILL_AFTER=1 YGG_REGROUP_TEST_PAUSE=1 "$REGROUP" "$KL" 2>"$T/out" |
  { while IFS= read -r l; do case "$l" in *"moving odin"*) break ;; esac; done; }
rc="${PIPESTATUS[0]}"
check "a reader that goes away after the first move: the script exits non-zero" test "$rc" != 0
check "  and rolls back" has "rolled back"
check "  the umbrella, leaves and module dirs are as before" back_as_before
for sig in HUP INT TERM; do
  YGG_REGROUP_TEST_KILL_AFTER=1 YGG_REGROUP_TEST_SIGNAL="$sig" run "$REGROUP" "$KL"
  check "SIG$sig after the first move exits 1" rc_is 1
  check "  and rolls back" has "rolled back"
  check "  the umbrella, leaves and module dirs are as before" back_as_before
done

# I4: the old path reappears before the rollback: the leaf stays, consistent, at its new path, and the script prints
# the commands that move it back.
YGG_REGROUP_TEST_KILL_AFTER=3 YGG_REGROUP_TEST_SIGNAL=TERM YGG_REGROUP_TEST_REMAKE_OLD=1 run "$REGROUP" "$KL"
mr="$KL/realms/midgard-react"
check "an old path that reappeared: exit 1" rc_is 1
check "  says the leaf was left at its new path" has "midgard-react was left at realms/midgard-react"
check "  the folder at the old path is untouched (no .git written into it)" gone "$KL/midgard-react/.git"
check "  midgard-react resolves at its new path" toplevel_is "$mr"
check "  midgard-react's git dir is its module dir" same "$(admin_of "$mr")" "$KL/.git/modules/midgard-react"
check "  its nested worktree resolves at the new path" same "$(admin_of "$mr/.claude/worktrees/one")" "$KL/.git/modules/midgard-react/worktrees/one"
check "  odin and voluspa are back at their old paths" toplevel_is "$KL/odin"
check "  (voluspa)" toplevel_is "$KL/voluspa"
check "  HEAD is unchanged" same "$(git -C "$KL" rev-parse HEAD)" "$(head -n 1 "$T/ksnap.0")"
mv "$KL/midgard-react" "$K/midgard-react-junk"
commands >"$T/recipe.sh"
check "  the printed commands paste as they are (no prompt prefix)" hasnt '     $ '
check "  the printed commands, pasted into bash, move it back" paste_in bash "$T/recipe.sh"
check "  after them, everything is as before" back_as_before

# SIGKILL: no rollback can run; a rerun refuses and prints the commands that move the leaf back.
# (through a second bash, so that its "Killed" line lands in the output, not in the test's)
YGG_REGROUP_TEST_KILL_AFTER=3 YGG_REGROUP_TEST_SIGNAL=KILL run bash -c '"$@"; exit $?' _ "$REGROUP" "$KL"
check "SIGKILL after three moves leaves the leaves at their new paths" toplevel_is "$KL/realms/midgard-react"
run "$REGROUP" "$KL"
check "  a rerun refuses (exit 2)" rc_is 2
for p in engine/odin libraries/voluspa realms/midgard-react; do
  check "  and says $p holds its leaf already" has "$p already holds the leaf"
done
commands >"$T/recipe.sh"
check "  the printed commands paste as they are (no prompt prefix)" hasnt '     $ '
check "  each leaf's commands are one block that stops at a failure" same "$(grep -c -x '( set -e' "$T/recipe.sh") $(grep -c -x ')' "$T/recipe.sh")" "3 3"
# A folder in the way at odin's old path: its mv -T fails, and nothing after it in odin's block may run.
mkdir -p "$KL/odin" && printf 'x\n' >"$KL/odin/in-the-way"
for sh in bash zsh; do
  paste_in "$sh" "$T/recipe.sh" >/dev/null 2>&1
  check "  pasted into $sh with a folder in odin's way: no .git file is written into that folder" gone "$KL/odin/.git"
  check "  and odin's core.worktree still names its new path" \
    same "$(git config -f "$KL/.git/modules/odin/config" core.worktree)" "../../../engine/odin"
  check "  and odin still resolves at its new path" toplevel_is "$KL/engine/odin"
done
mv "$KL/odin" "$K/odin-in-the-way"
check "  the other leaves' blocks ran: voluspa is back" toplevel_is "$KL/voluspa"
run "$REGROUP" "$KL"
check "  a rerun names odin alone" has "engine/odin already holds the leaf"
commands >"$T/recipe.sh"
check "  the printed commands, pasted into zsh -f, move it back" paste_in zsh "$T/recipe.sh"
check "  after them, everything is as before" back_as_before
run "$REGROUP" "$KL"
check "  then a run regroups the umbrella (exit 0)" rc_is 0
check "  and verifies" has "verification passed"

# --- All nine leaves, relative URLs, pins moved in the commits between, a leaf behind its pin ---------------------------
fi
if shard nine; then
LEAVES=(gungnir odin gleipnir jormungandr voluspa havamal helheim-go midgard-react niflheim-local mimir)
REL_URLS=1
A="$T/nine"
upstream "$A"
git clone -q "$A/up/yggdrasil" "$A/local/yggdrasil"
AL="$A/local/yggdrasil"
"${G[@]}" -C "$AL" submodule update -q --init
lived_in "$AL" "$A/outside"
git -C "$AL/gleipnir" reset -q --hard HEAD~1 # gleipnir: main is at the pin, so behind the pin REF gives it
bump "$A" gleipnir gleipnir                   # a commit before the move that moves a pin
grouped "$A"
bump "$A" odin engine/odin                    # and one after it
for n in "${LEAVES[@]}"; do leafstate "$AL/$n" >"$T/abefore.$n"; done
run "$REGROUP" "$AL"
check "nine leaves: the run exits 0" rc_is 0
check "  and verifies" has "verification passed"
check "  the umbrella is at upstream's last commit" same "$(git -C "$AL" rev-parse HEAD)" "$(git -C "$A/up/yggdrasil" rev-parse HEAD)"
for n in "${LEAVES[@]}"; do
  g="$(group_of "$n")"; p="${g:+$g/}$n"
  check "  $n: at $p, with its branch, HEAD and status" same "$(leafstate "$AL/$p" 2>&1)" "$(cat "$T/abefore.$n")"
  check "  $n: rev-parse --show-toplevel is $p" toplevel_is "$AL/$p"
done
check "  the .gitmodules URLs are still relative" same "$(git -C "$AL" config -f .gitmodules submodule.odin.url)" "../odin"
check "  the umbrella's status shows no deleted or untracked leaf folder" super_clean_of "$AL" \
  gungnir odin gleipnir jormungandr voluspa havamal helheim-go midgard-react niflheim-local
LEAVES=(odin voluspa midgard-react mimir)
REL_URLS=0

# --- Full-clone leaves: a leaf whose .git is a folder, beside absorbed ones ---------------------------------------------
fi
if shard full; then
F="$T/full"; fixture_full "$F" voluspa midgard-react
FL="$F/local/yggdrasil"
check "full clones: voluspa's .git is a folder" test -d "$FL/voluspa/.git"
check "  the umbrella has no module dir for it" gone "$FL/.git/modules/voluspa"
for n in odin voluspa midgard-react mimir; do leafstate "$FL/$n" >"$T/fbefore.$n"; done
check "  voluspa's locked worktree, moved by hand, works before the run" \
  same "$(admin_of "$F/outside/voluspa-locked-moved")" "$FL/voluspa/.git/worktrees/voluspa-locked"
run "$REGROUP" --dry-run "$FL"
check "  the dry run passes (exit 0)" rc_is 0
check "  the plan says the locked entry with a missing folder needs repair after the run" \
  has "NEEDS REPAIR after the run: voluspa: its worktree entry voluspa-locked (locked) names the missing folder $F/outside/voluspa-locked"
check "  and the prunable one" has "NEEDS REPAIR after the run: voluspa: its worktree entry voluspa-gone names the missing folder $F/outside/voluspa-gone"
check "  and midgard-react's" has "NEEDS REPAIR after the run: midgard-react: its worktree entry midgard-react-gone"
check "  with the repair command at the new path" has "    git -C $FL/libraries/voluspa worktree repair PATH"
check "  but not odin's, whose module dir does not move" hasnt "NEEDS REPAIR after the run: odin"
run "$REGROUP" "$FL"
check "  the run exits 0" rc_is 0
check "  and verifies" has "verification passed"
check "  but does not just say passed: 4 entries need repair" \
  has "verification passed, but 4 worktree entries need repair after the run (see the NEEDS REPAIR lines)"
check "  the NEEDS REPAIR lines come after the verification too" \
  same "$(grep -c '^NEEDS REPAIR after the run: voluspa: its worktree entry voluspa-locked ' "$T/out")" 2
cp "$T/out" "$T/full.out"
check "  voluspa's hand-moved worktree is broken after the run, as said" fails toplevel_is "$F/outside/voluspa-locked-moved"
cmd="$(grep -m 1 -x "    git -C .*/libraries/voluspa worktree repair PATH" "$T/full.out" | sed 's/^    //')"
printf '%s\n' "${cmd% PATH} $F/outside/voluspa-locked-moved" >"$T/repair.sh"
check "  the printed repair command, with its path, runs" paste_in bash "$T/repair.sh"
check "  then it resolves to the moved entry" \
  same "$(admin_of "$F/outside/voluspa-locked-moved")" "$FL/libraries/voluspa/.git/worktrees/voluspa-locked"
check "  and is still locked" grep -q -x -F locked <(git -C "$FL/libraries/voluspa" worktree list --porcelain)
cp "$T/full.out" "$T/out"
block "entry voluspa-gone names" >"$T/drop.sh"
check "  the printed commands for a gone worktree are a block" same "$(head -n 1 "$T/drop.sh") $(tail -n 1 "$T/drop.sh")" "( set -e )"
check "  pasted into zsh -f, they run" paste_in zsh "$T/drop.sh"
check "  the entry is gone from the worktrees folder" gone "$FL/libraries/voluspa/.git/worktrees/voluspa-gone"
check "  and kept in a backup" test -f "$(echo "$FL/libraries/voluspa/.git"/regroup-stale-*/voluspa-gone/gitdir)"
for p in odin:engine/odin voluspa:libraries/voluspa midgard-react:realms/midgard-react; do
  n="${p%%:*}" new="$FL/${p#*:}"
  check "  $n: branch, HEAD and status as before" same "$(leafstate "$new" 2>&1)" "$(cat "$T/fbefore.$n")"
  check "  $n: rev-parse --show-toplevel is the new path" toplevel_is "$new"
done
for p in voluspa:libraries/voluspa midgard-react:realms/midgard-react; do
  n="${p%%:*}" new="$FL/${p#*:}"
  check "  $n: --absolute-git-dir is the new path's .git" same "$(admin_of "$new")" "$new/.git"
  check "  $n: the worktree outside resolves to the moved git dir" same "$(admin_of "$F/outside/$n-out")" "$new/.git/worktrees/$n-out"
  check "  $n: its .git file names the moved entry" same "$(cat "$F/outside/$n-out/.git")" "gitdir: $new/.git/worktrees/$n-out"
  check "  $n: the outside worktree keeps its untracked file" same "$(git -C "$F/outside/$n-out" status --porcelain)" "?? wip.txt"
  check "  $n: the nested worktree resolves to the moved git dir" same "$(admin_of "$new/.claude/worktrees/f")" "$new/.git/worktrees/f"
  check "  $n: the nested worktree's entry names its new path" same "$(cat "$new/.git/worktrees/f/gitdir")" "$new/.claude/worktrees/f/.git"
done
check "  voluspa: no worktree is prunable" same "$(prunables "$FL/libraries/voluspa")" 0
check "  midgard-react: only its gone worktree is prunable" same "$(prunables "$FL/realms/midgard-react")" 1
check "  midgard-react: its other nested worktree resolves too" \
  same "$(admin_of "$FL/realms/midgard-react/.claude/worktrees/one")" "$FL/realms/midgard-react/.git/worktrees/one"
check "  odin, absorbed, resolves to its module dir" same "$(admin_of "$FL/engine/odin")" "$FL/.git/modules/odin"
check "  odin's outside worktree resolves" toplevel_is "$F/outside/odin-side"
check "  no module dir was made for voluspa" gone "$FL/.git/modules/voluspa"
run "$REGROUP" "$FL"
check "  a second run says nothing to move" has "nothing to move"

# Full clones: refusals, a SIGKILL in the moves and one in the rollback.
fi
if shard fullkill; then
F2="$T/fullkill"; fixture_full "$F2" voluspa midgard-react
F2L="$F2/local/yggdrasil"
fresnap() { snap "$F2L" "$F2/outside" >"$T/fk.0"; }
fback() { snap "$F2L" "$F2/outside" >"$T/fk.x"; same "$(cat "$T/fk.0")" "$(cat "$T/fk.x")"; }
cp "$F2/outside/voluspa-out/.git" "$F2/voluspa-out.git.orig"
printf 'gitdir: %s\n' "$F2/nowhere" >"$F2/outside/voluspa-out/.git"
fresnap
run "$REGROUP" "$F2L"
check "full clones: a worktree whose .git does not point back is refused (exit 2)" rc_is 2
check "  the reason names it" has "$F2/outside/voluspa-out/.git points at"
check "  nothing changed" fback
cp "$F2/voluspa-out.git.orig" "$F2/outside/voluspa-out/.git"

git -C "$F2L/voluspa" config core.worktree "$F2L/voluspa"
fresnap
run "$REGROUP" "$F2L"
check "full clones: core.worktree set in the clone is refused (exit 2)" rc_is 2
check "  the reason names it" has "voluspa: $F2L/voluspa/.git/config sets core.worktree"
check "  nothing changed" fback
git -C "$F2L/voluspa" config --unset core.worktree

mkdir -p "$F2L/.git/modules/voluspa"
fresnap
run "$REGROUP" "$F2L"
check "full clones: a module dir beside the full clone is refused (exit 2)" rc_is 2
check "  the reason names it" has "voluspa: voluspa is a full clone (its .git is a folder), but the umbrella also has a module dir for it"
check "  nothing changed" fback
mv "$F2L/.git/modules/voluspa" "$F2/modules-voluspa-aside"

mv "$F2L/voluspa/.git" "$F2/voluspa-git-aside"
fresnap
run "$REGROUP" "$F2L"
check "full clones: a leaf with no .git is refused (exit 2)" rc_is 2
check "  the reason says what a leaf needs, not absorbgitdirs" has "voluspa: voluspa/.git is missing or a link, so voluspa is not a populated leaf (a full clone has a .git folder, an absorbed submodule a .git file)"
check "  nothing changed" fback
mv "$F2/voluspa-git-aside" "$F2L/voluspa/.git"

fresnap
(cd "$F2/outside/voluspa-out" && exec sleep 300) &
sleeper=$!
for _ in $(seq 50); do [ "$(readlink "/proc/$sleeper/cwd" 2>/dev/null)" = "$F2/outside/voluspa-out" ] && break; sleep 0.1; done
run "$REGROUP" "$F2L"
check "full clones: a process with its cwd in an outside worktree of a full clone is refused (exit 2)" rc_is 2
check "  the reason names its PID" has "$sleeper"
check "  and the worktree" has "in voluspa's worktree $F2/outside/voluspa-out"
check "  nothing changed" fback
run "$REGROUP" --force-cwd --dry-run "$F2L"
check "  --force-cwd skips that check (dry run, exit 0)" rc_is 0
kill "$sleeper" 2>/dev/null; wait "$sleeper" 2>/dev/null; sleeper=""

fresnap
for sh in bash zsh; do
  YGG_REGROUP_TEST_KILL_AFTER=3 YGG_REGROUP_TEST_SIGNAL=KILL run bash -c '"$@"; exit $?' _ "$REGROUP" "$F2L"
  check "full clones: SIGKILL after three moves leaves midgard-react at its new path" test -d "$F2L/realms/midgard-react/.git"
  run "$REGROUP" "$F2L"
  check "  a rerun refuses (exit 2)" rc_is 2
  check "  and names voluspa" has "libraries/voluspa already holds the leaf"
  check "  and midgard-react" has "realms/midgard-react already holds the leaf"
  commands >"$T/recipe.sh"
  check "  the printed commands, pasted into $sh, move the leaves back" paste_in "$sh" "$T/recipe.sh"
  check "  after them, everything is as before" fback
done
YGG_REGROUP_TEST_FAIL=merge YGG_REGROUP_TEST_KILL_IN_ROLLBACK=1 run bash -c '"$@"; exit $?' _ "$REGROUP" "$F2L"
check "full clones: a SIGKILL in the rollback leaves midgard-react at its old path" test -d "$F2L/midgard-react/.git"
run "$REGROUP" "$F2L"
check "  a rerun refuses (exit 2)" rc_is 2
check "  and says midgard-react's links name another path" has "midgard-react: midgard-react holds the leaf, but its links name another path"
commands >"$T/recipe.sh"
check "  the printed commands, pasted into zsh -f, fix all three" paste_in zsh "$T/recipe.sh"
check "  after them, everything is as before" fback

YGG_REGROUP_TEST_KILL_IN_WRITE="$F2/outside/voluspa-out/.git" run bash -c '"$@"; exit $?' _ "$REGROUP" "$F2L"
check "full clones: a SIGKILL between a temp write and its rename leaves a stray" test -f "$F2/outside/voluspa-out/.git.ygg-regroup"
run "$REGROUP" "$F2L"
check "  a rerun refuses (exit 2)" rc_is 2
check "  and its commands remove the stray" has "    rm -f -- $F2/outside/voluspa-out/.git.ygg-regroup"
commands >"$T/recipe.sh"
check "  the printed commands, pasted into zsh -f, run" paste_in zsh "$T/recipe.sh"
check "  the stray is gone" gone "$F2/outside/voluspa-out/.git.ygg-regroup"
check "  after them, everything is as before" fback

strays=("$F2/outside/voluspa-out/.git.ygg-regroup" "$F2L/odin/.git.ygg-regroup" "$F2L/midgard-react/.git/worktrees/f/gitdir.ygg-regroup")
decoys=("$F2/outside/voluspa-out/.git.ygg-regroupX" "$F2/outside/odin-side/.git.ygg-regroup" "$F2L/voluspa/sub/.git.ygg-regroup")
mkdir -p "$F2L/voluspa/sub"
for f in "${strays[@]}" "${decoys[@]}"; do printf 'x\n' >"$f"; done
run "$REGROUP" --dry-run "$F2L"
check "full clones: strays from a stopped run, with the leaves at their old paths: the dry run passes (exit 0)" rc_is 0
for f in "${strays[@]}"; do check "  it names the stray $f" has "NOTE a stray temp file from a stopped run: $f; the run removes it"; done
for f in "${decoys[@]}"; do check "  but not $f" hasnt "stopped run: $f;"; done
for f in "${strays[@]}"; do check "  the dry run keeps $f" test -f "$f"; done
run "$REGROUP" "$F2L"
check "  then a run regroups the umbrella (exit 0)" rc_is 0
check "  and verifies" has "verification passed"
for f in "${strays[@]}"; do check "  it removed the stray $f" has "removed the stray temp file $f"; done
check "  the strays are gone" gone "$F2L/engine/odin/.git.ygg-regroup"
check "  outside too" gone "$F2/outside/voluspa-out/.git.ygg-regroup"
check "  and in the admin entry" gone "$F2L/realms/midgard-react/.git/worktrees/f/gitdir.ygg-regroup"
for f in "$F2/outside/voluspa-out/.git.ygg-regroupX" "$F2/outside/odin-side/.git.ygg-regroup" "$F2L/libraries/voluspa/sub/.git.ygg-regroup"; do
  check "  it kept $f" test -f "$f"
done

# --- An umbrella that is itself a submodule (its leaves' git dirs are in the outer repo's .git/modules) --------------------
fi
if shard nested; then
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

fi
if [ -n "${SHARD:-}" ] && [ "$SHARD_MATCHED" -eq 0 ]; then echo "FAIL SHARD=$SHARD matches no section of this test"; fail=1; fi
hermetic_done
exit "$fail"
