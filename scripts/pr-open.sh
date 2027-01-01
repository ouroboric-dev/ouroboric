#!/usr/bin/env bash
# Open a pull request as ouroboric-pr-bot and arm GitHub auto-merge on it. The default way an agent
# opens a pull request. Everything runs through as-bot.sh, so the token lasts one hour and reaches
# only the named repo.
# Arming auto-merge is not merging: the PR still waits for a human's approval and the required checks,
# which the ruleset demands. This script never merges directly and never uses an admin bypass.
# If arming fails, such as on a repo with auto-merge off (huldra), the PR stays open, the script says
# why and exits 1. It never closes or deletes the PR.
# It arms auto-merge only when the PR's base is the repo's default branch, the one branch whose ruleset requires
# an approval. A stacked PR, whose base is another branch, stays open without auto-merge (exit 0): armed, it
# would merge into that branch with no human.
# When stacked pull requests are on for the repo and another pull request is open, it refuses (exit 2, nothing
# created) a second independent pull request on the default branch: open the new one stacked on the open one's
# branch instead, then scripts/pr-stack.sh link. The setting is pr-stack.sh check's to say: exit 0 on, exit 3 off,
# anything else refuses, since a setting that cannot be read is not a setting that is off.
# A pull request must hold every commit of its base, as GitHub has both. One that does not would arrive stale and
# conflict once the base moves, so it refuses (exit 2, nothing created) and prints the rebase command. The check
# reads GitHub's compare, the remote truth, so a stale local ref cannot hide it. When --head is given and this
# folder is a worktree, its current branch must be --head: running from another worktree would pre-commit the
# wrong HEAD.
# Before creating, it runs pre-commit on the files this pull request changes, so a lint or general error fails
# fast here, not in CI after the pull request is open. Run it from the pull request's worktree, where HEAD is its
# branch. PR_OPEN_PRECOMMIT names the pre-commit binary (default: pre-commit on PATH).
# Prints the PR's URL. Agent-run.
#   pr-open.sh <repo> [gh pr create arguments...]
#   pr-open.sh gleipnir --base main --head my-branch --title "..." --body-file body.md
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ORG="ouroboric-dev"
die() { echo "pr-open: $*" >&2; exit 2; }

[ $# -ge 1 ] || die "usage: pr-open.sh <repo> [gh pr create arguments...]"
repo="$1"; shift
[[ "$repo" =~ ^[A-Za-z0-9._-]+$ ]] || die "bad repo: $repo"

# The base and head the caller asked for, in either form gh takes: --base main, or --base=main.
base="" head=""
rest=("$@"); i=0
while [ "$i" -lt "${#rest[@]}" ]; do
  case "${rest[$i]}" in
    --base|-B) i=$((i + 1)); [ "$i" -lt "${#rest[@]}" ] || die "usage: --base needs a value"; base="${rest[$i]}" ;;
    --base=*) base="${rest[$i]#--base=}" ;;
    --head|-H) i=$((i + 1)); [ "$i" -lt "${#rest[@]}" ] || die "usage: --head needs a value"; head="${rest[$i]}" ;;
    --head=*) head="${rest[$i]#--head=}" ;;
    -B?*|-H?*) die "usage: write --base BRANCH and --head BRANCH: ${rest[$i]} cannot be checked" ;;
  esac
  i=$((i + 1))
done

default="$("$HERE/as-bot.sh" "$repo" gh repo view "$ORG/$repo" --json defaultBranchRef -q .defaultBranchRef.name)" || exit $?
# A pull request on the default branch, when stacks are on and one is already open, is a stack that was opened
# independently. Refuse it here, before anything is created; a base that is not the default branch is already
# stacked, and stacks off is the old way.
if [ -z "$base" ] || [ "$base" = "$default" ]; then
  if check_out="$("$HERE/pr-stack.sh" check "$repo" 2>&1)"; then
    open="$("$HERE/as-bot.sh" --read "$repo" gh pr list --repo "$ORG/$repo" --state open --limit 1000 --json number,headRefName,isCrossRepository)" \
      || die "cannot read the open pull requests of $repo"
    # A fork's pull request is no part of a stack, and its branch is not on origin.
    others="$(printf '%s' "$open" | jq -r --arg h "$head" '.[] | select((.isCrossRepository | not) and .headRefName != $h) | "\(.number) \(.headRefName)"')" \
      || die "cannot read the open pull requests of $repo"
    if [ -n "$others" ]; then
      nums="$(printf '%s\n' "$others" | cut -d' ' -f1 | sed 's/^/#/' | paste -sd', ' -)"
      first="$(printf '%s\n' "$others" | head -n 1 | cut -d' ' -f2)"
      first="$(printf '%q' "$first")" # it goes into a command, and git allows ; and $ in a branch name
      die "stacked pull requests are on for $repo and $nums are open: open this one stacked on $first: git fetch origin && git rebase origin/$first, push (under a new branch name when it is on GitHub already), then --base $first, then scripts/pr-stack.sh link $repo <bottom number> <new number>, or wait for the open one to merge"
    fi
  else
    rc=$?
    [ "$rc" = 3 ] || die "cannot tell whether stacked pull requests are on for $repo: $check_out"
  fi
fi
# A stacked base without --head takes the folder's branch, as before. With --head given, or a stacked base, the
# head must be on top of its base and this folder must be its worktree.
if [ -z "$head" ] && [ -n "$base" ] && [ "$base" != "$default" ]; then
  head="$(git branch --show-current 2>/dev/null)" || true
  [ -n "$head" ] || die "no --head, and this folder is on no branch"
fi
if [ -n "$head" ]; then
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    current="$(git branch --show-current 2>/dev/null || true)"
    [ "$current" = "$head" ] || die "this worktree is on '$current', not --head $head: run pr-open.sh from the pull request's worktree"
  fi
  from_base="${base:-$default}"
  behind="$("$HERE/as-bot.sh" --read "$repo" gh api \
    "$(jq -rn --arg r "repos/$ORG/$repo" --arg b "$from_base" --arg h "$head" '"\($r)/compare/\($b | @uri)...\($h | @uri)?per_page=1"')" \
    | jq -es 'if length == 1 and (.[0].behind_by | type) == "number" then .[0].behind_by else error("") end' 2>/dev/null)" \
    || die "cannot compare $head with $from_base on GitHub: are both pushed? Nothing was created"
  if [ "$behind" != 0 ]; then
    s=s; [ "$behind" != 1 ] || s=""
    extra=""; [ "$from_base" != "$default" ] && extra=", push it under a new branch name"
    die "$head lacks $behind commit$s of $from_base, so the pull request would arrive stale. Run: git fetch origin && git rebase origin/$(printf '%q' "$from_base")$extra, then pr-open.sh again with that --head; nothing was created"
  fi
fi

# Fail fast on the same hooks CI runs, on the files this pull request changes. A finding here is fixed before
# the pull request exists, not after CI reports it.
precommit="${PR_OPEN_PRECOMMIT:-pre-commit}"
command -v -- "$precommit" >/dev/null 2>&1 || die "pre-commit is not installed: install it, then 'pre-commit install' once in the main checkout (worktrees share its hooks), and run pr-open.sh again"
from="${base:-$default}"
# The branch below as it was fetched: a local one may be old or not there.
if [ "$from" != "$default" ] && git rev-parse -q --verify "refs/remotes/origin/$from^{commit}" >/dev/null 2>&1; then
  from="origin/$from"
fi
if ! "$precommit" run --from-ref "$from" --to-ref HEAD; then
  echo "pr-open: pre-commit failed: fix the findings above, then run pr-open.sh again; nothing was created" >&2
  exit 1
fi

out="$("$HERE/as-bot.sh" "$repo" gh pr create --repo "$ORG/$repo" "$@")" || exit $?
url="$(printf '%s\n' "$out" | grep -Eo 'https://[^[:space:]]+/pull/[0-9]+' | tail -1 || true)"
[ -n "$url" ] || die "gh pr create printed no pull request URL: $out"
echo "$url"

# The ruleset that requires a human's approval protects the default branch only. A PR stacked on another branch
# would merge there, with no human, the moment its checks pass: auto-merge is armed only when the base is the
# default branch.
base="$("$HERE/as-bot.sh" "$repo" gh pr view "$url" --repo "$ORG/$repo" --json baseRefName -q .baseRefName)" || exit $?
if [ -z "$base" ] || [ "$base" != "$default" ]; then
  {
    echo "pr-open: auto-merge is not armed: the base '$base' is not the default branch '$default', and no ruleset"
    echo "pr-open: requires an approval there. The PR stays open; a human merges it, or it retargets to $default"
  } >&2
  exit 0
fi

if ! err="$("$HERE/as-bot.sh" "$repo" gh pr merge "$url" --auto --squash 2>&1)"; then
  {
    echo "pr-open: the PR stays open, but auto-merge is not armed: $url"
    echo "pr-open: $err"
    echo "pr-open: the repo may have auto-merge off, as huldra does; a human can merge it once approved"
  } >&2
  exit 1
fi
