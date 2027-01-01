#!/usr/bin/env bash
# Tests for experiment-retro.py: Retro A and Retro B of an experiment, run through `ygg run` on the blind copy (B-481).
#   scripts/tests/experiment-retro.test.sh
# A fake `ygg` stands in for the engine: no model, no network, no money.
# shellcheck disable=SC2329,SC2016  # the case functions are called by check; the python texts hold literal quotes
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS="$(cd "$HERE/.." && pwd)"
FIX="$SCRIPTS/testdata/experiment/exp1-fast.yaml"
M="$SCRIPTS/testdata/experiment/metrics"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
# shellcheck source-path=SCRIPTDIR source=stdin-tty.sh
. "$HERE/stdin-tty.sh"
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }
PY() { uv run --no-project --quiet --with PyYAML==6.0.4 python -I "$@"; }
RETRO() { CHECK_REPOS_OPERATOR="zzoperator" with_tty uv run --no-project --quiet --with PyYAML==6.0.4 python -I "$SCRIPTS/experiment-retro.py" --ygg "$T/ygg" "$@"; }
EXP() { PY "$SCRIPTS/experiment.py" "$@"; }
printf 'active_time_min: 3\nturns: 1\n' > "$T/weights.yaml"
W="$(sha256sum "$T/weights.yaml" | cut -d' ' -f1)"
sed -E "s/^weights_sha256: .*/weights_sha256: \"$W\"/" "$FIX" > "$T/spec.yaml"
E="$T/exp"
PY -c "
import sys, json, pathlib; sys.path.insert(0, sys.argv[1])
import experiment_spec as es, experiment_run as er
class E:
    def env(self): return {'ygg_build': 'b1', 'lab_sha256': 'l', 'reviewer': 'r'}
    def load(self, entry): return (True, '', 1.0)
    def run_cell(self, spec, arm, cell, project):
        return er.Outcome('r-' + arm.name, None, json.load(open(sys.argv[2] + '/pass.json')), 'f' * 64, 0, 1, 'b1', 'leaf-T001')
spec = es.load_spec(sys.argv[3]); er.run_experiment(spec, sys.argv[3], E(), pathlib.Path(sys.argv[4]), reuse='no')
" "$SCRIPTS" "$M" "$T/spec.yaml" "$E"
cp "$T/weights.yaml" "$E/weights.yaml"
EXP report --spec "$E/experiment.yaml" --out "$E" --weights "$E/weights.yaml" > /dev/null
printf '{"noise_floor": {"available": false}}\n' > "$E/diagnostics.json"
for c in "$E"/cells/*.json; do
  b="$(basename "$c" .json)"; arm="${b%-*}"
  r="$E/project/$b/project/.factory/runs/r-$arm"; mkdir -p "$r/transcripts"
  printf 'endpoints: { claude: {} }\n' > "$E/project/$b/factory.yaml"
  printf '{"seq":1,"event":"output_refused","ygg.node.id":"leaf-t001-implement","ygg.note":"turn-limit"}\n' > "$r/ledger.jsonl"
  printf '{"type":"text","text":"x"}\n' > "$r/transcripts/leaf-t001-implement-1.jsonl"
done
cat > "$T/config.yaml" <<'YAML'
mode: unattended
roles:
  retrospective: { agent: claude-code, model: sonnet }
libraries:
  jormungandr: { dir: /somewhere/jormungandr }
  havamal: { dir: /somewhere/havamal }
YAML
# The fake ygg: `run` records its arguments and the files it was given, then writes the output the step would keep.
# FAKE_RC is its exit code; FAKE_NOOUT=1 writes no output.
cat > "$T/ygg" <<'EOF2'
#!/usr/bin/env bash
case "${1:-} ${2:-}" in "run --"* | "run approve" | "run reject" | "run resume" | "run retry") [ -z "${STDIN_LOG:-}" ] || { t=none; [ ! -t 0 ] || t=tty; echo "$2 $t" >>"$STDIN_LOG"; } ;; esac
[ "$1" = run ] || exit 9
echo "$*" >> "$FAKE_LOG.calls"
proj=""; graph=""; brief=""; cfg=""
while [ $# -gt 0 ]; do
  case "$1" in --project) proj="$2" ;; --graph) graph="$2" ;; --brief) brief="$2" ;; --config) cfg="$2" ;; esac; shift
done
name="${graph#retrolab/}"
# as the real one refuses: the project must be inside an instance tree, and a git repo
grep -q '^root: true' "$proj/umbrella.yaml" 2>/dev/null || { echo "ygg: $proj is not inside an instance tree: no umbrella.yaml with root: true above it"; exit 2; }
grep -q '^owner: ' "$proj/umbrella.yaml" && grep -q '^visibility: ' "$proj/umbrella.yaml" || { echo "ygg: $proj/umbrella.yaml: missing properties 'owner', 'visibility'"; exit 2; }
git -C "$proj" rev-parse --git-dir > /dev/null 2>&1 || { echo "ygg: $proj is not a git repository"; exit 2; }
cp "$brief" "$FAKE_LOG.brief-$name"; cp "$cfg" "$FAKE_LOG.config-$name"; ls "$proj" > "$FAKE_LOG.proj-$name"
lib="$(grep -A1 '^  retrolab:' "$cfg" | sed -n 's/^ *dir: //p')"; git -C "$lib" log --oneline > "$FAKE_LOG.lib-$name" 2>&1; cat "$lib/graphs/$name/graph.yaml" > "$FAKE_LOG.graph-$name"
if [ -z "${FAKE_NOOUT:-}" ]; then mkdir -p "$proj/.factory/runs/run-1/outputs"; echo "{\"went_well\": [], \"name\": \"$name\"}" > "$proj/.factory/runs/run-1/outputs/$name.json"; fi
echo "Run run-1 is done."; exit "${FAKE_RC:-0}"
EOF2
chmod +x "$T/ygg"
export FAKE_LOG="$T/log"

RETRO --experiment "$E" --config "$T/config.yaml" --out "$T/o1" --retro a > "$T/r1.txt" 2>&1; rc=$?
check "Retro A: one run of retrolab/retro-a, its output collected and its path printed, exit 0" bash -c "[ $rc -eq 0 ] && [ \$(wc -l < '$T/log.calls') -eq 1 ] && grep -q -- '--graph retrolab/retro-a ' '$T/log.calls' && grep -q '\"name\": \"retro-a\"' '$T/o1/a/retro-a.json' && grep -q '$T/o1/a/retro-a.json' '$T/r1.txt'"
check "the project is the blind copy: cells with ledgers and transcripts, the README" bash -c "grep -qx cells '$T/log.proj-retro-a' && grep -qx README.md '$T/log.proj-retro-a' && test -s '$T/o1/a/proj/cells/A-0/ledger.jsonl' && test -s '$T/o1/a/proj/cells/A-0/transcripts/leaf-t001-implement-1.jsonl'"
check "the brief is the report" bash -c "cmp '$T/log.brief-retro-a' '$T/o1/a/proj/report.md'"
check "the library is a git repo with a commit and a one-node graph of the step" bash -c "[ -s '$T/log.lib-retro-a' ] && ! grep -q fatal '$T/log.lib-retro-a' && grep -q 'step: jormungandr/experiment-retro-factory' '$T/log.graph-retro-a'"
check "the config is the operator's plus the library; the operator's file is untouched" bash -c "grep -q 'model: sonnet' '$T/log.config-retro-a' && grep -q 'retrolab' '$T/log.config-retro-a' && ! grep -q retrolab '$T/config.yaml'"

rm -f "$T"/log.*
RETRO --experiment "$E" --config "$T/config.yaml" --out "$T/o2" > "$T/r2.txt" 2>&1; rc=$?
check "both retros by default: A then B, and B's brief holds the report and the diagnostics" bash -c "[ $rc -eq 0 ] && [ \$(wc -l < '$T/log.calls') -eq 2 ] && head -1 '$T/log.calls' | grep -q retro-a && grep -q 'noise_floor' '$T/log.brief-retro-b' && grep -qF -- \"\$(head -3 '$T/o2/b/proj/report.md' | tail -1)\" '$T/log.brief-retro-b' && grep -q 'experiment-retro-method' '$T/log.graph-retro-b' && test -s '$T/o2/b/retro-b.json'"

rm -f "$T"/log.*
RETRO --experiment "$E" --config "$T/config.yaml" --out "$T/o3" --dry-run > "$T/r3.txt" 2>&1; rc=$?
check "--dry-run builds the folders, runs nothing and prints the commands" bash -c "[ $rc -eq 0 ] && [ ! -e '$T/log.calls' ] && test -d '$T/o3/a/proj' && grep -q 'run --graph retrolab/retro-a' '$T/r3.txt'"

RETRO --experiment "$E" --config "$T/config.yaml" --out "$T/o3" > "$T/r4.txt" 2>&1; rc=$?
check "an output folder that exists is refused: exit 2" bash -c "[ $rc -eq 2 ] && grep -q 'exists' '$T/r4.txt'"
printf 'roles: {}\nlibraries: {}\n' > "$T/bad.yaml"
RETRO --experiment "$E" --config "$T/bad.yaml" --out "$T/o5" > "$T/r5.txt" 2>&1; rc=$?
check "a config with no retrospective role or no jormungandr library is refused before anything is written" bash -c "[ $rc -eq 2 ] && grep -q 'retrospective' '$T/r5.txt' && [ ! -e '$T/o5' ]"

rm -f "$T"/log.*
FAKE_RC=1 RETRO --experiment "$E" --config "$T/config.yaml" --out "$T/o6" --retro a > "$T/r6.txt" 2>&1; rc=$?
check "a failed run is the exit code of ygg, and its output is not claimed" bash -c "[ $rc -eq 1 ] && ! grep -q 'retro-a.json' '$T/r6.txt' && grep -q 'exit 1' '$T/r6.txt'"
FAKE_NOOUT=1 RETRO --experiment "$E" --config "$T/config.yaml" --out "$T/o7" --retro a > "$T/r7.txt" 2>&1; rc=$?
check "a run that is done but kept no output is an error: exit 1" bash -c "[ $rc -eq 1 ] && grep -q 'no output' '$T/r7.txt'"
check "the config that holds the operator's endpoints is for the operator alone" [ "$(stat -c %a "$T/o7/config.yaml")" = 600 ]
git init -q "$T/repo"; { cat "$T/config.yaml"; echo 'endpoints: { claude: {} }'; } > "$T/repo/config.yaml"
RETRO --experiment "$E" --config "$T/repo/config.yaml" --out "$T/o8" > "$T/r8.txt" 2>&1; rc=$?
check "a config in a repository is refused, since the copy would hide where it stands" bash -c "[ $rc -eq 2 ] && grep -q 'repo/config.yaml' '$T/r8.txt' && [ ! -e '$T/o8' ]"
check "no run is started or answered with a terminal on standard input" stdin_none
[ -n "${SHARD:-}" ] || check "and the runs this test is about were made: --graph" stdin_none --graph
exit "$fail"
