#!/usr/bin/env bash
# The review-loop smoke (change review-loop, RL-T12): one run of the `software` graph with SCRIPTED agents on a real
# container engine, on a project of a made-up Example Studio with a Go leaf, a web leaf and the runtime realm's
# services, then `ygg approve` and `ygg reject` at the stop the run reaches. No model, no credentials, no money.
#   ygg-smoke-review-loop.sh [--build] [--folder DIR] [--yggdrasil DIR] [--design DIR] [--any-ygg]
# The run is unattended, with `gates: { escalation: stop }`, so a loop that escalates stops it for a person. Three
# tasks in the Go leaf prove one thing each, and a fourth builds the web leaf's page. It prints PASS or FAIL for:
#   - the reviewers (studio-T001): in attempt 1 every check passes and each of the three reviewers looks and raises
#     one finding, whatever the reviewer before it found; the implementer's second prompt holds all three; attempt 2
#     closes them, and the task takes two implementer sessions;
#   - the contract (studio-T002): the task's contract text gives GET /api/version and its work adds that operation to
#     the leaf's openapi.yaml; the pointer-contract gate passes by itself, and its gate file lists the operation;
#   - the service (studio-T003): after the implementer's session this script stops the database of the API leaf's
#     sandbox (the container of the service postgres in the compose project of the container that the run's ledger
#     names, and only when that project is of this run). The check `integration` then runs twice and judges
#     nothing; the run stops (exit code 3) at the escalation check-unavailable, with no finding and no attempt used;
#     `ygg approve` is refused (exit code 2); `ygg reject`, which starts the leaf's sandbox and its database again,
#     runs the checks and the reviewers and no implementer, tells no session the reason, and ends the run done.
# Then NOTE lines: what was stopped, how many other checks met a service that did not answer (the lookup fault of
# backlog B-292 does that, and the same rule takes it), and how many containers of the run are still up. The
# approval and the rejection are not started when the run did not stop at that escalation. The scripted agents
# answer from testdata/smoke-review-loop/ whatever they are told, so nothing here shows what a model would do.
# Needs: DIR/factory.yaml (it names the engine in sandbox.engine; this script never writes it), what ygg-engine.sh
# checks (the engine up and rootless, the devcontainer CLI 0.89.0, the bind mount), podman, jq, git and oasdiff:
# Odin asks the HOST's oasdiff whether a contract change breaks a client, and with none no contract gate passes by
# itself. --yggdrasil is the folder that holds odin, voluspa and the three realms (default: the yggdrasil folder
# beside this repo): it is the realm store, and its voluspa the graph store. --design is the design input of the run
# (default: the test design input of that midgard-react). --build first builds the sandbox images of the realms,
# which a first run needs and which takes many minutes. The ygg is the one from PATH, or YGG_CMD, built from that
# odin (ygg-build.sh; --any-ygg skips the check). Everything goes to a new folder DIR/smoke-review-loop-<time>.*,
# which is kept: the project, the config, the output of the three commands (run.txt, approve.txt, reject.txt),
# fault.txt and report.txt. The run's day budget is kept there too, apart from the operator's. Exit 0 every check
# passed, 1 a check failed, 2 refused before any run.
# Defaults: DIR=$HOME/ygg-it. For tests and other machines: YGG_CMD (how ygg runs), YGG_BIND (the bind mount,
# default /mnt/wsl/ygg-bind), YGG_CLI_VERSION (default 0.89.0), YGG_ENGINE_CHECK=0 (skips ygg-engine.sh) and
# YGG_SMOKE_POLL (the seconds between two looks at the ledger while the run goes on, default 1).
# shellcheck disable=SC2016 # the $ in the jq filters is jq's
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=ygg-build-facts.sh
. "$HERE/ygg-build-facts.sh"
# shellcheck source-path=SCRIPTDIR source=lib/ygg-leaf.sh
. "$HERE/lib/ygg-leaf.sh"
dir="$HOME/ygg-it" umbrella="$(ygg_default_umbrella "$HERE")" design="" build=0 any_ygg=0
usage() { echo "usage: ygg-smoke-review-loop.sh [--build] [--folder DIR] [--yggdrasil DIR] [--design DIR] [--any-ygg]" >&2; exit 2; }
fail() { echo "smoke-review-loop: $*" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --folder) [ $# -ge 2 ] || usage; dir="$2"; shift 2 ;;
    --yggdrasil) [ $# -ge 2 ] || usage; umbrella="$2"; shift 2 ;;
    --design) [ $# -ge 2 ] || usage; design="$2"; shift 2 ;;
    --build) build=1; shift ;;
    --any-ygg) any_ygg=1; shift ;;
    *) usage ;;
  esac
done
bind="${YGG_BIND:-/mnt/wsl/ygg-bind}" poll="${YGG_SMOKE_POLL:-1}"
export PATH="$dir/dc/node_modules/.bin:$PATH"
if [ "${YGG_ENGINE_CHECK:-1}" = 1 ]; then
  engine_env="$("$HERE/ygg-engine.sh" env --folder "$dir")" || exit 2
  eval "$engine_env"
fi
dir="$(cd "$dir" 2>/dev/null && pwd)" || fail "no folder $dir (--folder)"
[ -f "$dir/factory.yaml" ] || fail "$dir/factory.yaml is missing; it names the engine (sandbox.engine)"
engine="$(sed -n 's/^[[:space:]]*engine:[[:space:]]*\([^[:space:]#]*\).*/\1/p' "$dir/factory.yaml" | head -n 1)"
case "$engine" in unix://*) ;; *) fail "sandbox.engine in $dir/factory.yaml is '${engine:-missing}'; it must be a unix:// URL" ;; esac
for tool in jq git podman; do command -v "$tool" >/dev/null 2>&1 || fail "$tool is not installed"; done
command -v oasdiff >/dev/null 2>&1 || fail "oasdiff is not installed: Odin asks the host's oasdiff whether a contract change breaks a client, and with none no contract gate passes by itself; put the oasdiff of the Go realm's image (devcontainer/Containerfile names its release) on PATH"
umbrella="$(cd "$umbrella" 2>/dev/null && pwd)" || fail "no folder $umbrella (--yggdrasil)"
odin="$(ygg_leaf "$umbrella" odin)" voluspa="$(ygg_leaf "$umbrella" voluspa)" midgard="$(ygg_leaf "$umbrella" midgard-react)"
realms_dir="$(dirname "$midgard")" # the folder of the realms: the umbrella, or its realms/
go_realm="$(ygg_leaf "$umbrella" helheim-go)" local_realm="$(ygg_leaf "$umbrella" niflheim-local)"
for f in "$odin" "$voluspa/software/pack.yaml" "$voluspa/software/graph.yaml" "$go_realm/pack.yaml" "$midgard/pack.yaml" "$local_realm/pack.yaml"; do
  [ -e "$f" ] || fail "$f is missing (--yggdrasil)"
done
grep -q '^[[:space:]]*integration:' "$go_realm/pack.yaml" || fail "$go_realm/pack.yaml defines no check integration: the third proof is of that check"
grep -q '^[[:space:]]*postgres:' "$local_realm/pack.yaml" || fail "$local_realm/pack.yaml names no service postgres: the third proof stops that service"
[ -n "$design" ] || design="$midgard/testdata/design-input"
design="$(cd "$design" 2>/dev/null && pwd)" || fail "no design input at $design (--design)"
ygg_guard smoke-review-loop "$odin" "$any_ygg" 0 "${YGG_CMD:-}" || exit 2
ygg="${YGG_CMD:-ygg}"
data="$HERE/testdata/smoke-review-loop"
t1=studio-T001 t2=studio-T002 t3=studio-T003 t4=studio-T004
n1="${t1,,}-implement" g2="${t2,,}-contract-gate" n3="${t3,,}-implement"
operation="GET /api/version (repos/api/openapi.yaml)"
reason="The database answers again: run the checks of this work once more."

work="$(mktemp -d "$dir/smoke-review-loop-$(date +%Y%m%d-%H%M%S).XXXX")"
chmod 755 "$work"
echo "smoke-review-loop: made $work"
project="$work/project"
mkdir -p "$project" "$work/state"
export XDG_STATE_HOME="$work/state"
git -C "$project" init -q -b main
printf 'root: true\nowner: example-studio\nvisibility: private\n' >"$project/umbrella.yaml"
git -C "$project" add umbrella.yaml
git -C "$project" -c user.name=ygg -c user.email=ygg@example.invalid commit -q -m "the project of Example Studio"

# escalation: stop makes an unattended run wait for a person at a loop that escalates, as the other modes do
# (spec §7.2): without it the task of the third proof would be given up and the run would go on.
role="{ agent: scripted, model: none, options: { script: $data/script.yaml } }"
cat >"$work/factory.yaml" <<EOF
mode: unattended
privacy: strict
gates:
  design: auto
  ui: auto
  escalation: stop
roles:
  planner: $role
  designer: $role
  implementer: $role
  reviewer: $role
  retrospective: $role
budget:
  per_run: { tokens: 1000000, turns: 1000 }
  per_day: { tokens: 2000000, turns: 2000 }
sandbox:
  engine: $engine
  mounts:
    - { host: $dir, engine: $bind }
realms:
  dir: $realms_dir
graphs:
  dir: $voluspa
EOF

results=() bad=0
verdict() { # verdict RC DESCRIPTION: PASS when RC is 0
  local line="PASS  $2"
  [ "$1" -eq 0 ] || { line="FAIL  $2"; bad=1; }
  echo "$line"
  results+=("$line")
}
check() { # check DESCRIPTION COMMAND...: PASS when the command succeeds
  local d="$1" rc=0
  shift
  "$@" >/dev/null 2>&1 || rc=$?
  verdict "$rc" "$d"
}
note() { echo "NOTE  $*"; results+=("NOTE  $*"); }

# The ledger of run R, read whole: led FILTER [jq options]. The filter starts with these definitions.
defs='def at(f): (to_entries | map(select(.value | f)) | .[0].key);
def node($n): ."ygg.node.id" == $n;
def starts($n; $a): .event == "loop_attempt" and node($n) and ."ygg.attempt" == $a and ((."ygg.result" // "") | startswith("attempt "));
def unanswered: (."ygg.note" // "") | startswith("a service did not answer: ");
def looked($s; $n): all("spec-compliance", "simplicity", "quality"; . as $r | any($s[]; .event == "node_finished" and node($n + "-" + $r)));'
led() {
  local filter="$1"
  shift
  jq -e -s "$@" "$defs $filter" "$R/ledger.jsonl"
}
task() { # task ID STATUS: features.json says so
  jq -e --arg id "$1" --arg s "$2" 'any(.tasks[]; .id == $id and .status == $s)' "$project/.factory/features.json"
}
looked_first() { # in attempt 1 of the first task every check passed, and then each reviewer looked
  led 'at(starts($n; 1)) as $a | at(starts($n; 2)) as $b | $a != null and $b != null and (.[$a:$b] as $s
    | ([$s[] | select(.event == "check_result")] | length > 0 and all(.[]; (."ygg.result" | endswith(": exit 0")) or unanswered))
      and looked($s; $n))' --arg n "$n1"
}
raised_three() { # in attempt 1 the findings raised are one of each reviewer
  led 'at(starts($n; 1)) as $a | at(starts($n; 2)) as $b | $a != null and $b != null
    and ([.[$a:$b][] | select(.event == "finding_raised") | ."ygg.finding.source"] | sort == ["quality", "simplicity", "spec-compliance"])' --arg n "$n1"
}
told_three() { # the implementer's second prompt holds the three findings, by id
  jq -e '.prompt as $p | all("spec-compliance-1", "simplicity-1", "quality-1"; . as $i | $p | contains("\"id\": \"" + $i + "\""))' "$R/transcripts/$n1-2.json"
}
closed_three() { # attempt 2 closed the three findings, and the loop passed in it
  led 'at(starts($n; 2)) as $b | $b != null
    and ([.[$b:][] | select(.event == "finding_closed") | ."ygg.finding.id"] | sort == ["quality-1", "simplicity-1", "spec-compliance-1"])
    and any(.[]; .event == "loop_attempt" and node($n) and ."ygg.attempt" == 2 and ."ygg.result" == "passed")' --arg n "$n1"
}
two_sessions() { led '[.[] | select(.event == "node_started" and node($n))] | length == 2' --arg n "$n1" && [ ! -e "$R/transcripts/$n1-3.json" ]; }
in_spec() { # the contract check found the move's one operation in the task's contract text
  led 'any(.[]; .event == "pointer_contract_checked" and node($g) and ."ygg.verdict" == "fail" and ((."ygg.result" // "")
    | contains("in the approved spec: the contract text of task " + $t + " holds the 1 operation(s) the move adds (" + $o + ")")))' --arg g "$g2" --arg t "$t2" --arg o "$operation"
}
gate_passed() { led 'any(.[]; .event == "gate_auto_passed" and node($g)) and (any(.[]; .event == "gate_pending" and node($g)) | not)' --arg g "$g2"; }
gate_lists() { # the gate file says it passed by itself, why, and names the one operation
  local f="$R/gates/$g2-1.md"
  grep -q '^- Decision: passed automatically$' "$f" && grep -q '^- In the approved spec: yes: ' "$f" &&
    [ "$(grep '^- Operation added: ' "$f")" = "- Operation added: $operation" ]
}
leaf_has() { git -C "$project/repos/api" show main:openapi.yaml | grep -q '^  /api/version:$'; }
ran_twice() { # before the escalation the check integration ran twice in attempt 1, and neither run judged the work
  led 'at(.event == "escalation" and node($n)) as $e | $e != null
    and ([.[:$e][] | select(.event == "check_result" and node($n) and ((."ygg.result" // "") | startswith("integration:")))]
      | length == 2 and all(.[]; ."ygg.attempt" == 1 and (."ygg.result" | startswith("integration: exit status")) and unanswered))' --arg n "$n3"
}
unavailable() { # the loop stopped with check-unavailable in the attempt it started with, and nothing raised a finding
  led 'any(.[]; .event == "escalation" and node($n) and ."ygg.attempt" == 1 and ."ygg.result" == "stopped" and ((."ygg.note" // "") | startswith("check-unavailable: ")))
    and ([.[] | select(starts($n; .["ygg.attempt"]))] | length == 1)
    and ([.[] | select(.event == "finding_raised" and ((."ygg.node.id" // "") | startswith($n)))] | length == 0)' --arg n "$n3"
}
gate_says() {
  local f="$R/gates/$n3-1.md"
  grep -q '^- Reason: check-unavailable$' "$f" && grep -q -F 'Nothing judged the work: no finding was raised, and no attempt was used.' "$f"
}
after_rejection() { # after the rejection: the checks pass in the same attempt, the reviewers look, no implementer
  led 'at(.event == "gate_rejected" and node($n)) as $j | $j != null and (.[$j:] as $s
    | any($s[]; .event == "check_result" and node($n) and ."ygg.attempt" == 1 and ."ygg.result" == "integration: exit 0")
      and looked($s; $n) and (any($s[]; .event == "node_started" and node($n)) | not)
      and any($s[]; .event == "loop_attempt" and node($n) and ."ygg.attempt" == 1 and ."ygg.result" == "passed"))' --arg n "$n3" &&
    [ ! -e "$R/transcripts/$n3-2.json" ]
}
not_told() { ! grep -q -F -- "$reason" "$R/transcripts/$n3"-*.json; }

# The fault of the third proof, beside the run. Once the implementer's session of studio-T003 has ended, the API
# leaf's sandbox is up and the loop's ladder starts; the check integration is its last rung. The ledger names the
# leaf's container (sandbox_up), the container names its sandbox (the compose project), and the sandbox's service
# postgres is the one container stopped. A project that does not start with the run's own prefix (ygg, then the
# letters and digits of the run's id) is another run's: then nothing is stopped. What was done is in fault.txt.
# It runs in a shell of its own, where a command that fails (no run folder yet, half a ledger line) ends nothing.
fault() {
  local ledger id c p db
  set +e
  while [ ! -e "$work/run.ended" ]; do
    ledger="$(find "$project/.factory/runs" -mindepth 2 -maxdepth 2 -name ledger.jsonl 2>/dev/null | sort | tail -n 1)"
    if [ -n "$ledger" ] && jq -e -R -n --arg n "$n3" '[inputs | fromjson? | select(.event == "node_finished" and ."ygg.node.id" == $n)] | length > 0' "$ledger" >/dev/null 2>&1; then
      id="$(basename "$(dirname "$ledger")")"
      c="$(jq -r -R -n '[inputs | fromjson? | select(.event == "sandbox_up") | (."ygg.note" // "") | select(startswith("repos/api: container ")) | ltrimstr("repos/api: container ")] | last // ""' "$ledger" 2>/dev/null)" || c=""
      [[ $c =~ ^[0-9a-f]{12}$ ]] || { echo "nothing stopped: the ledger of run $id names no container of repos/api"; return 0; }
      p="$(podman inspect --format '{{index .Config.Labels "com.docker.compose.project"}}' "$c" 2>/dev/null)" || p=""
      case "$p" in
        "ygg$(printf '%s' "$id" | tr -cd 'a-z0-9')"?*) ;;
        *) echo "nothing stopped: the container $c is of the sandbox '${p:-unknown}', which is not a sandbox of this run ($id)"; return 0 ;;
      esac
      db="$(podman ps -q --filter "label=com.docker.compose.project=$p" --filter "label=com.docker.compose.service=postgres" 2>/dev/null)" || db=""
      [[ $db =~ ^[0-9a-f]+$ ]] || { echo "nothing stopped: the sandbox $p has not one running container of the service postgres (found: ${db:-none})"; return 0; }
      if podman stop -t 2 "$db" >/dev/null 2>&1; then
        echo "stopped the container $db at $(date -u +%H:%M:%S) UTC: the service postgres of the sandbox $p, which run $id started for repos/api (its container $c)"
      else
        echo "nothing stopped: podman could not stop the container $db of the sandbox $p"
      fi
      return 0
    fi
    sleep "$poll"
  done
  echo "nothing stopped: the run ended before the implementer's session of $t3 did"
}

if [ "$build" -eq 1 ]; then
  eval "$ygg sandbox build --config '$work/factory.yaml' --realm helheim-go --realm midgard-react --realm niflheim-local"
fi

fault >"$work/fault.txt" &
watcher=$!
set +e
began=$SECONDS
eval "$ygg run --project '$project' --config '$work/factory.yaml' --graph software --brief '$data/brief.md' --design '$design'" 2>&1 | tee "$work/run.txt"
run_rc="${PIPESTATUS[0]}"
took=$((SECONDS - began))
: >"$work/run.ended"
wait "$watcher"
set -e
R="$(find "$project/.factory/runs" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort | tail -n 1 || true)"
if [ -z "$R" ]; then
  verdict 1 "the run: ygg run left no run folder (exit $run_rc; its output is $work/run.txt)"
else
  check "the reviewers: in attempt 1 of $t1 every check passed and each of the three reviewers looked" looked_first
  check "the reviewers: each of the three raised one finding in attempt 1 (three reviews, not one)" raised_three
  check "the reviewers: the implementer's second prompt holds all three findings ($R/transcripts/$n1-2.json)" told_three
  check "the reviewers: attempt 2 closed the three findings and the loop passed in it" closed_three
  check "the reviewers: $t1 took two implementer sessions" two_sessions
  check "the contract: Odin found the operation that $t2 adds, GET /api/version, in the task's contract text (pointer_contract_checked)" in_spec
  check "the contract: the gate $g2 passed by itself, with no stop" gate_passed
  check "the contract: the gate file lists GET /api/version as the one operation added ($R/gates/$g2-1.md)" gate_lists
  check "the contract: openapi.yaml on the API leaf's main holds /api/version" leaf_has
  check "the service: the database of the API leaf's sandbox was stopped after the implementer's session of $t3 ($work/fault.txt)" grep -q '^stopped ' "$work/fault.txt"
  rc=0
  [ "$run_rc" -eq 3 ] || rc=1
  verdict "$rc" "the service: ygg run stopped for a person (exit $run_rc, want 3; run ${R##*/}; $took s; its output is $work/run.txt)"
  check "the service: the check integration of $t3 ran twice in attempt 1, and a service did not answer it" ran_twice
  check "the service: the loop stopped with check-unavailable in attempt 1, with no finding and no second attempt" unavailable
  check "the service: the gate file says that nothing judged the work ($R/gates/$n3-1.md)" gate_says
  if [ "$run_rc" -ne 3 ] || ! unavailable >/dev/null 2>&1; then
    note "the approval and the rejection: not started, since the run did not stop at check-unavailable in the loop of $t3"
  else
    set +e
    eval "$ygg approve '${R##*/}' '$n3' --project '$project'" 2>&1 | tee "$work/approve.txt"
    approve_rc="${PIPESTATUS[0]}"
    set -e
    rc=0
    { [ "$approve_rc" -eq 2 ] && grep -q -F 'a check that did not run has passed nothing' "$work/approve.txt"; } || rc=1
    verdict "$rc" "the service: ygg approve is refused (exit $approve_rc, want 2), and says that a check that did not run has passed nothing ($work/approve.txt)"
    if [ "$approve_rc" -eq 0 ]; then
      note "the rejection: not started, since the approval was taken"
    else
      set +e
      began=$SECONDS
      eval "$ygg reject '${R##*/}' '$n3' --reason '$reason' --project '$project'" 2>&1 | tee "$work/reject.txt"
      reject_rc="${PIPESTATUS[0]}"
      took=$((SECONDS - began))
      set -e
      rc=0
      [ "$reject_rc" -eq 0 ] || rc=1
      verdict "$rc" "the service: ygg reject ended the run done (exit $reject_rc, want 0; $took s; its output is $work/reject.txt)"
      check "the service: after the rejection the checks ran again and passed, the three reviewers looked, and no implementer's session started" after_rejection
      check "the service: no session of $t3 was told the reason of the rejection" not_told
    fi
  fi
  rc=0
  { task "$t1" "done" && task "$t2" "done" && task "$t3" "done" && task "$t4" "done"; } >/dev/null 2>&1 || rc=1
  verdict "$rc" "the run: $t1, $t2, $t3 and $t4 are done"
  note "the fault: $(cat "$work/fault.txt")"
  others="$(led '[.[] | select(.event == "check_result" and unanswered and (node($n) | not))] | length' -r --arg n "$n3" 2>/dev/null || true)"
  note "${others:-an unknown number of} other check(s) met a service that did not answer, outside the loop of $t3: a lookup fault of the sandbox does that (backlog B-292), and a check that it stops is asked once more"
  left="$(podman ps --format '{{index .Labels "com.docker.compose.project"}}' 2>/dev/null | grep -c "^ygg$(printf '%s' "${R##*/}" | tr -cd 'a-z0-9')" || true)"
  note "${left:-0} container(s) of the sandboxes of run ${R##*/} are still up"
fi

echo
echo "smoke-review-loop: the folder is $work"
printf '%s\n' "${results[@]}" >"$work/report.txt"
echo "smoke-review-loop: the report is $work/report.txt"
if [ "$bad" -ne 0 ]; then echo "smoke-review-loop: a check failed"; exit 1; fi
echo "smoke-review-loop: every check passed"
