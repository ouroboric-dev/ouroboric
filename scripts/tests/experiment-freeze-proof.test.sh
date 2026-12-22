#!/usr/bin/env bash
# Tests for experiment-freeze-proof.sh, on a stub `ygg`.   scripts/tests/experiment-freeze-proof.test.sh
# The stub writes the run folder, the ledger and the metrics that the free phase and each resume leave, with the faults a
# case asks for. No engine, no model, no network.
# shellcheck disable=SC2329,SC2016
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$(cd "$HERE/.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 YGG_ENGINE_CHECK=0
U="$T/umbrella"
mkdir -p "$U/voluspa/software" "$U/midgard-react/testdata/design-input" "$U/odin"
printf 'nodes: []\n' > "$U/voluspa/software/graph.yaml"
printf 'name: midgard-react\n' > "$U/midgard-react/pack.yaml"
mkdir -p "$T/it" "$T/src"
printf 'sandbox:\n  engine: unix://%s/e.sock\n' "$T" > "$T/it/factory.yaml"
printf '{"tasks": [{"id": "status-T001"}, {"id": "status-T002"}]}\n' > "$T/src/plan.json"
printf '{"title": "S"}\n' > "$T/src/spec.json"
# The stub: FAKE_FREE_RC (default 4), FAKE_RESUME_RC (default 4), FAKE_SAME (both cells take the same attempts),
# FAKE_REDO (a resume runs the spec node again).
cat > "$T/ygg" <<'EOF2'
#!/usr/bin/env bash
case "${1:-} ${2:-}" in
  "run resume"|"run approve"|"run reject"|"run retry"|"run review"|"run grade"|"run score"|"run record"|"run report"|"view status"|"view metrics"|"view board") v="$2"; shift 2; set -- "$v" "$@" ;;
  "project init") shift 2; set -- starter "$@" ;;
  "library pin") shift 2; set -- pin "$@" ;;
esac
cmd="$1"; shift
project=""; id=""
while [ $# -gt 0 ]; do case "$1" in --project) project="$2"; shift 2 ;; --json) shift ;; --*) shift 2 ;; *) id="$1"; shift ;; esac; done
case "$cmd" in
  run)
    R="$project/.factory/runs/20261217-000000-aaaaaa"; mkdir -p "$R"
    printf '{"root": "%s", "config_path": "%s/../factory.yaml"}\n' "$project" "$project" > "$R/run.json"
    printf '{"event":"node_started","ygg.node.id":"design"}\n{"event":"node_started","ygg.node.id":"spec"}\n' > "$R/ledger.jsonl"
    exit "${FAKE_FREE_RC:-4}" ;;
  resume)
    R="$project/.factory/runs/$id"
    printf '{"event":"node_started","ygg.node.id":"status-t001-implement"}\n' >> "$R/ledger.jsonl"
    [ -z "${FAKE_REDO:-}" ] || printf '{"event":"node_started","ygg.node.id":"spec"}\n' >> "$R/ledger.jsonl"
    exit "${FAKE_RESUME_RC:-4}" ;;
  metrics)
    case "$project" in
      */frozen/project) echo '{"time": {"active_ms": 100000}, "usage": {"cost_usd": 0}, "tasks": [{"id": "status-T001", "status": "todo"}, {"id": "status-T002", "status": "todo"}]}' ;;
      *) att=1; case "$project" in *second-attempt*) att=2 ;; esac; [ -z "${FAKE_SAME:-}" ] || att=1
         echo "{\"time\": {\"active_ms\": 160000}, \"usage\": {\"cost_usd\": 0}, \"tasks\": [{\"id\": \"status-T001\", \"status\": \"done\", \"attempts\": $att, \"usage\": {\"turns\": 4, \"in_tokens\": 10, \"out_tokens\": 1}}, {\"id\": \"status-T002\", \"status\": \"todo\"}]}" ;;
    esac ;;
esac
EOF2
chmod +x "$T/ygg"
proof() { YGG_CMD="$T/ygg" "$S/experiment-freeze-proof.sh" --folder "$T/it" --yggdrasil "$U" --any-ygg --source-outputs "$T/src" > "$T/out" 2>&1; rc=$?; }
has() { grep -q -E -- "$1" "$T/out"; }
proof
check "a run that goes right: every check passes (exit 0)" bash -c "[ $rc -eq 0 ] && grep -q 'every check passed' '$T/out' && ! grep -q '^FAIL' '$T/out'"
check "the freeze, the free phase, both thaws and the KPIs are each checked" bash -c "[ \$(grep -c '^PASS' '$T/out') -ge 12 ]"
check "the notes give the upstream time and the KPIs of each cell" bash -c "grep -q 'free phase took 100000 ms' '$T/out' && grep -q 'first-attempt KPIs: pass' '$T/out' && grep -q 'second-attempt KPIs: pass' '$T/out'"
check "the active time of a cell is its run's less the free phase (1 minute)" has 'first-attempt KPIs: pass \{"active_time_min": 1\.0,'
FAKE_SAME=1 proof
check "two cells with the same attempts fail the check that they differ (exit 1)" bash -c "[ $rc -eq 1 ] && grep -q '^FAIL  the thaw: the two cells differ' '$T/out'"
FAKE_REDO=1 proof
check "an upstream node that runs again after the pause fails (exit 1)" bash -c "[ $rc -eq 1 ] && grep -q '^FAIL  the thaw (first-attempt): no upstream node ran again' '$T/out'"
FAKE_FREE_RC=0 proof
check "a free phase that does not pause fails and stops there (exit 1)" bash -c "[ $rc -eq 1 ] && grep -q '^FAIL  the free phase: ygg run paused' '$T/out' && ! grep -q 'the thaw' '$T/out'"
FAKE_RESUME_RC=1 proof
check "a resume that fails is a FAIL (exit 1)" bash -c "[ $rc -eq 1 ] && grep -q '^FAIL  the thaw (first-attempt): ygg run resume' '$T/out'"
proof_missing() { YGG_CMD="$T/ygg" "$S/experiment-freeze-proof.sh" --folder "$T/none" --yggdrasil "$U" --any-ygg > "$T/out" 2>&1; rc=$?; }
proof_missing
check "a missing folder is refused before any run (exit 2)" bash -c "[ $rc -eq 2 ]"
exit "$fail"
