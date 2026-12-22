#!/usr/bin/env bash
# Tests for ygg-smoke-review-loop.sh (change review-loop, RL-T12).   scripts/tests/ygg-smoke-review-loop.test.sh
# A stub `ygg` stands in for the factory and its engine: it writes the run folder, the ledger, the gate files, the
# features file, the transcripts and the API leaf that a run, an approval and a rejection leave, with the faults a case
# asks for. It is a fake engine too: its run waits for the script to stop the database, as a stub `podman` records
# it, and stops at check-unavailable only then. A stub `oasdiff` is the host's. No model, no engine, no network, no
# money. The test's folder is left in TMPDIR.
# SHARD=<name>[,<name>…] runs only that section; unset runs all. A selection matching nothing fails at the end.
# Sections: good faults refusals fixtures.
# shellcheck disable=SC2329,SC2016 # check calls has and hasnt by name; the $ in the patterns is literal
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# The whole test runs under env -i, with PATH, HOME and GOPATH in its own folder (hermetic.sh).
# shellcheck source-path=SCRIPTDIR source=hermetic.sh
. "$HERE/hermetic.sh"
HERMETIC_TOOLS="git jq python3" hermetic_enter "$@"
S="$(cd "$HERE/.." && pwd)"
F="$S/testdata/smoke-review-loop"
fail=0
SHARD_MATCHED=0
shard() { # NAME: true when SHARD is unset or names NAME; a match is recorded for the no-match failure at the end
  [ -z "${SHARD:-}" ] && return 0
  case ",$SHARD," in *",$1,"*) SHARD_MATCHED=1; return 0 ;; *) return 1 ;; esac
}
check() {
  local d="$1"; shift
  if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/out"; fi
}
# Each case has a folder of its own: nothing of an earlier case is reset or reused.
new_case() {
  C="$(mktemp -d "$T/case.XXXXXX")"; mkdir -p "$C/it"
  printf 'sandbox:\n  engine: unix://%s/engine.sock\n' "$C" >"$C/it/factory.yaml"
  export FAKE_ARGS_LOG="$C/args" FAKE_ENGINE="$C/engine"; : >"$C/args"; mkdir -p "$C/engine"; : >"$C/engine/calls"
}
run() {
  hermetic_path_ok "$PATH" || { echo "FAIL the test's PATH leaves its folder: $PATH"; exit 3; }
  "$@" >"$T/out" 2>&1; rc=$?
}
smoke() { run "$S/ygg-smoke-review-loop.sh" --folder "$C/it" --yggdrasil "$T/umbrella" --any-ygg "$@"; }
has() { grep -q -F -- "$1" "$T/out"; }
hasnt() { ! grep -q -F -- "$1" "$T/out"; }
passes() { grep -q -E -- "^PASS  .*$1" "$T/out"; }
fails() { grep -q -E -- "^FAIL  .*$1" "$T/out"; }
calls() { [ "$(grep -c "^$1 " "$C/args")" -eq "$2" ]; }
engine() { grep -q -F -- "$1" "$C/engine/calls"; }
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export YGG_ENGINE_CHECK=0 # the engine environment has its own test (ygg-engine.test.sh), and one case here
export YGG_SMOKE_POLL=0.1 # the script looks at the ledger ten times a second here

# A made-up umbrella: the files the script looks for.
U="$T/umbrella"
mkdir -p "$U/voluspa/software" "$U/midgard-react/testdata/design-input" "$U/helheim-go" "$U/niflheim-local" "$U/odin"
printf 'name: software\n' >"$U/voluspa/software/pack.yaml"
printf 'nodes:\n  - id: contract-gate\n    gate: pointer-contract\n' >"$U/voluspa/software/graph.yaml"
printf 'name: midgard-react\n' >"$U/midgard-react/pack.yaml"
printf 'name: helheim-go\nchecks:\n  integration: [/opt/ygg/checks/go-integration.sh]\n' >"$U/helheim-go/pack.yaml"
printf 'name: niflheim-local\nservices:\n  postgres:\n    ports: [5432]\n' >"$U/niflheim-local/pack.yaml"
printf '{"$comment": "Example Studio design tokens."}\n' >"$U/midgard-react/testdata/design-input/tokens.json"

# The stub engine, first on PATH: the sandbox of the run's API leaf is the compose project of the container that the
# ledger names, and its database is one container. A stop is recorded in FAKE_ENGINE/stopped, which the stub ygg
# waits for. FAKE_NO_DB: the sandbox has no database container. FAKE_OTHER_RUN: the container is of another run's
# sandbox. The stub oasdiff is never run: the script only asks whether the host has one.
mkdir -p "$T/stubs"
cat >"$T/stubs/podman" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$FAKE_ENGINE/calls"
project=ygg20261208000001aaaaaareposapi0a1b2c3d
[ -z "${FAKE_OTHER_RUN:-}" ] || project=ygg20261207000009bbbbbbreposapi0a1b2c3d
case "$1" in
  inspect) [ "${!#}" = abcdef012345 ] || { echo "Error: no such object" >&2; exit 125; }; echo "$project" ;;
  ps)
    case "$*" in
      *"label=com.docker.compose.project=$project"*"label=com.docker.compose.service=postgres"*) [ -n "${FAKE_NO_DB:-}" ] || echo dbdbdbdbdbdb ;;
    esac ;;
  stop) echo "${!#}" >"$FAKE_ENGINE/stopped"; echo "${!#}" ;;
  *) exit 125 ;;
esac
EOF
printf '#!/bin/sh\nexit 0\n' >"$T/stubs/oasdiff"
chmod +x "$T/stubs/podman" "$T/stubs/oasdiff"
export PATH="$T/stubs:$PATH"

# The stub ygg. `run` leaves a run of four tasks. studio-T001: each reviewer raises a finding in attempt 1, and
# attempt 2 closes them. studio-T002: its move adds GET /api/version, and the contract gate passes by itself.
# studio-T003: after the implementer's session it waits for the database to be stopped; then the check integration
# does not run, twice, and the run stops (exit 3). `approve` is refused (exit 2). `reject` runs the checks and the
# reviewers, then studio-T004, and ends done.
# FAKE_ONE_REVIEW: only the first reviewer looks at attempt 1. FAKE_PROMPT_LACKS: the second prompt lacks a finding.
# FAKE_THREE_ATTEMPTS: studio-T001 takes three attempts. FAKE_NOT_IN_SPEC: the contract gate stops the run.
# FAKE_EXTRA_OPERATION: the gate file lists one more operation. FAKE_LEAF_LACKS: the leaf's contract has no /api/version.
# FAKE_CHECK_ONCE: the check is asked once. FAKE_ATTEMPT_USED: the unanswered check is a finding and a second
# attempt starts. FAKE_BLOCKED: the escalation gives the task up and the run goes on (exit 5). FAKE_APPROVE_OK: the
# approval is taken. FAKE_IMPLEMENTER_AGAIN: the rejection runs the implementer. FAKE_REASON_READ: a reviewer is
# told the reason. FAKE_REJECT_RC: the exit code of the rejection. FAKE_DNS_FAULT: a check of studio-T001 meets a
# service that does not answer, once.
cat >"$T/bin/fake-ygg" <<'EOF'
#!/usr/bin/env bash
case "${1:-} ${2:-}" in
  "run resume"|"run approve"|"run reject"|"run retry"|"run review"|"run grade"|"run score"|"run record"|"run report"|"view status"|"view metrics"|"view board") v="$2"; shift 2; set -- "$v" "$@" ;;
  "project init") shift 2; set -- starter "$@" ;;
  "library pin") shift 2; set -- pin "$@" ;;
esac
set -eu
echo "$*" >>"$FAKE_ARGS_LOG"
cmd="$1"
case "$cmd" in run | approve | reject) ;; *) echo "built"; exit 0 ;; esac
proj='' pos=() reason=''
shift
while [ $# -gt 0 ]; do
  case "$1" in
    --project) proj="$2"; shift 2 ;;
    --reason) reason="$2"; shift 2 ;;
    --*) shift 2 ;;
    *) pos+=("$1"); shift ;;
  esac
done
id=20261208-000001-aaaaaa
R="$proj/.factory/runs/$id"
L="$R/ledger.jsonl"
ev() { # ev EVENT NODE ATTEMPT RESULT [NOTE [EXTRA]]: one ledger line
  local x="${6:-}"
  [ -n "$x" ] || x='{}'
  jq -cn --arg e "$1" --arg n "$2" --argjson a "$3" --arg r "$4" --arg o "${5:-}" --argjson x "$x" \
    '{event: $e, "ygg.node.id": $n, "ygg.attempt": $a, "ygg.result": $r, "ygg.note": $o} + $x | with_entries(select(.value != ""))' >>"$L"
}
session() { # session NODE ATTEMPT ROLE PROMPT: a session's two ledger lines and its transcript
  ev node_started "$1" "$2" "" "" "{\"gen_ai.agent.name\": \"$3\"}"
  jq -n --arg p "$4" '{prompt: $p}' >"$R/transcripts/$1-$2.json"
  ev node_finished "$1" "$2" "" "" "{\"gen_ai.agent.name\": \"$3\"}"
}
ladder() { # ladder NODE ATTEMPT [LAST]: the checks pass, up to LAST
  local c
  for c in static unit tdd contract deps security authz integration; do
    ev check_result "$1" "$2" "$c: exit 0"
    [ "$c" != "${3:-}" ] || break
  done
}
finding() { # finding NODE ATTEMPT EVENT REVIEWER
  ev "$3" "$1" "$2" "" "internal/version/version.go:4: $4 holds it" "{\"ygg.finding.id\": \"$4-1\", \"ygg.finding.source\": \"$4\", \"ygg.finding.severity\": \"major\", \"ygg.finding.origin\": \"review\"}"
}
reviewers="spec-compliance simplicity quality"
features() { # features STATUS...: the four tasks
  jq -n --args '{tasks: [$ARGS.positional | to_entries[] | {id: "studio-T00\(.key + 1)", status: .value}]}' "$@" >"$proj/.factory/features.json"
}
gate() { # gate NODE DECISION [LINE...]: a gate that passed by itself, with its file
  local n="$1" d="$2"; shift 2
  { printf '# Approval point %s\n\n- Run: %s\n- Decision: %s\n\n## Contract evidence\n\n' "$n" "$id" "$d"; printf '%s\n' "$@"; } >"$R/gates/$n-1.md"
}
rest() { # rest NODE: the nodes of a task after its loop, with a contract gate that has nothing to judge
  ev pointer_contract_checked "$1-contract-gate" 1 "no contract file changed" "" '{"ygg.verdict": "pass"}'
  ev gate_auto_passed "$1-contract-gate" 1 ""
  ev task_done "" 0 "" "$1"
}
quiet() { # quiet NODE: a loop that passes in one attempt
  ev loop_attempt "$1" 1 "attempt 1 of 3 starts with 0 finding(s) open"
  session "$1" 1 implementer "# Implement"
  ladder "$1" 1
  local r
  for r in $reviewers; do session "$1-$r" 1 reviewer "# Review"; done
  ev loop_attempt "$1" 1 passed
}
n3=studio-t003-implement
if [ "$cmd" = run ]; then
  mkdir -p "$R/transcripts" "$R/gates" "$proj/repos/api"
  : >"$L"
  ev run_started "" 0 ""
  # studio-T001: the three reviewers.
  n=studio-t001-implement
  ev loop_attempt "$n" 1 "attempt 1 of 3 starts with 0 finding(s) open"
  session "$n" 1 implementer "# Implement"
  if [ -n "${FAKE_DNS_FAULT:-}" ]; then
    ladder "$n" 1 security
    ev check_result "$n" 1 "integration: exit status 1" "a service did not answer: postgres at postgres:5432 did not answer in 60s, before the tests; the check judged nothing: no finding, no attempt"
    ev check_result "$n" 1 "integration: exit 0"
  else
    ladder "$n" 1
  fi
  open="$reviewers"
  [ -z "${FAKE_ONE_REVIEW:-}" ] || open=spec-compliance
  for r in $open; do session "$n-$r" 1 reviewer "# Review"; finding "$n" 1 finding_raised "$r"; done
  ev loop_attempt "$n" 2 "attempt 2 of 3 starts with $(echo "$open" | wc -w) finding(s) open"
  told="$open"
  [ -z "${FAKE_PROMPT_LACKS:-}" ] || told="spec-compliance simplicity"
  prompt="# Implement

## Input: open_findings
"
  for r in $told; do prompt="$prompt
{\"id\": \"$r-1\", \"source\": \"$r\", \"status\": \"open\"}"; done
  session "$n" 2 implementer "$prompt"
  ladder "$n" 2
  last=2
  if [ -n "${FAKE_THREE_ATTEMPTS:-}" ]; then
    for r in $reviewers; do session "$n-$r" 2 reviewer "# Review"; done
    ev loop_attempt "$n" 3 "attempt 3 of 3 starts with 3 finding(s) open"
    session "$n" 3 implementer "# Implement"
    ladder "$n" 3
    last=3
  fi
  for r in $reviewers; do
    session "$n-$r" "$last" reviewer "# Review"
    case " $open " in *" $r "*) finding "$n" "$last" finding_closed "$r" ;; esac
  done
  ev loop_attempt "$n" "$last" passed
  rest studio-t001
  # studio-T002: the contract gate.
  quiet studio-t002-implement
  git -C "$proj/repos/api" init -q -b main
  path="  /api/version:"
  [ -z "${FAKE_LEAF_LACKS:-}" ] || path="  /status:"
  printf 'openapi: 3.1.0\npaths:\n  /api/healthz:\n    get: {}\n%s\n    get: {}\n' "$path" >"$proj/repos/api/openapi.yaml"
  git -C "$proj/repos/api" add openapi.yaml
  git -C "$proj/repos/api" -c user.name=ygg -c user.email=ygg@example.invalid commit -q -m "the leaf"
  g=studio-t002-contract-gate
  if [ -n "${FAKE_NOT_IN_SPEC:-}" ]; then
    ev pointer_contract_checked "$g" 1 "repos/api/openapi.yaml: changes a contract that [repos/web] read by extracted edges; not in the approved spec: no oasdiff on the host to report whether the change breaks a client" "" '{"ygg.verdict": "fail"}'
    gate "$g" "stopped for a decision" "- Verdict: fail" "- In the approved spec: no: no oasdiff on the host to report whether the change breaks a client"
    ev gate_pending "$g" 1 ""
    features "done" todo todo todo
    echo "Run $id stopped at approval point $g."
    exit 3
  fi
  ev pointer_contract_checked "$g" 1 "repos/api/openapi.yaml: changes a contract that [repos/web] read by extracted edges; in the approved spec: the contract text of task studio-T002 holds the 1 operation(s) the move adds (GET /api/version (repos/api/openapi.yaml)), the move removes none and oasdiff reports no breaking change" "" '{"ygg.verdict": "fail"}'
  more=()
  [ -z "${FAKE_EXTRA_OPERATION:-}" ] || more=("- Operation added: POST /api/version (repos/api/openapi.yaml)")
  gate "$g" "passed automatically" "- Verdict: fail" \
    "- In the approved spec: yes: the contract text of task studio-T002 holds every operation the move adds, the move removes none and oasdiff reports no breaking change" \
    "- Operation added: GET /api/version (repos/api/openapi.yaml)" ${more[@]+"${more[@]}"}
  ev gate_auto_passed "$g" 1 ""
  ev task_done "" 0 "" studio-t002
  # studio-T003: the check with no service. The fake engine waits for the script to stop the database.
  ev loop_attempt "$n3" 1 "attempt 1 of 3 starts with 0 finding(s) open"
  ev node_started "$n3" 1 "" "" '{"gen_ai.agent.name": "implementer"}'
  ev sandbox_up "" 0 "" "repos/api: container abcdef012345"
  jq -n '{prompt: "# Implement"}' >"$R/transcripts/$n3-1.json"
  ev node_finished "$n3" 1 "" "" '{"gen_ai.agent.name": "implementer"}'
  for _ in $(seq 1 50); do [ ! -e "$FAKE_ENGINE/stopped" ] || break; sleep 0.1; done
  if [ ! -e "$FAKE_ENGINE/stopped" ]; then
    # The database answers: the task and the rest of the run pass.
    ladder "$n3" 1
    for r in $reviewers; do session "$n3-$r" 1 reviewer "# Review"; done
    ev loop_attempt "$n3" 1 passed
    rest studio-t003
    quiet studio-t004-implement
    rest studio-t004
    features "done" "done" "done" "done"
    echo "Run $id is done."
    exit 0
  fi
  ladder "$n3" 1 authz
  unanswered="a service did not answer: postgres at postgres:5432 did not answer in 60s, before the tests; the check judged nothing: no finding, no attempt"
  if [ -n "${FAKE_ATTEMPT_USED:-}" ]; then
    ev check_result "$n3" 1 "integration: exit status 1"
    ev finding_raised "$n3" 1 "" "logs/$n3-1-integration.log:1: postgres did not answer" '{"ygg.finding.id": "check-integration-1", "ygg.finding.source": "integration", "ygg.finding.origin": "check"}'
    ev loop_attempt "$n3" 2 "attempt 2 of 3 starts with 1 finding(s) open"
    ev escalation "$n3" 2 stopped "agent-failure: the session has no answer left"
    echo "Run $id stopped at approval point $n3."
    features "done" "done" todo todo
    exit 3
  fi
  ev check_result "$n3" 1 "integration: exit status 1" "$unanswered"
  [ -n "${FAKE_CHECK_ONCE:-}" ] || ev check_result "$n3" 1 "integration: exit status 1" "$unanswered"
  if [ -n "${FAKE_BLOCKED:-}" ]; then
    ev escalation "$n3" 1 blocked "check-unavailable: check integration could not run"
    features "done" "done" blocked blocked
    echo "Run $id is done, with 2 task(s) given up."
    exit 5
  fi
  did="postgres at postgres:5432 did not answer in 60s, before the tests"
  ev escalation "$n3" 1 stopped "check-unavailable: check integration could not run, twice in attempt 1: $did"
  printf '# Escalation at loop %s (escalation)\n\n- Run: %s\n- Mode: unattended\n- Reason: check-unavailable\n\n## What happened\n\ncheck integration could not run, twice in attempt 1: %s\n\n## Findings still open\n\nNone.\n\n## Decide\n\nThe check integration could not run, twice in this attempt: a service that the sandbox gives it did not answer (%s). Nothing judged the work: no finding was raised, and no attempt was used.\n\nApproving is not offered: a check that did not run has passed nothing.\n' "$n3" "$id" "$did" "$did" >"$R/gates/$n3-1.md"
  ev gate_pending "$n3" 1 "" "escalation: check-unavailable"
  features "done" "done" todo todo
  echo "Run $id stopped at approval point $n3, which takes no approval."
  exit 3
fi
[ "${pos[0]}" = "$id" ] || { echo "ygg: no run ${pos[0]}" >&2; exit 2; }
[ "${pos[1]}" = "$n3" ] || { echo "ygg: run $id is waiting at $n3, not ${pos[1]}" >&2; exit 2; }
if [ "$cmd" = approve ]; then
  if [ -n "${FAKE_APPROVE_OK:-}" ]; then echo "Run $id is done."; exit 0; fi
  echo "ygg: loop $n3 stopped because its check integration could not run, and a check that did not run has passed nothing; when the service answers again, reject the stop to run the checks again" >&2
  exit 2
fi
# reject RUN GATE --reason TEXT
ev gate_rejected "$n3" 0 "" "$(jq -cn --arg r "$reason" '{reason: $r}')"
if [ -n "${FAKE_IMPLEMENTER_AGAIN:-}" ]; then
  ev loop_attempt "$n3" 2 "attempt 2 of 3 starts with 0 finding(s) open"
  session "$n3" 2 implementer "## Input: rejection

$reason"
fi
ladder "$n3" 1
told="# Review"
[ -z "${FAKE_REASON_READ:-}" ] || told="# Review

## Input: rejection

$reason"
for r in $reviewers; do session "$n3-$r" 1 reviewer "$told"; done
ev loop_attempt "$n3" 1 passed
rest studio-t003
quiet studio-t004-implement
rest studio-t004
features "done" "done" "done" "done"
echo "Run $id is done."
exit "${FAKE_REJECT_RC:-0}"
EOF
chmod +x "$T/bin/fake-ygg"
export YGG_CMD="$T/bin/fake-ygg"
printf '#!/bin/sh\necho 0.89.0\n' >"$T/bin/devcontainer"; chmod +x "$T/bin/devcontainer"

if shard good; then
# --- the three proofs on a run that behaves ---
new_case; smoke
check "a good proof: exit 0" [ "$rc" -eq 0 ]
check "a good proof: every check passed" has "smoke-review-loop: every check passed"
check "a good proof: no FAIL line" hasnt "FAIL  "
check "ygg ran once, was asked to approve once and to reject once" bash -c 'for c in run approve reject; do [ "$(grep -c "^$c " "$1")" -eq 1 ] || exit 1; done' _ "$C/args"
check "the reviewers: every check passed in attempt 1, and then each of the three looked" passes "the reviewers: in attempt 1 of studio-T001 every check passed and each of the three reviewers looked"
check "the reviewers: three findings in attempt 1, one of each reviewer" passes "the reviewers: each of the three raised one finding in attempt 1"
check "the reviewers: the second prompt holds the three findings" passes "the reviewers: the implementer's second prompt holds all three findings"
check "the reviewers: attempt 2 closes them and the loop passes" passes "the reviewers: attempt 2 closed the three findings and the loop passed in it"
check "the reviewers: two implementer sessions" passes "the reviewers: studio-T001 took two implementer sessions"
check "the contract: the move's operation is in the task's contract text" passes "the contract: Odin found the operation that studio-T002 adds, GET /api/version, in the task's contract text"
check "the contract: the gate passed by itself" passes "the contract: the gate studio-t002-contract-gate passed by itself, with no stop"
check "the contract: the gate file lists the operation, and no other" passes "the contract: the gate file lists GET /api/version as the one operation added"
check "the contract: the leaf's contract holds the path" passes "the contract: openapi.yaml on the API leaf's main holds /api/version"
check "the service: the script stopped the database of the leaf's sandbox" passes "the service: the database of the API leaf's sandbox was stopped"
check "the service: the run stopped for a person" passes "the service: ygg run stopped for a person \(exit 3"
check "the service: the check ran twice and judged nothing" passes "the service: the check integration of studio-T003 ran twice in attempt 1, and a service did not answer it"
check "the service: check-unavailable, no attempt and no finding" passes "the service: the loop stopped with check-unavailable in attempt 1, with no finding"
check "the service: the gate file says nothing judged the work" passes "the service: the gate file says that nothing judged the work"
check "the service: the approval is refused" passes "the service: ygg run approve is refused \(exit 2"
check "the service: the rejection ends the run done" passes "the service: ygg run reject ended the run done \(exit 0"
check "the service: after the rejection the checks and the reviewers ran, and no implementer" passes "the service: after the rejection the checks ran again and passed, the three reviewers looked, and no implementer's session started"
check "the service: the reason reached no session" passes "the service: no session of studio-T003 was told the reason"
check "the four tasks are done" passes "the run: studio-T001, studio-T002, studio-T003 and studio-T004 are done"
check "no other check met a service that did not answer" has "NOTE  0 other check(s) met a service that did not answer"
P="$(find "$C/it" -mindepth 2 -maxdepth 2 -type d -name project)"
W="$(dirname "$P")"
check "the run is of the software graph, with the brief and the design input" grep -q -F -- "run --project $P --config $W/factory.yaml --graph software --brief $F/brief.md --design $U/midgard-react/testdata/design-input" "$C/args"
check "the approval names the run and the loop" grep -q -E -- "^approve 20261208-000001-aaaaaa studio-t003-implement --project $P\$" "$C/args"
check "the rejection names the run, the loop and a reason" grep -q -E -- "^reject 20261208-000001-aaaaaa studio-t003-implement --reason .+ --project $P\$" "$C/args"
check "the engine was asked for the sandbox of the container that the ledger names" engine "abcdef012345"
check "the engine was asked for that sandbox's database" engine "ps -q --filter label=com.docker.compose.project=ygg20261208000001aaaaaareposapi0a1b2c3d --filter label=com.docker.compose.service=postgres"
check "the one container stopped is that database" bash -c '[ "$(grep -c "^stop " "$1")" -eq 1 ] && grep -q "^stop .*dbdbdbdbdbdb$" "$1"' _ "$C/engine/calls"
check "what was stopped is kept" grep -q "dbdbdbdbdbdb" "$W/fault.txt"
check "the project is Example Studio's" grep -q '^owner: example-studio$' "$P/umbrella.yaml"
check "the report is kept" grep -q '^PASS  ' "$W/report.txt"
check "the output of the run, the approval and the rejection is kept" bash -c '[ -s "$1/run.txt" ] && [ -s "$1/approve.txt" ] && [ -s "$1/reject.txt" ]' _ "$W"
check "every role is scripted" [ "$(grep -c "agent: scripted, model: none, options: { script: $F/script.yaml } }" "$W/factory.yaml")" -eq 5 ]
check "no other agent" bash -c '! grep -E "agent: (claude-code|opencode)" "$1"' _ "$W/factory.yaml"
check "the run is unattended and stops for a person at a loop that escalates" bash -c 'grep -q "^mode: unattended$" "$1" && grep -q "^  escalation: stop$" "$1"' _ "$W/factory.yaml"
check "the operator's engine" grep -q -F "engine: unix://$C/engine.sock" "$W/factory.yaml"
check "realms and graphs of the umbrella" grep -q -F "dir: $U/voluspa" "$W/factory.yaml"
check "the operator's factory.yaml is as it was" [ "$(wc -l <"$C/it/factory.yaml")" -eq 2 ]
check "no image is built unless asked" bash -c '! grep -q "^sandbox build" "$1"' _ "$C/args"

new_case; smoke --build
check "--build builds the images of the two build realms and of the runtime realm first" bash -c 'head -n 1 "$1" | grep -q "^sandbox build .*--realm helheim-go --realm midgard-react --realm niflheim-local$"' _ "$C/args"

fi

if shard faults; then
# --- each fault is a failed check ---
new_case; FAKE_ONE_REVIEW=1 smoke
check "a loop whose first reviewer alone looks: exit 1" [ "$rc" -eq 1 ]
check "a loop whose first reviewer alone looks fails" fails "each of the three reviewers looked"
check "and one finding is not three" fails "each of the three raised one finding in attempt 1"
new_case; FAKE_PROMPT_LACKS=1 smoke
check "a second prompt without one finding fails" fails "second prompt holds all three findings"
check "and the other checks of the reviewers pass" passes "each of the three raised one finding in attempt 1"
new_case; FAKE_THREE_ATTEMPTS=1 smoke
check "a task that takes three attempts fails" fails "attempt 2 closed the three findings and the loop passed in it"
check "and its three sessions are not two" fails "took two implementer sessions"
new_case; FAKE_NOT_IN_SPEC=1 smoke
check "a contract gate that stops: exit 1" [ "$rc" -eq 1 ]
check "a contract gate that stops fails" fails "passed by itself, with no stop"
check "and the operation was not found in the contract text" fails "in the task's contract text"
check "a stop that is not the loop's is neither approved nor rejected" bash -c '! grep -q -E "^(approve|reject) " "$1"' _ "$C/args"
check "and the script says so" has "NOTE  the approval and the rejection: not started"
new_case; FAKE_EXTRA_OPERATION=1 smoke
check "a gate file with one more operation fails" fails "as the one operation added"
new_case; FAKE_LEAF_LACKS=1 smoke
check "a leaf whose contract lacks the path fails" fails "holds /api/version"
new_case; FAKE_NO_DB=1 smoke
check "a sandbox with no database to stop: exit 1" [ "$rc" -eq 1 ]
check "a sandbox with no database to stop fails" fails "the database of the API leaf's sandbox was stopped"
check "and the run that then ends done fails" fails "ygg run stopped for a person \(exit 0"
check "and nothing was stopped" bash -c '! grep -q "^stop " "$1"' _ "$C/engine/calls"
new_case; FAKE_OTHER_RUN=1 smoke
check "a container of another run's sandbox is never stopped" bash -c '! grep -q "^stop " "$1"' _ "$C/engine/calls"
check "and the script says whose it is" has "not a sandbox of this run"
new_case; FAKE_CHECK_ONCE=1 smoke
check "a check asked once fails" fails "ran twice in attempt 1"
new_case; FAKE_ATTEMPT_USED=1 smoke
check "an unanswered check that became a finding and an attempt fails" fails "check-unavailable in attempt 1, with no finding"
check "and it is neither approved nor rejected" bash -c '! grep -q -E "^(approve|reject) " "$1"' _ "$C/args"
new_case; FAKE_BLOCKED=1 smoke
check "a task given up for it fails: the run does not stop" fails "ygg run stopped for a person \(exit 5"
new_case; FAKE_APPROVE_OK=1 smoke
check "an approval that is taken: exit 1" [ "$rc" -eq 1 ]
check "an approval that is taken fails" fails "ygg run approve is refused \(exit 0"
check "and nothing is rejected after it" calls reject 0
new_case; FAKE_IMPLEMENTER_AGAIN=1 smoke
check "a rejection that runs the implementer fails" fails "no implementer's session started"
new_case; FAKE_REASON_READ=1 smoke
check "a reason that a reviewer was told fails" fails "was told the reason"
new_case; FAKE_REJECT_RC=1 smoke
check "a rejection that fails is named with its exit code" fails "ygg run reject ended the run done \(exit 1"
new_case; FAKE_DNS_FAULT=1 smoke
check "a service that did not answer another check once: the proof still passes" [ "$rc" -eq 0 ]
check "and the script counts it" has "NOTE  1 other check(s) met a service that did not answer"

fi

if shard refusals; then
# --- refusals, before anything is made ---
made() { [ -n "$(find "$C/it" -maxdepth 1 -name 'smoke-review-loop-*')" ]; }
nothing_made() { ! made && [ ! -s "$C/args" ] && [ ! -s "$C/engine/calls" ]; }
# --- a grouped umbrella (realms/, libraries/, engine/): the config's realms folder is <umbrella>/realms
# shellcheck source-path=SCRIPTDIR source=grouped-umbrella.sh
. "$HERE/grouped-umbrella.sh"
mv "$T/umbrella" "$T/flat"; group_umbrella "$T/flat" "$T/umbrella"
new_case; smoke
check "grouped umbrella: exit 0" [ "$rc" -eq 0 ]
check "grouped umbrella: realms.dir is the realms folder" bash -c 'grep -rh -A1 "^realms:" "$1" --include="*factory.yaml" | grep -q -x -F "  dir: $2/realms"' _ "$C/it" "$T/umbrella"
check "grouped umbrella: graphs.dir is in libraries/" bash -c 'grep -rh -A1 "^graphs:" "$1" --include="*factory.yaml" | grep -q -F "dir: $2/libraries/voluspa"' _ "$C/it" "$T/umbrella"
mv "$T/umbrella" "$T/grouped"; mv "$T/flat" "$T/umbrella"

new_case; run "$S/ygg-smoke-review-loop.sh" --folder "$C/it" --yggdrasil "$T/umbrella"
check "a YGG_CMD of one file without build facts is refused: exit 2" [ "$rc" -eq 2 ]
check "and says why" has "no build facts"
check "and makes nothing" nothing_made
new_case; OLDPATH="$PATH"; mkdir -p "$C/stubs"; cp "$T/stubs/podman" "$C/stubs/"; export PATH="$C/stubs:$BASEPATH"
smoke
export PATH="$OLDPATH"
check "a host without oasdiff is refused: exit 2" [ "$rc" -eq 2 ]
check "and says what Odin needs it for" has "oasdiff is not installed: Odin asks the host's oasdiff"
check "and makes nothing" nothing_made
new_case; mkdir -p "$C/v"; cp -r "$U/voluspa" "$U/midgard-react" "$U/niflheim-local" "$U/odin" "$C/v/"
run "$S/ygg-smoke-review-loop.sh" --folder "$C/it" --yggdrasil "$C/v" --any-ygg
check "an umbrella without the Go realm is refused" [ "$rc" -eq 2 ]
check "and names it" has "helheim-go/pack.yaml"
check "and makes nothing" nothing_made
new_case; mkdir -p "$C/w"; cp -r "$U/voluspa" "$U/midgard-react" "$U/helheim-go" "$U/odin" "$C/w/"; mkdir -p "$C/w/niflheim-local"
printf 'name: niflheim-local\nservices:\n  s3:\n    ports: [8333]\n' >"$C/w/niflheim-local/pack.yaml"
run "$S/ygg-smoke-review-loop.sh" --folder "$C/it" --yggdrasil "$C/w" --any-ygg
check "a runtime realm with no service postgres is refused" [ "$rc" -eq 2 ]
check "and says which service is missing" has "names no service postgres"
check "and makes nothing" nothing_made
new_case; smoke --design "$C/absent"
check "a missing design input is refused" [ "$rc" -eq 2 ]
check "and makes nothing" nothing_made
new_case; smoke --nonsense
check "an unknown option is refused" [ "$rc" -eq 2 ]

# --- the engine check, against a stub engine that is not rootless ---
new_case
printf '#!/bin/sh\necho false\n' >"$C/podman"; chmod +x "$C/podman"
python3 -I -c 'import socket,sys; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1])' "$C/engine.sock"
OLDPATH="$PATH"; export PATH="$C:$PATH"
YGG_ENGINE_CHECK=1 smoke
export PATH="$OLDPATH"
check "an engine that is not rootless stops the smoke: exit 2" [ "$rc" -eq 2 ]
check "and says so" has "not rootless"
check "and makes nothing" bash -c '[ -z "$(find "$1/it" -maxdepth 1 -name "smoke-review-loop-*")" ] && [ ! -s "$1/args" ]' _ "$C"

fi

if shard fixtures; then
# --- the fixtures ---
steps() { awk -v k="  $1:" '$0 == k {on=1; next} on && /^  [a-z]/ {exit} on && /^    - / {n++} END {print n+0}' "$F/script.yaml"; }
check "the first task's implementer has two sessions" [ "$(steps studio-t001-implement)" -eq 2 ]
for r in spec-compliance simplicity quality; do
  check "its reviewer $r has two: the finding, then its close with proof" bash -c '[ "$2" -eq 2 ] && grep -A 12 "^  studio-t001-implement-$1:\$" "$3" | grep -q "\"status\": \"open\"" && grep -A 12 "^  studio-t001-implement-$1:\$" "$3" | grep -q "\"status\": \"fixed\", \"proof\": "' _ "$r" "$(steps "studio-t001-implement-$r")" "$F/script.yaml"
  check "the reviewer $r of the task with no service has one session: it looks once, after the rejection" [ "$(steps "studio-t003-implement-$r")" -eq 1 ]
done
check "the implementer of the task with no service has one session: a rejection must not run it" [ "$(steps studio-t003-implement)" -eq 1 ]
check "the second task's contract text gives the one operation GET /api/version" bash -c 'grep "\"id\": \"studio-T002\"" -A 6 "$1" | grep -q "\"contract\": \"openapi: 3.1.0.*paths:.n  /api/version:.n    get:"' _ "$F/script.yaml"
check "no other task has contract text" [ "$(grep -c '"contract": ' "$F/script.yaml")" -eq 1 ]
check "three tasks are in the API leaf and one in the web leaf" bash -c '[ "$(grep -c "\"layer\": \"repos/api\"" "$1")" -eq 3 ] && [ "$(grep -c "\"layer\": \"repos/web\"" "$1")" -eq 1 ]' _ "$F/script.yaml"
check "the spec names a leaf of each build realm, and the runtime realm" bash -c 'grep -q "\"realm\": \"helheim-go\"" "$1" && grep -q "\"realm\": \"midgard-react\"" "$1" && grep -q "\"runtime\": {\"realm\": \"niflheim-local\"" "$1"' _ "$F/script.yaml"
check "the scripted answers hold no real company's name" bash -c 'grep -q "Example Studio" "$1/script.yaml" && grep -q "Example Studio" "$1/brief.md"' _ "$F"
check "every scripted session is there" bash -c 'for k in design spec conformance ui-outline ui-recipes ui-screen-status plan reuse-review studio-t002-implement studio-t004-implement retro; do grep -q "^  $k:$" "$1" || exit 1; done' _ "$F/script.yaml"

fi

if [ -n "${SHARD:-}" ] && [ "$SHARD_MATCHED" -eq 0 ]; then echo "FAIL SHARD=$SHARD matches no section of this test"; fail=1; fi
hermetic_done
if [ "$fail" -ne 0 ]; then echo "ygg-smoke-review-loop.test: FAILED (the folder $T is left)"; exit 1; fi
echo "ygg-smoke-review-loop.test: ok"
