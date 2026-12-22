#!/usr/bin/env bash
# The freeze proof of the loop experiments (LX-T07): the freeze and the thaw of design §5.2, on a real container engine
# with SCRIPTED agents. No model, no credentials, no money.
#   experiment-freeze-proof.sh [--folder DIR] [--yggdrasil DIR] [--design DIR] [--source-outputs DIR] [--any-ygg]
# What it does, in a new folder DIR/freeze-proof-<time>.*, which is kept:
#   1. a source run: the `software` graph on the give-up smoke's project (testdata/smoke-giveup, a made-up Example
#      Studio with a Go leaf and a web leaf), every role scripted; its outputs/ folder is what a finished run leaves.
#      --source-outputs DIR uses the outputs/ of a finished run instead (it skips this step);
#   2. experiment-freeze.py turns those outputs into replay.yaml, which pauses at the implement node of each task;
#   3. the free phase: a new project, every role replaying that script, runs to the pause (exit code 4);
#   4. the frozen project is copied twice, and each copy is thawed: the implementer's script is swapped for another and
#      `ygg run resume` goes on. Cell one writes the code at the first attempt, cell two at the second. Both resumes land
#      status-T001, and pause again at status-T002 (exit code 4: the freeze ends at the tasks).
# It prints PASS or FAIL for each check, then NOTE lines (the numbers the KPIs make of each cell), and exit 0 when
# every check passed, 1 when a check failed, 2 when refused before any run. The checks are in the order of the steps.
# Needs: DIR/factory.yaml (it names sandbox.engine; this script never writes it), what ygg-engine.sh checks, jq,
# python3, git, uv. --yggdrasil is the folder that holds odin, voluspa and the realms (default: the one beside this
# repo). --design is the design input (default: the one of midgard-react's testdata). The ygg is the one from PATH, or
# YGG_CMD (ygg-build.sh; --any-ygg skips the check of which odin built it). The sandbox images of the realms must exist
# (`ygg sandbox build`, or ygg-smoke-giveup.sh --build once). For tests and other machines: YGG_CMD and YGG_ENGINE_CHECK=0 (skips
# ygg-engine.sh).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=lib/ygg-home.sh
. "$HERE/lib/ygg-home.sh"
# shellcheck source-path=SCRIPTDIR source=ygg-build-facts.sh
. "$HERE/ygg-build-facts.sh"
# shellcheck source-path=SCRIPTDIR source=lib/ygg-leaf.sh
. "$HERE/lib/ygg-leaf.sh"
dir="" umbrella="$(ygg_default_umbrella "$HERE")" design="" source_outputs="" any_ygg=0
usage() { echo "usage: experiment-freeze-proof.sh [--folder DIR] [--yggdrasil DIR] [--design DIR] [--source-outputs DIR] [--any-ygg]" >&2; exit 2; }
fail() { echo "experiment-freeze-proof: $*" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --folder) [ $# -ge 2 ] || usage; dir="$2"; shift 2 ;;
    --yggdrasil) [ $# -ge 2 ] || usage; umbrella="$2"; shift 2 ;;
    --design) [ $# -ge 2 ] || usage; design="$2"; shift 2 ;;
    --source-outputs) [ $# -ge 2 ] || usage; source_outputs="$2"; shift 2 ;;
    --any-ygg) any_ygg=1; shift ;;
    *) usage ;;
  esac
done
dir="$(ygg_folder "$dir")" || exit 2
export PATH="$dir/dc/node_modules/.bin:$PATH"
if [ "${YGG_ENGINE_CHECK:-1}" = 1 ]; then
  engine_env="$("$HERE/ygg-engine.sh" env --folder "$dir")" || exit 2
  eval "$engine_env"
fi
dir="$(cd "$dir" 2>/dev/null && pwd)" || fail "no folder $dir (--folder)"
[ -f "$dir/factory.yaml" ] || fail "$dir/factory.yaml is missing; it names the engine (sandbox.engine)"
engine="$(sed -n 's/^[[:space:]]*engine:[[:space:]]*\([^[:space:]#]*\).*/\1/p' "$dir/factory.yaml" | head -n 1)"
case "$engine" in unix://*) ;; *) fail "sandbox.engine in $dir/factory.yaml is '${engine:-missing}'; it must be a unix:// URL" ;; esac
for tool in jq python3 git uv; do command -v "$tool" >/dev/null 2>&1 || fail "$tool is not installed"; done
umbrella="$(cd "$umbrella" 2>/dev/null && pwd)" || fail "no folder $umbrella (--yggdrasil)"
odin="$(ygg_leaf "$umbrella" odin)" voluspa="$(ygg_leaf "$umbrella" voluspa)" midgard="$(ygg_leaf "$umbrella" midgard-react)"
realms_dir="$(dirname "$midgard")"
for f in "$odin" "$voluspa/software/graph.yaml" "$midgard/pack.yaml"; do [ -e "$f" ] || fail "$f is missing (--yggdrasil)"; done
[ -n "$design" ] || design="$midgard/testdata/design-input"
design="$(cd "$design" 2>/dev/null && pwd)" || fail "no design input at $design (--design)"
if [ -n "$source_outputs" ]; then
  source_outputs="$(cd "$source_outputs" 2>/dev/null && pwd)" || fail "no folder $source_outputs (--source-outputs)"
  [ -f "$source_outputs/plan.json" ] || fail "$source_outputs holds no plan.json"
fi
ygg_guard experiment-freeze-proof "$odin" "$any_ygg" 0 "${YGG_CMD:-}" || exit 2
ygg="${YGG_CMD:-ygg}"
data="$HERE/testdata/smoke-giveup"
task=status-T001 next_task=status-T002

work="$(mktemp -d "$dir/freeze-proof-$(date +%Y%m%d-%H%M%S).XXXX")"
chmod 755 "$work"
echo "experiment-freeze-proof: made $work"
export XDG_STATE_HOME="$work/state"
mkdir -p "$XDG_STATE_HOME"

results=() bad=0
verdict() { local line="PASS  $2"; [ "$1" -eq 0 ] || { line="FAIL  $2"; bad=1; }; echo "$line"; results+=("$line"); }
check() { local d="$1" rc=0; shift; "$@" >/dev/null 2>&1 || rc=$?; verdict "$rc" "$d"; }
note() { echo "NOTE  $*"; results+=("NOTE  $*"); }
finish() {
  echo
  echo "experiment-freeze-proof: the folder is $work"
  printf '%s\n' "${results[@]}" >"$work/report.txt"
  if [ "$bad" -ne 0 ]; then echo "experiment-freeze-proof: a check failed"; exit 1; fi
  echo "experiment-freeze-proof: every check passed"
  exit 0
}
py() { uv run --no-project --quiet --with PyYAML==6.0.4 python -I "$@"; }

new_project() { # new_project DIR
  mkdir -p "$1"
  git -C "$1" init -q -b main
  printf 'root: true\nowner: example-studio\nvisibility: private\n' >"$1/umbrella.yaml"
  git -C "$1" add umbrella.yaml
  git -C "$1" -c user.name=ygg -c user.email=ygg@example.invalid commit -q -m "the project of Example Studio"
}
config() { # config FILE SCRIPT [IMPLEMENTER_SCRIPT]: every role scripted from SCRIPT; the implementer from the third word
  local role="{ agent: scripted, model: none, options: { script: $2 } }" impl="{ agent: scripted, model: none, options: { script: ${3:-$2} } }"
  cat >"$1" <<EOF
mode: unattended
privacy: strict
gates:
  design: auto
  ui: auto
  escalation: stop
roles:
  planner: $role
  designer: $role
  implementer: $impl
  reviewer: $role
  retrospective: $role
budget:
  per_run: { tokens: 1000000, turns: 1000 }
  per_day: { tokens: 2000000, turns: 2000 }
sandbox:
  engine: $engine
realms:
  dir: $realms_dir
graphs:
  dir: $voluspa
EOF
}
run_dir() { find "$1/.factory/runs" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort | tail -n 1; }
metrics() { eval "$ygg view metrics '$1' --json --project '$2'"; } # metrics RUN PROJECT
# shellcheck disable=SC2329 # run through bash -c with declare -f
task_is() { jq -e --arg id "$2" --arg s "$3" 'any(.tasks[]; .id == $id and .status == $s)' "$1"; }

# 1. The source run.
if [ -z "$source_outputs" ]; then
  mkdir -p "$work/source"
  new_project "$work/source/project"
  config "$work/source/factory.yaml" "$data/script.yaml"
  set +e
  eval "$ygg run --project '$work/source/project' --config '$work/source/factory.yaml' --graph software --brief '$data/brief.md' --design '$design'" >"$work/source/run.txt" 2>&1
  rc=$?
  set -e
  R="$(run_dir "$work/source/project")"
  # The give-up script's first task gives its loop up, so the run ends with tasks given up (5), or stops (3) at the escalation.
  check "the source run: it ended with exit code 3 or 5 and left outputs/plan.json (exit $rc; $work/source/run.txt)" \
    bash -c "[ $rc -eq 5 ] || [ $rc -eq 3 ]; [ -f '$R/outputs/plan.json' ]"
  source_outputs="$R/outputs"
fi
[ -f "$source_outputs/plan.json" ] || { finish; }

# 2. The freeze.
rc=0
py "$HERE/experiment-freeze.py" --outputs "$source_outputs" --out "$work/replay.yaml" --images >"$work/freeze.txt" 2>&1 || rc=$?
verdict "$rc" "the freeze: experiment-freeze.py wrote replay.yaml ($(tail -n 1 "$work/freeze.txt"))"
[ "$rc" -eq 0 ] || finish

# 3. The free phase.
new_project "$work/frozen/project"
config "$work/frozen/factory.yaml" "$work/replay.yaml"
set +e
eval "$ygg run --project '$work/frozen/project' --config '$work/frozen/factory.yaml' --graph software --brief '$data/brief.md' --design '$design'" >"$work/frozen/run.txt" 2>&1
free_rc=$?
set -e
FR="$(run_dir "$work/frozen/project")"
run_id="${FR##*/}"
rc=0
{ [ "$free_rc" -eq 4 ] && [ -n "$FR" ]; } || rc=1
verdict "$rc" "the free phase: ygg run paused at the first task (exit $free_rc, want 4; run $run_id; $work/frozen/run.txt)"
[ "$rc" -eq 0 ] || finish
metrics "$run_id" "$work/frozen/project" >"$work/frozen/metrics.json" 2>"$work/frozen/metrics.err" || true
check "the free phase: $task is not done and no session cost anything" \
  bash -c "! jq -e --arg id '$task' 'any(.tasks[]; .id == \$id and .status == \"done\")' '$work/frozen/metrics.json' && jq -e '.usage.cost_usd == 0' '$work/frozen/metrics.json'"
upstream_ms="$(jq -r '.time.active_ms' "$work/frozen/metrics.json")"
note "the free phase took $upstream_ms ms of active time (the upstream_ms of a cell)"
cp -- "$FR/ledger.jsonl" "$work/frozen/ledger.at-pause.jsonl"
prefix_lines="$(wc -l <"$work/frozen/ledger.at-pause.jsonl")"

# 4. The thaw: the scripts of the thawed roles. Both are the give-up script with the sessions of the first task changed.
# A script answers by the number of the session of its node, and the pause of the free phase was session 1 of the
# implementer: so the first session after the thaw is the second. The reviewers answer "no findings" at each number.
py - "$data/script.yaml" "$work" <<'PY'
import json, sys
import yaml
doc = yaml.safe_load(open(sys.argv[1]))
steps = doc["steps"]
t1 = steps["status-t001-implement"]  # three sessions with no code, then the one that writes it
pause = {"error": "pause here: the freeze ends at the tasks", "kind": "quota"}
steps["status-t002-implement"] = [pause, pause]
for reviewer in ("spec-compliance", "simplicity", "quality"):
    key = f"status-t001-implement-{reviewer}"
    steps[key] = steps[key] * 3
variants = {"first-attempt": [pause, t1[3]], "second-attempt": [pause, t1[0], t1[3]]}
for name, sessions in variants.items():
    steps["status-t001-implement"] = sessions
    with open(f"{sys.argv[2]}/thaw-{name}.yaml", "w") as f:
        json.dump(doc, f, indent=1)
PY
cell() { # cell NAME: thaw the frozen project into a folder of its own, give the roles the NAME script, resume
  local name="$1" cdir="$work/$1" rc=0
  python3 -I "$HERE/experiment_thaw.py" --frozen "$work/frozen" --cell "$cdir" >/dev/null
  config "$cdir/factory.yaml" "$work/thaw-$name.yaml"
  eval "$ygg run resume '$run_id' --project '$cdir/project'" >"$cdir/resume.txt" 2>&1 || rc=$?
  echo "$rc" >"$cdir/rc"
  metrics "$run_id" "$cdir/project" >"$cdir/metrics.json" 2>"$cdir/metrics.err" || true
}
upstream_sessions() { # upstream_sessions NAME: sessions that started after the pause, for a node that is not a task's
  tail -n +"$((prefix_lines + 1))" "$work/$1/project/.factory/runs/$run_id/ledger.jsonl" |
    jq -r 'select(.event == "node_started") | ."ygg.node.id"' | grep -v '^status-t00[12]-' || true
}
for name in first-attempt second-attempt; do
  cell "$name"
  c="$work/$name"
  check "the thaw ($name): ygg run resume ended paused at $next_task (exit $(cat "$c/rc"), want 4; $c/resume.txt)" bash -c "[ \"\$(cat '$c/rc')\" -eq 4 ]"
  check "the thaw ($name): $task is done and $next_task is not" bash -c "$(declare -f task_is); task_is '$c/metrics.json' $task done && ! task_is '$c/metrics.json' $next_task done"
  check "the thaw ($name): the ledger starts with the frozen ledger, unchanged" \
    bash -c "head -n $prefix_lines '$c/project/.factory/runs/$run_id/ledger.jsonl' | cmp -s - '$work/frozen/ledger.at-pause.jsonl'"
  again="$(upstream_sessions "$name")"
  rc=0
  [ -z "$again" ] || rc=1
  verdict "$rc" "the thaw ($name): no upstream node ran again after the pause${again:+ (ran: $(echo "$again" | paste -sd' '))}"
done
a_attempts="$(jq -r --arg id "$task" '.tasks[] | select(.id == $id) | .attempts' "$work/first-attempt/metrics.json")"
b_attempts="$(jq -r --arg id "$task" '.tasks[] | select(.id == $id) | .attempts' "$work/second-attempt/metrics.json")"
check "the thaw: the two cells differ ($task took $a_attempts attempt(s), then $b_attempts)" bash -c "[ '$a_attempts' != '$b_attempts' ] && [ '$a_attempts' = 1 ]"
# The KPIs of each cell, as the runner reads them: the active time less the free phase.
for name in first-attempt second-attempt; do
  kpis="$(py - "$HERE" "$work/$name/metrics.json" "$task" "$upstream_ms" <<'PY' 2>&1
import json, sys
sys.path.insert(0, sys.argv[1])
import experiment_kpis as ek
m = json.load(open(sys.argv[2]))
k = ek.cell_kpis(m, sys.argv[3], None, int(sys.argv[4]))
print(ek.classify(m, sys.argv[3], None)[0], json.dumps({x: k[x] for x in ("active_time_min", "attempts", "turns", "tokens_in")}))
PY
)" || true
  note "$name KPIs: $kpis"
  check "the KPIs ($name): the cell classifies as pass, and its active time is positive and less than its run's" \
    bash -c "case '$kpis' in 'pass '*) ;; *) exit 1;; esac; jq -e '.time.active_ms > $upstream_ms' '$work/$name/metrics.json'"
done
finish
