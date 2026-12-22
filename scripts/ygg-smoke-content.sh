#!/usr/bin/env bash
# The content smoke (content-smoke CS-T02): the same brief through the old graph pack `software` and through the
# library graph `voluspa/software`, with SCRIPTED agents on a real container engine, and one verdict on whether the two
# runs did the same. No model, no credentials, no money.
#   ygg-smoke-content.sh [--folder DIR] [--yggdrasil DIR] [--library DIR] [--graph GRAPH] [--variant NAME]
#                        [--kit NAME] [--design DIR] [--no-build] [--any-ygg]
# It makes two projects of a made-up Example Studio (an umbrella with no leaves), writes one factory.yaml from the kit's
# example (odin/testdata/smoke-content/factory.example.yaml under --yggdrasil: its /home/OPERATOR/yggdrasil becomes
# --yggdrasil, its /home/OPERATOR/ygg becomes DIR, its sandbox engine the one of DIR/factory.yaml), builds the sandbox
# images (`ygg sandbox build --config CFG --all`; a stack that is built is skipped), then runs `--graph software` and
# `--graph voluspa/software` with the kit's brief and the design input. It compares the two ledgers by their sorted
# (event, node) lines, for the events of the run's course (node, gate, task and run events), so reviewers that start in
# another order do not count as a difference. It prints PASS or FAIL for:
#   - each run ended done (ygg exit 0, a run folder);
#   - the two ledgers are the same (FAIL names the first line that differs).
# A run that stops or fails at the same node in both graphs is "same", and the smoke still fails: it passes only when
# both runs are done. A run that stops at a task's contract gate (a hard approval point: the task changed its API
# contract) is approved with `ygg run approve`, as the operator would, with a NOTE line; any other stop fails. It ends
# with `smoke-content: PASS` or `smoke-content: FAIL (<first reason>)` and the folder.
# --graph GRAPH runs that one graph alone, in one project, and compares nothing: the smoke passes when the run ends
# done (change binding-contract-and-scenarios, CS-T07: a draft graph proved on its own). --library DIR is the Voluspa
# folder the runs read, the library graphs and the graph pack (libraries.voluspa and graphs.dir in the config), in
# place of the umbrella's: a draft graph on a Voluspa branch, checked out in DIR; it must hold library.yaml.
# Before any run the smoke reads each graph's graph.yaml in that folder, at its git HEAD as the run does
# (voluspa/NAME is graphs/NAME/graph.yaml, a pack NAME the graph its NAME/pack.yaml names), and refuses a graph it
# cannot find there or a graph from another library. A graph that has a node that writes ygg.contract/v1 (Odin's rule
# for a run that binds a contract: such as a node that uses the step jormungandr/contract; see "Whether a run must
# bind" below) must bind an API contract: its run FAILs when it leaves no docs/contract/openapi.yaml. A graph with no
# such node gets no contract line unless its run publishes one. Either run that binds an API contract (its project has docs/contract/openapi.yaml,
# which Odin publishes from a graph's contract step) is held to it, with a PASS or FAIL for each: each leaf of the kit
# holds those bytes (repos/api/openapi.yaml, the API realm's contract, and repos/web/contracts/api.openapi.yaml, the web
# realm's copy), and a check refused a change to it (a check of the run whose log says "not the binding contract": the
# kit's API implementer edits openapi.yaml in its first attempt on purpose).
# A run of a graph with scenarios (change binding-contract-and-scenarios, CS-T19: it publishes docs/scenarios, and its
# record.json has the field scenarios_not_run, which Odin writes only for a graph that has a node that writes
# ygg.scenarios/v1) is held to them, from the ledger, not from that list alone (Odin counts a scenario as run when its
# naming task is done). It PASSes when every scenario id of docs/scenarios is in the note ("ran S01, S02 in ...") of a
# task loop's scenarios rung that ended "scenarios: exit 0" and the list is empty; it FAILs with the ids no passing rung
# ran, with the ids the list names and why, or when record.json lacks the list. It PASSes when each scenario first ran
# (in the first loop rung whose note names it) in the loop of its last naming task, the last task of the plan
# (.factory/features.json, in plan order) whose scenarios list names it, and FAILs with each one that did not. For every run,
# the smoke prints a NOTE for each task's loop that ran the scenarios rung (its ledger's check_result lines named
# scenarios, with no realm: the move's acceptance names its realm), with each attempt's result, what it ran and its
# minutes, and the loop's minutes in all; a NOTE for the scenarios at each move; and the rung's minutes over the run.
# --variant NAME gives the runs the kit's script-NAME.yaml in place of its script.yaml, for every role: a variant of
# the kit's answers. The variant no-api-prefix (its web task first reads the API's version without the /api prefix)
# must fail a @browser scenario in a web task's loop: a scenarios rung of the loop of a task whose layer is the web leaf
# (repos/web, in .factory/features.json) that did not pass, whose log marks a scenario tagged @browser in the project's
# docs/scenarios as failed (Playwright's ✘ line), and whose next attempt's implementer was told of it (an open finding
# of the source scenarios whose claim starts with the scenario's id, in the prompt of that session's transcript). The
# smoke FAILs otherwise. A variant is the run of one graph: --variant needs --graph.
# --kit NAME is the kit the run reads (odin/testdata/NAME): smoke-content (the default: a product with an API and a web
# app) or smoke-content-go (B-478: a product with an API and no web app, whose one leaf is of helheim-go). The Go-only
# kit's brief, scripted answers and example config are in its folder; its spec names no UI leaf, so no UI stage runs.
# What it proves is the acceptance check of a Go-only product: the run FAILs unless a move of the run ran the check
# accept of the realm helheim-go (ledger: a check_result line that names the realm) and it passed (accept: exit 0).
# --kit needs --graph, and a graph that binds a contract is refused with it: the kit's API task has one attempt, and
# a bound contract needs a second, which puts the contract back (the default kit has both).
# Needs: DIR/factory.yaml (it names the engine in sandbox.engine; this script never writes it), what ygg-engine.sh
# checks (the engine up and rootless, the devcontainer CLI 0.89.0), jq and git. --yggdrasil is the
# folder that holds odin (and its kit), voluspa, jormungandr and the realms (default: the yggdrasil folder beside this
# repo); --library replaces only its voluspa. --design is the design input of both runs (default: midgard-react/testdata/design-input there, the identity
# the web realm's checks are written against). --no-build skips the image build. The ygg is the one from PATH, or
# YGG_CMD, built from that odin (ygg-build.sh; --any-ygg skips the check).
# Everything goes to a new folder DIR/smoke-content-<time>.*, which is kept: the config, the two projects, the output of
# each run (pack-run.txt, libs-run.txt), the two compared line lists and report.txt; with --graph, project-one and
# one-run.txt. The runs' day budget is kept there
# too (XDG_STATE_HOME), apart from the operator's. Exit 0 PASS, 1 a check failed, 2 refused before any run.
# Defaults: DIR=$HOME/ygg-it. For tests and other machines: YGG_CMD (how ygg runs), YGG_CLI_VERSION (default 0.89.0)
# and YGG_ENGINE_CHECK=0 (skips ygg-engine.sh).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=lib/ygg-home.sh
. "$HERE/lib/ygg-home.sh"
# shellcheck source-path=SCRIPTDIR source=ygg-build-facts.sh
. "$HERE/ygg-build-facts.sh"
# shellcheck source-path=SCRIPTDIR source=lib/ygg-leaf.sh
. "$HERE/lib/ygg-leaf.sh"
# shellcheck source-path=SCRIPTDIR source=lib/ygg-config.sh
. "$HERE/lib/ygg-config.sh"
dir="" umbrella="$(ygg_default_umbrella "$HERE")" design="" build=1 any_ygg=0 library="" graph="" variant="" kit_name=smoke-content
usage() { echo "usage: ygg-smoke-content.sh [--folder DIR] [--yggdrasil DIR] [--library DIR] [--graph GRAPH] [--variant NAME] [--kit NAME] [--design DIR] [--no-build] [--any-ygg]" >&2; exit 2; }
fail() { echo "smoke-content: $*" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --folder) [ $# -ge 2 ] || usage; dir="$2"; shift 2 ;;
    --yggdrasil) [ $# -ge 2 ] || usage; umbrella="$2"; shift 2 ;;
    --design) [ $# -ge 2 ] || usage; design="$2"; shift 2 ;;
    --library) [ $# -ge 2 ] || usage; library="$2"; shift 2 ;;
    --graph) [ $# -ge 2 ] || usage; graph="$2"; shift 2 ;;
    --variant) [ $# -ge 2 ] || usage; variant="$2"; shift 2 ;;
    --kit) [ $# -ge 2 ] || usage; kit_name="$2"; shift 2 ;;
    --no-build) build=0; shift ;;
    --any-ygg) any_ygg=1; shift ;;
    *) usage ;;
  esac
done
dir="$(ygg_folder "$dir")" || exit 2
# A graph is a name such as software or voluspa/software-contract: it goes into a command line, so nothing else.
[ -z "$graph" ] || [[ "$graph" =~ ^[a-z0-9][a-z0-9._-]*(/[a-z0-9][a-z0-9._-]*)?$ ]] || fail "--graph '$graph' is not a graph's name (software, voluspa/software-contract)"
# A variant names a file of the kit, script-NAME.yaml, and goes into the config: lower case letters, digits and dashes.
[ -z "$variant" ] || [[ "$variant" =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]] || fail "--variant '$variant' is not a variant's name (no-api-prefix)"
# A variant is one graph's run: with the two graphs of the comparison, both would run it, and fail after a full run.
[ -z "$variant" ] || [ -n "$graph" ] || fail "--variant needs --graph: a variant is the run of one graph (--graph voluspa/software-scenarios)"
# A kit is one of the two odin has; the Go-only kit is one graph's run, as a variant is.
case "$kit_name" in
  smoke-content) ;;
  smoke-content-go) [ -n "$graph" ] || fail "--kit $kit_name needs --graph: the kit is the run of one graph (--graph voluspa/software)" ;;
  *) fail "--kit '$kit_name' is not a kit (smoke-content, smoke-content-go)" ;;
esac
export PATH="$dir/dc/node_modules/.bin:$PATH"
if [ "${YGG_ENGINE_CHECK:-1}" = 1 ]; then
  engine_env="$("$HERE/ygg-engine.sh" env --folder "$dir")" || exit 2
  eval "$engine_env"
fi
dir="$(cd "$dir" 2>/dev/null && pwd)" || fail "no folder $dir (--folder)"
[ -f "$dir/factory.yaml" ] || fail "$dir/factory.yaml is missing; it names the engine (sandbox.engine)"
engine="$(sed -n 's/^[[:space:]]*engine:[[:space:]]*\([^[:space:]#]*\).*/\1/p' "$dir/factory.yaml" | head -n 1)"
case "$engine" in unix://*) ;; *) fail "sandbox.engine in $dir/factory.yaml is '${engine:-missing}'; it must be a unix:// URL" ;; esac
for tool in jq git; do command -v "$tool" >/dev/null 2>&1 || fail "$tool is not installed"; done
umbrella="$(cd "$umbrella" 2>/dev/null && pwd)" || fail "no folder $umbrella (--yggdrasil)"
odin="$(ygg_leaf "$umbrella" odin)" midgard="$(ygg_leaf "$umbrella" midgard-react)"
realms_dir="$(dirname "$midgard")" # the folder of the realms: the umbrella, or its realms/
voluspa="$(ygg_leaf "$umbrella" voluspa)"
if [ -n "$library" ]; then
  voluspa="$(cd "$library" 2>/dev/null && pwd)" || fail "no folder $library (--library)"
  [ -f "$voluspa/library.yaml" ] || fail "$voluspa/library.yaml is missing: --library is a Voluspa folder, which holds library.yaml"
fi
kit="$odin/testdata/$kit_name"
script="$kit/script.yaml"
[ -z "$variant" ] || script="$kit/script-$variant.yaml"
for f in "$kit/factory.example.yaml" "$kit/brief.md" "$kit/script.yaml"; do
  [ -f "$f" ] || fail "$f is missing (--yggdrasil)"
done
[ -f "$script" ] || fail "$script is missing: --variant $variant names the kit's script-$variant.yaml"
[ -n "$design" ] || design="$midgard/testdata/design-input"
design="$(cd "$design" 2>/dev/null && pwd)" || fail "no design input at $design (--design)"
ygg_guard smoke-content "$odin" "$any_ygg" 0 "${YGG_CMD:-}" || exit 2
ygg="${YGG_CMD:-ygg}"
# A ' & | or backslash in a path would break the sed that writes the config: refuse it before anything is made.
case "$umbrella$dir$engine$voluspa" in *[\&\|\\\']*) fail "a folder or the engine holds one of ' & | \\" ;; esac

# Whether a run must bind an API contract comes from its graph, not from a flag. The reader stands in for Odin's rule
# (binds in engine/odin internal/engine/binding.go): a run binds a contract when its graph has a node whose output is
# ygg.contract/v1. That is an inline node with output: ygg.contract/v1, a fan-out with assemble: ygg.contract/v1, or a
# node that uses a step (step:) or a loop (loop:) whose manifest declares that output (Jormungandr's contract step
# does); in the graph, or in a voluspa graph part it includes (graph: voluspa/PART), at any depth. It reads the files
# as the run does: a library folder that is a git work tree at its HEAD (Odin reads a library at the project's pin,
# else at its HEAD, never its working tree; a new project pins nothing), any other folder as it is.
# It is a line reader, not a YAML parser: it handles the forms real graphs use, block or flow style, a value quoted or
# not, a comment line or one after the value. A rare form (a quoted key, a value on the next line, a step commented
# out after another value) is missed, or fails loudly as a run that does not end done.
jormungandr="$(ygg_leaf "$umbrella" jormungandr)"
lib_file() { # lib_file DIR PATH: prints the file PATH of the library folder DIR as the run reads it; exit 1 if none
  if git -C "$1" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    git -C "$1" cat-file blob "HEAD:./$2" 2>/dev/null
  else
    cat -- "$1/$2" 2>/dev/null
  fi
}
lib_dir() { # lib_dir NAME: the folder of the config's library NAME; exit 1 for another library
  case "$1" in voluspa) printf '%s\n' "$voluspa" ;; jormungandr) printf '%s\n' "$jormungandr" ;; *) return 1 ;; esac
}
at='^(.*[{,[:space:]])?' # a key: at the line's start (after its indent or "- "), or after a space, { or ,
val="[[:space:]]*[\"']?" # the start of a value, quoted or not
end="[\"']?[[:space:]]*([,}#].*)?\$" # the end of a value: the line's, or the flow's next key, or a comment
# graph_file NAME prints the path in the Voluspa folder of the graph the run of NAME reads: voluspa/PART is the library
# graph graphs/PART/graph.yaml, a bare NAME the graph pack NAME/ (the file its pack.yaml's graph: names, else
# graph.yaml). Only Voluspa holds graphs among the config's libraries, so another library's name fails.
graph_file() {
  local g
  case "$1" in
    voluspa/*) printf '%s\n' "graphs/${1#voluspa/}/graph.yaml" ;;
    */*) return 1 ;;
    *)
      g="$(lib_file "$voluspa" "$1/pack.yaml" | sed -n -E "s/^graph:${val}([^\"'[:space:]#]+).*/\1/p" | head -n 1)"
      printf '%s\n' "$1/${g:-graph.yaml}"
      ;;
  esac
}
# binds_contract PATH [SEEN]: exit 0, and print what writes the contract, when the graph at PATH in the Voluspa folder
# has a node that writes ygg.contract/v1 (see above). Comment lines do not count.
binds_contract() {
  local f="$1" seen="${2:-}" text how kind ref dir part
  case " $seen " in *" $f "*) return 1 ;; esac
  text="$(lib_file "$voluspa" "$f" | grep -v '^[[:space:]]*#')" || return 1 # a missing part: ygg run refuses the graph
  how="$(sed -n -E "s/${at}(output|assemble):${val}ygg\.contract\/v1${end}/\2: ygg.contract\/v1/p" <<<"$text" | head -n 1)"
  [ -z "$how" ] || { printf '%s\n' "$how"; return 0; }
  while read -r kind ref; do
    dir="$(lib_dir "${ref%%/*}")" || continue
    if lib_file "$dir" "${kind}s/${ref#*/}/$kind.yaml" | grep -q -E "^output:${val}ygg\.contract/v1${end}"; then
      printf '%s %s\n' "$kind" "$ref"
      return 0
    fi
  done < <(sed -n -E "s/${at}(step|loop):${val}([a-z0-9-]+\/[a-z0-9-]+)${end}/\2 \3/p" <<<"$text")
  while IFS= read -r part; do
    how="$(binds_contract "graphs/$part/graph.yaml" "$seen $f")" && { printf 'voluspa/%s: %s\n' "$part" "$how"; return 0; }
  done < <(sed -n -E "s/${at}graph:${val}voluspa\/([a-z0-9-]+)${end}/\2/p" <<<"$text")
  return 1
}
contract_graphs=" " # the graphs of this smoke that bind a contract, each between spaces
declare -A contract_how=() # by graph: what in it writes the contract
graphs=(software voluspa/software)
[ -z "$graph" ] || graphs=("$graph")
for g in "${graphs[@]}"; do
  gf="$(graph_file "$g")" || fail "--graph $g: the runs read graphs from the Voluspa folder only (voluspa/NAME, or a graph pack's NAME)"
  if ! lib_file "$voluspa" "$gf" >/dev/null; then
    where="$voluspa/$gf"
    ! git -C "$voluspa" rev-parse --is-inside-work-tree >/dev/null 2>&1 || where="$where at HEAD (the run reads the folder's commit)"
    fail "the graph $g has no $where (--library, or the umbrella's voluspa); the smoke reads it to know whether the run must bind a contract"
  fi
  if how="$(binds_contract "$gf")"; then contract_graphs+="$g "; contract_how[$g]="$how"; fi
done

if [ "$kit_name" != smoke-content ] && [ "$contract_graphs" != " " ]; then
  fail "--kit $kit_name: the graph $graph binds a contract (${contract_how[$graph]}), and the kit's script has no attempt that puts the contract back"
fi
# The realm whose acceptance check the run must show passing: the Go-only kit's one leaf is of helheim-go.
accept_realm=""
[ "$kit_name" != smoke-content-go ] || accept_realm=helheim-go

work="$(mktemp -d "$dir/smoke-content-$(date +%Y%m%d-%H%M%S).XXXX")"
chmod 755 "$work"
echo "smoke-content: made $work"
mkdir -p "$work/state"
export XDG_STATE_HOME="$work/state"
cfg="$work/factory.yaml"
# The kit's example, with this machine's folders and engine.
# A leaf is named flat or grouped in the example (engine/odin, libraries/voluspa); both map to the resolved folder.
sed -e "s|/home/OPERATOR/yggdrasil/engine/odin|$odin|g" -e "s|/home/OPERATOR/yggdrasil/odin|$odin|g" \
  -e "s|/home/OPERATOR/yggdrasil/libraries/voluspa|$voluspa|g" -e "s|/home/OPERATOR/yggdrasil/voluspa|$voluspa|g" \
  -e "s|/home/OPERATOR/yggdrasil/engine/jormungandr|$jormungandr|g" -e "s|/home/OPERATOR/yggdrasil/jormungandr|$jormungandr|g" \
  -e "s|/home/OPERATOR/yggdrasil/realms|$realms_dir|g" -e "s|/home/OPERATOR/yggdrasil|$umbrella|g" -e "s|/home/OPERATOR/ygg|$dir|g" \
  -e "s|^\([[:space:]]*engine:\)[[:space:]]*unix://[^[:space:]#,}]*|\1 $engine|" "$kit/factory.example.yaml" >"$cfg"
ygg_strip_mounts "$cfg" # the engine sees the host's own paths: a kit's example config may still carry mounts
# A variant's script answers for every role in place of the kit's script.yaml.
[ -z "$variant" ] || sed -i -e "s|script: $kit/script\.yaml|script: $script|g" "$cfg"

new_project() { # new_project NAME: an umbrella with no leaves
  local p="$work/project-$1"
  mkdir -p "$p"
  git -C "$p" init -q -b main
  printf 'root: true\nowner: example-studio\nvisibility: private\n' >"$p/umbrella.yaml"
  git -C "$p" add umbrella.yaml
  git -C "$p" -c user.name=ygg -c user.email=ygg@example.invalid commit -q -m "the project of Example Studio"
}
if [ -n "$graph" ]; then
  new_project one
else
  new_project pack
  new_project libs
fi

results=() reasons=()
note() { # note TEXT: a line for a person to read, no check
  echo "NOTE  $1"
  results+=("NOTE  $1")
}
verdict() { # verdict RC DESCRIPTION: PASS when RC is 0
  local line="PASS  $2"
  [ "$1" -eq 0 ] || { line="FAIL  $2"; reasons+=("$2"); }
  echo "$line"
  results+=("$line")
}

if [ "$build" -eq 1 ]; then
  echo "smoke-content: building the sandbox images (a built stack is skipped)"
  build_rc=0
  eval "$ygg sandbox build --config '$cfg' --all" || build_rc=$?
  if [ "$build_rc" -ne 0 ]; then
    echo "smoke-content: the folder is $work"
    echo "smoke-content: FAIL (the sandbox build failed)"
    exit 1
  fi
fi

R="" run_rc=0
ygg_run() { # ygg_run NAME GRAPH LABEL: runs it in project-NAME; sets R to the new run's folder (or "") and run_rc
  local p="$work/project-$1" before after rc=0
  before="$(find "$p/.factory/runs" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort || true)"
  set +e
  eval "$ygg run --project '$p' --config '$cfg' --graph '$2' --brief '$kit/brief.md' --design '$design'" 2>&1 | tee "$work/$1-run.txt"
  run_rc="${PIPESTATUS[0]}"
  set -e
  after="$(find "$p/.factory/runs" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort || true)"
  R="$(comm -13 <(printf '%s\n' "$before") <(printf '%s\n' "$after") | grep . | tail -n 1 || true)"
  # A task that changes its API contract stops at its contract gate, a hard approval point that no mode passes
  # alone. The smoke approves it, as the operator would, and says so; a stop at any other approval point fails.
  local gate n=0
  while [ "$run_rc" -eq 3 ] && [ -n "$R" ] && [ "$n" -lt 10 ]; do
    gate="$(sed -n 's/^Run [^ ]* stopped at approval point \([a-z0-9-]*\)\..*/\1/p' "$work/$1-run.txt" | tail -n 1)"
    case "$gate" in *-contract-gate) ;; *) break ;; esac
    note "approved $gate in the $3 run, as its operator would (the task changed its API contract)"
    set +e
    eval "$ygg run approve '${R##*/}' '$gate' --project '$p' --note 'The content smoke approves the contract.'" 2>&1 | tee -a "$work/$1-run.txt"
    run_rc="${PIPESTATUS[0]}"
    set -e
    n=$((n + 1))
  done
  { [ "$run_rc" -eq 0 ] && [ -n "$R" ]; } || rc=1
  local said="ended done"
  [ "$rc" -eq 0 ] || said="did not end done"
  verdict "$rc" "the $3 run $said (exit $run_rc, run ${R##*/}; its output is $work/$1-run.txt)"
  # A run that published a contract is held to it; a run whose graph has a contract node and that published none
  # fails, so a contract step that publishes nothing, or an Odin that stops binding, is no silent PASS.
  if [ -f "$p/docs/contract/openapi.yaml" ]; then
    bound "$1" "$3"
  elif [[ "$contract_graphs" == *" $2 "* ]]; then
    verdict 1 "the $3 run bound no contract: its graph has a node that writes ygg.contract/v1 (${contract_how[$2]}), and $p/docs/contract/openapi.yaml is missing (Odin publishes it from that node)"
  fi
  scenarios "$1" "$3"
  [ -z "$accept_realm" ] || accepted "$3"
  [ "$variant" != no-api-prefix ] || browser_failed "$1" "$3"
}

# accepted LABEL: a move of the run R ran the acceptance check accept of the realm accept_realm, and it passed. The
# move's line names the realm (the check of a leaf's own realm is no acceptance); a line is one check's result.
accepted() {
  local node result passed="" failed="" n=0
  if [ -n "$R" ] && [ -f "$R/ledger.jsonl" ]; then
    while IFS=$'\t' read -r node result; do
      n=$((n + 1))
      if [ "$result" = "accept: exit 0" ]; then passed+="${passed:+, }$node"; else failed+="${failed:+; }$node: $result"; fi
    done < <(jq -r --arg realm "$accept_realm" 'select(.event == "check_result" and (."ygg.realm.name" // "") == $realm
      and ((."ygg.result" // "") | startswith("accept:"))) | [."ygg.node.id", ."ygg.result"] | @tsv' "$R/ledger.jsonl")
  fi
  if [ "$n" -eq 0 ]; then
    verdict 1 "no move of the $1 run ran the acceptance check accept of $accept_realm (a check_result line of the ledger that names the realm: Odin runs it at a pointer move; see ${R:-the run}/logs)"
  elif [ -n "$failed" ]; then
    verdict 1 "the acceptance check accept of $accept_realm did not pass at $failed (the logs are in $R/logs)"
  else
    verdict 0 "the acceptance check accept of $accept_realm passed at $passed in the $1 run"
  fi
}

web_leaf=repos/web # the kit's web leaf: the layer of its web tasks, as the kit's spec names the leaves

# scenario_ids NAME [TAG]: the scenario ids (@S01) of project-NAME's docs/scenarios, sorted, on one line; with TAG
# (@browser), only those of the scenarios tagged TAG. Nothing when there is no docs/scenarios.
scenario_ids() {
  local d="$work/project-$1/docs/scenarios"
  [ -d "$d" ] || return 0
  find "$d" -name '*.feature' -type f -exec grep -h -E '^[[:space:]]*@' {} + |
    { if [ -n "${2:-}" ]; then grep -E "(^|[[:space:]])$2([[:space:]]|\$)"; else cat; fi; } |
    tr -s '[:blank:]' '\n' | grep -x -E '@S[0-9]+' | tr -d @ | sort -u | paste -s -d ' ' || true
}

# plan_tasks NAME: the tasks of project-NAME's plan (.factory/features.json), in plan order, one a line, tab-separated:
# the task's loop node (its slug, as Gungnir's Feature.Slug makes it, and -implement), its id, its layer (- for none)
# and the ids of its scenarios list. Nothing when the file is missing.
plan_tasks() {
  jq -r '.tasks[]? | [((.id | ascii_downcase | gsub("[^a-z0-9]+"; "-") | sub("^-+"; "") | sub("-+$"; ""))
    | if test("^[a-z]") then . else "t" + . end) + "-implement", .id, (.layer // "-"), ((.scenarios // []) | join(" "))]
    | @tsv' "$work/project-$1/.factory/features.json" 2>/dev/null || true
}

# loop_rungs: the scenarios rungs of the task loops of the run R (a move's names its realm), in ledger order, one a
# line, tab-separated: the node, the result, and the ids its note says it ran ("ran S01, S02 in the snapshot of ...").
loop_rungs() {
  jq -r 'select(.event == "check_result" and ((."ygg.result" // "") | startswith("scenarios:")) and ((."ygg.realm.name" // "") == ""))
    | [."ygg.node.id", ."ygg.result", ((."ygg.note" // "") | if startswith("ran ") then ltrimstr("ran ") | split(" in ")[0] | split(", ") | join(" ") else "" end)]
    | @tsv' "$R/ledger.jsonl"
}

# browser_failed NAME LABEL: a @browser scenario of the run in project-NAME failed in a web task's loop, and the loop's
# next attempt was told of it (see --variant no-api-prefix above). R is the run's folder.
browser_failed() {
  local ids webs id node attempt result log next prompt found=""
  ids="$(scenario_ids "$1" @browser)"
  webs="$(plan_tasks "$1" | awk -F '\t' -v leaf="$web_leaf" '$3 == leaf { print $1 }' | paste -s -d ' ')"
  if [ -n "$R" ] && [ -f "$R/ledger.jsonl" ]; then
    while IFS=$'\t' read -r node attempt result; do
      case " $webs " in *" $node "*) ;; *) continue ;; esac # a web task's loop only
      log="$R/logs/$node-$attempt-scenarios.log" next="$R/transcripts/$node-$((attempt + 1)).json"
      for id in $ids; do
        grep -q -E "^[[:space:]]*✘ .*@$id( |$)" "$log" 2>/dev/null || continue
        # Read whole, then searched: grep -q on a pipe would stop jq early, and pipefail would count that as no match.
        prompt="$(jq -r '.prompt // ""' "$next" 2>/dev/null)" || prompt=""
        grep -q -E "\"claim\": *\"$id: " <<<"$prompt" || continue
        found="$id in $node, attempt $attempt ($result; $log), and attempt $((attempt + 1))'s implementer was told ($next)"
        break 2
      done
    done < <(jq -r 'select(.event == "check_result" and ((."ygg.result" // "") | startswith("scenarios:")) and ((."ygg.realm.name" // "") == "")
      and ((."ygg.result" | test(": (exit 0|skipped)$")) | not)) | [."ygg.node.id", (."ygg.attempt" // 0 | tostring), ."ygg.result"] | @tsv' "$R/ledger.jsonl")
  fi
  if [ -n "$found" ]; then
    verdict 0 "a @browser scenario failed in a task's loop in the $2 run: $found"
  else
    verdict 1 "no @browser scenario failed in a task's loop in the $2 run (the @browser scenarios: ${ids:-none}; the loops of the web tasks ($web_leaf): ${webs:-none}), or no next attempt was told of it: the variant $variant must fail one in a web task's loop"
  fi
}

minutes() { # minutes MS: MS milliseconds as minutes, with one decimal
  awk -v ms="$1" 'BEGIN { printf "%.1f", ms / 60000 }'
}

# scenarios NAME LABEL: the scenarios of the run R, in project-NAME. A NOTE for each task's loop that ran the scenarios
# rung, in the order the ledger first names it, with each attempt's result, what it ran (the line's note) and its
# minutes, and the loop's minutes in all; a NOTE for the scenarios at each move; a NOTE with the rung's minutes over the
# run. A run with scenarios (docs/scenarios, or scenarios_not_run in record.json) is held to them: see the top.
scenarios() {
  [ -n "$R" ] && [ -f "$R/ledger.jsonl" ] || return 0
  local p="$work/project-$1" node attempt result ms note realm all=0 tasks=0 not_run="-" ids id ran missing=""
  local -a order=() moves=()
  local -A said=() total=() moved=()
  while IFS=$'\t' read -r node attempt realm ms result note; do
    if [ "$realm" != - ]; then # the move's acceptance: its line names the realm, and carries no duration
      [ -n "${moved[$node]+x}" ] || moves+=("$node")
      moved[$node]+="${moved[$node]:+; }attempt $attempt $result ($realm${note:+, $note})"
      continue
    fi
    [ -n "${said[$node]+x}" ] || order+=("$node")
    said[$node]+="${said[$node]:+; }attempt $attempt $result${note:+ ($note)}, $(minutes "$ms") min"
    total[$node]=$((${total[$node]:-0} + ms))
  done < <(jq -r 'select(.event == "check_result" and ((."ygg.result" // "") | startswith("scenarios:")))
    | [."ygg.node.id", (."ygg.attempt" // 0 | tostring), (."ygg.realm.name" // "-"), (."ygg.duration_ms" // 0 | tostring),
       ."ygg.result", (."ygg.note" // "")] | @tsv' "$R/ledger.jsonl")
  for node in "${order[@]}"; do
    note "the scenarios rung of $node in the $2 run: ${said[$node]}; $(minutes "${total[$node]}") min in all"
    all=$((all + total[$node])) tasks=$((tasks + 1))
  done
  for node in "${moves[@]}"; do
    note "the scenarios at $node in the $2 run: ${moved[$node]}"
  done
  [ "$tasks" -eq 0 ] || note "the scenarios rung took $(minutes "$all") min in all in the $2 run, over $tasks task loop(s)"
  if [ -f "$R/record.json" ]; then
    not_run="$(jq -r 'if has("scenarios_not_run") then [.scenarios_not_run[] | "\(.id) (\(.reason), \(.task))"] | join(", ") else "-" end' "$R/record.json" 2>/dev/null)" || not_run="-"
  fi
  if [ ! -d "$p/docs/scenarios" ]; then
    [ "$not_run" = - ] || verdict 1 "the $2 run has scenarios_not_run in its record.json, and it published no docs/scenarios"
    return 0
  fi
  case "$not_run" in
    -) verdict 1 "the $2 run published docs/scenarios, and its record.json has no scenarios_not_run (missing, unreadable, or without the field)" ;;
    "") ;;
    *) verdict 1 "scenarios never ran in the $2 run: $not_run (record.json's scenarios_not_run)" ;;
  esac
  ids="$(scenario_ids "$1")"
  if [ -z "$ids" ]; then
    verdict 1 "the $2 run published docs/scenarios, and it holds no scenario id (@S01)"
    return 0
  fi
  # Every scenario passed where it ran: in the note of a loop's rung that ended exit 0.
  ran=" $(loop_rungs | awk -F '\t' '$2 == "scenarios: exit 0" { print $3 }' | paste -s -d ' ') "
  for id in $ids; do
    [[ "$ran" == *" $id "* ]] || missing+="${missing:+, }$id"
  done
  if [ -n "$missing" ]; then
    verdict 1 "scenarios did not pass in a task's loop in the $2 run: $missing (no task loop's scenarios rung that ended exit 0 ran them)"
  elif [ -z "$not_run" ]; then
    verdict 0 "every scenario passed in a task's loop in the $2 run: ${ids// /, } (docs/scenarios; record.json's scenarios_not_run is empty)"
  fi
  first_runs "$1" "$2" "$ids"
}

# first_runs NAME LABEL IDS: each scenario of IDS first ran in the loop of its last naming task, the last task of the
# plan whose scenarios list names it (Odin runs a scenario from that task's loop on). The first run is the first loop
# rung, in ledger order, whose note names the id, whatever its result.
first_runs() {
  local node tid names result ids id where="" bad=""
  local -A last=() last_id=() first=()
  while IFS=$'\t' read -r node tid _ names; do
    for id in $names; do last[$id]="$node" last_id[$id]="$tid"; done
  done < <(plan_tasks "$1")
  while IFS=$'\t' read -r node result ids; do
    for id in $ids; do [ -n "${first[$id]+x}" ] || first[$id]="$node"; done
  done < <(loop_rungs)
  for id in $3; do
    if [ -z "${last[$id]+x}" ]; then
      bad+="${bad:+; }$id is named by no task of the plan ($work/project-$1/.factory/features.json)"
    elif [ -z "${first[$id]+x}" ]; then
      bad+="${bad:+; }$id ran in no task's loop, not even in ${last[$id]}'s (its last naming task, ${last_id[$id]})"
    elif [ "${first[$id]}" != "${last[$id]}" ]; then
      bad+="${bad:+; }$id first ran in ${first[$id]}'s loop, not in ${last[$id]}'s (its last naming task, ${last_id[$id]})"
    else
      where+="${where:+, }$id in ${first[$id]}'s"
    fi
  done
  if [ -n "$bad" ]; then
    verdict 1 "a scenario did not first run in its last naming task's loop in the $2 run: $bad"
  else
    verdict 0 "each scenario first ran in its last naming task's loop in the $2 run: $where"
  fi
}

# The kit's leaves that hold the binding contract: the API realm's contract (leaf.contract) and the web realm's copy
# (leaf.contract_copy.path), as the kit's spec names the leaves.
contract_files=(repos/api/openapi.yaml repos/web/contracts/api.openapi.yaml)
bound() { # bound NAME LABEL: the run in project-NAME bound the contract it published; R is its folder
  local p="$work/project-$1" f refusal=""
  for f in "${contract_files[@]}"; do
    if cmp -s "$p/docs/contract/openapi.yaml" "$p/$f"; then
      verdict 0 "$f holds the binding contract in the $2 run (the bytes of docs/contract/openapi.yaml)"
    else
      verdict 1 "$f does not hold the binding contract in the $2 run (cmp $p/docs/contract/openapi.yaml $p/$f)"
    fi
  done
  # A failed check (its result is not "<check>: exit 0") whose log says why: openapi.yaml, or the web leaf's copy, is not the binding contract.
  if [ -n "$R" ] && [ -f "$R/ledger.jsonl" ]; then
    local node attempt check result
    while IFS=$'\t' read -r node attempt check result; do
      if grep -q -s -F "not the binding contract" "$R/logs/$node-$attempt-$check.log"; then
        refusal="$node, attempt $attempt: $result; $R/logs/$node-$attempt-$check.log"
        break
      fi
    done < <(jq -r 'select(.event == "check_result" and ((."ygg.result" // "") | test(": exit 0$") | not))
      | [."ygg.node.id", (."ygg.attempt" | tostring), (."ygg.result" | sub(":.*"; "")), ."ygg.result"] | @tsv' "$R/ledger.jsonl")
  fi
  if [ -n "$refusal" ]; then
    verdict 0 "a check refused a change to the binding contract ($refusal)"
  else
    verdict 1 "no check refused a change to the binding contract in the $2 run (the kit's API implementer edits openapi.yaml in its first attempt)"
  fi
}

events='["node_started","node_finished","node_failed","node_returned","gate_pending","gate_approved","gate_rejected","gate_auto_passed","task_started","task_done","task_blocked","task_retried","run_finished","run_failed","run_paused"]'
lines() { # lines LEDGER: the sorted "event node" lines of the events that matter
  jq -r --argjson ev "$events" 'select(.event as $e | $ev | index($e)) | "\(.event) \(."ygg.node.id" // "")"' "$1" | LC_ALL=C sort
}

if [ -n "$graph" ]; then
  ygg_run one "$graph" "$graph"
else
  ygg_run pack software software
  pack_R="$R"
  ygg_run libs voluspa/software voluspa/software
  libs_R="$R"
fi

if [ -n "$graph" ]; then
  : # one graph alone: nothing to compare
elif [ -f "$pack_R/ledger.jsonl" ] && [ -f "$libs_R/ledger.jsonl" ]; then
  lines "$pack_R/ledger.jsonl" >"$work/pack-lines.txt"
  lines "$libs_R/ledger.jsonl" >"$work/libs-lines.txt"
  if diff -q "$work/pack-lines.txt" "$work/libs-lines.txt" >/dev/null; then
    verdict 0 "the two ledgers are the same ($(wc -l <"$work/pack-lines.txt") lines of events)"
  else
    first="$(diff "$work/pack-lines.txt" "$work/libs-lines.txt" | grep -m 1 '^[<>]' | sed 's/^< /software has: /; s/^> /voluspa\/software has: /' || true)"
    verdict 1 "the two ledgers differ at '$first' (diff $work/pack-lines.txt $work/libs-lines.txt)"
  fi
else
  verdict 1 "the two ledgers cannot be compared: a run left no ledger (software: ${pack_R:-none}, voluspa/software: ${libs_R:-none})"
fi

echo
echo "smoke-content: the folder is $work"
printf '%s\n' "${results[@]}" >"$work/report.txt"
echo "smoke-content: the report is $work/report.txt"
if [ "${#reasons[@]}" -ne 0 ]; then echo "smoke-content: FAIL (${reasons[0]})"; exit 1; fi
echo "smoke-content: PASS"
