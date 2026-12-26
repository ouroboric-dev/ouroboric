#!/usr/bin/env bash
# Tests for experiment-retro-copy.py: the blind copy of an experiment that Retro A reads (B-481).
#   scripts/tests/experiment-retro-copy.test.sh
# shellcheck disable=SC2329,SC2016  # the case functions are called by check; the python texts hold literal quotes
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS="$(cd "$HERE/.." && pwd)"
FIX="$SCRIPTS/testdata/experiment/exp1-fast.yaml"
M="$SCRIPTS/testdata/experiment/metrics"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }
PY() { uv run --no-project --quiet --with PyYAML==6.0.4 python -I "$@"; }
COPY() { CHECK_REPOS_OPERATOR="zzoperator" PY "$SCRIPTS/experiment-retro-copy.py" "$@"; }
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
# Each cell's own project folder, as experiment_engine makes it: <out>/project/<arm>-<n>/project/.factory/runs/<run id>/
for c in "$E"/cells/*.json; do
  b="$(basename "$c" .json)"; arm="${b%-*}"
  r="$E/project/$b/project/.factory/runs/r-$arm"; mkdir -p "$r/transcripts"
  printf '{"seq":1,"event":"node_started","ygg.node.id":"design"}\n{"seq":2,"event":"output_refused","ygg.node.id":"leaf-t001-implement","gen_ai.agent.name":"implementer","gen_ai.request.model":"local/qwen4-ista-iq3-100k","gen_ai.provider.name":"zzoperator-provider","ygg.note":"turn-limit at %s/work arm %s"}\n{"seq":3,"event":"gate_approved","ygg.gate.name":"part-done","ygg.person.login":"sam-the-approver"}\n' "$HOME" "$arm" > "$r/ledger.jsonl"
  printf '{"type":"text","text":"edit %s/project/x.go by zzoperator on local/qwen4-ista-iq3-256k, arm %s"}\n' "$E" "$arm" > "$r/transcripts/leaf-t001-implement-1.jsonl"
  printf '{"type":"text","text":"the design"}\n' > "$r/transcripts/design-1.jsonl"
  printf '{"type":"text","text":"setup task"}\n' > "$r/transcripts/leaf-t000-implement-1.jsonl"
  printf '{"type":"text","text":"a reviewer"}\n' > "$r/transcripts/leaf-t001-implement-quality-1.jsonl"
done
# a second try of one cell: the record names the run that counts
mkdir -p "$E/project/baseline-0.try2/project/.factory/runs/r-other"; printf '{"seq":1,"event":"other"}\n' > "$E/project/baseline-0.try2/project/.factory/runs/r-other/ledger.jsonl"
printf 'cell iq3-100k-0 started on local/qwen4-ista-iq3-100k by zzoperator\n' > "$E/run.log"
O="$T/out"

COPY "$E" "$O" > "$T/c1.txt" 2>&1; rc=$?
check "the copy exits 0 and holds each cell's record, ledger and implementer transcripts" bash -c "[ $rc -eq 0 ] && ls '$O'/cells | grep -q . && n=\$(ls '$O'/cells/*.json | wc -l) && [ \$n -eq 4 ] && for d in '$O'/cells/*/; do test -s \$d/ledger.jsonl && test -s \$d/transcripts/leaf-t001-implement-1.jsonl && test ! -e \$d/transcripts/design-1.jsonl || exit 1; done"
check "only the implementer of the cell's own task: not the setup's tasks, not the reviewers" bash -c "[ \$(ls '$O'/cells/A-0/transcripts | wc -l) -eq 1 ] && ls '$O'/cells/A-0/transcripts | grep -qx 'leaf-t001-implement-1.jsonl'"
check "the ledger is the one the record's run names, not a later try's" bash -c "grep -q output_refused '$O'/cells/baseline-0/ledger.jsonl && ! grep -q '\"event\":\"other\"' '$O'/cells/baseline-0/ledger.jsonl"
check "arms have blind labels: baseline stays, the others are A, B, C in the spec's order" bash -c "ls '$O'/cells | grep -qx 'A-0.json' && ls '$O'/cells | grep -qx 'B-0.json' && ls '$O'/cells | grep -qx 'C-0.json' && ls '$O'/cells | grep -qx 'baseline-0.json' && ! ls '$O'/cells | grep -q iq3-"
check "no file names the operator, a model, an entry, an arm or the home folder" bash -c "test -s '$O/report.md' && ! grep -rIiE 'zzoperator|iq3-|qwen|$HOME' '$O'"
check "the ledger drops the model and provider fields and keeps the cause" bash -c "grep -q 'turn-limit' '$O'/cells/A-0/ledger.jsonl && ! grep -q 'gen_ai.request.model' '$O'/cells/A-0/ledger.jsonl"
check "the ledger drops the login name of the person who approved, whoever makes the copy, and keeps the approval" bash -c "grep -q 'part-done' '$O'/cells/A-0/ledger.jsonl && ! grep -rqE 'sam-the-approver|ygg.person.login' '$O'"
check "a README says what the folder holds" bash -c "grep -qi 'ledger' '$O/README.md' && grep -qi 'transcripts' '$O/README.md' && grep -q 'report.md' '$O/README.md'"
check "report.md and the cell records are there, relabelled" bash -c "test -s '$O/report.md' && grep -q '\"arm\": \"A\"' '$O/cells/A-0.json'"
check "Retro B's inputs are there: the weights as they are, the spec with blind arms and no entry, the log scrubbed" bash -c "cmp '$E/weights.yaml' '$O/weights.yaml' && grep -q '^  A:' '$O/experiment.yaml' && ! grep -qE 'iq3-|qwen' '$O/experiment.yaml' && grep -q 'weights_sha256' '$O/experiment.yaml' && grep -q 'cell A-0 started' '$O/run.log' && ! grep -q zzoperator '$O/run.log'"
check "the README names the spec, the weights and the log" bash -c "grep -q 'experiment.yaml' '$O/README.md' && grep -q 'weights.yaml' '$O/README.md' && grep -q 'run.log' '$O/README.md'"
COPY "$E" "$O" > "$T/c2.txt" 2>&1; rc=$?
check "an existing output folder is refused and left as it is" bash -c "[ $rc -eq 2 ] && grep -q 'exists' '$T/c2.txt'"
COPY "$T/nowhere" "$T/o2" > "$T/c3.txt" 2>&1; rc=$?
check "a folder that is no experiment is refused: exit 2, nothing written" bash -c "[ $rc -eq 2 ] && [ ! -e '$T/o2' ] && grep -q 'not an experiment folder' '$T/c3.txt'"
exit "$fail"
