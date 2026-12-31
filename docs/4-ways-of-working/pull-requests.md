---
title: Branches and pull requests
status: accepted
date: 2026-12-29
related: [spec-driven-development.md, docs-standard.md]
style: guide
---

# Branches and pull requests

This document describes how work reaches `main`: who pushes, which branches exist, and what follows
a merge. It applies to every repo in the company, and to agents and humans alike. The scripts in
`scripts/` enforce it; this document records the rule behind them.

## 1. Bot authorship and the last push

Every push goes through `scripts/as-bot.sh`, and every pull request is opened through
`scripts/pr-open.sh`, which uses `as-bot.sh` itself. The bot is therefore the last pusher and the
pull request's author. That matters because the `protect-main` ruleset requires approval from someone
other than the last pusher (`require_last_push_approval`); with the bot pushing, a human's approval
counts, and a later push dismisses it for re-review.

```sh
scripts/as-bot.sh gleipnir git push -u origin my-branch
scripts/pr-open.sh gleipnir --base main --head my-branch --title "..." --body-file body.md
```

A push rejected for missing permission is a stop-and-report: stop the work and report it. Never push
with personal credentials instead.

`pr-open.sh` runs `pre-commit` on the files the pull request changes before it creates anything, so a lint or
general error fails fast here instead of in CI. Install the hook once with `pre-commit install` in the main
checkout: worktrees share its hooks, and a commit there then runs the same checks. The bot's write token reaches only the repos named on the command
line, and a rejected push means the permission the task needs was not granted.

Workflow changes land the same way: a pull request, opened by the bot, with a human's approval. The
bot's token is granted `workflows: write` by ou-kjk.11, so it can
*propose* CI changes on a branch, not land them. The
ruleset itself is founder-only: it is applied by `scripts/setup-repo.sh`, which needs an admin token
the bot does not have (the bot has no `administration` permission).

## 2. Worktrees: one dev branch, disposable PR branches

The main local checkout is for human work only. As an agent, never check out, commit or switch
branches there; do all agent work in worktrees.

The dev branch is always named `dev`, in its own persistent worktree per repo. Create it once
with the harness worktree tool, or fall back to `git worktree add`:

```sh
git fetch origin main
git worktree add ../<repo>-dev -b dev origin/main
cd ../<repo>-dev
```

The dev branch is never pushed. It exists only to keep work, and stacked pull requests, based
on the proper heads, so a merged pull request needs no rebasing or merging with `main` in the
worktrees that remain. Work accumulates there on `dev`. After a pull request merges, rebase the
dev branch onto the new `origin/main` once, so the dev branch picks up the merged work and the
next pull request starts clean:

```sh
git fetch origin main
git rebase origin/main
```

A pull request branch gets a disposable worktree, cut fresh from `origin/main` and cherry-picked
from the dev-branch worktree. A branch cannot be checked out in two worktrees at once, so do not
try to check the dev branch out in the PR worktree; cherry-pick its commits instead:

```sh
git fetch origin main
git worktree add ../<repo>-<pr-branch> -b <pr-branch> origin/main
cd ../<repo>-<pr-branch>
git cherry-pick <commit-from-the-dev-branch>
scripts/as-bot.sh gleipnir git push -u origin <pr-branch>
scripts/pr-open.sh gleipnir --base main --head <pr-branch> --title "..." --body-file body.md
```

Once the pull request is raised, remove the disposable worktree and delete its local branch:

```sh
cd ../<repo>-dev
git worktree remove ../<repo>-<pr-branch>
git branch -D <pr-branch>
```

To update an open pull request, cut a fresh disposable worktree from `origin/main`, cherry-pick
the commits again (including the new ones) from the dev-branch worktree, push and open a new pull
request, and then remove the worktree and delete its local branch as above. Never force-push a
branch that has approvals: the push dismisses them, and the re-pick keeps the reviewed history
intact.

A fresh umbrella worktree has empty submodules. Initialise only the leaf you need, with
`git submodule update --init -- <path>`, or give leaf work its own worktree inside the leaf repo
instead of working through the umbrella's submodule checkout.

## 3. Stacks only by opt-in

By default, pull requests are independent and based on `main`. Stacked pull requests — a pull
request based on another pull request's branch — are used only where a repo opts in by setting
`{"stacked": true}` in `.github/pull-requests.json` on its default branch.

```sh
scripts/pr-stack.sh check gleipnir
scripts/pr-stack.sh link gleipnir 42 43
```

`check` reports whether stacking is on for the repo; `link` joins open pull requests into a stack,
bottom to top. A stacked pull request is opened without auto-merge: no ruleset requires an approval
on a non-default base, so a human merges it. Where the opt-in is absent, stacking is off.

`pr-open.sh` refuses a second independent pull request on the default branch while one is open and
stacking is on, before anything is created: open the new one stacked on the open one's branch instead.
A setting that cannot be read refuses too, since an unreadable setting is not a setting that is off.

Each branch of a stack holds every commit of the branch below it. `--base` only names that branch, so rebase
on `origin/<branch below>` first. `pr-open.sh` and `pr-stack.sh link` refuse a branch that lacks a commit of the one
below and print the rebase command; `pr-stack.sh status` marks one that needs a rebase. A rebase takes approvals away,
so it comes before them.

## 4. Pointer bumps after merges

A leaf pull request's merge is followed by a pointer bump in its parent repo: the submodule pointer
moves to the merged commit. Where several leaf merges are independent, one combined pull request
per parent covers them all. Once the parent's pointer bump has merged, the umbrella's pointer moves
in the same way, in its own pull request.

```sh
git fetch origin main
git switch -c pointer-bump origin/main
git submodule update --remote -- gleipnir
scripts/as-bot.sh ouroboric git push -u origin pointer-bump
scripts/pr-open.sh ouroboric --base main --head pointer-bump --title "Bump gleipnir pointer" --body-file body.md
```

The bump points at the merge commit on the leaf's `main`, never at the pull request branch's commit.
