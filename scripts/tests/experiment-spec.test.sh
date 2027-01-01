#!/usr/bin/env bash
# Tests for experiment_spec.py.   scripts/tests/experiment-spec.test.sh
# Each case calls the module through python -I -c (-I implies -P, so the scripts folder is put on sys.path by hand),
# run by uv with PyYAML 6.0.4, as check-repos.sh does.
# shellcheck disable=SC2329,SC2016  # the case functions are called by check; the python texts hold literal quotes
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS="$(cd "$HERE/.." && pwd)"
FIX="$SCRIPTS/testdata/experiment/exp1-fast.yaml"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }
# py <code> [args]: run python with the module importable as es.
py() {
  local code="$1"; shift
  uv run --no-project --quiet --with PyYAML==6.0.4 python -I -c "import sys; sys.path.insert(0, sys.argv.pop(1)); import experiment_spec as es
$code" "$SCRIPTS" "$@"
}
# refuses <name> <sed-expression> <expected words>: the fixture, changed, is refused with a reason that has the words.
refuses() {
  sed -E "$2" "$FIX" > "$T/$1.yaml"
  local out; out="$(py 'try:
    es.load_spec(sys.argv[1]); print("LOADED")
except es.SpecError as e:
    print(e)' "$T/$1.yaml")"
  [[ "$out" == *"$3"* ]] || { echo "  got: $out"; return 1; }
}

check "the fixture loads, in fast mode every arm has one repeat" py '
s = es.load_spec(sys.argv[1])
assert s.mode == "fast" and s.baseline == "baseline" and s.seed == 20261217, s
assert [a.name for a in s.arms] == ["baseline", "iq3-100k", "iq3-256k", "iq3-512k"]
assert s.repeats == {a.name: 1 for a in s.arms}, s.repeats' "$FIX"
check "in full mode the baseline has 6 repeats and the others 3" bash -c "
  sed -E 's/^mode: fast/mode: full/' '$FIX' > '$T/full.yaml'
  $(declare -f py); SCRIPTS='$SCRIPTS'; py '
s = es.load_spec(sys.argv[1])
assert s.repeats == {\"baseline\": 6, \"iq3-100k\": 3, \"iq3-256k\": 3, \"iq3-512k\": 3}, s.repeats' '$T/full.yaml'"
check "a baseline that is not an arm is refused" refuses nobase 's/^baseline: baseline/baseline: nope/' "baseline"
check "a mode that is neither fast nor full is refused" refuses badmode 's/^mode: fast/mode: slow/' "mode"
check "a full-mode baseline with fewer than 6 repeats is refused" refuses fewbase 's/^mode: fast/mode: full/; s/baseline: 6/baseline: 5/' "baseline"
check "a full-mode arm with fewer than 3 repeats is refused" refuses fewarm 's/^mode: fast/mode: full/; s/default: 3/default: 2/' "repeats"
check "a seed that is not an integer is refused" refuses badseed 's/^seed: .*/seed: abc/' "seed"
check "a missing weights hash is refused" refuses noweights '/^weights_sha256/d' "weights_sha256"
check "two arms with equal layers are refused" refuses same 's/context: 262144/context: 102400/' "iq3-100k"
check "an arm carries the model-list entry that serves it, and the entry is not a layer" py '
s = es.load_spec(sys.argv[1]); a = {x.name: x for x in s.arms}
assert a["baseline"].entry == "qwen4-35b-a3b" and a["iq3-256k"].entry == "qwen4-ista-iq3-256k", a
assert "entry" not in a["baseline"].layers and "entry" not in es.layer_hashes(a["baseline"])' "$FIX"
check "an arm carries the name of its model and its run file, which are no layers either" py '
s = es.load_spec(sys.argv[1]); a = {x.name: x for x in s.arms}
assert a["iq3-512k"].model == "qwen4-35b" and a["iq3-512k"].serve == {"default": ["home", "claude"], "steps": {"implement": "far"}}, a["iq3-512k"]
assert a["baseline"].model == "" and a["baseline"].serve == {"default": ["home", "claude"]}, a["baseline"]
assert set(a["iq3-512k"].layers) == set(es.LAYERS)' "$FIX"
check "a run file that is a name and no mapping is refused" refuses badserve 's/^    serve: .*/    serve: home/' "arm baseline: serve"
check "a run file with another key is refused" refuses badkey 's/^    serve: .*/    serve: {defaults: [home]}/' "arm baseline: serve"
# iq3-100k has the engine layer of the baseline and other weights.
place='/^  iq3-100k:/,/^    weights/ s/serve: .*/serve: {default: [far]}/'
check "an arm at another place with the baseline's engine layer is refused, and told what to write" refuses place "$place" "arms baseline and iq3-100k differ in serve"
check "in words that say where" refuses place2 "$place" "place: other-server"
check "so is one that differs in the place alone" refuses alone "$place; s/bbbb, quant: IQ3_XXS, source: ista/aaaa, quant: UD-IQ4_XS, source: unsloth/" "arms baseline and iq3-100k differ in serve"
models='/^  baseline:/,/^    weights/ s/^    entry: .*/    model: a-model/; /^  iq3-100k:/,/^    weights/ s/^    entry: .*/    model: qwen4-35b/'
check "so is another model with the baseline's weights layer, and told what to write there" refuses model "$models; s/bbbb, quant: IQ3_XXS, source: ista/aaaa, quant: UD-IQ4_XS, source: unsloth/" "arms baseline and iq3-100k differ in model, and not in the layer weights"
sed -E "$models" "$FIX" > "$T/two.yaml"
check "two models with their own weights on one server load, and differ in the weights alone: not confounded" py '
import experiment_diag as ed
s = es.load_spec(sys.argv[1]); a = {x.name: x for x in s.arms}; one, two = a["baseline"], a["iq3-100k"]
assert one.model and two.model and one.model != two.model and one.serve == two.serve, (one, two)
assert ed.diagnostics(s, [], {})["confounding"]["iq3-100k"] == {"layers": ["weights"], "confounded": False}' "$T/two.yaml"
sed -E "$place; /^  iq3-100k:/,/reasoning/ s/engine: \{/engine: {place: other-server, /" "$FIX" > "$T/said.yaml"
check "with the place in its engine layer it loads, and two layers differ: confounded" py '
s = es.load_spec(sys.argv[1]); a = {x.name: x for x in s.arms}
assert es.differing_layers(a["iq3-100k"], a["baseline"]) == ["engine", "weights"]' "$T/said.yaml"
check "differing_layers of iq3-100k is weights; of iq3-256k it is engine and weights" py '
s = es.load_spec(sys.argv[1]); a = {x.name: x for x in s.arms}
assert es.differing_layers(a["iq3-100k"], a["baseline"]) == ["weights"]
assert es.differing_layers(a["iq3-256k"], a["baseline"]) == ["engine", "weights"]' "$FIX"
check "layer hashes ignore key order and change with a value" py '
a = es.Arm("x", {"weights": {"a": 1, "b": 2}}); b = es.Arm("x", {"weights": {"b": 2, "a": 1}}); c = es.Arm("x", {"weights": {"a": 1, "b": 3}})
assert es.layer_hashes(a) == es.layer_hashes(b) and es.layer_hashes(a) != es.layer_hashes(c)'
check "the comparability key changes with the build and with a layer, not with the arm's name" py '
s = es.load_spec(sys.argv[1]); a = s.arms[0]; env = {"ygg_build": "b1", "lab_sha256": "l", "reviewer": "r"}
k = es.comparability_key(s, a, env)
assert k == es.comparability_key(s, es.Arm("renamed", a.layers, serve=a.serve), env)
assert k != es.comparability_key(s, a, {**env, "ygg_build": "b2"})
assert k != es.comparability_key(s, s.arms[1], env)' "$FIX"
check "the comparability key changes with the place and the model of an arm; an arm that names neither keeps the key it had" py '
s = es.load_spec(sys.argv[1]); l = s.arms[0].layers; env = {"ygg_build": "b1", "lab_sha256": "l", "reviewer": "r"}
key = lambda **kw: es.comparability_key(s, es.Arm("x", l, **kw), env)
assert key() == "2ed5c0219c22d40c49cecd796f3a2d69696e9e14eb6084aebd719879be0c255a", key()
assert len({key(), key(model="m"), key(serve={"default": ["home"]}), key(serve={"default": ["far"]})}) == 4
env["serve"] = {"default": ["home"]}
assert key() == key(serve={"default": ["home"]}) != key(serve={"default": ["far"]}), "an arm with no serve runs where the config says"' "$FIX"
exit "$fail"
