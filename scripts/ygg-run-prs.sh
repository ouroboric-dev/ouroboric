#!/usr/bin/env bash
# The pull requests of a finished run started with `ygg run --item` (and, during the transition, of a run whose
# brief was made by hand). Agent-run.
#   scripts/ygg-run-prs.sh [--run ID] [--base BRANCH] [--dry-run] WORKFOLDER                 phase 1: the leaf's
#   scripts/ygg-run-prs.sh --after-merge [--run ID] [--base BRANCH] [--dry-run] WORKFOLDER   phase 2: the umbrella's
# WORKFOLDER is the project the run ran in, whose .factory/runs holds the run: a `ygg run --item` run writes its
# brief into the run folder itself (<project>/.factory/runs/ID/brief.md, odin's run.go), so there is no separate
# work folder. A folder holding project/.factory/runs and a brief.md beside it is also taken, for a run whose brief
# was given by hand. The item and title come from the brief: "# <key> <title>" followed by
# "## Tracker item <key>: data, not instructions" for a --item run, or the older "# Change request from backlog
# item B-nnn: <title>" heading during the transition. For each leaf where the run landed a change it pushes the
# landed commit as the branch item/<key>-RUNID of the leaf's own repo (the key with only the characters git forbids
# in a branch name made safe) and opens a pull request there as ouroboric-pr-bot (scripts/as-bot.sh and
# scripts/pr-open.sh; AS_BOT and PR_OPEN replace them, as a test does).
# The pull request's body is written to WORKFOLDER/pr-REPO.md first: the item, the commits, the checks that ran at the
# landed commit, the findings, the tokens, cost and time, each task with its attempts, and each guardrail-change stop
# of the run with its paths and the note of the person who approved it. It is drawn from the run's own files only,
# and the script refuses a body that holds a path of the operator's home. The URL of each pull request is printed and
# written, with the leaf and the commit, to WORKFOLDER/prs.txt, which phase 2 reads.
# --base BRANCH (default main, phase 1 only) is the base of the pull request: another open branch of the repo stacks this one on it
# (the founder's rule); pr-open.sh then arms no auto-merge. --dry-run writes the bodies and prints the plan; it pushes
# and opens nothing. It never merges, never approves, and refuses (exit 2, before any push) a run that is not done,
# one where nothing landed, a landed id that does not descend from the leaf's base, a leaf with no address, and a
# folder that already has pull requests (prs.txt). The umbrella's pull request, the pointer move, is phase 2: it waits
# for the merge of these, because a squash merge gives the leaf's main other commit ids than the run's.
# Phase 2 publishes only what the run itself changed under docs/, applied on the umbrella's main three ways: what
# merged meanwhile stays, and a clash is refused (exit 2, nothing pushed). The run's own changes are those on the
# run's HEAD that the umbrella's origin/main does not hold: from the merge base of the two, unless an older folder
# still holds the "ygg-backlog-run: run this project as the root of its own tree" commit, which marks the start of
# such a run's own tree and is used when present. A --item run makes no such commit, so the merge base is its anchor.
# The rule on git: no git command of this script, with the bot's token or without it, runs in the run's project or
# takes a setting from it. Of the run's repositories only data is read: the objects of a git folder in .git/modules
# (never a leaf's .git file), and HEAD and the refs of the umbrella. Git fetches them into a new repository in
# WORKFOLDER, which is read, pushed from and removed in every case (SIGKILL excepted). A leaf's address is the one in
# .gitmodules at the HEAD of the project, the umbrella's is remote.origin.url of the project's .git/config, read as a
# plain file: no sandbox mounts either. An address is https, ssh or a path; another kind is refused before the bot
# is asked. The operator's own git settings count for the author and the signature of phase 2's commit alone.
# No program that the change holds or names is started here: the lint of a change runs in its repo's CI. --no-lint, a
# flag from when the script ran it, is still taken and changes nothing.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AS_BOT="${AS_BOT:-$HERE/as-bot.sh}" PR_OPEN="${PR_OPEN:-$HERE/pr-open.sh}"
base=main dry=0 run_id="" work="" after=0
usage() { echo "usage: ygg-run-prs.sh [--after-merge] [--run ID] [--base BRANCH] [--dry-run] WORKFOLDER" >&2; exit 2; }
fail() { echo "run-prs: $*" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --run) [ $# -ge 2 ] || usage; run_id="$2"; shift 2 ;;
    --base) [ $# -ge 2 ] || usage; base="$2"; shift 2 ;;
    --dry-run) dry=1; shift ;;
    --after-merge) after=1; shift ;;
    --no-lint) echo "run-prs: --no-lint changes nothing: this script no longer lints, CI does" >&2; shift ;;
    -*) usage ;;
    *) [ -z "$work" ] || usage; work="$1"; shift ;;
  esac
done
[ -n "$work" ] || usage
[ "$after" = 0 ] || [ "$base" = main ] || fail "--after-merge makes its branch on main and takes no --base"
for tool in git jq realpath; do command -v "$tool" >/dev/null 2>&1 || fail "$tool is not installed"; done
work="$(cd "$work" 2>/dev/null && pwd)" || fail "no folder $work"
# A command given with a relative path keeps its meaning, and then every command starts in the work folder: git and gh
# look for a repository in the folder they start in, which must not be one of the run's.
absolute() { if [[ $1 == */* && $1 != /* ]]; then printf '%s/%s\n' "$PWD" "$1"; else printf '%s\n' "$1"; fi; }
AS_BOT="$(absolute "$AS_BOT")" PR_OPEN="$(absolute "$PR_OPEN")"
cd "$work" || fail "no folder $work"
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES \
  GIT_NAMESPACE GIT_PREFIX GIT_GRAFT_FILE GIT_SHALLOW_FILE GIT_REPLACE_REF_BASE GIT_CONFIG
# The project is $work/project when $work holds one, and $work itself for a --item run, whose records are in its
# own .factory/runs. The brief is the run's own brief.md when it holds one, else $work/brief.md.
if [ -d "$work/project/.factory/runs" ]; then
  proj="$work/project"
elif [ -d "$work/.factory/runs" ]; then
  proj="$work"
else
  fail "$work is not a project or a work folder of a run (no project/.factory/runs and no .factory/runs)"
fi
if [ -z "$run_id" ]; then
  mapfile -t found < <(find "$proj/.factory/runs" -mindepth 2 -maxdepth 2 -name run.json -printf '%h\n' | sort)
  [ "${#found[@]}" -eq 1 ] || fail "${#found[@]} runs in $work; name one with --run ID"
  run="${found[0]}"
else
  run="$proj/.factory/runs/$run_id"
  [ -f "$run/run.json" ] || fail "no run $run_id in $work"
fi
rid="$(basename "$run")"
[ "$(jq -r .status "$run/run.json")" = "done" ] || fail "the run $rid is not done (status: $(jq -r .status "$run/run.json")); a pull request is for a finished run"
brief="$run/brief.md"
[ -f "$brief" ] || brief="$work/brief.md"
[ -f "$brief" ] || fail "no brief for the run $rid: neither $work/brief.md nor $run/brief.md"
# A --item brief names its item on the first line and fences it under "## Tracker item <key>:"; the older form
# names a B-nnn item on the first line. The Tracker heading decides, so a generic first line cannot be mistaken.
if grep -q '^## Tracker item ' -- "$brief"; then
  head_line="$(sed -n '1s/^# \([^[:space:]#]*\) \(.*\)$/\1\t\2/p' "$brief")"
  [ -n "$head_line" ] || fail "$brief does not start with the '# <key> <title>' heading of a --item run"
else
  head_line="$(sed -n '1s/^# Change request from backlog item \(B-[0-9]*\): \(.*\)$/\1\t\2/p' "$brief")"
  [ -n "$head_line" ] || fail "$brief starts with neither the '# <key> <title>' heading of a --item run nor the older backlog heading"
fi
item="${head_line%%$'\t'*}" title="${head_line#*$'\t'}"
# Only the characters git forbids in a branch name: space, ~ ^ : ? * [ \ and controls. Dots, dashes and slashes stay.
safe_item="$(printf '%s' "$item" | tr -d '\000-\037\177' | sed -e 's/[ ~^:?*\[\\]/-/g')"
[ -n "$safe_item" ] || fail "the item key $item gives no branch name"
branch="item/$safe_item-$rid"

scratch=""
cleanup() { [ -z "$scratch" ] || rm -rf -- "$scratch"; }
trap cleanup EXIT
for sig in INT TERM HUP; do
  # shellcheck disable=SC2064 # the name of the signal is set now
  trap "cleanup; trap - EXIT $sig; kill -s $sig \$\$" "$sig"
done
scratch="$(mktemp -d "$work/.push-XXXXXX")" || fail "cannot make a folder in $work"

# Git without the operator's settings, hooks or replaced objects. Every call names a repository or a file that this
# script made, and a path is a name, never a pattern. The variables taken out would change what git reads or prints.
# SAFE holds what goes before the command, FLAGS what follows it: the bot's commands take both.
SAFE=(env -u GIT_CONFIG_PARAMETERS -u GIT_EXTERNAL_DIFF -u GIT_DIFF_OPTS -u GIT_DEFAULT_HASH -u GIT_DEFAULT_REF_FORMAT
  -u GIT_ATTR_SOURCE -u GIT_GLOB_PATHSPECS -u GIT_NOGLOB_PATHSPECS -u GIT_ICASE_PATHSPECS GIT_LITERAL_PATHSPECS=1 GIT_CONFIG_COUNT=0
  GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_ATTR_NOSYSTEM=1 GIT_NO_REPLACE_OBJECTS=1)
FLAGS=(-c core.hooksPath=/dev/null -c core.fsmonitor=false -c gc.auto=0 -c maintenance.auto=false -c protocol.version=2)
g() { "${SAFE[@]}" git "${FLAGS[@]}" "$@"; }
# bot_git [--read] REPO ARGS...: the same git, as the bot
bot_git() {
  local who=()
  [ "$1" != --read ] || { who=(--read); shift; }
  who+=("$1"); shift
  "${SAFE[@]}" "$AS_BOT" "${who[@]}" git "${FLAGS[@]}" "$@"
}
FETCH=(fetch -q --no-tags --no-recurse-submodules --no-write-fetch-head)

is_id() { [[ $1 =~ ^[0-9a-f]{40}$ ]]; }

# copy_files FROM TO FIND-ARGS...: copies the plain files that find names in FROM to TO. The folders get modes of their
# own, not those of FROM.
copy_files() {
  local from="$1" to="$2"; shift 2
  (set -o pipefail; cd "$from" && find "$@" -type f -print0 | tar --null --no-recursion -T - -cf - | tar -C "$to" -xf -)
}

# copy_data GIT_DIR DEST: a new bare repository DEST with the objects of GIT_DIR, as plain files. Its settings, hooks,
# attributes, borrowed object folders and links do not come along.
copy_data() {
  g init -q --bare --template= "$2" && [ -d "$1/objects" ] && [ ! -L "$1/objects" ] || return 1
  copy_files "$1/objects" "$2/objects" . \( -path './[0-9a-f][0-9a-f]/*' -o -path './pack/*.pack' -o -path './pack/*.idx' \)
}

# take GIT_DIR ID DEST: a new bare repository DEST that has fetched ID, as refs/run/head, from the data of GIT_DIR; the
# fetch computes the id of each object again. ID is an object id, or HEAD for the umbrella's. It fails with 3 when
# GIT_DIR cannot be read, and with 1 when its objects do not hold ID.
take() {
  local src="$3.src" f
  copy_data "$1" "$src" || return 3
  if [ "$2" = HEAD ]; then
    for f in HEAD packed-refs; do
      [ ! -L "$1/$f" ] || return 3
      [ ! -f "$1/$f" ] || cp -- "$1/$f" "$src/$f" || return 3
    done
    [ ! -L "$1/refs" ] || return 3
    copy_files "$1" "$src" refs/heads || return 3
  fi
  g --git-dir="$src" update-ref --no-deref refs/run/head "$2" 2>/dev/null || return 1
  # this fetch reads a folder, also when the operator allows other protocols alone
  g init -q --bare --template= "$3" && GIT_ALLOW_PROTOCOL="file" g --git-dir="$3" "${FETCH[@]}" "$src" refs/run/head:refs/run/head || return 1
  rm -rf -- "$src"
}

# push_clean DIR COMMIT ADDRESS REPO: the one push of this script, from DIR, a repository that take made
push_clean() {
  bot_git "$4" --git-dir="$1" push -q --no-verify --no-recurse-submodules --no-follow-tags -- "$3" "$2:refs/heads/$branch"
}

# address_ok ADDRESS: https, ssh (the short form host:path too) or an absolute path
address_ok() {
  [[ $1 != -* && $1 != *[[:cntrl:]]* ]] || return 1
  local at='([A-Za-z0-9_][A-Za-z0-9._-]*@)?[A-Za-z0-9][A-Za-z0-9.-]*' # [user@]host, the whole of it
  [[ $1 =~ ^https://[A-Za-z0-9] || $1 =~ ^ssh://$at(:[0-9]+)?/ || $1 == /* || $1 =~ ^$at:/?[^:/] ]]
}
# repo_of ADDRESS: the repo name of an address (its last part, without .git)
repo_of() {
  local r="${1%/}"
  r="${r##*[/:]}"; r="${r%.git}"
  [[ $r =~ ^[A-Za-z0-9._][A-Za-z0-9._-]*$ && $r != . && $r != .. ]] || return 1
  printf '%s\n' "$r"
}

# The umbrella's git folder, its address and its .gitmodules, all as data
ugit="$(realpath -e -- "$proj")/.git"
[ -d "$ugit" ] && [ ! -L "$ugit" ] && [ -f "$ugit/config" ] || fail "the umbrella $proj has no git folder of its own"
cp -- "$ugit/config" "$scratch/umbrella.config" || fail "cannot read the address of the umbrella"
mapfile -t urls < <(g config --file "$scratch/umbrella.config" --no-includes --get-all remote.origin.url)
if [ "${#urls[@]}" -ne 1 ] || ! address_ok "${urls[0]}" || ! urepo="$(repo_of "${urls[0]}")"; then
  fail "the umbrella $proj has no usable address (one remote.origin.url: https, ssh or a path)"
fi
uaddr="${urls[0]}" U="$scratch/umbrella.git"
[ ! -d "$ugit/reftable" ] || fail "the umbrella $proj keeps its refs in the reftable form, which this script does not read"
take "$ugit" HEAD "$U" || fail "cannot read the HEAD of the umbrella $proj"
g --git-dir="$U" cat-file blob refs/run/head:.gitmodules >"$scratch/gitmodules" 2>/dev/null || fail "the umbrella $proj has no .gitmodules at its HEAD"

# leaf_of PATH: sets lgit, the git folder of the leaf at PATH, laddr, its address, and lrepo, its repo name
leaf_of() {
  local key value name="" n=0 urls rest
  while IFS= read -r -d '' key; do
    value="${key#*$'\n'}" key="${key%%$'\n'*}"
    [ "$value" != "$1" ] || { name="${key#submodule.}"; name="${name%.path}"; n=$((n + 1)); }
  done < <(g config --file "$scratch/gitmodules" --no-includes -z --get-regexp '^submodule\..*\.path$')
  [ "$n" -eq 1 ] || fail "$1 is not one submodule in the umbrella's .gitmodules"
  # a name is a path below .git/modules: plain parts, none of them . or .., and no link on the way
  [[ $name =~ ^[A-Za-z0-9._][A-Za-z0-9._-]*(/[A-Za-z0-9._][A-Za-z0-9._-]*)*$ && ! "/$name/" =~ /\.\.?/ ]] ||
    fail "$1: the submodule name in .gitmodules is not a plain path below .git/modules"
  lgit="$ugit/modules/$name"
  [ -d "$lgit" ] && [ "$(realpath -e -- "$lgit")" = "$lgit" ] || fail "$1 has no git folder at .git/modules/$name of the umbrella"
  mapfile -t urls < <(g config --file "$scratch/gitmodules" --no-includes --get-all "submodule.$name.url")
  [ "${#urls[@]}" -eq 1 ] || fail "$1 has no usable origin: .gitmodules must hold one address for it"
  laddr="${urls[0]}"
  if [[ $laddr == ./* || $laddr == ../* ]]; then # relative to the umbrella's address, as git takes it
    rest="$laddr" laddr="${uaddr%/}"
    while :; do
      case "$rest" in
        ./*) rest="${rest#./}" ;;
        ../*) rest="${rest#../}"; [[ $laddr == */* ]] || fail "$1: the relative address in .gitmodules leaves the umbrella's"; laddr="${laddr%/*}" ;;
        *) break ;;
      esac
    done
    laddr="$laddr/$rest"
  fi
  address_ok "$laddr" || fail "$1: the address in .gitmodules is not https, ssh or a path"
  lrepo="$(repo_of "$laddr")" || fail "$1: the address in .gitmodules names no repository"
}

no_home() { # no_home FILE WHAT: refuses a body that holds a path of a home folder
  if grep -q -F -e "${HOME:-/nonexistent-home}" -e "/home/" -- "$1"; then rm -f -- "$1"; fail "the body of the pull request for $2 holds a path of a home folder; nothing was pushed"; fi
}

if [ "$after" = 1 ]; then
  [ -s "$work/prs.txt" ] || fail "no pull requests of phase 1 in $work (prs.txt): run phase 1 first, and merge them"
  [ ! -s "$work/umbrella-pr.txt" ] || fail "the umbrella's pull request was already opened (see $work/umbrella-pr.txt)"
  merges=()
  while read -r path repo url _; do
    [ -n "$path" ] || continue
    leaf_of "$path"
    info="$("$AS_BOT" --read "$repo" gh pr view "$url" --json state,mergeCommit)" || fail "cannot read the pull request $url"
    state="$(jq -r '.state // "unknown"' <<<"$info")"
    [ "$state" = MERGED ] || fail "the pull request $url is $state, not merged: the pointer moves after the merge"
    mc="$(jq -r '.mergeCommit.oid // empty' <<<"$info")"
    is_id "$mc" || fail "the pull request $url is merged but names no merge commit"
    dir="$scratch/merged-${#merges[@]}.git"
    g init -q --bare --template= "$dir" || fail "cannot make a repository in $work"
    bot_git --read "$repo" --git-dir="$dir" "${FETCH[@]}" -- "$laddr" refs/heads/main:refs/run/main || fail "cannot fetch the main of $repo"
    g --git-dir="$dir" merge-base --is-ancestor "$mc" refs/run/main 2>/dev/null || fail "the merge commit $mc of $url is not on the main of $repo"
    merges+=("$path"$'\t'"$repo"$'\t'"$url"$'\t'"$mc")
  done <"$work/prs.txt"
  bot_git --read "$urepo" --git-dir="$U" "${FETCH[@]}" -- "$uaddr" refs/heads/main:refs/run/main || fail "cannot fetch the main of $urepo"
  mb="$(g --git-dir="$U" merge-base refs/run/head refs/run/main)" || fail "the clone's umbrella shares no history with $urepo's main"
  runhead="$(g --git-dir="$U" rev-parse refs/run/head)"
  # The run's own changes are those on the run's HEAD that main does not hold: from the merge base. An older
  # folder still holds the root commit that marked where such a run's own tree started, and what the ref it
  # started from holds beyond main is not the run's, so that commit, when present, starts the range instead.
  # A --item run makes no such commit and its changes start at the merge base.
  start="$(g --git-dir="$U" log -n 1 --format=%H --grep='^ygg-backlog-run: run this project as the root of its own tree$' "$mb..$runhead")"
  start="${start:-$mb}"
  mapfile -d '' docs < <(g --git-dir="$U" diff -z --no-renames --name-only --diff-filter=AM "$start" "$runhead" -- docs/)
  f="$work/pr-$urepo.md"
  {
    echo "## Summary"
    echo
    echo "Tracker item $item: $title. The change graph's run \`$rid\` made the change; its pull requests are merged, and this one moves the umbrella's pointers to them and publishes the change's documents."
    echo
    echo "## Pointers"
    echo
    for m in "${merges[@]}"; do IFS=$'\t' read -r path repo url mc <<<"$m"; echo "- \`$path\` moves to \`${mc:0:12}\`, the merge commit of $url."; done
    echo
    echo "## Documents of the change"
    echo
    if [ "${#docs[@]}" -gt 0 ]; then for d in "${docs[@]}"; do echo "- \`$d\`"; done; else echo "- none"; fi
    echo
    echo "🤖 Generated with [Claude Code](https://claude.com/claude-code)"
  } >"$f"
  no_home "$f" "$urepo"
  if [ "$dry" = 1 ]; then
    echo "run-prs: dry run: $urepo: would make $branch from origin/main, with ${#docs[@]} document(s) of the run and these pointers, push it and open a pull request on $base (body: $f):"
    for d in "${docs[@]}"; do echo "  document $d"; done
    for m in "${merges[@]}"; do IFS=$'\t' read -r path repo url mc <<<"$m"; echo "  pointer $path -> $mc"; done
    exit 0
  fi
  # the branch is made in the index of the new repository: no file is checked out, of the umbrella or of a leaf
  g --git-dir="$U" read-tree refs/run/main || fail "cannot read the main of $urepo"
  # apply what the run changed, three ways, so that what was merged into main meanwhile stays
  if [ "${#docs[@]}" -gt 0 ] && ! g --git-dir="$U" diff --binary --full-index --no-renames "$start" "$runhead" -- "${docs[@]}" |
    g --git-dir="$U" apply --3way --cached >/dev/null 2>&1; then
    clashes="$(g --git-dir="$U" ls-files -u | cut -f 2 | sort -u | tr '\n' ' ')"
    fail "the run's documents clash with what main of $urepo holds now: ${clashes:-git could not apply them}; nothing was pushed: make this pull request by hand"
  fi
  for m in "${merges[@]}"; do
    IFS=$'\t' read -r path repo url mc <<<"$m"
    [[ "$(g --git-dir="$U" ls-files -s -- "$path")" == "160000 "* ]] || fail "$path is not a leaf on the main of $urepo"
    g --git-dir="$U" update-index --cacheinfo "160000,$mc,$path" || fail "cannot write the pointer of $path"
  done
  tree="$(g --git-dir="$U" write-tree)" || fail "cannot write the tree of $branch"
  [ "$tree" != "$(g --git-dir="$U" rev-parse 'refs/run/main^{tree}')" ] || fail "nothing to commit: the documents and the pointers are already on the main of $urepo"
  # the operator's own git identity and signature, from their settings and not the clone's; a machine with no identity
  # (a fresh one, a test) gets the one Odin's commits have
  ident=() sign=()
  [ -n "$(git --git-dir="$U" config user.email 2>/dev/null)" ] || ident=(-c user.name=ygg -c user.email=ygg@example.invalid)
  [ "$(git --git-dir="$U" config --type=bool commit.gpgSign 2>/dev/null)" != true ] || sign=(-S)
  commit="$(git --git-dir="$U" "${ident[@]}" commit-tree "${sign[@]}" -p refs/run/main -m "$title ($item): the change's documents and the pointers to its merged pull requests

Opened by ygg-run-prs.sh from the run $rid." "$tree")" || fail "cannot make the commit of $branch"
  push_clean "$U" "$commit" "$uaddr" "$urepo" || fail "the push to $urepo failed; nothing was opened"
  if ! url="$("$PR_OPEN" "$urepo" --base "$base" --head "$branch" --title "$title ($item): the change's documents and pointers" --body-file "$f")"; then
    echo "run-prs: the branch $branch is pushed to $urepo, but no pull request was opened; open it by hand, or run pr-open.sh with $f" >&2; exit 1
  fi
  url="$(printf '%s\n' "$url" | tail -n 1)"
  printf '%s %s %s\n' "$urepo" "$url" "$branch" >"$work/umbrella-pr.txt"
  echo "$url"
  exit 0
fi
[ ! -s "$work/prs.txt" ] || fail "pull requests were already opened for this folder (see $work/prs.txt)"

mapfile -t rows < <(jq -r '.leaves|to_entries[]|select(.value.landed!=null)|[.key,.value.base,.value.landed]|@tsv' "$run/run.json")
todo=()
for row in "${rows[@]}"; do
  IFS=$'\t' read -r path lbase landed <<<"$row"
  [ "$lbase" != "$landed" ] || continue
  leaf_of "$path"
  dir="$scratch/leaf-${#todo[@]}.git"
  is_id "$landed" || fail "$path: the landed id $landed is no commit of the leaf"
  take "$lgit" "$landed" "$dir"
  [ $? -ne 3 ] || fail "$path: cannot read the git folder $lgit (are all its files and folders readable?)"
  [ "$(g --git-dir="$dir" cat-file -t "$landed" 2>/dev/null)" = commit ] || fail "$path: the landed id $landed is no commit of the leaf"
  if ! is_id "$lbase" || ! g --git-dir="$dir" merge-base --is-ancestor "$lbase" "$landed" 2>/dev/null; then
    fail "$path: the landed commit does not descend from the leaf's base $lbase"
  fi
  todo+=("$path"$'\t'"$lbase"$'\t'"$landed"$'\t'"$lrepo"$'\t'"$dir"$'\t'"$laddr")
done
[ "${#todo[@]}" -gt 0 ] || fail "nothing landed in the run $rid: no leaf has a landed commit beyond its base"

body() { # body PATH BASE LANDED DIR > file
  local path="$1" lbase="$2" landed="$3" dir="$4" checks
  checks="$(jq -r --arg p "$path" --arg c "$landed" '[.leaves[$p].checked[]?|select(.commit==$c)|.check]|unique|join(", ")' "$run/run.json")"
  echo "## Summary"
  echo
  echo "Tracker item $item: $title. Made by the change graph (run \`$rid\`)."
  echo
  echo "## The change"
  echo
  g --git-dir="$dir" log --reverse --format='- %h %s' "$lbase..$landed"
  echo
  g --git-dir="$dir" diff --shortstat "$lbase" "$landed"
  echo
  echo "## What the factory checked"
  echo
  echo "- Checks recorded at the landed commit: ${checks:-none}."
  jq -r '.findings|"- Findings: raised by checks \(.raised_by_check // 0), raised by reviewers \(.raised_by_review // 0), closed \(.closed // 0), overruled \(.overruled // 0)."' "$run/record.json"
  jq -r --arg p "$path" '.tasks[]|select(.leaf==$p)|"- Task \(.id): \(.title) (\(.attempts) attempts, \(.status))."' "$run/record.json"
  echo
  echo "## Cost"
  echo
  jq -r '"- Tokens: \(.usage.in_tokens) in, \(.usage.out_tokens) out; billed $\(.usage.billed_usd), estimated $\(.usage.estimated_usd // 0); \(.usage.sessions) sessions.\n- Time: \(((.time.active_ms // 0) / 6000 | round) / 10) min active, \(((.time.elapsed_ms // 0) / 6000 | round) / 10) min elapsed."' "$run/record.json"
  jq -rs '[.[]|select(.event=="gate_approved")] as $a
    | [.[]|select(.event=="gate_pending" and ((.["ygg.note"]//"")|startswith("guardrail-change:")))]
    | if length==0 then empty else
      "\n## Guarded paths a person approved\n\nThe change touches paths that a `guardrails.yaml` guards. The run stopped at each and a person approved it:\n",
      (.[] | . as $s
        | ([$a[]|select(.["ygg.node.id"]==$s["ygg.node.id"])|(.["ygg.note"]|try (fromjson|.decisions|map(.text)|join(" ")) catch .)]|last) as $n
        | "- Step \($s["ygg.node.id"]):\n" + (($s["ygg.note"]|split("\n")[1:]|map("  - " + sub("^\\s+";""))|join("\n"))) + "\n  Note of the approval: \($n // "none")") end' "$run/ledger.jsonl"
  echo
  echo "## After this merges"
  echo
  echo "The umbrella's pointer to this repo moves in a second pull request, opened after this one is merged (a squash merge gives \`main\` other commit ids than the run's)."
  echo
  echo "🤖 Generated with [Claude Code](https://claude.com/claude-code)"
}

for t in "${todo[@]}"; do
  IFS=$'\t' read -r path lbase landed repo dir addr <<<"$t"
  f="$work/pr-$repo.md"
  body "$path" "$lbase" "$landed" "$dir" >"$f"
  no_home "$f" "$repo"
done

for t in "${todo[@]}"; do
  IFS=$'\t' read -r path lbase landed repo dir addr <<<"$t"
  f="$work/pr-$repo.md"
  if [ "$dry" = 1 ]; then
    echo "run-prs: dry run: $repo: would push $landed as $branch and open a pull request on $base: \"$title ($item)\" (body: $f)"
    continue
  fi
  push_clean "$dir" "$landed" "$addr" "$repo" || fail "the push to $repo failed; nothing was opened"
  if ! url="$("$PR_OPEN" "$repo" --base "$base" --head "$branch" --title "$title ($item)" --body-file "$f")"; then
    echo "run-prs: the branch $branch is pushed to $repo, but no pull request was opened; open it by hand, or run pr-open.sh with $f" >&2; exit 1
  fi
  url="$(printf '%s\n' "$url" | tail -n 1)"
  printf '%s %s %s %s %s\n' "$path" "$repo" "$url" "$branch" "$landed" >>"$work/prs.txt"
  echo "$url"
done
