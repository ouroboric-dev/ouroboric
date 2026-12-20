#!/usr/bin/env bash
# The screen smoke (change screen-model, SM-T09): two runs of the `software` graph with SCRIPTED agents on a real
# container engine, on one project of a made-up Example Studio with one web leaf. No model, no credentials, no money.
#   ygg-smoke-screens.sh [--build] [--folder DIR] [--yggdrasil DIR] [--design DIR] [--any-ygg]
# The first run creates the web leaf from midgard-react's template. Its first task writes a screen in the screen
# model's parts; its second task's first attempt writes a view that calls fetch, and its second attempt moves the
# call into a hook. The second run adds a screen to the same project. It prints PASS or FAIL for:
#   - each run ended done;
#   - the first run's ui-design session was told of no earlier design ("None.");
#   - the leaf's main holds screen-model.md, and the first task passed the rung boundaries, which read the leaf;
#   - the view that calls fetch failed that rung with its file, line and rule, and the second attempt was told them;
#   - the second run's ui-design prompt holds the first design's screen and its component, in the section
#     earlier_ui (the same words anywhere else in the prompt do not count).
# NOTE lines then say what the second run did to the project, for a person to read; they are no checks. The scripted
# agents answer from testdata/smoke-screens/ whatever they are told, so nothing here shows that a model would use
# what it was given.
# Needs: DIR/factory.yaml (it names the engine in sandbox.engine; this script never writes it), what ygg-engine.sh
# checks (the engine up and rootless, the devcontainer CLI 0.89.0, the bind mount), jq, python3 and git. --yggdrasil
# is the folder that holds odin, voluspa and the realms (default: the yggdrasil folder beside this repo): it is the
# realm store, and its voluspa the graph store. --design is the design input of both runs (default: the test design
# input of that midgard-react). --build first builds the web realm's sandbox images, which a first run needs and
# which takes many minutes. The ygg is the one from PATH, or YGG_CMD, built from that odin (ygg-build.sh;
# --any-ygg skips the check). Everything goes to a new folder DIR/smoke-screens-<time>.*, which is kept: the project,
# the two configs, the output of each run (first-run.txt, second-run.txt) and report.txt. The runs' day budget is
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
usage() { echo "usage: ygg-smoke-screens.sh [--build] [--folder DIR] [--yggdrasil DIR] [--design DIR] [--any-ygg]" >&2; exit 2; }
fail() { echo "smoke-screens: $*" >&2; exit 2; }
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
for tool in jq python3 git sha256sum; do command -v "$tool" >/dev/null 2>&1 || fail "$tool is not installed"; done
umbrella="$(cd "$umbrella" 2>/dev/null && pwd)" || fail "no folder $umbrella (--yggdrasil)"
odin="$(ygg_leaf "$umbrella" odin)" voluspa="$(ygg_leaf "$umbrella" voluspa)" midgard="$(ygg_leaf "$umbrella" midgard-react)"
realms_dir="$(dirname "$midgard")" # the folder of the realms: the umbrella, or its realms/
for f in "$odin" "$voluspa/software/pack.yaml" "$midgard/pack.yaml"; do
  [ -e "$f" ] || fail "$f is missing (--yggdrasil)"
done
grep -q '^  boundaries:' "$midgard/pack.yaml" || fail "$midgard/pack.yaml has no check boundaries: this midgard-react has no screen model"
[ -n "$design" ] || design="$midgard/testdata/design-input"
design="$(cd "$design" 2>/dev/null && pwd)" || fail "no design input at $design (--design)"
ygg_guard smoke-screens "$odin" "$any_ygg" 0 "${YGG_CMD:-}" || exit 2
ygg="${YGG_CMD:-ygg}"
data="$HERE/testdata/smoke-screens"

work="$(mktemp -d "$dir/smoke-screens-$(date +%Y%m%d-%H%M%S).XXXX")"
chmod 755 "$work"
echo "smoke-screens: made $work"
project="$work/project"
mkdir -p "$project" "$work/state"
export XDG_STATE_HOME="$work/state"
git -C "$project" init -q -b main
printf 'root: true\nowner: example-studio\nvisibility: private\n' >"$project/umbrella.yaml"
git -C "$project" add umbrella.yaml
git -C "$project" -c user.name=ygg -c user.email=ygg@example.invalid commit -q -m "the project of Example Studio"

config() { # config RUN: the factory.yaml of the first or the second run, on stdout
  local role="{ agent: scripted, model: none, options: { script: $data/$1.yaml } }"
  cat <<EOF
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
}
config first >"$work/first.factory.yaml"
config second >"$work/second.factory.yaml"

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

R="" run_rc=0
ygg_run() { # ygg_run RUN: runs it; sets R to the new run's folder (or "") and run_rc to ygg's exit code
  local before after
  before="$(find "$project/.factory/runs" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort || true)"
  set +e
  eval "$ygg run --project '$project' --config '$work/$1.factory.yaml' --graph software --brief '$data/$1-brief.md' --design '$design'" 2>&1 | tee "$work/$1-run.txt"
  run_rc="${PIPESTATUS[0]}"
  set -e
  after="$(find "$project/.factory/runs" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort || true)"
  R="$(comm -13 <(printf '%s\n' "$before") <(printf '%s\n' "$after") | grep . | tail -n 1 || true)"
  local rc=0
  { [ "$run_rc" -eq 0 ] && [ -n "$R" ]; } || rc=1
  verdict "$rc" "$1 run: ygg run ended done (exit $run_rc, run ${R##*/}; its output is $work/$1-run.txt)"
}

# result NODE ATTEMPT TEXT: the ledger of run R says that the check ended so.
result() {
  jq -e -s --arg n "$1" --argjson a "$2" --arg r "$3" \
    'any(.[]; .event == "check_result" and ."ygg.node.id" == $n and ."ygg.attempt" == $a and ."ygg.result" == $r)' "$R/ledger.jsonl"
}
passed_boundaries() { # passed_boundaries NODE ATTEMPT: it passed, and it read the leaf (a skipped leaf passes too)
  result "$1" "$2" "boundaries: exit 0" && grep -qx 'screen model: ok' "$R/logs/$1-$2-boundaries.log"
}
refused_view() { # refused_view NODE FINDING: the first attempt failed the rung with this finding
  result "$1" 1 "boundaries: exit status 1" && grep -q -F -- "$2" "$R/logs/$1-1-boundaries.log"
}
told() { # told TRANSCRIPT TEXT: the session's prompt holds the text
  jq -e --arg t "$2" '.prompt | contains($t)' "$1"
}

# earlier TRANSCRIPT WHAT [NAME FOLDER]: judges the section earlier_ui of a design session's prompt. WHAT is none
# (the section says None.), screen (its screens list NAME, from FOLDER, with its prototype's file) or component (its
# components list NAME, from FOLDER, with a recipe).
earlier() {
  python3 -I - "$@" <<'PY'
import json, re, sys
path, what = sys.argv[1], sys.argv[2]
prompt = json.load(open(path, encoding="utf-8"))["prompt"]
found = re.search(r"^## Input: earlier_ui\n(.*?)(?=^## Input: |\Z)", prompt, re.M | re.S)
if not found:
    sys.exit(1)
section = found.group(1)
if what == "none":
    sys.exit(0 if section.strip() == "None." else 1)
name, folder = sys.argv[3], sys.argv[4]
items = [i for block in re.findall(r"^```json\n(.*?)^```$", section, re.M | re.S) for i in json.loads(block)]
if what == "screen":
    ok = any(i.get("id") == name and i.get("from") == folder and i.get("prototype", "").endswith("/" + name + ".xhtml") for i in items)
else:
    ok = any(i.get("name") == name and i.get("from") == folder and i.get("parts") for i in items)
sys.exit(0 if ok else 1)
PY
}

if [ "$build" -eq 1 ]; then
  eval "$ygg sandbox build --config '$work/first.factory.yaml' --realm midgard-react"
fi

finding="src/screens/visit/view.tsx:7: screen-model/global:"
ygg_run first
first_rc=$run_rc first_R="$R" first_folder=""
if [ -n "$R" ]; then
  check "first run: the ui-design session was told of no earlier design (earlier_ui: None.)" earlier "$R/transcripts/ui-design-1.json" none
  check "first run: the web leaf's main holds screen-model.md" git -C "$project/repos/web" cat-file -e main:screen-model.md
  check "first run: status-T001, in the new web leaf, passed boundaries, which read the leaf ($R/logs/status-t001-implement-1-boundaries.log)" \
    passed_boundaries status-t001-implement 1
  check "first run: the view of status-T002 that calls fetch failed boundaries with $finding ($R/logs/status-t002-implement-1-boundaries.log)" \
    refused_view status-t002-implement "$finding"
  check "first run: the second attempt of status-T002 was told of ${finding%: screen-model/*}" \
    told "$R/transcripts/status-t002-implement-2.json" "${finding%: screen-model/*}"
  check "first run: the second attempt of status-T002 passed boundaries" passed_boundaries status-t002-implement 2
  first_folder="$(find "$project/docs/2-engineering/ui" -mindepth 1 -maxdepth 1 -type d -name '*-status' 2>/dev/null | head -n 1 || true)"
  first_folder="${first_folder#"$project"/}"
fi

if [ "$first_rc" -ne 0 ] || [ -z "$first_R" ]; then
  note "second run: not started, since the first run did not end done"
else
  ygg_run second
  if [ -n "$R" ]; then
    check "second run: the ui-design prompt holds the first design's screen status (from $first_folder, with its prototype's file)" \
      earlier "$R/transcripts/ui-design-1.json" screen status "$first_folder"
    check "second run: the ui-design prompt holds the first design's component status-card (from $first_folder, with its recipe)" \
      earlier "$R/transcripts/ui-design-1.json" component status-card "$first_folder"
    check "second run: contact-T001, in the same web leaf, passed boundaries" passed_boundaries contact-t001-implement 1
    # What the second run did to the project: read, not judged (backlog: adding to an existing product).
    screens="$(git -C "$project/repos/web" ls-tree --name-only main src/screens/ 2>/dev/null | sed 's|.*/||' | paste -sd' ' || true)"
    note "second run: the web leaf's main holds the screens: ${screens:-none}"
    tasks="$(jq -r '[.tasks[].id] | join(" ")' "$project/.factory/features.json" 2>/dev/null || true)"
    note "second run: .factory/features.json now lists the tasks: ${tasks:-none}"
    note "second run: published specs: $(find "$project/docs/2-engineering/specs" -name '*.json' 2>/dev/null | wc -l); published UI designs: $(find "$project/docs/2-engineering/ui" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | wc -l)"
    note "second run: commits of the project that changed docs/leaves.yaml: $(git -C "$project" log --format=%h -- docs/leaves.yaml 2>/dev/null | wc -l)"
    for stage in design spec plan; do
      t="$R/transcripts/$stage-1.json"
      [ -f "$t" ] || continue
      seen=nothing
      ! told "$t" "$first_folder" >/dev/null 2>&1 || seen="the folder of the first UI design"
      ! told "$t" "src/screens/status" >/dev/null 2>&1 || seen="$seen, a path of the first run's code"
      ! told "$t" "/api/healthz" >/dev/null 2>&1 || seen="$seen, the path /api/healthz of the leaf's contract"
      note "second run: the $stage prompt names of what was there: ${seen#nothing, }"
    done
  fi
fi

echo
echo "smoke-screens: the folder is $work"
printf '%s\n' "${results[@]}" >"$work/report.txt"
echo "smoke-screens: the report is $work/report.txt"
if [ "$bad" -ne 0 ]; then echo "smoke-screens: a check failed"; exit 1; fi
echo "smoke-screens: every check passed"
