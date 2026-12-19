#!/usr/bin/env bash
# The pull request of a finished run, phase 1: the leaf's (backlog-run-flow BR-T03). Agent-run.
#   scripts/ygg-run-prs.sh [--run ID] [--base BRANCH] [--dry-run] WORKFOLDER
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
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AS_BOT="${AS_BOT:-$HERE/as-bot.sh}" PR_OPEN="${PR_OPEN:-$HERE/pr-open.sh}"
base=main dry=0 run_id="" work=""
usage() { echo "usage: ygg-run-prs.sh [--run ID] [--base BRANCH] [--dry-run] WORKFOLDER" >&2; exit 2; }
fail() { echo "run-prs: $*" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --run) [ $# -ge 2 ] || usage; run_id="$2"; shift 2 ;;
    --base) [ $# -ge 2 ] || usage; base="$2"; shift 2 ;;
    --dry-run) dry=1; shift ;;
    -*) usage ;;
    *) [ -z "$work" ] || usage; work="$1"; shift ;;
  esac
done
[ -n "$work" ] || usage
for tool in git jq; do command -v "$tool" >/dev/null 2>&1 || fail "$tool is not installed"; done
work="$(cd "$work" 2>/dev/null && pwd)" || fail "no folder $work"
proj="$work/clone/products/yggdrasil"
[ -d "$proj/.factory/runs" ] && [ -f "$work/brief.md" ] || fail "$work is not a folder of ygg-backlog-run.sh (no clone/products/yggdrasil/.factory/runs and brief.md)"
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
[ ! -s "$work/prs.txt" ] || fail "pull requests were already opened for this folder (see $work/prs.txt)"

mapfile -t rows < <(jq -r '.leaves|to_entries[]|select(.value.landed!=null)|[.key,.value.base,.value.landed]|@tsv' "$run/run.json")
todo=()
for row in "${rows[@]}"; do
  IFS=$'\t' read -r path lbase landed <<<"$row"
  [ "$lbase" != "$landed" ] || continue
  dir="$proj/$path"
  [ "$(git -C "$dir" cat-file -t "$landed" 2>/dev/null)" = commit ] || fail "$path: the landed id $landed is no commit of the leaf"
  git -C "$dir" merge-base --is-ancestor "$lbase" "$landed" 2>/dev/null || fail "$path: the landed commit does not descend from the leaf's base $lbase"
  url="$(git -C "$dir" remote get-url origin 2>/dev/null)" || fail "$path has no origin remote to push to"
  repo="$(basename "${url%/}")"; repo="${repo%.git}"
  [[ $repo =~ ^[A-Za-z0-9._-]+$ ]] || fail "$path: the origin '$url' names no repo"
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
  if grep -q -F -e "${HOME:-/nonexistent-home}" -e "/home/" -- "$f"; then rm -f -- "$f"; fail "the body of the pull request for $repo holds a path of a home folder; nothing was pushed"; fi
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
