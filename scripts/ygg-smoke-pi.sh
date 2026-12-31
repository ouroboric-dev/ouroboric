#!/usr/bin/env bash
# The pi smoke (pi adapter, PI-T08): one run on a real container engine with a role `agent: pi` against a STAND-IN
# model server, with made-up replies. No GPU, no model server of the host, no model, no credentials, no money.
#   ygg-smoke-pi.sh [--build] [--folder DIR] [--yggdrasil DIR] [--any-ygg]
# The script starts a stand-in server of its own (testdata/pi/standin.py, Python standard library, in a container of
# its own) on an internal network of its own, at a free port of 127.0.0.1, and writes a config with one endpoint,
# `stand-in`, at that port: unpaid, private, with one model, `standin`. A run file sends every step there. A role
# `{ agent: pi, model: standin }` therefore reaches it as it reaches a model server of the operator's machine, through
# the gateway of the run. It never calls the host's model server, loads no model and uses no name or network of it: its
# names carry this script's process number, and the container and the network are removed whatever the result. The run is one scratch session of the one-node graph testdata/pi/graph, whose output is a ygg.retro/v1; the
# stand-in answers its first request with one call of the tool `ygg_submit` and would answer a request after the tool's
# result with plain text.
# It prints PASS or FAIL for:
#   - the run ended done (exit 0, the ledger's run_finished is done);
#   - the ledger has the session of the node `note`, on the adapter pi and the model standin, finished, with no
#     retry, no refused output and no failure;
#   - an accepted ygg_submit is in the ledger's run: the document Odin kept for the node is the document the stand-in
#     sent, and the session's usage was counted;
#   - ygg asked the endpoint once with its small request, before the session: that is no session, and the ledger has a
#     line of its own for it, which says that it passed;
#   - `terminate` ended the session: the stand-in saw exactly one request of the session, with the prompt as its last
#     message and the tool `ygg_submit` listed, and no request after the tool's result; the gate refused nothing;
#   - the transcript is clean: it is the stream of pi's events, it ends with agent_settled, and holds no error, aborted
#     or length stop, no failed retry and no tool that failed.
# then NOTE lines (what the first request held: its fields and whether it asked for a stream), then
# `smoke-pi: PASS` or `smoke-pi: FAIL (<first reason>)`.
# The smoke does not run an OpenRouter model or an image: those need the network or a picture (spec §3.3 and §7).
# Needs: DIR/factory.yaml (it names the engine in sandbox.engine; this script never writes it), what ygg-engine.sh
# checks (the engine up and rootless, the devcontainer CLI 0.89.0), podman, curl, jq, python3 and git;
# an image with python3 for the stand-in on the engine (YGG_PI_STANDIN_IMAGE, default docker.io/library/python:3.13-slim,
# pulled when the engine lacks it; the smoke's own run is the only thing that pulls). --yggdrasil is the folder that holds
# odin, gleipnir and the realms (default: the yggdrasil folder beside this repo). It refuses when its gleipnir has no
# pi adapter, no `Pi` pin in the work image or no bridge. --build first builds the sandbox images (the factory layer and
# the Go realm's stack; many minutes). The ygg is the one from PATH, or YGG_CMD, built from that odin (ygg-build.sh;
# --any-ygg skips the check). Everything goes to a new folder DIR/smoke-pi-<time>.*, which is kept: the project, the
# config, the run file, the stand-in's counts (counts.json), the output of the run (run.txt) and report.txt. The
# run's day budget is kept there too, apart from the operator's.
# Exit 0 every check passed, 1 a check failed, 2 refused before the run (the engine does not answer, a tool, a file or
# the adapter is missing, the ygg is stale), with nothing started.
# Defaults: DIR=$HOME/ygg-it, the folder of factory.yaml, as the other smokes use it; the smoke writes only its own
# folder there. For tests and other machines: YGG_CMD (how ygg runs), YGG_CLI_VERSION (default 0.89.0),
# YGG_ENGINE_CHECK=0 (skips ygg-engine.sh) and YGG_PI_STANDIN_IMAGE.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=yggdrasil-scripts.sh
. "$HERE/yggdrasil-scripts.sh" # sets YGG_SCRIPTS: the helpers moved to yggdrasil (B-541, B-567)
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YGG_SCRIPTS/lib/ygg-home.sh"
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YGG_SCRIPTS/ygg-build-facts.sh"
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YGG_SCRIPTS/lib/ygg-leaf.sh"
dir="" umbrella="$(ygg_default_umbrella "$YGG_SCRIPTS")" build=0 any_ygg=0
usage() { echo "usage: ygg-smoke-pi.sh [--build] [--folder DIR] [--yggdrasil DIR] [--any-ygg]" >&2; exit 2; }
fail() { echo "smoke-pi: $*" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --folder) [ $# -ge 2 ] || usage; dir="$2"; shift 2 ;;
    --yggdrasil) [ $# -ge 2 ] || usage; umbrella="$2"; shift 2 ;;
    --build) build=1; shift ;;
    --any-ygg) any_ygg=1; shift ;;
    *) usage ;;
  esac
done
dir="$(ygg_folder "$dir")" || exit 2
image="${YGG_PI_STANDIN_IMAGE:-docker.io/library/python:3.13-slim}"
export PATH="$dir/dc/node_modules/.bin:$PATH"
if [ "${YGG_ENGINE_CHECK:-1}" = 1 ]; then
  engine_env="$("$YGG_SCRIPTS/ygg-engine.sh" env --folder "$dir")" || exit 2
  eval "$engine_env"
fi
dir="$(cd "$dir" 2>/dev/null && pwd)" || fail "no folder $dir (--folder)"
[ -f "$dir/factory.yaml" ] || fail "$dir/factory.yaml is missing; it names the engine (sandbox.engine)"
engine="$(sed -n 's/^[[:space:]]*engine:[[:space:]]*\([^[:space:]#]*\).*/\1/p' "$dir/factory.yaml" | head -n 1)"
case "$engine" in unix://*) ;; *) fail "sandbox.engine in $dir/factory.yaml is '${engine:-missing}'; it must be a unix:// URL" ;; esac
for tool in podman curl jq python3 git; do command -v "$tool" >/dev/null 2>&1 || fail "$tool is not installed"; done
umbrella="$(cd "$umbrella" 2>/dev/null && pwd)" || fail "no folder $umbrella (--yggdrasil)"
odin="$(ygg_leaf "$umbrella" odin)" gleipnir="$(ygg_leaf "$umbrella" gleipnir)" go_realm="$(ygg_leaf "$umbrella" helheim-go)"
realms_dir="$(dirname "$go_realm")" # the folder of the realms: the umbrella, or its realms/
for f in "$odin" "$gleipnir/adapters/adapters.go" "$go_realm/pack.yaml"; do
  [ -e "$f" ] || fail "$f is missing (--yggdrasil)"
done
# The adapter is in unmerged pull requests until the umbrella's pins move: say so, and start nothing.
grep -q 'pi\.Spec()' "$gleipnir/adapters/adapters.go" && [ -f "$gleipnir/pi/spec.go" ] ||
  fail "this gleipnir ($gleipnir) has no pi adapter: adapters.All does not list pi.Spec(). Move the umbrella's pins to a gleipnir that has it (PI-T08)"
grep -q -E '^[[:space:]]*Pi[[:space:]]*=' "$gleipnir/sandbox/images.go" && [ -f "$gleipnir/sandbox/assets/pi-bridge.js" ] ||
  fail "this gleipnir has no pi in its work image (sandbox/images.go has no Pi pin, or sandbox/assets/pi-bridge.js is missing)"
ygg_guard smoke-pi "$odin" "$any_ygg" 0 "${YGG_CMD:-}" || exit 2
ygg="${YGG_CMD:-ygg}"
data="$HERE/testdata/pi"
for f in "$data/standin.py" "$data/submit.json" "$data/brief.md" "$data/graph/graph.yaml"; do
  [ -f "$f" ] || fail "$f is missing"
done

work="$(mktemp -d "$dir/smoke-pi-$(date +%Y%m%d-%H%M%S).XXXX")"
chmod 755 "$work"
echo "smoke-pi: made $work"
project="$work/project"
mkdir -p "$project" "$work/state" "$work/standin"
export XDG_STATE_HOME="$work/state"
git -C "$project" init -q -b main
printf 'root: true\nowner: example-studio\nvisibility: private\n' >"$project/umbrella.yaml"
git -C "$project" add umbrella.yaml
git -C "$project" -c user.name=ygg -c user.email=ygg@example.invalid commit -q -m "the project of Example Studio"
# The graph is committed in a repository of its own: Odin hashes a graph pack from git, and the checkout may not hold it yet.
cp -r "$data/graph" "$work/graph"
git -C "$work/graph" init -q -b main
git -C "$work/graph" add -A
git -C "$work/graph" -c user.name=ygg -c user.email=ygg@example.invalid commit -q -m "the graph of the pi smoke"
cp "$data/standin.py" "$data/submit.json" "$work/standin/"
chmod 755 "$work/standin"
chmod 644 "$work/standin/standin.py" "$work/standin/submit.json"

suffix="$$-$(date +%s)"
server="smoke-pi-models-$suffix" network="smoke-pi-net-$suffix" model=standin
# Two free ports of 127.0.0.1: for the endpoint, and for the counts, which only this script reads.
read -r gate_port counts_port < <(python3 -I -c 'import socket
s = [socket.socket() for _ in range(2)]
for x in s: x.bind(("127.0.0.1", 0))
print(*(x.getsockname()[1] for x in s))')
printf 'default: [stand-in]\n' >"$work/serve.yaml"
role="{ agent: pi, model: $model }"
cat >"$work/factory.yaml" <<EOF
mode: unattended
privacy: strict
roles:
  planner: $role
  designer: $role
  implementer: $role
  reviewer: $role
  retrospective: $role
endpoints:
  stand-in:
    url: http://127.0.0.1:$gate_port/v1
    paid: false
    private: true
    models: { $model: { context: 8192, output: 2048 } }
budget:
  per_run: { tokens: 1000000, turns: 1000 }
  per_day: { tokens: 2000000, turns: 2000 }
sandbox:
  engine: $engine
realms:
  dir: $realms_dir
EOF

results=() bad=0 first=""
verdict() { # verdict RC DESCRIPTION: PASS when RC is 0
  local line="PASS  $2"
  if [ "$1" -ne 0 ]; then line="FAIL  $2"; bad=1; [ -n "$first" ] || first="$2"; fi
  echo "$line"
  results+=("$line")
}
check() { # check DESCRIPTION COMMAND...: PASS when the command succeeds
  local d="$1" rc=0
  shift
  "$@" >/dev/null 2>&1 || rc=$?
  verdict "$rc" "$d"
}
note() { echo "NOTE  $*"; results+=("NOTE  $*"); }

# What this script starts on the engine: its stand-in and its network. Removed whatever the result.
started=0
cleanup() {
  if [ "$started" -eq 1 ]; then
    podman rm -f -t 0 "$server" >/dev/null 2>&1 || true
    podman network rm "$network" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT
refuse() { printf '%s\n' "$*" >&2; printf '%s\n' "$*" >"$work/refused.txt"; exit 2; }

podman network create --internal "$network" >/dev/null || refuse "smoke-pi: could not create the internal network $network"
started=1
if ! podman image exists "$image" >/dev/null 2>&1; then
  echo "smoke-pi: pulling $image (the stand-in's image; set YGG_PI_STANDIN_IMAGE for another with python3)"
  podman pull -q "$image" >/dev/null || refuse "smoke-pi: could not pull $image; set YGG_PI_STANDIN_IMAGE to an image on the engine that has python3"
fi
# The stand-in is hardened (no capabilities, no new privileges, a read-only root) and, where the engine allows it, has
# a memory and a pids limit. A rootless engine without the memory and pids cgroup controllers (cgroups not delegated to the user) refuses
# the limits; the stand-in then starts without them and the report says so. Nothing else is loosened.
start_standin() {
  podman run -d --name "$server" --network "$network" -p "127.0.0.1:$counts_port:8080" -p "127.0.0.1:$gate_port:8089" \
    --cap-drop=ALL --security-opt no-new-privileges --read-only "$@" \
    -v "$work/standin:/standin:ro" "$image" \
    python3 -I -B /standin/standin.py --model "$model" --counts-port 8080 --gate-port 8089 --submit-file /standin/submit.json \
    >/dev/null
}
limits_left_out=0
if ! start_standin --memory 128m --pids-limit 64 2>/dev/null; then
  podman rm -f -t 0 "$server" >/dev/null 2>&1 || true
  limits_left_out=1
  start_standin || refuse "smoke-pi: could not start the stand-in $server on $network"
fi
counts="http://127.0.0.1:$counts_port/counts"
up=0
for _ in $(seq 1 60); do
  if curl -fsS --max-time 2 "$counts" 2>/dev/null | jq -e --arg m "$model" '.model == $m' >/dev/null 2>&1; then up=1; break; fi
  sleep 0.5
done
[ "$up" -eq 1 ] || refuse "smoke-pi: the stand-in $server does not answer at $counts (see: podman logs $server)"
echo "smoke-pi: the stand-in $server is on the network $network; the endpoint is http://127.0.0.1:$gate_port/v1"
[ "$limits_left_out" -eq 0 ] || note "the engine has no memory or pids controller: the stand-in ran without its memory and pids limits (the rest of its hardening held)"

if [ "$build" -eq 1 ]; then
  eval "$ygg sandbox build --config '$work/factory.yaml' --realm helheim-go"
fi

set +e
eval "$ygg run --project '$project' --config '$work/factory.yaml' --serve '$work/serve.yaml' --graph '$work/graph' --brief '$data/brief.md' --disposable-clone" </dev/null 2>&1 | tee "$work/run.txt"
run_rc="${PIPESTATUS[0]}"
set -e
R="$(find "$project/.factory/runs" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort | tail -n 1 || true)"
curl -fsS --max-time 5 "$counts" >"$work/counts.json" 2>/dev/null || : >"$work/counts.json"
ledger="$R/ledger.jsonl"
[ -n "$R" ] && [ -f "$ledger" ] || ledger=/dev/null

rc=0
{ [ "$run_rc" -eq 0 ] && [ -n "$R" ] && jq -e -s 'any(.[]; .event == "run_finished" and ."ygg.result" == "done")' "$ledger" >/dev/null 2>&1; } || rc=1
verdict "$rc" "ygg run ended done (exit $run_rc, run ${R##*/}; its output is $work/run.txt)"

node=note
# shellcheck disable=SC2016 # the $ are jq's
check "the ledger holds the session of the node $node on the adapter pi and the model $model at stand-in, not paid, finished, with no retry, refused output or failure" \
  jq -e -s --arg n "$node" --arg m "$model" '
    def ours: ."ygg.node.id" == $n and ."ygg.agent.adapter" == "pi" and ."gen_ai.request.model" == $m
      and ."ygg.endpoint.name" == "stand-in" and ."ygg.endpoint.model" == $m and ."ygg.endpoint.paid" == false;
    any(.[]; .event == "node_started" and ours) and any(.[]; .event == "node_finished" and ours)
    and all(.[]; (.event | IN("retry", "output_refused", "node_failed", "run_failed", "run_paused")) | not)' "$ledger"
# submitted: the node finished with usage counted, and the document Odin kept for it is the stand-in's.
submitted() {
  # shellcheck disable=SC2016 # the $ are jq's
  jq -e -s --arg n "$node" 'any(.[]; .event == "node_finished" and ."ygg.node.id" == $n and (."gen_ai.usage.input_tokens" // 0) > 0)' "$ledger" &&
    [ "$(jq -S -c . "$R/outputs/$node.json")" = "$(jq -S -c . "$data/submit.json")" ]
}
check "an accepted ygg_submit is in the run: the document Odin kept for $node is the stand-in's, and the session's usage was counted" submitted
small() {
  # shellcheck disable=SC2016 # the $ is jq's
  jq -e '.small == 1' "$work/counts.json" &&
    jq -e -s --arg m "$model" '[.[] | select(.event == "small_request")] | length == 1
      and (.[0] | ."ygg.agent.adapter" == "pi" and ."gen_ai.request.model" == $m and ."ygg.endpoint.name" == "stand-in" and ."ygg.result" == "passed")' "$ledger"
}
check "ygg asked the endpoint once with its small request, before the session, and the ledger has its line" small
# shellcheck disable=SC2016
check "terminate ended the session: the stand-in saw 1 request of it (the prompt last, ygg_submit listed), none after the tool's result, and the gate refused nothing" \
  jq -e '.refused == 0 and .total == 1 and (.sessions | length) == 1
    and .sessions[0].requests == 1 and .sessions[0].last_roles == ["user"]
    and (.sessions[0].tools | index("ygg_submit")) != null
    and .sessions[0].after_tool == false and .sessions[0].no_submit_tool == false' "$work/counts.json"
transcript="$R/transcripts/$node-1.jsonl"
# shellcheck disable=SC2016
check "the transcript is clean: pi's events, ending with agent_settled, with no error, aborted or length stop, no failed retry and no failed tool ($transcript)" \
  jq -e -s '
    length > 0 and all(.[]; type == "object")
    and (.[-1].type == "agent_settled")
    and all(.[]; (.type == "message_end" and .message.role == "assistant" and ((.message.stopReason // "") | IN("error", "aborted", "length"))) | not)
    and all(.[]; (.type == "auto_retry_end" and .success == false) | not)
    and all(.[]; (.type == "tool_execution_end" and .isError == true) | not)' "$transcript"

if [ -s "$work/counts.json" ]; then
  fields="$(jq -r '.sessions[0].fields // [] | join(" ")' "$work/counts.json" 2>/dev/null || true)"
  streams="$(jq -r '.sessions[0].streams // [] | map(tostring) | join(" ")' "$work/counts.json" 2>/dev/null || true)"
  note "the first request held the fields: ${fields:-none}; stream: ${streams:-none}"
fi

echo
echo "smoke-pi: the folder is $work"
printf '%s\n' "${results[@]}" >"$work/report.txt"
echo "smoke-pi: the report is $work/report.txt"
if [ "$bad" -ne 0 ]; then echo "smoke-pi: FAIL ($first)"; exit 1; fi
echo "smoke-pi: PASS"
