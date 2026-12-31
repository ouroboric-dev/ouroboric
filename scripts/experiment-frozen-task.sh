#!/usr/bin/env bash
# Build a REAL frozen task for the loop experiments (design §5.2, §7a; LX-T07, LX-T10): a project at the pause of a run
# whose upstream nodes (design, spec, conformance, plan, reuse-review) were written by a real planner on a small brief,
# so that every cell of an experiment resumes from the same real plan and runs only the task loop.
#   experiment-frozen-task.sh --out DIR [--brief FILE] [--task ID] [--spec-note TEXT] [--source-outputs DIR] [--keep-source DIR]
#                             [--env FILE] [--folder DIR] [--yggdrasil DIR] [--design DIR] [--wall TIME]
#                             [--describe-contracts] [--dry-run] [--any-ygg]
# --describe-contracts: give the `info` of each task's contract a description when it has none (experiment-freeze.py): the
# realms' contract check fails one without, so a task with a contract of the old plan could never land.
# --spec-note TEXT: the spec's conformance reviewer may find a deviation from the design, which stops the run at the spec
# gate (an unattended run stops there too). With the note, the script approves that gate with it, as the operator would,
# with the code of that stop (--seen) when ygg prints one,
# and the run goes on; without it the source run ends there and the script says so. The note is the fixture author's
# decision, and belongs in the task's description.
# DIR is the frozen task folder: DIR/project (the project paused at the first session of every task) and DIR/factory.yaml
# (the config of the free phase), the layout `experiment.py run --frozen DIR` and experiment_thaw.py take. Made in order:
#   1. the source run (skipped with --source-outputs DIR, which is how the folder is rebuilt, at no cost, from the
#      outputs/ of an earlier source run): `ygg run` of the `software` graph on the brief, with the planner, designer and
#      reviewer roles on Claude Code (sonnet at the endpoint claude, by a run file of this script; the operator's
#      subscription: no per-token bill) and the implementer role
#      SCRIPTED with no steps, so the run ends at the first task and no model ever writes code. --keep-source DIR copies
#      the finished run's outputs/ there (the input of step 2, and what the repo keeps to rebuild the task);
#   2. experiment-freeze.py (--images: the graph may have a UI leaf; --realms: the spec pins the realm versions the store holds now) turns the outputs into DIR/replay.yaml: every upstream step replayed, every task paused;
#   3. the free phase: a new project, every role scripted from replay.yaml, runs to the pause (exit code 4). Its cost is 0.
# It then prints the task a cell takes (the first task of the plan; --task ID refuses any other, since the cells resume at
# the first task that is not done), and writes DIR/frozen.txt (the run id, the task, the plan's tasks, the free phase's
# active time). Exit 0 made, 1 a step failed, 2 refused before any run. The credentials file (default factory.env in
# $YGG_HOME, else ~/.ygg) is optional: when it is there it is loaded in the subshell of the source run, whose output
# goes through a filter that removes the values of the file and of this shell; without the file ygg takes the credential
# from this shell's environment. The config this script writes names no command for a credential. The filter would not
# know one that came from a command: ygg holds it, and only `ygg run report --redact` hides it.
# This script never prints it. --dry-run prints the plan and starts nothing (step 1 is not run; the file is not loaded).
# Needs: DIR/../factory.yaml or --folder DIR/factory.yaml (it names sandbox.engine; never written), what ygg-engine.sh
# checks, python3, uv, git, jq, timeout. YGG_CMD, YGG_ENGINE_CHECK=0 as in
# experiment-freeze-proof.sh.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=yggdrasil-scripts.sh
. "$HERE/yggdrasil-scripts.sh" # sets YGG_SCRIPTS: the helpers moved to yggdrasil (B-541, B-567)
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YGG_SCRIPTS/lib/ygg-home.sh"
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YGG_SCRIPTS/ygg-build-facts.sh"
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YGG_SCRIPTS/lib/ygg-leaf.sh"
spec_note=""
dir="" umbrella="$(ygg_default_umbrella "$YGG_SCRIPTS")" design="" source_outputs="" keep_source="" out="" task=""
brief="$HERE/testdata/loop-tasks/slotbook/1/instruction.md" envfile=""
wall="2h" dry=0 any_ygg=0 describe=""
usage() { echo "usage: experiment-frozen-task.sh --out DIR [--brief FILE] [--task ID] [--spec-note TEXT] [--source-outputs DIR] [--keep-source DIR] [--env FILE] [--folder DIR] [--yggdrasil DIR] [--design DIR] [--wall TIME] [--describe-contracts] [--dry-run] [--any-ygg]" >&2; exit 2; }
fail() { echo "experiment-frozen-task: $*" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --out) [ $# -ge 2 ] || usage; out="$2"; shift 2 ;;
    --brief) [ $# -ge 2 ] || usage; brief="$2"; shift 2 ;;
    --task) [ $# -ge 2 ] || usage; task="$2"; shift 2 ;;
    --source-outputs) [ $# -ge 2 ] || usage; source_outputs="$2"; shift 2 ;;
    --spec-note) [ $# -ge 2 ] || usage; spec_note="$2"; shift 2 ;;
    --keep-source) [ $# -ge 2 ] || usage; keep_source="$2"; shift 2 ;;
    --env) [ $# -ge 2 ] || usage; envfile="$2"; shift 2 ;;
    --folder) [ $# -ge 2 ] || usage; dir="$2"; shift 2 ;;
    --yggdrasil) [ $# -ge 2 ] || usage; umbrella="$2"; shift 2 ;;
    --design) [ $# -ge 2 ] || usage; design="$2"; shift 2 ;;
    --wall) [ $# -ge 2 ] || usage; wall="$2"; shift 2 ;;
    --describe-contracts) describe="--describe-contracts"; shift ;;
    --dry-run) dry=1; shift ;;
    --any-ygg) any_ygg=1; shift ;;
    *) usage ;;
  esac
done
dir="$(ygg_folder "$dir")" || exit 2
[ -n "$envfile" ] || envfile="$(ygg_home)/factory.env" || exit 2
[ -n "$out" ] || usage
for tool in jq python3 git uv timeout; do command -v "$tool" >/dev/null 2>&1 || fail "$tool is not installed"; done
[ -f "$brief" ] || fail "no brief at $brief (--brief)"
brief="$(cd "$(dirname "$brief")" && pwd)/$(basename "$brief")"
dir="$(cd "$dir" 2>/dev/null && pwd)" || fail "no folder $dir (--folder)"
[ -f "$dir/factory.yaml" ] || fail "$dir/factory.yaml is missing; it names the engine (sandbox.engine)"
engine="$(sed -n 's/^[[:space:]]*engine:[[:space:]]*\([^[:space:]#]*\).*/\1/p' "$dir/factory.yaml" | head -n 1)"
case "$engine" in unix://*) ;; *) fail "sandbox.engine in $dir/factory.yaml is '${engine:-missing}'; it must be a unix:// URL" ;; esac
umbrella="$(cd "$umbrella" 2>/dev/null && pwd)" || fail "no folder $umbrella (--yggdrasil)"
odin="$(ygg_leaf "$umbrella" odin)" voluspa="$(ygg_leaf "$umbrella" voluspa)" midgard="$(ygg_leaf "$umbrella" midgard-react)"
realms_dir="$(dirname "$midgard")"
for f in "$odin" "$voluspa/software/graph.yaml" "$midgard/pack.yaml"; do [ -e "$f" ] || fail "$f is missing (--yggdrasil)"; done
[ -n "$design" ] || design="$midgard/testdata/design-input"
design="$(cd "$design" 2>/dev/null && pwd)" || fail "no design input at $design (--design)"
if [ -n "$source_outputs" ]; then
  source_outputs="$(cd "$source_outputs" 2>/dev/null && pwd)" || fail "no folder $source_outputs (--source-outputs)"
  [ -f "$source_outputs/plan.json" ] || fail "$source_outputs holds no plan.json"
else
  # Only a path that does not exist is "no file": a folder or a dangling link there is refused.
  if { [ -e "$envfile" ] || [ -L "$envfile" ]; } && [ ! -f "$envfile" ]; then fail "the credentials file $envfile is not a regular file"; fi
  [ -f "$envfile" ] || echo "experiment-frozen-task: no credentials file at $envfile: the credential comes from this shell's environment"
fi
[ ! -e "$out" ] || [ -z "$(ls -A "$out" 2>/dev/null)" ] || fail "$out is not empty"
if [ "${YGG_ENGINE_CHECK:-1}" = 1 ] && [ "$dry" -eq 0 ]; then
  engine_env="$("$YGG_SCRIPTS/ygg-engine.sh" env --folder "$dir")" || exit 2
  eval "$engine_env"
fi
ygg_guard experiment-frozen-task "$odin" "$any_ygg" "$dry" "${YGG_CMD:-}" || exit 2
ygg="${YGG_CMD:-ygg}"
py() { uv run --no-project --quiet --with PyYAML==6.0.4 python -I "$@"; }

if [ "$dry" -eq 1 ]; then
  echo "experiment-frozen-task: dry run: would make $out"
  if [ -n "$source_outputs" ]; then echo "  1. no source run: the outputs of $source_outputs"
  else echo "  1. a source run of the software graph on $brief, planner/designer/reviewer claude-code:sonnet, implementer scripted with no steps (wall $wall; the credentials file, when there is one, is loaded in that run only)"; fi
  echo "  2. experiment-freeze.py: $out/replay.yaml"
  echo "  3. the free phase: every role scripted from the replay, run to the pause (exit 4)"
  echo "experiment-frozen-task: nothing was started"
  exit 0
fi

mkdir -p "$out"
out="$(cd "$out" && pwd)"
work="$(mktemp -d "$dir/frozen-task-$(date +%Y%m%d-%H%M%S).XXXX")"
chmod 755 "$work"
export XDG_STATE_HOME="$work/state"
mkdir -p "$XDG_STATE_HOME"
echo "experiment-frozen-task: working folder $work (kept); frozen folder $out"

new_project() { # new_project DIR
  mkdir -p "$1"
  git -C "$1" init -q -b main
  printf 'root: true\nowner: example-studio\nvisibility: private\n' >"$1/umbrella.yaml"
  git -C "$1" add umbrella.yaml
  git -C "$1" -c user.name=ygg -c user.email=ygg@example.invalid commit -q -m "the project of Example Studio"
}
config() { # config FILE PLANNER_ROLE IMPLEMENTER_ROLE [ENDPOINTS]: YAML flow maps; scripted roles need no endpoint
  cat >"$1" <<EOF
mode: unattended
privacy: strict
gates:
  design: auto
  ui: auto
  escalation: stop
roles:
  planner: $2
  designer: $2
  implementer: $3
  reviewer: $2
  retrospective: $2
budget:
  per_run: { tokens: 6000000, turns: 600 }
  per_day: { tokens: 12000000, turns: 1200 }
${4:+endpoints: $4
}sandbox:
  engine: $engine
realms:
  dir: $realms_dir
graphs:
  dir: $voluspa
EOF
}
run_dir() { find "$1/.factory/runs" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort | tail -n 1; }

# 1. The source run: the planning nodes for real.
if [ -z "$source_outputs" ]; then
  printf 'steps: {}\n' >"$work/no-steps.yaml"
  new_project "$work/source/project"
  config "$work/source/factory.yaml" "{ agent: claude-code, model: sonnet }" "{ agent: scripted, model: none, options: { script: $work/no-steps.yaml } }" "{ claude: {} }"
  printf 'default: [claude]\n' >"$work/source/serve.yaml"
  redact() {
    (
      { set +x; } 2>/dev/null
      # What the FILE sets is every name that is new or has another value after the load. The values before it are kept in
      # this subshell's variables only: never an argument or a file, and tracing is off.
      declare -A _before=()
      while IFS= read -r _name; do _before[$_name]="${!_name-}"; done < <(compgen -e)
      # The file is loaded once, with the environment as the run has it, so that a command in it answers as it does there.
      # Until that is done, any way out (a failed load, an `exit` in the file) withholds the output and reads it to its
      # end, so the writer is never ended by a closed pipe. fds 3 and 4 keep stdin and stderr out of the load's
      # redirections.
      exec 3<&0 4>&2
      trap 'echo "experiment-frozen-task: the output filter failed or the credentials could not be loaded; the output is withheld" >&4; cat <&3 >/dev/null' EXIT
      # shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
      YGG_LOAD_ENV_FILE="$envfile" . "$YGG_SCRIPTS/lib/load-env.sh" </dev/null || { echo "experiment-frozen-task: the credentials file could not be read" >&2; exit 0; }
      { set +x; } 2>/dev/null # the file may have turned tracing on
      trap - EXIT
      exec 3<&- 4>&-
      _file_set=()
      while IFS= read -r _name; do
        if [[ -z ${_before[$_name]+held} || ${_before[$_name]} != "${!_name-}" ]]; then _file_set+=("$_name"); fi
      done < <(compgen -e)
      python3 -I -u -c '
import os, re, sys
name = re.compile(rb"TOKEN|KEY|SECRET|PASSWORD|CREDENTIAL", re.I)
own = {v for v in (os.environb.get(os.fsencode(n), b"") for n in sys.argv[2:]) if len(v) >= 8}  # set by the file
held = {v for k, v in os.environb.items() if name.search(k) and len(v) >= 8}
vals = sorted(own | held, key=len, reverse=True)
if sys.argv[1] and not held:  # a file was loaded and no secret is known: fail closed
    sys.exit("experiment-frozen-task: nothing to redact: no variable named as a secret holds a value of 8 characters or more")
out = sys.stdout.buffer
for line in sys.stdin.buffer:
    for v in vals:
        line = line.replace(v, b"[REDACTED]")
    out.write(line)
    out.flush()
' "$([ ! -f "$envfile" ] || echo file)" ${_file_set[@]+"${_file_set[@]}"} || { echo "experiment-frozen-task: the output filter failed; the output is withheld" >&2; cat >/dev/null; }
    )
  }
  run_source() {
    (
      { set +x; } 2>/dev/null
      # shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
      YGG_LOAD_ENV_FILE="$envfile" . "$YGG_SCRIPTS/lib/load-env.sh" || { echo "experiment-frozen-task: the credentials file could not be read" >&2; exit 1; }
      timeout --signal=INT --kill-after=2m "$wall" "$ygg" run --project "$work/source/project" --config "$work/source/factory.yaml" --serve "$work/source/serve.yaml" --graph software --brief "$brief" --design "$design" --disposable-clone </dev/null
    )
  }
  echo "experiment-frozen-task: the source run starts (planner sessions are real); its output is in $work/source/run.txt"
  set +e
  run_source 2>&1 | redact >"$work/source/run.txt"
  set -e
  R="$(run_dir "$work/source/project")"
  if [ -n "$spec_note" ] && [ -n "$R" ] && grep -q "stopped at approval point spec-gate" "$work/source/run.txt"; then
    echo "experiment-frozen-task: the run stopped at the spec gate; approving it with the note"
    # The approval is for this stop, named by its code; an older ygg prints none.
    "$ygg" view status "${R##*/}" --project "$work/source/project" >"$work/source/status.txt" 2>&1 || { echo "experiment-frozen-task: ygg view status refused the source run: $(cat "$work/source/status.txt")" >&2; exit 1; }
    code="$(sed -n 's/^seen: *//p' "$work/source/status.txt" | head -n 1)"
    approve_source() {
      (
        { set +x; } 2>/dev/null
        # shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
        YGG_LOAD_ENV_FILE="$envfile" . "$YGG_SCRIPTS/lib/load-env.sh" || { echo "experiment-frozen-task: the credentials file could not be read" >&2; exit 1; }
        timeout --signal=INT --kill-after=2m "$wall" "$ygg" run approve "${R##*/}" spec-gate ${code:+--seen "$code"} --note "$spec_note" --project "$work/source/project" </dev/null
      )
    }
    set +e
    approve_source 2>&1 | redact >>"$work/source/run.txt"
    set -e
  fi
  [ -n "$R" ] && [ -f "$R/outputs/plan.json" ] || { echo "experiment-frozen-task: the source run left no outputs/plan.json; see $work/source/run.txt" >&2; exit 1; }
  source_outputs="$R/outputs"
  echo "experiment-frozen-task: the source run is $R"
fi
if [ -n "$keep_source" ]; then
  mkdir -p "$keep_source"
  cp -- "$source_outputs"/*.json "$keep_source"/
fi

# 2. The freeze.
py "$HERE/experiment-freeze.py" --outputs "$source_outputs" --out "$out/replay.yaml" --images --realms "$realms_dir" $describe >"$work/freeze.txt" 2>&1 || { cat "$work/freeze.txt" >&2; exit 1; }
tail -n 1 "$work/freeze.txt"
first_task="$(jq -r '.tasks[0].id' "$source_outputs/plan.json")"
if [ -n "$task" ] && [ "$task" != "$first_task" ]; then
  echo "experiment-frozen-task: --task $task is not the first task of the plan ($first_task): a cell resumes at the first task that is not done" >&2
  exit 1
fi
task="$first_task"

# 3. The free phase.
replay="{ agent: scripted, model: none, options: { script: $out/replay.yaml } }"
rm -rf -- "$out/project" "$out/factory.yaml"
new_project "$out/project"
config "$out/factory.yaml" "$replay" "$replay"
set +e
eval "$ygg run --project '$out/project' --config '$out/factory.yaml' --graph software --brief '$brief' --design '$design' --disposable-clone" </dev/null >"$work/free.txt" 2>&1
free_rc=$?
set -e
FR="$(run_dir "$out/project")"
if [ "$free_rc" -ne 4 ] || [ -z "$FR" ]; then
  echo "experiment-frozen-task: the free phase ended with exit $free_rc, wanted 4 (paused at the first task); see $work/free.txt" >&2
  exit 1
fi
run_id="${FR##*/}"
metrics="$work/free-metrics.json"
eval "$ygg view metrics '$run_id' --json --project '$out/project'" >"$metrics" 2>"$work/free-metrics.err" || true
upstream_ms="$(jq -r '.time.active_ms // 0' "$metrics" 2>/dev/null || echo 0)"
cost="$(jq -r '.usage.cost_usd // "unknown"' "$metrics" 2>/dev/null || echo unknown)"
{
  echo "run: $run_id"
  echo "task: $task"
  echo "tasks: $(jq -r '[.tasks[].id] | join(" ")' "$source_outputs/plan.json")"
  echo "free_phase_active_ms: $upstream_ms"
  echo "free_phase_cost_usd: $cost"
} >"$out/frozen.txt"
echo "experiment-frozen-task: made the frozen task $out (run $run_id, task $task, the free phase took ${upstream_ms} ms and cost $cost USD)"
