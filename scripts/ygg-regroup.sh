#!/usr/bin/env bash
# Move the leaves of a lived-in umbrella to the paths a newer commit gives them, then fast-forward the umbrella to
# that commit. A one-time migration for a superproject whose submodules moved upstream with `git mv` (names kept),
# such as yggdrasil's move of its nine leaves into engine/, libraries/ and realms/.
#   ygg-regroup.sh [--dry-run] [--force-cwd] UMBRELLA [REF]
# REF defaults to origin/main. A plain `git pull && git submodule update --init` is unsafe on a lived-in umbrella: the
# old folders stay behind with the work in them, the module git dirs are pointed at fresh detached checkouts, and the
# worktrees nested in a leaf break. This script does what `git mv` does for each moved submodule, without the index,
# and without `git worktree repair` (on git 2.34 it sweeps every linked worktree and can take over another's).
#   1. Preflight, before any change. It refuses (exit 2) and says why unless:
#      * UMBRELLA is the top of a git repo whose HEAD has a .gitmodules, with no merge, rebase, cherry-pick, revert or
#        bisect in progress;
#      * REF exists: when REF is REMOTE/BRANCH it runs `git fetch --no-recurse-submodules REMOTE` first, also with
#        --dry-run (that changes only remote-tracking refs); HEAD is an ancestor of REF;
#      * nothing is staged; no tracked file that REF changes has a local change, and `git read-tree -n -m -u HEAD REF`
#        agrees (untracked files and other changed files, such as go.work.sum, are allowed and kept);
#      * every linked worktree entry of the umbrella and of every leaf (`<git dir>/worktrees/<id>`) names its path in
#        an absolute gitdir file, and each entry whose folder exists has a .git file there that points back at it.
#        A stale entry whose path is now another entry's worktree is named, with the commands that move it whole into
#        a backup folder in the umbrella's git dir (git worktree prune keeps it, because the path exists). Entries
#        whose folder is missing (prunable, or locked) are left alone;
#      * for each submodule name whose path in REF's .gitmodules differs from HEAD's (the name has no `/`): both paths
#        are gitlinks; the old folder is a populated leaf of one of two kinds, with no nested submodules and no
#        core.worktree in config.worktree: an absorbed submodule, whose .git file and core.worktree point at the
#        umbrella's module dir (`git rev-parse --git-path modules/NAME`); or a full clone, whose .git is a folder
#        (its git dir, which moves with it; `git submodule absorbgitdirs` cannot absorb a clone with linked
#        worktrees on git 2.34), with no core.worktree in its config and no module dir for NAME in the umbrella
#        (the live worktrees of its .git must point back at it, as above); the new path does not exist or is an empty folder, on the same file system,
#        with no link on the way and no other leaf's path above or below it; every `.git` inside the old folder (found
#        with find) is the .git file of a live worktree of that leaf, with an absolute gitdir; no worktree of another
#        repo lives there (the refusal names `git worktree move`); and no process has its cwd in the old folder, or,
#        for a full clone, in one of its live worktrees outside it, whose git dir moves (/proc/*/cwd; unreadable
#        entries are skipped; the PIDs and the worktree are named; checked again just before the first move).
#        --force-cwd skips only the cwd checks. The second of them: no process named ygg runs whose cwd cannot be read,
#        since its run may be in a folder that moves (a process that has ended and was not reaped runs nothing).
#      * When a run or its rollback was killed half way, it refuses, names each leaf's state, and prints the commands
#        that bring each leaf back to its old path, indented and ready to paste: for a leaf whose old folder is missing
#        and whose new path holds it, and for a leaf at its old path whose .git file, core.worktree or nested admin
#        entries name another path, or, for a full clone, whose admin entries or worktree .git files name the new
#        path. The commands also remove the stray temp files (FILE.ygg-regroup) a stop between a write and its rename
#        left next to a file the script rewrites. Run them, then run this script again. A stray found while every
#        leaf is at its old path is named in the plan and removed by the run, after the checks.
#   2. The plan: one line per leaf, `NAME: OLD -> NEW`, or "nothing to move". Then a NEEDS REPAIR line for each
#      worktree entry of a full clone whose folder is missing (prunable, or locked and moved by hand): the entry moves
#      with the clone, so a worktree moved by hand works before the run and not after. The lines give the command
#      to run after the run, `git -C NEW worktree repair PATH`, or the commands that move the entry into a backup.
#      --dry-run stops here (exit 0).
#   3. For each leaf: mkdir -p the parent, mv the folder (everything in it moves: untracked files, the .git file,
#      nested worktrees), write its .git file with the relative gitdir for its new depth, set core.worktree in the
#      module dir's config to the relative path of the new folder, and write the new path into the admin `gitdir`
#      file of each worktree nested in it. The module dirs do not move, so worktrees outside need nothing. A full
#      clone needs no .git file or core.worktree: the .git file of each of its live worktrees, outside the leaf or
#      nested in it, is rewritten to name the moved entry (`gitdir: NEW/.git/worktrees/<id>`), and the admin
#      `gitdir` file of each nested one names its new path. Each file is written beside itself and renamed over it.
#      Until the fast-forward has succeeded (HEAD is REF), any stop moves every leaf moved so far back, with its
#      original .git file, core.worktree, admin files and worktree .git files, and removes the folders it made when empty: a failed step,
#      a failed fast-forward, an error exit, SIGINT, SIGTERM or SIGHUP, or a reader that went away (SIGPIPE is
#      ignored, so the write fails and the script exits). Exit 1. Once HEAD is REF, no stop moves a leaf back.
#      When the old path has reappeared meanwhile, the leaf stays, consistent, at its new path, and the script prints
#      the commands that move it back. The result is reported from a check of each leaf, not from exit codes.
#   4. `git merge --ff-only REF` in the umbrella, with submodule.recurse, hooks, auto maintenance and auto gc off (a
#      post-merge hook is not run; a NOTE says so). It never runs `git submodule update` or `git submodule sync`:
#      each leaf keeps its branch, checkout and remote URLs.
#   5. Verification, one ok or FAIL line each. For each moved leaf: the old folder is gone; its branch and HEAD are
#      unchanged; `git status --porcelain` lists the same entries; `rev-parse --show-toplevel` is the new path; the
#      `--absolute-git-dir` is the module dir (a full clone: NEW/.git); the umbrella's index has a gitlink there and
#      `git submodule status` sees it initialised; each worktree entry
#      recorded before the moves is still there, and each whose folder existed is at its path (moved with the leaf,
#      or unchanged), with `--absolute-git-dir` equal to its entry (a full clone's entries moved to
#      NEW/.git/worktrees/<id>), the entry naming it, and `worktree list` not
#      calling it prunable. Entries another session adds or removes during the run are not checked. For the umbrella:
#      HEAD is REF; its status shows no leaf folder deleted or untracked; its unstaged diff of tracked files is
#      unchanged (go.work.sum's local change is kept); every untracked entry it had is still there. The NEEDS REPAIR
#      lines are printed again, and the last line says how many entries need repair (the exit code stays 0).
# A second run on a regrouped umbrella prints "nothing to move", fast-forwards if REF moved on, and verifies.
# Exit: 0 done, 1 a step or a verification failed, 2 refused (nothing was changed).
# For tests only: YGG_REGROUP_TEST_FAIL=merge makes the fast-forward fail after the moves; after N moves, or just
# after the fast-forward with N=merge, YGG_REGROUP_TEST_KILL_AFTER=N makes the script, in this order, remake the last
# leaf's old folder with a file in it (YGG_REGROUP_TEST_REMAKE_OLD=1, not with merge), sleep
# (YGG_REGROUP_TEST_PAUSE=SECONDS), write a line (YGG_REGROUP_TEST_ECHO=1) and send itself a signal
# (YGG_REGROUP_TEST_SIGNAL=NAME); YGG_REGROUP_TEST_KILL_IN_ROLLBACK=1 makes it SIGKILL itself in a rollback, just after
# moving the first leaf back; YGG_REGROUP_TEST_KILL_IN_WRITE=FILE makes it SIGKILL itself between writing
# FILE.ygg-regroup and renaming it over FILE.
set -euo pipefail
# A GIT_DIR or GIT_WORK_TREE from the caller would point every git command below somewhere else.
# shellcheck disable=SC2046 # one variable name per word
unset $(git rev-parse --local-env-vars)
export LC_ALL=C
trap '' PIPE # a write to a reader that went away fails and the script exits through its EXIT trap, never silently
QUIET=(-c maintenance.auto=false -c gc.auto=0)

usage() { echo "usage: ygg-regroup.sh [--dry-run] [--force-cwd] UMBRELLA [REF]" >&2; exit 2; }
refuse() { echo "ygg-regroup: refused: $*" >&2; echo "ygg-regroup: nothing was changed" >&2; exit 2; }
say() { echo "ygg-regroup: $*"; }
indent() { sed 's/^/     | /'; }

dry=0 force_cwd=0
pos=()
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) dry=1; shift ;;
    --force-cwd) force_cwd=1; shift ;;
    -h | --help) usage ;;
    --) shift; pos+=("$@"); break ;;
    -*) usage ;;
    *) pos+=("$1"); shift ;;
  esac
done
[ "${#pos[@]}" -ge 1 ] && [ "${#pos[@]}" -le 2 ] || usage
U="${pos[0]}" REF="${pos[1]:-origin/main}"

# phase: pre (nothing changed yet), moving (a leaf may have moved; the EXIT trap rolls back), merged.
phase=pre
W="$(mktemp -d)"
on_exit() {
  local rc=$?
  set +e
  trap '' INT TERM HUP
  if [ "$phase" = moving ]; then
    [ "$rc" != 0 ] || rc=1
    echo "ygg-regroup: stopped while moving the leaves (exit $rc)" >&2
    rollback
  fi
  rm -rf -- "$W"
  exit "$rc"
}
trap on_exit EXIT

# --- 1. Preflight: nothing below changes the umbrella until the plan is printed -------------------------------------
[ -d "$U" ] || refuse "no folder at $U"
U="$(cd -P -- "$U" && pwd -P)"
cd "$U" # the script's own cwd is never in a folder it moves
top="$(git rev-parse --show-toplevel 2>/dev/null)" || refuse "$U is not in a git repo"
[ "$top" = "$U" ] || refuse "$U is not the top of its git repo ($top is)"
git rev-parse -q --verify HEAD >/dev/null || refuse "$U has no commit"
git cat-file -e HEAD:.gitmodules 2>/dev/null || refuse "$U is not a git superproject: HEAD has no .gitmodules"
GD="$(git rev-parse --absolute-git-dir)"
for f in MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD BISECT_LOG rebase-merge rebase-apply; do
  [ ! -e "$GD/$f" ] || refuse "an operation is in progress in $U ($GD/$f exists); finish or abort it first"
done

remote_of() { # REF: the remote REF names (REMOTE/...), or nothing
  local r best=""
  while IFS= read -r r; do
    case "${1#refs/remotes/}" in "$r"/*) [ "${#r}" -le "${#best}" ] || best="$r" ;; esac
  done < <(git remote)
  printf '%s' "$best"
}
remote="$(remote_of "$REF")"
if [ -n "$remote" ]; then
  say "fetching $remote"
  git "${QUIET[@]}" fetch --quiet --no-recurse-submodules "$remote" 2>&1 | indent || refuse "git fetch $remote failed"
fi
ref_sha="$(git rev-parse -q --verify "$REF^{commit}" 2>/dev/null)" || refuse "REF $REF does not exist in $U"
head_sha="$(git rev-parse HEAD)"
git merge-base --is-ancestor "$head_sha" "$ref_sha" ||
  refuse "HEAD ($head_sha) is not an ancestor of $REF ($ref_sha): a fast-forward is not possible"
git cat-file -e "$ref_sha:.gitmodules" 2>/dev/null || refuse "$REF has no .gitmodules"

[ -z "$(git ls-files -u)" ] || refuse "the umbrella's index has unmerged entries"
if ! git diff --cached --quiet; then
  refuse "the umbrella has staged changes; unstage or commit them first:
$(git diff --cached --name-status | indent)"
fi
declare -A ref_changes=()
while IFS= read -r -d '' f; do ref_changes["$f"]=1; done < <(git diff --no-renames --name-only -z "$head_sha" "$ref_sha")
clash=()
while IFS= read -r -d '' f; do
  [ -z "${ref_changes[$f]:-}" ] || clash+=("$f")
done < <(git diff --no-renames --name-only -z --ignore-submodules=all)
[ "${#clash[@]}" -eq 0 ] ||
  refuse "these files have local changes and $REF changes them; commit, stash or revert them first: ${clash[*]}"
if ! out="$(git -c submodule.recurse=false read-tree -n -m -u "$head_sha" "$ref_sha" 2>&1)"; then
  refuse "git says a fast-forward to $REF would fail in the working tree:
$(printf '%s\n' "$out" | indent)"
fi

# The submodules of a commit: NAME -> PATH, from its .gitmodules, in file order.
declare -A head_path=() ref_path=()
ref_names=()
read_paths() { # REV KIND: fills head_path or ref_path (KIND head|ref), and ref_names for ref
  local rec key name val
  while IFS= read -r -d '' rec; do
    key="${rec%%$'\n'*}" val="${rec#*$'\n'}"
    name="${key#submodule.}" name="${name%.path}"
    val="${val%/}"
    case "$val" in '' | /* | ./* | ../* | */.. | */../* | .. | */./* | */. | *//*) refuse "$1:.gitmodules has an unusual path for $name: '$val'" ;; esac
    if [ "$2" = head ]; then head_path["$name"]="$val"; else ref_path["$name"]="$val"; ref_names+=("$name"); fi
  done < <(git config -z --blob "$1:.gitmodules" --get-regexp '^submodule\..*\.path$' || true)
}
read_paths "$head_sha" head
read_paths "$ref_sha" ref
moves=() notes=()
for name in "${ref_names[@]}"; do
  if [ -z "${head_path[$name]:-}" ]; then notes+=("NOTE $name is new in $REF; it is not moved (init it later)")
  elif [ "${head_path[$name]}" != "${ref_path[$name]}" ]; then moves+=("$name"); fi
done
for name in "${!head_path[@]}"; do
  [ -n "${ref_path[$name]:-}" ] || notes+=("NOTE $name is gone from $REF's .gitmodules; its folder ${head_path[$name]} is left as it is")
done

is_gitlink() { [ "$(git ls-tree "$1" -- "$2" | cut -c1-6)" = 160000 ]; }
abspath() { case "$1" in /*) printf '%s' "$1" ;; *) printf '%s/%s' "$2" "$1" ;; esac; }
realdir() { (cd -P -- "$1" 2>/dev/null && pwd -P); }
relpath() { realpath -m --relative-to="$1" -- "$2"; } # FROM TO, both physical
under() { case "$1" in "$2" | "$2"/*) return 0 ;; esac; return 1; } # PATH DIR: PATH is DIR or inside it
gitlink_of() { # DIR: the physical git dir DIR/.git (a file) points at, or nothing
  local c
  [ -f "$1/.git" ] && [ ! -L "$1/.git" ] || return 1
  c="$(head -n 1 -- "$1/.git")"
  case "$c" in "gitdir: "*) ;; *) return 1 ;; esac
  realdir "$(abspath "${c#gitdir: }" "$1")"
}
gitdir_of() { git -C "$1" rev-parse --absolute-git-dir 2>/dev/null; } # DIR: the git dir git uses there
moddir_of() { realdir "$(abspath "$(git rev-parse --git-path "modules/$1")" "$U")"; } # NAME
# entries ROOT: one line per linked worktree entry ROOT/worktrees/ID: ADMIN<TAB>PATH<TAB>live|missing, where PATH is
# the folder its gitdir file names. An entry without a readable gitdir file is skipped (git prunes it).
entries() {
  local a g
  for a in "$1"/worktrees/*/; do
    a="${a%/}"
    [ -d "$a" ] && [ -f "$a/gitdir" ] || continue
    g="$(cat -- "$a/gitdir")"
    if [ -e "$g" ] || [ -L "$g" ]; then printf '%s\t%s\tlive\n' "$a" "${g%/.git}"
    else printf '%s\t%s\tmissing\n' "$a" "${g%/.git}"; fi
  done
}
cwd_holders() { # the processes whose cwd is in a folder that moves, or in a worktree of a full clone that moves
  local d c name i a wp
  local -a dirs=() labels=()
  for name in "${moves[@]}"; do
    dirs+=("$U/${head_path[$name]}") labels+=("")
    [ -n "${full[$name]:-}" ] && [ -f "$W/$name.live" ] || continue
    while IFS=$'\t' read -r a wp; do
      if ! under "$wp" "$U/${head_path[$name]}"; then dirs+=("$wp") labels+=(", in $name's worktree $wp"); fi
    done <"$W/$name.live"
  done
  for d in /proc/[0-9]*; do
    c="$(readlink -- "$d/cwd" 2>/dev/null)" || continue
    for i in "${!dirs[@]}"; do
      if under "$c" "${dirs[$i]}"; then
        echo "${d#/proc/} ($(cat -- "$d/comm" 2>/dev/null || echo '?'), cwd $c${labels[$i]})"
        break
      fi
    done
  done
}
unread_yggs() { # the running processes named ygg whose cwd cannot be read: nothing says where their runs are
  local d comm stat
  for d in /proc/[0-9]*; do
    comm=""
    { read -r comm <"$d/comm"; } 2>/dev/null || continue
    [ "$comm" = ygg ] || continue
    ! readlink -- "$d/cwd" >/dev/null 2>&1 || continue
    stat="$(cat -- "$d/stat" 2>/dev/null)" || continue # it ended since
    stat="${stat##*) }"
    case "${stat%% *}" in Z | X | x) continue ;; esac
    echo "${d#/proc/} (ygg, cwd unreadable)"
  done
}
refuse_unread_yggs() {
  local held
  held="$(unread_yggs)"
  [ -z "$held" ] || refuse "these ygg processes run, whose cwd cannot be read, so they may work in a folder that moves; wait for their end or stop them (--force-cwd skips this check):
$(printf '%s\n' "$held" | indent)"
}
is_full_at() { [ -d "$1/.git" ] && [ ! -L "$1/.git" ]; } # DIR: the leaf at DIR is a full clone (its .git a folder)
# stray_files NAME DIR: the temp files (FILE.ygg-regroup) a run stopped between a write and its rename may have left
# next to the files it rewrites, for NAME's leaf at DIR: an absorbed leaf's .git file and the gitdir files of its
# module dir's worktree entries; a full clone's admin gitdir files and the .git file of each worktree they name. Only
# a regular file with that exact name, next to a file of that name.
stray_files() {
  local name="$1" x="$2" o="$U/${head_path[$1]}" n="$U/${ref_path[$1]}" a g wp md f
  local -a cand=()
  if is_full_at "$x"; then
    for a in "$x"/.git/worktrees/*/; do
      a="${a%/}"
      [ -f "$a/gitdir" ] || continue
      cand+=("$a/gitdir.ygg-regroup")
      g="$(cat -- "$a/gitdir")" wp="${g%/.git}"
      if under "$wp" "$n"; then wp="$x${wp#"$n"}"; elif under "$wp" "$o"; then wp="$x${wp#"$o"}"; fi
      if [ -f "$wp/.git" ]; then cand+=("$wp/.git.ygg-regroup"); fi
    done
  else
    if [ -f "$x/.git" ]; then cand+=("$x/.git.ygg-regroup"); fi
    if md="$(moddir_of "$name")"; then
      for a in "$md"/worktrees/*/; do
        if [ -f "${a%/}/gitdir" ]; then cand+=("${a%/}/gitdir.ygg-regroup"); fi
      done
    fi
  fi
  for f in "${cand[@]}"; do
    if [ -f "$f" ] && [ ! -L "$f" ]; then printf '%s\n' "$f"; fi
  done
  return 0
}
# recipe NAME [AT]: the commands that bring NAME's leaf back to its old path with links for it there. When the leaf is
# at its new path, a mv first, an rm of each stray temp file (stray_files), and an rmdir of each folder above the new path that is then empty. With AT=new the
# leaf is taken to be at its new path even though something is at the old one (the operator moves that aside first).
# An absorbed leaf gets its .git file, core.worktree and the admin entries of its nested worktrees; a full clone gets
# the .git files of its worktrees that name its git dir at the new path, and the admin entries of its nested ones.
# The commands are one block, `( set -e` ... `)`, indented with four spaces: pasted into bash or zsh, the block stops
# at its first failure (a failed mv -T leaves the files after it alone), and the next block still runs.
recipe() {
  local name="$1" o="$U/${head_path[$1]}" n="$U/${ref_path[$1]}" md a g p cur=""
  local id wp rest now dest
  if [ "${2:-}" = new ] || { [ ! -e "$o" ] && [ -d "$n" ]; }; then cur="$n"; fi
  echo "    ( set -e"
  if [ -n "$cur" ]; then printf '    mv -T -- %q %q\n' "$n" "$o"; fi
  while IFS= read -r p; do
    if [ -n "$cur" ] && under "$p" "$n"; then p="$o${p#"$n"}"; fi
    printf '    rm -f -- %q\n' "$p"
  done < <(stray_files "$name" "${cur:-$o}")
  if is_full_at "${cur:-$o}"; then
    for a in "${cur:-$o}"/.git/worktrees/*/; do
      a="${a%/}" id="${a##*/}"
      g="$(cat -- "$a/gitdir" 2>/dev/null)" || continue
      wp="${g%/.git}" rest=""
      if under "$wp" "$n"; then rest="${wp#"$n"}"; elif under "$wp" "$o"; then rest="${wp#"$o"}"; fi
      if [ -n "$rest" ]; then
        now="${cur:-$o}$rest" dest="$o$rest"
        if [ "$g" != "$dest/.git" ]; then printf "    printf '%%s\\\\n' %q > %q\\n" "$dest/.git" "$o/.git/worktrees/$id/gitdir"; fi
      else now="$wp" dest="$wp"; fi
      if [ -f "$now/.git" ] && [ "$(head -n 1 -- "$now/.git")" = "gitdir: $n/.git/worktrees/$id" ]; then
        printf "    printf '%%s\\\\n' %q > %q\\n" "gitdir: $o/.git/worktrees/$id" "$dest/.git"
      fi
    done
  else
    md="$(moddir_of "$name")"
    printf "    printf '%%s\\\\n' %q > %q\\n" "gitdir: $(relpath "$o" "$md")" "$o/.git"
    printf '    git config -f %q core.worktree %q\n' "$md/config" "$(relpath "$md" "$o")"
    for a in "$md"/worktrees/*/; do
      a="${a%/}"
      g="$(cat -- "$a/gitdir" 2>/dev/null)" || continue
      if under "$g" "$n"; then printf "    printf '%%s\\\\n' %q > %q\\n" "$o${g#"$n"}" "$a/gitdir"; fi
    done
  fi
  p="$(dirname -- "$n")"
  while [ "$p" != "$U" ] && [ -d "$p" ]; do
    printf '    rmdir --ignore-fail-on-non-empty -- %q\n' "$p"
    p="$(dirname -- "$p")"
  done
  echo "    )"
}
# links_at_old NAME: the leaf at its old path has no link left that names the new path. An absorbed leaf: its .git
# file and core.worktree name the old path, and no nested admin entry names the new one. A full clone: no admin
# entry names a path in the new folder, and no worktree's .git file names the git dir at the new path. (Other
# mismatches are not a stopped rollback; the preflight refuses them with its own reason.)
links_at_old() {
  local name="$1" o="$U/${head_path[$1]}" n="$U/${ref_path[$1]}" md cw a g wp
  if is_full_at "$o"; then
    for a in "$o"/.git/worktrees/*/; do
      a="${a%/}"
      g="$(cat -- "$a/gitdir" 2>/dev/null)" || continue
      if under "$g" "$n"; then return 1; fi
      wp="${g%/.git}"
      if [ -f "$wp/.git" ] && [ "$(head -n 1 -- "$wp/.git")" = "gitdir: $n/.git/worktrees/${a##*/}" ]; then return 1; fi
    done
    return 0
  fi
  md="$(moddir_of "$name")" || return 1
  [ "$(gitlink_of "$o" || true)" = "$md" ] || return 1
  cw="$(git config -f "$md/config" --get core.worktree)" || return 1
  [ "$(realdir "$(abspath "$cw" "$md")")" = "$o" ] || return 1
  for a in "$md"/worktrees/*/; do
    g="$(cat -- "${a%/}/gitdir" 2>/dev/null)" || continue
    if under "$g" "$n"; then return 1; fi
  done
}

# A run that was killed may have left leaves at their new paths: say so for all of them at once, with the commands.
half=""
for name in "${moves[@]}"; do
  o="$U/${head_path[$name]}" n="$U/${ref_path[$name]}"
  case "$name" in */*) continue ;; esac
  if [ ! -e "$o" ] && [ ! -L "$o" ] && [ -d "$n" ] && { is_full_at "$n" || { [ -f "$n/.git" ] && moddir_of "$name" >/dev/null; }; }; then
    half+="$name: ${head_path[$name]} is missing and ${ref_path[$name]} already holds the leaf"$'\n'"$(recipe "$name")"$'\n'
  elif [ -d "$o" ] && [ ! -L "$o" ] && { is_full_at "$o" || { [ -f "$o/.git" ] && moddir_of "$name" >/dev/null; }; } && ! links_at_old "$name"; then
    half+="$name: ${head_path[$name]} holds the leaf, but its links name another path (a rollback that was killed?)"$'\n'"$(recipe "$name")"$'\n'
  fi
done
[ -z "$half" ] || refuse "a run or its rollback was stopped half way. These commands bring each leaf back to its old path; then run this script again:
$half"

stamp="$(date +%Y%m%d-%H%M%S)"
declare -A moddir=() gitfile_orig=() cw_orig=() full=()
all_paths=()
for name in "${!head_path[@]}"; do all_paths+=("${head_path[$name]}"); done
for name in "${ref_names[@]}"; do all_paths+=("${ref_path[$name]}"); done
for name in "${moves[@]}"; do
  old="${head_path[$name]}" new="${ref_path[$name]}"
  o="$U/$old" n="$U/$new"
  case "$name" in */*) refuse "$name: a submodule name with a / is not handled" ;; esac
  is_gitlink "$head_sha" "$old" || refuse "$name: $old is not a gitlink in HEAD"
  is_gitlink "$ref_sha" "$new" || refuse "$name: $new is not a gitlink in $REF"
  if [ ! -d "$o" ] || [ -L "$o" ]; then refuse "$name: the old folder $old is missing or is a link"; fi
  if is_full_at "$o"; then
    # A full clone: its git dir is $old/.git and moves with it.
    md="$(realdir "$o/.git")" || refuse "$name: $old/.git cannot be read"
    [ "$(gitdir_of "$o")" = "$md" ] || refuse "$name: git does not use $old/.git as the git dir of $old"
    [ "$(git -C "$o" rev-parse --is-bare-repository 2>/dev/null)" = false ] || refuse "$name: $old/.git is a bare repository"
    [ "$(git -C "$o" rev-parse --show-toplevel 2>/dev/null)" = "$o" ] || refuse "$name: git does not see $old as the top of the leaf"
    if git config -f "$md/config" --get core.worktree >/dev/null; then refuse "$name: $md/config sets core.worktree; this script does not handle that"; fi
    if [ -f "$md/config.worktree" ] && git config -f "$md/config.worktree" --get core.worktree >/dev/null; then
      refuse "$name: $md/config.worktree sets core.worktree; this script does not handle that"
    fi
    mdp="$(abspath "$(git rev-parse --git-path "modules/$name")" "$U")"
    if [ -e "$mdp" ] || [ -L "$mdp" ]; then
      refuse "$name: $old is a full clone (its .git is a folder), but the umbrella also has a module dir for it ($mdp); move one of the two aside first"
    fi
    [ ! -e "$md/modules" ] || refuse "$name: the leaf has submodules of its own ($md/modules); this script does not handle that"
    full["$name"]=1
  elif [ ! -f "$o/.git" ] || [ -L "$o/.git" ]; then
    refuse "$name: $old/.git is missing or a link, so $old is not a populated leaf (a full clone has a .git folder, an absorbed submodule a .git file)"
  fi
  [ -z "${full[$name]:-}" ] || content=""
  [ -n "${full[$name]:-}" ] || content="$(cat -- "$o/.git")"
  if [ -z "${full[$name]:-}" ]; then
  case "$content" in "gitdir: "*) ;; *) refuse "$name: $old/.git does not hold one gitdir line" ;; esac
  [ "$(wc -l <"$o/.git")" -le 1 ] || refuse "$name: $old/.git does not hold one gitdir line"
  target="$(gitlink_of "$o")" || refuse "$name: the gitdir in $old/.git does not exist"
  mdp="$(abspath "$(git rev-parse --git-path "modules/$name")" "$U")"
  md="$(realdir "$mdp")" || refuse "$name: the umbrella has no module dir for it ($mdp)"
  [ "$target" = "$md" ] || refuse "$name: $old/.git points at $target, not at the umbrella's module dir $md"
  cw="$(git config -f "$md/config" --get core.worktree)" || refuse "$name: $md/config has no core.worktree"
  [ "$(realdir "$(abspath "$cw" "$md")")" = "$o" ] || refuse "$name: core.worktree in $md/config ($cw) is not $old"
  if [ -f "$md/config.worktree" ] && git config -f "$md/config.worktree" --get core.worktree >/dev/null; then
    refuse "$name: $md/config.worktree sets core.worktree; this script does not handle that"
  fi
  [ ! -e "$md/modules" ] || refuse "$name: the leaf has submodules of its own ($md/modules); this script does not handle that"
  [ "$(git -C "$o" rev-parse --show-toplevel 2>/dev/null)" = "$o" ] || refuse "$name: git does not see $old as the top of the leaf"
  fi
  if [ -e "$n" ] || [ -L "$n" ]; then
    [ -d "$n" ] && [ ! -L "$n" ] && [ -z "$(find "$n" -mindepth 1 -maxdepth 1 -print -quit)" ] ||
      refuse "$name: the new path $new exists and is not an empty folder"
  fi
  p="$(dirname -- "$n")"
  while [ ! -e "$p" ] && [ ! -L "$p" ]; do p="$(dirname -- "$p")"; done
  [ -d "$p" ] && [ "$(realdir "$p")" = "$p" ] || refuse "$name: on the way to $new, ${p#"$U"/} is a link or not a folder"
  [ "$(stat -c %d -- "$o")" = "$(stat -c %d -- "$p")" ] || refuse "$name: $old and $new are on different file systems"
  if under "$n" "$o" || under "$o" "$n"; then refuse "$name: $old -> $new moves the leaf into itself"; fi
  for q in "${all_paths[@]}"; do
    if [ "$q" = "$old" ] || [ "$q" = "$new" ]; then continue; fi
    if under "$U/$q" "$n" || under "$n" "$U/$q" || under "$U/$q" "$o" || under "$o" "$U/$q"; then
      refuse "$name: $old -> $new overlaps the leaf path $q"
    fi
  done
  if [ -n "${full[$name]:-}" ]; then cw=""; fi
  moddir["$name"]="$md" gitfile_orig["$name"]="$content" cw_orig["$name"]="$cw"
done

# The worktree entries of the umbrella and of every leaf: no path named twice, absolute gitdir files, and each live
# worktree's .git file points back at its own entry. Without this, a stale entry whose path is now another worktree
# could be taken for it.
if [ "${#moves[@]}" -gt 0 ]; then
  roots=("$(realdir "$(abspath "$(git rev-parse --git-common-dir)" "$U")")")
  for name in "${!head_path[@]}"; do
    if md="$(moddir_of "$name")"; then roots+=("$md"); fi
    if is_full_at "$U/${head_path[$name]}" && md="$(realdir "$U/${head_path[$name]}/.git")"; then roots+=("$md"); fi
  done
  declare -A seen=() names=()
  problems=""
  stale_dir="${roots[0]}/regroup-stale-$stamp" # the umbrella's git dir, outside every worktrees/
  stale_label() { if [ "$1" = "${roots[0]}" ]; then echo umbrella; else echo "${1##*/}"; fi; } # ROOT
  : >"$W/entries"
  for root in "${roots[@]}"; do
    while IFS=$'\t' read -r a wp state; do
      printf '%s\t%s\t%s\t%s\n' "$root" "$a" "$wp" "$state" >>"$W/entries"
      names["$a"]="$wp"
    done < <(entries "$root")
  done
  while IFS=$'\t' read -r root a wp state; do
    case "$wp" in /*) ;; *)
      problems+="the entry $a names a relative path ($wp); relative worktree links are not handled"$'\n'
      continue ;;
    esac
    if [ "$state" = live ]; then
      link="$(gitlink_of "$wp" || true)"
      if [ "$link" = "$a" ]; then :
      elif [ -n "$link" ] && [ "${names[$link]:-}" = "$wp" ]; then
        bk="$stale_dir/$(stale_label "$root")-${a##*/}"
        problems+="$wp is a worktree of the entry $link; the stale entry is $a, which names the same path. git worktree prune keeps it, because the path exists. These commands move it, whole, out of the worktrees folder into a backup (if a worktree you moved still points at this entry, run git worktree repair <its new path> instead):"$'\n'"$(printf '    ( set -e\n    mkdir -p -- %q\n    mv -- %q %q\n    )' "$stale_dir" "$a" "$bk")"$'\n'
      else
        problems+="$wp/.git points at ${link:-no git dir}, not back at its entry $a; check both by hand"$'\n'
      fi
    elif [ -n "${seen[$wp]:-}" ]; then
      problems+="two entries name the missing folder $wp: ${seen[$wp]} and $a; git worktree prune removes the entries of missing folders"$'\n'
    fi
    seen["$wp"]="$a"
  done <"$W/entries"
  if [ -n "$problems" ]; then
    refuse "the worktree entries are not consistent; fix them first:
$problems"
  fi
  for name in "${moves[@]}"; do
    o="$U/${head_path[$name]}" md="${moddir[$name]}"
    : >"$W/$name.nested"
    : >"$W/$name.live"
    while IFS=$'\t' read -r root a wp state; do
      if [ "$root" = "$md" ] && [ "$state" = live ]; then
        printf '%s\t%s\n' "$a" "$wp" >>"$W/$name.live"
        cp -p -- "$wp/.git" "$W/$name.wt.${a##*/}"
      fi
      under "$wp" "$o" || continue
      [ "$state" = live ] || continue
      [ "$root" = "$md" ] || refuse "$name: a worktree of another repo ($root) lives in its folder: $wp. Move it out of ${head_path[$name]} first, for example with this command, where DEST is a folder outside ${head_path[$name]}:
$(printf '    git --git-dir=%q worktree move %q DEST' "$root" "$wp")"
      c="$(head -n 1 -- "$wp/.git")"
      case "${c#gitdir: }" in /*) ;; *) refuse "$name: the nested worktree $wp has a relative gitdir in its .git file; it would break when it moves" ;; esac
      printf '%s\t%s\n' "$a" "$wp" >>"$W/$name.nested"
    done <"$W/entries"
    find "$o" -mindepth 1 -path "$o/.git" -prune -o -name .git -prune -print >"$W/$name.found" 2>"$W/$name.find.err" || true
    [ ! -s "$W/$name.find.err" ] || refuse "$name: cannot read all of ${head_path[$name]}:
$(indent <"$W/$name.find.err")"
    while IFS= read -r f; do
      d="$(dirname -- "$f")"
      if ! awk -F'\t' -v p="$d" '$2 == p { found = 1 } END { exit !found }' "$W/$name.nested"; then
        refuse "$name: $f is not the .git file of a worktree of $name ($(gitlink_of "$d" || echo 'a folder, a link or not a gitdir file')); move it out of ${head_path[$name]} first"
      fi
    done <"$W/$name.found"
  done
fi

if [ "$force_cwd" = 0 ] && [ "${#moves[@]}" -gt 0 ]; then
  held="$(cwd_holders)"
  [ -z "$held" ] || refuse "these processes have their cwd in a folder that moves, or in a worktree of a full clone that moves (its git dir moves); stop them or cd them away (--force-cwd skips this check):
$(printf '%s\n' "$held" | indent)"
  refuse_unread_yggs
fi

# --- 2. The plan ---------------------------------------------------------------------------------------------------
say "umbrella $U at ${head_sha:0:12}; $REF is ${ref_sha:0:12}"
for x in "${notes[@]}"; do echo "$x"; done
# repair_note NAME ADMIN PATH: a worktree entry of a full clone whose folder PATH is missing (prunable, or locked and
# moved by hand). Its entry moves with the clone; a worktree moved by hand still names the old entry, so it works
# before the run and not after. The lines say what to run after the run.
repair_note() {
  local name="$1" a="$2" wp="$3" n="$U/${ref_path[$1]}" id lock=""
  id="${a##*/}"
  if [ -e "$a/locked" ]; then lock=" (locked)"; fi
  echo "NEEDS REPAIR after the run: $name: its worktree entry $id$lock names the missing folder $wp. After the run the entry is $n/.git/worktrees/$id, and a worktree moved by hand still names the old one. If you moved it, this command, with PATH its folder, links it again:"
  printf '    git -C %q worktree repair PATH\n' "$n"
  echo "If it is gone, these commands move the entry, whole, out of the worktrees folder into a backup:"
  printf '    ( set -e\n    mkdir -p -- %q\n    mv -- %q %q\n    )\n' "$n/.git/regroup-stale-$stamp" "$n/.git/worktrees/$id" "$n/.git/regroup-stale-$stamp/$id"
}
strays=()
for name in "${moves[@]}"; do
  while IFS= read -r f; do strays+=("$f"); done < <(stray_files "$name" "$U/${head_path[$name]}")
done
if [ "${#moves[@]}" -eq 0 ]; then
  say "nothing to move"
else
  for name in "${moves[@]}"; do echo "$name: ${head_path[$name]} -> ${ref_path[$name]}"; done
  for name in "${moves[@]}"; do
    [ -n "${full[$name]:-}" ] || continue
    while IFS=$'\t' read -r _ a wp _; do repair_note "$name" "$a" "$wp"; done < <(awk -F'\t' -v r="${moddir[$name]}" '$1 == r && $4 == "missing"' "$W/entries")
  done
  for f in "${strays[@]}"; do echo "NOTE a stray temp file from a stopped run: $f; the run removes it"; done
fi
if [ "$dry" = 1 ]; then
  if [ "$head_sha" = "$ref_sha" ]; then say "dry run: HEAD is $REF already"; else say "dry run: then a fast-forward to $REF"; fi
  say "dry run: nothing was changed"
  exit 0
fi

if [ "$force_cwd" = 0 ] && [ "${#moves[@]}" -gt 0 ]; then
  held="$(cwd_holders)"
  [ -z "$held" ] || refuse "these processes now have their cwd in a folder that moves, or in a worktree of a full clone that moves (--force-cwd skips this check):
$(printf '%s\n' "$held" | indent)"
  refuse_unread_yggs
fi
for f in "${strays[@]}"; do
  if [ -f "$f" ] && [ ! -L "$f" ]; then rm -f -- "$f" && say "removed the stray temp file $f"; fi
done

# --- The state before, for the verification --------------------------------------------------------------------------
leafstate() { # DIR: the branch, HEAD and porcelain status of a leaf
  git -C "$1" symbolic-ref -q HEAD || echo "(detached)"
  git -C "$1" rev-parse HEAD
  git -C "$1" status --porcelain
}
for name in "${moves[@]}"; do
  leafstate "$U/${head_path[$name]}" >"$W/$name.state"
  awk -F'\t' -v r="${moddir[$name]}" '$1 == r' "$W/entries" >"$W/$name.entries"
done
git status --porcelain >"$W/super.status"
git diff --ignore-submodules=all >"$W/super.diff"

# --- 3. The moves --------------------------------------------------------------------------------------------------
declare -A made=() moved=() emptied=() left=()
place() { # FILE: FILE.ygg-regroup renamed over FILE
  if [ "${YGG_REGROUP_TEST_KILL_IN_WRITE:-}" = "$1" ]; then kill -s KILL "$$"; fi
  mv -f -- "$1.ygg-regroup" "$1"
}
write_file() { # FILE CONTENT: FILE holds CONTENT and a newline, written beside it and renamed over it
  printf '%s\n' "$2" >"$1.ygg-regroup" && place "$1"
}
# new_admin NAME ADMIN: where the worktree entry ADMIN is once the leaf is at its new path (a full clone's moves with
# it; an absorbed leaf's stays in the module dir).
new_admin() {
  if [ -n "${full[$1]:-}" ]; then printf '%s' "$U/${ref_path[$1]}/.git${2#"$U/${head_path[$1]}/.git"}"; else printf '%s' "$2"; fi
}
point_new() { # NAME: the leaf is at its new path
  local name="$1" o="$U/${head_path[$1]}" n="$U/${ref_path[$1]}" md="${moddir[$1]}" a wp a2 wp2
  if [ -n "${full[$name]:-}" ]; then
    while IFS=$'\t' read -r a wp; do
      a2="$(new_admin "$name" "$a")" wp2="$wp"
      if under "$wp" "$o"; then wp2="$n${wp#"$o"}"; write_file "$a2/gitdir" "$wp2/.git" || return 1; fi
      write_file "$wp2/.git" "gitdir: $a2" || return 1
    done <"$W/$name.live"
    return 0
  fi
  write_file "$n/.git" "gitdir: $(relpath "$n" "$md")" || return 1
  git config -f "$md/config" core.worktree "$(relpath "$md" "$n")" || return 1
  while IFS=$'\t' read -r a wp; do
    write_file "$a/gitdir" "$n${wp#"$o"}/.git" || return 1
  done <"$W/$name.nested"
}
point_old() { # NAME: the leaf is at its old path again, with its original files
  local name="$1" o="$U/${head_path[$1]}" md="${moddir[$1]}" a wp rc=0
  if [ -n "${full[$name]:-}" ]; then
    while IFS=$'\t' read -r a wp; do
      if under "$wp" "$o"; then write_file "$a/gitdir" "$wp/.git" || rc=1; fi
      { cp -p -- "$W/$name.wt.${a##*/}" "$wp/.git.ygg-regroup" && place "$wp/.git"; } || rc=1
    done <"$W/$name.live"
    return "$rc"
  fi
  write_file "$o/.git" "${gitfile_orig[$name]}" || rc=1
  git config -f "$md/config" core.worktree "${cw_orig[$name]}" || rc=1
  while IFS=$'\t' read -r a wp; do
    write_file "$a/gitdir" "$wp/.git" || rc=1
  done <"$W/$name.nested"
  return "$rc"
}
move_leaf() { # NAME: step 3 for one leaf; returns 1 at the first step that fails
  local name="$1" o="$U/${head_path[$1]}" n="$U/${ref_path[$1]}" p
  local -a mk=()
  p="$(dirname -- "$n")"
  while [ ! -e "$p" ]; do mk=("$p" "${mk[@]}"); p="$(dirname -- "$p")"; done
  if [ "${#mk[@]}" -gt 0 ]; then
    made["$name"]="$(printf '%s\n' "${mk[@]}")"
    mkdir -p -- "${mk[-1]}" || return 1
  fi
  if [ -d "$n" ]; then rmdir -- "$n" || return 1; emptied["$name"]=1; fi
  mv -T -- "$o" "$n" || return 1
  moved["$name"]=1
  [ -d "$n" ] && [ ! -e "$o" ] || { echo "     mv did not move $o to $n" >&2; return 1; }
  point_new "$name" || return 1
  [ "$(git -C "$n" rev-parse --show-toplevel 2>/dev/null)" = "$n" ] || { echo "     git does not see $n as the leaf" >&2; return 1; }
}
at_old() { # NAME: the leaf and its worktrees resolve at the old path, and nothing is left at the new one
  local name="$1" o="$U/${head_path[$1]}" n="$U/${ref_path[$1]}" md="${moddir[$1]}" a wp
  [ "$(git -C "$o" rev-parse --show-toplevel 2>/dev/null)" = "$o" ] && [ "$(gitdir_of "$o")" = "$md" ] || return 1
  if [ -n "${emptied[$name]:-}" ]; then [ -z "$(find "$n" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ] || return 1
  else [ ! -e "$n" ] || return 1; fi
  while IFS=$'\t' read -r a wp; do
    [ "$(cat -- "$a/gitdir" 2>/dev/null)" = "$wp/.git" ] && [ "$(gitdir_of "$wp")" = "$a" ] || return 1
  done <"$W/$name.live"
}
at_new() { # NAME: the leaf and its worktrees resolve at the new path
  local name="$1" o="$U/${head_path[$1]}" n="$U/${ref_path[$1]}" a wp a2
  [ "$(git -C "$n" rev-parse --show-toplevel 2>/dev/null)" = "$n" ] && [ "$(gitdir_of "$n")" = "$(new_admin "$name" "${moddir[$name]}")" ] || return 1
  while IFS=$'\t' read -r a wp; do
    a2="$(new_admin "$name" "$a")"
    if under "$wp" "$o"; then wp="$n${wp#"$o"}"; fi
    [ "$(gitdir_of "$wp")" = "$a2" ] || return 1
  done <"$W/$name.live"
}
rollback() { # every leaf touched, in reverse order: back to its old path, or left consistent at the new one
  set +e
  local i name o n d bad=0
  for ((i = ${#moves[@]} - 1; i >= 0; i--)); do
    name="${moves[$i]}"
    o="$U/${head_path[$name]}" n="$U/${ref_path[$name]}"
    if [ -n "${moved[$name]:-}" ]; then
      if [ -e "$o" ] || [ -L "$o" ]; then
        point_new "$name" # something is at the old path again: never write into it; keep the leaf whole where it is
        left["$name"]=1
        continue
      fi
      if [ -d "$n" ]; then mv -T -- "$n" "$o"; fi
      if [ -n "${YGG_REGROUP_TEST_KILL_IN_ROLLBACK:-}" ]; then kill -s KILL "$$"; fi
      point_old "$name"
    fi
    if [ -n "${emptied[$name]:-}" ] && [ ! -e "$n" ]; then mkdir -p -- "$n"; fi
    if [ -n "${made[$name]:-}" ]; then
      while IFS= read -r d; do rmdir -- "$d" 2>/dev/null; done < <(printf '%s\n' "${made[$name]}" | sort -r)
    fi
  done
  for name in "${moves[@]}"; do
    [ -n "${moved[$name]:-}" ] || continue
    if [ -n "${left[$name]:-}" ]; then
      if at_new "$name"; then
        echo "ygg-regroup: $name was left at ${ref_path[$name]}, whole, because ${head_path[$name]} appeared again. Move ${head_path[$name]} aside, then these commands move the leaf back:" >&2
        recipe "$name" new >&2
      else
        echo "ygg-regroup: $name: ${head_path[$name]} appeared again and the leaf does not resolve at ${ref_path[$name]}; check it by hand" >&2
      fi
      bad=1
    elif ! at_old "$name"; then
      echo "ygg-regroup: $name does not resolve at ${head_path[$name]} after the rollback; check it by hand" >&2
      bad=1
    fi
  done
  if [ "$bad" = 0 ]; then
    echo "ygg-regroup: rolled back: every leaf is at its old path again; the umbrella is at ${head_sha:0:12}" >&2
  else
    echo "ygg-regroup: ROLLBACK INCOMPLETE: see above; the umbrella is at ${head_sha:0:12}" >&2
  fi
}
test_hook() { # COUNT NAME: the test hook after COUNT moves, the last of NAME, or after the fast-forward (see the header)
  [ "${YGG_REGROUP_TEST_KILL_AFTER:-}" = "$1" ] || return 0
  if [ -n "${YGG_REGROUP_TEST_REMAKE_OLD:-}" ] && [ -n "$2" ]; then mkdir -p -- "$U/${head_path[$2]}" && echo junk >"$U/${head_path[$2]}/junk"; fi
  if [ -n "${YGG_REGROUP_TEST_PAUSE:-}" ]; then sleep "$YGG_REGROUP_TEST_PAUSE"; fi
  if [ -n "${YGG_REGROUP_TEST_ECHO:-}" ]; then echo "     (test) a line after step $1"; fi
  if [ -n "${YGG_REGROUP_TEST_SIGNAL:-}" ]; then kill -s "$YGG_REGROUP_TEST_SIGNAL" "$$"; fi
}

interrupted=0
trap 'interrupted=1' INT TERM HUP
phase=moving
count=0
for name in "${moves[@]}"; do
  say "moving $name: ${head_path[$name]} -> ${ref_path[$name]}"
  if ! move_leaf "$name"; then echo "ygg-regroup: moving $name failed" >&2; exit 1; fi
  count=$((count + 1))
  test_hook "$count" "$name"
  if [ "$interrupted" = 1 ]; then echo "ygg-regroup: interrupted" >&2; exit 1; fi
done

# --- 4. The fast-forward -------------------------------------------------------------------------------------------
hooks="$(git rev-parse --git-path hooks)"
hooks="$(abspath "$(git config --get core.hooksPath || printf '%s' "$hooks")" "$U")"
[ ! -x "$hooks/post-merge" ] || echo "NOTE the umbrella's post-merge hook ($hooks/post-merge) is not run"
merge_ok=1
if [ "${YGG_REGROUP_TEST_FAIL:-}" = merge ]; then
  echo "     (test) the fast-forward fails" >&2; merge_ok=0
elif [ "$head_sha" = "$ref_sha" ]; then
  phase=merged
else
  say "fast-forwarding to $REF"
  out="$(git "${QUIET[@]}" -c submodule.recurse=false -c core.hooksPath=/dev/null merge --ff-only --no-autostash --quiet "$ref_sha" 2>&1)" || merge_ok=0
  # From here on HEAD is REF, so the leaves belong at their new paths: no stop may move them back, not even a write
  # that fails just below.
  if [ "$merge_ok" = 1 ] && [ "$(git rev-parse HEAD)" = "$ref_sha" ]; then phase=merged; fi
  test_hook merge ""
  [ -z "$out" ] || printf '%s\n' "$out" | indent
fi
if [ "$merge_ok" = 0 ]; then
  if [ "$(git rev-parse HEAD)" != "$head_sha" ]; then
    phase=merged
    echo "ygg-regroup: the fast-forward failed, but HEAD moved anyway, so the leaves stay where they are: check the umbrella by hand" >&2
  else
    echo "ygg-regroup: the fast-forward failed" >&2
  fi
  exit 1
fi
phase=merged
trap - INT TERM HUP

# --- 5. Verification -----------------------------------------------------------------------------------------------
bad=0
ok() { echo "ok   $*"; }
no() { echo "FAIL $*"; bad=1; }
prunable_in() { # LEAF PATH: worktree list in LEAF calls PATH prunable
  git -C "$1" worktree list --porcelain 2>/dev/null |
    awk -v p="worktree $2" 'BEGIN { RS = ""; FS = "\n" } $1 == p && $0 ~ /(^|\n)prunable/ { f = 1 } END { exit !f }'
}
for name in "${moves[@]}"; do
  old="${head_path[$name]}" new="${ref_path[$name]}" o="$U/${head_path[$name]}" n="$U/${ref_path[$name]}"
  if [ ! -e "$o" ] && [ ! -L "$o" ]; then ok "$name: $old is gone"; else no "$name: $old is still there"; fi
  leafstate "$n" >"$W/$name.after" 2>&1 || true
  if [ "$(head -n 2 "$W/$name.after")" = "$(head -n 2 "$W/$name.state")" ]; then
    ok "$name: branch and HEAD unchanged ($(head -n 1 "$W/$name.state"))"
  else no "$name: branch or HEAD changed"; diff "$W/$name.state" "$W/$name.after" | indent || true; fi
  if [ "$(tail -n +3 "$W/$name.after")" = "$(tail -n +3 "$W/$name.state")" ]; then
    ok "$name: git status --porcelain lists the same $(tail -n +3 "$W/$name.state" | wc -l) entries"
  else no "$name: git status --porcelain differs"; diff <(tail -n +3 "$W/$name.state") <(tail -n +3 "$W/$name.after") | indent || true; fi
  t="$(git -C "$n" rev-parse --show-toplevel 2>&1 || true)"
  gdn="$(new_admin "$name" "${moddir[$name]}")"
  if [ "$t" = "$n" ] && [ "$(gitdir_of "$n")" = "$gdn" ]; then ok "$name: the top of the leaf is $new, its git dir $gdn"
  else no "$name: the top of the leaf is '$t', not $n, or its git dir is not $gdn"; fi
  st="$(git submodule status -- "$new" 2>/dev/null || true)"
  if [ "$(git ls-files -s -- "$new" | cut -c1-6)" = 160000 ] && { [ "${st:0:1}" = " " ] || [ "${st:0:1}" = "+" ]; }; then
    ok "$name: the umbrella has it at $new, initialised"
  else no "$name: git submodule status does not see an initialised leaf at $new"; fi
  wt_bad=0 live=0 total=0
  while IFS=$'\t' read -r _ a wp state; do
    total=$((total + 1))
    a="$(new_admin "$name" "$a")"
    if [ ! -d "$a" ]; then no "$name: the worktree entry $a is gone"; wt_bad=1; continue; fi
    [ "$state" = live ] || continue
    live=$((live + 1))
    if under "$wp" "$o"; then wp="$n${wp#"$o"}"; fi
    if [ "$(gitdir_of "$wp")" != "$a" ] || [ "$(git -C "$wp" rev-parse --show-toplevel 2>/dev/null)" != "$wp" ]; then
      no "$name: the worktree $wp does not resolve to its entry $a"; wt_bad=1
    elif [ "$(cat -- "$a/gitdir")" != "$wp/.git" ]; then
      no "$name: the entry $a does not name $wp"; wt_bad=1
    elif prunable_in "$n" "$wp"; then
      no "$name: worktree list calls $wp prunable"; wt_bad=1
    fi
  done <"$W/$name.entries"
  [ "$wt_bad" = 1 ] || ok "$name: its $total recorded worktree entries are there, the $live live ones resolve to themselves (entries added or removed during the run are not checked)"
done
if [ "$(git rev-parse HEAD)" = "$ref_sha" ]; then ok "the umbrella is at $REF (${ref_sha:0:12})"; else no "the umbrella is not at $REF"; fi
git status --porcelain >"$W/super.after"
leafbad=""
for name in "${!head_path[@]}" "${ref_names[@]}"; do
  for p in "${head_path[$name]:-}" "${ref_path[$name]:-}"; do
    [ -n "$p" ] || continue
    if grep -E -q -x -- "(\?\?|.D|D.) $(printf '%s' "$p" | sed 's/[][\.*^$+?(){}|]/\\&/g')/?" "$W/super.after"; then leafbad+=" $p"; fi
  done
done
if [ -z "$leafbad" ]; then ok "the umbrella's status shows no leaf folder deleted or untracked"
else no "the umbrella's status shows leaf folders deleted or untracked:$leafbad"; fi
if git diff --ignore-submodules=all | cmp -s - "$W/super.diff"; then ok "the umbrella's local changes to tracked files are kept"
else no "the umbrella's local changes to tracked files differ"; fi
lost=""
while IFS= read -r line; do
  case "$line" in '?? '*) p="${line#?? }"; p="${p%/}"; [ -e "$U/$p" ] || [ -L "$U/$p" ] || lost+=" $p" ;; esac
done <"$W/super.status"
if [ -z "$lost" ]; then ok "the umbrella's untracked entries are still there"; else no "untracked entries are gone:$lost"; fi

repairs=0
for name in "${moves[@]}"; do
  [ -n "${full[$name]:-}" ] || continue
  while IFS=$'\t' read -r _ a wp _; do
    repair_note "$name" "$(new_admin "$name" "$a")" "$wp"
    repairs=$((repairs + 1))
  done < <(awk -F'\t' '$4 == "missing"' "$W/$name.entries")
done
if [ "$bad" = 0 ] && [ "$repairs" -gt 0 ]; then
  say "moved ${#moves[@]} leaves; HEAD ${head_sha:0:12} -> ${ref_sha:0:12}; verification passed, but $repairs worktree entries need repair after the run (see the NEEDS REPAIR lines)"
elif [ "$bad" = 0 ]; then
  say "moved ${#moves[@]} leaves; HEAD ${head_sha:0:12} -> ${ref_sha:0:12}; verification passed"
else
  say "moved ${#moves[@]} leaves; HEAD ${head_sha:0:12} -> $(git rev-parse --short=12 HEAD); verification FAILED (see the FAIL lines)"
  exit 1
fi
