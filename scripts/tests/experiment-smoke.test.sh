#!/usr/bin/env bash
# Tests for experiment-smoke.py.   scripts/tests/experiment-smoke.test.sh
# A fake ygg-models.sh (YGG_MODELS_SH) says what `load` and `status` do for each model-list entry, and a fake model
# server answers the one request. A fake ygg answers the dry run that says an arm's place. Nothing real is started.
# shellcheck disable=SC2329  # the case functions are called by check
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS="$(cd "$HERE/.." && pwd)"
FIX="$SCRIPTS/testdata/experiment/exp1-fast.yaml"
T="$(mktemp -d)"
trap 'kill "$SRV" 2>/dev/null; rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }

# The fake server: answers a chat request with 10 completion tokens, and writes its port to $T/port.
cat > "$T/server.py" <<'PY'
import json, sys
from http.server import BaseHTTPRequestHandler, HTTPServer
class H(BaseHTTPRequestHandler):
    def do_POST(self):
        self.rfile.read(int(self.headers.get("Content-Length", 0)))
        body = json.dumps({"choices": [{"message": {"content": "ok"}}], "usage": {"completion_tokens": 10}}).encode()
        self.send_response(200); self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)
    def log_message(self, *a): pass
s = HTTPServer(("127.0.0.1", 0), H)
open(sys.argv[1], "w").write(str(s.server_address[1]))
s.serve_forever()
PY
python3 -I "$T/server.py" "$T/port" & SRV=$!
for _ in $(seq 50); do [ -s "$T/port" ] && break; sleep 0.1; done
PORT="$(cat "$T/port")"

# The fake ygg-models.sh: `load ENTRY` does what $T/load.ENTRY says (a file of shell), `status` says the loaded entry.
cat > "$T/ygg-models.sh" <<EOF2
#!/usr/bin/env bash
while [ "\$1" = --models ] || [ "\$1" = --folder ]; do shift 2; done
case "\$1" in
  load) [ -f "$T/load.\$2" ] && . "$T/load.\$2"; echo "\$2" > "$T/loaded"; echo "loaded \$2" ;;
  status) echo "running on http://127.0.0.1:\${FAKE_PORT:-$PORT}, loaded: \$(cat "$T/loaded")" ;;
esac
EOF2
chmod +x "$T/ygg-models.sh"
printf 'models:\n  secret-looking: hf_TOKENTOKENTOKEN\n' > "$T/models.yaml"
mkdir -p "$T/frozen/project/.factory/runs/r1"
mkdir "$T/pack"; printf '{"graph": "loop", "graph_dir": "%s", "set": ["attempts=2"]}\n' "$T/pack" > "$T/frozen/project/.factory/runs/r1/run.json"
printf '{"graph": "lab/loop"}\n' > "$T/pack/process.json"
printf 'roles: { implementer: { agent: opencode, model: other } }\nendpoints: { home: { url: "http://127.0.0.1:1/v1", paid: false } }\n' > "$T/base.yaml"
# The fake ygg keeps its arguments and the two files it was given, and answers with $T/table, or refuses with $T/refusal.
cat > "$T/ygg" <<EOF2
#!/usr/bin/env bash
echo "\$*" > "$T/ygg.args"
while [ \$# -gt 0 ]; do case "\$1" in --config) cp "\$2" "$T/ygg.config"; stat -c %a "\$2" > "$T/ygg.mode" ;; --serve) cp "\$2" "$T/ygg.serve" ;; esac; shift; done
if [ -f "$T/refusal" ]; then cat "$T/refusal" >&2; exit 2; fi
cat "$T/table"
EOF2
chmod +x "$T/ygg"
printf '{"graph": "lab/loop", "steps": []}\n' > "$T/table"
smoke() { YGG_MODELS_SH="$T/ygg-models.sh" uv run --no-project --quiet --with PyYAML==6.0.4 python -I "$SCRIPTS/experiment-smoke.py" --spec "$FIX" --models "$T/models.yaml" --ygg "$T/ygg" --ygg-config "$T/base.yaml" --frozen "$T/frozen" "$@"; }

out="$(smoke --arm baseline 2>&1)"; rc=$?
check "a candidate that loads and answers prints PASS with the load time and the speed" bash -c "[ $rc -eq 0 ] && [[ '$out' == PASS\ baseline\ * ]] && [[ '$out' == *'tok/s'* ]]"
check "the models file is never printed" bash -c "! printf '%s' '$out' | grep -q TOKENTOKEN"
echo 'echo "CUDA error: out of memory" >&2; exit 1' > "$T/load.qwen4-ista-iq3-512k"
out="$(smoke --arm iq3-512k 2>&1)"; rc=$?
check "a load that runs out of memory is DOES NOT FIT, and fails the run without --allow-not-fit" bash -c "[ $rc -eq 1 ] && [[ '$out' == 'DOES NOT FIT iq3-512k: '* ]]"
out="$(smoke --arm iq3-512k --allow-not-fit 2>&1)"; rc=$?
check "with --allow-not-fit a DOES NOT FIT is exit 0" bash -c "[ $rc -eq 0 ] && [[ '$out' == 'DOES NOT FIT iq3-512k: '* ]]"
echo 'echo "error: invalid argument: --ple" >&2; exit 1' > "$T/load.qwen4-ista-iq3-100k"
out="$(smoke --arm iq3-100k 2>&1)"; rc=$?
check "a server that does not know --ple is a FAIL that says so" bash -c "[ $rc -eq 1 ] && [[ '$out' == 'FAIL iq3-100k: '*'--ple'* ]]"
echo 'echo boom >&2; exit 3' > "$T/load.qwen4-ista-iq3-256k"
out="$(smoke --arm iq3-256k 2>&1)"; rc=$?
check "any other failed load is a FAIL with the last line" bash -c "[ $rc -eq 1 ] && [[ '$out' == 'FAIL iq3-256k: '*boom* ]]"
rm -f "$T"/load.*
out="$(FAKE_PORT=1 smoke --arm baseline 2>&1)"; rc=$?
check "a server that does not answer is a FAIL" bash -c "[ $rc -eq 1 ] && [[ '$out' == 'FAIL baseline: '* ]]"
out="$(smoke 2>&1)"; rc=$?
every_arm() {
  [ "$(printf '%s\n' "$out" | grep -c '^PASS')" -eq 4 ] && [ "$(printf '%s\n' "$out" | head -1 | cut -d' ' -f1-2)" = "PASS baseline" ]
}
check "with no --arm every arm gets a line, in the spec's order" every_arm
smoke --arm iq3-512k > /dev/null 2>&1
asked() {
  grep -q -- '--dry-run' "$T/ygg.args" && grep -q -- '--graph lab/loop --set attempts=2' "$T/ygg.args" && grep -q -- "--project $T/frozen/project" "$T/ygg.args" &&
  grep -q 'model: qwen4-35b$' "$T/ygg.config" && grep -q 'http://127.0.0.1:1/v1' "$T/ygg.config" && grep -q 'implement: far' "$T/ygg.serve" && [ "$(cat "$T/ygg.mode")" = 600 ]
}
check "ygg is asked for the arm's places, with the graph of the frozen run, the arm's config and its run file" asked
sed -E '/^    serve: /d' "$FIX" > "$T/noserve.yaml"; cp "$T/base.yaml" "$T/base.kept"; echo 'serve: { default: [the-place-of-the-config] }' >> "$T/base.yaml"; rm -f "$T/ygg.serve"
YGG_MODELS_SH="$T/ygg-models.sh" uv run --no-project --quiet --with PyYAML==6.0.4 python -I "$SCRIPTS/experiment-smoke.py" --spec "$T/noserve.yaml" --models "$T/models.yaml" --ygg "$T/ygg" --ygg-config "$T/base.yaml" --frozen "$T/frozen" --arm baseline > /dev/null 2>&1
check "an arm with no serve is judged at the place that its cell gets, the config's, by a run file too" grep -q the-place-of-the-config "$T/ygg.serve"
mv "$T/base.kept" "$T/base.yaml"
rm -f "$T/loaded"
echo "ygg: factory.yaml: no endpoint far" > "$T/refusal"
out="$(smoke --arm iq3-512k 2>&1)"; rc=$?
check "a place that ygg refuses is a FAIL with its words, and nothing is loaded" bash -c "[ $rc -eq 1 ] && [[ '$out' == 'FAIL iq3-512k: '*'no endpoint far'* ]] && [ ! -e '$T/loaded' ]"
rm -f "$T/refusal"
printf '{"graph": "lab/loop", "steps": [], "refused": "this build cannot reach the endpoint far"}\n' > "$T/table"
out="$(smoke --arm iq3-512k 2>&1)"; rc=$?
check "so is one that the table says a run would refuse" bash -c "[ $rc -eq 1 ] && [[ '$out' == 'FAIL iq3-512k: '*'cannot reach the endpoint far'* ]]"
printf '{"graph": "lab/loop", "steps": []}\n' > "$T/table"
sed '/^    entry: /d' "$FIX" > "$T/noentry.yaml"
bare() { uv run --no-project --quiet --with PyYAML==6.0.4 python -I "$SCRIPTS/experiment-smoke.py" --ygg "$T/ygg" --ygg-config "$T/base.yaml" --frozen "$T/frozen" "$@"; }
out="$(bare --spec "$T/noentry.yaml" --arm baseline 2>&1)"; rc=$?
check "an arm with no entry needs no model list: its place is looked at, and nothing is loaded" bash -c "[ $rc -eq 0 ] && [[ '$out' == 'PASS baseline '*'nothing to load'* ]] && [ ! -e '$T/loaded' ]"
out="$(bare --spec "$FIX" 2>&1)"; rc=$?
check "an arm with an entry and no --models is refused before anything" bash -c "[ $rc -eq 2 ] && [[ '$out' == *'--models'* ]] && [ ! -e '$T/loaded' ]"
git init -q "$T/repo"; cp "$T/base.yaml" "$T/repo/base.yaml"; : > "$T/ygg.args"
out="$(uv run --no-project --quiet --with PyYAML==6.0.4 python -I "$SCRIPTS/experiment-smoke.py" --spec "$T/noentry.yaml" --ygg "$T/ygg" --ygg-config "$T/repo/base.yaml" --frozen "$T/frozen" 2>&1)"; rc=$?
check "a config that stands in a repository is refused, and ygg is not asked" bash -c "[ $rc -eq 2 ] && [[ '$out' == experiment-smoke:*repo/base.yaml* ]] && [ ! -s '$T/ygg.args' ]"
exit "$fail"
