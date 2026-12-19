#!/usr/bin/env bash
# Tests for ygg-run-prs.sh, phase 1: the leaf's pull request (backlog-run-flow BR-T03).   scripts/tests/ygg-run-prs.test.sh
# A made-up finished run (run.json, record.json, ledger) over a leaf with a local bare remote stands in for the real
# one; fake as-bot.sh and pr-open.sh log their calls (the first runs the command after the repo, the second prints a URL).
# shellcheck disable=SC2329,SC2016 # check calls the helpers by name; the $ in bash -c text is literal
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$HERE/../ygg-run-prs.sh"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || { sed 's/^/     | /' "$T/out"; sed 's/^/     ! /' "$T/err"; }; fi; }
run() { "$@" >"$T/out" 2>"$T/err"; rc=$?; }
has() { grep -q -F -- "$1" "$T/out"; }
errs() { grep -q -F -- "$1" "$T/err"; }
export HOME="$T/home" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME"
g() { git -c user.name=t -c user.email=t@example.invalid "$@"; }

# The leaf odin: a bare remote named odin.git, a checkout with a base commit and two landed ones.
W="$T/work"; PROJ="$W/clone/products/yggdrasil"; LEAF="$PROJ/engine/odin"; REMOTE="$T/remote/odin.git"
mkdir -p "$LEAF" "$T/remote"; git init -q --bare -b main "$REMOTE"
git -C "$LEAF" init -q -b main; git -C "$LEAF" remote add origin "$REMOTE"
echo a >"$LEAF/a.go"; g -C "$LEAF" add -A; g -C "$LEAF" commit -q -m base; git -C "$LEAF" push -q origin main
BASE="$(git -C "$LEAF" rev-parse HEAD)"
echo b >"$LEAF/b_test.go"; g -C "$LEAF" add -A; g -C "$LEAF" commit -q -m "test: the graph page needs no config"
echo c >"$LEAF/b.go"; g -C "$LEAF" add -A; g -C "$LEAF" commit -q -m "the graph page reads the pack from the run"
LANDED="$(git -C "$LEAF" rev-parse HEAD)"
printf '# Change request from backlog item B-001: the graph page needs a config\n\n## The backlog item\n\n### B-001: the graph page needs a config\n\n- **Problem:** it does.\n' >"$W/brief.md"

RID=20261219-000000-abc123
RUN="$PROJ/.factory/runs/$RID"; mkdir -p "$RUN"
mkrun() { # mkrun STATUS LANDED
  cat >"$RUN/run.json" <<EOJ
{"id":"$RID","status":"$1","leaves":{"engine/odin":{"branch":"ygg/$RID","base":"$BASE","landed":"$2","checked":[
 {"check":"static","commit":"$LANDED"},{"check":"unit","commit":"$LANDED"},{"check":"tdd","commit":"$LANDED"},
 {"check":"unit","commit":"deadbeef"}]}}}
EOJ
}
mkrun "done" "$LANDED"
cat >"$RUN/record.json" <<EOJ
{"status":"done","findings":{"raised_by_check":1,"raised_by_review":2,"closed":3,"overruled":0},
 "review":{"vetoes":{"n":0,"d":3}},
 "usage":{"in_tokens":7000,"out_tokens":700,"billed_usd":1.25,"estimated_usd":0,"sessions":7},
 "time":{"elapsed_ms":150000,"active_ms":120000},
 "tasks":[{"id":"odin-T001","title":"the graph page reads the pack","leaf":"engine/odin","status":"done","attempts":2}]}
EOJ
cat >"$RUN/ledger.jsonl" <<'EOJ'
{"event":"run_started","ygg.run.id":"x"}
{"event":"gate_pending","ygg.node.id":"odin-t001-land","ygg.note":"guardrail-change: the change touches guarded paths:\n  internal/guardrail/guardrail.go (the check that stops a change)"}
{"event":"gate_approved","ygg.node.id":"odin-t001-land","ygg.note":"{\"decisions\":[{\"id\":\"n\",\"text\":\"The check moves, the founder read it.\"}]}"}
{"event":"gate_pending","ygg.node.id":"other","ygg.note":"design: read the proposal"}
EOJ

printf '#!/usr/bin/env bash\necho "as-bot $*" >>"%s/calls"\nshift\nexec "$@"\n' "$T" >"$T/as-bot"
printf '#!/usr/bin/env bash\necho "pr-open $*" >>"%s/calls"\nwhile [ $# -gt 0 ]; do [ "$1" = --body-file ] && cp "$2" "%s/body-copy"; shift; done\necho https://github.example/ouroboric-dev/odin/pull/7\n' "$T" "$T" >"$T/pr-open"
chmod +x "$T/as-bot" "$T/pr-open"
export AS_BOT="$T/as-bot" PR_OPEN="$T/pr-open"
prs() { run "$S" "$@"; }

# --- refusals
prs
check "no folder: usage, exit 2" bash -c '[ "$1" -eq 2 ] && grep -q usage "$2"' _ "$rc" "$T/err"
prs "$T/absent"
check "a folder that is not a work folder: exit 2" [ "$rc" -eq 2 ]
mkrun failed "$LANDED"; prs "$W"
check "a run that is not done: exit 2, it says so" bash -c '[ "$1" -eq 2 ] && grep -q "not done" "$2"' _ "$rc" "$T/err"
mkrun "done" "$BASE"; prs "$W"
check "nothing landed: exit 2" bash -c '[ "$1" -eq 2 ] && grep -q "nothing landed" "$2"' _ "$rc" "$T/err"
mkrun "done" "$(git -C "$LEAF" rev-parse "$BASE^{tree}")"; prs "$W"
check "a landed id that is no commit of the leaf: exit 2" [ "$rc" -eq 2 ]
mkrun "done" "$LANDED"
check "...and nothing was pushed or opened" bash -c '[ ! -e "$1" ]' _ "$T/calls"

# --- a dry run pushes and opens nothing, and writes the body
prs --dry-run "$W"
check "dry run: exit 0" [ "$rc" -eq 0 ]
check "dry run: it names the repo and the branch" bash -c 'grep -q "odin" "$1" && grep -q "backlog/B-001-$2" "$1"' _ "$T/out" "$RID"
check "dry run: the body is written in the work folder" bash -c '[ -s "$1/pr-odin.md" ]' _ "$W"
check "dry run: no call, no branch on the remote" bash -c '[ ! -e "$1" ] && ! git -C "$2" rev-parse -q --verify "refs/heads/backlog/B-001-$3" >/dev/null' _ "$T/calls" "$REMOTE" "$RID"

# --- the real thing
prs "$W"
check "exit 0" [ "$rc" -eq 0 ]
check "the branch is on the remote at the landed commit" bash -c '[ "$(git -C "$1" rev-parse "refs/heads/backlog/B-001-$2")" = "$3" ]' _ "$REMOTE" "$RID" "$LANDED"
check "the remote's main did not move" bash -c '[ "$(git -C "$1" rev-parse refs/heads/main)" = "$2" ]' _ "$REMOTE" "$BASE"
check "the push went through as-bot, for the repo odin" bash -c 'grep -q "^as-bot odin git " "$1"' _ "$T/calls"
check "pr-open: repo, base main, the head, the title" bash -c 'grep -q -F -- "pr-open odin --base main --head backlog/B-001-'"$RID"' --title the graph page needs a config (B-001) --body-file" "$1"' _ "$T/calls"
check "the URL is printed" has "https://github.example/ouroboric-dev/odin/pull/7"
check "prs.txt records the leaf, repo, PR, branch and landed commit" bash -c 'grep -q -F "engine/odin odin https://github.example/ouroboric-dev/odin/pull/7 backlog/B-001-$2 $3" "$1/prs.txt"' _ "$W" "$RID" "$LANDED"
B="$T/body-copy"
check "body: the item and the run" bash -c 'grep -q "B-001" "$1" && grep -q "$2" "$1"' _ "$B" "$RID"
check "body: the commits of the change" bash -c 'grep -q "the graph page reads the pack from the run" "$1" && grep -q "the graph page needs no config" "$1"' _ "$B"
check "body: the checks at the landed commit, once each" bash -c 'grep -q -F "static, tdd, unit" "$1"' _ "$B"
check "body: the findings and the vetoes" bash -c 'grep -q -F "raised by checks 1" "$1" && grep -q -F "raised by reviewers 2" "$1" && grep -q -F "closed 3" "$1"' _ "$B"
check "body: the cost and the time" bash -c 'grep -q -F "1.25" "$1" && grep -q -F "7000" "$1" && grep -q -F "2 min active" "$1"' _ "$B"
check "body: the task and its attempts" bash -c 'grep -q "odin-T001" "$1" && grep -q "2 attempts" "$1"' _ "$B"
check "body: the guarded path stop, its paths and the founder's note" bash -c 'grep -q "internal/guardrail/guardrail.go" "$1" && grep -q "The check moves, the founder read it." "$1"' _ "$B"
check "body: a stop that is not a guardrail one is not there" bash -c '! grep -q "read the proposal" "$1"' _ "$B"
check "body: no local path" bash -c '! grep -q -F -e "/home/" -e "$2" "$1"' _ "$B" "$T"
check "body: the attribution line" bash -c 'grep -q "Generated with \[Claude Code\]" "$1"' _ "$B"
check "body: it says the pointer follows after the merge" bash -c 'grep -q -i "pointer" "$1"' _ "$B"
prs "$W"
check "a second call on the same folder: exit 2, already opened" bash -c '[ "$1" -eq 2 ] && grep -q "already" "$2"' _ "$rc" "$T/err"

# --- --base stacks on another branch
rm -f "$W/prs.txt" "$T/calls"; git -C "$REMOTE" update-ref -d "refs/heads/backlog/B-001-$RID"
prs --base backlog/B-000-earlier "$W"
check "--base: pr-open gets that base" bash -c 'grep -q -F -- "--base backlog/B-000-earlier" "$1"' _ "$T/calls"

# --- a leaf with no remote
rm -f "$W/prs.txt" "$T/calls"; git -C "$LEAF" remote remove origin
prs "$W"
check "a leaf with no origin: exit 2, nothing opened" bash -c '[ "$1" -eq 2 ] && grep -q origin "$2" && [ ! -e "$3" ]' _ "$rc" "$T/err" "$T/calls"

if [ "$fail" -ne 0 ]; then echo "ygg-run-prs.test: FAILED"; exit 1; fi
echo "ygg-run-prs.test: ok"
