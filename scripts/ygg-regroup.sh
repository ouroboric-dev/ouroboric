#!/usr/bin/env bash
# Move the leaves of a lived-in umbrella to the paths a newer commit gives them, then fast-forward the umbrella to
# that commit. A one-time migration for a superproject whose submodules moved upstream with `git mv` (names kept),
# such as yggdrasil's move of its nine leaves into engine/, libraries/ and realms/.
#   ygg-regroup.sh [--dry-run] [--force-cwd] UMBRELLA [REF]
# REF defaults to origin/main. A plain `git pull && git submodule update --init` is unsafe on a lived-in umbrella: the
# old folders stay behind with the work in them, the module git dirs are pointed at fresh detached checkouts, and the
# worktrees nested in a leaf break. This script does what `git mv` does for each moved submodule, without the index:
#   1. Preflight, before any change. It refuses (exit 2) and says why unless: UMBRELLA is the top of a git repo whose
#      HEAD has a .gitmodules, with no merge, rebase, cherry-pick, revert or bisect in progress; REF exists (when REF
#      is REMOTE/BRANCH it runs `git fetch --no-recurse-submodules REMOTE` first, also with --dry-run; that changes only
#      remote-tracking refs); HEAD is an ancestor of REF; nothing is staged; no tracked file that REF changes has a
#      local change, and `git read-tree -n -m -u HEAD REF` agrees (untracked files and other changed files, such as
#      go.work.sum, are allowed and kept). For each submodule name whose path in REF's .gitmodules differs from HEAD's:
#      both paths are gitlinks; the old folder is a populated submodule whose .git file and core.worktree point at the
#      umbrella's module dir (`git rev-parse --git-path modules/NAME`), with no nested submodules and no core.worktree
#      in config.worktree; the new path does not exist or is an empty folder, on the same file system, with no link
#      on the way and no other leaf's path above or below it; no worktree of another repo lives in the old folder; and
#      no process has its cwd in the old folder (read from /proc/*/cwd; unreadable entries are skipped; the PIDs are
#      named). --force-cwd skips that last check only.
#   2. The plan: one line per leaf, `NAME: OLD -> NEW`, or "nothing to move". --dry-run stops here (exit 0).
#   3. For each leaf: mkdir -p the parent, mv the folder (everything in it moves: untracked files, the .git file,
#      nested worktrees), write its .git file with the relative gitdir for its new depth, set core.worktree in the
#      module dir's config to the relative path of the new folder, then `git -C NEW worktree repair` and
#      `git -C NEW worktree repair PATH` for each of its linked worktrees that moved with it. Worktrees outside the
#      folder need nothing; they are verified. If any step fails, or the fast-forward fails, or the script is
#      interrupted before the fast-forward, every leaf moved so far is moved back the same way, with its original
#      .git file and core.worktree, and the folders the script made are removed when empty (exit 1).
#   4. `git merge --ff-only REF` in the umbrella, with submodule.recurse off and hooks off (a post-merge hook is not
#      run; a NOTE says so), then `git submodule sync`. A URL that sync changes is printed with its old value. It
#      never runs `git submodule update`: each leaf keeps its branch and checkout.
#   5. Verification, one ok or FAIL line each. For each moved leaf: the old folder is gone; its branch and HEAD are
#      unchanged; `git status --porcelain` lists the same entries; `rev-parse --show-toplevel` is the new path; the
#      umbrella's index has a gitlink there and `git submodule status` sees it initialised; each linked worktree of
#      the module is listed at its path (moved with the leaf, or unchanged), resolves to itself, and none is
#      prunable that was not before. For the umbrella: HEAD is REF; its status shows no leaf folder deleted or
#      untracked; its unstaged diff of tracked files is unchanged (go.work.sum's local change is kept); every
#      untracked entry it had is still there.
# A second run on a regrouped umbrella prints "nothing to move", fast-forwards if REF moved on, and verifies.
# Exit: 0 done, 1 a step or a verification failed, 2 refused (nothing was changed). For tests only:
# YGG_REGROUP_TEST_FAIL=merge makes the fast-forward fail after the moves.
set -euo pipefail
# A GIT_DIR or GIT_WORK_TREE from the caller would point every git command below somewhere else.
# shellcheck disable=SC2046 # one variable name per word
unset $(git rev-parse --local-env-vars)
export LC_ALL=C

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
  git fetch --quiet --no-recurse-submodules "$remote" 2>&1 | indent || refuse "git fetch $remote failed"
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
wt_records() { # GIT_ARGS...: one line per linked worktree (the main one is skipped): PATH<TAB>1 when prunable, else 0
  git "$@" worktree list --porcelain |
    awk 'BEGIN { RS = ""; FS = "\n" } NR > 1 { p = substr($1, 10); print p "\t" ($0 ~ /(^|\n)prunable/ ? 1 : 0) }'
}
under() { case "$1" in "$2" | "$2"/*) return 0 ;; esac; return 1; } # PATH DIR: PATH is DIR or inside it

declare -A moddir=() gitfile_orig=() cw_orig=()
all_paths=()
for name in "${!head_path[@]}"; do all_paths+=("${head_path[$name]}"); done
for name in "${ref_names[@]}"; do all_paths+=("${ref_path[$name]}"); done
for name in "${moves[@]}"; do
  old="${head_path[$name]}" new="${ref_path[$name]}"
  o="$U/$old" n="$U/$new"
  is_gitlink "$head_sha" "$old" || refuse "$name: $old is not a gitlink in HEAD"
  is_gitlink "$ref_sha" "$new" || refuse "$name: $new is not a gitlink in $REF"
  if [ ! -d "$o" ] || [ -L "$o" ]; then
    if [ -f "$n/.git" ]; then refuse "$name: the old folder $old is missing and $new already holds a leaf; was it moved by hand, or did a run stop half way? Fix it by hand"; fi
    refuse "$name: the old folder $old is missing or is a link"
  fi
  [ -f "$o/.git" ] && [ ! -L "$o/.git" ] ||
    refuse "$name: $old/.git is not a file, so $old is not a populated submodule whose git dir is in the umbrella (git submodule absorbgitdirs moves it there)"
  content="$(cat -- "$o/.git")"
  case "$content" in "gitdir: "*) ;; *) refuse "$name: $old/.git does not hold one gitdir line" ;; esac
  [ "$(wc -l <"$o/.git")" -le 1 ] || refuse "$name: $old/.git does not hold one gitdir line"
  target="$(realdir "$(abspath "${content#gitdir: }" "$o")")" || refuse "$name: the gitdir in $old/.git does not exist"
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
    [ "$q" = "$old" ] || [ "$q" = "$new" ] && continue
    if under "$U/$q" "$n" || under "$n" "$U/$q" || under "$U/$q" "$o" || under "$o" "$U/$q"; then
      refuse "$name: $old -> $new overlaps the leaf path $q"
    fi
  done
  moddir["$name"]="$md" gitfile_orig["$name"]="$content" cw_orig["$name"]="$cw"
done

# No worktree of another repo (the umbrella, another leaf) may live in a folder that moves.
if [ "${#moves[@]}" -gt 0 ]; then
  others=("--git-dir=$GD")
  for name in "${!head_path[@]}"; do
    if [ -n "${moddir[$name]:-}" ]; then continue; fi
    md="$(abspath "$(git rev-parse --git-path "modules/$name")" "$U")"
    if [ -d "$md" ]; then others+=("--git-dir=$md"); fi
  done
  for g in "${others[@]}"; do
    while IFS=$'\t' read -r wp _; do
      for name in "${moves[@]}"; do
        if under "$wp" "$U/${head_path[$name]}"; then refuse "a worktree of ${g#--git-dir=} lives in $name's folder: $wp"; fi
      done
    done < <(wt_records "$g" 2>/dev/null || true)
  done
fi

if [ "$force_cwd" = 0 ] && [ "${#moves[@]}" -gt 0 ]; then
  held=()
  for d in /proc/[0-9]*; do
    c="$(readlink -- "$d/cwd" 2>/dev/null)" || continue
    for name in "${moves[@]}"; do
      if under "$c" "$U/${head_path[$name]}"; then
        held+=("${d#/proc/} ($(cat -- "$d/comm" 2>/dev/null || echo '?'), cwd $c)")
        break
      fi
    done
  done
  if [ "${#held[@]}" -gt 0 ]; then
    refuse "these processes have their cwd in a folder that moves; stop them or cd them away (--force-cwd skips this check):
$(printf '%s\n' "${held[@]}" | indent)"
  fi
fi

# --- 2. The plan ---------------------------------------------------------------------------------------------------
say "umbrella $U at ${head_sha:0:12}; $REF is ${ref_sha:0:12}"
for x in "${notes[@]}"; do echo "$x"; done
if [ "${#moves[@]}" -eq 0 ]; then
  say "nothing to move"
else
  for name in "${moves[@]}"; do echo "$name: ${head_path[$name]} -> ${ref_path[$name]}"; done
fi
if [ "$dry" = 1 ]; then
  if [ "$head_sha" = "$ref_sha" ]; then say "dry run: HEAD is $REF already"; else say "dry run: then a fast-forward to $REF"; fi
  say "dry run: nothing was changed"
  exit 0
fi

# --- The state before, for the verification --------------------------------------------------------------------------
W="$(mktemp -d)"
trap 'rm -rf -- "$W"' EXIT
leafstate() { # DIR: the branch, HEAD and porcelain status of a leaf
  git -C "$1" symbolic-ref -q HEAD || echo "(detached)"
  git -C "$1" rev-parse HEAD
  git -C "$1" status --porcelain
}
for name in "${moves[@]}"; do
  o="$U/${head_path[$name]}"
  leafstate "$o" >"$W/$name.state"
  wt_records -C "$o" >"$W/$name.wt"
done
git status --porcelain >"$W/super.status"
git diff --ignore-submodules=all >"$W/super.diff"
urls() { # the submodule URLs in the umbrella's config, and the remote URLs of each leaf where it is now
  local name p
  git config --get-regexp '^submodule\..*\.url$' || true
  for name in "${ref_names[@]}"; do
    p="$U/${ref_path[$name]}"
    if [ ! -e "$p/.git" ] && [ -n "${head_path[$name]:-}" ]; then p="$U/${head_path[$name]}"; fi
    if [ -e "$p/.git" ]; then git -C "$p" config --get-regexp '^remote\..*\.url$' | sed "s|^|$name: |" || true; fi
  done
}
urls >"$W/urls.before"

# --- 3. The moves --------------------------------------------------------------------------------------------------
declare -A made=() moved=() emptied=()
interrupted=0
trap 'interrupted=1' INT TERM HUP
write_gitfile() { # DIR CONTENT: DIR/.git holds CONTENT, written beside it and renamed over it
  printf '%s\n' "$2" >"$1/.git.ygg-regroup" && mv -f -- "$1/.git.ygg-regroup" "$1/.git"
}
# repair NAME LEAF: `git -C LEAF worktree repair PATH...` with the path, as it is now, of each linked worktree of NAME
# that existed before: those nested in the leaf moved with it. A bare `worktree repair` is never run: git 2.34 takes a
# submodule's module dir for its main worktree, so it would take the leaf for a linked worktree and write a stray
# `gitdir` file into the module dir. With paths, repair still checks every linked worktree's .git file first.
repair() {
  local name="$1" leaf="$2" o="$U/${head_path[$1]}" wp pr out
  local -a paths=()
  while IFS=$'\t' read -r wp pr; do
    [ "$pr" = 0 ] || continue
    if under "$wp" "$o" && [ "$wp" != "$o" ]; then wp="$leaf/${wp#"$o"/}"; fi
    paths+=("$wp")
  done <"$W/$name.wt"
  [ "${#paths[@]}" -gt 0 ] || return 0
  out="$(git -C "$leaf" worktree repair -- "${paths[@]}" 2>&1)" || { printf '%s\n' "$out" | indent; return 1; }
  [ -z "$out" ] || printf '%s\n' "$out" | indent
}
move_leaf() { # NAME: steps 3 for one leaf; returns 1 at the first step that fails
  local name="$1" o="$U/${head_path[$1]}" n="$U/${ref_path[$1]}" md="${moddir[$1]}" p
  local -a mk=()
  p="$(dirname -- "$n")"
  while [ ! -e "$p" ]; do mk=("$p" "${mk[@]}"); p="$(dirname -- "$p")"; done
  if [ "${#mk[@]}" -gt 0 ]; then
    made["$name"]="$(printf '%s\n' "${mk[@]}")"
    mkdir -p -- "${mk[-1]}" || return 1
  fi
  if [ -d "$n" ]; then rmdir -- "$n" || return 1; emptied["$name"]=1; fi
  mv -T -- "$o" "$n" || return 1
  [ -d "$n" ] && [ ! -e "$o" ] || { echo "     mv did not move $o to $n" >&2; return 1; }
  moved["$name"]=1
  write_gitfile "$n" "gitdir: $(relpath "$n" "$md")" || return 1
  git config -f "$md/config" core.worktree "$(relpath "$md" "$n")" || return 1
  [ "$(git -C "$n" rev-parse --show-toplevel 2>/dev/null)" = "$n" ] || { echo "     git does not see $n as the leaf" >&2; return 1; }
  repair "$name" "$n" || return 1
}
rollback() { # every leaf touched, in reverse order: back to its old path, .git file and core.worktree
  local i name o n md d ok=1
  [ "${#moves[@]}" -gt 0 ] || return 0
  echo "ygg-regroup: rolling back the moves" >&2
  for ((i = ${#moves[@]} - 1; i >= 0; i--)); do
    name="${moves[$i]}" o="$U/${head_path[${moves[$i]}]}" n="$U/${ref_path[${moves[$i]}]}" md="${moddir[${moves[$i]}]}"
    if [ -n "${moved[$name]:-}" ]; then
      if [ -d "$n" ] && [ ! -e "$o" ]; then mv -T -- "$n" "$o" || ok=0; fi
      write_gitfile "$o" "${gitfile_orig[$name]}" || ok=0
      git config -f "$md/config" core.worktree "${cw_orig[$name]}" || ok=0
      repair "$name" "$o" || ok=0
      [ "$(git -C "$o" rev-parse --show-toplevel 2>/dev/null)" = "$o" ] || ok=0
    fi
    if [ -n "${emptied[$name]:-}" ]; then mkdir -p -- "$n" || ok=0; fi
    if [ -n "${made[$name]:-}" ]; then
      while IFS= read -r d; do rmdir -- "$d" 2>/dev/null || true; done < <(printf '%s\n' "${made[$name]}" | sort -r)
    fi
  done
  if [ "$ok" = 1 ]; then
    echo "ygg-regroup: rolled back: every leaf is at its old path again; the umbrella is at ${head_sha:0:12}" >&2
  else
    echo "ygg-regroup: ROLLBACK INCOMPLETE: check each leaf by hand. Old and new paths:" >&2
    for name in "${moves[@]}"; do echo "     | $name: ${head_path[$name]} <- ${ref_path[$name]}" >&2; done
  fi
}
for name in "${moves[@]}"; do
  say "moving $name: ${head_path[$name]} -> ${ref_path[$name]}"
  if ! move_leaf "$name"; then echo "ygg-regroup: moving $name failed" >&2; rollback; exit 1; fi
  if [ "$interrupted" = 1 ]; then echo "ygg-regroup: interrupted" >&2; rollback; exit 1; fi
done

# --- 4. The fast-forward and sync --------------------------------------------------------------------------------------
hooks="$(git rev-parse --git-path hooks)"
hooks="$(abspath "$(git config --get core.hooksPath || printf '%s' "$hooks")" "$U")"
[ ! -x "$hooks/post-merge" ] || echo "NOTE the umbrella's post-merge hook ($hooks/post-merge) is not run"
merge_ok=1
if [ "${YGG_REGROUP_TEST_FAIL:-}" = merge ]; then
  echo "     (test) the fast-forward fails" >&2; merge_ok=0
elif [ "$head_sha" != "$ref_sha" ]; then
  say "fast-forwarding to $REF"
  out="$(git -c submodule.recurse=false -c core.hooksPath=/dev/null merge --ff-only --no-autostash --quiet "$ref_sha" 2>&1)" || merge_ok=0
  [ -z "$out" ] || printf '%s\n' "$out" | indent
fi
if [ "$merge_ok" = 0 ] || [ "$interrupted" = 1 ]; then
  echo "ygg-regroup: the fast-forward failed or was interrupted" >&2
  if [ "$(git rev-parse HEAD)" = "$head_sha" ]; then rollback
  else echo "ygg-regroup: HEAD moved, so the leaves stay where they are: check the umbrella by hand" >&2; fi
  exit 1
fi
trap - INT TERM HUP
out="$(git submodule sync --quiet 2>&1)" || { printf '%s\n' "$out" | indent; echo "ygg-regroup: git submodule sync failed" >&2; exit 1; }
urls >"$W/urls.after"
if ! cmp -s "$W/urls.before" "$W/urls.after"; then
  echo "NOTE git submodule sync changed these URLs (before -, after +):"
  diff "$W/urls.before" "$W/urls.after" | sed -n 's/^< /- /p; s/^> /+ /p' | indent || true
fi

# --- 5. Verification -----------------------------------------------------------------------------------------------
bad=0
ok() { echo "ok   $*"; }
no() { echo "FAIL $*"; bad=1; }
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
  if [ "$t" = "$n" ]; then ok "$name: the top of the leaf is $new"; else no "$name: the top of the leaf is '$t', not $n"; fi
  st="$(git submodule status -- "$new" 2>/dev/null || true)"
  if [ "$(git ls-files -s -- "$new" | cut -c1-6)" = 160000 ] && { [ "${st:0:1}" = " " ] || [ "${st:0:1}" = "+" ]; }; then
    ok "$name: the umbrella has it at $new, initialised"
  else no "$name: git submodule status does not see an initialised leaf at $new"; fi
  wt_records -C "$n" >"$W/$name.wt.after" 2>&1 || true
  wt_bad=0 count=0
  while IFS=$'\t' read -r wp pr; do
    count=$((count + 1))
    if under "$wp" "$o" && [ "$wp" != "$o" ]; then wp="$n/${wp#"$o"/}"; fi
    rec="$(awk -F'\t' -v p="$wp" '$1 == p' "$W/$name.wt.after")"
    if [ -z "$rec" ]; then no "$name: the worktree $wp is not in the list"; wt_bad=1; continue; fi
    if [ "${rec##*$'\t'}" = 1 ] && [ "$pr" = 0 ]; then no "$name: the worktree $wp became prunable"; wt_bad=1; continue; fi
    if [ "$pr" = 0 ] && [ "$(git -C "$wp" rev-parse --show-toplevel 2>/dev/null)" != "$wp" ]; then
      no "$name: the worktree $wp does not resolve to itself"; wt_bad=1
    fi
  done <"$W/$name.wt"
  if [ "$(wc -l <"$W/$name.wt.after")" != "$count" ]; then no "$name: the module lists $(wc -l <"$W/$name.wt.after") linked worktrees, not $count"; wt_bad=1; fi
  [ "$wt_bad" = 1 ] || ok "$name: its $count linked worktrees resolve, none newly prunable"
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

if [ "$bad" = 0 ]; then
  say "moved ${#moves[@]} leaves; HEAD ${head_sha:0:12} -> ${ref_sha:0:12}; verification passed"
else
  say "moved ${#moves[@]} leaves; HEAD ${head_sha:0:12} -> $(git rev-parse --short=12 HEAD); verification FAILED (see the FAIL lines)"
  exit 1
fi
