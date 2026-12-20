#!/usr/bin/env bash
# The give-up smoke (change given-up-tasks, GU-T08): one run of the `software` graph with SCRIPTED agents on a real
# container engine, on a project of a made-up Example Studio with a Go leaf, a web leaf and the runtime realm's
# services, and then `ygg retry` on that run. No model, no credentials, no money.
#   ygg-smoke-giveup.sh [--build] [--folder DIR] [--yggdrasil DIR] [--design DIR] [--any-ygg]
# The run is unattended. The implementer of its first task, status-T001 in the Go leaf, writes a test and no code
# three times, so the task's loop gives up; the second task, status-T002 in the web leaf, depends on it. The retry
# gives a reason, and the implementer's fourth session writes the code. It prints PASS or FAIL for:
#   - the run ended with tasks given up (exit code 5);
#   - the prompts of the spec's and the plan's sessions hold, in the section realm_rules, the rules file of the Go
#     realm and of the web realm (the same words anywhere else in the prompt do not count);
#   - status-T001 is blocked, and status-T002 is blocked because it depends on it;
#   - `ygg retry RUN status-T001 --reason ...` ended done (exit code 0);
#   - the ledger records the retry (task_retried) with the reason and both tasks;
#   - the implementer's fourth session of status-T001 was told the reason;
#   - both tasks are done.
# The retry is not started when the run did not end with exit code 5. The scripted agents answer from
# testdata/smoke-giveup/ whatever they are told, so nothing here shows that a model would follow the realms' rules or
# the reason.
# Needs: DIR/factory.yaml (it names the engine in sandbox.engine; this script never writes it), what ygg-engine.sh
# checks (the engine up and rootless, the devcontainer CLI 0.89.0, the bind mount), jq, python3 and git. --yggdrasil
# is the folder that holds odin, voluspa and the three realms (default: the yggdrasil folder beside this repo): it is the
# realm store, and its voluspa the graph store. --design is the design input of the run (default: the test design
# input of that midgard-react). --build first builds the sandbox images of the realms, which a first run needs and
# which takes many minutes. The ygg is the one from PATH, or YGG_CMD, built from that odin (ygg-build.sh;
# --any-ygg skips the check). Everything goes to a new folder DIR/smoke-giveup-<time>.*, which is kept: the project,
# the config, the output of the run and of the retry (run.txt, retry.txt) and report.txt. The run's day budget is
# kept there too, apart from the operator's. Exit 0 every check passed, 1 a check failed, 2 refused before any run.
# Defaults: DIR=$HOME/ygg-it. For tests and other machines: YGG_CMD (how ygg runs), YGG_BIND (the bind mount,
# default /mnt/wsl/ygg-bind), YGG_CLI_VERSION (default 0.89.0) and YGG_ENGINE_CHECK=0 (skips ygg-engine.sh).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=ygg-build-facts.sh
. "$HERE/ygg-build-facts.sh"
# shellcheck source-path=SCRIPTDIR source=lib/ygg-leaf.sh
. "$HERE/lib/ygg-leaf.sh"
dir="$HOME/ygg-it" umbrella="$(ygg_default_umbrella "$HERE")" design="" build=0 any_ygg=0
usage() { echo "usage: ygg-smoke-giveup.sh [--build] [--folder DIR] [--yggdrasil DIR] [--design DIR] [--any-ygg]" >&2; exit 2; }
fail() { echo "smoke-giveup: $*" >&2; exit 2; }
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
bind="${YGG_BIND:-/mnt/wsl/ygg-bind}"
export PATH="$dir/dc/node_modules/.bin:$PATH"
if [ "${YGG_ENGINE_CHECK:-1}" = 1 ]; then
  engine_env="$("$HERE/ygg-engine.sh" env --folder "$dir")" || exit 2
  eval "$engine_env"
fi
dir="$(cd "$dir" 2>/dev/null && pwd)" || fail "no folder $dir (--folder)"
[ -f "$dir/factory.yaml" ] || fail "$dir/factory.yaml is missing; it names the engine (sandbox.engine)"
engine="$(sed -n 's/^[[:space:]]*engine:[[:space:]]*\([^[:space:]#]*\).*/\1/p' "$dir/factory.yaml" | head -n 1)"
case "$engine" in unix://*) ;; *) fail "sandbox.engine in $dir/factory.yaml is '${engine:-missing}'; it must be a unix:// URL" ;; esac
for tool in jq python3 git; do command -v "$tool" >/dev/null 2>&1 || fail "$tool is not installed"; done
umbrella="$(cd "$umbrella" 2>/dev/null && pwd)" || fail "no folder $umbrella (--yggdrasil)"
odin="$(ygg_leaf "$umbrella" odin)" voluspa="$(ygg_leaf "$umbrella" voluspa)" midgard="$(ygg_leaf "$umbrella" midgard-react)"
realms_dir="$(dirname "$midgard")" # the folder of the realms: the umbrella, or its realms/
go_realm="$(ygg_leaf "$umbrella" helheim-go)" local_realm="$(ygg_leaf "$umbrella" niflheim-local)"
for f in "$odin" "$voluspa/software/pack.yaml" "$voluspa/software/graph.yaml" "$go_realm/pack.yaml" "$midgard/pack.yaml" "$local_realm/pack.yaml"; do
  [ -e "$f" ] || fail "$f is missing (--yggdrasil)"
done
grep -q 'realm_rules' "$voluspa/software/graph.yaml" || fail "$voluspa/software/graph.yaml names no input realm_rules: the spec and the plan of this voluspa read no realm rules"
[ -n "$design" ] || design="$midgard/testdata/design-input"
design="$(cd "$design" 2>/dev/null && pwd)" || fail "no design input at $design (--design)"
ygg_guard smoke-giveup "$odin" "$any_ygg" 0 "${YGG_CMD:-}" || exit 2
ygg="${YGG_CMD:-ygg}"
data="$HERE/testdata/smoke-giveup"
given_up=status-T001 dependent=status-T002
reason="The test has no code to test: write the package internal/version with the function Said, as the task says."

work="$(mktemp -d "$dir/smoke-giveup-$(date +%Y%m%d-%H%M%S).XXXX")"
chmod 755 "$work"
echo "smoke-giveup: made $work"
project="$work/project"
mkdir -p "$project" "$work/state"
export XDG_STATE_HOME="$work/state"
git -C "$project" init -q -b main
printf 'root: true\nowner: example-studio\nvisibility: private\n' >"$project/umbrella.yaml"
git -C "$project" add umbrella.yaml
git -C "$project" -c user.name=ygg -c user.email=ygg@example.invalid commit -q -m "the project of Example Studio"

# The config says nothing of the escalation: an unattended run then gives up the task whose loop gave up (spec §7.2).
role="{ agent: scripted, model: none, options: { script: $data/script.yaml } }"
cat >"$work/factory.yaml" <<EOF
mode: unattended
privacy: strict
gates:
  design: auto
  ui: auto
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

# rules TRANSCRIPT REALM FILE...: the section realm_rules of the session's prompt has a heading for each realm, and
# under it the first line of the realm's rules file FILE.
rules() {
  python3 -I - "$@" <<'PY'
import json, re, sys
prompt = json.load(open(sys.argv[1], encoding="utf-8"))["prompt"]
found = re.search(r"^## Input: realm_rules\n(.*?)(?=^## Input: |\Z)", prompt, re.M | re.S)
if not found:
    sys.exit(1)
parts = re.split(r"^### Realm ", found.group(1), flags=re.M)[1:]
for realm, path in zip(sys.argv[2::2], sys.argv[3::2]):
    first = open(path, encoding="utf-8").readline().rstrip("\n")
    if not first or not any(p.startswith(realm + " ") and ("\n" + first + "\n") in p for p in parts):
        sys.exit(1)
PY
}
task() { # task ID STATUS [WHY]: features.json says so; WHY is a part of the task's reason
  jq -e --arg id "$1" --arg s "$2" --arg w "${3:-}" \
    'any(.tasks[]; .id == $id and .status == $s and ((.why // "") | contains($w)))' "$project/.factory/features.json"
}
retried() { # retried: the ledger of run R has the retry of the given-up task, with the reason and both tasks
  jq -e -s --arg t "${given_up,,}" --arg n "$reason" --arg a "$given_up" --arg b "$dependent" \
    'any(.[]; .event == "task_retried" and ."ygg.task.id" == $t and ."ygg.note" == $n
       and ((."ygg.result" // "") | split(" ") | (index($a) != null and index($b) != null)))' "$R/ledger.jsonl"
}
told() { # told TRANSCRIPT TEXT: the session's prompt holds the text
  jq -e --arg t "$2" '.prompt | contains($t)' "$1"
}

if [ "$build" -eq 1 ]; then
  eval "$ygg sandbox build --config '$work/factory.yaml' --realm helheim-go --realm midgard-react --realm niflheim-local"
fi

set +e
eval "$ygg run --project '$project' --config '$work/factory.yaml' --graph software --brief '$data/brief.md' --design '$design'" 2>&1 | tee "$work/run.txt"
run_rc="${PIPESTATUS[0]}"
set -e
R="$(find "$project/.factory/runs" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort | tail -n 1 || true)"
rc=0
{ [ "$run_rc" -eq 5 ] && [ -n "$R" ]; } || rc=1
verdict "$rc" "the run: ygg run ended with tasks given up (exit $run_rc, want 5; run ${R##*/}; its output is $work/run.txt)"
api_rules="$go_realm/templates/api/AGENTS.md" web_rules="$midgard/templates/web/AGENTS.md"
if [ -n "$R" ]; then
  for stage in spec plan; do
    check "the run: the $stage session was given the rules files of helheim-go and midgard-react, in realm_rules ($R/transcripts/$stage-1.json)" \
      rules "$R/transcripts/$stage-1.json" helheim-go "$api_rules" midgard-react "$web_rules"
  done
  check "the run: $given_up is blocked: its loop gave up" task "$given_up" blocked
  check "the run: $dependent is blocked, because it depends on $given_up" task "$dependent" blocked "depends on $given_up"
fi

if [ "$run_rc" -ne 5 ] || [ -z "$R" ]; then
  note "the retry: not started, since the run did not end with tasks given up"
else
  set +e
  eval "$ygg retry '${R##*/}' '$given_up' --reason '$reason' --project '$project'" 2>&1 | tee "$work/retry.txt"
  retry_rc="${PIPESTATUS[0]}"
  set -e
  rc=0
  [ "$retry_rc" -eq 0 ] || rc=1
  verdict "$rc" "the retry: ygg retry ended done (exit $retry_rc, want 0; its output is $work/retry.txt)"
  check "the retry: the ledger records task_retried for $given_up, with the reason and both tasks" retried
  check "the retry: the fourth session of $given_up's implementer was told the reason ($R/transcripts/${given_up,,}-implement-4.json)" \
    told "$R/transcripts/${given_up,,}-implement-4.json" "$reason"
  rc=0
  { task "$given_up" "done" && task "$dependent" "done"; } >/dev/null 2>&1 || rc=1
  verdict "$rc" "the retry: $given_up and $dependent are done"
fi

echo
echo "smoke-giveup: the folder is $work"
printf '%s\n' "${results[@]}" >"$work/report.txt"
echo "smoke-giveup: the report is $work/report.txt"
if [ "$bad" -ne 0 ]; then echo "smoke-giveup: a check failed"; exit 1; fi
echo "smoke-giveup: every check passed"
