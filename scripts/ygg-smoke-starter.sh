#!/usr/bin/env bash
# The starter smoke (change product-starter-files, SF-T09): `ygg project init` renders a product's root files from the
# realms, and the product starts from them with `make up`, on Docker and on Podman (OU-WI-02, OU-WI-08).
#   ygg-smoke-starter.sh [--engine docker|podman|both] [--build] [--folder DIR] [--yggdrasil DIR] [--any-ygg]
# It makes a new umbrella of a made-up Example Studio in the client gallery's shape (testdata/starter/umbrella.yaml):
# a Go API leaf repos/api from helheim-go's templates/api, and a web leaf repos/web from midgard-react's templates/web
# that consumes it, on the runtime realm niflheim-local, each pinned at the version of its pack.yaml. The umbrella and
# each leaf are git repos with a commit. Then it prints PASS or FAIL for:
#   starter          `ygg project init` exits 0 and writes the root files (compose.yaml, Makefile, .env.example,
#                    .gitignore, .devcontainer/devcontainer.json);
#   idempotent       a second `ygg project init` says `nothing to write`;
#   env-ignored      git ignores .env in the umbrella, and not .env.example (OU-WI-08);
# and for each engine of --engine (default both), as `PASS  <engine> <check>: ...`:
#   compose-config   after `make .env`, `<engine> compose config` reads compose.yaml;
#   up               `make up` builds and starts the product (a compose older than the runtime pack's
#                    compose_version is a FAIL with the Makefile's message; the version found is printed first);
#   healthy          the health of the services is read from `compose ps --format json` (the `make ps` table text differs between Docker and Podman), within YGG_SMOKE_WAIT seconds (default 300) of make up;
#   healthz          GET /api/healthz through the web port answers 200 and the contract's body {"status":"ok"}
#                    (the web server forwards /api to the API: the B-193 seam), within the same wait;
#   down-keeps-data  `make down` exits 0 and the project's named volumes are still there.
# Each engine runs its own compose project, smoke-starter-<pid>-<engine> (COMPOSE_PROJECT_NAME), with the web port on
# a free host port (the rendered HOST_PORT_<port>), so it never meets a product that is running. An engine that does
# not answer is skipped with a SKIP line; with no engine run, the smoke fails. Podman runs only in the environment of
# ygg-engine.sh (DIR/factory.yaml names the engine; YGG_ENGINE_CHECK=0 skips it), never a bare podman on the root
# socket; a failed ygg-engine.sh skips Podman. Docker runs in the shell's own environment. Whatever the result, it
# takes each project down with its volumes and images, and removes its folder DIR/smoke-starter-<time>.*. It never
# prints .env or a key. --yggdrasil is the folder that holds odin and the realms (default: the yggdrasil folder beside
# this repo). The ygg is the one from PATH, or YGG_CMD, built from that odin (ygg-build.sh; --any-ygg skips the check);
# --build first runs ygg-build.sh --yggdrasil DIR. make up needs Docker Compose at the runtime pack's compose_version
# or later (podman-compose is refused): on Podman, Docker Compose must be Podman's compose provider. Needs git, make,
# curl, python3 and timeout. YGG_SMOKE_HOST is the address of the published port (default 127.0.0.1).
# Exit 0 every check passed, 1 a check failed or no engine ran, 2 refused before anything was made.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=lib/ygg-home.sh
. "$HERE/lib/ygg-home.sh"
# shellcheck source-path=SCRIPTDIR source=ygg-build-facts.sh
. "$HERE/ygg-build-facts.sh"
# shellcheck source-path=SCRIPTDIR source=lib/ygg-leaf.sh
. "$HERE/lib/ygg-leaf.sh"
dir="" umbrella="$(ygg_default_umbrella "$HERE")" engines=both build=0 any_ygg=0
usage() { echo "usage: ygg-smoke-starter.sh [--engine docker|podman|both] [--build] [--folder DIR] [--yggdrasil DIR] [--any-ygg]" >&2; exit 2; }
fail() { echo "smoke-starter: $*" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --engine) [ $# -ge 2 ] || usage; engines="$2"; shift 2 ;;
    --folder) [ $# -ge 2 ] || usage; dir="$2"; shift 2 ;;
    --yggdrasil) [ $# -ge 2 ] || usage; umbrella="$2"; shift 2 ;;
    --build) build=1; shift ;;
    --any-ygg) any_ygg=1; shift ;;
    *) usage ;;
  esac
done
dir="$(ygg_folder "$dir")" || exit 2
case "$engines" in docker | podman) ;; both) engines="docker podman" ;; *) usage ;; esac

umbrella="$(cd "$umbrella" 2>/dev/null && pwd)" || fail "no folder $umbrella (--yggdrasil)"
odin="$(ygg_leaf "$umbrella" odin)" api="$(ygg_leaf "$umbrella" helheim-go)" web="$(ygg_leaf "$umbrella" midgard-react)"
nifl="$(ygg_leaf "$umbrella" niflheim-local)"
realms_dir="$(dirname "$web")" # the folder of the realms: the umbrella, or its realms/
for f in "$odin" "$api/pack.yaml" "$api/templates/api/Containerfile" "$web/pack.yaml" "$web/templates/web/Containerfile" \
  "$nifl/pack.yaml" "$nifl/templates/starter"; do
  [ -e "$f" ] || fail "$f is missing; --yggdrasil must hold odin and the realms helheim-go, midgard-react and niflheim-local with the starter files (change product-starter-files)"
done
field() { sed -n "s/^$2:[[:space:]]*\"\{0,1\}\([^\"[:space:]]*\).*/\1/p" "$1/pack.yaml" | head -n 1; } # field REALM NAME
need="$(field "$nifl" compose_version)"
[ -n "$need" ] || fail "$nifl/pack.yaml names no compose_version"
for r in "$api" "$web" "$nifl"; do [ -n "$(field "$r" version)" ] || fail "$r/pack.yaml names no version"; done
for tool in git make curl python3 timeout; do command -v "$tool" >/dev/null 2>&1 || fail "$tool is not installed"; done
dir="$(cd "$dir" 2>/dev/null && pwd)" || fail "no folder $dir (--folder)"
if [ "$build" -eq 1 ]; then "$HERE/ygg-build.sh" --yggdrasil "$umbrella" || fail "ygg-build.sh failed, so ygg was not built"; fi
ygg_guard smoke-starter "$odin" "$any_ygg" 0 "${YGG_CMD:-}" || exit 2
ygg="${YGG_CMD:-ygg}"
data="$HERE/testdata/starter" host="${YGG_SMOKE_HOST:-127.0.0.1}" wait="${YGG_SMOKE_WAIT:-300}"

work="$(mktemp -d "$dir/smoke-starter-$(date +%Y%m%d-%H%M%S).XXXX")"
trap 'rm -rf -- "$work"' EXIT
trap 'exit 130' INT TERM
echo "smoke-starter: made $work"
U="$work/example-studio"
g() { git -C "$1" -c user.name=ygg -c user.email=ygg@example.invalid "${@:2}"; }
leaf() { # leaf PATH TEMPLATE: the leaf at U/PATH, a git repo of the template with one commit
  mkdir -p "$U/$1"
  cp -R "$2/." "$U/$1/"
  rm -rf -- "$U/$1/node_modules" "$U/$1/dist"
  git init -q -b main "$U/$1"
  g "$U/$1" add -A
  g "$U/$1" commit -q -m "the template of $1"
}
mkdir -p "$U"
git init -q -b main "$U"
sed -e "/^#/d" -e "s|\"@VERSION:helheim-go@\"|$(field "$api" version)|" -e "s|\"@VERSION:midgard-react@\"|$(field "$web" version)|" \
  -e "s|\"@VERSION:niflheim-local@\"|$(field "$nifl" version)|" "$data/umbrella.yaml" >"$U/umbrella.yaml"
g "$U" add umbrella.yaml
g "$U" commit -q -m "the umbrella of Example Studio"
leaf repos/api "$api/templates/api"
leaf repos/web "$web/templates/web"
sed "s|\"@REALMS_DIR@\"|$realms_dir|" "$data/factory.yaml" >"$work/factory.yaml"

set +e # a failed check is a FAIL line, not the end
bad=0
verdict() { # verdict RC LINE: PASS when RC is 0
  if [ "$1" -eq 0 ]; then echo "PASS  $2"; else echo "FAIL  $2"; bad=1; fi
}
starter() { eval "$ygg project init --config '$work/factory.yaml' '$U'"; }

out="$(starter 2>&1)"
rc=$?
printf '%s\n' "$out" | sed 's/^/  | /'
missing=""
for f in compose.yaml Makefile .env.example .gitignore .devcontainer/devcontainer.json; do [ -f "$U/$f" ] || missing="$missing $f"; done
[ -z "$missing" ] || [ "$rc" -ne 0 ] || rc=1
verdict "$rc" "starter: ygg project init exited $rc${missing:+ and did not write$missing}"
if [ "$rc" -ne 0 ]; then
  echo
  echo "smoke-starter: no engine was tried, since ygg project init failed"
  exit 1
fi
out="$(starter 2>&1)"
rc=$?
printf '%s\n' "$out" | grep -qx 'nothing to write' || rc=1
verdict "$rc" "idempotent: a second ygg project init says nothing to write ($(printf '%s\n' "$out" | grep -vcE '^(kept .*|nothing to write)$') lines of another kind)"
ignored() { g "$U" check-ignore -q .env && ! g "$U" check-ignore -q .env.example; }
ignored
verdict $? "env-ignored: git ignores .env in the umbrella, and not .env.example"

free_port() { python3 -I -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])'; }
mk() { make --no-print-directory -C "$U" ENGINE="$e" "$@"; }
healthy() { # healthy: compose ps --format json shows a healthy service, and none starting, unhealthy, exited, restarting or dead
  ps="$(mk ps 2>&1)"
  (cd "$U" && "$e" compose ps --format json 2>/dev/null) | python3 -I -c '
import json, sys
text = sys.stdin.read().strip()
try:
    try:
        data = json.loads(text)
    except ValueError:
        data = [json.loads(line) for line in text.splitlines() if line.strip()]
    if isinstance(data, dict):
        data = [data]
    health = [str(c.get("Health") or "") for c in data]
    state = [str(c.get("State") or "").lower() for c in data]
except Exception:
    sys.exit(1)
bad = any(h in ("starting", "unhealthy") for h in health) or any(s in ("exited", "restarting", "dead") for s in state)
sys.exit(0 if "healthy" in health and not bad else 1)
'
}
take_down() { # take_down: the project of engine e, with its volumes and the images it built; nothing of another project
  (cd "$U" && "$e" compose down -v --rmi local --remove-orphans) >/dev/null 2>&1
  for x in $("$e" ps -aq --filter "label=com.docker.compose.project=$proj" 2>/dev/null); do "$e" rm -f -v "$x"; done >/dev/null 2>&1
  for x in $("$e" volume ls -q --filter "label=com.docker.compose.project=$proj" 2>/dev/null); do "$e" volume rm -f "$x"; done >/dev/null 2>&1
}

# leg ENGINE: the checks of one engine, run in a subshell (its environment and its cleanup stay there). Exit 0 every
# check passed, 1 a check failed, 3 the engine was skipped.
leg() {
  e="$1" proj="smoke-starter-$$-$1" log="$work/log-$1" b=0
  mkdir -p "$log"
  trap 'exit 130' INT TERM
  if [ "$e" = podman ] && [ "${YGG_ENGINE_CHECK:-1}" = 1 ]; then
    env_out="$("$HERE/ygg-engine.sh" env --folder "$dir" 2>"$log/engine.err")" || { echo "SKIP  podman: $(tail -n 1 "$log/engine.err")"; exit 3; }
    eval "$env_out"
  fi
  timeout 20 "$e" info >/dev/null 2>&1 || { echo "SKIP  $e: the engine does not answer ($e info)"; exit 3; }
  export COMPOSE_PROJECT_NAME="$proj"
  trap take_down EXIT
  v="$(timeout 20 "$e" compose version --short 2>/dev/null)" found=": none found"
  [ -z "$v" ] || found=" $v"
  echo "NOTE  $e compose$found (make up needs Docker Compose $need or later)"
  var="$(grep -oE 'HOST_PORT_[0-9]+' "$U/compose.yaml" | head -n 1)" port="$(free_port)"
  [ -z "$var" ] || export "$var=$port"
  one() { verdict "$1" "$e $2"; [ "$1" -eq 0 ] || b=1; } # one RC LINE
  # .env first (make's own target), so that config can read the secrets; config's output holds them and is dropped.
  if mk .env >"$log/env.txt" 2>&1; then
    (cd "$U" && "$e" compose config -q) >/dev/null 2>"$log/config.err"
    rc=$?
    msg="$(grep -m 1 . "$log/config.err")"
  else rc=1 msg="make .env failed: $(tail -n 1 "$log/env.txt")"; fi
  one "$rc" "compose-config: $e compose config reads compose.yaml${msg:+ ($msg)}"
  t0=$SECONDS
  if ! mk up >"$log/up.txt" 2>&1; then
    one 1 "up: make up failed: $(grep -m 1 'needs Docker Compose' "$log/up.txt" || tail -n 1 "$log/up.txt")"
    tail -n 20 "$log/up.txt" | sed 's/^/  | /'
    for c in healthy healthz down-keeps-data; do one 1 "$c: not run, since make up failed"; done
    exit 1
  fi
  one 0 "up: make up built and started the product (web on port $port)"
  rc=1
  while :; do
    if healthy; then rc=0; break; fi
    [ $((SECONDS - t0)) -lt "$wait" ] || break
    sleep 2
  done
  one "$rc" "healthy: compose ps --format json shows the services healthy ($((SECONDS - t0)) s after make up; the wait is $wait s)"
  [ "$rc" -eq 0 ] || printf '%s\n' "$ps" | sed 's/^/  | /'
  code="" body=""
  if [ -z "$var" ]; then
    one 1 "healthz: compose.yaml publishes no port as HOST_PORT_<port>"
  else
    while :; do
      code="$(curl -s -o "$log/healthz" -w '%{http_code}' --max-time 10 "http://$host:$port/api/healthz" 2>/dev/null)"
      [ "$code" != 200 ] && [ $((SECONDS - t0)) -lt "$wait" ] || break
      sleep 2
    done
    body="$(cat "$log/healthz" 2>/dev/null)"
    rc=1
    [ "$code" != 200 ] || [ "$body" != '{"status":"ok"}' ] || rc=0
    one "$rc" "healthz: GET /api/healthz through the web port $port answered ${code:-nothing}, body ${body:-empty} (want 200, {\"status\":\"ok\"})"
  fi
  mk down >"$log/down.txt" 2>&1
  rc=$?
  n="$("$e" volume ls -q --filter "label=com.docker.compose.project=$proj" 2>/dev/null | grep -c .)"
  ok=1
  [ "$rc" -ne 0 ] || [ "$n" -eq 0 ] || ok=0
  one "$ok" "down-keeps-data: make down exited $rc and the project's named volumes are still there ($n)"
  exit "$b"
}

ran=0
for e in $engines; do
  (leg "$e")
  case $? in
    0) ran=$((ran + 1)) ;;
    3) ;;
    *) ran=$((ran + 1)) bad=1 ;;
  esac
done
[ "$ran" -gt 0 ] || verdict 1 "engines: no engine ran ($engines)"
echo
if [ "$bad" -ne 0 ]; then echo "smoke-starter: a check failed"; exit 1; fi
echo "smoke-starter: every check passed"
