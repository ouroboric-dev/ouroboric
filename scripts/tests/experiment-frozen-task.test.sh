#!/usr/bin/env bash
# Tests for experiment-frozen-task.sh, on a stub `ygg`.   scripts/tests/experiment-frozen-task.test.sh
# No engine, no model, no network, no credentials: the source run is skipped (--source-outputs) or refused before it starts.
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
printf '{"tasks": [{"id": "slots-T001"}, {"id": "slots-T002"}]}\n' > "$T/src/plan.json"
printf '{"title": "S"}\n' > "$T/src/spec.json"
cat > "$T/ygg" <<'EOF2'
#!/usr/bin/env bash
case "${1:-} ${2:-}" in
  "run resume"|"run approve"|"run reject"|"run retry"|"run review"|"run grade"|"run score"|"run record"|"run report"|"view status"|"view metrics"|"view board") v="$2"; shift 2; set -- "$v" "$@" ;;
  "project init") shift 2; set -- starter "$@" ;;
  "library pin") shift 2; set -- pin "$@" ;;
esac
cmd="$1"; shift
project=""
while [ $# -gt 0 ]; do case "$1" in --project) project="$2"; shift 2 ;; --json) shift ;; --*) shift 2 ;; *) shift ;; esac; done
case "$cmd" in
  run) R="$project/.factory/runs/20261217-000000-aaaaaa"; mkdir -p "$R"; exit "${FAKE_FREE_RC:-4}" ;;
  metrics) echo '{"time": {"active_ms": 4200}, "usage": {"cost_usd": 0}}' ;;
esac
EOF2
chmod +x "$T/ygg"
build() { YGG_CMD="$T/ygg" "$S/experiment-frozen-task.sh" --folder "$T/it" --yggdrasil "$U" --any-ygg "$@" > "$T/out" 2>&1; rc=$?; }
build --out "$T/f1" --source-outputs "$T/src"
check "a rebuild from outputs: exit 0, replay.yaml and frozen.txt are written" bash -c "[ $rc -eq 0 ] && [ -f '$T/f1/replay.yaml' ] && [ -d '$T/f1/project/.factory/runs' ] && [ -f '$T/f1/factory.yaml' ]"
check "frozen.txt names the run, the first task and the free phase's time" bash -c "grep -q '^run: 20261217-000000-aaaaaa' '$T/f1/frozen.txt' && grep -q '^task: slots-T001' '$T/f1/frozen.txt' && grep -q 'free_phase_active_ms: 4200' '$T/f1/frozen.txt'"
check "the replay pauses at every task" bash -c "grep -c 'pause here' '$T/f1/replay.yaml' | grep -q '^2$'"
check "the free phase's config scripts every role from the replay" bash -c "[ \$(grep -c 'script: $T/f1/replay.yaml' '$T/f1/factory.yaml') -ge 5 ]"
build --out "$T/f2" --source-outputs "$T/src" --task slots-T002
check "a task that is not the first of the plan is refused (exit 1)" bash -c "[ $rc -eq 1 ] && grep -q 'not the first task' '$T/out'"
FAKE_FREE_RC=0 build --out "$T/f3" --source-outputs "$T/src"
check "a free phase that does not pause (exit 0, not 4) fails (exit 1)" bash -c "[ $rc -eq 1 ] && grep -q 'wanted 4' '$T/out'"
build --out "$T/f1" --source-outputs "$T/src"
check "a folder that holds files is refused (exit 2)" bash -c "[ $rc -eq 2 ]"
build --out "$T/f4" --env "$T/no-such-env"
check "a real run without a credentials file is refused before anything is made (exit 2)" bash -c "[ $rc -eq 2 ] && [ ! -e '$T/f4' ]"
printf 'CLAUDE_CODE_OAUTH_TOKEN=\n' > "$T/env"
build --out "$T/f4" --env "$T/env"
check "a credentials file with no value is refused (exit 2)" bash -c "[ $rc -eq 2 ] && grep -q 'CLAUDE_CODE_OAUTH_TOKEN' '$T/out'"
build --out "$T/f5" --dry-run --source-outputs "$T/src"
check "a dry run starts nothing and makes nothing (exit 0)" bash -c "[ $rc -eq 0 ] && grep -q 'nothing was started' '$T/out' && [ ! -e '$T/f5/project' ]"
exit "$fail"
