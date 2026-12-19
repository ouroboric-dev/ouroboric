#!/usr/bin/env bash
# The change smoke (change graph CG-T15): the library graph voluspa/change on a made-up Example Studio project, with
# SCRIPTED agents on a real container engine. No model, no credentials, no money.
#   ygg-smoke-change.sh [--folder DIR] [--yggdrasil DIR] [--library DIR] [--guard] [--no-build] [--any-ygg]
# It builds the kit's fixture project (odin/testdata/smoke-change/project under --yggdrasil) in a new folder: an
# umbrella that holds the kit's umbrella.yaml, and the leaf tools/hello (the kit's project/leaf, a Go module of the
# realm nidavellir-go) as a git repo of its own, on main, added as a submodule of the umbrella the way Odin adds a leaf.
# It writes one factory.yaml from the kit's example (its /home/OPERATOR/yggdrasil becomes --yggdrasil, its
# /home/OPERATOR/ygg becomes DIR, its sandbox engine the one of DIR/factory.yaml), builds the sandbox images
# (`ygg sandbox build --config CFG --all`; a stack that is built is skipped), then runs
#   ygg run --project <project> --config CFG --graph voluspa/change --brief <kit>/brief.md
# It prints PASS or FAIL for:
#   - the run ended done (ygg exit 0, a run folder); a run that stops at any approval point fails;
#   - the change folder: docs/2-engineering/changes/<date>-<slug> of the project, the one there, named with the slug of
#     its proposal.json, holds proposal.md, proposal.json, delta.md, delta.json, tasks.md and plan.json, committed;
#   - the proposal planner wrote WRITTEN and edited tools/hello/AGENTS.md in its copy of the project (the run's
#     scratch/proposal/project), each with the kit's mark: without them, the next line would prove nothing;
#   - nothing the proposal planner wrote in its copy is in the project (spec §3.3): no file WRITTEN and no line that
#     holds the mark, in any commit of the umbrella or of the leaf (every ref), or in their working copies (.factory/
#     aside, where the run keeps its scratch);
#   - the task landed: the leaf's main moved from the commit the smoke made;
#   - the pointer moved: the umbrella's HEAD records the leaf at that main;
#   - the grade was skipped, as a run with no grader in factory.yaml skips it (its node_finished line in the ledger).
# With --guard (guardrail-stop GS-T06) the leaf's first commit also holds a guardrails.yaml that guards main.go, the
# program the task changes, and the run is expected to stop at guardrail-change when the task would land. It prints PASS
# or FAIL for:
#   - the run stopped at guardrail-change before the task landed (ygg exit 3, at the node the output names, whose gate
#     file says guardrail-change);
#   - the gate file names the guarded path main.go with its reason;
#   - the leaf's main had not moved at the stop;
#   - the run stopped at guardrail-change once: the pins that Odin makes are not a stop, and nothing else is.
# The smoke then approves the stop with `ygg approve`, as the operator would (a NOTE line says so), and the checks
# above run on the run that went on: it ends done, the task lands, the pointer moves. Without --guard a stop at any
# approval point fails the smoke, as before.
# It ends with `smoke-change: PASS` or `smoke-change: FAIL (<first reason>)` and the folder.
# Before anything is made it refuses: a Voluspa folder (--library, else the umbrella's) with no library.yaml or no
# graphs/change/graph.yaml at its HEAD (the run reads a library at its commit); a realm nidavellir-go (the umbrella's)
# with no pack.yaml at its HEAD, or whose pack has no accept check, which the graph's move runs (CG-T07); a kit that
# lacks a file. The realm and the libraries are read at HEAD because the run reads them there: a change that is not
# committed does not count.
# Needs: DIR/factory.yaml (it names the engine in sandbox.engine; this script never writes it), what ygg-engine.sh
# checks (the engine up and rootless, the devcontainer CLI 0.89.0, the bind mount), jq and git. --yggdrasil is the
# folder that holds odin (and its kit), voluspa, jormungandr and the realm nidavellir-go, flat or in groups as its
# .gitmodules says (default: the yggdrasil folder beside this repo); --library replaces only its voluspa: a Voluspa
# folder, which holds library.yaml. --no-build skips the image build. The ygg is the one from PATH, or YGG_CMD, built
# from that odin (ygg-build.sh; --any-ygg skips the check).
# Everything goes to a new folder DIR/smoke-change-<time>.*, which is kept: the config, the project, the run's output
# (run.txt) and report.txt. The run's day budget is kept there too (XDG_STATE_HOME), apart from the operator's. Exit 0
# PASS, 1 a check failed, 2 refused before any run.
# Defaults: DIR=$HOME/ygg-it. For tests and other machines: YGG_CMD (how ygg runs), YGG_BIND (the bind mount, default
# /mnt/wsl/ygg-bind), YGG_CLI_VERSION (default 0.89.0) and YGG_ENGINE_CHECK=0 (skips ygg-engine.sh).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=ygg-build-facts.sh
. "$HERE/ygg-build-facts.sh"
# shellcheck source-path=SCRIPTDIR source=lib/ygg-leaf.sh
. "$HERE/lib/ygg-leaf.sh"
dir="$HOME/ygg-it" umbrella="$(ygg_default_umbrella "$HERE")" build=1 any_ygg=0 library="" guard=0
usage() { echo "usage: ygg-smoke-change.sh [--folder DIR] [--yggdrasil DIR] [--library DIR] [--guard] [--no-build] [--any-ygg]" >&2; exit 2; }
fail() { echo "smoke-change: $*" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --folder) [ $# -ge 2 ] || usage; dir="$2"; shift 2 ;;
    --yggdrasil) [ $# -ge 2 ] || usage; umbrella="$2"; shift 2 ;;
    --library) [ $# -ge 2 ] || usage; library="$2"; shift 2 ;;
    --guard) guard=1; shift ;;
    --no-build) build=0; shift ;;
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
for tool in jq git; do command -v "$tool" >/dev/null 2>&1 || fail "$tool is not installed"; done
umbrella="$(cd "$umbrella" 2>/dev/null && pwd)" || fail "no folder $umbrella (--yggdrasil)"
odin="$(ygg_leaf "$umbrella" odin)" voluspa="$(ygg_leaf "$umbrella" voluspa)" jormungandr="$(ygg_leaf "$umbrella" jormungandr)"
realm="$(ygg_leaf "$umbrella" nidavellir-go)"
realms_dir="$(dirname "$realm")" # the folder of the realms: the umbrella, or its realms/
if [ -n "$library" ]; then
  voluspa="$(cd "$library" 2>/dev/null && pwd)" || fail "no folder $library (--library)"
  [ -f "$voluspa/library.yaml" ] || fail "$voluspa/library.yaml is missing: --library is a Voluspa folder, which holds library.yaml"
fi
kit="$odin/testdata/smoke-change"
for f in "$kit/factory.example.yaml" "$kit/brief.md" "$kit/script.yaml" "$kit/project/umbrella.yaml" "$kit/project/leaf/go.mod"; do
  [ -f "$f" ] || fail "$f is missing (--yggdrasil)"
done
ygg_guard smoke-change "$odin" "$any_ygg" 0 "${YGG_CMD:-}" || exit 2
ygg="${YGG_CMD:-ygg}"
# A ' & | or backslash in a path would break the sed that writes the config: refuse it before anything is made.
case "$umbrella$dir$engine$voluspa" in *[\&\|\\\']*) fail "a folder or the engine holds one of ' & | \\" ;; esac

# The libraries and the realm, as the run reads them: a folder that is a git work tree at its HEAD (Odin reads a
# library at the project's pin, else at its HEAD, and a realm at its committed files), any other folder as it is.
at_head() { # at_head DIR PATH: prints the file PATH of DIR as the run reads it; exit 1 if none
  if git -C "$1" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    git -C "$1" cat-file blob "HEAD:./$2" 2>/dev/null
  else
    cat -- "$1/$2" 2>/dev/null
  fi
}
where() { # where DIR PATH: how a refusal names the file PATH of DIR
  if git -C "$1" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    printf '%s at HEAD (the run reads the folder'"'"'s commit)\n' "$1/$2"
  else
    printf '%s\n' "$1/$2"
  fi
}
at_head "$voluspa" graphs/change/graph.yaml >/dev/null ||
  fail "the graph voluspa/change has no $(where "$voluspa" graphs/change/graph.yaml) (--library, or the umbrella's voluspa)"
pack="$(at_head "$realm" pack.yaml)" ||
  fail "the realm nidavellir-go has no $(where "$realm" pack.yaml): --yggdrasil names a checkout whose nidavellir-go is checked out"
# The move of voluspa/change runs the realm's check accept on the acceptance stack (CG-T07): a pack without it fails
# the run at its first move, after every image is built, so it is refused here.
grep -q -E '^[[:space:]]+accept:' <<<"$pack" ||
  fail "the realm nidavellir-go has no accept check in $(where "$realm" pack.yaml): the move of voluspa/change runs it; use a checkout whose nidavellir-go has it (CG-T07)"

work="$(mktemp -d "$dir/smoke-change-$(date +%Y%m%d-%H%M%S).XXXX")"
chmod 755 "$work"
echo "smoke-change: made $work"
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
sed -i -e "s|\({ host: [^,]*, engine: \)[^ }]*|\1$bind|" "$cfg"

# The project: Example Studio's umbrella, and its leaf at the path the kit's umbrella.yaml lists, a git repo on main
# added as a submodule and absorbed into the umbrella's .git, as Odin adds a leaf (internal/remote/local.go).
leaf_path=tools/hello
mark="smoke-change: the proposal planner wrote this in its copy of the project" # the kit's script.yaml writes it
p="$work/project"
leaf="$p/$leaf_path"
commit() { git -C "$1" -c user.name=ygg -c user.email=ygg@example.invalid commit -q -m "$2"; }
mkdir -p "$leaf"
git -C "$p" init -q -b main
cp -- "$kit/project/umbrella.yaml" "$p/umbrella.yaml"
cp -R -- "$kit/project/leaf/." "$leaf/"
if [ "$guard" -eq 1 ]; then # the list that the task's change to main.go must stop at (GS-T06)
  printf 'version: 1\nguarded:\n  - path: main.go\n    why: the program the task changes\n' >"$leaf/guardrails.yaml"
fi
git -C "$leaf" init -q -b main
git -C "$leaf" add -A
commit "$leaf" "the tool hello of Example Studio"
git -C "$p" submodule add -q "./$leaf_path" "$leaf_path"
git -C "$p" submodule absorbgitdirs -- "$leaf_path"
git -C "$p" add umbrella.yaml .gitmodules "$leaf_path"
commit "$p" "the project of Example Studio, with its leaf $leaf_path"
leaf0="$(git -C "$leaf" rev-parse HEAD)"

results=() reasons=()
verdict() { # verdict RC DESCRIPTION: PASS when RC is 0
  local line="PASS  $2"
  [ "$1" -eq 0 ] || { line="FAIL  $2"; reasons+=("$2"); }
  echo "$line"
  results+=("$line")
}

if [ "$build" -eq 1 ]; then
  echo "smoke-change: building the sandbox images (a built stack is skipped)"
  build_rc=0
  eval "$ygg sandbox build --config '$cfg' --all" || build_rc=$?
  if [ "$build_rc" -ne 0 ]; then
    echo "smoke-change: the folder is $work"
    echo "smoke-change: FAIL (the sandbox build failed)"
    exit 1
  fi
fi

before="$(find "$p/.factory/runs" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort || true)"
set +e
eval "$ygg run --project '$p' --config '$cfg' --graph voluspa/change --brief '$kit/brief.md'" 2>&1 | tee "$work/run.txt"
run_rc="${PIPESTATUS[0]}"
set -e
after="$(find "$p/.factory/runs" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort || true)"
R="$(comm -13 <(printf '%s\n' "$before") <(printf '%s\n' "$after") | grep . | tail -n 1 || true)"
if [ "$guard" -eq 1 ]; then
  # The run is expected to stop at guardrail-change when the task would land; the smoke approves it as the operator
  # would, and the checks below judge the run that went on.
  # Odin's output: "Run ID stopped at the hard approval point guardrail-change. Read DIR, then run:" and, under it,
  # "  ygg approve ID NODE [--note ...]": the node is the one the approval names.
  stop_node="$(sed -n 's/^ *ygg approve [^ ]* \([a-z0-9-]*\) .*/\1/p' "$work/run.txt" | tail -n 1)"
  gate_file="$R/gates/$stop_node-1.md"
  if [ "$run_rc" -eq 3 ] && [ -n "$R" ] && [ -n "$stop_node" ] && grep -q -s -F "(guardrail-change)" "$gate_file"; then
    verdict 0 "the run stopped at guardrail-change before the task landed (exit 3, node $stop_node)"
    if grep -q -s -F "main.go" "$gate_file" && grep -q -s -F "the program the task changes" "$gate_file"; then
      verdict 0 "the gate file names the guarded path main.go with its reason"
    else
      verdict 1 "the gate file $gate_file does not name main.go with its reason (the program the task changes)"
    fi
    stopped_main="$(git -C "$leaf" rev-parse -q --verify refs/heads/main 2>/dev/null || true)"
    if [ "$stopped_main" = "$leaf0" ]; then
      verdict 0 "$leaf_path's main had not moved at the stop"
    else
      verdict 1 "$leaf_path's main had moved when the run stopped (${stopped_main:-nothing}, the smoke made it at $leaf0)"
    fi
    echo "NOTE  approved $stop_node, as its operator would (the task changes the guarded main.go)"
    set +e
    eval "$ygg approve '${R##*/}' '$stop_node' --project '$p' --config '$cfg' --note 'The change smoke approves the guarded path.'" 2>&1 | tee -a "$work/run.txt"
    run_rc="${PIPESTATUS[0]}"
    set -e
    stops="$(grep -l -s -F "(guardrail-change)" "$R"/gates/*.md 2>/dev/null | wc -l | tr -d ' ')"
    if [ "$stops" -eq 1 ]; then
      verdict 0 "the run stopped at guardrail-change once: Odin's own pins stopped nothing"
    else
      verdict 1 "the run stopped at guardrail-change $stops times, want once"
    fi
  else
    verdict 1 "the run did not stop at guardrail-change before the task landed (exit $run_rc, node ${stop_node:-none}; its output is $work/run.txt)"
  fi
fi
rc=0
{ [ "$run_rc" -eq 0 ] && [ -n "$R" ]; } || rc=1
said="ended done"
[ "$rc" -eq 0 ] || said="did not end done"
verdict "$rc" "the voluspa/change run $said (exit $run_rc, run ${R##*/}; its output is $work/run.txt)"

# The change folder: the one folder under docs/2-engineering/changes, named <date>-<slug of its proposal>, with the
# six files committed.
changes="docs/2-engineering/changes"
folders=()
while IFS= read -r f; do folders+=("$f"); done < <(find "$p/$changes" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort)
if [ "${#folders[@]}" -ne 1 ]; then
  verdict 1 "the project has ${#folders[@]} change folders under $changes, want one"
else
  name="${folders[0]##*/}" missing=()
  for f in proposal.md proposal.json delta.md delta.json tasks.md plan.json; do
    git -C "$p" cat-file -e "HEAD:$changes/$name/$f" 2>/dev/null || missing+=("$f")
  done
  slug="$(jq -r '.slug // empty' "$p/$changes/$name/proposal.json" 2>/dev/null || true)"
  if [ "${#missing[@]}" -ne 0 ]; then
    verdict 1 "the change folder $changes/$name lacks ${missing[*]} in the project's last commit"
  elif ! [[ "$name" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}-(.*)$ ]] || [ "${BASH_REMATCH[1]}" != "$slug" ]; then
    verdict 1 "the change folder $changes/$name is not named <date>-<slug> with its proposal's slug '$slug'"
  else
    verdict 0 "the change folder $changes/$name holds proposal.md, proposal.json, delta.md, delta.json, tasks.md and plan.json, committed"
  fi
fi

# The proposal planner's writes, in its copy: the proof below means something only when they happened.
copy="${R:-$work/no-run}/scratch/proposal/project"
if grep -q -s -F "$mark" "$copy/WRITTEN" && grep -q -s -F "$mark" "$copy/$leaf_path/AGENTS.md"; then
  verdict 0 "the proposal planner wrote WRITTEN and edited $leaf_path/AGENTS.md in its copy ($copy)"
else
  verdict 1 "the proposal planner's writes are not in its copy ($copy/WRITTEN and $leaf_path/AGENTS.md with the mark), so the smoke cannot show they stayed there"
fi

# Nothing of them in the project: any commit of the umbrella or the leaf (every ref), or their working copies.
leak="" # where the first one is
for repo in "$p" "$leaf"; do
  [ -z "$leak" ] || break
  while IFS= read -r rev; do
    # not `| grep -q`: it stops at the first match, git then dies of SIGPIPE, and pipefail reads that as "no match"
    names="$(git -C "$repo" ls-tree -r --name-only "$rev")"
    if grep -E '(^|/)WRITTEN$' <<<"$names" >/dev/null; then leak="$repo, commit $rev: a file WRITTEN"; break; fi
    if git -C "$repo" grep -q -F "$mark" "$rev" -- 2>/dev/null; then leak="$repo, commit $rev: a line with the mark"; break; fi
  done < <(git -C "$repo" rev-list --all)
done
if [ -z "$leak" ]; then
  found="$(find "$p" \( -path "$p/.factory" -o -name .git \) -prune -o -type f \( -name WRITTEN -o -exec grep -q -F "$mark" {} \; \) -print 2>/dev/null | head -n 1)"
  [ -z "$found" ] || leak="$found, in the working copy"
fi
if [ -z "$leak" ]; then
  verdict 0 "nothing the proposal planner wrote in its copy is in the project: no WRITTEN and no line with the mark, in any commit of the umbrella or of $leaf_path, or in their working copies"
else
  verdict 1 "what the proposal planner wrote in its copy reached the project: $leak"
fi

# The task landed in the leaf, and the umbrella's pointer moved to it.
main="$(git -C "$leaf" rev-parse -q --verify refs/heads/main 2>/dev/null || true)"
if [ -n "$main" ] && [ "$main" != "$leaf0" ]; then
  verdict 0 "the task landed on $leaf_path's main ($leaf0 -> $main)"
else
  verdict 1 "the task did not land: $leaf_path's main is still at ${main:-nothing} (the smoke made it at $leaf0)"
fi
pointer="$(git -C "$p" rev-parse -q --verify "HEAD:$leaf_path" 2>/dev/null || true)"
if [ -n "$main" ] && [ "$main" != "$leaf0" ] && [ "$pointer" = "$main" ]; then
  verdict 0 "the umbrella's pointer to $leaf_path moved to that main ($pointer)"
else
  verdict 1 "the umbrella's pointer to $leaf_path is at ${pointer:-nothing}, not at its main ${main:-(none)} after the task"
fi

# The grade: skipped, with no grader in factory.yaml.
skipped="graded: skipped, no grader in factory.yaml"
if [ -n "$R" ] && [ -f "$R/ledger.jsonl" ] && jq -e -s --arg s "$skipped" \
  'any(.[]; .event == "node_finished" and ."ygg.node.id" == "grade" and ."ygg.result" == $s)' "$R/ledger.jsonl" >/dev/null 2>&1; then
  verdict 0 "the grade was skipped (no grader in factory.yaml)"
else
  verdict 1 "the grade was not skipped: the ledger has no node_finished of grade with '$skipped'"
fi

echo
echo "smoke-change: the folder is $work"
printf '%s\n' "${results[@]}" >"$work/report.txt"
echo "smoke-change: the report is $work/report.txt"
if [ "${#reasons[@]}" -ne 0 ]; then echo "smoke-change: FAIL (${reasons[0]})"; exit 1; fi
echo "smoke-change: PASS"
