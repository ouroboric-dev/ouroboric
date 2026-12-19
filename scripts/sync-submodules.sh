#!/usr/bin/env bash
# Bring every submodule of an umbrella, and theirs, to the latest main of its origin (`make sync`). Agent-run, and yours.
#   scripts/sync-submodules.sh [--dry-run] [DIR]
# DIR is the umbrella (default: the current folder). For each submodule, depth first:
#   - one that is not checked out yet is initialised (`git submodule update --init`);
#   - `git fetch origin main` (the only thing it reads from the network);
#   - on a branch main, main is fast-forwarded to origin/main; detached (what a submodule update leaves), the
#     checkout goes to a local branch main at origin/main, made when there is none.
# It never pushes, never merges, never resets and never switches a branch away from work: a submodule with
# uncommitted changes (a nested submodule that moved is not one), one on a branch other than main, one whose local main holds commits origin/main lacks, one
# detached at a commit that is not on origin/main, one whose main is checked out in another worktree, one with no
# origin/main and one that cannot be fetched is SKIPPED, with the reason, and the rest are still synced. It prints one
# line for each (updated, already, SKIPPED, would...) and a summary; exit 0 when none was skipped, 1 when one was,
# 2 for a usage error or a folder that is not a git repo. --dry-run fetches but changes no checkout.
# The umbrella's own pointers change when a submodule moves: `git status` there shows them, and whether to commit
# them is yours to decide. Behind a bot token for GitHub, run it as `scripts/as-bot.sh --read all make sync`.
set -uo pipefail
dry=0 dir=.
usage() { echo "usage: sync-submodules.sh [--dry-run] [DIR]" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) dry=1; shift ;;
    -*) usage ;;
    *) [ "$dir" = . ] || usage; dir="$1"; shift ;;
  esac
done
git -C "$dir" rev-parse --git-dir >/dev/null 2>&1 || { echo "sync-submodules: $dir is not a git repo" >&2; exit 2; }
updated=0 already=0 skipped=0
say() { printf '%s\n' "$*"; }
skip() { say "SKIPPED $1: $2"; skipped=$((skipped + 1)); }

sync_one() { # sync_one DIR LABEL: put the checkout at DIR on the latest main, or say why not
  local d="$1" label="$2" target head branch lm
  git -C "$d" fetch -q origin "+refs/heads/main:refs/remotes/origin/main" 2>/dev/null || { skip "$label" "cannot fetch origin main (no origin/main, or the remote does not answer)"; return; }
  target="$(git -C "$d" rev-parse -q --verify refs/remotes/origin/main)" || { skip "$label" "no origin/main"; return; }
  if [ -n "$(git -C "$d" status --porcelain --ignore-submodules=all 2>/dev/null)" ]; then skip "$label" "uncommitted changes (commit or stash them first)"; return; fi
  head="$(git -C "$d" rev-parse HEAD)"
  branch="$(git -C "$d" symbolic-ref -q --short HEAD || true)"
  if [ -n "$branch" ] && [ "$branch" != main ]; then skip "$label" "on branch $branch, not switched"; return; fi
  if [ "$branch" = main ]; then
    if [ "$head" = "$target" ]; then say "already $label at origin/main (${head:0:7})"; already=$((already + 1)); return; fi
    git -C "$d" merge-base --is-ancestor "$head" "$target" || { skip "$label" "local main has commits that origin/main lacks"; return; }
    if [ "$dry" = 1 ]; then say "would update $label ${head:0:7}..${target:0:7}"; return; fi
    git -C "$d" merge -q --ff-only "$target" >/dev/null 2>&1 || { skip "$label" "cannot fast-forward main"; return; }
    say "updated $label ${head:0:7}..${target:0:7} (main)"; updated=$((updated + 1)); return
  fi
  # detached: the checkout must be reachable from origin/main, so that nothing is left behind
  if [ "$head" != "$target" ] && ! git -C "$d" merge-base --is-ancestor "$head" "$target"; then
    skip "$label" "detached at ${head:0:7}, a commit that is not on origin/main"; return
  fi
  lm="$(git -C "$d" rev-parse -q --verify refs/heads/main || true)"
  if [ -n "$lm" ] && [ "$lm" != "$target" ] && ! git -C "$d" merge-base --is-ancestor "$lm" "$target"; then
    skip "$label" "local main has commits that origin/main lacks"; return
  fi
  if [ "$dry" = 1 ]; then say "would update $label ${head:0:7}..${target:0:7} (onto main)"; return; fi
  git -C "$d" checkout -q -B main "$target" >/dev/null 2>&1 || { skip "$label" "cannot check out main (is it checked out in another worktree?)"; return; }
  say "updated $label ${head:0:7}..${target:0:7} (onto main)"; updated=$((updated + 1))
}

walk() { # walk DIR PREFIX: the submodules of the repo at DIR
  local d="$1" prefix="$2" p
  [ -f "$d/.gitmodules" ] || return 0
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    if [ ! -e "$d/$p/.git" ]; then
      if [ "$dry" = 1 ]; then say "would initialise $prefix$p"; continue; fi
      git -C "$d" submodule update --init -q -- "$p" >/dev/null 2>&1 || { skip "$prefix$p" "cannot initialise it"; continue; }
    fi
    sync_one "$d/$p" "$prefix$p"
    walk "$d/$p" "$prefix$p/"
  done < <(git config -f "$d/.gitmodules" --get-regexp '^submodule\..*\.path$' | awk '{print $2}')
}

walk "$dir" ""
say "sync: $updated updated, $already already at origin/main, $skipped skipped$([ "$dry" = 1 ] && echo ' (dry run: nothing changed)')"
[ "$skipped" -eq 0 ]
