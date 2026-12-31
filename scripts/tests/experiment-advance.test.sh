#!/usr/bin/env bash
# Tests for experiment_advance.py: land the tasks before the cells' task, for real, in a copy of a frozen task.
#   scripts/tests/experiment-advance.test.sh
# No engine, no model, no network. The fake ygg answers `resume` and `metrics`; `resume` lands the tasks in FAKE_LAND (space
# separated ids): a task_done event in the ledger and a done status in features.json, one a second, then waits.
# shellcheck disable=SC2329,SC2016
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS="$(cd "$HERE/.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
# shellcheck source-path=SCRIPTDIR source=stdin-tty.sh
. "$HERE/stdin-tty.sh"
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }
F="$T/frozen"; P="$F/project"; R="$P/.factory/runs/run-1"
mkdir -p "$P/.git" "$R"
printf '[core]\n' > "$P/.git/config"
printf '{"root": "%s", "config_path": "%s/factory.yaml"}\n' "$P" "$F" > "$R/run.json"
printf '{"event":"run_started"}\n' > "$R/ledger.jsonl"
printf 'roles: {}\n' > "$F/factory.yaml"
printf '{"tasks": [{"id": "x-T001", "status": "todo"}, {"id": "x-T002", "status": "todo"}, {"id": "x-T003", "status": "todo"}]}\n' > "$P/.factory/features.json"
cat > "$T/base.yaml" <<'YAML'
mode: unattended
roles:
  planner: { agent: scripted, model: none }
  implementer: { agent: scripted, model: none }
  reviewer: { agent: claude-code, model: sonnet }
gates: { design: auto }
sandbox: { engine: "unix:///x.sock" }
YAML
cat > "$T/ygg" <<'EOF2'
#!/usr/bin/env bash
case "${1:-} ${2:-}" in "run --"* | "run approve" | "run reject" | "run resume" | "run retry") [ -z "${STDIN_LOG:-}" ] || { t=none; [ ! -t 0 ] || t=tty; echo "$2 $t" >>"$STDIN_LOG"; } ;; esac
case "${1:-} ${2:-}" in
  "run resume"|"run approve"|"run reject"|"run retry"|"run review"|"run grade"|"run score"|"run record"|"run report"|"view status"|"view metrics"|"view board") v="$2"; shift 2; set -- "$v" "$@" ;;
  "project init") shift 2; set -- starter "$@" ;;
  "library pin") shift 2; set -- pin "$@" ;;
esac
case "$1" in
  resume)
    echo "$*" > "$FAKE_LOG.args"
    project=""; while [ $# -gt 0 ]; do [ "$1" = --project ] && project="$2"; shift; done
    cp "$project/../factory.yaml" "$FAKE_LOG.config"
    for id in ${FAKE_LAND:-}; do
      echo "{\"event\":\"task_done\",\"ygg.task.id\":\"$(echo "$id" | tr A-Z a-z)\"}" >> "$project/.factory/runs/run-1/ledger.jsonl"
      sed -i "s/\"$id\", \"status\": \"todo\"/\"$id\", \"status\": \"done\"/" "$project/.factory/features.json"
      sleep 1
    done
    [ -z "${FAKE_EVENT:-}" ] || echo "$FAKE_EVENT" >> "$project/.factory/runs/run-1/ledger.jsonl"
    echo "resumed"; sleep "${FAKE_SLEEP:-0}"; exit "${FAKE_RC:-0}" ;;
  metrics)
    cat "$FAKE_METRICS" ;;
esac
EOF2
chmod +x "$T/ygg"
export FAKE_LOG="$T/log" FAKE_METRICS="$SCRIPTS/testdata/experiment/metrics/pass.json"
ADV() { with_tty uv run --no-project --quiet --with PyYAML==6.0.4 python -I -c "import sys; sys.path.insert(0, sys.argv.pop(1)); import experiment_advance as ea; sys.exit(ea.main())" "$SCRIPTS" "$@"; }
common=(--frozen "$F" --ygg-config "$T/base.yaml" --model qwen-base --ygg "$T/ygg")

export FAKE_LAND="x-T001 x-T002" FAKE_SLEEP=30
ADV "${common[@]}" --serve home,claude --out "$T/out" --until x-T003 --time-cap 120 > "$T/o1" 2>&1; rc=$?
check "it lands the tasks before the target, then stops the run (exit 0)" bash -c "[ $rc -eq 0 ] && grep -q 'x-T003' '$T/out/frozen.txt'"
check "the setup's place is what --serve says" grep -q -- "--serve home,claude" "$T/log.args"
check "the setup's implementer is the model and escalation stops" bash -c "grep -q 'model: qwen-base' '$T/out/factory.yaml' && ! grep -q '^models:' '$T/out/factory.yaml' && grep -q 'escalation: stop' '$T/out/factory.yaml'"
check "frozen.txt names the next task, the landed ones and their attempts and minutes" bash -c "grep -q '^task: x-T003' '$T/out/frozen.txt' && grep -q '^landed: x-T001 x-T002' '$T/out/frozen.txt' && grep -q '^setup_active_ms: 840000' '$T/out/frozen.txt'"
check "the frozen source is not changed" bash -c "grep -q 'todo' '$P/.factory/features.json'"
ADV "${common[@]}" --out "$T/out" --until x-T003 > "$T/o2" 2>&1; rc=$?
check "an out folder that has its project is refused without --continue (exit 2)" bash -c "[ $rc -eq 2 ]"
export FAKE_LAND="" FAKE_SLEEP=0 FAKE_RC=3 FAKE_EVENT='{"event":"escalation","ygg.node.id":"x-t001-implement","ygg.note":"attempts-exhausted: 3 attempts ended"}'
rm -rf "$T/out2"
ADV "${common[@]}" --out "$T/out2" --until x-T003 > "$T/o3" 2>&1; rc=$?
check "with no --serve, none in the config and none recorded, nothing is said" bash -c "! grep -q -- --serve '$T/log.args'"
cp "$T/base.yaml" "$T/base.kept"; cp "$R/run.json" "$T/run.kept"
printf '{"root": "%s", "config_path": "%s/factory.yaml", "steps": {"design": {"endpoint": "rack"}}}\n' "$P" "$F" > "$R/run.json"
ADV "${common[@]}" --out "$T/out3" --until x-T003 > "$T/o4" 2>&1; norc=$?
check "but when the frozen run recorded a place it is refused (exit 2), and nothing is made" bash -c "[ $norc -eq 2 ] && grep -q 'nothing says where the setup runs' '$T/o4' && [ ! -e '$T/out3' ]"
echo 'serve: { default: [home] }' >> "$T/base.yaml"
ADV "${common[@]}" --out "$T/out3" --until x-T003 > "$T/o4" 2>&1
check "the config's serve goes there as a run file" bash -c "grep -q -- '--serve $T/out3/serve.yaml' '$T/log.args' && grep -q home '$T/out3/serve.yaml'"
mv "$T/base.kept" "$T/base.yaml"; mv "$T/run.kept" "$R/run.json"
check "a stop at an escalation is exit 1 and says which node" bash -c "[ $rc -eq 1 ] && grep -q 'x-t001-implement' '$T/o3'"
check "no run is started or answered with a terminal on standard input" stdin_none
[ -n "${SHARD:-}" ] || check "and the runs this test is about were made: resume" stdin_none resume
git init -q "$T/repo"; ln -s "$T/repo/base.yaml" "$T/link.yaml"; cp "$T/base.yaml" "$T/repo/base.yaml"; printf 'endpoints: { claude: {} }\n' >> "$T/repo/base.yaml"
ADV --frozen "$T/frozen" --ygg-config "$T/link.yaml" --model qwen-base --ygg "$T/ygg" --out "$T/placed" --until x-T003 > "$T/placed.out" 2>&1; rc=$?
check "a config behind a link into a repository is refused, and nothing is made" bash -c "[ $rc -eq 2 ] && grep -q 'link.yaml' '$T/placed.out' && [ ! -e '$T/placed' ]"
exit "$fail"
