#!/usr/bin/env bash
# Tests for pr-open.sh against a fake as-bot.sh.   scripts/tests/pr-open.test.sh
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }
# The scripts run from a copy next to a fake as-bot.sh, which logs each call and plays GitHub. The stacked
# setting is FAKE_STACKED (on, off, unset, bad); the open pull requests are FAKE_OPEN.
mkdir -p "$T/s/lib" "$T/home"
cp "$HERE/../pr-open.sh" "$HERE/../pr-stack.sh" "$HERE/../yggdrasil-scripts.sh" "$T/s/"
cat > "$T/s/lib/ygg-home.sh" <<'STUB'
ouroboric_home() { printf '%s\n' "${OUROBORIC_HOME:-$HOME/.ouroboric}"; }
STUB
cat > "$T/s/as-bot.sh" <<'FAKE'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$FAKE_LOG"
[ "$1" = --read ] && shift
shift # the repo
args="$*"
case "$args" in
  "gh pr create"*) echo "https://github.com/ouroboric-dev/gleipnir/pull/7" ;;
  "gh pr view "*) echo "${FAKE_BASE:-main}" ;;
  "gh repo view"*) echo main ;;
  *"/compare/"*) if [ -n "${FAKE_COMPARE:-}" ]; then echo "$FAKE_COMPARE"; else echo "gh: Not Found (HTTP 404)" >&2; exit 1; fi ;;
  "gh pr list"*) printf '%s' "${FAKE_OPEN:-[]}" ;;
  "gh pr merge"*) if [ -n "${FAKE_MERGE_FAIL:-}" ]; then echo "GraphQL: Auto merge is not allowed for this repository" >&2; exit 1; fi ;;
  *"contents/.github/pull-requests.json"*)
    case "${FAKE_STACKED:-unset}" in
      on) echo '{"stacked": true}' ;;
      off) echo '{"stacked": false}' ;;
      bad) echo "gh: Server Error (HTTP 500)" >&2; exit 1 ;;
      *) echo "gh: Not Found (HTTP 404)" >&2; exit 1 ;;
    esac ;;
  *"stacks?per_page=1"*) echo '[]' ;;
  *) echo "fake: unexpected: $args" >&2; exit 1 ;;
esac
FAKE
chmod +x "$T/s/pr-open.sh" "$T/s/pr-stack.sh" "$T/s/as-bot.sh"
mkdir -p "$T/bin"
cat > "$T/bin/pre-commit" <<'FAKE'
#!/usr/bin/env bash
printf 'pre-commit %s\n' "$*" >> "$FAKE_LOG"
exit "${FAKE_PRECOMMIT_RC:-0}"
FAKE
chmod +x "$T/bin/pre-commit"
export FAKE_COMPARE='{"behind_by": 0}'
export FAKE_LOG="$T/log" OUROBORIC_HOME="$T/home" YGG_SCRIPTS_FROM="$HERE/.." PR_OPEN_PRECOMMIT="$T/bin/pre-commit"
# The fake cases run outside any worktree, so the --head worktree guard
# stays silent; the $T/repo section below cds into its own repository.
cd "$T" || exit 1
U=https://github.com/ouroboric-dev/gleipnir/pull/7

: > "$FAKE_LOG"
out="$("$T/s/pr-open.sh" gleipnir --base main --head my-branch --title "A title" --body-file body.md 2>"$T/err")"; rc=$?
check "success: exit 0" [ "$rc" = 0 ]
check "success: the URL is printed" [ "$out" = "$U" ]
check "success: read the default branch, ask the stacked setting, compare the head with its base, run pre-commit on the changed files, create, read the base, then arm, in order, all as the bot for the repo" \
  [ "$(cat "$FAKE_LOG")" = "gleipnir gh repo view ouroboric-dev/gleipnir --json defaultBranchRef -q .defaultBranchRef.name
--read gleipnir gh api -H X-GitHub-Api-Version: 2026-03-10 -H Accept: application/vnd.github.raw+json repos/ouroboric-dev/gleipnir/contents/.github/pull-requests.json
--read gleipnir gh api repos/ouroboric-dev/gleipnir/compare/main...my-branch?per_page=1
pre-commit run --from-ref main --to-ref HEAD
gleipnir gh pr create --repo ouroboric-dev/gleipnir --base main --head my-branch --title A title --body-file body.md
gleipnir gh pr view $U --repo ouroboric-dev/gleipnir --json baseRefName -q .baseRefName
gleipnir gh pr merge $U --auto --squash" ]
check "no admin bypass" bash -c "! grep -e '--admin' '$FAKE_LOG'"
check "the only merge call carries --auto" bash -c "[ \"\$(grep -c 'pr merge' '$FAKE_LOG')\" = 1 ] && grep 'pr merge' '$FAKE_LOG' | grep -q -e '--auto'"

: > "$FAKE_LOG"
out="$(FAKE_MERGE_FAIL=1 "$T/s/pr-open.sh" huldra --title t 2>"$T/err")"; rc=$?
check "arming fails: exit non-zero" [ "$rc" != 0 ]
check "arming fails: the message says the PR stays open and why" \
  bash -c "grep -q 'stays open' '$T/err' && grep -q 'auto-merge' '$T/err' && grep -q 'Auto merge is not allowed' '$T/err'"
check "arming fails: the URL is still printed" [ "$out" = "$U" ]
check "arming fails: nothing closes or deletes the PR" bash -c "! grep -e 'close' -e 'delete' '$FAKE_LOG'"

: > "$FAKE_LOG"
out="$(FAKE_BASE=typed-boundaries "$T/s/pr-open.sh" voluspa --base typed-boundaries --head stacked --title t 2>"$T/err")"; rc=$?
check "stacked: exit 0" [ "$rc" = 0 ]
check "stacked: the URL is printed" [ "$out" = "$U" ]
check "stacked: auto-merge is not armed on a base that is not the default branch" bash -c "! grep -q 'pr merge' '$FAKE_LOG'"
check "stacked: the guard does not ask the stacked setting or the open pull requests" bash -c "! grep -q -e 'pr list' -e 'contents/.github' '$FAKE_LOG'"
check "stacked: pre-commit runs against the stacked base" bash -c "grep -q 'pre-commit run --from-ref typed-boundaries --to-ref HEAD' '$FAKE_LOG'"
check "stacked: the message names the base and says why" \
  bash -c "grep -q 'typed-boundaries' '$T/err' && grep -q 'not armed' '$T/err' && grep -q 'approval' '$T/err'"

: > "$FAKE_LOG"
out="$(FAKE_STACKED=on FAKE_OPEN='[{"number":9,"headRefName":"other-branch"}]' "$T/s/pr-open.sh" gleipnir --base main --head my-branch --title t 2>"$T/err")"; rc=$?
check "stacked on, another open: exit 2" [ "$rc" = 2 ]
check "stacked on, another open: nothing is created" bash -c "! grep -q 'pr create' '$FAKE_LOG'"
check "stacked on, another open: names the open pull request and the stacked base" \
  bash -c "grep -q '#9' '$T/err' && grep -q -- '--base other-branch' '$T/err'"
check "stacked on, another open: says to rebase first" bash -c "grep -q 'git fetch origin && git rebase origin/other-branch' '$T/err'"

: > "$FAKE_LOG"
out="$(FAKE_STACKED=on FAKE_OPEN='[{"number":9,"headRefName":"other-branch"}]' "$T/s/pr-open.sh" gleipnir --base=main --head=my-branch --title t 2>"$T/err")"; rc=$?
check "the equals form of --base is guarded too" [ "$rc" = 2 ]
check "the equals form: nothing is created" bash -c "! grep -q 'pr create' '$FAKE_LOG'"

: > "$FAKE_LOG"
out="$(FAKE_STACKED=on FAKE_OPEN='[]' "$T/s/pr-open.sh" gleipnir --base main --head my-branch --title t 2>"$T/err")"; rc=$?
check "stacked on, no other open: exit 0" [ "$rc" = 0 ]
check "stacked on, no other open: auto-merge is armed" bash -c "grep -q 'pr merge' '$FAKE_LOG'"

: > "$FAKE_LOG"
out="$(FAKE_STACKED=on FAKE_OPEN='[{"number":9,"headRefName":"my-branch"}]' "$T/s/pr-open.sh" gleipnir --base main --head my-branch --title t 2>"$T/err")"; rc=$?
check "stacked on, the same head open: the guard does not refuse" [ "$rc" = 0 ]

: > "$FAKE_LOG"
out="$(FAKE_STACKED=on FAKE_OPEN='[{"number":9,"headRefName":"other-branch"}]' FAKE_BASE=other-branch "$T/s/pr-open.sh" gleipnir --base other-branch --head my-branch --title t 2>"$T/err")"; rc=$?
check "stacked on, based on the open pull request: exit 0" [ "$rc" = 0 ]
check "stacked on, based on the open pull request: auto-merge is not armed" bash -c "! grep -q 'pr merge' '$FAKE_LOG'"

: > "$FAKE_LOG"
out="$(FAKE_BASE=other/branch "$T/s/pr-open.sh" gleipnir --base other/branch --head my-branch --title t 2>"$T/err")"; rc=$?
check "stacked, in line: GitHub compares the two branches, read only" \
  bash -c "grep -q -e '^--read gleipnir gh api .*repos/ouroboric-dev/gleipnir/compare/other%2Fbranch\.\.\.my-branch' '$FAKE_LOG'"
check "stacked, in line: created" bash -c "[ $rc = 0 ] && grep -q 'pr create' '$FAKE_LOG'"
for form in "--base other-branch --head my-branch" "--base=other-branch --head=my-branch" "-B other-branch -H my-branch"; do
  : > "$FAKE_LOG"; read -ra a <<<"$form"
  out="$(FAKE_COMPARE='{"behind_by": 2}' FAKE_BASE=other-branch "$T/s/pr-open.sh" gleipnir "${a[@]}" --title t 2>"$T/err")"; rc=$?
  check "the head lacks commits of the branch below ($form): exit 2" [ "$rc" = 2 ]
  check "($form): nothing is created, and pre-commit is not run" bash -c "! grep -q -e 'pr create' -e '^pre-commit' '$FAKE_LOG'"
  check "($form): says how many, and prints the rebase command" \
    bash -c "grep -q 'my-branch lacks 2 commits of other-branch' '$T/err' && grep -q 'git fetch origin && git rebase origin/other-branch' '$T/err'"
done
check "the way out needs no force push: a new branch name" bash -c "grep -q 'under a new branch name' '$T/err'"
for form in "-Bother-branch -Hmy-branch" "-B=other-branch --head my-branch"; do
  : > "$FAKE_LOG"; read -ra a <<<"$form"
  out="$("$T/s/pr-open.sh" gleipnir "${a[@]}" --title t 2>"$T/err")"; rc=$?
  check "a joined short flag ($form): exit 2, no call" bash -c "[ $rc = 2 ] && [ ! -s '$FAKE_LOG' ]"
done
git init -q -b here "$T/repo"
g() { git -C "$T/repo" -c user.name=t -c user.email=t@example.invalid -c commit.gpgSign=false "$@"; }
: > "$FAKE_LOG"
out="$(cd "$T/repo" && FAKE_COMPARE='{"behind_by": 1}' "$T/s/pr-open.sh" gleipnir --base other-branch --title t 2>"$T/err")"; rc=$?
check "no --head: the branch of the folder is compared" bash -c "[ $rc = 2 ] && grep -q 'here lacks 1 commit of other-branch' '$T/err'"
g commit -q --allow-empty -m one; g update-ref refs/remotes/origin/other-branch HEAD; g checkout -q --detach
: > "$FAKE_LOG"
out="$(cd "$T/repo" && "$T/s/pr-open.sh" gleipnir --base other-branch --title t 2>"$T/err")"; rc=$?
check "no --head and no branch in the folder: exit 2, says so" bash -c "[ $rc = 2 ] && grep -q 'no --head' '$T/err' && ! grep -q 'pr create' '$FAKE_LOG'"
g checkout -q -b my-branch
out="$(cd "$T/repo" && FAKE_BASE=other-branch "$T/s/pr-open.sh" gleipnir --base other-branch --head my-branch --title t 2>"$T/err")"
check "pre-commit compares with the fetched branch below, not a local one" grep -q 'pre-commit run --from-ref origin/other-branch --to-ref HEAD' "$FAKE_LOG"
: > "$FAKE_LOG"
out="$(cd "$T/repo" && "$T/s/pr-open.sh" gleipnir --base other-branch --head not-the-current-branch --title t 2>"$T/err")"; rc=$?
check "a worktree on another branch than --head: exit 2, nothing is created" bash -c "[ $rc = 2 ] && ! grep -q -e 'pr create' -e '^pre-commit' '$FAKE_LOG'"
check "a worktree on another branch than --head: says which worktree to use" bash -c "grep -q \"this worktree is on 'my-branch', not --head not-the-current-branch\" '$T/err'"
: > "$FAKE_LOG"
out="$(FAKE_STACKED=on FAKE_OPEN='[{"number":9,"headRefName":"theirs","isCrossRepository":true}]' "$T/s/pr-open.sh" gleipnir --base main --head my-branch --title t 2>"$T/err")"; rc=$?
check "stacked on, only a fork's pull request open: ours is opened" [ "$rc" = 0 ]
# shellcheck disable=SC2016 # the name holds a dollar sign on purpose
out="$(FAKE_STACKED=on FAKE_OPEN='[{"number":9,"headRefName":"theirs","isCrossRepository":true},{"number":8,"headRefName":"x;touch${IFS}y;","isCrossRepository":false}]' "$T/s/pr-open.sh" gleipnir --base main --head my-branch --title t 2>"$T/err")"; rc=$?
check "a branch name in a printed command is quoted, and a fork's is not in it" \
  bash -c "[ $rc = 2 ] && grep -qF 'git rebase origin/x\\;touch' '$T/err' && ! grep -q -e 'origin/x;' -e theirs '$T/err'"
for odd in '' '{}' '{"behind_by": "1"}' 'x'; do
  : > "$FAKE_LOG"
  out="$(FAKE_COMPARE="$odd" "$T/s/pr-open.sh" gleipnir --base other-branch --head my-branch --title t 2>"$T/err")"; rc=$?
  check "the branches cannot be compared ('$odd'): exit 2, says so, nothing is created" \
    bash -c "[ $rc = 2 ] && grep -q 'cannot compare' '$T/err' && ! grep -q 'pr create' '$FAKE_LOG'"
done
: > "$FAKE_LOG"
out="$(FAKE_COMPARE='{"behind_by": 2}' "$T/s/pr-open.sh" gleipnir --base main --head my-branch --title t 2>"$T/err")"; rc=$?
check "behind the default branch: exit 2, nothing is created" bash -c "[ $rc = 2 ] && ! grep -q 'pr create' '$FAKE_LOG'"
check "behind the default branch: says how many, and prints the rebase command" \
  bash -c "grep -q 'my-branch lacks 2 commits of main' '$T/err' && grep -q 'git fetch origin && git rebase origin/main' '$T/err'"

: > "$FAKE_LOG"
out="$(FAKE_STACKED=off FAKE_OPEN='[{"number":9,"headRefName":"other-branch"}]' "$T/s/pr-open.sh" gleipnir --base main --head my-branch --title t 2>"$T/err")"; rc=$?
check "stacked off, another open: exit 0" [ "$rc" = 0 ]

: > "$FAKE_LOG"
out="$(FAKE_STACKED=bad "$T/s/pr-open.sh" gleipnir --base main --head my-branch --title t 2>"$T/err")"; rc=$?
check "cannot tell: exit 2" [ "$rc" = 2 ]
check "cannot tell: nothing is created" bash -c "! grep -q 'pr create' '$FAKE_LOG'"
check "cannot tell: says so" bash -c "grep -q 'cannot tell' '$T/err'"

: > "$FAKE_LOG"
out="$(FAKE_PRECOMMIT_RC=1 "$T/s/pr-open.sh" gleipnir --base main --head my-branch --title t 2>"$T/err")"; rc=$?
check "pre-commit fails: exit 1" [ "$rc" = 1 ]
check "pre-commit fails: nothing is created" bash -c "! grep -q 'pr create' '$FAKE_LOG'"
check "pre-commit fails: says so" bash -c "grep -q 'pre-commit failed' '$T/err'"

: > "$FAKE_LOG"
out="$(PR_OPEN_PRECOMMIT=/nonexistent/pre-commit "$T/s/pr-open.sh" gleipnir --base main --head my-branch --title t 2>"$T/err")"; rc=$?
check "pre-commit missing: exit 2" [ "$rc" = 2 ]
check "pre-commit missing: nothing is created" bash -c "! grep -q 'pr create' '$FAKE_LOG'"
check "pre-commit missing: says how to install it" bash -c "grep -q 'pre-commit install' '$T/err'"

: > "$FAKE_LOG"
check "no repo: usage, exit 2, no call" bash -c "'$T/s/pr-open.sh' >/dev/null 2>&1; [ \$? = 2 ] && [ ! -s '$FAKE_LOG' ]"
exit "$fail"
