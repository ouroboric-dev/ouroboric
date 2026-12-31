#!/usr/bin/env bash
# Tests for ygg-smoke-pi.sh and its stand-in server (pi adapter, PI-T08).   scripts/tests/ygg-smoke-pi.test.sh
# Part 1 runs the stand-in (testdata/pi/standin.py) for real, on ports of 127.0.0.1 the system picks, with a scripted
# client: what it answers, what it refuses, and how it counts the requests of a session.
# Part 2 runs the script against a stub `podman`, which starts that same stand-in as a process instead of a container,
# and a stub `ygg`, which plays the session of pi: it asks the stand-in what a pi session asks, then writes the run
# folder, the ledger, the output and the transcript a real run leaves, with the faults a case asks for. No engine, no
# model, no GPU, no network, no money. The test's folder is left in TMPDIR.
# shellcheck disable=SC2329,SC2016 # check calls has and hasnt by name; the $ in the patterns is literal
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# The whole test runs under env -i, with PATH, HOME and GOPATH in its own folder (hermetic.sh).
YGG_SCRIPTS_FROM="$HERE/.." # the umbrella's scripts folder
# shellcheck source-path=SCRIPTDIR/.. source=yggdrasil-scripts.sh
. "$HERE/../yggdrasil-scripts.sh" # sets YGG_SCRIPTS: the helpers moved to yggdrasil (B-541, B-567)
YT="$YGG_SCRIPTS/tests"
HERMETIC_PASS="${HERMETIC_PASS:+$HERMETIC_PASS }YGG_SCRIPTS" # the second, env -i run finds the helpers where the first did
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YT/hermetic.sh"
HERMETIC_TOOLS="git jq python3 curl sha256sum" hermetic_enter "$@"
# shellcheck source-path=SCRIPTDIR source=stdin-tty.sh
. "$HERE/stdin-tty.sh"
S="$HERE/.."
F="$(cd "$S/testdata/pi" && pwd)"
fail=0
check() {
  local d="$1"; shift
  if "$@" >/dev/null 2>&1; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/out"; fi
}
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export YGG_ENGINE_CHECK=0 # the engine environment has its own test (ygg-engine.test.sh), and one case here

# --- part 1: the stand-in server ---
SI="$T/standin"
mkdir -p "$SI"
python3 -I "$F/standin.py" --model standin --counts-port 0 --gate-port 0 --bind 127.0.0.1 --submit-file "$F/submit.json" >"$SI/ports" 2>"$SI/err" &
SI_PID=$!
for _ in $(seq 1 50); do [ -s "$SI/ports" ] && break; sleep 0.1; done
cat >"$SI/client.py" <<'PY'
import json, sys, urllib.error, urllib.request
ports = json.loads(open(sys.argv[1]).read())
gate = "http://127.0.0.1:%d" % ports["gate"]
counts = "http://127.0.0.1:%d" % ports["counts"]
bad = []
def call(base, path, body=None, method=None, raw=None):
    data = raw if raw is not None else (None if body is None else json.dumps(body).encode())
    req = urllib.request.Request(base + path, data=data, method=method or ("POST" if data is not None else "GET"))
    req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=5) as r:
            return r.status, r.read().decode()
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode()
def expect(what, ok):
    if not ok: bad.append(what)
tool = {"type": "function", "function": {"name": "ygg_submit", "parameters": {"type": "object"}}}
def chat(prompt, extra=None, tools=True, stream=False, model="standin", more=()):
    body = {"model": model, "messages": [{"role": "system", "content": "s"}, {"role": "user", "content": prompt}, *more], "max_tokens": 100}
    if tools: body["tools"] = [tool]
    if stream: body["stream"] = True
    return call(gate, "/v1/chat/completions", body)
expect("the counts' port answers nothing else", call(counts, "/v1/chat/completions", {})[0] in (404, 501) and call(counts, "/models")[0] == 404)
expect("the gate does not give the counts", call(gate, "/counts")[0] == 403)
# the small request of ygg's gateway, before the first session: one message, one tool of its own, one token
note = {"type": "function", "function": {"name": "note", "parameters": {"type": "object"}}}
st, out = call(gate, "/v1/chat/completions", {"model": "standin", "messages": [{"role": "user", "content": "hi"}], "tools": [note], "max_tokens": 1})
expect("the small request gets one whole answer", st == 200 and json.loads(out)["choices"][0]["finish_reason"] and "usage" in json.loads(out))
# session A: one request, a tool call (not a stream)
st, out = chat("prompt A")
m = json.loads(out)["choices"][0]
expect("A: a call of ygg_submit", st == 200 and m["finish_reason"] == "tool_calls" and m["message"]["tool_calls"][0]["function"]["name"] == "ygg_submit")
expect("A: the document is the submit file's", json.loads(m["message"]["tool_calls"][0]["function"]["arguments"]) == {"output": json.load(open(sys.argv[2]))})
expect("A: usage is there", json.loads(out)["usage"]["prompt_tokens"] > 0)
# session B: a stream, then a request after the tool's result
st, out = chat("prompt B", stream=True)
events = [json.loads(l[6:]) for l in out.splitlines() if l.startswith("data: ") and l != "data: [DONE]"]
args = "".join(tc["function"].get("arguments", "") for e in events for c in e["choices"] for tc in c["delta"].get("tool_calls", []))
expect("B: a stream that ends with [DONE]", st == 200 and out.rstrip().endswith("data: [DONE]"))
expect("B: the call's arguments, joined, are the document", json.loads(args) == {"output": json.load(open(sys.argv[2]))})
expect("B: the stream's last chunk holds usage", "usage" in events[-1])
tail = [{"role": "assistant", "content": None, "tool_calls": [{"id": "call_standin_1", "type": "function", "function": {"name": "ygg_submit", "arguments": "{}"}}]},
        {"role": "tool", "tool_call_id": "call_standin_1", "content": "accepted"}]
st, out = chat("prompt B", more=tail)
expect("B: after the tool's result, plain text", st == 200 and json.loads(out)["choices"][0]["message"]["content"] == "the output is submitted")
# session C: no ygg_submit among the tools
st, out = chat("prompt C", tools=False)
expect("C: plain text", st == 200 and json.loads(out)["choices"][0]["finish_reason"] == "stop")
# refusals: the gate answers POST /v1/chat/completions of the allowed model, and nothing else
expect("a GET is refused", call(gate, "/v1/chat/completions")[0] == 403)
expect("another path is refused", call(gate, "/v1/models", {"model": "standin"})[0] == 403)
expect("another model is refused", chat("prompt D", model="other")[0] == 403)
expect("a body that is not JSON is refused", call(gate, "/v1/chat/completions", raw=b"nope")[0] == 400)
expect("a body that is not an object is refused", call(gate, "/v1/chat/completions", raw=b"[1]")[0] == 400)
st, out = call(counts, "/counts")
c = json.loads(out)
by = {s["id"]: s for s in c["sessions"]}
expect("three sessions, in the order of their first request", len(c["sessions"]) == 3 and [s["requests"] for s in c["sessions"]] == [1, 2, 1])
a, b, cc = c["sessions"]
expect("A: one request, the user's message last, no tool result", a["requests"] == 1 and a["last_roles"] == ["user"] and not a["after_tool"] and not a["no_submit_tool"])
expect("A: the tools it listed and the fields of its first request", a["tools"] == ["ygg_submit"] and a["fields"] == ["max_tokens", "messages", "model", "tools"])
expect("B: the request after the tool's result is counted and flagged", b["requests"] == 2 and b["last_roles"] == ["user", "tool"] and b["after_tool"] and b["streams"] == [True, False])
expect("C: no submit tool is flagged", cc["no_submit_tool"] and cc["tools"] == [])
expect("the total and the refusals", c["total"] == 4 and c["refused"] == 6)
expect("the small request is counted, and is no session", c["small"] == 1)
if bad:
    print("\n".join(bad)); sys.exit(1)
PY
python3 -I "$SI/client.py" "$SI/ports" "$F/submit.json" >"$T/out" 2>&1
check "the stand-in: answers, refuses and counts as the header says" [ $? -eq 0 ]
kill "$SI_PID" 2>/dev/null; wait "$SI_PID" 2>/dev/null
check "the stand-in ended on a signal" [ ! -d "/proc/$SI_PID" ]
check "the stand-in wrote nothing to its standard error" [ ! -s "$SI/err" ]
check "the stand-in's submit file is a ygg.retro/v1 document" jq -e 'keys == ["suggestions","went_well","went_wrong"]' "$F/submit.json"

# --- part 2: the script ---
new_case() {
  C="$(mktemp -d "$T/case.XXXXXX")"; mkdir -p "$C/it" "$C/fake"
  printf 'sandbox:\n  engine: unix://%s/engine.sock\n' "$C" >"$C/it/factory.yaml"
  export FAKE_DIR="$C/fake" FAKE_ARGS_LOG="$C/args"; : >"$C/args"
  unset FAKE_AFTER_TOOL FAKE_BAD_MODEL FAKE_STREAM FAKE_RETRY FAKE_NO_OUTPUT FAKE_OTHER_OUTPUT FAKE_DIRTY FAKE_NO_SETTLED FAKE_ADAPTER FAKE_NO_TOOL FAKE_RUN_RC FAKE_PULL_FAIL FAKE_RUN_FAIL FAKE_NO_ANSWER FAKE_SECOND_SESSION FAKE_NO_SMALL
}
run() {
  hermetic_path_ok "$PATH" || { echo "FAIL the test's PATH leaves its folder: $PATH"; exit 3; }
  with_tty "$@" >"$T/out" 2>&1; rc=$?
}
smoke() { run "$S/ygg-smoke-pi.sh" --folder "$C/it" --yggdrasil "$T/umbrella" --any-ygg "$@"; }
has() { grep -q -F -- "$1" "$T/out"; }
hasnt() { ! grep -q -F -- "$1" "$T/out"; }
passes() { grep -q -E -- "^PASS  .*$1" "$T/out"; }
fails() { grep -q -E -- "^FAIL  .*$1" "$T/out"; }
runs() { [ "$(grep -c '^run ' "$C/args")" -eq "$1" ]; }
podcalls() { grep -c -E -- "$1" "$C/fake/podman.calls" || true; }

# A made-up umbrella: the files the script looks for. Its gleipnir has the pi adapter, its pin and its bridge.
U="$T/umbrella"
mk_umbrella() { # mk_umbrella DIR
  mkdir -p "$1/odin" "$1/gleipnir/adapters" "$1/gleipnir/pi" "$1/gleipnir/sandbox/assets" "$1/helheim-go"
  printf 'var All = agent.Registry{claudecode.Spec(), opencode.Spec(), pi.Spec(), scripted.Spec()}\n' >"$1/gleipnir/adapters/adapters.go"
  printf 'package pi\n' >"$1/gleipnir/pi/spec.go"
  printf '\tPi              = "1.10.0"\n' >"$1/gleipnir/sandbox/images.go"
  printf '// the bridge\n' >"$1/gleipnir/sandbox/assets/pi-bridge.js"
  printf 'name: helheim-go\n' >"$1/helheim-go/pack.yaml"
}
mk_umbrella "$U"

# The stub podman. Every call is one line of FAKE_DIR/podman.calls. `run -d` starts the stand-in as a process of the
# test, on the two host ports the script asked for, in place of a container; `rm -f` stops it. FAKE_PULL_FAIL: the image is missing and cannot be pulled. FAKE_RUN_FAIL: the
# stand-in does not start. FAKE_NO_ANSWER: it starts and never answers.
cat >"$T/bin/podman" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$FAKE_DIR/podman.calls"
case "$1 ${2:-}" in
  "network create" | "network rm") exit 0 ;;
  "image exists") [ -z "${FAKE_PULL_FAIL:-}" ] || exit 1; exit 0 ;;
  "pull -q") exit 1 ;;
  "rm -f")
    [ ! -f "$FAKE_DIR/pid" ] || kill "$(cat "$FAKE_DIR/pid")" 2>/dev/null || true
    exit 0 ;;
  "run -d")
    [ -z "${FAKE_RUN_FAIL:-}" ] || { echo "no such image" >&2; exit 125; }
    # FAKE_NO_CGROUP: an engine without the memory and pids controllers (rootless Podman on WSL2) refuses the limits.
    case " $* " in *" --memory "* | *" --pids-limit "*) [ -z "${FAKE_NO_CGROUP:-}" ] || { echo "crun: open memory.max: No such file or directory" >&2; exit 126; } ;; esac
    [ -z "${FAKE_NO_ANSWER:-}" ] || exit 0
    host="" port="" src="" i=0; args=("$@")
    for a in "${args[@]}"; do
      case "$a" in 127.0.0.1:*:8080) host="${a#127.0.0.1:}"; host="${host%:8080}" ;; 127.0.0.1:*:8089) port="${a#127.0.0.1:}"; port="${port%:8089}" ;; *:/standin:ro) src="${a%:/standin:ro}" ;; esac
      i=$((i + 1))
    done
    [ -n "$host" ] && [ -n "$port" ] && [ -d "$src" ] || { echo "stub podman: no host port or standin folder" >&2; exit 125; }
    python3 -I "$src/standin.py" --model standin --counts-port "$host" --gate-port "$port" --bind 127.0.0.1 --submit-file "$src/submit.json" >"$FAKE_DIR/ports" 2>"$FAKE_DIR/standin.err" &
    echo $! >"$FAKE_DIR/pid"
    for _ in $(seq 1 50); do [ -s "$FAKE_DIR/ports" ] && break; sleep 0.1; done
    echo "container-id" ;;
esac
exit 0
EOF
chmod +x "$T/bin/podman"

# The stub ygg. `run` plays what a pi session does: it reads the address of the endpoint in the config,
# sends it the small request as a run does before its first session, and then one chat request of the model with the tool ygg_submit, then writes what a
# real run leaves. FAKE_AFTER_TOOL: the session goes on after the tool's result (terminate did not work). FAKE_BAD_MODEL:
# it asks for another model. FAKE_STREAM: it asks for a stream. FAKE_NO_TOOL: it lists no tool. FAKE_SECOND_SESSION: a
# second conversation. FAKE_RETRY: a retry event. FAKE_NO_OUTPUT: no output kept. FAKE_OTHER_OUTPUT: another document.
# FAKE_DIRTY: an error stop in the transcript. FAKE_NO_SETTLED: no agent_settled. FAKE_ADAPTER: the ledger names it.
# FAKE_ENDPOINT, FAKE_OWN_MODEL: so does it. FAKE_PAID: the session was paid. FAKE_NO_ENDPOINT: a ledger from before the endpoints.
# The lines of the ledger are those of testdata/pi/ledger.jsonl, which Odin wrote (testdata/experiment/ledgers/README.md).
# FAKE_NO_SMALL_LINE, FAKE_SMALL_RESULT: the ledger has no line of the small request, or another result in it.
# FAKE_RUN_RC: the run's exit.
cat >"$T/bin/fake-ygg" <<'EOF'
#!/usr/bin/env bash
case "${1:-} ${2:-}" in "run --"* | "run approve" | "run reject" | "run resume" | "run retry") [ -z "${STDIN_LOG:-}" ] || { t=none; [ ! -t 0 ] || t=tty; echo "$2 $t" >>"$STDIN_LOG"; } ;; esac
set -eu
echo "$*" >>"$FAKE_ARGS_LOG"
[ "$1" = run ] || { echo "built"; exit 0; }
proj='' cfg='' serve=''
while [ $# -gt 0 ]; do case "$1" in --project) proj="$2" ;; --config) cfg="$2" ;; --serve) serve="$2" ;; esac; shift; done
python3 -I - "$proj" "$cfg" "$serve" "$FAKE_LEDGER" <<'PY'
import json, os, re, sys, urllib.request
proj, cfg, serve, kept = sys.argv[1:5]
env = os.environ.get
text = open(cfg).read()
assert text.count("agent: pi, model: standin }") == 5, "every role is pi on standin"
assert open(serve).read() == "default: [stand-in]\n", "the run file sends every step to the stand-in"
url = re.search(r"^  stand-in:\n    url: (http://127\.0\.0\.1:\d+/v1)$", text, re.M).group(1)
def call(url, body=None):
    req = urllib.request.Request(url, data=None if body is None else json.dumps(body).encode(), headers={"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=5) as r: return r.status, r.read().decode()
    except urllib.error.HTTPError as e: return e.code, e.read().decode()
if not env("FAKE_NO_SMALL"):
    small = {"model": "standin", "messages": [{"role": "user", "content": "hi"}], "tools": [{"type": "function", "function": {"name": "note"}}], "max_tokens": 1}
    assert call(url + "/chat/completions", small)[0] == 200
tool = {"type": "function", "function": {"name": "ygg_submit"}}
def chat(prompt, extra=()):
    body = {"model": "other" if env("FAKE_BAD_MODEL") else "standin", "messages": [{"role": "user", "content": prompt}, *extra], "max_tokens": 100}
    if not env("FAKE_NO_TOOL"): body["tools"] = [tool]
    if env("FAKE_STREAM"): body["stream"] = True
    return call(url + "/chat/completions", body)
chat("the prompt of the note")
if env("FAKE_AFTER_TOOL"):
    chat("the prompt of the note", [{"role": "assistant", "content": None, "tool_calls": []}, {"role": "tool", "content": "accepted"}])
if env("FAKE_SECOND_SESSION"):
    chat("another prompt")
rid = "20261220-000001-aaaaaa"
R = os.path.join(proj, ".factory", "runs", rid)
os.makedirs(os.path.join(R, "transcripts")); os.makedirs(os.path.join(R, "outputs"))
adapter = env("FAKE_ADAPTER", "pi")
with open(os.path.join(R, "ledger.jsonl"), "w") as f:
    for line in open(kept):
        e = json.loads(line)
        e["ygg.run.id"] = rid
        if "ygg.agent.adapter" in e:
            e.update({"ygg.agent.adapter": adapter, "ygg.endpoint.name": env("FAKE_ENDPOINT", "stand-in"),
                      "ygg.endpoint.model": env("FAKE_OWN_MODEL", "standin"), "ygg.endpoint.paid": bool(env("FAKE_PAID"))})
            if env("FAKE_NO_ENDPOINT"): e = {k: v for k, v in e.items() if not k.startswith("ygg.endpoint.")}
        if e["event"] == "small_request":
            if env("FAKE_SMALL_RESULT"): e["ygg.result"] = env("FAKE_SMALL_RESULT")
            if env("FAKE_NO_SMALL_LINE"): continue
        f.write(json.dumps(e) + "\n")
        if e["event"] == "node_started" and env("FAKE_RETRY"): f.write(json.dumps(dict(e, event="retry")) + "\n")
doc = {"went_well": [], "went_wrong": [], "suggestions": []}
if env("FAKE_OTHER_OUTPUT"): doc["went_well"] = [{"text": "x"}]
if not env("FAKE_NO_OUTPUT"): json.dump(doc, open(os.path.join(R, "outputs", "note.json"), "w"))
lines = [{"type": "session", "id": "x"}, {"type": "agent_start"}, {"type": "turn_start"},
         {"type": "message_end", "message": {"role": "assistant", "stopReason": "error" if env("FAKE_DIRTY") else "toolUse"}},
         {"type": "tool_execution_start", "toolCallId": "c"}, {"type": "tool_execution_end", "toolCallId": "c", "isError": False},
         {"type": "turn_end"}]
if not env("FAKE_NO_SETTLED"): lines.append({"type": "agent_settled", "aborted": False})
open(os.path.join(R, "transcripts", "note-1.jsonl"), "w").write("".join(json.dumps(l) + "\n" for l in lines))
print("Run %s is %s." % (rid, "done"))
PY
echo "Run is done."
exit "${FAKE_RUN_RC:-0}"
EOF
chmod +x "$T/bin/fake-ygg"
export YGG_CMD="$T/bin/fake-ygg" FAKE_LEDGER="$HERE/../testdata/pi/ledger.jsonl"
printf '#!/bin/sh\necho 0.89.0\n' >"$T/bin/devcontainer"; chmod +x "$T/bin/devcontainer"
stopped() { # the stand-in's process is gone (a signal takes a moment)
  local p
  p="$(cat "$C/fake/pid" 2>/dev/null || echo 0)"
  for _ in 1 2 3 4 5 6 7 8 9 10; do [ ! -d "/proc/$p" ] && return 0; sleep 0.1; done
  return 1
}

# --- a good run ---
new_case; smoke
check "a good run: exit 0" [ "$rc" -eq 0 ]
check "a good run: smoke-pi: PASS" has "smoke-pi: PASS"
check "a good run: no FAIL line" hasnt "FAIL  "
check "ygg ran once" runs 1
check "the run ended done" passes "ygg run ended done"
check "the ledger holds the session of the node on pi and standin" passes "the ledger holds the session of the node note on the adapter pi and the model standin"
check "the small request came, and is no session" passes "ygg asked the endpoint once with its small request"
check "the accepted ygg_submit is in the run" passes "an accepted ygg_submit is in the run"
check "terminate ended the session after one request" passes "terminate ended the session: the stand-in saw 1 request"
check "the transcript is clean" passes "the transcript is clean"
check "a NOTE says what the first request held" has "NOTE  the first request held the fields: max_tokens messages model tools; stream: false"
W="$(find "$C/it" -mindepth 1 -maxdepth 1 -type d -name 'smoke-pi-*')"
check "the folder is DIR/smoke-pi-<time>.*" [ -d "$W/project" ]
check "the counts of the stand-in are kept" jq -e '.total == 1' "$W/counts.json"
check "the report is kept" grep -q '^PASS  ' "$W/report.txt"
check "the project is Example Studio's" grep -q '^owner: example-studio$' "$W/project/umbrella.yaml"
check "the graph is the smoke's, committed in a repository of its own" bash -c 'git -C "$1/graph" ls-files | grep -q "^graph.yaml$" && [ -n "$(git -C "$1/graph" rev-parse HEAD)" ]' _ "$W"
check "the run is of that graph, with the smoke's brief" grep -q -F -- "--graph $W/graph --brief $F/brief.md" "$C/args"
check "every role is pi on standin" [ "$(grep -c 'agent: pi, model: standin }' "$W/factory.yaml")" -eq 5 ]
check "no other agent" bash -c '! grep -E "agent: (claude-code|opencode|scripted)" "$1"' _ "$W/factory.yaml"
the_endpoint() { # one endpoint, on this machine, unpaid and private, with the sizes of its one model
  local port; port="$(sed -n 's|^    url: http://127\.0\.0\.1:\([0-9]*\)/v1$|\1|p' "$W/factory.yaml")"
  [ -n "$port" ] && grep -q -- "-p 127.0.0.1:$port:8089 " "$C/fake/podman.calls" && [ "$(grep -c '^  [a-z-]*:$' <(sed -n '/^endpoints:/,/^[a-df-z]/p' "$W/factory.yaml"))" -eq 1 ] &&
    grep -qx '    paid: false' "$W/factory.yaml" && grep -qx '    private: true' "$W/factory.yaml" && grep -qx '    models: { standin: { context: 8192, output: 2048 } }' "$W/factory.yaml"
}
check "the config's one endpoint is the stand-in, at the port published for it" the_endpoint
check "nothing of the old form is there: no model list, no credentials, no price" bash -c '! grep -qE "^(models|credentials):|local/|price" "$1/factory.yaml" && [ ! -e "$1/models.yaml" ]' _ "$W"
check "the place is a run file" bash -c '[ "$(cat "$1/serve.yaml")" = "default: [stand-in]" ] && grep -q -F -- "--serve $1/serve.yaml" "$2"' _ "$W" "$C/args"
check "the operator's engine" grep -q -F "engine: unix://$C/engine.sock" "$W/factory.yaml"
check "the operator's factory.yaml is as it was" [ "$(wc -l <"$C/it/factory.yaml")" -eq 2 ]
check "the folder holds nothing of a host model server (no host port but its own, on 127.0.0.1)" bash -c '! grep -q -E "80[8]8|ygg-models" "$1"' _ "$W/factory.yaml"
check "the internal network was created, with the stand-in on it, publishing on 127.0.0.1 only" bash -c 'grep -q "^network create --internal smoke-pi-net-" "$1/podman.calls" && grep -q -E "^run -d --name smoke-pi-models-[0-9]+-[0-9]+ --network smoke-pi-net-[0-9]+-[0-9]+ -p 127\.0\.0\.1:[0-9]+:8080 -p 127\.0\.0\.1:[0-9]+:8089 " "$1/podman.calls"' _ "$C/fake"
check "the stand-in's container is hardened and mounts only its own folder, read-only" bash -c 'l="$(grep "^run -d" "$1/podman.calls")"; case "$l" in *"--cap-drop=ALL"*"--read-only"*"-v $2/it/"*"/standin:/standin:ro"*) exit 0 ;; *) exit 1 ;; esac' _ "$C/fake" "$C"
check "the container and the network were removed" bash -c 'grep -q "^rm -f -t 0 smoke-pi-models-" "$1/podman.calls" && grep -q "^network rm smoke-pi-net-" "$1/podman.calls"' _ "$C/fake"
check "the stand-in process ended" stopped
check "nothing was pulled: the image was there" [ "$(podcalls '^pull')" -eq 0 ]
check "no image is built unless asked" bash -c '! grep -q "^sandbox build" "$1"' _ "$C/args"
check "the only podman calls are the stand-in's own (network, image, run, rm)" bash -c '! grep -v -E "^(network (create|rm)|image exists|pull|run -d|rm -f)" "$1/podman.calls" | grep -q .' _ "$C/fake"

new_case; smoke --build
check "--build builds the Go realm's images first" bash -c 'head -n 1 "$1" | grep -q "^sandbox build .*--realm helheim-go"' _ "$C/args"
check "--build still passes" has "smoke-pi: PASS"
new_case; YGG_PI_STANDIN_IMAGE=example.invalid/python3:x smoke
check "YGG_PI_STANDIN_IMAGE names the stand-in's image" bash -c 'grep -q " example.invalid/python3:x python3 -I -B /standin/standin.py " "$1/podman.calls"' _ "$C/fake"
new_case; FAKE_NO_CGROUP=1 smoke
check "an engine without the cgroup controllers still runs the smoke" has "smoke-pi: PASS"
check "the stand-in was tried with its limits first, then started without them" bash -c '[ "$(grep -c "^run -d" "$1/podman.calls")" -eq 2 ] && [ "$(grep "^run -d" "$1/podman.calls" | grep -c -e "--memory")" -eq 1 ] && grep "^run -d" "$1/podman.calls" | tail -n 1 | grep -q -e "--cap-drop=ALL.*--read-only"' _ "$C/fake"
check "and the stand-in stays hardened without the limits" bash -c 'grep "^run -d" "$1/podman.calls" | tail -n 1 | grep -q -e "--security-opt no-new-privileges"' _ "$C/fake"
check "and a NOTE says the limits were left out" has "NOTE  the engine has no memory or pids controller"
new_case; FAKE_STREAM=1 smoke
check "a session that asks for a stream passes" has "smoke-pi: PASS"
check "and the NOTE says it asked for one" has "stream: true"

# --- each fault is a failed check, and the verdict names the first ---
new_case; FAKE_AFTER_TOOL=1 smoke
check "a session that went on after the tool's result: exit 1" [ "$rc" -eq 1 ]
check "it fails the terminate check" fails "terminate ended the session"
check "the verdict names it" has "smoke-pi: FAIL (terminate ended the session"
check "the other checks still pass" passes "the transcript is clean"
new_case; FAKE_BAD_MODEL=1 smoke
check "a request for another model: the gate refused it, and the session left no request" fails "terminate ended the session"
new_case; FAKE_NO_TOOL=1 smoke
check "a request that lists no ygg_submit fails the terminate check" fails "terminate ended the session"
new_case; FAKE_SECOND_SESSION=1 smoke
check "a second conversation fails the terminate check (one session expected)" fails "terminate ended the session"
new_case; FAKE_NO_SMALL=1 smoke
check "a run that did not ask the endpoint first fails" fails "ygg asked the endpoint once with its small request"
for how in FAKE_NO_SMALL_LINE=1 FAKE_SMALL_RESULT=no_answer; do
  new_case; export "${how?}"; smoke; unset "${how%%=*}"
  check "a ledger without the line of a small request that passed fails ($how)" fails "ygg asked the endpoint once with its small request"
done
new_case; FAKE_RETRY=1 smoke
check "a retry in the ledger fails the ledger check" fails "the ledger holds the session of the node note"
new_case; FAKE_ADAPTER=opencode smoke
check "a ledger that names another adapter fails" fails "the ledger holds the session of the node note on the adapter pi"
for how in FAKE_ENDPOINT=home FAKE_OWN_MODEL=other FAKE_PAID=1 FAKE_NO_ENDPOINT=1; do
  new_case; export "${how?}"; smoke; unset "${how%%=*}"
  check "a ledger that does not say the stand-in served the session, unpaid, fails ($how)" fails "the ledger holds the session of the node note on the adapter pi"
done
new_case; FAKE_NO_OUTPUT=1 smoke
check "no kept output fails the accepted-submit check" fails "an accepted ygg_submit is in the run"
new_case; FAKE_OTHER_OUTPUT=1 smoke
check "another document fails the accepted-submit check" fails "an accepted ygg_submit is in the run"
new_case; FAKE_DIRTY=1 smoke
check "an error stop in the transcript: exit 1" [ "$rc" -eq 1 ]
check "it fails the transcript check" fails "the transcript is clean"
new_case; FAKE_NO_SETTLED=1 smoke
check "a transcript with no agent_settled fails" fails "the transcript is clean"
new_case; FAKE_RUN_RC=3 smoke
check "a run that stops: exit 1" [ "$rc" -eq 1 ]
check "a run that stops is named with its exit code" fails "ygg run ended done \(exit 3"
check "a failed run still removes what it started" stopped

# --- refusals: exit 2 and nothing started ---
made() { [ -n "$(find "$C/it" -maxdepth 1 -name 'smoke-pi-*')" ]; }
started_nothing() { [ ! -s "$C/args" ] && [ ! -e "$C/fake/podman.calls" ]; }
nothing_made() { ! made && started_nothing; }
new_case; run "$S/ygg-smoke-pi.sh" --folder "$C/it" --yggdrasil "$T/umbrella"
check "a YGG_CMD of one file without build facts is refused: exit 2" [ "$rc" -eq 2 ]
check "and says why" has "no build facts"
check "and makes nothing" nothing_made
new_case; mk_umbrella "$C/u"; printf 'var All = agent.Registry{claudecode.Spec(), opencode.Spec(), scripted.Spec()}\n' >"$C/u/gleipnir/adapters/adapters.go"
run "$S/ygg-smoke-pi.sh" --folder "$C/it" --yggdrasil "$C/u" --any-ygg
check "a gleipnir without the pi adapter is refused: exit 2" [ "$rc" -eq 2 ]
check "and says so" has "has no pi adapter"
check "and makes nothing" nothing_made
new_case; mk_umbrella "$C/u"; rm "$C/u/gleipnir/pi/spec.go"
run "$S/ygg-smoke-pi.sh" --folder "$C/it" --yggdrasil "$C/u" --any-ygg
check "a gleipnir whose pi package is missing is refused" [ "$rc" -eq 2 ]
check "and makes nothing" nothing_made
new_case; mk_umbrella "$C/u"; printf 'x\n' >"$C/u/gleipnir/sandbox/images.go"
run "$S/ygg-smoke-pi.sh" --folder "$C/it" --yggdrasil "$C/u" --any-ygg
check "a work image without the Pi pin is refused: exit 2" [ "$rc" -eq 2 ]
check "and says so" has "no pi in its work image"
check "and makes nothing" nothing_made
new_case; mk_umbrella "$C/u"; rm "$C/u/gleipnir/sandbox/assets/pi-bridge.js"
run "$S/ygg-smoke-pi.sh" --folder "$C/it" --yggdrasil "$C/u" --any-ygg
check "a gleipnir without the bridge is refused" [ "$rc" -eq 2 ]
new_case; smoke --yggdrasil "$C/absent"
check "a missing yggdrasil folder is refused: exit 2" [ "$rc" -eq 2 ]
check "and makes nothing" nothing_made
new_case; run "$S/ygg-smoke-pi.sh" --folder "$C/absent" --yggdrasil "$T/umbrella" --any-ygg
check "a missing folder is refused: exit 2" [ "$rc" -eq 2 ]
new_case; rm "$C/it/factory.yaml"; smoke
check "a folder without factory.yaml is refused: exit 2" [ "$rc" -eq 2 ]
check "and says what names the engine" has "factory.yaml is missing"
check "and makes nothing" nothing_made
new_case; printf 'sandbox:\n  engine: tcp://example.invalid:1\n' >"$C/it/factory.yaml"; smoke
check "an engine that is not a unix:// URL is refused: exit 2" [ "$rc" -eq 2 ]
check "and makes nothing" nothing_made
new_case; smoke --nonsense
check "an unknown option is refused: exit 2" [ "$rc" -eq 2 ]
check "and starts nothing" started_nothing

# --- the engine check, against a stub engine that is not rootless, and an engine that is not there ---
new_case
printf '#!/bin/sh\necho false\n' >"$C/podman"; chmod +x "$C/podman"
python3 -I -c 'import socket,sys; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1])' "$C/engine.sock"
OLDPATH="$PATH"; export PATH="$C:$PATH"
YGG_ENGINE_CHECK=1 smoke
export PATH="$OLDPATH"
check "an engine that is not rootless stops the smoke: exit 2" [ "$rc" -eq 2 ]
check "and says so" has "not rootless"
check "and makes nothing" nothing_made
new_case
YGG_ENGINE_CHECK=1 smoke
check "an engine whose socket is not there stops the smoke: exit 2" [ "$rc" -eq 2 ]
check "and says so" has "is not there"
check "and makes nothing" nothing_made

# --- a stand-in that cannot start leaves nothing on the engine ---
new_case; FAKE_PULL_FAIL=1 smoke
check "an image that is missing and cannot be pulled: exit 2" [ "$rc" -eq 2 ]
check "and says which variable names another" has "YGG_PI_STANDIN_IMAGE"
check "and the network is removed" [ "$(podcalls '^network rm smoke-pi-net-')" -eq 1 ]
check "and ygg never ran" [ ! -s "$C/args" ]
new_case; FAKE_RUN_FAIL=1 smoke
check "a stand-in that does not start: exit 2" [ "$rc" -eq 2 ]
check "and the network is removed" [ "$(podcalls '^network rm smoke-pi-net-')" -eq 1 ]
check "and ygg never ran" [ ! -s "$C/args" ]
new_case; FAKE_NO_ANSWER=1 smoke
check "a stand-in that never answers: exit 2" [ "$rc" -eq 2 ]
check "and the container and the network are removed" bash -c 'grep -q "^rm -f -t 0 smoke-pi-models-" "$1/podman.calls" && grep -q "^network rm smoke-pi-net-" "$1/podman.calls"' _ "$C/fake"
check "and ygg never ran" [ ! -s "$C/args" ]

# --- the fixtures and the script's own words ---
check "the scripts' fixtures say Example Studio and no real company" bash -c '! grep -q -i -E "talita|tali\.photo|ouroboric" "$1/brief.md" "$1/graph/prompts/note.md" "$1/graph/graph.yaml"' _ "$F"
check "the script never names the host's model server, its folders or the lab binary" bash -c '! grep -E "ygg-models\.sh|ygg-lab|\.cache/ygg-bin" "$1" | grep -v "^#" | grep -q .' _ "$S/ygg-smoke-pi.sh"
check "the script is executable" [ -x "$S/ygg-smoke-pi.sh" ]

check "no run is started or answered with a terminal on standard input" stdin_none
[ -n "${SHARD:-}" ] || check "and the runs this test is about were made: --project" stdin_none --project
hermetic_done
if [ "$fail" -ne 0 ]; then echo "ygg-smoke-pi.test: FAILED (the folder $T is left)"; exit 1; fi
echo "ygg-smoke-pi.test: ok"
