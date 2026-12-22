#!/usr/bin/env bash
# Tests for ygg-smoke-starter.sh (product-starter-files SF-T09).   scripts/tests/ygg-smoke-starter.test.sh
# Stand-ins for ygg, make, docker, podman and curl record their calls and answer like a product that starts; a
# stand-in ygg-engine.sh and ygg-build.sh sit beside the script, as in the tree. FAKE_* switches break one thing.
# No engine, no network, no key: the "keys" are made-up strings that must never be printed. Example Studio only.
# SHARD=<name>[,<name>…] runs only that section; unset runs all. A selection matching nothing fails at the end.
# Sections: refusals healthy options down broken grouped fixtures.
# shellcheck disable=SC2329,SC2016 # check calls helpers by name; the $ in the patterns is literal
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# The whole test runs under env -i, with PATH, HOME and GOPATH in its own folder (hermetic.sh).
# shellcheck source-path=SCRIPTDIR source=hermetic.sh
. "$HERE/hermetic.sh"
HERMETIC_TOOLS="git python3" hermetic_enter "$@"
S="$HERE/.."
fail=0
SHARD_MATCHED=0
shard() { # NAME: true when SHARD is unset or names NAME; a match is recorded for the no-match failure at the end
  [ -z "${SHARD:-}" ] && return 0
  case ",$SHARD," in *",$1,"*) SHARD_MATCHED=1; return 0 ;; *) return 1 ;; esac
}
check() {
  local d="$1"; shift
  if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/out"; fi
}
has() { grep -q -F -- "$1" "$T/out"; }
hasnt() { ! grep -q -F -- "$1" "$T/out"; }
hasre() { grep -q -E -- "$1" "$T/out"; }
inlog() { grep -q -F -- "$1" "$C/calls"; }
notinlog() { ! grep -q -F -- "$1" "$C/calls"; }
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset YGG_ENGINE_CHECK

# The script under test, next to its stand-in ygg-engine.sh and ygg-build.sh, as in the tree.
TREE="$T/tree/scripts"
mkdir -p "$TREE/lib" "$TREE/testdata"
cp "$S/ygg-smoke-starter.sh" "$S/ygg-build-facts.sh" "$TREE/"
cp "$S/lib/ygg-leaf.sh" "$S/lib/ygg-home.sh" "$TREE/lib/"
cp -R "$S/testdata/starter" "$TREE/testdata/"
cat >"$TREE/ygg-engine.sh" <<'EOF'
#!/usr/bin/env bash
echo "engine $*" >>"$FAKE_CALLS"
[ "${FAKE_ENGINE_FAIL:-}" != 1 ] || { echo "ygg-engine: the engine socket /run/x is not there" >&2; exit 2; }
echo "export FAKE_ENGINE_LOADED=1"
EOF
cat >"$TREE/ygg-build.sh" <<'EOF'
#!/usr/bin/env bash
echo "ygg-build $*" >>"$FAKE_CALLS"
EOF
chmod +x "$TREE/ygg-engine.sh" "$TREE/ygg-build.sh"
SCRIPT="$TREE/ygg-smoke-starter.sh"

# A made-up yggdrasil umbrella: odin, and the three realms with the files the script copies or names.
U="$T/umbrella"
mkdir -p "$U/odin" "$U/helheim-go/templates/api/.devcontainer" "$U/midgard-react/templates/web/.devcontainer" \
  "$U/midgard-react/templates/web/node_modules/x" "$U/niflheim-local/templates/starter"
printf 'name: helheim-go\nversion: 0.3.0\n' >"$U/helheim-go/pack.yaml"
printf 'name: midgard-react\nversion: "0.2.0"\n' >"$U/midgard-react/pack.yaml"
printf 'name: niflheim-local\nversion: 0.1.0\ncompose_version: "2.40.3"\n' >"$U/niflheim-local/pack.yaml"
printf 'services: {}\n' >"$U/niflheim-local/templates/starter/compose.yaml.tmpl"
for l in helheim-go/templates/api midgard-react/templates/web; do
  printf 'FROM scratch\n' >"$U/$l/Containerfile"
  printf '{"image": "example@sha256:00"}\n' >"$U/$l/.devcontainer/devcontainer.json"
done

# The stand-ins, in a folder of the test that comes first on PATH.
B="$T/fakes"
mkdir -p "$B"
# ygg project init: checks the umbrella it is given, then writes the root files once; a second run writes nothing.
cat >"$B/ygg" <<'EOF'
#!/usr/bin/env bash
echo "ygg $*" >>"$FAKE_CALLS"
case "${1:-} ${2:-}" in
  "run resume"|"run approve"|"run reject"|"run retry"|"run review"|"run grade"|"run score"|"run record"|"run report"|"view status"|"view metrics"|"view board") v="$2"; shift 2; set -- "$v" "$@" ;;
  "project init") shift 2; set -- starter "$@" ;;
  "library pin") shift 2; set -- pin "$@" ;;
esac
[ "$1" = starter ] || exit 0
cfg='' u=''
shift
while [ $# -gt 0 ]; do case "$1" in --config) cfg="$2"; shift 2 ;; *) u="$1"; shift ;; esac; done
cp "$cfg" "$FAKE_STATE/factory.yaml"; cp "$u/umbrella.yaml" "$FAKE_STATE/umbrella.yaml"
for l in api web; do
  [ -f "$u/repos/$l/Containerfile" ] && git -C "$u/repos/$l" rev-parse -q --verify HEAD >/dev/null || { echo "ygg project init: repos/$l is no committed leaf" >&2; exit 1; }
done
[ -d "$u/repos/web/node_modules" ] && { echo "ygg project init: node_modules was copied" >&2; exit 1; }
[ "${FAKE_STARTER_FAIL:-}" != 1 ] || { echo "ygg project init: no runtime realm" >&2; exit 1; }
files="compose.yaml Makefile .env.example .gitignore .devcontainer/devcontainer.json"
if [ -f "$u/compose.yaml" ] && [ "${FAKE_NOT_IDEMPOTENT:-}" != 1 ]; then
  for f in $files; do echo "kept $f"; done; echo "nothing to write"; exit 0
fi
mkdir -p "$u/.devcontainer"
printf 'services:\n  web:\n    ports:\n      - "${HOST_PORT_3000:-3000}:3000"\n' >"$u/compose.yaml"
printf 'up:\n' >"$u/Makefile"
printf 'S3_ACCESS_KEY_ID=change-me\n' >"$u/.env.example"
if [ "${FAKE_NO_IGNORE:-}" = 1 ]; then printf '.data/\n' >"$u/.gitignore"; else printf '.env\n.data/\n' >"$u/.gitignore"; fi
printf '{}\n' >"$u/.devcontainer/devcontainer.json"
for f in $files; do echo "wrote $f"; done
EOF
# make: the rendered Makefile's targets, as SF-T04 made them, against the stand-in engine.
cat >"$B/make" <<'EOF'
#!/usr/bin/env bash
echo "make $* project=${COMPOSE_PROJECT_NAME:-} port=${HOST_PORT_3000:-unset}" >>"$FAKE_CALLS"
d=. ENGINE='' t=''
while [ $# -gt 0 ]; do
  case "$1" in -C) d="$2"; shift 2 ;; ENGINE=*) ENGINE="${1#ENGINE=}"; shift ;; -*) shift ;; *) t="$1"; shift ;; esac
done
cd "$d" || exit 2
case "$t" in
  .env) printf 'S3_ACCESS_KEY_ID=AKIAFAKEKEY\nS3_SECRET_ACCESS_KEY=FAKESECRET123\n' >.env; echo "wrote .env (S3_ACCESS_KEY_ID S3_SECRET_ACCESS_KEY)" ;;
  up)
    v="$("$ENGINE" compose version --short 2>/dev/null)"
    case "$v" in 2.40.[3-9] | 2.4[1-9].* | 5.*) ;; *)
      echo "make up needs Docker Compose 2.40.3 or later; $ENGINE compose is ${v:-missing}." >&2
      echo "make: *** [Makefile:20: compose-version] Error 1" >&2; exit 2 ;;
    esac
    echo "using $ENGINE compose $v"
    "$ENGINE" compose up -d --build || exit 2
    echo "web: http://localhost:${HOST_PORT_3000:-3000}" ;;
  ps) "$ENGINE" compose ps ;;
  down) "$ENGINE" compose down ;;
  *) exit 2 ;;
esac
EOF
# docker and podman: one script; the engine is the name it was called by. The state is a file per project.
cat >"$B/docker" <<'EOF'
#!/usr/bin/env bash
e="$(basename "$0")" p="${COMPOSE_PROJECT_NAME:-}"
echo "$e loaded=${FAKE_ENGINE_LOADED:-0} project=$p $*" >>"$FAKE_CALLS"
st="$FAKE_STATE/$p"
case "$1" in
  info) case " ${FAKE_DOWN:-} " in *" $e "*) echo "Cannot connect" >&2; exit 1 ;; esac ;;
  compose)
    case "$2" in
      version) v="${FAKE_COMPOSE_VERSION-2.40.3}"; [ -n "$v" ] || { echo "unknown command: compose" >&2; exit 1; }; printf '%s\n' "$v" ;;
      config)
        [ -f .env ] || { echo 'required variable S3_ACCESS_KEY_ID is missing a value: run make up, which writes .env' >&2; exit 1; }
        [ "${FAKE_CONFIG_BAD:-}" != 1 ] || { echo "services.web.ports: invalid" >&2; exit 1; }
        cat .env ;;
      up) : >"$st.vol"; echo "${HOST_PORT_3000:-3000}" >"$st.up" ;;
      ps)
        case " $* " in
          *" --format json "*)
            if [ "${FAKE_UNHEALTHY:-}" = 1 ]; then echo '{"Name":"x-postgres-1","Service":"postgres","State":"running","Health":"starting"}'
            elif [ "${FAKE_JSON_ARRAY:-}" = 1 ]; then echo '[{"Name":"x-postgres-1","State":"running","Health":"healthy"},{"Name":"x-api-1","State":"running","Health":""}]'
            else echo '{"Name":"x-postgres-1","Service":"postgres","State":"running","Health":"healthy"}'; echo '{"Name":"x-api-1","Service":"api","State":"running","Health":""}'; fi ;;
          *)
            if [ "${FAKE_UNHEALTHY:-}" = 1 ]; then echo "x-postgres-1  postgres  Up 2 seconds (health: starting)"
            elif [ "${FAKE_PODMAN_TABLE:-}" = 1 ]; then echo "x-postgres-1  postgres  Up 4 minutes"; echo "x-api-1  api  Up 4 minutes"
            else echo "x-postgres-1  postgres  Up 9 seconds (healthy)"; echo "x-api-1  api  Up 8 seconds"; fi ;;
        esac ;;
      down)
        rm -f -- "$st.up"
        case " $* " in *" -v "*) rm -f -- "$st.vol" ;; esac
        [ "${FAKE_DOWN_DROPS:-}" != 1 ] || rm -f -- "$st.vol" ;;
    esac ;;
  volume)
    case "$2" in
      ls) [ ! -f "$st.vol" ] || echo "${p}_postgres-data" ;;
    esac ;;
esac
exit 0
EOF
cp "$B/docker" "$B/podman"
# curl: answers the port of a project that is up.
cat >"$B/curl" <<'EOF'
#!/usr/bin/env bash
echo "curl $*" >>"$FAKE_CALLS"
o='' url=''
while [ $# -gt 0 ]; do case "$1" in -o) o="$2"; shift 2 ;; -w | --max-time) shift 2 ;; http*) url="$1"; shift ;; *) shift ;; esac; done
port="${url#http://127.0.0.1:}"; port="${port%%/*}"
body='{"status":"ok"}'
[ -z "${FAKE_BODY:-}" ] || body="$FAKE_BODY"
if grep -qx -- "$port" "$FAKE_STATE"/*.up 2>/dev/null; then
  printf '%s\n' "$body" >"$o"; printf '%s' "${FAKE_CODE:-200}"
else printf '000'; exit 7; fi
EOF
chmod +x "$B"/*

new_case() {
  C="$(mktemp -d "$T/case.XXXXXX")"
  mkdir -p "$C/it" "$C/state"
  : >"$C/calls"
  export FAKE_CALLS="$C/calls" FAKE_STATE="$C/state"
}
run() {
  hermetic_path_ok "$PATH" || { echo "FAIL the test's PATH leaves its folder: $PATH"; exit 3; }
  "$@" >"$T/out" 2>&1; rc=$?
}
export PATH="$B:$PATH" YGG_CMD="$B/ygg" YGG_SMOKE_WAIT=20
smoke() { run "$SCRIPT" --folder "$C/it" --yggdrasil "$U" --any-ygg "$@"; }
made() { [ -n "$(find "$C/it" -mindepth 1 -maxdepth 1)" ]; }
ports() { grep -oE '^make .*ENGINE=docker up project=.* port=[0-9]+' "$C/calls" | sed 's/.*port=//'; }

if shard refusals; then
# --- refusals, before anything is made ---
new_case; smoke --nope
check "an unknown option is refused (exit 2)" test "$rc" = 2
new_case; smoke --engine lxc
check "an engine other than docker, podman or both is refused (exit 2)" test "$rc" = 2
check "... naming the choices" has "docker|podman|both"
new_case; run "$SCRIPT" --folder "$C/it" --yggdrasil "$T/none" --any-ygg
check "a missing yggdrasil folder is refused with a message" bash -c '[ "$1" = 2 ] && grep -q "no folder" "$2"' _ "$rc" "$T/out"
mv "$U/niflheim-local/templates/starter" "$T/starter.kept"
new_case; smoke
check "a runtime realm without templates/starter is refused, naming it" bash -c '[ "$1" = 2 ] && grep -q "niflheim-local/templates/starter" "$2"' _ "$rc" "$T/out"
check "... and makes nothing and calls nothing" bash -c '! [ -s "$1" ] && [ -z "$(ls -A "$2")" ]' _ "$C/calls" "$C/it"
mv "$T/starter.kept" "$U/niflheim-local/templates/starter"
new_case; run "$SCRIPT" --folder "$C/it" --yggdrasil "$U"
check "a YGG_CMD of one file without build facts is refused (exit 2)" test "$rc" = 2
check "... and says why" has "no build facts"
check "... and makes nothing" bash -c '! [ -n "$(ls -A "$1")" ]' _ "$C/it"

fi

if shard healthy; then
# --- a run where everything works, on both engines ---
new_case; smoke
check "a healthy run on both engines exits 0" test "$rc" = 0
for c in "starter:" "idempotent:" "env-ignored:"; do check "PASS line: $c" has "PASS  $c"; done
for e in docker podman; do
  for c in compose-config up healthy healthz down-keeps-data; do check "PASS line: $e $c" has "PASS  $e $c:"; done
done
check "no FAIL line and no SKIP line" bash -c '! grep -qE "^(FAIL|SKIP)" "$1"' _ "$T/out"
check "the last line says every check passed" bash -c 'tail -n 1 "$1" | grep -q "every check passed"' _ "$T/out"
check "the compose version found is printed for each engine" bash -c 'grep -q "docker compose 2.40.3" "$1" && grep -q "podman compose 2.40.3" "$1"' _ "$T/out"
check "the version make up needs is printed, from the runtime pack" has "2.40.3 or later"
check "ygg project init is given the smoke's factory.yaml and the umbrella" bash -c 'grep -Eq "^ygg project init --config [^ ]+/factory.yaml [^ ]+/example-studio$" "$1"' _ "$C/calls"
check "ygg project init ran twice (the second run for idempotence)" test "$(grep -c '^ygg project init' "$C/calls")" = 2
check "the factory.yaml's realms.dir is the umbrella's folder of the realms" grep -qx "  dir: $U" "$C/state/factory.yaml"
check "the umbrella is Example Studio's" grep -q '^owner: example-studio$' "$C/state/umbrella.yaml"
check "the umbrella pins each realm at its pack's version" bash -c 'grep -A1 "realm: helheim-go" "$1" | grep -q "realm_version: 0.3.0" && grep -A1 "realm: midgard-react" "$1" | grep -q "realm_version: 0.2.0" && grep -q "^runtime_version: 0.1.0" "$1"' _ "$C/state/umbrella.yaml"
check "the web leaf consumes the api leaf" bash -c 'grep -A8 "^  repos/web:" "$1" | grep -q -- "- repos/api"' _ "$C/state/umbrella.yaml"
check "the umbrella holds no placeholder" bash -c '! grep -q "@VERSION" "$1"' _ "$C/state/umbrella.yaml"
check "make runs each target with ENGINE=docker and ENGINE=podman" bash -c 'for e in docker podman; do for t in .env up ps down; do grep -q "^make .*ENGINE=$e $t " "$1" || exit 1; done; done' _ "$C/calls"
check "the web port is a free port given as HOST_PORT_3000, never 3000" bash -c 'p="$(grep -oE "ENGINE=docker up project=[^ ]+ port=[0-9]+" "$1" | sed "s/.*port=//")"; [ -n "$p" ] && [ "$p" != 3000 ]' _ "$C/calls"
check "each engine runs its own compose project" bash -c 'grep -q "ENGINE=docker up project=smoke-starter-[0-9]*-docker " "$1" && grep -q "ENGINE=podman up project=smoke-starter-[0-9]*-podman " "$1"' _ "$C/calls"
check "/api/healthz is fetched through the web port" bash -c 'p="$(grep -oE "ENGINE=docker up project=[^ ]+ port=[0-9]+" "$1" | sed "s/.*port=//")"; grep -q "curl .*http://127.0.0.1:$p/api/healthz" "$1"' _ "$C/calls"
check "compose config runs after make .env, in each engine" bash -c 'for e in docker podman; do grep -q "^$e .* compose config" "$1" || exit 1; done' _ "$C/calls"
check "podman runs only after the engine environment is loaded" bash -c '! grep -q "^podman loaded=0" "$1" && grep -q "^podman loaded=1" "$1"' _ "$C/calls"
check "the engine environment is loaded for podman only" bash -c '[ "$(grep -c "^engine env --folder" "$1")" = 1 ] && ! grep -q "^docker loaded=1" "$1"' _ "$C/calls"
check "each project is taken down with its volumes and images at the end" bash -c 'for e in docker podman; do grep -Eq "^$e .*project=smoke-starter-[0-9]+-$e compose down -v --rmi local --remove-orphans" "$1" || exit 1; done' _ "$C/calls"
check "no named volume is left" bash -c '! ls "$1" | grep -q "\.vol$"' _ "$C/state"
check "the work folder is gone" bash -c '[ -z "$(ls -A "$1")" ]' _ "$C/it"
check "the keys are never printed (.env, compose config)" bash -c '! grep -q "FAKESECRET\|AKIAFAKEKEY" "$1"' _ "$T/out"
check "no ygg is built unless asked" notinlog "ygg-build"

fi

if shard options; then
# --- the options ---
new_case; smoke --engine docker
check "--engine docker: exit 0" test "$rc" = 0
check "--engine docker: podman is never called" notinlog "podman "
check "--engine docker: no engine environment is loaded" notinlog "engine env"
check "--engine docker: no podman line" hasnt "podman"
new_case; smoke --engine podman
check "--engine podman: exit 0, docker never called" bash -c '[ "$1" = 0 ] && ! grep -q "^docker " "$2"' _ "$rc" "$C/calls"
new_case; smoke --engine docker --build
check "--build builds ygg with ygg-build.sh from the umbrella, before ygg project init" bash -c 'grep -n "" "$1" | grep -E "ygg-build --yggdrasil $2\$|^[0-9]+:ygg project init" | head -n 1 | grep -q ygg-build' _ "$C/calls" "$U"

fi

if shard down; then
# --- engines that do not answer ---
new_case; FAKE_ENGINE_FAIL=1 smoke
check "podman's engine environment fails: a SKIP line with its reason" bash -c 'grep -q "^SKIP  podman: .*socket /run/x is not there" "$1"' _ "$T/out"
check "... and docker still runs and passes: exit 0" bash -c '[ "$1" = 0 ] && grep -q "PASS  docker healthz" "$2"' _ "$rc" "$T/out"
check "... and podman is never called" notinlog "podman "
new_case; FAKE_DOWN="docker podman" smoke
check "no engine answers: a SKIP line each" bash -c 'grep -q "^SKIP  docker" "$1" && grep -q "^SKIP  podman" "$1"' _ "$T/out"
check "no engine answers: a FAIL that no engine ran, exit 1" bash -c '[ "$1" = 1 ] && grep -q "^FAIL  engines: no engine ran" "$2"' _ "$rc" "$T/out"

fi

if shard broken; then
# --- one thing broken at a time ---
new_case; FAKE_COMPOSE_VERSION=2.29.1 smoke --engine docker
check "compose 2.29.1: make up fails with the version message, not a crash (exit 1)" bash -c '[ "$1" = 1 ] && grep -q "^FAIL  docker up: .*make up needs Docker Compose 2.40.3 or later; docker compose is 2.29.1" "$2"' _ "$rc" "$T/out"
check "compose 2.29.1: the version found is printed" has "docker compose 2.29.1"
check "compose 2.29.1: the checks after up are named as failed" bash -c 'for c in healthy healthz down-keeps-data; do grep -q "^FAIL  docker $c:" "$1" || exit 1; done' _ "$T/out"
check "compose 2.29.1: the project is still taken down" inlog "compose down -v --rmi local"
new_case; FAKE_COMPOSE_VERSION="" smoke --engine docker
check "no compose at all: make up fails with the version message" bash -c '[ "$1" = 1 ] && grep -q "^FAIL  docker up: .*needs Docker Compose" "$2" && grep -q "docker compose: none found" "$2"' _ "$rc" "$T/out"
new_case; FAKE_CONFIG_BAD=1 smoke --engine docker
check "a compose.yaml that compose refuses fails compose-config, with its message" bash -c '[ "$1" = 1 ] && grep -q "^FAIL  docker compose-config: .*services.web.ports: invalid" "$2"' _ "$rc" "$T/out"
new_case; FAKE_PODMAN_TABLE=1 smoke --engine docker
check "the Podman shape (table without '(healthy)', JSON healthy) passes healthy" has "PASS  docker healthy:"
new_case; FAKE_JSON_ARRAY=1 FAKE_PODMAN_TABLE=1 smoke --engine docker
check "compose ps --format json as one JSON array passes healthy" has "PASS  docker healthy:"
SECONDS=0; new_case; FAKE_UNHEALTHY=1 YGG_SMOKE_WAIT=2 smoke --engine docker; took=$SECONDS
check "a service that never gets healthy fails healthy (exit 1)" bash -c '[ "$1" = 1 ] && grep -q "^FAIL  docker healthy:" "$2"' _ "$rc" "$T/out"
check "... within the wait, not a hang" test "$took" -lt 30
new_case; FAKE_BODY='{"status":"database unavailable"}' smoke --engine docker
check "a healthz body that is not the contract's fails healthz" bash -c '[ "$1" = 1 ] && grep -q "^FAIL  docker healthz:" "$2"' _ "$rc" "$T/out"
new_case; FAKE_CODE=503 YGG_SMOKE_WAIT=2 smoke --engine docker
check "a healthz that answers 503 fails healthz, naming the code" bash -c '[ "$1" = 1 ] && grep -q "^FAIL  docker healthz: .*503" "$2"' _ "$rc" "$T/out"
new_case; FAKE_DOWN_DROPS=1 smoke --engine docker
check "a make down that drops the volumes fails down-keeps-data" bash -c '[ "$1" = 1 ] && grep -q "^FAIL  docker down-keeps-data:" "$2"' _ "$rc" "$T/out"
new_case; FAKE_NOT_IDEMPOTENT=1 smoke --engine docker
check "a second ygg project init that writes again fails idempotent" bash -c '[ "$1" = 1 ] && grep -q "^FAIL  idempotent:" "$2"' _ "$rc" "$T/out"
new_case; FAKE_NO_IGNORE=1 smoke --engine docker
check "a .gitignore without .env fails env-ignored" bash -c '[ "$1" = 1 ] && grep -q "^FAIL  env-ignored:" "$2"' _ "$rc" "$T/out"
new_case; FAKE_STARTER_FAIL=1 smoke
check "a ygg project init that fails: FAIL starter, with its message, exit 1" bash -c '[ "$1" = 1 ] && grep -q "^FAIL  starter:" "$2" && grep -q "no runtime realm" "$2"' _ "$rc" "$T/out"
check "... and no engine is tried" bash -c '! grep -qE "^(make|docker|podman) " "$1"' _ "$C/calls"
check "... and the work folder is gone" bash -c '[ -z "$(ls -A "$1")" ]' _ "$C/it"

fi

if shard grouped; then
# --- a grouped umbrella (realms/, engine/): realms.dir is <umbrella>/realms ---
# shellcheck source-path=SCRIPTDIR source=grouped-umbrella.sh
. "$HERE/grouped-umbrella.sh"
group_umbrella "$U" "$T/grouped"
new_case; run "$SCRIPT" --folder "$C/it" --yggdrasil "$T/grouped" --any-ygg --engine docker
check "grouped umbrella: exit 0" test "$rc" = 0
check "grouped umbrella: realms.dir is the realms folder" grep -qx "  dir: $T/grouped/realms" "$C/state/factory.yaml"

fi

if shard fixtures; then
# --- the fixtures ---
F="$S/testdata/starter"
check "the fixtures are Example Studio's" bash -c 'grep -q "example-studio" "$1/umbrella.yaml" && grep -qi "Example Studio" "$1/umbrella.yaml"' _ "$F"
check "the fixture umbrella has the Go leaf repos/api and the web leaf repos/web" bash -c 'grep -q "^  repos/api:" "$1" && grep -q "^  repos/web:" "$1" && grep -q "realm: helheim-go" "$1" && grep -q "realm: midgard-react" "$1" && grep -q "^runtime: niflheim-local" "$1"' _ "$F/umbrella.yaml"
check "the script never names hidden suites or a credentials file" bash -c '[ -f "$1" ] && ! grep -qi "hidden-suites\|factory.env\|huldra" "$1"' _ "$S/ygg-smoke-starter.sh"

fi

if [ -n "${SHARD:-}" ] && [ "$SHARD_MATCHED" -eq 0 ]; then echo "FAIL SHARD=$SHARD matches no section of this test"; fail=1; fi
hermetic_done
if [ "$fail" -ne 0 ]; then echo "ygg-smoke-starter.test: FAILED (the folder $T is left)"; exit 1; fi
rm -rf -- "$T"
echo "ygg-smoke-starter.test: ok"
