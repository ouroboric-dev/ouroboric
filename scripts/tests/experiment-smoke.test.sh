#!/usr/bin/env bash
# Tests for experiment-smoke.py.   scripts/tests/experiment-smoke.test.sh
# A fake ygg-models.sh (YGG_MODELS_SH) says what `load` and `status` do for each model-list entry, and a fake model
# server answers the one request. Nothing real is started.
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
smoke() { YGG_MODELS_SH="$T/ygg-models.sh" uv run --no-project --quiet --with PyYAML==6.0.4 python -I "$SCRIPTS/experiment-smoke.py" --spec "$FIX" --models "$T/models.yaml" "$@"; }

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
exit "$fail"
