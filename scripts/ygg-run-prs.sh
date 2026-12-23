#!/usr/bin/env bash
# The pull requests of a finished run (backlog-run-flow BR-T03, BR-T04). Agent-run.
#   scripts/ygg-run-prs.sh [--run ID] [--base BRANCH] [--dry-run] WORKFOLDER                 phase 1: the leaf's
#   scripts/ygg-run-prs.sh --after-merge [--run ID] [--base BRANCH] [--dry-run] WORKFOLDER   phase 2: the umbrella's
# WORKFOLDER is the folder ygg-backlog-run.sh made (clone/, brief.md). For each leaf where the run landed a change it
# pushes the landed commit as the branch backlog/B-nnn-RUNID of the leaf's own repo and opens a pull request there
# as ouroboric-pr-bot (scripts/as-bot.sh and scripts/pr-open.sh; AS_BOT and PR_OPEN replace them, as a test does).
# The pull request's body is written to WORKFOLDER/pr-REPO.md first: the item, the commits, the checks that ran at the
# landed commit, the findings, the tokens, cost and time, each task with its attempts, and each guardrail-change stop
# of the run with its paths and the note of the person who approved it. It is drawn from the run's own files only,
# and the script refuses a body that holds a path of the operator's home. The URL of each pull request is printed and
# written, with the leaf and the commit, to WORKFOLDER/prs.txt, which phase 2 reads.
# --base BRANCH (default main) is the base of the pull request: another open branch of the repo stacks this one on it
# (the founder's rule); pr-open.sh then arms no auto-merge. --dry-run writes the bodies and prints the plan; it pushes
# and opens nothing. It never merges, never approves, and refuses (exit 2, before any push) a run that is not done,
# one where nothing landed, a landed id that does not descend from the leaf's base, a leaf with no origin, and a
# folder that already has pull requests (prs.txt). The umbrella's pull request, the pointer move, is phase 2: it waits
# for the merge of these, because a squash merge gives the leaf's main other commit ids than the run's.
# Phase 2 publishes only what the run itself changed under docs/ (after ygg-backlog-run.sh's commit, so not what the
# ref it started from holds beyond main), applied on the umbrella's main three ways: what merged meanwhile stays, and
# a clash is refused (exit 2, nothing pushed).
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AS_BOT="${AS_BOT:-$HERE/as-bot.sh}" PR_OPEN="${PR_OPEN:-$HERE/pr-open.sh}"
PRE_COMMIT="${PRE_COMMIT:-pre-commit}"
base=main dry=0 run_id="" work="" after=0 nolint=0
usage() { echo "usage: ygg-run-prs.sh [--after-merge] [--run ID] [--base BRANCH] [--dry-run] [--no-lint] WORKFOLDER" >&2; exit 2; }
fail() { echo "run-prs: $*" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --run) [ $# -ge 2 ] || usage; run_id="$2"; shift 2 ;;
    --base) [ $# -ge 2 ] || usage; base="$2"; shift 2 ;;
    --dry-run) dry=1; shift ;;
    --after-merge) after=1; shift ;;
    --no-lint) nolint=1; shift ;;
    -*) usage ;;
    *) [ -z "$work" ] || usage; work="$1"; shift ;;
  esac
done
[ -n "$work" ] || usage
for tool in git jq; do command -v "$tool" >/dev/null 2>&1 || fail "$tool is not installed"; done
work="$(cd "$work" 2>/dev/null && pwd)" || fail "no folder $work"
proj="$work/project"
[ -d "$proj/.factory/runs" ] && [ -f "$work/brief.md" ] || fail "$work is not a folder of ygg-backlog-run.sh (no project/.factory/runs and brief.md)"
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
head_line="$(sed -n '1s/^# Change request from backlog item \(B-[0-9]*\): \(.*\)$/\1\t\2/p' "$work/brief.md")"
[ -n "$head_line" ] || fail "$work/brief.md does not start with the heading of ygg-backlog-run.sh"
item="${head_line%%$'\t'*}" title="${head_line#*$'\t'}"
branch="backlog/$item-$rid"

# repo_of DIR: the repo name of the origin of DIR (the last part of its URL, without .git)
repo_of() {
  local url r
  url="$(git -C "$1" remote get-url origin 2>/dev/null)" || return 1
  r="$(basename "${url%/}")"; r="${r%.git}"
  [[ $r =~ ^[A-Za-z0-9._-]+$ ]] || return 1
  printf '%s\n' "$r"
}

no_home() { # no_home FILE WHAT: refuses a body that holds a path of a home folder
  if grep -q -F -e "${HOME:-/nonexistent-home}" -e "/home/" -- "$1"; then rm -f -- "$1"; fail "the body of the pull request for $2 holds a path of a home folder; nothing was pushed"; fi
}

# lint DIR REV BASE WHAT: runs pre-commit, as the repo's CI does, on the files that REV changes from BASE in DIR, in a
# copy of REV (the checkout is never touched). Nothing is pushed when it fails. A repo with no .pre-commit-config.yaml
# at REV has nothing to run; --no-lint skips it. PRE_COMMIT names the command (default pre-commit). The copy gets DIR's
# origin and pins: the tree's standards check reads them to know which repo it checks and what its children are.
lint() {
  [ "$nolint" = 1 ] && return 0
  git -C "$1" cat-file -e "$2:.pre-commit-config.yaml" 2>/dev/null || return 0
  command -v "$PRE_COMMIT" >/dev/null 2>&1 || fail "pre-commit is not installed, and CI runs it on this change: install it, or pass --no-lint; nothing was pushed"
  local tmp f url links files=()
  tmp="$(mktemp -d)" || fail "no temporary folder"
  git -C "$1" archive "$2" | tar -x -C "$tmp" || { rm -rf -- "$tmp"; fail "cannot copy $2 of $4"; }
  while IFS= read -r f; do [ -f "$tmp/$f" ] && files+=("$f"); done < <(git -C "$1" diff --name-only --diff-filter=d "$3" "$2")
  url="$(git -C "$1" remote get-url origin 2>/dev/null)"
  # an archive drops the submodules' pins, and an umbrella's standards check reads each one from the index
  links="$(git -C "$1" ls-tree -r "$2" | sed -n 's/^160000 commit \([0-9a-f]*\)\t/160000,\1,/p')"
  if [ "${#files[@]}" -gt 0 ]; then
    if ! (cd "$tmp" && git init -q && { [ -z "$url" ] || git remote add origin "$url"; } && git add -A &&
      while IFS= read -r f; do [ -z "$f" ] || git update-index --add --cacheinfo "$f" || exit 1; done <<<"$links" &&
      "$PRE_COMMIT" run --files "${files[@]}") >"$tmp.log" 2>&1; then
      tail -n 40 "$tmp.log" >&2; rm -rf -- "$tmp" "$tmp.log"
      fail "pre-commit fails on the change for $4; nothing was pushed (fix it, or pass --no-lint)"
    fi
  fi
  rm -rf -- "$tmp" "$tmp.log"
}

if [ "$after" = 1 ]; then
  [ -s "$work/prs.txt" ] || fail "no pull requests of phase 1 in $work (prs.txt): run phase 1 first, and merge them"
  [ ! -s "$work/umbrella-pr.txt" ] || fail "the umbrella's pull request was already opened (see $work/umbrella-pr.txt)"
  urepo="$(repo_of "$proj")" || fail "the umbrella $proj has no usable origin remote"
  merges=()
  while read -r path repo url _; do
    [ -n "$path" ] || continue
    info="$("$AS_BOT" --read "$repo" gh pr view "$url" --json state,mergeCommit)" || fail "cannot read the pull request $url"
    state="$(jq -r '.state // "unknown"' <<<"$info")"
    [ "$state" = MERGED ] || fail "the pull request $url is $state, not merged: the pointer moves after the merge"
    mc="$(jq -r '.mergeCommit.oid // empty' <<<"$info")"
    [ -n "$mc" ] || fail "the pull request $url is merged but names no merge commit"
    "$AS_BOT" --read "$repo" git -C "$proj/$path" fetch -q origin main || fail "cannot fetch the main of $repo"
    git -C "$proj/$path" merge-base --is-ancestor "$mc" refs/remotes/origin/main 2>/dev/null || fail "the merge commit $mc of $url is not on the main of $repo"
    merges+=("$path"$'\t'"$repo"$'\t'"$url"$'\t'"$mc")
  done <"$work/prs.txt"
  "$AS_BOT" --read "$urepo" git -C "$proj" fetch -q origin main || fail "cannot fetch the main of $urepo"
  mb="$(git -C "$proj" merge-base HEAD refs/remotes/origin/main)" || fail "the clone's umbrella shares no history with $urepo's main"
  runhead="$(git -C "$proj" rev-parse HEAD)"
  # the run's own changes start after ygg-backlog-run.sh's commit: what the ref it started from holds beyond main is
  # not the run's. A project made another way has no such commit, and its changes start at the merge base.
  start="$(git -C "$proj" log -n 1 --format=%H --grep='^ygg-backlog-run: run this project as the root of its own tree$' "$mb..$runhead")"
  start="${start:-$mb}"
  mapfile -d '' docs < <(git -C "$proj" diff -z --no-renames --name-only --diff-filter=AM "$start" "$runhead" -- docs/)
  f="$work/pr-$urepo.md"
  {
    echo "## Summary"
    echo
    echo "Backlog item $item: $title. The change graph's run \`$rid\` made the change; its pull requests are merged, and this one moves the umbrella's pointers to them and publishes the change's documents."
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
  prev="$(git -C "$proj" symbolic-ref -q --short HEAD)" || prev="$runhead"
  git -C "$proj" checkout -q -b "$branch" refs/remotes/origin/main || fail "cannot make the branch $branch in the clone's umbrella"
  # apply what the run changed, three ways, so that what was merged into main meanwhile stays
  if [ "${#docs[@]}" -gt 0 ] && ! git -C "$proj" diff --binary --no-renames "$start" "$runhead" -- "${docs[@]}" |
    git -C "$proj" apply --3way --index 2>/dev/null; then
    clashes="$(git -C "$proj" diff --name-only --diff-filter=U | tr '\n' ' ')"
    git -C "$proj" reset -q --hard && git -C "$proj" checkout -q "$prev" && git -C "$proj" branch -q -D "$branch"
    fail "the run's documents clash with what main of $urepo holds now: ${clashes:-git could not apply them}; nothing was pushed: make this pull request by hand"
  fi
  for m in "${merges[@]}"; do
    IFS=$'\t' read -r path repo url mc <<<"$m"
    git -C "$proj/$path" checkout -q --detach "$mc" || fail "cannot check out $mc in $path"
    git -C "$proj" add -- "$path" || fail "cannot stage the pointer of $path"
  done
  # the operator's own git identity; a machine with none (a fresh one, a test) gets the one Odin's commits have
  ident=()
  [ -n "$(git -C "$proj" config user.email 2>/dev/null)" ] || ident=(-c user.name=ygg -c user.email=ygg@example.invalid)
  git -C "$proj" "${ident[@]}" commit -q -m "$title ($item): the change's documents and the pointers to its merged pull requests

Opened by ygg-run-prs.sh from the run $rid." || fail "nothing to commit: the documents and the pointers are already on the main of $urepo"
  # a lint that fails must not leave the branch behind: the next call makes it again
  if ! (lint "$proj" HEAD refs/remotes/origin/main "$urepo"); then
    git -C "$proj" checkout -q "$prev" && git -C "$proj" branch -q -D "$branch"
    exit 2
  fi
  "$AS_BOT" "$urepo" git -C "$proj" push -q origin "$branch" || fail "the push to $urepo failed; nothing was opened"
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
  dir="$proj/$path"
  [ "$(git -C "$dir" cat-file -t "$landed" 2>/dev/null)" = commit ] || fail "$path: the landed id $landed is no commit of the leaf"
  git -C "$dir" merge-base --is-ancestor "$lbase" "$landed" 2>/dev/null || fail "$path: the landed commit does not descend from the leaf's base $lbase"
  repo="$(repo_of "$dir")" || fail "$path has no usable origin remote to push to"
  todo+=("$path"$'\t'"$lbase"$'\t'"$landed"$'\t'"$repo")
done
[ "${#todo[@]}" -gt 0 ] || fail "nothing landed in the run $rid: no leaf has a landed commit beyond its base"

body() { # body PATH BASE LANDED REPO > file
  local path="$1" lbase="$2" landed="$3" dir="$proj/$1" checks
  checks="$(jq -r --arg p "$path" --arg c "$landed" '[.leaves[$p].checked[]?|select(.commit==$c)|.check]|unique|join(", ")' "$run/run.json")"
  echo "## Summary"
  echo
  echo "Backlog item $item: $title. Made by the change graph (run \`$rid\`); the item is in \`docs/2-engineering/backlog.md\` of Yggdrasil."
  echo
  echo "## The change"
  echo
  git -C "$dir" log --reverse --format='- %h %s' "$lbase..$landed"
  echo
  git -C "$dir" diff --shortstat "$lbase" "$landed"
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
  IFS=$'\t' read -r path lbase landed repo <<<"$t"
  f="$work/pr-$repo.md"
  body "$path" "$lbase" "$landed" "$repo" >"$f"
  no_home "$f" "$repo"
  lint "$proj/$path" "$landed" "$lbase" "$repo"
done

for t in "${todo[@]}"; do
  IFS=$'\t' read -r path lbase landed repo <<<"$t"
  f="$work/pr-$repo.md"
  if [ "$dry" = 1 ]; then
    echo "run-prs: dry run: $repo: would push $landed as $branch and open a pull request on $base: \"$title ($item)\" (body: $f)"
    continue
  fi
  "$AS_BOT" "$repo" git -C "$proj/$path" push -q origin "$landed:refs/heads/$branch" || fail "the push to $repo failed; nothing was opened"
  if ! url="$("$PR_OPEN" "$repo" --base "$base" --head "$branch" --title "$title ($item)" --body-file "$f")"; then
    echo "run-prs: the branch $branch is pushed to $repo, but no pull request was opened; open it by hand, or run pr-open.sh with $f" >&2; exit 1
  fi
  url="$(printf '%s\n' "$url" | tail -n 1)"
  printf '%s %s %s %s %s\n' "$path" "$repo" "$url" "$branch" "$landed" >>"$work/prs.txt"
  echo "$url"
done
