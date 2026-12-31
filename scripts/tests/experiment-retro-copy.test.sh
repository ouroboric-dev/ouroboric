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
sed -E "s/^weights_sha256: .*/weights_sha256: \"$W\"/; s/serve: \{default: \[home, claude\]\}/serve: {default: [rackety, den]}/" "$FIX" > "$T/spec.yaml"
# The operator's config of every cell: two servers of their own and the names that those use for their models.
mark=0123456789abcdef0123456789abcdef
config() {
  cat <<'YAML'
roles: { implementer: { agent: opencode, model: "zorb-common" }, reviewer: { agent: claude-code, model: sonnetta } }
serve: { default: [rackety] }
endpoints:
  rackety: { url: "https://gpu7.lan.example:9911/v1", credential: { env: MADEUP_VARIABLE }, models: { zorb-common: { as: "maker-x/Zorblax-9b.gguf" } } }
  den: { url: "http://127.0.0.1:8099/v1", credential: { command: [pass, "keys/den-server"] }, models: { zorb-common: { as: 'say "hül"' } } }
YAML
}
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
  config > "$E/project/$b/factory.yaml"
  printf 'default: [den]\nsteps: { leaf-implement: farther-away }\n' > "$E/project/$b/serve.yaml"
  printf '{"steps":{"implement":{"agent":"opencode","model":"zorb-common","endpoint":"rackety","endpoint_model":"Own-Of-Step"}},"serve":{"by":"--serve","default":["earlier-one"]},"endpoints":{"rackety":{"api":"openai","address_mark":"%s","credential_mark":""}}}\n' "$mark" > "$r/run.json"
  printf '{"seq":1,"event":"node_started","ygg.node.id":"design"}\n{"seq":2,"event":"output_refused","ygg.node.id":"leaf-t001-implement","gen_ai.agent.name":"implementer","gen_ai.request.model":"local/qwen4-ista-iq3-100k","gen_ai.provider.name":"zzoperator-provider","ygg.note":"turn-limit at %s/work arm %s"}\n{"seq":4,"event":"session_ended","ygg.endpoint.name":"only-in-the-ledger","ygg.endpoint.model":"Ledger/Own-7b","ygg.endpoint.paid":true,"ygg.note":"only-in-the-ledger refused Ledger/Own-7b"}\n{"seq":3,"event":"gate_approved","ygg.gate.name":"part-done","ygg.person.login":"sam-the-approver"}\n' "$HOME" "$arm" > "$r/ledger.jsonl"
  printf '{"type":"text","text":"edit %s/project/x.go by zzoperator on local/qwen4-ista-iq3-256k, arm %s"}\n' "$E" "$arm" > "$r/transcripts/leaf-t001-implement-1.jsonl"
  printf '{"type":"text","text":"the design"}\n' > "$r/transcripts/design-1.jsonl"
  printf '{"type":"text","text":"setup task"}\n' > "$r/transcripts/leaf-t000-implement-1.jsonl"
  printf '{"type":"text","text":"a reviewer"}\n' > "$r/transcripts/leaf-t001-implement-quality-1.jsonl"
done
# a second try of one cell: the record names the run that counts
mkdir -p "$E/project/baseline-0.try2/project/.factory/runs/r-other"; printf '{"seq":1,"event":"other"}\n' > "$E/project/baseline-0.try2/project/.factory/runs/r-other/ledger.jsonl"
printf 'cell iq3-100k-0 started on local/qwen4-ista-iq3-100k by zzoperator\n' > "$E/run.log"
cp "$E/cells/baseline-0.json" "$T/kept.json2"
# Names where nobody expects one: a message, a path, the name of a run file, a mark, other letters, an escape, a program's file.
one="$E/project/baseline-0/project/.factory/runs/r-baseline"
planted=(
  "the server Rackety said no" "/srv/rackety/log.txt" "serve_rackety.yaml: steps" "prefer-den-first.yaml" "https://gpu7.lan.example:9911/v1/chat/completions"
  "dial tcp: lookup gpu7.lan.example" "127.0.0.1:8099 refused" "mark $mark of the address" "maker-x/Zorblax-9b.gguf" "maker-x%2FZorblax-9b.gguf" "cache/maker-x--Zorblax-9b.gguf"
  "ZORBLAX-9B" "zorb-common" "Own-Of-Step" "earlier-one" "farther-away" "sonnetta" "MADEUP_VARIABLE" "keys/den-server" "say \\\"hül\\\"" "say \\\"h\\u00fcl\\\"" "the garden stays"
)
for p in "${planted[@]}"; do
  printf '{"type":"text","text":"%s"}\n' "$p" >> "$one/transcripts/leaf-t001-implement-1.jsonl"
  printf '{"seq":9,"event":"output_refused","ygg.note":"%s"}\n' "$p" >> "$one/ledger.jsonl"
  printf '%s\n' "$p" >> "$E/run.log"
done
secrets='rackety|(^|[^a-z])den([^a-z]|$)|gpu7|9911|8099|0123456789abcdef|zorb|maker-x|own-of-step|earlier-one|farther-away|sonnetta|madeup|hül|h.u00fcl|only-in-the-ledger|own-7b'
O="$T/out"

COPY "$E" "$O" > "$T/c1.txt" 2>&1; rc=$?
check "the copy exits 0 and holds each cell's record, ledger and implementer transcripts" bash -c "[ $rc -eq 0 ] && ls '$O'/cells | grep -q . && n=\$(ls '$O'/cells/*.json | wc -l) && [ \$n -eq 4 ] && for d in '$O'/cells/*/; do test -s \$d/ledger.jsonl && test -s \$d/transcripts/leaf-t001-implement-1.jsonl && test ! -e \$d/transcripts/design-1.jsonl || exit 1; done"
check "only the implementer of the cell's own task: not the setup's tasks, not the reviewers" bash -c "[ \$(ls '$O'/cells/A-0/transcripts | wc -l) -eq 1 ] && ls '$O'/cells/A-0/transcripts | grep -qx 'leaf-t001-implement-1.jsonl'"
check "the ledger is the one the record's run names, not a later try's" bash -c "grep -q output_refused '$O'/cells/baseline-0/ledger.jsonl && ! grep -q '\"event\":\"other\"' '$O'/cells/baseline-0/ledger.jsonl"
check "arms have blind labels: baseline stays, the others are A, B, C in the spec's order" bash -c "ls '$O'/cells | grep -qx 'A-0.json' && ls '$O'/cells | grep -qx 'B-0.json' && ls '$O'/cells | grep -qx 'C-0.json' && ls '$O'/cells | grep -qx 'baseline-0.json' && ! ls '$O'/cells | grep -q iq3-"
check "no file names the operator, a model, an entry, an arm or the home folder" bash -c "test -s '$O/report.md' && ! grep -rIiE 'zzoperator|iq3-|qwen|$HOME' '$O'"
check "each planted name is in the experiment, so that the search can find one" bash -c "for f in '$one/ledger.jsonl' '$one/transcripts/leaf-t001-implement-1.jsonl' '$E/run.log'; do [ \$(grep -ciE '$secrets' \$f) -ge 21 ] || exit 1; done; grep -q rackety '$E/experiment.yaml'"
no_endpoint() { [ -s "$O/cells/baseline-0/ledger.jsonl" ] && ! grep -rniE "$secrets" "$O"; }
check "no file holds a name of an endpoint, its address or mark, or its own name of a model, wherever one was planted" no_endpoint
check "the ledger drops the fields of the place, paid too, and what is left is still JSON and readable" bash -c "! grep -rq 'ygg.endpoint' '$O' && python3 -Ic 'import json,sys; [json.loads(l) for f in sys.argv[1:] for l in open(f)]' '$O'/cells/*/ledger.jsonl '$O'/cells/*/transcripts/*.jsonl && grep -q 'the garden stays' '$O/run.log' && grep -q 'the server endpoint said no' '$O/run.log'"
check "the ledger drops the model and provider fields and keeps the cause" bash -c "grep -q 'turn-limit' '$O'/cells/A-0/ledger.jsonl && ! grep -q 'gen_ai.request.model' '$O'/cells/A-0/ledger.jsonl"
check "the ledger drops the login name of the person who approved, whoever makes the copy, and keeps the approval" bash -c "grep -q 'part-done' '$O'/cells/A-0/ledger.jsonl && ! grep -rqE 'sam-the-approver|ygg.person.login' '$O'"
check "a README says what the folder holds" bash -c "grep -qi 'ledger' '$O/README.md' && grep -qi 'transcripts' '$O/README.md' && grep -q 'report.md' '$O/README.md'"
check "report.md and the cell records are there, relabelled" bash -c "test -s '$O/report.md' && grep -q '\"arm\": \"A\"' '$O/cells/A-0.json'"
check "Retro B's inputs are there: the weights as they are, the spec with blind arms and no entry, the log scrubbed" bash -c "cmp '$E/weights.yaml' '$O/weights.yaml' && grep -q '^  A:' '$O/experiment.yaml' && ! grep -qE 'iq3-|qwen' '$O/experiment.yaml' && grep -q 'weights_sha256' '$O/experiment.yaml' && grep -q 'cell A-0 started' '$O/run.log' && ! grep -q zzoperator '$O/run.log'"
check "the README names the spec, the weights and the log" bash -c "grep -q 'experiment.yaml' '$O/README.md' && grep -q 'weights.yaml' '$O/README.md' && grep -q 'run.log' '$O/README.md'"
COPY "$E" "$O" > "$T/c2.txt" 2>&1; rc=$?
check "an existing output folder is refused and left as it is" bash -c "[ $rc -eq 2 ] && grep -q 'exists' '$T/c2.txt'"
mv "$E/project/baseline-0" "$T/kept"; cp "$E/cells/baseline-0.json" "$T/kept.json"
python3 -Ic 'import json,sys; r=json.load(open(sys.argv[1])); r["harness_causes"]=[{"seq": 1, "node": "n", "result": "refused", "note": "the-other-server said no"}]; json.dump(r, open(sys.argv[1],"w"))' "$E/cells/baseline-0.json"
COPY "$E" "$T/o5" > "$T/c5.txt" 2>&1; rc=$?
check "a reused cell, whose folder is elsewhere, keeps its causes without their notes" bash -c "[ $rc -eq 0 ] && grep -q '\"node\": \"n\"' '$T/o5/cells/baseline-0.json' && ! grep -rq 'the-other-server' '$T/o5'"
mv "$T/kept" "$E/project/baseline-0"; mv "$T/kept.json" "$E/cells/baseline-0.json"
mv "$E/project/baseline-0/factory.yaml" "$T/kept.yaml"
COPY "$E" "$T/o4" > "$T/c4.txt" 2>&1; rc=$?
check "a cell with no config, whose names nobody can tell, is refused: exit 1, nothing written" bash -c "[ $rc -eq 1 ] && [ ! -e '$T/o4' ] && grep -q 'baseline-0.*factory.yaml' '$T/c4.txt'"
mv "$T/kept.yaml" "$E/project/baseline-0/factory.yaml"
# A try that counted for nothing, and a cell whose model did not load after it: no run id, and the server's words as its reason.
other="$E/project/baseline-0.try3"; mkdir -p "$other/project/.factory/runs/r-x"
printf 'endpoints:\n  trytower: { url: "https://bigbox-nine.lan.example/v1", models: { m: { as: "~maker-y/zed-pro-latest" }, n: { as: "tagged:8b-it" }, o: { as: "/srv/w/Longname-7B-Q4_K_M-00001-of-00002.gguf" } } }\n' > "$other/factory.yaml"
printf 'trytower refused; lookup bigbox-nine; maker-y/zed-pro-latest; tagged-8b-it; tagged_8b-it; TAGGED:8b-it; Longname-7B-Q4_K_M; longname-7b-q4_k_m-00002-of-00002.gguf\n' >> "$E/run.log"
said="failed to load $HOME/w/Hidden-Model-9B-Q4.gguf at gpu-tower:9912"
python3 -Ic 'import json,sys
p, why = sys.argv[1:]
r = json.load(open(p)); r.pop("run_id"); r.update({"class": "invalid", "reason": why}); json.dump(r, open(p, "w"))' "$E/cells/baseline-0.json" "$said"
cp "$E/report.md" "$T/kept.md"; printf '| baseline | 0 | invalid | %s |\n' "$said" >> "$E/report.md"
COPY "$E" "$T/o6" > "$T/c6.txt" 2>&1; rc=$?
check "a cell whose model did not load does not stop the copy" bash -c "[ $rc -eq 0 ] && [ -s '$T/o6/cells/baseline-0.json' ] && [ ! -e '$T/o6/cells/baseline-0' ]"
check "the server's words go, from its record and from the report" bash -c "! grep -rqiE 'hidden-model|gpu-tower|9912' '$T/o6' && grep -q '\"reason\": \"the model did not load\"' '$T/o6/cells/baseline-0.json' && grep -q 'invalid | the model did not load |' '$T/o6/report.md'"
check "the names of a try that no record names go too, with the first label of a host, a ~ and a : in other forms" bash -c "grep -qi 'tagged:8b' '$E/run.log' && [ -s '$T/o6/run.log' ] && ! grep -rqiE 'trytower|bigbox|maker-y|zed-pro|tagged' '$T/o6'"
check "the name of a file in parts goes without its number too, and with that of another part" bash -c "grep -q 'Longname-7B-Q4_K_M;' '$E/run.log' && [ -s '$T/o6/run.log' ] && ! grep -rqi 'longname' '$T/o6'"
mv "$T/kept.json2" "$E/cells/baseline-0.json"; mv "$T/kept.md" "$E/report.md"
# An endpoint whose name is a word of the ledger, and one with the letter of a label.
sed -i 's/^  den: /  node: { url: "http:\/\/127.0.0.1:8098\/v1" }\n  a: { url: "http:\/\/127.0.0.1:8097\/v1" }\n  den: /' "$E/project/iq3-100k-0/factory.yaml"
printf '{"node":"design","type":"tool","input":{"rackety":{"x":1},"den":{"x":2}},"text":"at node"}\n' >> "$one/transcripts/leaf-t001-implement-1.jsonl"
COPY "$E" "$T/o7" > "$T/c7.txt" 2>&1; rc=$?
keys() {
  [ "$rc" -eq 0 ] && grep -q '"ygg.node.id":"leaf-t001-implement"' "$T/o7/cells/A-0/ledger.jsonl" && grep -q '"arm": "A"' "$T/o7/cells/A-0.json" &&
    grep -q -F '{"node":"design","type":"tool","input":{"endpoint":{"x":1},"endpoint+":{"x":2}},"text":"at endpoint"}' "$T/o7/cells/baseline-0/transcripts/leaf-t001-implement-1.jsonl"
}
check "the outer keys of JSON and the labels stay with an endpoint named node or a; a name that is a deeper key goes" keys
# Ledgers that Odin wrote, before and after the endpoints: their names stand in no other file of the cell.
real="$SCRIPTS/testdata/experiment/ledgers"; cp "$one/ledger.jsonl" "$T/kept.ledger"
for when in before-endpoints endpoints; do
  lines=$(($(wc -l < "$real/$when/ledger.jsonl") + 1))  # and the one that is added here
  cp "$real/$when/ledger.jsonl" "$one/ledger.jsonl"
  said="rack said no to maker/q-7b.gguf"; [ "$when" = endpoints ] || said="no answer of openrouter/maker/q"
  printf '{"seq":99,"event":"output_refused","ygg.note":"%s"}\n' "$said" >> "$one/ledger.jsonl"
  COPY "$E" "$T/real-$when" > "$T/c8.txt" 2>&1; rc=$?
  got="$T/real-$when/cells/baseline-0/ledger.jsonl"
  check "$when: a real ledger keeps its lines and loses the model, the endpoint and whether it was paid" bash -c "[ $rc -eq 0 ] && [ \$(wc -l < '$got') -eq $lines ] && grep -q '\"event\":\"output_repaired\"' '$got' && ! grep -qE 'maker|q-7b|ygg.endpoint|gen_ai.request.model' '$got'"
done
check "endpoints: a small request keeps its line and how it ended, and not the effort, by which an arm could be told" bash -c "grep -q '\"ygg.effort\":\"high\"' '$real/endpoints/ledger.jsonl' && grep 'small_request' '$got' | grep -q '\"ygg.result\":\"passed\"' && ! grep -q 'ygg.effort' '$got'"
check "endpoints: the name of an endpoint that only the real ledger has goes from a note too" bash -c "grep -q 'endpoint said no to model' '$T/real-endpoints/cells/baseline-0/ledger.jsonl'"
mv "$T/kept.ledger" "$one/ledger.jsonl"
COPY "$T/nowhere" "$T/o2" > "$T/c3.txt" 2>&1; rc=$?
check "a folder that is no experiment is refused: exit 2, nothing written" bash -c "[ $rc -eq 2 ] && [ ! -e '$T/o2' ] && grep -q 'not an experiment folder' '$T/c3.txt'"
exit "$fail"
