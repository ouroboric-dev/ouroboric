---
name: stacked-prs
description: Use when a repository has, or is about to get, more than one open pull request, when one pull request needs another to merge first, when an open pull request is behind main, or before making a GitHub stack or turning auto-merge off on one.
---

# Stacked pull requests

A stack lets the person approve each pull request and merge the top one, which lands all of them, each as its own
squash commit, with no branch to update in between. One pull request with nothing beside it is not a stack:
`scripts/pr-open.sh`, as ever.

## 1. Ask first, every time

```sh
scripts/pr-stack.sh check REPO
```

Stacks are on only where the project or the operator said so. Being told about stacks, or GitHub having them, is not
that setting; never write the setting yourself.

| Exit | You |
| --- | --- |
| 0 | Stack: the steps below. |
| 3 | No stack. A pull request that needs no other goes out with `pr-open.sh` as ever; one that needs another waits until that one has merged. Tell the person the script's line and what waits. |
| 2 | Stop and tell the person the line. |

## 2. Build it

1. Work sits on a development branch. One branch per pull request, each from the branch below, the bottom one from the
   default branch; cherry-pick its commits. Each one builds and passes its tests alone.
   `git fetch` first and cut from `origin/<branch below>`, never from a local copy: that one may be old. `--base` only
   names the branch below. It does not put its commits in yours; `git rebase origin/<branch below>` does.
2. Push each as the bot, `scripts/as-bot.sh REPO git push -u origin BRANCH`: a push with the person's login makes
   them the last pusher. Then open each with `pr-open.sh REPO`: the bottom one `--base main`, each further one
   `--base <the branch below>`.
3. At once: `scripts/pr-stack.sh link REPO BOTTOM … TOP` (numbers). It turns off the auto-merge the bot armed, on the
   bottom one too, leaves one a person armed (never turn that off), and makes the stack. More later: run it again
   with every open number of the stack, then the new ones.
   It refuses a branch that lacks a commit of the one below, as `pr-open.sh` does. Rebase it, and no force push: before
   a pull request is open, push it under a new branch name; one that is open but in no stack is closed, with a comment
   that names the new one; one that is in the stack goes the way of "A fix in a lower pull request".
   Exit 1: a step failed, and it says what holds now; run it again. Exit 2: refused, nothing changed; mend what the
   line names, or tell the person.

## 3. Tell the person

A table, bottom to top: number, what it does, and the checks and approval that `scripts/pr-stack.sh status REPO`
shows. Where it says `needs a rebase`, rebase before you ask for approvals: a rebase takes them away. They approve **all** of them first, then merge the **top** one, once. Say when the checks have passed. Where the
ruleset wants an approval by someone other than the last pusher, a branch they pushed themselves may not count their
approval: say so before.

## While it is open

- When the bottom one merges, GitHub rebases the branches of those left by itself. Before more work on one:
  `git fetch`, then `git rebase --onto origin/<branch> 'origin/<branch>@{1}' <local branch>`. Never push or build on
  the old local branch.
- That rebase seems to count as a push of whoever merged. Where another approver than the last pusher is required,
  their later approval then does not count: "approved", yet "review required". So it is all approved first and merged
  once. If it has happened, tell the person; never push only to get around it.
- Behind main is fine. Never `gh pr update-branch`, on any pull request of a stack or one that is going into one: it
  adds a merge commit, and a stack is linear.
- An open pull request that has to stand elsewhere: a new branch and a new pull request, and close the old one with a
  comment that names the new one.
- No force push, with the one exception below.
- Never merge, approve or enqueue, and never arm auto-merge on a pull request of a stack.

## A fix in a lower pull request

The bot may rewrite its own open branches of a stack, and only those: never the default branch, never a branch outside
the stack, never a plain `--force`. The script pushes nothing; you do, through `as-bot.sh`.

1. `git fetch`. Note `pr-stack.sh status REPO STACK` and the commit of each `origin/<branch>`. For each branch, check
   that all on it is yours or GitHub's rebase of it: `git cherry <the tip you pushed> origin/<branch> origin/<below>`
   prints no `+`, and `git rev-list --merges origin/<below>..origin/<branch>` prints nothing. Otherwise, or when you do
   not know what you pushed, someone else may have pushed there: change nothing, and tell the person.
2. Commit the fix on the lower branch, on top of its `origin/` commit, and push it, an ordinary push.
3. Each branch above, bottom to top: rebase it onto the new one below, and push it with a lease on the commit of step 1.
   Move a local branch that holds nothing unpushed to what you pushed: the next check compares with it.
4. Run the tests of each rebuilt branch, and `status` again. Tell the person which approvals GitHub took away.

A stack `one`, `two`, `three`, a fix in `one`, the clone in `$C`, and `ONE`, `TWO`, `THREE` the commits of step 1:

```sh
git -C "$C" switch --detach "$ONE"            # make the fix, test, commit
scripts/as-bot.sh REPO git -C "$C" push origin HEAD:one
git -C "$C" rebase --onto HEAD "$ONE" "$TWO"  # two, rebuilt on the new one; test
scripts/as-bot.sh REPO git -C "$C" push --force-with-lease=two:"$TWO" origin HEAD:two
git -C "$C" rebase --onto HEAD "$TWO" "$THREE"
scripts/as-bot.sh REPO git -C "$C" push --force-with-lease=three:"$THREE" origin HEAD:three
```
