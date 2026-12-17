#!/usr/bin/env bash
# Tests for experiment_thaw.py: a frozen project copied for one cell.   scripts/tests/experiment-thaw.test.sh
# shellcheck disable=SC2329,SC2016
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS="$(cd "$HERE/.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }
THAW() { python3 -I "$SCRIPTS/experiment_thaw.py" "$@"; }
F="$T/frozen"; P="$F/project"
mkdir -p "$P/.git" "$P/.factory/runs/r1/sandbox/ygg1" "$P/repos/api"
printf '[submodule "api"]\n\turl = %s/repos/api\n' "$P" > "$P/.git/config"
printf '{"root": "%s", "config_path": "%s/factory.yaml", "id": "r1"}\n' "$P" "$F" > "$P/.factory/runs/r1/run.json"
printf 'x: %s\n' "$P" > "$P/.factory/runs/r1/sandbox/ygg1/devcontainer.json"
printf 'a\n' > "$P/.factory/runs/r1/ledger.jsonl"
printf 'roles: {}\n' > "$F/factory.yaml"
THAW --frozen "$F" --cell "$T/c1" > "$T/out" 2>&1; rc=$?
check "it copies the project and exits 0" bash -c "[ $rc -eq 0 ] && [ -f '$T/c1/project/.factory/runs/r1/ledger.jsonl' ]"
check "run.json names the copy as its root and the cell's config" bash -c "grep -q '\"root\": \"$T/c1/project\"' '$T/c1/project/.factory/runs/r1/run.json' && grep -q '$T/c1/factory.yaml' '$T/c1/project/.factory/runs/r1/run.json'"
check "the git config names the copy's leaves" bash -c "grep -q '$T/c1/project/repos/api' '$T/c1/project/.git/config' && ! grep -q '$F' '$T/c1/project/.git/config'"
check "the sandbox folders of the run are not copied" bash -c "[ ! -e '$T/c1/project/.factory/runs/r1/sandbox/ygg1' ]"
check "the frozen project is not changed" bash -c "grep -q '\"root\": \"$P\"' '$P/.factory/runs/r1/run.json' && [ -d '$P/.factory/runs/r1/sandbox/ygg1' ]"
THAW --frozen "$F" --cell "$T/c1" > "$T/out2" 2>&1; rc=$?
check "a cell folder that has its project is refused (exit 2)" bash -c "[ $rc -eq 2 ]"
THAW --frozen "$T/none" --cell "$T/c2" > "$T/out3" 2>&1; rc=$?
check "a folder with no frozen run is refused (exit 2)" bash -c "[ $rc -eq 2 ] && grep -q 'no project with a run' '$T/out3'"
exit "$fail"
