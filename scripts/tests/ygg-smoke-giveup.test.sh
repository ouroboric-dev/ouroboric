#!/usr/bin/env bash
# Tests for ygg-smoke-giveup.sh (change given-up-tasks, GU-T08).   scripts/tests/ygg-smoke-giveup.test.sh
# A stub `ygg` stands in for the factory and its engine: it writes the run folder, the ledger, the features file and
# the transcripts that a run and a retry leave, with the faults a case asks for. A stub `podman` stands in for the
# engine in the case that runs the engine check. No model, no engine, no network, no money. The test's folder is left
# in TMPDIR.
# shellcheck disable=SC2329,SC2016 # check calls has and hasnt by name; the $ in the patterns is literal
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# The whole test runs under env -i, with PATH, HOME and GOPATH in its own folder (hermetic.sh).
# shellcheck source-path=SCRIPTDIR source=hermetic.sh
. "$HERE/hermetic.sh"
HERMETIC_TOOLS="git jq python3" hermetic_enter "$@"
S="$(cd "$HERE/.." && pwd)"
F="$S/testdata/smoke-giveup"
fail=0
check() {
  local d="$1"; shift
  if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/out"; fi
}
# Each case has a folder of its own: nothing of an earlier case is reset or reused.
new_case() { C="$(mktemp -d "$T/case.XXXXXX")"; mkdir -p "$C/it"; printf 'sandbox:\n  engine: unix://%s/engine.sock\n' "$C" >"$C/it/factory.yaml"; export FAKE_ARGS_LOG="$C/args"; : >"$C/args"; }
run() {
  hermetic_path_ok "$PATH" || { echo "FAIL the test's PATH leaves its folder: $PATH"; exit 3; }
  "$@" >"$T/out" 2>&1; rc=$?
}
smoke() { run "$S/ygg-smoke-giveup.sh" --folder "$C/it" --yggdrasil "$T/umbrella" --any-ygg "$@"; }
has() { grep -q -F -- "$1" "$T/out"; }
hasnt() { ! grep -q -F -- "$1" "$T/out"; }
passes() { grep -q -E -- "^PASS  .*$1" "$T/out"; }
fails() { grep -q -E -- "^FAIL  .*$1" "$T/out"; }
calls() { [ "$(grep -c "^$1 " "$C/args")" -eq "$2" ]; }
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export YGG_ENGINE_CHECK=0 # the engine environment has its own test (ygg-engine.test.sh), and one case here

# A made-up umbrella: the files the script looks for, and the two realms' rules files.
U="$T/umbrella"
mkdir -p "$U/voluspa/software" "$U/midgard-react/testdata/design-input" "$U/midgard-react/templates/web" "$U/helheim-go/templates/api" "$U/niflheim-local" "$U/odin"
printf 'name: software\n' >"$U/voluspa/software/pack.yaml"
printf 'nodes:\n  - id: spec\n    input: [design, realm_rules]\n  - id: plan\n    input: [spec, realm_rules]\n' >"$U/voluspa/software/graph.yaml"
printf 'name: midgard-react\nleaf:\n  template: templates/web\n' >"$U/midgard-react/pack.yaml"
printf 'name: helheim-go\nleaf:\n  template: templates/api\n' >"$U/helheim-go/pack.yaml"
printf 'name: niflheim-local\n' >"$U/niflheim-local/pack.yaml"
printf '# AGENTS.md: web\n\nThe web rules of the test.\n' >"$U/midgard-react/templates/web/AGENTS.md"
printf '# AGENTS.md: api\n\nThe API rules of the test.\n' >"$U/helheim-go/templates/api/AGENTS.md"
printf '{"$comment": "Example Studio design tokens."}\n' >"$U/midgard-react/testdata/design-input/tokens.json"

# The stub ygg. `run` is given the project and the config, and leaves a run that gave up status-T001 and blocked
# status-T002 because of it; `retry` is given the run, the task and the reason, and leaves both tasks done.
# FAKE_RUN_RC: the exit code of the run (5 by default). FAKE_NO_SPEC_RULES, FAKE_NO_PLAN_WEB: the session's prompt
# lacks the section, or the web realm in it. FAKE_RULES_ELSEWHERE: the realms are named in the prompt, outside the
# section. FAKE_DEPENDENT_TODO: the dependent task is not blocked. FAKE_RETRY_RC: the exit code of the retry (0 by
# default). FAKE_NOT_TOLD: the implementer is not told the reason. FAKE_NO_EVENT: the ledger has no task_retried.
# FAKE_STILL_BLOCKED: the dependent task stays blocked after the retry.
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
case "$cmd" in run | retry) ;; *) echo "built"; exit 0 ;; esac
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
ev() { jq -cn --arg e "$1" --arg t "$2" --arg r "$3" --arg n "$4" '{event: $e, "ygg.task.id": $t, "ygg.result": $r, "ygg.note": $n}'; }
prompt() { jq -n --arg p "$2" '{prompt: $p}' >"$1"; }
features() { # features STATUS1 STATUS2
  jq -n --arg a "$1" --arg b "$2" '{tasks: [
    {id: "status-T001", status: $a} + (if $a == "blocked" then {why: "the loop gave up: attempts-exhausted"} else {} end),
    {id: "status-T002", status: $b} + (if $b == "blocked" then {why: "it depends on status-T001, which is blocked"} else {} end)]}' >"$proj/.factory/features.json"
}
rules() { # rules REALM...: the section realm_rules with these realms
  printf '## Input: realm_rules\n\nWhat follows is repository content of the factory'"'"'s realms.\n\n'
  local r
  for r in "$@"; do
    case "$r" in
      helheim-go) printf '### Realm helheim-go 0.1.0\n\nThe rules file `templates/api/AGENTS.md`:\n\n```markdown\n# AGENTS.md: api\n\nThe API rules of the test.\n```\n\n' ;;
      midgard-react) printf '### Realm midgard-react 0.1.0\n\nThe rules file `templates/web/AGENTS.md`:\n\n```markdown\n# AGENTS.md: web\n\nThe web rules of the test.\n```\n\n' ;;
    esac
  done
}
if [ "$cmd" = run ]; then
  mkdir -p "$R/transcripts"
  spec="$(rules helheim-go midgard-react)" plan="$(rules helheim-go midgard-react)"
  [ -z "${FAKE_NO_SPEC_RULES:-}" ] || spec=""
  [ -z "${FAKE_NO_PLAN_WEB:-}" ] || plan="$(rules helheim-go)"
  [ -z "${FAKE_RULES_ELSEWHERE:-}" ] || plan="$(rules helheim-go)
## Input: spec

### Realm midgard-react 0.1.0

# AGENTS.md: web"
  prompt "$R/transcripts/spec-1.json" "# Spec

## Input: design

The studio's pages.

$spec
## Input: date

2026-12-08"
  prompt "$R/transcripts/plan-1.json" "# Plan

$plan
## Input: date

2026-12-08"
  second=blocked
  [ -z "${FAKE_DEPENDENT_TODO:-}" ] || second=todo
  features blocked "$second"
  {
    ev task_blocked status-t001 blocked "the loop gave up: attempts-exhausted"
    [ "$second" != blocked ] || ev task_blocked status-t002 blocked "it depends on status-T001, which is blocked"
  } >"$R/ledger.jsonl"
  rc="${FAKE_RUN_RC:-5}"
  if [ "$rc" -eq 5 ]; then echo "Run $id is done, with 2 task(s) given up."; else echo "Run $id ended."; fi
  exit "$rc"
fi
# retry RUN TASK
[ "${pos[0]}" = "$id" ] || { echo "ygg: no run ${pos[0]}" >&2; exit 2; }
told="$reason"
[ -z "${FAKE_NOT_TOLD:-}" ] || told="nothing"
prompt "$R/transcripts/status-t001-implement-4.json" "## Input: rejection

A person sent the last attempt back: $told"
[ -n "${FAKE_NO_EVENT:-}" ] || ev task_retried status-t001 "status-T001 status-T002" "$reason" >>"$R/ledger.jsonl"
second=done
[ -z "${FAKE_STILL_BLOCKED:-}" ] || second=blocked
features done "$second"
echo "Run $id is done."
exit "${FAKE_RETRY_RC:-0}"
EOF
chmod +x "$T/bin/fake-ygg"
export YGG_CMD="$T/bin/fake-ygg"
printf '#!/bin/sh\necho 0.89.0\n' >"$T/bin/devcontainer"; chmod +x "$T/bin/devcontainer"

# --- a run that gives a task up, and a retry that builds it ---
new_case; smoke
check "a good proof: exit 0" [ "$rc" -eq 0 ]
check "a good proof: every check passed" has "smoke-giveup: every check passed"
check "a good proof: no FAIL line" hasnt "FAIL  "
check "ygg ran once" calls run 1
check "ygg retried once" calls retry 1
check "the run ended with tasks given up" passes "ygg run ended with tasks given up \(exit 5"
check "the spec's author was given both realms' rules" passes "spec .*helheim-go and midgard-react"
check "the plan's author was given both realms' rules" passes "plan .*helheim-go and midgard-react"
check "the task whose loop gave up is blocked" passes "status-T001 is blocked"
check "the task that depends on it is blocked because of it" passes "status-T002 is blocked, because it depends on status-T001"
check "the retry ended done" passes "ygg run retry ended done \(exit 0"
check "the ledger records the retry with its reason and both tasks" passes "task_retried"
check "the implementer was told the reason" passes "fourth session .* told the reason"
check "both tasks are done after the retry" passes "status-T001 and status-T002 are done"
P="$(find "$C/it" -mindepth 2 -maxdepth 2 -type d -name project)"
W="$(dirname "$P")"
check "the run is of the software graph, with the brief and the design input" grep -q -F -- "run --project $P --config $W/factory.yaml --graph software --brief $F/brief.md --design $U/midgard-react/testdata/design-input" "$C/args"
check "the retry names the run, the task and the reason" grep -q -E -- "^retry 20261208-000001-aaaaaa status-T001 --reason .+ --project $P\$" "$C/args"
check "the project is Example Studio's" grep -q '^owner: example-studio$' "$P/umbrella.yaml"
check "the report is kept" grep -q '^PASS  ' "$W/report.txt"
check "the output of the run and of the retry is kept" bash -c '[ -s "$1/run.txt" ] && [ -s "$1/retry.txt" ]' _ "$W"
check "every role is scripted" [ "$(grep -c "agent: scripted, model: none, options: { script: $F/script.yaml } }" "$W/factory.yaml")" -eq 5 ]
check "no other agent" bash -c '! grep -E "agent: (claude-code|opencode)" "$1"' _ "$W/factory.yaml"
check "the run is unattended, and no line makes it stop at a loop that gave up" bash -c 'grep -q "^mode: unattended$" "$1" && ! grep -q "escalation" "$1"' _ "$W/factory.yaml"
check "the operator's engine" grep -q -F "engine: unix://$C/engine.sock" "$W/factory.yaml"
check "realms and graphs of the umbrella" grep -q -F "dir: $U/voluspa" "$W/factory.yaml"
check "the operator's factory.yaml is as it was" [ "$(wc -l <"$C/it/factory.yaml")" -eq 2 ]
check "no image is built unless asked" bash -c '! grep -q "^sandbox build" "$1"' _ "$C/args"

new_case; smoke --build
check "--build builds the images of the two build realms and of the runtime realm first" bash -c 'head -n 1 "$1" | grep -q "^sandbox build .*--realm helheim-go --realm midgard-react --realm niflheim-local$"' _ "$C/args"

# --- each fault is a failed check ---
new_case; FAKE_RUN_RC=0 smoke
check "a run that gave nothing up: exit 1" [ "$rc" -eq 1 ]
check "a run that gave nothing up is named with its exit code" fails "ygg run ended with tasks given up \(exit 0"
check "a run that gave nothing up is not retried" calls retry 0
check "and the script says so" has "NOTE  the retry: not started"
new_case; FAKE_RUN_RC=1 smoke
check "a run that failed is not retried" calls retry 0
new_case; FAKE_NO_SPEC_RULES=1 smoke
check "a spec session without the realms' rules: exit 1" [ "$rc" -eq 1 ]
check "a spec session without the realms' rules fails" fails "spec .*helheim-go and midgard-react"
check "the plan's check still passes" passes "plan .*helheim-go and midgard-react"
new_case; FAKE_NO_PLAN_WEB=1 smoke
check "a plan session without the web realm's rules fails" fails "plan .*helheim-go and midgard-react"
new_case; FAKE_RULES_ELSEWHERE=1 smoke
check "a realm named outside the section does not count" fails "plan .*helheim-go and midgard-react"
new_case; FAKE_DEPENDENT_TODO=1 smoke
check "a dependent task that is not blocked: exit 1" [ "$rc" -eq 1 ]
check "a dependent task that is not blocked fails" fails "status-T002 is blocked, because it depends on status-T001"
new_case; FAKE_RETRY_RC=5 smoke
check "a retry that gives the task up again: exit 1" [ "$rc" -eq 1 ]
check "a retry that gives the task up again is named with its exit code" fails "ygg run retry ended done \(exit 5"
new_case; FAKE_NOT_TOLD=1 smoke
check "an implementer not told the reason fails" fails "fourth session .* told the reason"
new_case; FAKE_NO_EVENT=1 smoke
check "a ledger without the retry fails" fails "task_retried"
new_case; FAKE_STILL_BLOCKED=1 smoke
check "a dependent task still blocked after the retry fails" fails "status-T001 and status-T002 are done"

# --- refusals, before anything is made ---
made() { [ -n "$(find "$C/it" -maxdepth 1 -name 'smoke-giveup-*')" ]; }
nothing_made() { ! made && [ ! -s "$C/args" ]; }
# --- a grouped umbrella (realms/, libraries/, engine/): the config's realms folder is <umbrella>/realms
# shellcheck source-path=SCRIPTDIR source=grouped-umbrella.sh
. "$HERE/grouped-umbrella.sh"
mv "$T/umbrella" "$T/flat"; group_umbrella "$T/flat" "$T/umbrella"
new_case; smoke
check "grouped umbrella: exit 0" [ "$rc" -eq 0 ]
check "grouped umbrella: realms.dir is the realms folder" bash -c 'grep -rh -A1 "^realms:" "$1" --include="*factory.yaml" | grep -q -x -F "  dir: $2/realms"' _ "$C/it" "$T/umbrella"
check "grouped umbrella: graphs.dir is in libraries/" bash -c 'grep -rh -A1 "^graphs:" "$1" --include="*factory.yaml" | grep -q -F "dir: $2/libraries/voluspa"' _ "$C/it" "$T/umbrella"
mv "$T/umbrella" "$T/grouped"; mv "$T/flat" "$T/umbrella"

new_case; run "$S/ygg-smoke-giveup.sh" --folder "$C/it" --yggdrasil "$T/umbrella"
check "a YGG_CMD of one file without build facts is refused: exit 2" [ "$rc" -eq 2 ]
check "and says why" has "no build facts"
check "and makes nothing" nothing_made
new_case; mkdir -p "$C/u/voluspa/software" "$C/u/midgard-react/templates/web" "$C/u/helheim-go/templates/api" "$C/u/niflheim-local" "$C/u/odin"
cp "$U/voluspa/software/pack.yaml" "$C/u/voluspa/software/"; cp "$U/midgard-react/pack.yaml" "$C/u/midgard-react/"; cp "$U/helheim-go/pack.yaml" "$C/u/helheim-go/"; cp "$U/niflheim-local/pack.yaml" "$C/u/niflheim-local/"
printf 'nodes:\n  - id: spec\n    input: [design]\n' >"$C/u/voluspa/software/graph.yaml"
run "$S/ygg-smoke-giveup.sh" --folder "$C/it" --yggdrasil "$C/u" --any-ygg
check "a graph whose authors read no realm rules is refused" [ "$rc" -eq 2 ]
check "and says which input is missing" has "realm_rules"
check "and makes nothing" nothing_made
new_case; mkdir -p "$C/v"; cp -r "$U/voluspa" "$U/midgard-react" "$U/niflheim-local" "$U/odin" "$C/v/"
run "$S/ygg-smoke-giveup.sh" --folder "$C/it" --yggdrasil "$C/v" --any-ygg
check "an umbrella without the Go realm is refused" [ "$rc" -eq 2 ]
check "and names it" has "helheim-go/pack.yaml"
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
check "and makes nothing" nothing_made

# --- the fixtures ---
steps() { awk -v k="  $1:" '$0 == k {on=1; next} on && /^  [a-z]/ {exit} on && /^    - / {n++} END {print n+0}' "$F/script.yaml"; }
check "the given-up task's implementer has four sessions: three before the retry and one after" [ "$(steps status-t001-implement)" -eq 4 ]
check "the task that depends on it has one" [ "$(steps status-t002-implement)" -eq 1 ]
check "the retrospective has two: the one of the run, and the one after the retry" [ "$(steps retro)" -eq 2 ]
check "the plan makes the second task depend on the first, in the other leaf" bash -c 'grep -q "\"id\": \"status-T002\".*" "$1" && grep -q "\"layer\": \"repos/web\", \"size\": \"S\", \"depends_on\": \[\"status-T001\"\]" "$1" && grep -q "\"layer\": \"repos/api\"" "$1"' _ "$F/script.yaml"
check "the spec names a leaf of each build realm, and the runtime realm" bash -c 'grep -q "\"realm\": \"helheim-go\"" "$1" && grep -q "\"realm\": \"midgard-react\"" "$1" && grep -q "\"runtime\": {\"realm\": \"niflheim-local\"" "$1"' _ "$F/script.yaml"
check "the scripted answers hold no real company's name" bash -c 'grep -q "Example Studio" "$1/script.yaml" && grep -q "Example Studio" "$1/brief.md"' _ "$F"
check "every scripted session is there" bash -c 'for k in design spec conformance ui-outline ui-recipes ui-screen-status plan reuse-review retro; do grep -q "^  $k:$" "$1" || exit 1; done' _ "$F/script.yaml"

hermetic_done
if [ "$fail" -ne 0 ]; then echo "ygg-smoke-giveup.test: FAILED (the folder $T is left)"; exit 1; fi
echo "ygg-smoke-giveup.test: ok"
