#!/usr/bin/env bash
# Tests for ygg-smoke-content.sh (content smoke, CS-T02).   scripts/tests/ygg-smoke-content.test.sh
# A stub `ygg` stands in for the factory and its engine: it logs its arguments and writes the ledger of a run in the
# project it is given, with the faults a case asks for. No model, no engine, no network, no money.
# SHARD=<name>[,<name>…] runs only that section; unset runs all. A selection matching nothing fails at the end.
# Sections: equal grouped verdicts one bound contract gitlib scenarios variant gokit refusals.
# shellcheck disable=SC2329,SC2016 # check calls the helpers by name; the $ in bash -c text is literal
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=hermetic.sh
. "$HERE/hermetic.sh"
HERMETIC_TOOLS="git jq sed" hermetic_enter "$@"
S="$HERE/.."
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
new_case() { C="$(mktemp -d "$T/case.XXXXXX")"; mkdir -p "$C/it"; printf 'sandbox:\n  engine: unix://%s/engine.sock\n' "$C" >"$C/it/factory.yaml"; export FAKE_ARGS_LOG="$C/args"; : >"$C/args"; }
run() {
  hermetic_path_ok "$PATH" || { echo "FAIL the test's PATH leaves its folder: $PATH"; exit 3; }
  "$@" >"$T/out" 2>&1; rc=$?
}
smoke() { run "$S/ygg-smoke-content.sh" --folder "$C/it" --yggdrasil "$T/umbrella" --any-ygg "$@"; }
has() { grep -q -F -- "$1" "$T/out"; }
hasnt() { ! grep -q -F -- "$1" "$T/out"; }
passes() { grep -q -E -- "^PASS  .*$1" "$T/out"; }
fails() { grep -q -E -- "^FAIL  .*$1" "$T/out"; }
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export YGG_ENGINE_CHECK=0

# A made-up umbrella with the kit.
U="$T/umbrella"
K="$U/odin/testdata/smoke-content"
mkdir -p "$K" "$U/midgard-react/testdata/design-input" "$U/voluspa"
printf '{}\n' >"$U/midgard-react/testdata/design-input/tokens.json"
# Jormungandr's steps and loop as the smoke reads them: a step's output is in its manifest. contract writes the API
# contract (ygg.contract/v1), as Jormungandr's does; so does api-contract, a step of another name; the rest do not.
for st in spec:ygg.spec/v1 contract:ygg.contract/v1 api-contract:ygg.contract/v1 contract-review:ygg.review/v1; do
  mkdir -p "$U/jormungandr/steps/${st%%:*}"
  printf 'name: %s\nversion: 1.0.0\nrole: planner\noutput: %s\n' "${st%%:*}" "${st#*:}" >"$U/jormungandr/steps/${st%%:*}/step.yaml"
done
mkdir -p "$U/jormungandr/loops/implement"
printf 'name: implement\noutput: ygg.implement/v1\n' >"$U/jormungandr/loops/implement/loop.yaml"
printf 'name: jormungandr\nlevels: [steps, loops]\n' >"$U/jormungandr/library.yaml"
# voluspa_lib DIR: a Voluspa folder as the smoke reads it: library.yaml, the graph pack software (pack.yaml and its
# graph) and the library graph software (graphs/software/graph.yaml). Neither graph has a contract node: each has a
# task's contract gate (gate: pointer-contract), which is no contract step, and the library graph has keys that end in
# step and output (sidestep, prior_output) with a contract's values, which are no node's step or output.
voluspa_lib() {
  mkdir -p "$1/software" "$1/graphs/software"
  printf 'name: voluspa\nlevels: [graphs]\n' >"$1/library.yaml"
  printf 'name: software\nversion: 0.1.0\ngraph: graph.yaml\n' >"$1/software/pack.yaml"
  printf 'name: software\nnodes:\n  - id: spec\n    stage: spec\n  - id: contract-gate\n    kind: gate\n    gate: pointer-contract\n' >"$1/software/graph.yaml"
  printf '%s\n' '# A step contract would bind it: step: jormungandr/contract' 'name: software' 'nodes:' '  - id: spec' \
    '    step: jormungandr/spec' '  - graph: voluspa/ui-design' '  - id: contract-gate' '    kind: gate' '    gate: pointer-contract' \
    '  - id: other' '    step: jormungandr/contract-review' '    sidestep: jormungandr/contract' '    prior_output: ygg.contract/v1' \
    '  - id: tasks' '    kind: foreach' '    nodes:' '      - id: implement' '        loop: jormungandr/implement' >"$1/graphs/software/graph.yaml"
}
voluspa_lib "$U/voluspa"
printf '# Brief\n' >"$K/brief.md"
printf 'sessions: {}\n' >"$K/script.yaml"
cat >"$K/factory.example.yaml" <<'EOF'
mode: unattended
gates:
  design: auto
  ui: auto
roles:
  planner: { agent: scripted, model: none, options: { script: /home/OPERATOR/yggdrasil/odin/testdata/smoke-content/script.yaml } }
  reviewer: { agent: scripted, model: none, options: { script: /home/OPERATOR/yggdrasil/odin/testdata/smoke-content/script.yaml } }
sandbox:
  engine: unix:///mnt/wsl/podman-sockets/podman-machine-default/podman-user.sock
  mounts:
    - { host: /home/OPERATOR/ygg, engine: /mnt/wsl/ygg-bind }
realms:
  dir: /home/OPERATOR/yggdrasil
graphs:
  dir: /home/OPERATOR/yggdrasil/voluspa
libraries:
  voluspa: { dir: /home/OPERATOR/yggdrasil/voluspa }
  jormungandr: { dir: /home/OPERATOR/yggdrasil/jormungandr }
EOF

# The stub ygg. The graph of `run` says which of the two runs this is. FAKE_LIBS_EXTRA: the library run starts one
# more node. FAKE_LIBS_REVERSED: it writes the reviewers' lines in the other order. FAKE_PACK_RC, FAKE_LIBS_RC: a
# run's exit code (a run that is not done ends at node `review-web`, in both runs when both are set).
# FAKE_BOUND: the run binds a contract, as a graph with a contract step does: it publishes docs/contract/openapi.yaml,
# both leaves hold those bytes, and the API task's first attempt fails its static check, whose log says that
# openapi.yaml is not the binding contract. FAKE_BOUND_WEB: the web leaf's copy holds these bytes instead.
# FAKE_BOUND_NO_REFUSAL: no check refuses anything.
# FAKE_SCENARIOS: the run has scenarios, as a graph with a scenarios node does: the scenarios rung of the API task's
# loop runs S01 in its second attempt (2 min), the web task's loop fails in its first attempt (1.5 min) and passes in
# its second (1 min), each move runs the scenarios that are due, and record.json lists FAKE_NOT_RUN (a JSON list,
# default []) as the scenarios that never ran. FAKE_BROWSER: the scenarios are published (docs/scenarios, with S01
# @api and S02 @browser), and the web task's first rung failed with FAKE_BROWSER as the failing scenario of its log
# (S02 or S01); FAKE_UNTOLD: the second attempt's implementer was not told of it. The plan (.factory/features.json)
# has two tasks: version-T001 (repos/api) names S01 and S02, version-T002 (FAKE_T002_LAYER, default repos/web) names
# S02, so S01 is due from the API task's loop on and S02 from the web task's.
# Faults of the scenarios: FAKE_SKIPPED, every rung and move logs "scenarios: skipped" (none was due);
# FAKE_FIRST=late, the API task's rung is skipped, so S01 first runs in the web task's loop; FAKE_FIRST=early, the API
# task's rung runs S01 and S02, so S02 first runs before its last naming task; FAKE_NO_FIELD, record.json has no
# scenarios_not_run. Faults of the browser failure: FAKE_BROWSER_MARK, the failing scenario's mark in the log
# (default ✘); FAKE_T002_FIRST, the result of the web task's first rung (default "scenarios: exit status 1");
# FAKE_BROWSER_AT=move, the failure, its log and the told next attempt are the web task's move's, not its loop's.
# FAKE_ACCEPT: the API task's move ran the acceptance check of helheim-go, with this result ("accept: exit 0" passes).
cat >"$T/bin/fake-ygg" <<'EOF'
#!/usr/bin/env bash
case "${1:-} ${2:-}" in
  "run resume"|"run approve"|"run reject"|"run retry"|"run review"|"run grade"|"run score"|"run record"|"run report"|"view status"|"view metrics"|"view board") v="$2"; shift 2; set -- "$v" "$@" ;;
  "project init") shift 2; set -- starter "$@" ;;
  "library pin") shift 2; set -- pin "$@" ;;
esac
set -eu
echo "$*" >>"$FAKE_ARGS_LOG"
ev() { jq -cn --arg e "$1" --arg n "$2" '{event: $e, "ygg.node.id": $n, "ygg.attempt": 1, "ygg.result": "x"}'; }
if [ "$1" = approve ]; then # approve ID GATE --project P --note TEXT: the run goes on to its end
  id="$2" gate="$3" proj=''
  while [ $# -gt 0 ]; do case "$1" in --project) proj="$2" ;; esac; shift; done
  { ev gate_approved "$gate"; ev run_finished ""; } >>"$proj/.factory/runs/$id/ledger.jsonl"
  echo "Run $id is done."
  exit 0
fi
[ "$1" = run ] || { echo "built"; exit "${FAKE_BUILD_RC:-0}"; }
proj='' graph=''
while [ $# -gt 0 ]; do case "$1" in --project) proj="$2" ;; --graph) graph="$2" ;; esac; shift; done
if [ "$graph" = software ]; then id=20261211-000001-aaaaaa rc="${FAKE_PACK_RC:-0}"; else id=20261211-000002-bbbbbb rc="${FAKE_LIBS_RC:-0}"; fi
R="$proj/.factory/runs/$id"
mkdir -p "$R"
{
  ev run_started ""
  ev node_started design
  ev node_finished design
  ev node_started plan
  ev node_finished plan
  if [ "$graph" != software ] && [ -n "${FAKE_LIBS_REVERSED:-}" ]; then
    ev node_started review-web; ev node_started review-api
    ev node_finished review-web; ev node_finished review-api
  else
    ev node_started review-api; ev node_started review-web
    ev node_finished review-api; ev node_finished review-web
  fi
  { [ "$graph" = software ] || [ -z "${FAKE_LIBS_EXTRA:-}" ]; } || ev node_started extra
  ev check_result lint
  if [ -n "${FAKE_ACCEPT:-}" ]; then
    jq -cn --arg r "$FAKE_ACCEPT" '{event: "check_result", "ygg.node.id": "version-t001-move", "ygg.attempt": 1, "ygg.result": $r, "ygg.realm.name": "helheim-go"}'
  fi
  if [ -n "${FAKE_BOUND:-}" ]; then
    mkdir -p "$proj/docs/contract" "$proj/repos/api" "$proj/repos/web/contracts" "$R/logs"
    printf 'openapi: 3.1.0\n' | tee "$proj/docs/contract/openapi.yaml" "$proj/repos/api/openapi.yaml" >"$proj/repos/web/contracts/api.openapi.yaml"
    [ -z "${FAKE_BOUND_WEB:-}" ] || printf '%s\n' "$FAKE_BOUND_WEB" >"$proj/repos/web/contracts/api.openapi.yaml"
    if [ -z "${FAKE_BOUND_NO_REFUSAL:-}" ]; then
      jq -cn '{event: "check_result", "ygg.node.id": "version-t001-implement", "ygg.attempt": 1, "ygg.result": "static: exit status 1"}'
      echo "static: openapi.yaml is not the binding contract (SHA-256 1, want 2)" >"$R/logs/version-t001-implement-1-static.log"
    fi
    jq -cn '{event: "check_result", "ygg.node.id": "version-t001-implement", "ygg.attempt": 2, "ygg.result": "static: exit 0"}'
    echo "openapi.yaml is the binding contract" >"$R/logs/version-t001-implement-2-static.log"
  fi
  if [ -n "${FAKE_SCENARIOS:-}" ]; then
    rung() { jq -cn --arg n "$1" --argjson a "$2" --arg r "$3" --argjson ms "$4" --arg note "$5" \
      '{event: "check_result", "ygg.node.id": $n, "ygg.attempt": $a, "ygg.duration_ms": $ms, "ygg.result": $r, "ygg.note": $note}'; }
    move() { jq -cn --arg n "$1" --arg r "$2" '{event: "check_result", "ygg.node.id": $n, "ygg.attempt": 1, "ygg.result": $r, "ygg.realm.name": "midgard-react"}'; }
    t1="ran S01 in the snapshot of midgard-react" t2="ran S01, S02 in the snapshot of midgard-react"
    t1r="scenarios: exit 0" t2r1="${FAKE_T002_FIRST:-scenarios: exit status 1}" t2r2="scenarios: exit 0" mr="scenarios: exit 0"
    case "${FAKE_FIRST:-}" in
      late) t1r="scenarios: skipped" t1="no scenario is due" ;;
      early) t1="ran S01, S02 in the snapshot of midgard-react" ;;
    esac
    if [ -n "${FAKE_SKIPPED:-}" ]; then
      t1r="scenarios: skipped" t2r1="scenarios: skipped" t2r2="scenarios: skipped" mr="scenarios: skipped"
      t1="no scenario is due" t2="no scenario is due"
    fi
    [ "${FAKE_BROWSER_AT:-}" != move ] || mr="scenarios: exit status 1"
    rung version-t001-implement 2 "$t1r" 120000 "$t1"
    move version-t001-move "accept: exit 0"
    move version-t001-move "scenarios: exit 0"
    rung version-t002-implement 1 "$t2r1" 90000 "$t2"
    rung version-t002-implement 2 "$t2r2" 60000 "$t2"
    move version-t002-move "$mr"
    if [ -n "${FAKE_NO_FIELD:-}" ]; then echo '{}' >"$R/record.json"
    else jq -n --argjson l "${FAKE_NOT_RUN:-[]}" '{scenarios_not_run: $l}' >"$R/record.json"; fi
    mkdir -p "$proj/.factory"
    jq -n --arg web "${FAKE_T002_LAYER:-repos/web}" '{schema: "ygg.features/v1", tasks: [
      {id: "version-T001", layer: "repos/api", scenarios: ["S01", "S02"], status: "done"},
      {id: "version-T002", layer: $web, scenarios: ["S02"], status: "done"}]}' >"$proj/.factory/features.json"
    mkdir -p "$proj/docs/scenarios" "$R/logs" "$R/transcripts"
    printf '%s\n' 'Feature: The version' '  @api @S01' '  Scenario: The API says it' '    When I call "getVersion"' \
      '  @browser @S02' '  Scenario: The home page shows it' '    When I open the home page' >"$proj/docs/scenarios/version.feature"
    if [ -n "${FAKE_BROWSER:-}" ]; then
      level=browser; [ "$FAKE_BROWSER" = S02 ] || level=api
      at=version-t002-implement; [ "${FAKE_BROWSER_AT:-}" != move ] || at=version-t002-move
      printf '%s\n' '== playwright-bdd' "  ✓  1 spec.js:6:3 › The version › The other one @api @S09 (35ms)" \
        "  ${FAKE_BROWSER_MARK:-✘}  2 spec.js:11:3 › The version › The one that failed @$level @$FAKE_BROWSER (5.1s)" '  1 failed' \
        >"$R/logs/$at-1-scenarios.log"
      claim="$FAKE_BROWSER: $FAKE_BROWSER failed at the step"
      [ -z "${FAKE_UNTOLD:-}" ] || claim="other: nothing"
      # The prompt is long after the finding, as a real one is (the schema, the rules): a reader that stops early
      # must not fail the pipe that reads it.
      jq -n --arg c "$claim" '{prompt: ("## Input: open_findings\n```json\n" + ([{source: "scenarios", claim: $c}] | tostring) + "\n```\n"
        + ([range(0; 20000)] | map("the rest of the prompt") | join("\n")))}' >"$R/transcripts/$at-2.json"
    fi
  fi
  if [ -n "${FAKE_STOP_GATE:-}" ]; then ev gate_pending "$FAKE_STOP_GATE"
  elif [ "$rc" -eq 0 ]; then ev run_finished ""; else ev node_failed review-web; ev run_failed ""; fi
} >"$R/ledger.jsonl"
if [ -n "${FAKE_STOP_GATE:-}" ]; then # FAKE_STOP_GATE: both runs stop at this approval point
  echo "Run $id stopped at approval point $FAKE_STOP_GATE. Read $R/gates, then run one of:"
  echo "  ygg run approve $id $FAKE_STOP_GATE [--note \"...\" | --decisions <file>]"
  exit 3
fi
echo "Run $id ended."
exit "$rc"
EOF
chmod +x "$T/bin/fake-ygg"
export YGG_CMD="$T/bin/fake-ygg"

# Shared scaffold, made before any section so a section can run alone: the draft library the one-graph, bound,
# contract, scenarios, variant and refusal sections read (its software-contract graph's contract node uses the
# step jormungandr/contract, as the draft on the Voluspa branch does, so a run of it must bind a contract, and
# the stub binds one only with FAKE_BOUND).
LIB="$T/draft-voluspa"
voluspa_lib "$LIB"
mkdir -p "$LIB/graphs/software-contract"
printf '%s\n' 'name: software-contract' 'nodes:' '  - id: spec' '    step: jormungandr/spec' '  - id: contract' \
  '    step: jormungandr/contract  # the API contract' '  - id: contract-docs' '    kind: publish' '    from: contract' >"$LIB/graphs/software-contract/graph.yaml"
one() { smoke --graph voluspa/software-contract --library "$LIB"; }

if shard equal; then
# --- two equal runs, the reviewers in another order in the second ---
new_case; FAKE_LIBS_REVERSED=1 smoke
check "equal runs: exit 0" [ "$rc" -eq 0 ]
check "equal runs: PASS same" passes "the two ledgers are the same"
check "equal runs: both ended done" passes "the software run ended done"
check "equal runs: the library run ended done" passes "the voluspa/software run ended done"
check "equal runs: verdict" has "smoke-content: PASS"
check "equal runs: no FAIL line" hasnt "FAIL  "
check "equal runs: neither graph has a contract node, no line about one" hasnt "contract"
check "equal runs: the folder is named" has "smoke-content: the folder is $C/it/smoke-content-"
check "ygg ran twice" [ "$(grep -c '^run ' "$C/args")" -eq 2 ]
check "the first run is the pack, the second the library graph" bash -c '[ "$(grep "^run " "$1" | sed -n 1p | grep -c -- "--graph software ")" -eq 1 ] && [ "$(grep "^run " "$1" | sed -n 2p | grep -c -- "--graph voluspa/software ")" -eq 1 ]' _ "$C/args"
check "both runs use the kit's brief and the design input" bash -c '[ "$(grep -c -F -- "--brief '"$K"'/brief.md" "$1")" -eq 2 ] && [ "$(grep -c -F -- "--design '"$U"'/midgard-react/testdata/design-input" "$1")" -eq 2 ]' _ "$C/args"
W="$(find "$C/it" -mindepth 1 -maxdepth 1 -name 'smoke-content-*')"
check "the output of each run is kept" bash -c '[ -s "$1/pack-run.txt" ] && [ -s "$1/libs-run.txt" ]' _ "$W"
check "two projects, one per graph" bash -c '[ "$(find "$1" -mindepth 1 -maxdepth 1 -type d -name "project-*" | wc -l)" -eq 2 ]' _ "$W"
check "each project has its first commit" bash -c 'for p in "$1"/project-*; do git -C "$p" log --format=%s | grep -q . || exit 1; done' _ "$W"
check "the spend journal is kept in the work folder" grep -q "XDG_STATE_HOME" "$S/ygg-smoke-content.sh"
check "the config has no OPERATOR left" bash -c '! grep -q OPERATOR "$1/factory.yaml"' _ "$W"
check "the config has the engine of DIR/factory.yaml" grep -q -F "engine: unix://$C/engine.sock" "$W/factory.yaml"
check "the config has no mounts (the engine sees the host's own paths), whatever the kit's example had" bash -c '! grep -q -e mounts: -e /mnt/wsl "$1"' _ "$W/factory.yaml"
check "the config has the kit's script path under --yggdrasil" grep -q -F "script: $U/odin/testdata/smoke-content/script.yaml" "$W/factory.yaml"
check "the config has the libraries under --yggdrasil" grep -q -F "jormungandr: { dir: $U/jormungandr }" "$W/factory.yaml"
check "both runs use that config" [ "$(grep -c -F -- "--config $W/factory.yaml" "$C/args")" -ge 2 ]
check "the sandbox is built before the first run" bash -c 'head -n 1 "$1" | grep -q -F -- "sandbox build --config '"$W"'/factory.yaml --all"' _ "$C/args"
check "the operator's factory.yaml is as it was" [ "$(wc -l <"$C/it/factory.yaml")" -eq 2 ]

fi
if shard grouped; then
# --- a kit whose example has the grouped paths, on a flat umbrella: the config holds the flat folders
cp "$K/factory.example.yaml" "$T/example.flat"
sed -e 's|/home/OPERATOR/yggdrasil/odin|/home/OPERATOR/yggdrasil/engine/odin|g' \
  -e 's|/home/OPERATOR/yggdrasil/jormungandr|/home/OPERATOR/yggdrasil/engine/jormungandr|' \
  -e 's|/home/OPERATOR/yggdrasil/voluspa|/home/OPERATOR/yggdrasil/libraries/voluspa|g' "$T/example.flat" >"$K/factory.example.yaml"
new_case; smoke
W2="$(find "$C/it" -mindepth 1 -maxdepth 1 -name 'smoke-content-*')"
check "grouped example, flat umbrella: exit 0" [ "$rc" -eq 0 ]
check "grouped example, flat umbrella: no OPERATOR left" bash -c '! grep -q OPERATOR "$1/factory.yaml"' _ "$W2"
check "grouped example, flat umbrella: odin's script is the flat folder" grep -q -F "script: $U/odin/testdata/smoke-content/script.yaml" "$W2/factory.yaml"
check "grouped example, flat umbrella: the library folders are flat" bash -c 'grep -q -F "jormungandr: { dir: $1/jormungandr }" "$2/factory.yaml" && grep -q -F "voluspa: { dir: $1/voluspa }" "$2/factory.yaml" && ! grep -q -E "engine/|libraries/" "$2/factory.yaml"' _ "$U" "$W2"
# The realms named as /home/OPERATOR/yggdrasil/realms: <umbrella> on a flat umbrella, <umbrella>/realms on a grouped one.
sed -e 's|^  dir: /home/OPERATOR/yggdrasil$|  dir: /home/OPERATOR/yggdrasil/realms|' "$T/example.flat" >"$K/factory.example.yaml"
new_case; smoke
W3="$(find "$C/it" -mindepth 1 -maxdepth 1 -name 'smoke-content-*')"
check "realms example, flat umbrella: realms.dir is the umbrella" bash -c 'grep -A1 "^realms:" "$1" | grep -q -x -F "  dir: $2"' _ "$W3/factory.yaml" "$U"
mv "$T/umbrella" "$T/flat"
# shellcheck source-path=SCRIPTDIR source=grouped-umbrella.sh
. "$HERE/grouped-umbrella.sh"; group_umbrella "$T/flat" "$T/umbrella"
new_case; smoke
W4="$(find "$C/it" -mindepth 1 -maxdepth 1 -name 'smoke-content-*')"
check "realms example, grouped umbrella: exit 0" [ "$rc" -eq 0 ]
check "realms example, grouped umbrella: realms.dir is <umbrella>/realms" bash -c 'grep -A1 "^realms:" "$1" | grep -q -x -F "  dir: $2/realms"' _ "$W4/factory.yaml" "$U"
check "realms example, grouped umbrella: no OPERATOR left" bash -c '! grep -q OPERATOR "$1"' _ "$W4/factory.yaml"
mv "$T/umbrella" "$T/grouped"; mv "$T/flat" "$T/umbrella"
cp "$T/example.flat" "$K/factory.example.yaml"

fi
if shard verdicts; then
new_case; smoke --no-build
check "--no-build: exit 0" [ "$rc" -eq 0 ]
check "--no-build builds nothing" bash -c '! grep -q "^sandbox" "$1"' _ "$C/args"

# --- a ledger with one more node_started ---
new_case; FAKE_LIBS_EXTRA=1 smoke
check "a different ledger: exit 1" [ "$rc" -eq 1 ]
check "a different ledger fails the comparison" fails "the two ledgers differ at"
check "the first differing line is named" has "node_started extra"
check "the verdict says the ledgers differ" has "smoke-content: FAIL (the two ledgers differ at"
check "both runs ended done all the same" passes "the software run ended done"

# --- both runs fail at the same node ---
new_case; FAKE_PACK_RC=1 FAKE_LIBS_RC=1 smoke
check "both runs failed: the ledgers are the same" passes "the two ledgers are the same"
check "both runs failed: a run is not done" fails "the software run did not end done"
check "both runs failed: exit 1" [ "$rc" -eq 1 ]
check "both runs failed: the verdict names the run" has "smoke-content: FAIL (the software run did not end done"
new_case; FAKE_LIBS_RC=3 smoke
check "one run stopped: exit 1" [ "$rc" -eq 1 ]
check "one run stopped: named with its exit code" fails "the voluspa/software run did not end done \(exit 3"

# --- both runs stop at a task's contract gate: the smoke approves it, as the operator would ---
new_case; FAKE_STOP_GATE=version-t001-contract-gate smoke
check "a contract gate: approved in both runs" [ "$(grep -c '^approve .* version-t001-contract-gate ' "$FAKE_ARGS_LOG")" -eq 2 ]
check "a contract gate: the approval is named" has "NOTE  approved version-t001-contract-gate in the software run"
check "a contract gate: both runs end done" passes "the voluspa/software run ended done"
check "a contract gate: the ledgers are the same" passes "the two ledgers are the same"
check "a contract gate: exit 0" [ "$rc" -eq 0 ]

# --- both runs stop at another approval point: no approval, the smoke fails ---
new_case; FAKE_STOP_GATE=plan-gate smoke
check "another gate: never approved" [ "$(grep -c '^approve ' "$FAKE_ARGS_LOG")" -eq 0 ]
check "another gate: the run did not end done" fails "the software run did not end done \(exit 3"
check "another gate: exit 1" [ "$rc" -eq 1 ]

fi
if shard one; then
# --- one graph alone (--graph), from a draft library (--library): one run, no comparison ---
# The draft library: the umbrella's graphs, and the draft graph software-contract, whose node contract uses the step
# jormungandr/contract, as the draft on the Voluspa branch does. A run of it must bind a contract: the stub binds one
# only with FAKE_BOUND.
new_case; FAKE_BOUND=1 one
W5="$(find "$C/it" -mindepth 1 -maxdepth 1 -name 'smoke-content-*')"
check "one graph: exit 0" [ "$rc" -eq 0 ]
check "one graph: it ended done" passes "the voluspa/software-contract run ended done"
check "one graph: verdict" has "smoke-content: PASS"
check "one graph: ygg ran once, with that graph" bash -c '[ "$(grep -c "^run " "$1")" -eq 1 ] && grep "^run " "$1" | grep -q -F -- "--graph voluspa/software-contract "' _ "$C/args"
check "one graph: it uses the kit's brief and the design input" bash -c 'grep "^run " "$1" | grep -q -F -- "--brief '"$K"'/brief.md" && grep "^run " "$1" | grep -q -F -- "--design '"$U"'/midgard-react/testdata/design-input"' _ "$C/args"
check "one graph: no ledgers compared" hasnt "ledgers"
check "one graph: one project" bash -c '[ "$(find "$1" -mindepth 1 -maxdepth 1 -type d -name "project-*" | wc -l)" -eq 1 ]' _ "$W5"
check "one graph: its output is kept" bash -c '[ -s "$1/one-run.txt" ]' _ "$W5"
check "--library: the config's voluspa library is the draft" grep -q -F "voluspa: { dir: $LIB }" "$W5/factory.yaml"
check "--library: the config's graphs.dir is the draft" bash -c 'grep -A1 "^graphs:" "$1" | grep -q -x -F "  dir: $2"' _ "$W5/factory.yaml" "$LIB"
check "--library: jormungandr is still the umbrella's" grep -q -F "jormungandr: { dir: $U/jormungandr }" "$W5/factory.yaml"
check "--library: the umbrella's voluspa is named nowhere" bash -c '! grep -q -F "$1/voluspa" "$2"' _ "$U" "$W5/factory.yaml"
check "one graph: the report has the run's line" grep -q -F "PASS  the voluspa/software-contract run ended done" "$W5/report.txt"
new_case; FAKE_BOUND=1 FAKE_LIBS_RC=1 one
check "one graph not done: exit 1" [ "$rc" -eq 1 ]
check "one graph not done: FAIL" fails "the voluspa/software-contract run did not end done \(exit 1"
check "one graph not done: the verdict names it" has "smoke-content: FAIL (the voluspa/software-contract run did not end done"
new_case; FAKE_BOUND=1 FAKE_STOP_GATE=version-t001-contract-gate one
check "one graph at a contract gate: approved once" [ "$(grep -c '^approve .* version-t001-contract-gate ' "$FAKE_ARGS_LOG")" -eq 1 ]
check "one graph at a contract gate: ends done" passes "the voluspa/software-contract run ended done"
new_case; smoke --library "$LIB"
W6="$(find "$C/it" -mindepth 1 -maxdepth 1 -name 'smoke-content-*')"
check "--library with two graphs: both run" [ "$(grep -c '^run ' "$C/args")" -eq 2 ]
check "--library with two graphs: the config's voluspa library is the draft" grep -q -F "voluspa: { dir: $LIB }" "$W6/factory.yaml"
check "--library with two graphs: exit 0" [ "$rc" -eq 0 ]

fi
if shard bound; then
# --- one graph that binds a contract: both leaves hold it, and a check refused a change to it ---
new_case; FAKE_BOUND=1 one
check "a bound run: exit 0" [ "$rc" -eq 0 ]
check "a bound run: the API leaf holds the contract" passes "repos/api/openapi.yaml holds the binding contract"
check "a bound run: the web leaf's copy holds the contract" passes "repos/web/contracts/api.openapi.yaml holds the binding contract"
check "a bound run: the refusal is named" passes "a check refused a change to the binding contract \(version-t001-implement, attempt 1: static: exit status 1; "
check "a bound run: verdict" has "smoke-content: PASS"
new_case; FAKE_BOUND=1 FAKE_BOUND_WEB='openapi: 3.0.0' one
check "a copy that differs: exit 1" [ "$rc" -eq 1 ]
check "a copy that differs: FAIL" fails "repos/web/contracts/api.openapi.yaml does not hold the binding contract"
check "a copy that differs: the API leaf still passes" passes "repos/api/openapi.yaml holds the binding contract"
new_case; FAKE_BOUND=1 FAKE_BOUND_NO_REFUSAL=1 one
check "no refusal: exit 1" [ "$rc" -eq 1 ]
check "no refusal: FAIL" fails "no check refused a change to the binding contract"

fi
if shard contract; then
# --- a graph with a contract node whose run left no binding contract: the smoke fails, and says so ---
new_case; one
check "a contract graph, no contract: exit 1" [ "$rc" -eq 1 ]
check "a contract graph, no contract: the run still ended done" passes "the voluspa/software-contract run ended done"
check "a contract graph, no contract: FAIL names the missing contract" fails "the voluspa/software-contract run bound no contract: .*docs/contract/openapi.yaml is missing"
check "a contract graph, no contract: FAIL names the graph's contract node" fails "the voluspa/software-contract run bound no contract: its graph has a node that writes ygg.contract/v1 \(step jormungandr/contract\)"
check "a contract graph, no contract: the verdict names it" has "smoke-content: FAIL (the voluspa/software-contract run bound no contract"
# A contract node in a graph part the graph includes binds the run too; written in YAML's flow style here.
mkdir -p "$LIB/graphs/with-part" "$LIB/graphs/contract-part"
printf '%s\n' 'name: with-part' 'nodes:' '  - { id: spec, step: jormungandr/spec }' '  - graph: voluspa/contract-part' >"$LIB/graphs/with-part/graph.yaml"
printf '%s\n' 'name: contract-part' 'nodes:' '  - { id: contract, step: "jormungandr/contract" }' >"$LIB/graphs/contract-part/graph.yaml"
new_case; smoke --graph voluspa/with-part --library "$LIB"
check "a contract node in a part, no contract: exit 1" [ "$rc" -eq 1 ]
check "a contract node in a part, no contract: FAIL" fails "the voluspa/with-part run bound no contract"
# A graph with no contract node (a contract gate and a contract-review step are not one): no contract line, as before.
new_case; smoke --graph voluspa/software --library "$LIB"
check "one graph with no contract node: exit 0" [ "$rc" -eq 0 ]
check "one graph with no contract node: verdict" has "smoke-content: PASS"
check "one graph with no contract node: no line about a contract" hasnt "contract"
new_case; smoke --graph software --library "$LIB"
check "the pack alone: exit 0, no line about a contract" bash -c '[ "$1" -eq 0 ] && ! grep -q contract "$2"' _ "$rc" "$T/out"
# Odin binds a run whose graph has a node that writes ygg.contract/v1, whatever writes it: an inline node whose output
# is that, a fan-out that assembles it, or a step of any name whose manifest declares it.
mkdir -p "$LIB/graphs/inline-contract" "$LIB/graphs/fanout-contract" "$LIB/graphs/named-contract"
printf '%s\n' 'name: inline-contract' 'nodes:' '  - id: api' '    kind: agent' '    role: planner' '    output: ygg.contract/v1' >"$LIB/graphs/inline-contract/graph.yaml"
printf '%s\n' 'name: fanout-contract' 'nodes:' '  - { id: api, kind: fanout, assemble: ygg.contract/v1 }' >"$LIB/graphs/fanout-contract/graph.yaml"
printf '%s\n' 'name: named-contract' 'nodes:' '  - id: api' '    step: jormungandr/api-contract' >"$LIB/graphs/named-contract/graph.yaml"
new_case; smoke --graph voluspa/inline-contract --library "$LIB"
check "an inline node that writes the contract, no contract: exit 1" [ "$rc" -eq 1 ]
check "an inline node that writes the contract, no contract: FAIL names it" fails "the voluspa/inline-contract run bound no contract: its graph has a node that writes ygg.contract/v1 \(output: ygg.contract/v1\)"
new_case; smoke --graph voluspa/fanout-contract --library "$LIB"
check "a fan-out that assembles the contract, no contract: FAIL" fails "the voluspa/fanout-contract run bound no contract"
new_case; smoke --graph voluspa/named-contract --library "$LIB"
check "a step of another name that writes the contract, no contract: exit 1" [ "$rc" -eq 1 ]
check "a step of another name that writes the contract, no contract: FAIL names it" fails "the voluspa/named-contract run bound no contract: its graph has a node that writes ygg.contract/v1 \(step jormungandr/api-contract\)"
# A pack's graph is the file its pack.yaml names: here flow.yaml, which writes the contract; its graph.yaml does not.
mkdir -p "$LIB/contract-pack"
printf 'name: contract-pack\nversion: 0.1.0\ngraph: flow.yaml\n' >"$LIB/contract-pack/pack.yaml"
printf '%s\n' 'name: contract-pack' 'nodes:' '  - id: spec' '    stage: spec' >"$LIB/contract-pack/graph.yaml"
printf '%s\n' 'name: contract-pack' 'nodes:' '  - id: api' '    stage: contract' '    output: ygg.contract/v1' >"$LIB/contract-pack/flow.yaml"
new_case; smoke --graph contract-pack --library "$LIB"
check "a pack whose pack.yaml names its graph, no contract: exit 1" [ "$rc" -eq 1 ]
check "a pack whose pack.yaml names its graph, no contract: FAIL" fails "the contract-pack run bound no contract"

fi
if shard gitlib; then
# --- a library that is a git folder is read as the run reads it, at its HEAD, not its working tree ---
GLIB="$T/git-voluspa"
voluspa_lib "$GLIB"
mkdir -p "$GLIB/graphs/software-contract"
cp "$LIB/graphs/software-contract/graph.yaml" "$GLIB/graphs/software-contract/graph.yaml"
git -C "$GLIB" init -q -b main && git -C "$GLIB" add -A && git -C "$GLIB" -c user.name=t -c user.email=t@example.invalid commit -q -m draft
printf '%s\n' '  - id: contract' '    step: jormungandr/contract' >>"$GLIB/graphs/software/graph.yaml"
printf '%s\n' 'name: software-contract' 'nodes:' '  - id: spec' '    step: jormungandr/spec' >"$GLIB/graphs/software-contract/graph.yaml"
mkdir -p "$GLIB/graphs/untracked"
cp "$LIB/graphs/software-contract/graph.yaml" "$GLIB/graphs/untracked/graph.yaml"
new_case; smoke --graph voluspa/software --library "$GLIB"
check "a contract step not committed does not count: exit 0" [ "$rc" -eq 0 ]
check "a contract step not committed does not count: no line about a contract" hasnt "contract"
new_case; smoke --graph voluspa/software-contract --library "$GLIB"
check "a committed contract step counts, though the working tree dropped it: exit 1" [ "$rc" -eq 1 ]
check "a committed contract step counts, though the working tree dropped it: FAIL" fails "the voluspa/software-contract run bound no contract"
new_case; smoke --graph voluspa/untracked --library "$GLIB"
check "a graph not committed is refused: exit 2" [ "$rc" -eq 2 ]
check "a graph not committed is refused: says HEAD" has "at HEAD"

fi
if shard scenarios; then
# --- a run with scenarios: the scenarios rung's minutes of each task, and the scenarios that never ran ---
new_case; FAKE_SCENARIOS=1 smoke --graph voluspa/software --library "$LIB"
check "scenarios: exit 0" [ "$rc" -eq 0 ]
check "scenarios: the API task's rung, its attempt and its minutes" has "NOTE  the scenarios rung of version-t001-implement in the voluspa/software run: attempt 2 scenarios: exit 0 (ran S01 in the snapshot of midgard-react), 2.0 min; 2.0 min in all"
check "scenarios: the web task's rung, each attempt with its minutes" has "NOTE  the scenarios rung of version-t002-implement in the voluspa/software run: attempt 1 scenarios: exit status 1 (ran S01, S02 in the snapshot of midgard-react), 1.5 min; attempt 2 scenarios: exit 0 (ran S01, S02 in the snapshot of midgard-react), 1.0 min; 2.5 min in all"
check "scenarios: the API task's line comes first" bash -c 'grep -n "scenarios rung of" "$1" | head -n 1 | grep -q version-t001-implement' _ "$T/out"
check "scenarios: the scenarios at a move, with no minutes" has "NOTE  the scenarios at version-t001-move in the voluspa/software run: attempt 1 scenarios: exit 0 (midgard-react)"
check "scenarios: the move's other acceptance checks are not scenarios" hasnt "accept: exit 0"
check "scenarios: the rung's minutes over the run" has "NOTE  the scenarios rung took 4.5 min in all in the voluspa/software run, over 2 task loop(s)"
check "scenarios: every scenario passed in a task's loop" passes "every scenario passed in a task's loop in the voluspa/software run: S01, S02 \(docs/scenarios; record.json's scenarios_not_run is empty\)"
check "scenarios: each first ran in its last naming task's loop" passes "each scenario first ran in its last naming task's loop in the voluspa/software run: S01 in version-t001-implement's, S02 in version-t002-implement's"
W7="$(find "$C/it" -mindepth 1 -maxdepth 1 -name 'smoke-content-*')"
check "scenarios: the report has the rung's lines" grep -q -F "NOTE  the scenarios rung of version-t002-implement" "$W7/report.txt"
new_case; FAKE_SCENARIOS=1 FAKE_NOT_RUN='[{"id": "S02", "reason": "given-up", "task": "version-T002"}]' smoke --graph voluspa/software --library "$LIB"
check "a scenario that never ran: exit 1" [ "$rc" -eq 1 ]
check "a scenario that never ran: FAIL names it and why" fails "scenarios never ran in the voluspa/software run: S02 \(given-up, version-T002\)"
check "a scenario that never ran: the run still ended done" passes "the voluspa/software run ended done"
# Every rung skipped (none was due): record.json still lists nothing that never ran, and the smoke must fail.
new_case; FAKE_SCENARIOS=1 FAKE_SKIPPED=1 smoke --graph voluspa/software --library "$LIB"
check "every rung skipped: exit 1" [ "$rc" -eq 1 ]
check "every rung skipped: FAIL names the scenarios that never passed" fails "scenarios did not pass in a task's loop in the voluspa/software run: S01, S02"
check "every rung skipped: no PASS for the scenarios" bash -c '! grep -q "^PASS  every scenario" "$1"' _ "$T/out"
new_case; FAKE_SCENARIOS=1 FAKE_NO_FIELD=1 smoke --graph voluspa/software --library "$LIB"
check "no scenarios_not_run, with docs/scenarios: exit 1" [ "$rc" -eq 1 ]
check "no scenarios_not_run, with docs/scenarios: FAIL says so" fails "the voluspa/software run published docs/scenarios, and its record.json has no scenarios_not_run"
# S01's last naming task is the API task: it must first run there, not in the web task's loop.
new_case; FAKE_SCENARIOS=1 FAKE_FIRST=late smoke --graph voluspa/software --library "$LIB"
check "a scenario first run late: exit 1" [ "$rc" -eq 1 ]
check "a scenario first run late: FAIL names it, where it ran and where it should have" fails "a scenario did not first run in its last naming task's loop in the voluspa/software run: S01 first ran in version-t002-implement's loop, not in version-t001-implement's \(its last naming task, version-T001\)"
# S02's last naming task is the web task: running it in the API task's loop is too early.
new_case; FAKE_SCENARIOS=1 FAKE_FIRST=early smoke --graph voluspa/software --library "$LIB"
check "a scenario first run early: exit 1" [ "$rc" -eq 1 ]
check "a scenario first run early: FAIL names it" fails "a scenario did not first run in its last naming task's loop in the voluspa/software run: S02 first ran in version-t001-implement's loop, not in version-t002-implement's \(its last naming task, version-T002\)"
new_case; smoke --graph voluspa/software --library "$LIB"
check "no scenarios: no line about them" hasnt "scenario"

fi
if shard variant; then
# --- a variant of the kit's script: every role answers from script-NAME.yaml ---
printf 'sessions: {}\n' >"$K/script-no-api-prefix.yaml"
new_case; smoke --graph voluspa/software --library "$LIB" --variant no-api-prefix
W8="$(find "$C/it" -mindepth 1 -maxdepth 1 -name 'smoke-content-*')"
check "a variant: the config's roles answer from its script" bash -c '[ "$(grep -c -F "script: $1/script-no-api-prefix.yaml" "$2")" -eq 2 ] && ! grep -q -F "script: $1/script.yaml" "$2"' _ "$K" "$W8/factory.yaml"
cp "$K/script-no-api-prefix.yaml" "$K/script-other.yaml"
new_case; FAKE_SCENARIOS=1 smoke --graph voluspa/software --library "$LIB" --variant other
check "another variant: no browser failure is asked of it" hasnt "browser"
check "another variant: exit 0" [ "$rc" -eq 0 ]
nap() { smoke --graph voluspa/software --library "$LIB" --variant no-api-prefix; }
new_case; FAKE_SCENARIOS=1 FAKE_BROWSER=S02 nap
check "no-api-prefix: exit 0" [ "$rc" -eq 0 ]
check "no-api-prefix: the browser scenario failed in the web task's loop, and the next attempt was told" passes "a @browser scenario failed in a task's loop in the voluspa/software run: S02 in version-t002-implement, attempt 1 \(scenarios: exit status 1; .*/logs/version-t002-implement-1-scenarios.log\), and attempt 2's implementer was told \(.*/transcripts/version-t002-implement-2.json\)"
new_case; FAKE_SCENARIOS=1 FAKE_BROWSER=S02 FAKE_UNTOLD=1 nap
check "no-api-prefix, the implementer not told: exit 1" [ "$rc" -eq 1 ]
check "no-api-prefix, the implementer not told: FAIL" fails "no @browser scenario failed in a task's loop in the voluspa/software run"
new_case; FAKE_SCENARIOS=1 FAKE_BROWSER=S01 nap
check "no-api-prefix, only an @api scenario failed: exit 1" [ "$rc" -eq 1 ]
check "no-api-prefix, only an @api scenario failed: FAIL names the browser scenarios and the web tasks' loops" fails "no @browser scenario failed in a task's loop in the voluspa/software run \(the @browser scenarios: S02; the loops of the web tasks \(repos/web\): version-t002-implement\)"
# The log names no failed S02 (its line is a pass), though the next attempt was told of S02.
new_case; FAKE_SCENARIOS=1 FAKE_BROWSER=S02 FAKE_BROWSER_MARK=✓ nap
check "no-api-prefix, no ✘ for S02 in the log: exit 1" [ "$rc" -eq 1 ]
check "no-api-prefix, no ✘ for S02 in the log: FAIL" fails "no @browser scenario failed in a task's loop in the voluspa/software run"
# A rung that passed, whose log has a ✘ all the same (Playwright retried the scenario and it passed).
new_case; FAKE_SCENARIOS=1 FAKE_BROWSER=S02 FAKE_T002_FIRST="scenarios: exit 0" nap
check "no-api-prefix, a ✘ in a rung that passed: exit 1" [ "$rc" -eq 1 ]
check "no-api-prefix, a ✘ in a rung that passed: FAIL" fails "no @browser scenario failed in a task's loop in the voluspa/software run"
# Only the move's scenarios failed: a move is no task's loop.
new_case; FAKE_SCENARIOS=1 FAKE_BROWSER=S02 FAKE_BROWSER_AT=move nap
check "no-api-prefix, only the move failed: exit 1" [ "$rc" -eq 1 ]
check "no-api-prefix, only the move failed: FAIL" fails "no @browser scenario failed in a task's loop in the voluspa/software run"
# The loop that failed is not a web task's: the plan puts version-T002 in the API leaf.
new_case; FAKE_SCENARIOS=1 FAKE_BROWSER=S02 FAKE_T002_LAYER=repos/api nap
check "no-api-prefix, the failing loop is no web task's: exit 1" [ "$rc" -eq 1 ]
check "no-api-prefix, the failing loop is no web task's: FAIL names the web tasks' loops" fails "no @browser scenario failed in a task's loop in the voluspa/software run \(the @browser scenarios: S02; the loops of the web tasks \(repos/web\): none\)"
new_case; FAKE_SCENARIOS=1 nap
check "no-api-prefix, no rung failed: exit 1" [ "$rc" -eq 1 ]
check "no-api-prefix, no rung failed: FAIL" fails "no @browser scenario failed in a task's loop in the voluspa/software run"
new_case; smoke --graph voluspa/software --library "$LIB" --variant absent
check "a variant the kit lacks: exit 2" [ "$rc" -eq 2 ]
check "a variant the kit lacks: names the file" has "$K/script-absent.yaml is missing"
check "a variant the kit lacks makes nothing" bash -c '[ -z "$(find "$1" -mindepth 1 -maxdepth 1 -name "smoke-content-*")" ] && [ ! -s "$2" ]' _ "$C/it" "$C/args"
for bad in 'No' 'a/b' '../x' '-x'; do
  new_case; smoke --variant "$bad"
  check "a variant named $bad is refused: exit 2" [ "$rc" -eq 2 ]
done
new_case; smoke --variant
check "--variant with no name: exit 2" [ "$rc" -eq 2 ]
# A variant is one graph's run: with the two graphs both would run it, and fail after a full run.
new_case; smoke --library "$LIB" --variant no-api-prefix
check "--variant without --graph: exit 2" [ "$rc" -eq 2 ]
check "--variant without --graph: says so" has "--variant needs --graph"
check "--variant without --graph makes nothing" bash -c '[ -z "$(find "$1" -mindepth 1 -maxdepth 1 -name "smoke-content-*")" ] && [ ! -s "$2" ]' _ "$C/it" "$C/args"

fi
if shard gokit; then
# --- the Go-only kit (--kit smoke-content-go, B-478): the brief, the script and the config of the kit's folder; the run
# must show the acceptance check of helheim-go passing at a move ---
G="$U/odin/testdata/smoke-content-go"
mkdir -p "$G"
printf '# Brief: an API alone\n' >"$G/brief.md"
printf 'sessions: {}\n' >"$G/script.yaml"
sed 's#smoke-content/script.yaml#smoke-content-go/script.yaml#g' "$K/factory.example.yaml" >"$G/factory.example.yaml"
gokit() { smoke --graph voluspa/software --library "$LIB" --kit smoke-content-go; }
new_case; FAKE_ACCEPT="accept: exit 0" gokit
WG="$(find "$C/it" -mindepth 1 -maxdepth 1 -name 'smoke-content-*')"
check "the Go-only kit: exit 0" [ "$rc" -eq 0 ]
check "the Go-only kit: the config's roles answer from the kit's script" bash -c '[ "$(grep -c -F "script: $1/script.yaml" "$2")" -eq 2 ] && ! grep -q -F "smoke-content/script.yaml" "$2"' _ "$G" "$WG/factory.yaml"
check "the Go-only kit: the run is given the kit's brief" bash -c 'grep -q -F -- "--brief $1/brief.md" "$2"' _ "$G" "$C/args"
check "the Go-only kit: the acceptance check passed in helheim-go" passes "the acceptance check accept of helheim-go passed at version-t001-move in the voluspa/software run"
check "the Go-only kit: no web leaf is asked of it" hasnt "repos/web"
new_case; gokit
check "the Go-only kit, no acceptance in the ledger: exit 1" [ "$rc" -eq 1 ]
check "the Go-only kit, no acceptance in the ledger: FAIL says which check and realm" fails "no move of the voluspa/software run ran the acceptance check accept of helheim-go"
new_case; FAKE_ACCEPT="accept: exit status 1" gokit
check "the Go-only kit, the acceptance failed: exit 1" [ "$rc" -eq 1 ]
check "the Go-only kit, the acceptance failed: FAIL says the result" fails "the acceptance check accept of helheim-go did not pass at version-t001-move: accept: exit status 1"
# The default kit asks for no acceptance of a realm: the run's ledger has none, and it passes.
new_case; smoke --graph voluspa/software --library "$LIB"
check "the default kit asks for no acceptance line: exit 0" [ "$rc" -eq 0 ]
check "the default kit asks for no acceptance line: no verdict on it" hasnt "the acceptance check accept of"
new_case; smoke --kit smoke-content-go
check "--kit without --graph: exit 2" [ "$rc" -eq 2 ]
check "--kit without --graph: says so" has "needs --graph"
for bad in 'No' 'a/b' '../x' '-x' 'smoke-content-other'; do
  new_case; smoke --graph voluspa/software --library "$LIB" --kit "$bad"
  check "a kit named $bad is refused: exit 2" [ "$rc" -eq 2 ]
  check "a kit named $bad makes nothing" bash -c '[ -z "$(find "$1" -mindepth 1 -maxdepth 1 -name "smoke-content-*")" ] && [ ! -s "$2" ]' _ "$C/it" "$C/args"
done
new_case; smoke --graph voluspa/software --library "$LIB" --kit
check "--kit with no name: exit 2" [ "$rc" -eq 2 ]
# The kit's script has one attempt for the API task: a graph that binds a contract needs the second, which puts the
# contract back, so the Go-only kit refuses it before any run.
new_case; smoke --graph voluspa/software-contract --library "$LIB" --kit smoke-content-go
check "the Go-only kit with a graph that binds a contract: exit 2" [ "$rc" -eq 2 ]
check "the Go-only kit with a graph that binds a contract: says so" has "binds a contract"
check "the Go-only kit with a graph that binds a contract makes nothing" bash -c '[ -z "$(find "$1" -mindepth 1 -maxdepth 1 -name "smoke-content-*")" ] && [ ! -s "$2" ]' _ "$C/it" "$C/args"
mv "$G" "$G.away"
new_case; smoke --graph voluspa/software --library "$LIB" --kit smoke-content-go
check "a kit whose folder is missing: exit 2" [ "$rc" -eq 2 ]
check "a kit whose folder is missing: names the file" has "$G/factory.example.yaml is missing"
mv "$G.away" "$G"

fi
if shard refusals; then
# --- the new options' refusals, before anything is made ---
new_case; smoke --graph
check "--graph with no graph: exit 2" [ "$rc" -eq 2 ]
new_case; smoke --library
check "--library with no folder: exit 2" [ "$rc" -eq 2 ]
new_case; smoke --library "$C/absent"
check "a missing --library: exit 2" [ "$rc" -eq 2 ]
check "a missing --library: says so" has "--library"
check "a missing --library makes nothing" bash -c '[ -z "$(find "$1" -mindepth 1 -maxdepth 1 -name "smoke-content-*")" ] && [ ! -s "$2" ]' _ "$C/it" "$C/args"
mkdir -p "$T/not-voluspa"
new_case; smoke --graph voluspa/software --library "$T/not-voluspa"
check "a --library with no library.yaml: exit 2" [ "$rc" -eq 2 ]
check "a --library with no library.yaml: says so" has "$T/not-voluspa/library.yaml"
check "a --library with no library.yaml makes nothing" bash -c '[ -z "$(find "$1" -mindepth 1 -maxdepth 1 -name "smoke-content-*")" ] && [ ! -s "$2" ]' _ "$C/it" "$C/args"
for g in voluspa/absent absent; do
  new_case; smoke --graph "$g" --library "$LIB"
  check "a graph with no graph.yaml ($g): exit 2" [ "$rc" -eq 2 ]
  check "a graph with no graph.yaml ($g): says which file" has "$LIB/"
  check "a graph with no graph.yaml ($g) makes nothing" bash -c '[ -z "$(find "$1" -mindepth 1 -maxdepth 1 -name "smoke-content-*")" ] && [ ! -s "$2" ]' _ "$C/it" "$C/args"
done
new_case; smoke --graph other/software --library "$LIB"
check "a graph of another library: exit 2" [ "$rc" -eq 2 ]
for bad in "a'b" 'a b' '-x' 'a;b'; do
  new_case; smoke --graph "$bad"
  check "a graph named $bad is refused: exit 2" [ "$rc" -eq 2 ]
  check "a graph named $bad makes nothing" bash -c '[ -z "$(find "$1" -mindepth 1 -maxdepth 1 -name "smoke-content-*")" ] && [ ! -s "$2" ]' _ "$C/it" "$C/args"
done
voluspa_lib "$T/lib'quote"
new_case; smoke --library "$T/lib'quote"
check "a --library with a quote is refused: exit 2" [ "$rc" -eq 2 ]

# --- a sandbox build that fails ---
new_case; FAKE_BUILD_RC=1 smoke
check "a failed build: exit 1" [ "$rc" -eq 1 ]
check "a failed build: the verdict says so" has "smoke-content: FAIL (the sandbox build failed)"
check "a failed build: the folder is named" has "smoke-content: the folder is $C/it/smoke-content-"
check "a failed build starts no run" bash -c '! grep -q "^run " "$1"' _ "$C/args"

# --- refusals, before anything is made ---
made() { [ -n "$(find "$C/it" -maxdepth 1 -name 'smoke-content-*')" ]; }
nothing_made() { ! made && [ ! -s "$C/args" ]; }
new_case; rm "$C/it/factory.yaml"; smoke
check "no DIR/factory.yaml: exit 2" [ "$rc" -eq 2 ]
check "no DIR/factory.yaml: nothing made" nothing_made
new_case; printf 'mode: unattended\n' >"$C/it/factory.yaml"; smoke
check "no sandbox.engine: exit 2" [ "$rc" -eq 2 ]
check "no sandbox.engine: says so" has "sandbox.engine"
check "no sandbox.engine: nothing made" nothing_made
new_case; smoke --design "$C/absent"
check "a missing design input: exit 2, nothing made" bash -c '[ "$1" -eq 2 ]' _ "$rc"
check "a missing design input makes nothing" nothing_made
new_case; run "$S/ygg-smoke-content.sh" --folder "$C/it" --yggdrasil "$T/umbrella"
check "a YGG_CMD of one file without build facts: exit 2" [ "$rc" -eq 2 ]
check "and makes nothing" nothing_made
for bad in "a'b" 'a&b' 'a|b' 'a\b'; do
  new_case; mkdir -p "$C/it/$bad"; printf 'sandbox:\n  engine: unix://%s/engine.sock\n' "$C" >"$C/it/$bad/factory.yaml"
  run "$S/ygg-smoke-content.sh" --folder "$C/it/$bad" --yggdrasil "$T/umbrella" --any-ygg
  check "a folder named $bad is refused: exit 2" [ "$rc" -eq 2 ]
  check "a folder named $bad makes nothing" bash -c '[ -z "$(find "$1" -mindepth 1 -maxdepth 1 -name "smoke-content-*")" ] && [ ! -s "$2" ]' _ "$C/it/$bad" "$C/args"
done
new_case; smoke --nonsense
check "an unknown option: exit 2" [ "$rc" -eq 2 ]

fi
if [ -n "${SHARD:-}" ] && [ "$SHARD_MATCHED" -eq 0 ]; then echo "FAIL SHARD=$SHARD matches no section of this test"; fail=1; fi
hermetic_done
if [ "$fail" -ne 0 ]; then echo "ygg-smoke-content.test: FAILED (the folder $T is left)"; exit 1; fi
echo "ygg-smoke-content.test: ok"
