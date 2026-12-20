#!/usr/bin/env bash
# The services probe (change review-loop, RL-T09 and RL-T11): does an implementer's session reach the services that
# the runtime realm starts beside a leaf's sandbox? One run with SCRIPTED agents on a real container engine, on a new
# project of a made-up Example Studio with one API leaf of the Go realm. No model, no credentials, no money. The
# graph is the probe's own (testdata/probe-services/graph): a spec, a plan and one implementer loop in the leaf, with
# the realm's check ladder and no reviewer. The `software` graph refuses a project with one Go leaf, because its
# pointer move runs an acceptance check that only a UI realm has.
#   ygg-probe-services.sh [--build] [--folder DIR] [--yggdrasil DIR] [--resolve-seconds N] [--any-ygg]
# The run's one task is the API's version route. Before the scripted implementer writes it, its session runs, in the
# leaf's sandbox, as a real implementer's commands run:
#   - a small Go program that looks up `postgres` and `s3` with Go's own resolver, opens a TCP connection to
#     postgres:5432 and s3:8333, and sends one HTTP request to the store;
#   - the Go template's test behind the `integration` tag, with the database address the `integration` check uses:
#     a real query through the leaf's own client;
#   - `cat` of the container's /etc/resolv.conf and /etc/hosts;
#   - with --resolve-seconds N (default 0, at most 1500), the same program again: it looks both names up once a
#     second for N seconds and prints each lookup that failed or took over a second, then the counts (RL-T11),
#     and sends the store one more HTTP request.
# The realm's check ladder then judges the work, and its last rung, `integration`, asks the same database from a
# check. The script prints
#   PASS or FAIL  the implementer's session ran the probe (its output is kept beside the transcript);
#   ANSWER        each line the probe printed, the exit of the test, the result of the `integration` check, and one
#                 line that says whether the session reaches the database and the store;
#   NOTE          how the run ended. The answer does not depend on it: the probe runs before any check.
# What the session reaches is the answer, not a failure: exit 0 when the probe ran, 1 when it did not, 2 refused
# before the run. Everything goes to a new folder DIR/probe-services-<time>.*, which is kept: the project, the config,
# the scripted answers with the seconds filled in (script.yaml), the output of the run (run.txt), the probe's output
# (probe/) and report.txt. The run's day budget is kept there too, apart from the operator's.
# Needs: DIR/factory.yaml (it names the engine in sandbox.engine; this script never writes it), what ygg-engine.sh
# checks (the engine up and rootless, the devcontainer CLI 0.89.0, the bind mount), jq and git. --yggdrasil is the
# folder that holds odin, gleipnir and the realms (default: the yggdrasil folder beside this repo): it is the realm
# store. --build first builds the sandbox images of the Go realm and pulls the runtime realm's service images, which
# a first run needs. The ygg is the one from PATH, or YGG_CMD, built from that odin (ygg-build.sh; --any-ygg skips
# the check).
# Defaults: DIR=$HOME/ygg-it. For tests and other machines: YGG_CMD (how ygg runs), YGG_BIND (the bind mount,
# default /mnt/wsl/ygg-bind), YGG_CLI_VERSION (default 0.89.0) and YGG_ENGINE_CHECK=0 (skips ygg-engine.sh).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=ygg-build-facts.sh
. "$HERE/ygg-build-facts.sh"
# shellcheck source-path=SCRIPTDIR source=lib/ygg-leaf.sh
. "$HERE/lib/ygg-leaf.sh"
dir="$HOME/ygg-it" umbrella="$(ygg_default_umbrella "$HERE")" build=0 any_ygg=0 seconds=0
usage() { echo "usage: ygg-probe-services.sh [--build] [--folder DIR] [--yggdrasil DIR] [--resolve-seconds N] [--any-ygg]" >&2; exit 2; }
fail() { echo "probe-services: $*" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --folder) [ $# -ge 2 ] || usage; dir="$2"; shift 2 ;;
    --yggdrasil) [ $# -ge 2 ] || usage; umbrella="$2"; shift 2 ;;
    --resolve-seconds) [ $# -ge 2 ] || usage; seconds="$2"; shift 2 ;;
    --build) build=1; shift ;;
    --any-ygg) any_ygg=1; shift ;;
    *) usage ;;
  esac
done
case "$seconds" in '' | *[!0-9]*) fail "--resolve-seconds is a whole number of seconds, 0 to 1500 (got '$seconds')" ;; esac
# The implementer's session has 30 minutes in the graph; the loop leaves five of them to the rest of the session.
[ "${#seconds}" -le 4 ] && [ "$seconds" -le 1500 ] || fail "--resolve-seconds is at most 1500 (got $seconds)"
bind="${YGG_BIND:-/mnt/wsl/ygg-bind}"
export PATH="$dir/dc/node_modules/.bin:$PATH"
if [ "${YGG_ENGINE_CHECK:-1}" = 1 ]; then
  engine_env="$("$HERE/ygg-engine.sh" env --folder "$dir")" || exit 2
  eval "$engine_env"
fi
dir="$(cd "$dir" 2>/dev/null && pwd)" || fail "no folder $dir (--folder)"
[ -f "$dir/factory.yaml" ] || fail "$dir/factory.yaml is missing; it names the engine (sandbox.engine)"
engine="$(sed -n 's/^[[:space:]]*engine:[[:space:]]*\([^[:space:]#]*\).*/\1/p' "$dir/factory.yaml" | head -n 1)"
case "$engine" in unix://*) ;; *) fail "sandbox.engine in $dir/factory.yaml is '${engine:-missing}'; it must be a unix:// URL" ;; esac
for tool in jq git; do command -v "$tool" >/dev/null 2>&1 || fail "$tool is not installed"; done
umbrella="$(cd "$umbrella" 2>/dev/null && pwd)" || fail "no folder $umbrella (--yggdrasil)"
odin="$(ygg_leaf "$umbrella" odin)" go_realm="$(ygg_leaf "$umbrella" helheim-go)"
local_realm="$(ygg_leaf "$umbrella" niflheim-local)" gleipnir="$(ygg_leaf "$umbrella" gleipnir)"
realms_dir="$(dirname "$go_realm")" # the folder of the realms: the umbrella, or its realms/
for f in "$odin" "$go_realm/pack.yaml" "$local_realm/pack.yaml" "$gleipnir/scripted/scripted.go"; do
  [ -e "$f" ] || fail "$f is missing (--yggdrasil)"
done
for need in postgres s3; do
  grep -q -E "^needs:.*\b$need\b" "$go_realm/pack.yaml" || fail "$go_realm/pack.yaml does not need $need: this probe asks the services of a Go leaf"
  grep -q -E "^  $need:" "$local_realm/pack.yaml" || fail "$local_realm/pack.yaml provides no $need"
done
ygg_guard probe-services "$odin" "$any_ygg" 0 "${YGG_CMD:-}" || exit 2
ygg="${YGG_CMD:-ygg}"
data="$(cd "$HERE/testdata/probe-services" && pwd)"

work="$(mktemp -d "$dir/probe-services-$(date +%Y%m%d-%H%M%S).XXXX")"
chmod 755 "$work"
echo "probe-services: made $work"
project="$work/project"
mkdir -p "$project" "$work/state" "$work/probe"
export XDG_STATE_HOME="$work/state"
git -C "$project" init -q -b main
printf 'root: true\nowner: example-studio\nvisibility: private\n' >"$project/umbrella.yaml"
git -C "$project" add umbrella.yaml
git -C "$project" -c user.name=ygg -c user.email=ygg@example.invalid commit -q -m "the project of Example Studio"
sed "s/@RESOLVE_SECONDS@/$seconds/g" "$data/script.yaml" >"$work/script.yaml"

role="{ agent: scripted, model: none, options: { script: $work/script.yaml } }"
cat >"$work/factory.yaml" <<EOF
mode: unattended
privacy: strict
roles:
  planner: $role
  designer: $role
  implementer: $role
  reviewer: $role
  retrospective: $role
budget:
  per_run: { tokens: 1000000, turns: 1000 }
  per_day: { tokens: 2000000, turns: 2000 }
sandbox:
  engine: $engine
  mounts:
    - { host: $dir, engine: $bind }
realms:
  dir: $realms_dir
EOF

results=() bad=0
say() { echo "$1"; results+=("$1"); }
verdict() { # verdict RC DESCRIPTION: PASS when RC is 0
  if [ "$1" -eq 0 ]; then say "PASS  $2"; else say "FAIL  $2"; bad=1; fi
}

if [ "$build" -eq 1 ]; then
  eval "$ygg sandbox build --config '$work/factory.yaml' --realm helheim-go --realm niflheim-local"
fi

set +e
eval "$ygg run --project '$project' --config '$work/factory.yaml' --graph '$data/graph' --brief '$data/brief.md'" 2>&1 | tee "$work/run.txt"
run_rc="${PIPESTATUS[0]}"
set -e
R="$(find "$project/.factory/runs" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort | tail -n 1 || true)"

node=version-t001-implement
# The position of each probe command among the actions of the scripted session (testdata/probe-services/script.yaml).
once="$R/transcripts/$node-1-run-2.log" query="$R/transcripts/$node-1-run-3.log"
resolv="$R/transcripts/$node-1-run-4.log" loop="$R/transcripts/$node-1-run-5.log"
rc=1
if [ -n "$R" ] && [ -f "$once" ] && grep -q '^probe session ' "$once"; then rc=0; fi
verdict "$rc" "the implementer's session ran the probe in the leaf's sandbox (${R:+run ${R##*/}, }$node, attempt 1)"

ok() { grep -q -E "^probe session $1: ok" "$once"; } # ok WHAT: the probe's line of WHAT says ok
if [ "$rc" -eq 0 ]; then
  for f in "$once" "$query" "$resolv" "$loop"; do [ ! -f "$f" ] || cp -- "$f" "$work/probe/"; done
  while IFS= read -r line; do say "ANSWER $line"; done < <(grep '^probe session ' "$once")
  q="$(grep '^probe session query: ' "$query" 2>/dev/null | tail -n 1 || true)"
  say "ANSWER ${q:-probe session query: the test did not run (no output)}"
  # The test skips itself without the address: a pass with a skip is not a query.
  queried=1
  if [ "$q" = "probe session query: go test exit 0" ] && grep -q -- '--- PASS: TestTheStoreMigratesAndAnswersQueries' "$query"; then queried=0; fi
  check_line="$(jq -r -s --arg n "$node" '[.[] | select(.event == "check_result" and ."ygg.node.id" == $n and (."ygg.result" | startswith("integration: ")))] | last | if . == null then "" else "attempt \(."ygg.attempt"): \(."ygg.result")" end' "$R/ledger.jsonl" 2>/dev/null || true)"
  say "ANSWER check integration, which asks the same database: ${check_line:-not reached (an earlier check failed, or the run ended before it)}"
  if [ -f "$loop" ]; then
    while IFS= read -r line; do say "ANSWER $line"; done < <(grep -E '^probe session (resolver( [a-z0-9]+)?|store after the loop): ' "$loop" || true)
    lost="$(grep -c -E '^probe session resolver [a-z0-9]+ at .*: (FAIL|slow)' "$loop" || true)"
    [ "$lost" -eq 0 ] || say "NOTE  $lost lookups failed or were slow; each is a line of $work/probe/${loop##*/}"
  fi
  db=no store=no
  if ok "lookup postgres" && ok "tcp postgres:5432" && [ "$queried" -eq 0 ]; then db=yes; fi
  if ok "lookup s3" && ok "tcp s3:8333" && ok "http s3:8333"; then store=yes; fi
  say "ANSWER the implementer's session reaches the database (name, connection and a query): $db; the store (name, connection and an HTTP answer): $store"
fi
say "NOTE  ygg run ended with exit $run_rc (0 done, 1 a node failed, 3 stopped, 5 done with tasks given up); its output is $work/run.txt"

echo
echo "probe-services: the folder is $work"
printf '%s\n' "${results[@]}" >"$work/report.txt"
echo "probe-services: the report is $work/report.txt"
if [ "$bad" -ne 0 ]; then echo "probe-services: the probe did not run"; exit 1; fi
echo "probe-services: the probe ran"
