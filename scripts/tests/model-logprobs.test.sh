#!/usr/bin/env bash
# Tests for model-logprobs.py.   scripts/tests/model-logprobs.test.sh
# A fake llama-server (fake-logprobs-server.py) answers with canned logprobs, and a fake ygg-models.sh (YGG_MODELS_SH)
# answers status and load; no model, no GPU, no real server is touched.
# shellcheck disable=SC2329,SC2016 # check calls has and py by name; its eval strings expand late on purpose
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$HERE/../model-logprobs.py"
PROMPTS="$HERE/../testdata/logprob-prompts.json"
T="$(mktemp -d)"
trap 'kill $(jobs -p) 2>/dev/null; rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/out"; fi; }
run() { "$@" >"$T/out" 2>&1; rc=$?; }
has() { grep -q -F -- "$1" "$T/out"; }
py() { python3 -I "$S" "$@"; }

for v in a b; do
  python3 -I "$HERE/fake-logprobs-server.py" $v "$T/port-$v" & 
done
for _ in $(seq 100); do [ -s "$T/port-a" ] && [ -s "$T/port-b" ] && break; sleep 0.1; done
UA="http://127.0.0.1:$(cat "$T/port-a")"; UB="http://127.0.0.1:$(cat "$T/port-b")"

# The prompt file: 20 prompts with unique ids, no home path.
check "the prompt file holds 20 prompts with unique ids" python3 -I -c '
import json,sys
p=json.load(open(sys.argv[1]))["prompts"]
assert len(p)==20 and len({x["id"] for x in p})==20 and all(x["text"] for x in p)' "$PROMPTS"
check "the prompt file names no home path" eval '! grep -q "/home/" "$PROMPTS"'

# A fake ygg-models.sh: status prints the server of the case; load logs its call.
cat >"$T/ygg-models.sh" <<EOS
#!/usr/bin/env bash
echo "\$*" >>"$T/models.calls"
case "\$3" in
  status) echo "running on $UA, loaded: \${FAKE_LOADED:-m-a}";;
  load) echo loaded;;
esac
EOS
chmod +x "$T/ygg-models.sh"
export YGG_MODELS_SH="$T/ygg-models.sh"
: >"$T/list.yaml"

run py capture --models "$T/list.yaml" --model m-a --prompts "$PROMPTS" --out "$T/a.json"
check "capture through the status URL: exit 0" [ "$rc" = 0 ]
check "  it did not call load" eval '! grep -q " load" "$T/models.calls"'
check "  the capture holds 20 results of 32 tokens, top-5 each, the hash and the server fields" python3 -I -c '
import json,sys,hashlib
d=json.load(open(sys.argv[1]))
assert d["model_entry"]=="m-a" and d["prompts_sha256"]==hashlib.sha256(open(sys.argv[2],"rb").read()).hexdigest()
assert len(d["results"])==20 and all(len(r["tokens"])==32 and len(r["first_top"])==5 for r in d["results"])
assert d["server"]["system_fingerprint"]=="b-a" and d["server"]["model"]=="fake.gguf" and d["server"]["build_info"]=="fake-a"' "$T/a.json" "$PROMPTS"
check "  the request: the model name, temperature 0, a seed, logprobs, top_logprobs 5, thinking off" python3 -I -c '
import json,sys
r=json.loads(open(sys.argv[1]).readline())
assert r["model"]=="m-a" and r["temperature"]==0 and "seed" in r and r["logprobs"] is True and r["top_logprobs"]==5 and r["max_tokens"]==32
assert r["chat_template_kwargs"]=={"enable_thinking":False}' "$T/port-a.requests"

run py capture --models "$T/list.yaml" --model other --prompts "$PROMPTS" --out "$T/x.json"
check "the server has another model loaded: refused, exit 1, no file" eval '[ "$rc" = 1 ] && [ ! -e "$T/x.json" ]'
check "  the message says --load" has "--load"

run py capture --models "$T/list.yaml" --model other --prompts "$PROMPTS" --out "$T/x.json" --url "$UA" --max-tokens 4 --load
check "--load calls ygg-models.sh load NAME" grep -q -- "--models $T/list.yaml load other" "$T/models.calls"
check "  --max-tokens 4 gives 4 tokens" python3 -I -c 'import json,sys; assert all(len(r["tokens"])==4 for r in json.load(open(sys.argv[1]))["results"])' "$T/x.json"

run py capture --models "$T/list.yaml" --model m-b --prompts "$PROMPTS" --out "$T/b.json" --url "$UB"
check "capture B with --url (no status needed): exit 0" [ "$rc" = 0 ]

run py compare --a "$T/a.json" --b "$T/a.json"
check "a capture against itself: exit 0, 20/20 first tokens, 20/20 identical, KL 0" eval 'has "first-token agreement : 20/20" && has "identical outputs     : 20/20" && has "0.0000 nats"'

run py compare --a "$T/a.json" --b "$T/b.json"
check "A against B: exit 0" [ "$rc" = 0 ]
# The fake B flips the first token for the prompts that contain "Go" (go-func, go-bug, plus any other with "Go").
NGO="$(python3 -I -c 'import json,sys; print(sum("Go" in p["text"] for p in json.load(open(sys.argv[1]))["prompts"]))' "$PROMPTS")"
check "  first-token agreement is 20 minus the flipped prompts" has "first-token agreement : $((20 - NGO))/20"
check "  it says the KL is an approximation, not the full-vocabulary KLD" eval 'has "cheap approximation" && has "kl-divergence-base"'
check "  a per-prompt table row for go-func says no" has "| go-func | 'The' | 'A' | no | no |"
run py compare --a "$T/a.json" --b "$T/b.json" --json
check "--json: valid, with the counts and a positive KL" python3 -I -c '
import json,sys
d=json.load(open(sys.argv[1])); assert d["prompts"]==20 and d["mean_first_token_kl_top5"]>0 and d["mean_abs_dlogprob_chosen"]>0
assert d["first_token_agree"]<20' "$T/out"

# KL value: A first top-5 vs B's for a "Python" prompt only (no "Go" in it): check by hand in python.
check "the KL of a Python prompt is the renormalised KL of the two canned top-5 lists" python3 -I -c '
import json,math,sys
d=json.load(open(sys.argv[1]))
r=[x for x in d["rows"] if x["id"]=="py-func"][0]
a=[.5,.3,.1,.05,.03]; b=[.4,.35,.1,.05,.03]
sa,sb=sum(a),sum(b); kl=sum(x/sa*math.log((x/sa)/(y/sb)) for x,y in zip(a,b))
assert abs(r["kl"]-kl)<1e-9, (r["kl"],kl)' "$T/out"

# Refusals.
python3 -I - "$T/a.json" "$T/c.json" <<'EOP'
import json,sys
d=json.load(open(sys.argv[1])); d["prompts_sha256"]="0"*64; json.dump(d,open(sys.argv[2],"w"))
EOP
run py compare --a "$T/a.json" --b "$T/c.json"
check "captures with different prompt hashes: refused, exit 2" eval '[ "$rc" = 2 ] && has "different prompt"'
run py compare --a "$T/a.json" --b "$T/missing.json"
check "a missing capture: exit 2" [ "$rc" = 2 ]
run py capture --models "$T/list.yaml" --model m-a --prompts "$PROMPTS" --out "$T/y.json" --url "http://127.0.0.1:1"
check "a server that does not answer: exit 1, no file" eval '[ "$rc" = 1 ] && [ ! -e "$T/y.json" ]'

exit $fail
