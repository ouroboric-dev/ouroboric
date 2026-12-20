#!/usr/bin/env bash
# Tests for ygg-probe-services.sh (change review-loop, RL-T09 and RL-T11).   scripts/tests/ygg-probe-services.test.sh
# A stub `ygg` stands in for the factory and its engine: it writes the run folder a real run leaves, with the output of
# the probe commands beside the implementer's transcript and the ledger line of the integration check, with the answers
# a case asks for. A stub `podman` stands in for the engine in the case that runs the engine check. No model, no
# engine, no network, no money. The test's folder is left in TMPDIR.
# shellcheck disable=SC2329,SC2016 # check calls has and hasnt by name; the $ in the patterns is literal
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# The whole test runs under env -i, with PATH, HOME and GOPATH in its own folder (hermetic.sh).
# shellcheck source-path=SCRIPTDIR source=hermetic.sh
. "$HERE/hermetic.sh"
HERMETIC_TOOLS="git jq python3 sha256sum" hermetic_enter "$@"
S="$HERE/.."
F="$(cd "$S/testdata/probe-services" 2>/dev/null && pwd)" || F="$S/testdata/probe-services"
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
probe() { run "$S/ygg-probe-services.sh" --folder "$C/it" --yggdrasil "$T/umbrella" --any-ygg "$@"; }
has() { grep -q -F -- "$1" "$T/out"; }
hasnt() { ! grep -q -F -- "$1" "$T/out"; }
passes() { grep -q -E -- "^PASS  .*$1" "$T/out"; }
fails() { grep -q -E -- "^FAIL  .*$1" "$T/out"; }
answers() { grep -q -E -- "^ANSWER .*$1" "$T/out"; }
notes() { grep -q -E -- "^NOTE  .*$1" "$T/out"; }
runs() { [ "$(grep -c '^run ' "$C/args")" -eq "$1" ]; }
work() { find "$C/it" -mindepth 1 -maxdepth 1 -type d -name 'probe-services-*'; }
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export YGG_ENGINE_CHECK=0 # the engine environment has its own test (ygg-engine.test.sh), and one case here

# A made-up umbrella: the files the script looks for. Its Go realm needs the two services, its runtime realm has them.
U="$T/umbrella"
mkdir -p "$U/helheim-go" "$U/niflheim-local" "$U/odin" "$U/gleipnir/scripted"
printf 'name: helheim-go\nneeds: [postgres, s3]\n' >"$U/helheim-go/pack.yaml"
printf 'name: niflheim-local\nservices:\n  postgres:\n    ports: [5432]\n  s3:\n    ports: [8333]\n' >"$U/niflheim-local/pack.yaml"
printf 'package scripted\n' >"$U/gleipnir/scripted/scripted.go"

# The stub ygg. `run` is given the project and the config. It writes what a real run of the task leaves: the output of
# the session's four probe commands (the second to the fifth action of the scripted session) and the ledger's lines
# of the check ladder. FAKE_NO_PROBE: the session's commands left no output. FAKE_NO_NAME: the database's name is not
# found. FAKE_NO_STORE_TCP: no connection to the store. FAKE_QUERY_SKIP: the test passed because it skipped itself.
# FAKE_QUERY_FAIL: the test failed. FAKE_NO_INTEGRATION: the ladder did not reach the integration check.
# FAKE_INTEGRATION_RC: that check's exit. FAKE_LOOP: the resolver loop ran, with two lost lookups, and the store was
# asked once more after it. FAKE_RUN_RC: the run's exit.
cat >"$T/bin/fake-ygg" <<'EOF'
#!/usr/bin/env bash
set -eu
echo "$*" >>"$FAKE_ARGS_LOG"
[ "$1" = run ] || { echo "built"; exit 0; }
proj=''
while [ $# -gt 0 ]; do case "$1" in --project) proj="$2" ;; esac; shift; done
id=20261208-000001-aaaaaa
R="$proj/.factory/runs/$id"
node=version-t001-implement
mkdir -p "$R/logs" "$R/transcripts"
log() { echo "$R/transcripts/$node-1-run-$1.log"; }
if [ -z "${FAKE_NO_PROBE:-}" ]; then
  {
    if [ -n "${FAKE_NO_NAME:-}" ]; then
      echo "probe session lookup postgres: FAIL lookup postgres on 10.89.0.1:53: no such host (12 ms)"
      echo "probe session tcp postgres:5432: FAIL dial tcp: lookup postgres on 10.89.0.1:53: no such host"
    else
      echo "probe session lookup postgres: ok [10.89.0.3] (2 ms)"
      echo "probe session tcp postgres:5432: ok (1 ms)"
    fi
    echo "probe session lookup s3: ok [10.89.0.2] (1 ms)"
    if [ -n "${FAKE_NO_STORE_TCP:-}" ]; then
      echo "probe session tcp s3:8333: FAIL dial tcp 10.89.0.2:8333: connect: connection refused"
      echo "probe session http s3:8333: FAIL Get \"http://s3:8333/\": dial tcp 10.89.0.2:8333: connect: connection refused"
    else
      echo "probe session tcp s3:8333: ok (1 ms)"
      echo "probe session http s3:8333: ok status 403"
    fi
  } >"$(log 2)"
  {
    echo "=== RUN   TestTheStoreMigratesAndAnswersQueries"
    if [ -n "${FAKE_QUERY_SKIP:-}" ]; then
      echo "--- SKIP: TestTheStoreMigratesAndAnswersQueries (0.00s)"; echo "probe session query: go test exit 0"
    elif [ -n "${FAKE_QUERY_FAIL:-}" ]; then
      echo "--- FAIL: TestTheStoreMigratesAndAnswersQueries (5.00s)"; echo "probe session query: go test exit 1"
    else
      echo "--- PASS: TestTheStoreMigratesAndAnswersQueries (0.21s)"; echo "probe session query: go test exit 0"
    fi
  } >"$(log 3)"
  printf '== /etc/resolv.conf\nsearch dns.podman\nnameserver 10.89.0.1\n== /etc/hosts\n127.0.0.1 localhost\n' >"$(log 4)"
  if [ -n "${FAKE_LOOP:-}" ]; then
    {
      echo "probe session resolver: started 2026-12-08T20:50:20Z, each name once a second for 600 s"
      echo "probe session resolver postgres at 2m11s: FAIL lookup postgres on 10.89.0.1:53: read udp: i/o timeout (10004 ms)"
      echo "probe session resolver s3 at 4m2s: slow (2031 ms)"
      echo "probe session resolver postgres: 600 lookups in 600 s, 1 failed, 0 slower than 1 s, slowest 10004 ms"
      echo "probe session resolver s3: 600 lookups in 600 s, 0 failed, 1 slower than 1 s, slowest 2031 ms"
      echo "probe session store after the loop: ok status 200 (3 ms)"
    } >"$(log 5)"
  else
    echo "probe session resolver: skipped (0 seconds)" >"$(log 5)"
  fi
fi
{
  printf '{"event":"check_result","ygg.node.id":"%s","ygg.attempt":1,"ygg.result":"static: exit 0"}\n' "$node"
  [ -n "${FAKE_NO_INTEGRATION:-}" ] ||
    printf '{"event":"check_result","ygg.node.id":"%s","ygg.attempt":1,"ygg.result":"integration: exit %s"}\n' "$node" "${FAKE_INTEGRATION_RC:-0}"
} >"$R/ledger.jsonl"
echo "Run $id is done."
exit "${FAKE_RUN_RC:-0}"
EOF
chmod +x "$T/bin/fake-ygg"
export YGG_CMD="$T/bin/fake-ygg"
printf '#!/bin/sh\necho 0.89.0\n' >"$T/bin/devcontainer"; chmod +x "$T/bin/devcontainer"

# --- a run whose session reaches both services ---
new_case; probe
check "a good run: exit 0" [ "$rc" -eq 0 ]
check "a good run: the probe ran" has "probe-services: the probe ran"
check "a good run: no FAIL line" hasnt "FAIL  "
check "ygg ran once" runs 1
check "the session ran the probe, and the line names the run and the session" passes "implementer's session ran the probe .*run 20261208-000001-aaaaaa, version-t001-implement, attempt 1"
check "the probe's lines are printed: the database's name" answers "probe session lookup postgres: ok \[10.89.0.3\]"
check "the probe's lines are printed: the connection to the database" answers "probe session tcp postgres:5432: ok"
check "the probe's lines are printed: the store's HTTP answer" answers "probe session http s3:8333: ok status 403"
check "the query's exit is printed" answers "probe session query: go test exit 0"
check "the integration check is printed, with its attempt" answers "check integration, .*attempt 1: integration: exit 0"
check "the answer: both are reached" answers "reaches the database .*: yes; the store .*: yes"
check "the run's exit is a note" notes "ygg run ended with exit 0"
check "no line of a resolver loop that did not run" hasnt "lookups in"
W="$(work)"
check "the report is kept" grep -q '^ANSWER the implementer' "$W/report.txt"
check "the probe's output is kept beside the report" [ "$(find "$W/probe" -name 'version-t001-implement-1-run-*.log' | wc -l)" -eq 4 ]
check "the resolver's settings are kept" grep -q '^nameserver ' "$W/probe/version-t001-implement-1-run-4.log"
check "the run used the project of Example Studio" grep -q '^owner: example-studio$' "$W/project/umbrella.yaml"
check "the run is of the probe's own graph" [ "$(grep -c -F -- "--graph $F/graph " "$C/args")" -eq 1 ]
check "the run is given no design input" bash -c '! grep -q -- "--design" "$1"' _ "$C/args"
check "the brief is the probe's" grep -q -F -- "--brief $F/brief.md" "$C/args"
check "every role is scripted, with the folder's copy of the answers" [ "$(grep -c -F "agent: scripted, model: none, options: { script: $W/script.yaml } }" "$W/factory.yaml")" -eq 5 ]
check "no other agent" bash -c '! grep -E "agent: (claude-code|opencode)" "$1"' _ "$W/factory.yaml"
check "the operator's engine" grep -q -F "engine: unix://$C/engine.sock" "$W/factory.yaml"
check "the realms of the umbrella" bash -c 'grep -A1 "^realms:" "$1" | grep -q -F "dir: $2"' _ "$W/factory.yaml" "$U"
check "the operator's factory.yaml is as it was" [ "$(wc -l <"$C/it/factory.yaml")" -eq 2 ]
check "no image is built unless asked" bash -c '! grep -q "^sandbox build" "$1"' _ "$C/args"
check "the resolver loop is off by default" grep -q -F 'if [ 0 -gt 0 ]; then go run .ygg-probe/probe.go session 0' "$W/script.yaml"
check "no placeholder is left in the answers" bash -c '! grep -q "@RESOLVE_SECONDS@" "$1"' _ "$W/script.yaml"

# --- a grouped umbrella: the config's realms folder is <umbrella>/realms
# shellcheck source-path=SCRIPTDIR source=grouped-umbrella.sh
. "$HERE/grouped-umbrella.sh"
mv "$U" "$T/flat"; group_umbrella "$T/flat" "$U"
new_case; probe
check "grouped umbrella: exit 0" [ "$rc" -eq 0 ]
W2="$(find "$C/it" -mindepth 1 -maxdepth 1 -name 'probe-services-*')"
check "grouped umbrella: realms.dir is the realms folder" bash -c 'grep -A1 "^realms:" "$1" | grep -q -x -F "  dir: $2/realms"' _ "$W2/factory.yaml" "$U"
mv "$U" "$T/grouped"; mv "$T/flat" "$U"

new_case; probe --build
check "--build builds the Go realm's images and the runtime realm's first" bash -c 'head -n 1 "$1" | grep -q "^sandbox build .*--realm helheim-go --realm niflheim-local"' _ "$C/args"

new_case; FAKE_LOOP=1 probe --resolve-seconds 600
check "the resolver loop: exit 0" [ "$rc" -eq 0 ]
W="$(work)"
check "the seconds are in the session's command" grep -q -F 'if [ 600 -gt 0 ]; then go run .ygg-probe/probe.go session 600' "$W/script.yaml"
check "the loop's start is printed" answers "probe session resolver: started 2026-12-08T20:50:20Z"
check "the loop's count of the database is printed" answers "probe session resolver postgres: 600 lookups in 600 s, 1 failed"
check "the loop's count of the store is printed" answers "probe session resolver s3: 600 lookups in 600 s, 0 failed, 1 slower"
check "the store's answer after the loop is printed" answers "probe session store after the loop: ok status 200"
check "the lost lookups are counted, with the file that has their times" notes "2 lookups failed or were slow; .*probe/version-t001-implement-1-run-5.log"

# --- what the session reaches is the answer, not a failure ---
new_case; FAKE_NO_NAME=1 probe
check "a name that is not found: exit 0, the probe ran" [ "$rc" -eq 0 ]
check "a name that is not found: the line is printed" answers "probe session lookup postgres: FAIL .*no such host"
check "a name that is not found: the database is not reached, the store is" answers "reaches the database .*: no; the store .*: yes"
new_case; FAKE_NO_STORE_TCP=1 probe
check "no connection to the store: the store is not reached, the database is" answers "reaches the database .*: yes; the store .*: no"
new_case; FAKE_QUERY_SKIP=1 probe
check "a test that skipped itself is no query: the database is not reached" answers "reaches the database .*: no; the store .*: yes"
new_case; FAKE_QUERY_FAIL=1 probe
check "a failed query: its exit is printed" answers "probe session query: go test exit 1"
check "a failed query: the database is not reached" answers "reaches the database .*: no"
new_case; FAKE_NO_INTEGRATION=1 probe
check "a ladder that did not reach the integration check: exit 0" [ "$rc" -eq 0 ]
check "and the report says so" answers "check integration, .*not reached"
new_case; FAKE_INTEGRATION_RC=1 probe
check "a failed integration check is printed as it is" answers "check integration, .*attempt 1: integration: exit 1"
new_case; FAKE_RUN_RC=5 probe
check "a run with a task given up: the probe ran, exit 0" [ "$rc" -eq 0 ]
check "and its exit is a note" notes "ygg run ended with exit 5"

# --- the probe did not run ---
new_case; FAKE_NO_PROBE=1 FAKE_RUN_RC=1 probe
check "no output of the probe: exit 1" [ "$rc" -eq 1 ]
check "no output of the probe: the check fails" fails "implementer's session ran the probe"
check "no output of the probe: no answer is made up" hasnt "ANSWER"
check "no output of the probe: the script says so" has "probe-services: the probe did not run"
check "no output of the probe: the run's exit is still a note" notes "ygg run ended with exit 1"

# --- refusals, before anything is made ---
made() { [ -n "$(find "$C/it" -maxdepth 1 -name 'probe-services-*')" ]; }
nothing_made() { ! made && [ ! -s "$C/args" ]; }
new_case; run "$S/ygg-probe-services.sh" --folder "$C/it" --yggdrasil "$T/umbrella"
check "a YGG_CMD of one file without build facts is refused: exit 2" [ "$rc" -eq 2 ]
check "and says why" has "no build facts"
check "and makes nothing" nothing_made
new_case; mkdir -p "$C/u/helheim-go" "$C/u/niflheim-local" "$C/u/odin" "$C/u/gleipnir/scripted"
cp "$U/niflheim-local/pack.yaml" "$C/u/niflheim-local/"
cp "$U/gleipnir/scripted/scripted.go" "$C/u/gleipnir/scripted/"
printf 'name: helheim-go\nneeds: [postgres]\n' >"$C/u/helheim-go/pack.yaml"
run "$S/ygg-probe-services.sh" --folder "$C/it" --yggdrasil "$C/u" --any-ygg
check "a Go realm that does not need the store is refused: exit 2" [ "$rc" -eq 2 ]
check "and says which" has "does not need s3"
check "and makes nothing" nothing_made
new_case; mkdir -p "$C/u/helheim-go" "$C/u/niflheim-local" "$C/u/odin" "$C/u/gleipnir/scripted"
cp "$U/helheim-go/pack.yaml" "$C/u/helheim-go/"
cp "$U/gleipnir/scripted/scripted.go" "$C/u/gleipnir/scripted/"
printf 'name: niflheim-local\nservices:\n  s3:\n    ports: [8333]\n' >"$C/u/niflheim-local/pack.yaml"
run "$S/ygg-probe-services.sh" --folder "$C/it" --yggdrasil "$C/u" --any-ygg
check "a runtime realm without the database is refused: exit 2" [ "$rc" -eq 2 ]
check "and says which" has "provides no postgres"
check "and makes nothing" nothing_made
new_case; run "$S/ygg-probe-services.sh" --folder "$C/it" --yggdrasil "$C/absent" --any-ygg
check "a missing umbrella is refused" [ "$rc" -eq 2 ]
check "and makes nothing" nothing_made
new_case; probe --resolve-seconds ten
check "seconds that are no number are refused" [ "$rc" -eq 2 ]
check "and makes nothing" nothing_made
new_case; probe --resolve-seconds 1501
check "more seconds than the session has are refused" [ "$rc" -eq 2 ]
check "and says the most" has "at most 1500"
check "and makes nothing" nothing_made
new_case; probe --nonsense
check "an unknown option is refused" [ "$rc" -eq 2 ]

# --- the engine check, against a stub engine that is not rootless ---
new_case
printf '#!/bin/sh\necho false\n' >"$C/podman"; chmod +x "$C/podman"
python3 -I -c 'import socket,sys; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1])' "$C/engine.sock"
OLDPATH="$PATH"; export PATH="$C:$PATH"
YGG_ENGINE_CHECK=1 probe
export PATH="$OLDPATH"
check "an engine that is not rootless stops the probe: exit 2" [ "$rc" -eq 2 ]
check "and says so" has "not rootless"
check "and makes nothing" nothing_made

# --- the fixtures ---
check "the scripted answers say Example Studio" grep -q "Example Studio" "$F/script.yaml"
check "the scripted sessions are those of the graph's stages and of the one task" bash -c '[ "$(grep -E "^  [a-z0-9-]+:\$" "$1/script.yaml" | tr -d " \n")" = "spec:plan:version-t001-implement:" ]' _ "$F"
check "the graph has those stages, one implementer loop in the leaf and no reviewer" bash -c 'g="$1/graph/graph.yaml"; grep -q "{ id: spec, kind: agent, role: planner, prompt: prompts/spec.md" "$g" && grep -q "{ id: plan, kind: agent, role: planner, prompt: prompts/plan.md" "$g" && grep -q "{ id: implement, kind: loop, realm: leaf, role: implementer, attempts: 1, .*timeout: 30m" "$g" && ! grep -q "reviewers" "$g"' _ "$F"
check "the graph pack names its graph, and its prompts are there" bash -c 'grep -q "^graph: graph.yaml\$" "$1/graph/pack.yaml" && [ -s "$1/graph/prompts/spec.md" ] && [ -s "$1/graph/prompts/plan.md" ]' _ "$F"
check "the one leaf is of the Go realm, beside the runtime realm" bash -c 'grep -q "\"runtime\": {\"realm\": \"niflheim-local\"" "$1/script.yaml" && grep -q "\"repos/api\": {\"realm\": \"helheim-go\"" "$1/script.yaml" && ! grep -q midgard-react "$1/script.yaml"' _ "$F"
# The script reads the probe's output by the position of each command among the session's actions.
actions() { sed -n '/^  version-t001-implement:$/,/^      result:/p' "$F/script.yaml" | grep -E '^        - (write|run|remove):' | sed -n "$1p"; }
check "the session's first action writes the probe program" bash -c '[ "$1" = "        - write:" ]' _ "$(actions 1)"
check "its second to fifth actions are the probe's commands" bash -c '[ "$1" = "        - run:        - run:        - run:        - run:" ]' _ "$(actions 2,5 | tr -d '\n')"
check "the probe program is removed before the session's work" bash -c '[ "$1" = "        - remove: .ygg-probe/probe.go        - remove: .ygg-probe" ]' _ "$(actions 6,7 | tr -d '\n')"
check "no probe command can fail the session" [ "$(sed -n '/^  version-t001-implement:$/,/^        - remove:/p' "$F/script.yaml" | grep -c '^            allow_failure: true$')" -eq 4 ]
check "the query uses the address of the integration check" grep -q -F "YGG_DATABASE_URL='postgres://postgres@postgres:5432/app?sslmode=disable'" "$F/script.yaml"
check "the session writes the task's test and code after the probe" bash -c '[ "$1" = "        - write:        - write:" ]' _ "$(actions 8,9 | tr -d '\n')"
check "the fixtures hold no real company's name" bash -c '! grep -r -q -i -E "talita|tali\.photo|ouroboric" "$1"' _ "$F"

hermetic_done
if [ "$fail" -ne 0 ]; then echo "ygg-probe-services.test: FAILED (the folder $T is left)"; exit 1; fi
echo "ygg-probe-services.test: ok"
