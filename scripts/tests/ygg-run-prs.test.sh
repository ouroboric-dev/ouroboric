#!/usr/bin/env bash
# Tests for ygg-run-prs.sh: phase 1, the leaf's pull request (BR-T03), and --after-merge, the umbrella's (BR-T04).   scripts/tests/ygg-run-prs.test.sh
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
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=protocol.file.allow GIT_CONFIG_VALUE_0=always # local submodules only
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
mkdir -p "$HOME"
g() { git -c user.name=t -c user.email=t@example.invalid "$@"; }

# The leaf odin: a bare remote named odin.git. The umbrella (PROJ) is a git repo with a bare remote of its own and the
# leaf as a submodule; the pin is the leaf's base commit. The run then landed two commits in the leaf and published
# documents and moved the pointer in the umbrella.
W="$T/work"; PROJ="$W/project"; LEAF="$PROJ/engine/odin"; REMOTE="$T/remote/odin.git"; UREMOTE="$T/remote/yggdrasil.git"
mkdir -p "$LEAF" "$T/remote"; git init -q --bare -b main "$REMOTE"; git init -q --bare -b main "$UREMOTE"
git -C "$LEAF" init -q -b main; git -C "$LEAF" remote add origin "$REMOTE"
echo a >"$LEAF/a.go"; printf "repos: []\n" >"$LEAF/.pre-commit-config.yaml"; g -C "$LEAF" add -A; g -C "$LEAF" commit -q -m base; git -C "$LEAF" push -q origin main
BASE="$(git -C "$LEAF" rev-parse HEAD)"
git -C "$PROJ" init -q -b main; git -C "$PROJ" remote add origin "$UREMOTE"
echo u >"$PROJ/README.md"; printf "repos: []\n" >"$PROJ/.pre-commit-config.yaml"; printf '.factory/\n' >"$PROJ/.gitignore"
g -C "$PROJ" submodule add -q "$REMOTE" engine/odin >/dev/null 2>&1; g -C "$PROJ" add -A; g -C "$PROJ" commit -q -m "the umbrella, pinning odin at its base" >/dev/null
git -C "$PROJ" push -q origin main; PINC="$(git -C "$PROJ" rev-parse HEAD)"
echo b >"$LEAF/b_test.go"; g -C "$LEAF" add -A; g -C "$LEAF" commit -q -m "test: the graph page needs no config"
echo c >"$LEAF/b.go"; g -C "$LEAF" add -A; g -C "$LEAF" commit -q -m "the graph page reads the pack from the run"
LANDED="$(git -C "$LEAF" rev-parse HEAD)"
CH=docs/2-engineering/changes/2026-12-19-graph-page; mkdir -p "$PROJ/$CH"
for f in proposal delta tasks; do echo "$f of the run" >"$PROJ/$CH/$f.md"; done
g -C "$PROJ" add -A; g -C "$PROJ" commit -q -m "Publish proposal's documents (run x, node proposal-docs)" >/dev/null
g -C "$PROJ" add engine/odin; g -C "$PROJ" commit -q -m "Move engine/odin to $LANDED (run x, node odin-t001-move)" >/dev/null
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

printf '#!/usr/bin/env bash\necho "as-bot $*" >>"%s/calls"\n[ "$1" = --read ] && shift\nshift\nexec "$@"\n' "$T" >"$T/as-bot"
mkdir -p "$T/ghbin"; printf '#!/usr/bin/env bash\ncat "%s/gh-state"\n' "$T" >"$T/ghbin/gh"; chmod +x "$T/ghbin/gh"
export PATH="$T/ghbin:$PATH"
printf '#!/usr/bin/env bash\necho "pr-open $*" >>"%s/calls"\nwhile [ $# -gt 0 ]; do [ "$1" = --body-file ] && cp "$2" "%s/body-copy"; shift; done\necho https://github.example/ouroboric-dev/odin/pull/7\n' "$T" "$T" >"$T/pr-open"
chmod +x "$T/as-bot" "$T/pr-open"
export AS_BOT="$T/as-bot" PR_OPEN="$T/pr-open"
# a fake pre-commit: logs its arguments, the folder it ran in and that folder's origin; fails while $T/pc-fail exists
printf '#!/usr/bin/env bash\necho "pre-commit $* in $(basename "$PWD")" >>"%s/pc-calls"\necho "origin $(git remote get-url origin 2>/dev/null)" >>"%s/pc-calls"\ngit ls-files -s | grep "^160000" >>"%s/pc-calls"\n[ ! -e "%s/pc-fail" ]\n' "$T" "$T" "$T" "$T" >"$T/pre-commit"
chmod +x "$T/pre-commit"; export PRE_COMMIT="$T/pre-commit"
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

prs --after-merge "$W"
check "after-merge before phase 1: exit 2, it says to run phase 1" bash -c '[ "$1" -eq 2 ] && grep -q "phase 1" "$2"' _ "$rc" "$T/err"

# --- a dry run pushes and opens nothing, and writes the body
prs --dry-run "$W"
check "dry run: exit 0" [ "$rc" -eq 0 ]
check "dry run: it names the repo and the branch" bash -c 'grep -q "odin" "$1" && grep -q "backlog/B-001-$2" "$1"' _ "$T/out" "$RID"
check "dry run: the body is written in the work folder" bash -c '[ -s "$1/pr-odin.md" ]' _ "$W"
check "dry run: no call, no branch on the remote" bash -c '[ ! -e "$1" ] && ! git -C "$2" rev-parse -q --verify "refs/heads/backlog/B-001-$3" >/dev/null' _ "$T/calls" "$REMOTE" "$RID"

# --- pre-commit runs on the changed files before anything is pushed
: >"$T/pc-calls"; : >"$T/pc-fail"
prs "$W"
check "lint failing: exit 2, it names pre-commit and says nothing was pushed" bash -c '[ "$1" -eq 2 ] && grep -q "pre-commit" "$2" && grep -q "nothing was pushed" "$2"' _ "$rc" "$T/err"
check "lint failing: no push, no pull request" bash -c '[ ! -e "$1" ] && ! git -C "$2" rev-parse -q --verify "refs/heads/backlog/B-001-$3" >/dev/null' _ "$T/calls" "$REMOTE" "$RID"
check "lint: it ran on the files the change touched" bash -c 'grep -q "b_test.go" "$1" && grep -q "b.go" "$1"' _ "$T/pc-calls"
check "lint: the copy has the leaf's origin, which tells the standards check which repo it is" grep -q -x -F "origin $REMOTE" "$T/pc-calls"
rm -f "$T/pc-fail"; : >"$T/pc-calls"
rm -f "$T/pc-calls"
prs --no-lint --dry-run "$W"
check "--no-lint: pre-commit does not run" bash -c '[ "$1" -eq 0 ] && [ ! -s "$2" ]' _ "$rc" "$T/pc-calls"
prs --dry-run "$W"
check "lint passing: a dry run exits 0" [ "$rc" -eq 0 ]
PRE_COMMIT=/nonexistent/pre-commit prs "$W"
check "no pre-commit installed: exit 2, it says how to go on" bash -c '[ "$1" -eq 2 ] && grep -q "pre-commit is not installed" "$2" && grep -q -- "--no-lint" "$2"' _ "$rc" "$T/err"
: >"$T/pc-calls"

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

# --- phase 2: --after-merge, the umbrella's pull request
: >"$T/calls"
echo '{"state":"OPEN","mergeCommit":null}' >"$T/gh-state"
prs --after-merge "$W"
check "after-merge: a pull request that is open: exit 2, it says OPEN and names the PR" bash -c '[ "$1" -eq 2 ] && grep -q OPEN "$2" && grep -q "pull/7" "$2"' _ "$rc" "$T/err"
check "after-merge: nothing was pushed to the umbrella" bash -c '[ "$(git -C "$1" rev-parse refs/heads/main)" = "$2" ] && [ "$(git -C "$1" branch --list | wc -l)" -eq 1 ]' _ "$UREMOTE" "$PINC"
echo "{\"state\":\"MERGED\",\"mergeCommit\":{\"oid\":\"$LANDED\"}}" >"$T/gh-state"
prs --after-merge "$W"
check "after-merge: a merge commit that is not on the leaf's main: exit 2" bash -c '[ "$1" -eq 2 ] && grep -q "not on" "$2"' _ "$rc" "$T/err"
# the squash merge: a commit on the remote's main with another id than the run's
git clone -q "$REMOTE" "$T/mr"; echo squashed >"$T/mr/squash.txt"; g -C "$T/mr" add -A; g -C "$T/mr" commit -q -m "squash: the graph page reads the pack (#7)"; git -C "$T/mr" push -q origin main
MERGED="$(git -C "$T/mr" rev-parse HEAD)"
echo "{\"state\":\"MERGED\",\"mergeCommit\":{\"oid\":\"$MERGED\"}}" >"$T/gh-state"
: >"$T/calls"
prs --after-merge --dry-run "$W"
check "after-merge dry run: exit 0, names the repo, the branch, the leaf's merge commit and the documents" bash -c '[ "$1" -eq 0 ] && grep -q yggdrasil "$2" && grep -q "backlog/B-001-$3" "$2" && grep -q "${4:0:12}" "$2" && grep -q "proposal.md" "$2"' _ "$rc" "$T/out" "$RID" "$MERGED"
check "after-merge dry run: nothing pushed, no pull request" bash -c '! grep -q "^pr-open" "$1" && [ "$(git -C "$2" branch --list | wc -l)" -eq 1 ]' _ "$T/calls" "$UREMOTE"
: >"$T/pc-fail"
prs --after-merge "$W"
check "after-merge lint failing: exit 2, the clone is back on main without the branch, so it can be run again" bash -c '[ "$1" -eq 2 ] && [ "$(git -C "$2" symbolic-ref --short HEAD)" = main ] && ! git -C "$2" rev-parse -q --verify "refs/heads/$3" >/dev/null' _ "$rc" "$PROJ" "backlog/B-001-$RID"
rm -f "$T/pc-fail"; : >"$T/pc-calls"
prs --after-merge "$W"
check "after-merge lint: the copy holds the pin, which the umbrella's standards check reads" grep -q "^160000 $MERGED 0.engine/odin$" "$T/pc-calls"
check "after-merge: exit 0 and the URL" bash -c '[ "$1" -eq 0 ] && grep -q "pull/7" "$2"' _ "$rc" "$T/out"
UB="refs/heads/backlog/B-001-$RID"
check "after-merge: the branch is on the umbrella's remote, one commit on its main" bash -c '[ "$(git -C "$1" rev-parse "$2^")" = "$3" ] && [ "$(git -C "$1" rev-parse refs/heads/main)" = "$3" ]' _ "$UREMOTE" "$UB" "$PINC"
check "after-merge: the pointer is the merged commit, not the run's" bash -c '[ "$(git -C "$1" ls-tree "$2" engine/odin | awk "{print \$3}")" = "$3" ]' _ "$UREMOTE" "$UB" "$MERGED"
check "after-merge: the run's documents are in the tree" bash -c 'for f in proposal delta tasks; do git -C "$1" cat-file -e "$2:$3/$f.md" || exit 1; done' _ "$UREMOTE" "$UB" "$CH"
check "after-merge: nothing else of the run came along" bash -c '[ "$(git -C "$1" diff --name-only "$3" "$2" | sort | tr "\n" " ")" = "${4}engine/odin " ]' _ "$UREMOTE" "$UB" "$PINC" "$(printf '%s ' "$CH/delta.md" "$CH/proposal.md" "$CH/tasks.md")"
check "after-merge: pr-open for the umbrella, base main" bash -c 'grep -q -F -- "pr-open yggdrasil --base main --head backlog/B-001-'"$RID"'" "$1"' _ "$T/calls"
check "after-merge: the fetches and the push went through as-bot" bash -c 'grep -q "^as-bot --read odin git " "$1" && grep -q "^as-bot --read yggdrasil git " "$1" && grep -q "^as-bot yggdrasil git " "$1" && grep -q "^as-bot --read odin gh pr view" "$1"' _ "$T/calls"
check "after-merge: the body names the leaf's PR, the merged commit and the documents" bash -c 'grep -q "odin/pull/7" "$1" && grep -q "${2:0:12}" "$1" && grep -q "proposal.md" "$1"' _ "$T/body-copy" "$MERGED"
check "after-merge: the body holds no local path" bash -c '! grep -q -F -e "/home/" -e "$2" "$1"' _ "$T/body-copy" "$T"
check "after-merge: umbrella-pr.txt records it" bash -c 'grep -q "yggdrasil https://github.example/ouroboric-dev/odin/pull/7 backlog/B-001-$2" "$1/umbrella-pr.txt"' _ "$W" "$RID"
prs --after-merge "$W"
check "after-merge: a second call: exit 2, already opened" bash -c '[ "$1" -eq 2 ] && grep -q already "$2"' _ "$rc" "$T/err"

# a machine with no git identity: the commit is made as "ygg", not refused
rm -f "$W/umbrella-pr.txt"; git -C "$PROJ" checkout -q main; git -C "$PROJ" branch -q -D "backlog/B-001-$RID"; git -C "$UREMOTE" update-ref -d "$UB"
run env -u GIT_AUTHOR_NAME -u GIT_AUTHOR_EMAIL -u GIT_COMMITTER_NAME -u GIT_COMMITTER_EMAIL "$S" --after-merge "$W"
check "after-merge with no git identity: exit 0, the commit is by ygg" bash -c '[ "$1" -eq 0 ] && [ "$(git -C "$2" log -1 --format=%an "$3")" = ygg ]' _ "$rc" "$UREMOTE" "$UB"

# --- main moved while the run ran: phase 2 applies the run's own changes, and takes nothing back
BL=docs/2-engineering/backlog.md
other() { rm -rf "$T/other"; git clone -q "$UREMOTE" "$T/other"; }
line() { sed -i "s/^$2\$/$3/" "$1/$BL"; }
# reset_run LINE TEXT: main holds a backlog; the run starts from a ref that main does not hold, then changes LINE.
reset_run() {
  rm -f "$W/umbrella-pr.txt"; : >"$T/calls"
  git -C "$PROJ" checkout -q -f main; git -C "$PROJ" branch -q -D "backlog/B-001-$RID" 2>/dev/null; git -C "$UREMOTE" update-ref -d "$UB"
  git -C "$UREMOTE" update-ref refs/heads/main "$PINC"; git -C "$PROJ" fetch -q origin main; git -C "$PROJ" reset -q --hard "$PINC"
  mkdir -p "$PROJ/docs/2-engineering"; seq -f 'line %g' 1 9 >"$PROJ/$BL"
  g -C "$PROJ" add -A; g -C "$PROJ" commit -q -m "the backlog"; git -C "$PROJ" push -q origin main
  echo pilot >"$PROJ/docs/pilot.md"; g -C "$PROJ" add -A; g -C "$PROJ" commit -q -m "a commit of the ref the run started from"
  g -C "$PROJ" commit -q --allow-empty -m "ygg-backlog-run: run this project as the root of its own tree"
  line "$PROJ" "line $1" "$2"; g -C "$PROJ" add -A; g -C "$PROJ" commit -q -m "Publish proposal's documents (run x, node proposal-docs)"
}
# main_adds LINE TEXT: another pull request merges into main while the run runs.
main_adds() { other; line "$T/other" "line $1" "$2"; g -C "$T/other" commit -q -am "merged meanwhile"; git -C "$T/other" push -q origin main; }

reset_run 2 "line 2 by the run"; main_adds 8 "line 8 merged meanwhile"
prs --after-merge "$W"
check "main moved: exit 0" [ "$rc" -eq 0 ]
check "main moved: what was merged meanwhile is kept, and the run's change is there" bash -c 'f="$(git -C "$1" show "$2:$3")"; grep -q "^line 2 by the run$" <<<"$f" && grep -q "^line 8 merged meanwhile$" <<<"$f"' _ "$UREMOTE" "$UB" "$BL"
check "main moved: a document of the ref the run started from does not come along" bash -c '! git -C "$1" cat-file -e "$2:docs/pilot.md" 2>/dev/null' _ "$UREMOTE" "$UB"

reset_run 5 "line 5 by the run"; main_adds 5 "line 5 merged meanwhile"
prs --after-merge "$W"
check "a clash with main: exit 2, it names the document" bash -c '[ "$1" -eq 2 ] && grep -q "backlog.md" "$2"' _ "$rc" "$T/err"
check "a clash with main: nothing pushed, no pull request" bash -c '! grep -q "^pr-open" "$1" && ! git -C "$2" rev-parse -q --verify "$3" >/dev/null' _ "$T/calls" "$UREMOTE" "$UB"
check "a clash with main: the clone is left clean, on main, without the branch" bash -c '[ "$(git -C "$1" symbolic-ref --short HEAD)" = main ] && [ -z "$(git -C "$1" status --porcelain --untracked-files=no --ignore-submodules)" ] && ! git -C "$1" rev-parse -q --verify "refs/heads/$2" >/dev/null' _ "$PROJ" "backlog/B-001-$RID"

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
