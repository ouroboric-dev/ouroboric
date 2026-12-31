#!/usr/bin/env bash
# Tests for beads.sh and its image recipe in scripts/beads/.   scripts/tests/beads.test.sh
# Fakes stand in for every tool that could reach something real: ygg-engine.sh (YGG_ENGINE_SH) runs the fake podman;
# ssh-agent, ssh-add, ssh-keygen, gh, systemctl, git, curl and ps are fakes in the test's bin folder. The whole test runs
# under env -i (hermetic.sh): no container, network, key or agent is ever touched. The fake key holds a canary text, so a
# case can check that it is never read. A case that needs a terminal runs under a pseudo-terminal (tty.py) that types the answers.
# Each check is a condition string run by eval: $rc and the helpers are read there, so the linter cannot see them used.
# shellcheck disable=SC2016,SC2034,SC2329
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
YGG_SCRIPTS_FROM="$HERE/.." # the umbrella's scripts folder
# shellcheck source-path=SCRIPTDIR/.. source=yggdrasil-scripts.sh
. "$HERE/../yggdrasil-scripts.sh" # sets YGG_SCRIPTS: the helpers moved to yggdrasil (B-541, B-567)
HERMETIC_PASS="${HERMETIC_PASS:+$HERMETIC_PASS }YGG_SCRIPTS" # the second, env -i run finds the helpers where the first did
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YGG_SCRIPTS/tests/hermetic.sh"
HERMETIC_TOOLS="python3 jq" hermetic_enter "$@"
S="$(cd "$HERE/.." && pwd)"
B="$S/beads.sh"
RECIPE="$S/beads"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { # NAME CONDITION
  if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/out"; fi
}
run() { "$@" >"$T/out" 2>"$T/err" </dev/null; rc=$?; cat "$T/err" >>"$T/out"; }
tty() { local a="$1"; shift; python3 -I "$T/tty.py" "$a" "$@" >"$T/out" 2>&1; rc=$?; } # tty ANSWERS CMD...: on a pseudo-terminal
has() { grep -q -F -- "$1" "$T/out"; }
logged() { grep -q -F -- "$1" "$T/log/podman" 2>/dev/null; }
runs() { cat "$T/log/podman" 2>/dev/null | grep -c '^run ' || true; }            # containers the script started
verbs() { awk '{print $2}' "$T/log/program" 2>/dev/null | paste -sd, -; }         # the commands of bifrost-beads, in order
call() { awk -v c="$1" '$2 == c' "$T/log/program" 2>/dev/null; }                 # the calls of one of them
plogged() { grep -q -F -- "$1" "$T/log/program" 2>/dev/null; }
quiet() { [ "$(runs)" -eq 0 ] && no_log program; }                                # nothing of the tracker ran
marked() { [ -e "$T/st/not-sent" ]; }                                             # the program's mark
nth() { grep '^run ' "$T/log/podman" | sed -n "$1p"; }                           # the Nth of them
no_log() { [ ! -s "$T/log/$1" ]; }
agent() { echo "$1" >"$T/st/agent"; rm -f "$T/ssh/agent.sock"; [ "$1" = off ] || mksock "$T/ssh/agent.sock"; } # off|empty|ready|other|two
mksock() { python3 -I -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$1"; }
fresh() { # a machine that is set up, with empty logs
  rm -rf "$T/log" "$T/st" "$T/ssh" "$T/data" "$T/home/.config"; mkdir -p "$T/log" "$T/st" "$T/ssh" "$T/data/.beads"
  printf '{\n  "dolt_mode": "embedded"\n}\n' >"$T/data/.beads/metadata.json"
  echo PRIVATE-CANARY >"$T/ssh/deploy"; echo "ssh-ed25519 AAAA c" >"$T/ssh/deploy.pub"
  touch "$T/st/image" "$T/st/registered"; echo sha-new >"$T/st/current"; agent ready
}
bare() { fresh; rm -rf "$T/ssh" "$T/data" "$T/st/image" "$T/st/current" "$T/st/registered"; echo off >"$T/st/agent"; }   # nothing is there

export FAKE_T="$T" BIFROST_BEADS_CMD="$T/bifrost" YGG_ENGINE_SH="$T/engine.sh" TRACKER_CONFIG="$T/beads.json" TMPDIR="$T/tmp"
mkdir -p "$T/tmp"
cat >"$T/beads.json" <<EOT
{"repository": "acme/tracker", "key": "$T/ssh/deploy", "socket": "$T/ssh/agent.sock", "data": "$T/data", "port": 8931, "actor": "tester"}
EOT
cat >"$T/tty.py" <<'FAKE'
import os, pty, sys
pid, fd = pty.fork()
if pid == 0:
    os.execvp(sys.argv[2], sys.argv[2:])
if sys.argv[1]:
    os.write(fd, sys.argv[1].encode())
while True:
    try:
        b = os.read(fd, 4096)
    except OSError:
        break
    if not b:
        break
    sys.stdout.buffer.write(b.replace(b"\r\n", b"\n"))
sys.stdout.flush()
sys.exit(os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1]))
FAKE
cat >"$T/engine.sh" <<'FAKE'
#!/bin/bash
[ ! -e "$FAKE_T/st/engine-down" ] && [ -z "$FAKE_ENGINE_DOWN" ] || { echo "ygg-engine: the engine socket is not there" >&2; exit 2; }
case "$1" in check) exit 0 ;; run) ;; *) exit 64 ;; esac
[ "$2" = -- ] || exit 64
case "$3" in
  podman) shift 3; exec "$FAKE_T/podman" "$@" ;;
  "$FAKE_T/bifrost") shift 2; CONTAINER_HOST=unix:///fake exec "$@" ;;
  *) exit 64 ;;
esac
FAKE
cat >"$T/podman" <<'FAKE'
#!/bin/bash
st="$FAKE_T/st"
echo "$*" >>"$FAKE_T/log/podman"
case "$1 $2" in
  "image exists") [ -e "$st/image" ] ;;
  "tag "*) [ -z "$FAKE_TAG_FAILS" ] && [ -e "$st/image" ] && echo sha-new >"$st/current" ;;
  "image inspect") case "$5" in *:current) cat "$st/current" 2>/dev/null ;; *) [ -e "$st/image" ] && echo sha-new ;; esac ;;
  "network exists") [ -e "$st/network" ] ;;
  "network create") touch "$st/network" ;;
  "network inspect") echo "${FAKE_INTERNAL:-true}" ;;
  "container ls") [ ! -e "$st/dash" ] || echo ouroboric-beads-dashboard ;;
  "container port") echo 127.0.0.1:8931 ;;
  "container inspect") echo PATH=/usr/bin; [ "$(cat "$st/dash")" != ro ] || echo SCOTTY_READ_ONLY=1 ;;
  "stop "*) rm -f "$st/dash" ;;
  "build "*) [ -z "$FAKE_BUILD_FAILS" ] || exit 1; touch "$st/image" ;;
  "run -d") [ -z "$FAKE_DASH_FAILS" ] || { echo "Error: address already in use" >&2; exit 126; }; case "$*" in *SCOTTY_READ_ONLY=1*) echo ro >"$st/dash" ;; *) echo rw >"$st/dash" ;; esac ;;
  *) echo "fake podman: unexpected $*" >&2; exit 65 ;;
esac
FAKE
cat >"$T/bifrost" <<'FAKE'
#!/bin/bash
# What bifrost-beads does for the script, as far as the script can see it: the marks and the times are in $FAKE_T/st.
# It refuses what the program refuses, with exit 120: a command or a flag it does not know, a sync step of bd, a data
# folder in a repository and a missing image.
st="$FAKE_T/st"
if [ "$1" = version ]; then echo "bifrost-beads ${FAKE_VERSION:-2}"; exit 0; fi
echo "$([ -n "${CONTAINER_HOST:-}" ] && echo engine || echo direct) $*" >>"$FAKE_T/log/program"
refuse() { echo "bifrost-beads: $1" >&2; exit 120; }
cmd="$1"; shift
case "$cmd" in bd | sync | bootstrap | status | mark) ;; *) refuse "the commands are bd, sync, bootstrap, status, mark and version" ;; esac
changes="" hold="" release="" scope="" image=""
while [ $# -gt 0 ]; do
  case "$cmd $1" in
    *" --scope") scope="$2"; shift 2 ;;
    *" --set") case "$2" in image=*) image=1 ;; esac; shift 2 ;;
    "bd --wait" | "bd --limit" | "sync --wait") [[ "$2" =~ ^[0-9]+$ ]] || refuse "invalid value for flag $1"; shift 2 ;;
    "bd --changes") changes=1; shift ;; "mark --hold") hold=1; shift ;; "mark --release") release=1; shift ;;
    *" --") shift; break ;; *) refuse "flag provided but not defined: ${1#-}" ;;
  esac
done
d="$scope"
while [ -n "$d" ] && [ "$d" != / ]; do [ ! -e "$d/.git" ] || refuse "the scope folder lies in a repository"; d="$(dirname "$d")"; done
case "$cmd" in bd | sync | bootstrap) [ -n "$image" ] || refuse "the setting image is missing"; [ -e "$st/image" ] || refuse "the image is missing" ;; esac
case "$cmd" in
  bd)
    words="$*"
    while case "$words" in -*) true ;; *) false ;; esac; do words="${words#* }"; done
    case "$words " in "sync "* | "federation "* | "dolt push "* | "dolt pull "* | "dolt remote reset-data "*) refuse "it runs outside the lock here; use bifrost-beads sync" ;;
      "bootstrap "*) refuse "bootstrap runs outside the lock here; use bifrost-beads bootstrap" ;; esac
    [ -z "$FAKE_START_FAILS" ] || { echo "Error: no container" >&2; exit "$FAKE_START_FAILS"; }
    [ -z "$changes" ] || touch "$st/not-sent"
    [ -z "$FAKE_DROPS" ] || { touch "$st/engine-down"; echo "Error: unexpected EOF" >&2; exit "$FAKE_DROPS"; }
    [ -z "${FAKE_ENDED:-}" ] || exit "$FAKE_ENDED"
    echo "bd says hello"; [ -z "${FAKE_READ_STDIN:-}" ] || cat; exit "${FAKE_BD_RC:-0}" ;;
  sync)
    [ -z "$FAKE_REFUSED" ] || refuse "$FAKE_REFUSED"
    [ -z "${FAKE_NOTICE:-}" ] || echo "$FAKE_NOTICE" >&2
    [ -z "$FAKE_SYNC" ] || { echo "not synced: $FAKE_SYNC" >&2; exit 1; }
    rm -f "$st/not-sent"; echo 2026-01-02T03:04:05Z >"$st/last-sync" ;;
  status)
    u=no; [ ! -e "$st/not-sent" ] || u=yes
    [ ! -e "$st/held" ] || { [ "$u" = yes ] && u="yes, and held" || u="held, edits may be unsent"; }
    echo "last pull: never"; echo "last sync: $(cat "$st/last-sync" 2>/dev/null || echo never)"; echo "unsent change: $u" ;;
  mark)
    [ -z "$FAKE_MARK_FAILS" ] || refuse "the mark cannot be made"
    if [ -n "$hold" ]; then touch "$st/held"
    elif [ -n "$release" ]; then [ ! -e "$st/held" ] || { touch "$st/not-sent"; rm "$st/held"; }
    elif [ -z "${FAKE_MARK_LOST:-}" ]; then [ ! -e "$scope/not-sent" ] || touch "$st/old-was-there"; touch "$st/not-sent"; fi ;;
  bootstrap)
    [ -z "$FAKE_BOOT_FAILS" ] || { echo "bifrost-beads: the engine stopped bootstrap at its limit of 10 minutes, and the scope folder is as it was" >&2; exit 1; }
    mkdir -p "$scope/.beads"; touch "$scope/.beads/metadata.json"; echo 2026-01-02T03:04:05Z >"$st/last-sync" ;;
esac
FAKE
cat >"$T/bin/ssh-add" <<'FAKE'
#!/bin/bash
echo "[$SSH_AUTH_SOCK] $*" >>"$FAKE_T/log/ssh-add"
if [ "$1" = -l ]; then
  case "$(cat "$FAKE_T/st/agent")" in
    off) exit 2 ;;
    empty) echo "The agent has no identities."; exit 1 ;;
    ready) echo "256 SHA256:deploy c (ED25519)" ;;
    other) echo "256 SHA256:personal c (ED25519)" ;;
    two) echo "256 SHA256:deploy c (ED25519)"; echo "256 SHA256:personal c (ED25519)" ;;
  esac
  exit 0
fi
[ -z "$FAKE_ADD_FAILS" ] || exit 1
echo ready >"$FAKE_T/st/agent"
FAKE
cat >"$T/bin/ssh-agent" <<'FAKE'
#!/bin/bash
echo "$*" >>"$FAKE_T/log/ssh-agent"
case "$1" in
  -s) shift; [ "$1" = -a ] || exit 64
    [ ! -e "$2" ] || { echo "bind: Address already in use" >&2; exit 1; }
    python3 -I -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$2"
    echo empty >"$FAKE_T/st/agent"; echo "SSH_AUTH_SOCK=$2; export SSH_AUTH_SOCK;"; echo "SSH_AGENT_PID=4242; export SSH_AGENT_PID;" ;;
  -k) echo off >"$FAKE_T/st/agent"; rm -f "$SSH_AUTH_SOCK" ;;
  *) echo "setenv SSH_AGENT_PID 4242;" ;; # without -s, a csh login shell gets csh lines
esac
FAKE
cat >"$T/bin/ssh-keygen" <<'FAKE'
#!/bin/bash
echo "$*" >>"$FAKE_T/log/ssh-keygen"
if [ "$1" = -lf ]; then echo "256 SHA256:deploy c (ED25519)"; exit 0; fi
while [ $# -gt 0 ]; do [ "$1" != -f ] || k="$2"; shift; done
echo PRIVATE-CANARY >"$k"; echo "ssh-ed25519 AAAA c" >"$k.pub"
FAKE
cat >"$T/bin/gh" <<'FAKE'
#!/bin/bash
echo "$* token=${GH_TOKEN:-}${GITHUB_TOKEN:-}" >>"$FAKE_T/log/gh"; touch "$FAKE_T/st/registered"
FAKE
cat >"$T/bin/systemctl" <<'FAKE'
#!/bin/bash
echo "$*" >>"$FAKE_T/log/systemctl"
case "$2" in
  show-environment) [ -z "$FAKE_NO_SYSTEMD" ] ;;
  is-active) [ -e "$FAKE_T/st/unit-active" ] ;;
  start | restart) touch "$FAKE_T/st/unit-active"; echo empty >"$FAKE_T/st/agent"
    python3 -I -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$FAKE_T/ssh/agent.sock" ;;
  stop) rm -f "$FAKE_T/st/unit-active"; echo off >"$FAKE_T/st/agent" ;;
esac
FAKE
cat >"$T/bin/git" <<'FAKE'
#!/bin/bash
echo "$* sock=$SSH_AUTH_SOCK ssh=$GIT_SSH_COMMAND" >>"$FAKE_T/log/git"
case "$*" in
  *ls-remote*)
    [ -z "$FAKE_LS" ] || { echo "$FAKE_LS" >&2; exit 128; }
    [ -e "$FAKE_T/st/registered" ] || { echo "git@github.com: Permission denied (publickey)." >&2; exit 128; }
    [ -n "$FAKE_NO_TRACKER" ] || printf 'abc\trefs/dolt/data\n' ;;
  *"rev-parse HEAD"*) echo "${FAKE_COMMIT:-ab2fd9648d78c595399ba8caf023b6624899594d}" ;;
  *--git-common-dir*) exit 1 ;;
esac
FAKE
cat >"$T/bin/ps" <<'FAKE'
#!/bin/bash
[ -z "$FAKE_PID_REUSED" ] || { echo "/usr/bin/something-else"; exit 0; }
echo "ssh-agent -a $FAKE_T/ssh/agent.sock"
FAKE
cat >"$T/bin/curl" <<'FAKE'
#!/bin/bash
echo "$*" >>"$FAKE_T/log/curl"; cat "$FAKE_T/meta.json"
FAKE
chmod +x "$T/engine.sh" "$T/podman" "$T/bifrost" "$T/bin/"{ssh-add,ssh-agent,ssh-keygen,gh,systemctl,git,ps,curl}

echo "== the agent gate"
for a in off empty; do
  for c in "list" "create x" "sync" "dashboard start" "some-unknown-command"; do
    fresh; agent "$a"
    # shellcheck disable=SC2086 # the words of the command
    run "$B" $c
    check "agent $a: '$c' refuses with exit 3, the start command, and no container" '[ $rc -eq 3 ] && has "beads.sh agent start" && quiet'
  done
done
for a in other two; do
  fresh; agent "$a"; run "$B" list
  check "an agent that holds $a key(s) than the deploy key alone is refused" '[ $rc -eq 3 ] && has "only the deploy key" && quiet'
done
fresh; rm "$T/ssh/deploy.pub"; run "$B" list
check "without the public key the loaded key cannot be checked, so it refuses" '[ $rc -eq 3 ] && has "deploy.pub" && quiet'
fresh; agent off; tty $'n\n' "$B" list
check "on a terminal it asks; no refuses with exit 3 and starts nothing" '[ $rc -eq 3 ] && has "[y/N]" && has "agent start" && no_log ssh-agent && quiet'
fresh; agent off; tty $'y\n' "$B" list
check "on a terminal yes starts the agent, loads the key and goes on" '[ $rc -eq 0 ] && grep -qx -- "-s -a $T/ssh/agent.sock" "$T/log/ssh-agent" && grep -qxF "[$T/ssh/agent.sock] $T/ssh/deploy" "$T/log/ssh-add" && has "bd says hello" && [ "$(verbs)" = bd ]'
fresh; agent empty; tty $'y\n' "$B" list
check "an agent that runs with no key gets the key only" '[ $rc -eq 0 ] && no_log ssh-agent && [ "$(verbs)" = bd ]'
fresh; agent off; export FAKE_ADD_FAILS=1; tty $'y\n' "$B" list; unset FAKE_ADD_FAILS
check "a passphrase that fails starts no container" '[ $rc -ne 0 ] && quiet'
fresh; agent off; mksock "$T/ssh/agent.sock"; echo 4242 >"$T/ssh/agent.sock.pid"; tty $'y\n' "$B" list
check "a stale socket left by a reboot is replaced" '[ $rc -eq 0 ] && [ "$(verbs)" = bd ]'
fresh; agent off; mksock "$T/ssh/agent.sock"; tty $'y\n' "$B" list
check "a socket that this script did not make is never removed" '[ $rc -ne 0 ] && [ -S "$T/ssh/agent.sock" ] && has "did not make" && quiet'
mkdir -p "$T/few"; for x in bash dirname basename readlink timeout jq git sha256sum cut cat sed awk grep; do ln -sf "$(command -v $x)" "$T/few/$x"; done
fresh; run env PATH="$T/few" "$B" list
check "a missing ssh-add is named, not taken for an agent that is off" '[ $rc -eq 1 ] && has "ssh-add is not installed" && ! has "not running"'
rm "$T/few/jq"; run env PATH="$T/few" "$B" list
check "a missing jq is named, not taken for a bad config" '[ $rc -eq 2 ] && has "jq is not installed"'
fresh; agent off; echo keep >"$T/ssh/agent.sock"; tty $'y\n' "$B" list
check "a socket path that is another file is never removed" '[ $rc -ne 0 ] && [ "$(cat "$T/ssh/agent.sock")" = keep ]'

echo "== bd: reading and changing"
for c in list show ready blocked search query count graph children history diff stale stats types statuses where info version help prime export duplicates memories recall lint \
  "comments x" "dep tree x" "dep list x" "dep cycles" "label list x" "label list-all" "config get x" "config list" "conflicts list" "conflicts show" "epic status" "dolt remote list" "kv get x" "dep cycles --json" "graph check" "conflicts show x" \
  "doctor" "doctor --check pollution" "doctor --check=pollution --json" "doctor --deep -v" "--json list" "-q ready" "ready --json -n 5" "ready --label=x --explain" "duplicates --json" "comments list" "comments --json x" "comments x --local-time" \
  "create --help" "update --help" "close -h" "dep add --help" "create -h" "ready --claim --help" "--json create --help"; do
  fresh
  # shellcheck disable=SC2086 # the words of the command
  run "$B" $c
  check "'$c' reads: bifrost-beads bd once, with no --changes and no sync" '[ $rc -eq 0 ] && [ "$(verbs)" = bd ] && ! plogged " --changes" && [ "$(runs)" -eq 0 ] && ! marked'
done
for c in "create x" "update x" "close x" "comments add x" "dep add a b" "label add x y" "config set a b" "conflicts resolve --all" "ready --claim" "ready --json --claim=true" "ready --unknown-flag" \
  "doctor --fix" "doctor --fix=true" "doctor --fix-child-parent" "doctor --check=pollution --clean" "doctor --check pollution --clean --yes" "doctor -y" "doctor -i" "doctor --unknown-flag" \
  "duplicates --auto-merge" "duplicates --dry-run --auto-merge" "comments --json add x y" "comments -q add x y" "comments --actor me add x y" "--json comments add x y" "comments x add" \
  "config --json set a b" "config set-many a=b" "config unset a" "config apply" "conflicts --json resolve x" "dep --blocks a list" "dep --json add a b" "label --json add x y" "label propagate x y" "epic close-eligible" "kv set a b" "kv clear a" \
  "dolt set a b" "dolt remote add a b" "dolt remote --json remove a" "dolt start --force" "dolt clean-databases" "orphans --fix" "preflight --fix" "dolt commit" \
  "never-heard-of" "--actor list create" "import -"; do
  fresh
  # shellcheck disable=SC2086 # the words of the command
  run "$B" $c
  check "'$c' changes: bifrost-beads bd with --changes, then bifrost-beads sync" '[ $rc -eq 0 ] && [ "$(verbs)" = bd,sync ] && call bd | grep -q -- " --changes " && [ "$(runs)" -eq 0 ] && ! marked'
done
fresh; TRACKER_NO_SYNC=1 run "$B" create x
check "TRACKER_NO_SYNC=1 leaves the sync to you, and status says so" '[ "$(verbs)" = bd ] && [ $rc -eq 0 ] && run "$B" status && has "not sent"'
echo "== bd runs through bifrost-beads"
URL=git+ssh://git@github.com/acme/tracker.git
settings() { # LINE: the settings of the sync container, made from the script's own
  local s
  for s in "--scope $T/data " "--set run=container " "--set image=localhost/ouroboric-beads:bd1.4.2-" "--set name=ouroboric-beads " "--set actor=tester " \
    "--set socket=$T/ssh/agent.sock " "--set remote=$URL " "--set fingerprint=SHA256:deploy"; do
    case "$1" in *"$s"*) ;; *) return 1 ;; esac
  done
}
fresh; run "$B" create x y
check "bd runs through bifrost-beads: in the engine's environment, with the script's settings and bd's arguments after --" 'settings "$(call bd)" && settings "$(call sync)" && call bd | grep -q "^engine " && call sync | grep -q "^engine " && call bd | grep -q " -- create x y$"'
check "the script starts no bd container of its own: its one run is the dashboard's" '[ "$(grep -cE "(pm|podman) run " "$B")" -eq 1 ] && grep -qE "pm run -d .*--name \"\\\$DASH\"" "$B" && ! grep -q -- "--entrypoint bd" "$B"'
# The settings of git, ssh, bd and Dolt that a container with bd takes: the dashboard's here, the others are the program's.
BDENV="-e GIT_DIR=/dev/null -e BD_NO_HOOKS=1 -e BD_DISABLE_METRICS=1 -e DOLT_METRICS_DISABLED=1"
BDENV="$BDENV -e GIT_CONFIG_COUNT=1 -e GIT_CONFIG_KEY_0=core.hooksPath -e GIT_CONFIG_VALUE_0=/dev/null"
BDENV="$BDENV -e GIT_CONFIG_GLOBAL=/dev/null -e GIT_CONFIG_NOSYSTEM=1 -e GIT_ALLOW_PROTOCOL=ssh"
BDENV="$BDENV -e GIT_SSH_COMMAND=ssh -F /etc/ssh/ssh_config.d/00-ouroboric.conf -e DOLT_SSH_COMMAND=/bin/false"
fresh; run "$B" dashboard start
check "the dashboard runs bd, so it has the settings" '[ "$(runs)" -eq 1 ] && logged " $BDENV "'
check "the dashboard has no time limit" 'logged "run -d" && ! grep "^run -d" "$T/log/podman" | grep -q -- --timeout'
# The ssh settings that the containers name are the image's own file, and it is whole: -F reads no other.
check "the image puts its ssh settings where the containers look" 'grep -qx "COPY ssh_config /etc/ssh/ssh_config.d/00-ouroboric.conf" "$RECIPE/Containerfile"'
check "those settings are whole" '! grep -qi "^ *include" "$RECIPE/ssh_config" && [ "$(grep -cxE "  (StrictHostKeyChecking yes|GlobalKnownHostsFile /etc/ssh/ssh_known_hosts|UserKnownHostsFile /dev/null|ControlMaster auto|ControlPersist 60)" "$RECIPE/ssh_config")" -eq 5 ]'
fresh; BEADS_ACTOR=me run "$B" list
check "BEADS_ACTOR wins over the config" 'call bd | grep -q -- "--set actor=me "'
fresh; FAKE_READ_STDIN=1 bash -c 'echo piped-text | "$1" create x --body-file -' _ "$B" >"$T/out" 2>&1
check "a dash passes standard input on" 'has piped-text'
fresh; FAKE_BD_RC=7 run "$B" list
check "a reading command keeps its exit code" '[ $rc -eq 7 ]'
fresh; FAKE_BD_RC=7 FAKE_SYNC="the pull failed: no route" run "$B" create x
check "a failed sync never hides the command's own exit code" '[ $rc -eq 7 ] && [ "$(grep -c "^NOT SYNCED:" "$T/err")" -eq 1 ]'
fresh; FAKE_SYNC="the pull failed: no route to host" run "$B" create x
check "a sync that exits 1: exit 0 of the command, one NOT SYNCED line with the reason and what to do" '[ $rc -eq 0 ] && [ "$(grep -c "" "$T/err")" -eq 1 ] && grep -q "^NOT SYNCED: the pull failed: no route to host; your changes are safe on this machine; run: .*beads.sh sync$" "$T/err" && marked'
fresh; FAKE_REFUSED="nothing is synced: .beads/redirect is there; a person can change or remove it" run "$B" create x
check "a sync that is refused: one NOT SYNCED line that says it did not run, and the command's own exit code" '[ $rc -eq 0 ] && [ "$(grep -c "" "$T/err")" -eq 1 ] && grep -q "^NOT SYNCED: the sync did not run: nothing is synced: .beads/redirect is there; .*; your changes are safe on this machine" "$T/err"'
fresh; FAKE_REFUSED="the image is missing" run "$B" sync
check "sync itself fails with exit 1 then" '[ $rc -eq 1 ] && grep -q "^NOT SYNCED: the sync did not run: the image is missing" "$T/err"'
fresh; FAKE_SYNC="this machine's copy and the tracker's disagree, so a person must decide: merge conflict" run "$B" sync
check "a conflict: one line, a person decides" '[ $rc -eq 1 ] && [ "$(grep -c "" "$T/err")" -eq 1 ] && grep -q "^NOT SYNCED: .*disagree.*nothing was changed on either side.*a person" "$T/err"'
check "it offers no command, so none that discards a side" '! has "run:" && ! has -- "--ours" && ! has -- "--theirs" && ! has strategy && ! has "beads.sh"'
for w in --ours --theirs --mine; do
  fresh; run "$B" sync $w
  check "sync takes no flag ($w)" '[ $rc -eq 2 ] && quiet'
done
fresh; FAKE_NOTICE="Notice: auto-merged issue x; title settled last-write-wins" run "$B" sync
check "what bd merged by itself is shown" '[ $rc -eq 0 ] && has "Notice: auto-merged issue x"'
fresh; FAKE_NOTICE="Notice: auto-merged issue y" FAKE_SYNC="the push failed: no route" run "$B" sync
check "and when the sync then fails" '[ $rc -eq 1 ] && has "Notice: auto-merged issue y" && has "NOT SYNCED:"'
fresh; FAKE_SYNC="the pull failed: No remote is configured — skipping." run "$B" sync
check "a database with no remote says so" '[ $rc -eq 1 ] && grep -q "^NOT SYNCED: .*No remote is configured.*does not sync with a repository" "$T/err"'
fresh; run "$B" sync
check "sync: the program's sync, once, and it says that it synced" '[ $rc -eq 0 ] && [ "$(verbs)" = mark,sync ] && call mark | grep -q -- " --release" && has "synced"'
fresh; TRACKER_LOCK_WAIT=1 run "$B" create x
check "TRACKER_LOCK_WAIT is the program's wait, for the command and for the sync" 'call bd | grep -q -- "--wait 1 " && call sync | grep -q -- "--wait 1$"'

echo "== without bifrost-beads"
for c in list "create x" sync setup "dashboard start --write"; do
  fresh; agent off
  # shellcheck disable=SC2086 # the words of the command
  run env BIFROST_BEADS_CMD= "$B" $c
  check "a missing bifrost-beads names the build command ($c): exit 2, and nothing has started" '[ $rc -eq 2 ] && has "go build -C " && has "/integrations/bifrost -o " && has "./trackers/beads/cmd/bifrost-beads" && [ "$(runs)" -eq 0 ] && no_log ssh-agent && no_log ssh-add'
done
fresh; run env BIFROST_BEADS_CMD="$T/nowhere" "$B" list
check "a BIFROST_BEADS_CMD that is not there is missing too" '[ $rc -eq 2 ] && has "go build -C "'
fresh; run env BIFROST_BEADS_CMD= "$B" dashboard start
check "a read-only dashboard works without it" '[ $rc -eq 0 ] && [ "$(runs)" -eq 1 ]'
fresh; agent off; run env BIFROST_BEADS_CMD= "$B" agent status
check "agent works without it" '[ $rc -eq 3 ] && has "not running"'
fresh; run env BIFROST_BEADS_CMD= "$B" status
check "status says that it is missing, beside what it can still tell" '[ $rc -eq 3 ] && has "bifrost-beads is not found" && has "agent:" && has "image:" && has "database:" && has "dashboard:"'
fresh; mkdir -p "$T/with ygg"; printf '#!/bin/sh\n' > "$T/with ygg/ygg"; chmod +x "$T/with ygg/ygg"
run env BIFROST_BEADS_CMD="$T/none" PATH="$T/with ygg:$PATH" "$B" status
check "the build command puts the program beside ygg, where the shell finds it" 'has "/with\\ ygg/bifrost-beads ./trackers/beads/cmd/bifrost-beads"'
fresh; mkdir -p "$T/path"; cp "$T/bifrost" "$T/path/bifrost-beads"; run env BIFROST_BEADS_CMD= PATH="$T/path:$PATH" "$B" status
check "else it is found on PATH" '[ $rc -eq 0 ] && plogged "status"'

echo "== the mark of an earlier version"
old() { fresh; touch "$T/data/not-sent" "$T/data/lock"; echo 2025-01-01T00:00:00Z >"$T/data/last-sync"; }
for c in status sync list "create x" "dashboard start"; do
  old
  # shellcheck disable=SC2086 # the words of the command
  run "$B" $c
  check "an old not-sent ($c): one mark, made while the old files are there, which are then removed" '[ "$(call mark | grep -vc -- --release)" -eq 1 ] && [ -e "$T/st/old-was-there" ] && [ ! -e "$T/data/not-sent" ] && [ -e "$T/data/lock" ] && [ ! -e "$T/data/last-sync" ]'
done
old; FAKE_MARK_FAILS=1 run "$B" status
check "when mark fails they stay, and it says so" '[ -e "$T/data/not-sent" ] && [ -e "$T/data/lock" ] && [ -e "$T/data/last-sync" ] && has "not-sent"'
fresh; run "$B" create x; run "$B" sync; run "$B" status; run "$B" dashboard start --write; run "$B" dashboard stop
check "the script makes no lock, not-sent or last-sync in the data folder" '[ "$(ls -A "$T/data")" = .beads ]'

echo "== the program is checked before its first use"
mkdir -p "$T/bad"
: >"$T/bad/empty"
printf '#!/bin/bash\nexit 0\n' >"$T/bad/exit0"
printf '#!/bin/bash\ncat >/dev/null\n' >"$T/bad/the-pin" # the protocol on standard input, whatever its arguments
printf '#!/bin/bash\necho "bifrost-beads: the commands are bd, sync, bootstrap, status and mark" >&2; exit 125\n' >"$T/bad/no-version"
printf '#!/bin/bash\necho "bifrost-beads 0"\n' >"$T/bad/older"
printf '#!/bin/bash\necho "bifrost-beads 1 or so"\n' >"$T/bad/other-line"
printf '#!/bin/bash\necho hello; echo "bifrost-beads 1"\n' >"$T/bad/two-lines"
printf '#!/bin/bash\necho "bifrost-beads 1"; exit 3\n' >"$T/bad/fails"
printf '#!/bin/bash\nsleep 30; echo "bifrost-beads 1"\n' >"$T/bad/slow"
chmod +x "$T/bad/"*
# Linked after the chmod: it follows a link, and would change the system's own program.
ln -sf "$(type -P true)" "$T/bad/true"
for p in empty exit0 true the-pin no-version older other-line two-lines fails; do
  cmds=(list "create x" sync setup "dashboard start --write")
  for c in "${cmds[@]}"; do
    fresh; agent off; touch "$T/data/not-sent"; start=$SECONDS
    # shellcheck disable=SC2086 # the words of the command
    run env BIFROST_BEADS_CMD="$T/bad/$p" "$B" $c
    check "a program that is $p ($c): exit 2, it says old or broken, where and how to build; nothing is touched" '[ $rc -eq 2 ] && has "$T/bad/$p is too old for this script, or broken" && has "go build -C " && [ "$(runs)" -eq 0 ] && no_log ssh-agent && no_log ssh-add && [ -e "$T/data/not-sent" ] && [ $((SECONDS - start)) -lt 15 ]'
  done
done
fresh; start=$SECONDS; run env BIFROST_BEADS_CMD="$T/bad/slow" "$B" list
check "a program that does not answer in time is called that, not old or broken" '[ $rc -eq 2 ] && has "$T/bad/slow did not answer version in 5 seconds" && ! has "too old" && quiet && [ $((SECONDS - start)) -lt 15 ]'
fresh; touch "$T/data/not-sent"; run env BIFROST_BEADS_CMD="$T/bad/exit0" "$B" status
check "status shows such a program and why, and takes over no mark" '[ $rc -eq 3 ] && has "$T/bad/exit0 is too old" && [ -e "$T/data/not-sent" ] && has "database:" && has "dashboard:"'
fresh; cp "$T/bifrost" "$T/bad/relative"; cd "$T/bad" || exit 1; run env BIFROST_BEADS_CMD=./relative "$B" list; cd "$T" || exit 1
check "a program that is named by no absolute path is refused" '[ $rc -eq 2 ] && has "not an absolute path" && no_log program && [ "$(runs)" -eq 0 ]'
fresh; FAKE_VERSION=3 run "$B" list
check "a newer number is good" '[ $rc -eq 0 ]'
fresh; run "$B" status
check "status shows the program and its number" 'has "program:    $T/bifrost (bifrost-beads 2)"'

echo "== the old lock"
old; flock "$T/data/lock" sleep 20 & held=$!; sleep 0.3; run "$B" status
check "while an older script holds its lock: the new mark is made, and the old files stay" '[ -e "$T/st/not-sent" ] && [ -e "$T/data/not-sent" ] && [ -e "$T/data/lock" ] && [ -e "$T/data/last-sync" ]'
pkill -P "$held" 2>/dev/null; kill "$held" 2>/dev/null; wait "$held" 2>/dev/null
run "$B" status
check "when it is free, they are taken over" '[ ! -e "$T/data/not-sent" ] && [ -e "$T/data/lock" ]'
old; FAKE_MARK_LOST=1 run "$B" status
check "a mark that is not there after it was made: the old files stay" '[ -e "$T/data/not-sent" ] && [ -e "$T/data/last-sync" ] && has "not-sent"'

echo "== a dashboard that an older script started"
for c in status sync "create x" "dashboard status" "dashboard start"; do
  fresh; echo rw >"$T/st/dash"
  # shellcheck disable=SC2086 # the words of the command
  run "$B" $c
  check "it writes and has no hold ($c): the hold is made" '[ -e "$T/st/held" ]'
  fresh; echo ro >"$T/st/dash"
  # shellcheck disable=SC2086 # the words of the command
  run "$B" $c
  check "a read-only one gets none ($c)" '[ ! -e "$T/st/held" ]'
done

fresh; echo rw >"$T/st/dash"; run "$B" dashboard stop
check "stopping it marks its edits: it is held first, then stopped and released" '[ $rc -eq 0 ] && [ -e "$T/st/not-sent" ] && [ ! -e "$T/st/held" ] && [ ! -e "$T/st/dash" ] && [ "$(call mark | grep -oE -- "--(hold|release)" | paste -sd,)" = --hold,--release ]'
fresh; echo ro >"$T/st/dash"; run "$B" dashboard stop
check "stopping a read-only one marks nothing" '[ $rc -eq 0 ] && [ ! -e "$T/st/not-sent" ]'

echo "== the time limit of a bd command"
fresh; run "$B" create x
check "a bd command has 120 seconds" 'call bd | grep -q -- "--limit 120 "'
fresh; run "$B" create x --body-file -
check "600 when it reads standard input" 'call bd | grep -q -- "--limit 600 "'
fresh; run "$B" comment x --stdin
check "600 when it reads standard input with --stdin" 'call bd | grep -q -- "--limit 600 "'
for n in 124 130 137 143 255; do
  fresh; FAKE_ENDED=$n run "$B" create x
  check "a command that was ended ($n): no sync in this call, the mark stays, and it says so" '[ $rc -eq $n ] && [ "$(verbs)" = bd ] && marked && has "was ended" && has "may have made its change" && has "nothing was synced" && ! has "NOT SYNCED"'
  fresh; FAKE_ENDED=$n run "$B" list
  check "a reading command that was ended ($n)" '[ $rc -eq $n ] && has "was ended" && ! has "may have made"'
done

fresh; FAKE_ENDED=137 run "$B" create x
check "after 137 the container may run on: wait, then sync" 'has "may run for up to 120 seconds more" && has "wait that long"'
fresh; FAKE_ENDED=137 run "$B" create x --body-file -
check "for 600 seconds with standard input" 'has "may run for up to 600 seconds more"'
fresh; FAKE_ENDED=124 run "$B" create x
check "124 says that it was ended, with nothing left to wait for" '! has "wait that long"'

echo "== advice that fits this script"
none="the pull failed: the remote holds no tracker data; if this tracker is new, bifrost-beads sync --first sends it; if not, check the setting remote"
bare_repo="the pull failed: the remote is a Git repository with no commit; make its first commit, such as a README.md, then run bifrost-beads sync --first"
other="the remote holds another tracker, so nothing was pushed; move this folder's .beads away and run bifrost-beads bootstrap"
fits() { ! has -- "--first" && ! has bootstrap && ! has "bifrost-beads sync"; }
for why in "$none" "$bare_repo"; do
  fresh; FAKE_SYNC="$why" run "$B" sync
  check "a remote with nothing on it: check the repository's name" '[ $rc -eq 1 ] && [ "$(grep -c "" "$T/err")" -eq 1 ] && has "acme/tracker holds no tracker" && has "check the repository" && has TRACKER_REPO && fits'
done
fresh; FAKE_SYNC="$other" run "$B" sync
check "another tracker at the remote: a person must decide, and no command" '[ $rc -eq 1 ] && [ "$(grep -c "" "$T/err")" -eq 1 ] && has "another tracker" && has "a person must decide" && ! has "run:" && fits'
for c in bootstrap "sync " federation; do
  fresh
  # shellcheck disable=SC2086 # the words of the command
  run "$B" bd $c
  check "bd $c is refused by the script, with its own advice" '[ $rc -eq 2 ] && quiet && ! has "bifrost-beads" && { has "beads.sh sync" || has "beads.sh setup"; }'
done
fresh; run "$B" --json bootstrap
check "also after a flag" '[ $rc -eq 2 ] && quiet'
fresh; run "$B" dolt remote reset-data x
check "dolt remote reset-data too" '[ $rc -eq 2 ] && quiet'
fresh; rm -r "$T/data/.beads"; FAKE_BOOT_FAILS=1 run "$B" setup
check "a first copy that the engine stopped names no command of the program" '[ $rc -eq 1 ] && has "the engine stopped the first copy at its limit" && fits'

echo "== a refusal"
fresh; FAKE_VERSION=2 FAKE_BD_RC=120 run "$B" create x
check "exit 120: the command did not run, no sync" '[ $rc -eq 120 ] && has "did not run" && ! has "may not have run" && [ "$(verbs)" = bd ]'
fresh; rm "$T/st/image"; run "$B" create x
check "for a missing image it names setup" '[ $rc -eq 3 ] && has "did not run" && has "beads.sh setup"'

echo "== a data folder in a repository"
for c in list "create x" sync status setup "dashboard start"; do
  fresh; mkdir "$T/data/.git"
  # shellcheck disable=SC2086 # the words of the command
  run "$B" $c
  check "one message for '$c', before anything starts" '[ $rc -eq 2 ] && has "lies in the repository $T/data" && has "choose another data folder" && [ "$(grep -c "" "$T/err")" -eq 1 ] && quiet && no_log podman && no_log ssh-add'
done

echo "== TRACKER_LOCK_WAIT"
for v in soon -1 1.5 ""; do
  fresh; TRACKER_LOCK_WAIT="$v" run "$B" create x
  if [ -z "$v" ]; then check "an empty TRACKER_LOCK_WAIT is the default" '[ $rc -eq 0 ] && call bd | grep -q -- "--wait 60 "'
  else check "TRACKER_LOCK_WAIT=$v is refused at the start" '[ $rc -eq 2 ] && has "TRACKER_LOCK_WAIT" && quiet && no_log ssh-add'; fi
done

for v in 08 09 00007; do
  fresh; TRACKER_LOCK_WAIT="$v" run "$B" create x
  check "TRACKER_LOCK_WAIT=$v is a number of seconds" '[ $rc -eq 0 ] && call bd | grep -q -- "--wait $((10#$v)) " && call sync | grep -q -- "--wait $((10#$v))$"'
done

echo "== bd did not run"
fresh; touch "$T/st/engine-down"; run "$B" create x
check "engine down: a change may not have run; exit 2, no sync, not called safe" '[ $rc -eq 2 ] && has "may not have run" && has "list" && ! has "did not run" && ! has "NOT SYNCED" && ! has safe && no_log program'
for n in 1 125; do
  fresh; FAKE_DROPS=$n run "$B" create x
  check "the connection drops ($n): a change may have been made, so look first; no sync, marked" '[ $rc -eq $n ] && has "may not have run" && has "before you repeat" && ! has "NOT SYNCED" && ! has safe && [ "$(verbs)" = bd ] && marked'
done
fresh; FAKE_START_FAILS=125 run "$B" create x
check "125 with the engine up is not known either" '[ $rc -eq 125 ] && has "may not have run" && ! has "did not run" && [ "$(verbs)" = bd ]'
for n in 126 127; do
  fresh; FAKE_START_FAILS=$n run "$B" create x
  check "bd could not be started ($n): that is known, and no sync follows" '[ $rc -eq $n ] && has "did not run" && ! has "NOT SYNCED" && [ "$(verbs)" = bd ]'
done
fresh; touch "$T/st/engine-down"; run "$B" list
check "engine down: a reading command did not finish, exit 2" '[ $rc -eq 2 ] && has "did not finish"'
fresh; FAKE_BD_RC=2 run "$B" create x
check "bd's own exit 2, with the engine up, is bd's: it is followed by a sync" '[ $rc -eq 2 ] && [ "$(verbs)" = bd,sync ] && ! has "did not run"'
fresh; touch "$T/st/engine-down"; run "$B" sync
check "sync with the engine down is exit 2" '[ $rc -eq 2 ] && has "engine does not answer"'
fresh; run "$B" dolt push
check "bd's own dolt push has no network here: refused, naming sync" '[ $rc -eq 2 ] && has "beads.sh sync" && quiet'
fresh; run "$B" bd status
check "'bd' reaches a bd command whose name this script uses" '[ $rc -eq 0 ] && [ "$(verbs)" = bd ] && call bd | grep -q " -- status$"'
fresh; rm "$T/st/image"; run "$B" list
check "no image: exit 3 naming setup" '[ $rc -eq 3 ] && has "beads.sh setup"'
fresh; rm -r "$T/data/.beads"; run "$B" list
check "no database: exit 3 naming setup, nothing runs" '[ $rc -eq 3 ] && has "beads.sh setup" && quiet'

echo "== the agent"
fresh; run "$B" agent status
check "agent status: ready is exit 0" '[ $rc -eq 0 ] && has "deploy key loaded"'
fresh; agent off; run "$B" agent status
check "agent status: not running is exit 3" '[ $rc -eq 3 ] && has "not running"'
fresh; agent off; run "$B" agent start
check "agent start without a terminal refuses: the passphrase needs one" '[ $rc -eq 3 ] && no_log ssh-agent && has terminal'
fresh; agent off; tty "" "$B" agent start
check "agent start on a terminal starts it and loads the key" '[ $rc -eq 0 ] && has "deploy key loaded"'
run "$B" agent stop
check "agent stop ends the agent it started" '[ $rc -eq 0 ] && grep -qx -- "-k" "$T/log/ssh-agent" && [ ! -e "$T/ssh/agent.sock.pid" ]'
fresh; agent off; tty "" "$B" agent start; FAKE_PID_REUSED=1 run "$B" agent stop
check "agent stop never ends a process that is not that agent" '[ $rc -eq 1 ] && ! grep -qx -- "-k" "$T/log/ssh-agent"'

echo "== the autostart"
unit="$T/home/.config/systemd/user/ouroboric-task-tracker-agent.service"
fresh; run "$B" agent autostart on
check "autostart on writes exactly one file, and enables it" '[ $rc -eq 0 ] && [ "$(find "$T/home/.config" -type f)" = "$unit" ] && grep -qx -- "--user enable ouroboric-task-tracker-agent.service" "$T/log/systemctl"'
check "the unit runs ssh-agent -D on the socket" 'grep -qE "^ExecStart=.*/ssh-agent -D -a \"$T/ssh/agent.sock\"$" "$unit"'
check "it says that the passphrase is still needed once per login" 'has passphrase && has "once per login"'
check "the unit does not name the key" '! grep -qF "$T/ssh/deploy" "$unit"'
run "$B" agent autostart on
check "autostart on twice is safe" '[ $rc -eq 0 ] && [ "$(find "$T/home/.config" -type f | wc -l)" -eq 1 ]'
agent off; tty "" "$B" agent start
check "with the unit installed, agent start goes through systemd" '[ $rc -eq 0 ] && grep -q "start ouroboric-task-tracker-agent" "$T/log/systemctl" && no_log ssh-agent'
run "$B" agent stop
check "and so does agent stop" '[ $rc -eq 0 ] && grep -qx -- "--user stop ouroboric-task-tracker-agent.service" "$T/log/systemctl"'
sed -i "s|$T/ssh/agent.sock|$T/ssh/old.sock|" "$unit"; : >"$T/log/systemctl"; agent off; tty "" "$B" agent start; one=$rc
check "a unit for another socket is not started; the command that renews it is named" '[ $one -eq 3 ] && has "agent autostart on" && ! grep -q "start ouroboric" "$T/log/systemctl"'
agent ready; run "$B" setup; one=$rc
check "setup does not call such a unit installed" '[ $one -eq 3 ] && has "agent autostart on" && ! has "autostart: installed"'
run "$B" setup --autostart
check "setup --autostart renews it" '[ $rc -eq 0 ] && grep -qF "$T/ssh/agent.sock" "$unit"'
touch "$T/home/.config/systemd/user/other.service"; run "$B" agent autostart off
check "autostart off removes that file and nothing else" '[ $rc -eq 0 ] && [ "$(find "$T/home/.config" -type f)" = "$T/home/.config/systemd/user/other.service" ] && grep -qx -- "--user disable ouroboric-task-tracker-agent.service" "$T/log/systemctl"'
run "$B" agent autostart off
check "autostart off twice is safe" '[ $rc -eq 0 ]'
fresh; mkdir -p "${unit%/*}"; echo mine >"$unit"; run "$B" agent autostart on; one=$rc; run "$B" agent autostart off
check "a unit of that name that this script did not write is left alone" '[ $one -eq 1 ] && [ $rc -eq 1 ] && [ "$(cat "$unit")" = mine ]'
fresh; FAKE_NO_SYSTEMD=1 run "$B" agent autostart on
check "without systemd it says so, prints what to do by hand and writes nothing" '[ $rc -eq 3 ] && has systemd && has "ssh-agent -D -a" && [ ! -e "$unit" ]'

echo "== the dashboard"
fresh; run "$B" dashboard start
D="$(nth 1)"; dash() { case "$D" in *"$1"*) return 0 ;; *) return 1 ;; esac; }
check "dashboard start: one container and its address" '[ $rc -eq 0 ] && [ "$(runs)" -eq 1 ] && has "http://127.0.0.1:8931"'
check "the dashboard has no route out: only an internal network" 'logged "network create --internal ouroboric-beads-dashboard" && dash "--network ouroboric-beads-dashboard "'
check "the dashboard is on 127.0.0.1 only" 'dash "-p 127.0.0.1:8931:3000" && [ "$(grep -oE -- " (-p|--publish|-P)" <<<"$D" | wc -l)" -eq 1 ]'
check "the dashboard: read-only, usage statistics off, 1 CPU, 1 GB" 'dash "-e SCOTTY_READ_ONLY=1 " && dash "-e POSTHOG_KEY= " && dash "--cpus 1 " && dash "--memory 1g " && dash " --rm " && dash "--userns=keep-id"'
check "the dashboard never gets the socket" '! dash agent.sock && ! dash SSH_AUTH_SOCK'
run "$B" dashboard start
check "a second start starts no second one" '[ $rc -eq 0 ] && [ "$(runs)" -eq 1 ] && has "already running"'
agent off; run "$B" dashboard status; one=$rc; run "$B" dashboard stop; two=$rc; run "$B" dashboard status
check "status and stop start nothing, so they need no agent; status exits 3 when it is not running" '[ $one -eq 0 ] && [ $two -eq 0 ] && [ $rc -eq 3 ] && logged "stop "'
fresh; run "$B" dashboard start --write --port 9000; D="$(nth 1)"
check "--write and --port" '[ $rc -eq 0 ] && ! dash SCOTTY_READ_ONLY && dash "127.0.0.1:9000:3000" && dash "-e POSTHOG_KEY= "'
check "--write makes the mark held before the dashboard starts" '[ -e "$T/st/held" ] && call mark | grep -q -- " --hold"'
run "$B" status
check "with --write, status says that edits may not be sent" 'has "not sent" && [ -e "$T/st/held" ]'
: >"$T/log/program"; run "$B" dashboard stop
check "dashboard stop releases it, and the change stays marked" '[ $rc -eq 0 ] && call mark | grep -q -- " --release" && [ ! -e "$T/st/held" ] && marked'
for c in status sync "dashboard status" "dashboard stop" "dashboard start"; do
  fresh; run "$B" dashboard start --write; rm "$T/st/dash" # it ended by itself
  # shellcheck disable=SC2086 # the words of the command
  run "$B" $c
  check "a dashboard that ended by itself is released by the next '$c'" '[ ! -e "$T/st/held" ]'
done
fresh; FAKE_MARK_FAILS=1 run "$B" dashboard start --write
check "a mark that cannot be made: no dashboard that writes" '[ $rc -eq 1 ] && [ "$(runs)" -eq 0 ]'
fresh; FAKE_DASH_FAILS=1 run "$B" dashboard start --write
check "a dashboard that does not start holds nothing" '[ $rc -eq 1 ] && [ ! -e "$T/st/held" ]'
fresh; FAKE_DASH_FAILS=1 run "$B" dashboard start
check "a dashboard that does not start is exit 1, and says so" '[ $rc -eq 1 ] && has "did not start"'
fresh; touch "$T/st/network"; FAKE_INTERNAL=false run "$B" dashboard start
check "a network of that name that is not internal is refused" '[ $rc -eq 1 ] && [ "$(runs)" -eq 0 ]'
fresh; run "$B" dashboard start --port 0.0.0.0:80
check "a port that is not a number is refused" '[ $rc -eq 2 ] && [ "$(runs)" -eq 0 ]'

echo "== setup"
bare; tty $'y\nn\n' "$B" setup
check "setup from nothing: key, agent, registration, image, database; exit 0" '[ $rc -eq 0 ] && [ -e "$T/ssh/deploy" ] && [ -e "$T/st/image" ] && [ -e "$T/data/.beads/metadata.json" ]'
check "the key is made for a person to type the passphrase (no -N)" 'grep -q -- "-t ed25519" "$T/log/ssh-keygen" && ! grep -q -- " -N" "$T/log/ssh-keygen"'
check "gh gets the public key, the write flag and no token" 'grep -qE "^repo deploy-key add $T/ssh/deploy.pub --repo acme/tracker --title .* -w token=$" "$T/log/gh"'
check "setup calls bootstrap on the data folder, with the repository as its remote" '[ "$(verbs)" = bootstrap ] && call bootstrap | grep -q "^engine .*--scope $T/data .*--set remote=$URL "'
check "the autostart is offered, and no leaves it out" 'has "at login" && [ ! -e "$unit" ]'
run "$B" status
check "status then shows the time of the first copy" 'has "2026-01-02T03:04:05Z"'
: >"$T/log/podman"; : >"$T/log/program"; : >"$T/log/ssh-keygen"; : >"$T/log/gh"; echo mark >"$T/data/.beads/mark"; run "$B" setup
check "setup a second time changes nothing" '[ $rc -eq 0 ] && quiet && ! logged "build " && ! grep -q -- "-t ed25519" "$T/log/ssh-keygen" && no_log gh && [ -e "$T/data/.beads/mark" ]'
# A tracker that syncs lies outside every repository: bifrost-beads refuses one inside, so setup says it first.
for how in beside above link; do
  bare; mkdir -p "$T/repo/sub"
  case "$how" in
    beside) mkdir -p "$T/data/.git"; d="$T/data" r="$T/data" ;;
    above) mkdir "$T/repo/.git"; d="$T/repo/sub/data" r="$T/repo" ;;
    link) mkdir "$T/repo/.git"; ln -s "$T/repo/sub" "$T/inlink"; d="$T/inlink/data" r="$T/repo" ;;
  esac
  TRACKER_DATA="$d" run "$B" setup
  check "a data folder in a repository ($how): setup names the repository and changes nothing" '[ $rc -eq 2 ] && has "$r" && has "choose another data folder" && quiet && no_log ssh-keygen && no_log ssh-agent && [ ! -e "$T/ssh/deploy" ] && ! logged "build "'
  rm -rf "$T/repo" "$T/inlink"
done
bare; GH_TOKEN=bot GITHUB_TOKEN=bot tty $'y\nn\n' "$B" setup
check "a bot's token in the environment never reaches gh" 'grep -q "token=$" "$T/log/gh"'
bare; tty $'n\nn\n' "$B" setup
check "no to the registration: the command is printed, nothing is run, exit 3" '[ $rc -eq 3 ] && no_log gh && has "gh repo deploy-key add $T/ssh/deploy.pub --repo acme/tracker" && has " -w" && quiet'
for a in off empty other; do
  fresh; agent "$a"; rm -r "$T/st/image" "$T/data/.beads"; run "$B" setup
  check "setup with the agent $a: no build and no container, exit 3, both named as left" '[ $rc -eq 3 ] && ! logged "build " && quiet && has "build the image" && has "clone the database"'
done
fresh; agent off; rm "$T/st/image"; tty $'n\n' "$B" setup
check "setup on a terminal loads the key, then builds" '[ $rc -eq 0 ] && logged "build " && grep -qF "$T/ssh/deploy" "$T/log/ssh-add"'
fresh; agent off; rm "$T/st/image"; export FAKE_ADD_FAILS=1; tty $'n\n' "$B" setup; unset FAKE_ADD_FAILS
check "a passphrase that fails: no build" '[ $rc -eq 3 ] && ! logged "build "'
bare; run "$B" setup
check "setup without a terminal makes no key and says what is left, exit 3" '[ $rc -eq 3 ] && ! grep -q ed25519 "$T/log/ssh-keygen" 2>/dev/null && has "left to do" && has "beads.sh setup"'
fresh; run "$B" setup --autostart
check "setup --autostart installs the unit" '[ $rc -eq 0 ] && [ -e "$unit" ]'
fresh; FAKE_LS="ssh: Could not resolve hostname github.com" run "$B" setup
check "a network problem is not taken for a missing key" '[ $rc -eq 3 ] && has "Could not resolve" && ! has "deploy-key add"'
fresh; FAKE_LS="Host key verification failed." run "$B" setup
check "another host key is named, never accepted" '[ $rc -eq 3 ] && has "check-host-key"'
fresh; run "$B" setup
check "the host's git asks GitHub with the pinned key, the agent and no other key" 'grep -q "ls-remote.*sock=$T/ssh/agent.sock ssh=ssh .*-F .*GlobalKnownHostsFile=.*known_hosts.*IdentityFile=none" "$T/log/git"'
check "the host's git, with the same ssh_config, shares no connection, so no control socket is made on the host" 'grep -q "ls-remote.* ssh=ssh -o ControlMaster=no -o ControlPath=none -F " "$T/log/git"'
fresh; rm -r "$T/data/.beads"; FAKE_NO_TRACKER=1 run "$B" setup
check "a repository with no tracker in it: no new, unrelated one is made" '[ $rc -eq 3 ] && has "holds no tracker" && quiet'
fresh; rm -r "$T/data/.beads"; FAKE_BOOT_FAILS=1 run "$B" setup
check "a bootstrap that fails leaves no database behind" '[ $rc -eq 1 ] && [ ! -e "$T/data/.beads" ] && has "could not be cloned"'
fresh; rm "$T/ssh/deploy"; tty $'n\n' "$B" setup
check "a key that another agent keeps (only the .pub is here): setup makes no key" '[ $rc -eq 0 ] && ! grep -q -- "-t ed25519" "$T/log/ssh-keygen" && [ ! -e "$T/ssh/deploy" ]'
fresh; rm "$T/ssh/deploy"; agent off; tty $'n\n' "$B" setup
check "only the .pub, and no agent that holds the key: setup never writes over it" '[ $rc -eq 3 ] && no_log ssh-keygen && has "left to do"'
bare; FAKE_ENGINE_DOWN=1 tty $'y\n' "$B" setup
check "an engine that does not answer stops setup before anything changes" '[ $rc -eq 2 ] && [ ! -e "$T/ssh" ] && no_log ssh-keygen'

echo "== setup for other remotes"
fresh; mkdir -p "$T/doltcreds"; rm -r "$T/data/.beads"
run env TRACKER_REMOTE_KIND=dolthub TRACKER_REMOTE="https://doltremoteapi.dolthub.com/example-org/tracker" TRACKER_CREDS="$T/doltcreds" "$B" setup
check "dolthub setup makes no key and no agent" '[ $rc -eq 0 ] && no_log ssh-keygen && no_log ssh-agent && no_log ssh-add && no_log gh && ! has "agent start"'
check "dolthub setup clones with auth=creds, the creds folder and the remote" '[ "$(verbs)" = bootstrap ] && plogged "auth=creds" && plogged "creds=$T/doltcreds" && plogged "remote=https://doltremoteapi.dolthub.com/example-org/tracker"'
fresh; rm -r "$T/data/.beads"
run env TRACKER_REMOTE_KIND=dolthub TRACKER_REMOTE="https://doltremoteapi.dolthub.com/example-org/tracker" TRACKER_CREDS="$T/no-such-dolt" "$B" setup
check "dolthub setup with no dolt credentials says to run dolt login, and clones nothing" '[ $rc -eq 3 ] && has "run dolt login" && no_log program && no_log ssh-keygen'
fresh; rm "$T/st/image"
run env TRACKER_REMOTE_KIND=dolthub TRACKER_REMOTE="https://doltremoteapi.dolthub.com/example-org/tracker" TRACKER_CREDS="$T/no-such-dolt" "$B" setup
check "dolthub setup with no credentials and no image reports left to do without building or tagging" '[ $rc -eq 3 ] && has "run dolt login" && has "left to do" && ! logged "build " && ! grep -q "^tag " "$T/log/podman" && no_log program'
cat >"$T/s3.json" <<EOT
{"repository": "acme/tracker", "key": "$T/ssh/deploy", "socket": "$T/ssh/agent.sock", "data": "$T/data", "port": 8931, "actor": "tester", "remote_kind": "s3", "remote": "s3://example-bucket/tracker", "remote_env": "AWS_ACCESS_KEY_ID,AWS_SECRET_ACCESS_KEY"}
EOT
fresh; rm -r "$T/data/.beads"
run env TRACKER_CONFIG="$T/s3.json" AWS_ACCESS_KEY_ID=fake-secret-value AWS_SECRET_ACCESS_KEY=fake-secret-value "$B" setup
check "s3 setup makes no key and no agent" '[ $rc -eq 0 ] && no_log ssh-keygen && no_log ssh-agent && no_log ssh-add && no_log gh'
check "s3 setup passes env names only" '[ "$(verbs)" = bootstrap ] && plogged "auth=env" && plogged "env=AWS_ACCESS_KEY_ID,AWS_SECRET_ACCESS_KEY" && ! has fake-secret-value && ! plogged fake-secret-value'
fresh; run env TRACKER_CONFIG="$T/s3.json" "$B" agent status
check "a config with remote_kind, remote and remote_env is taken" '[ $rc -ne 2 ]'
bare; tty $'y\nn\n' "$B" setup
check "ssh setup unchanged: with no remote_kind, the key and agent steps still appear" '[ $rc -eq 0 ] && grep -q -- "-t ed25519" "$T/log/ssh-keygen" && grep -qF "$T/ssh/deploy" "$T/log/ssh-add" && [ "$(verbs)" = bootstrap ]'
fresh; run "$B" status
check "status names the ssh remote and its auth" 'has "remote:     ssh (ssh-agent)"'
fresh; TRACKER_REMOTE_KIND=dolthub run "$B" status
check "status names the dolthub remote and its auth" 'has "remote:     dolthub (creds)"'
fresh; TRACKER_REMOTE_KIND=s3 run "$B" status
check "status names the s3 remote and its auth" 'has "remote:     s3 (env)"'
fresh; agent off; TRACKER_REMOTE_KIND=dolthub run "$B" status
check "dolthub status is healthy with no agent" '[ $rc -eq 0 ] && has "remote:     dolthub (creds)"'
fresh; agent off; TRACKER_REMOTE_KIND=s3 run "$B" status
check "s3 status is healthy with no agent" '[ $rc -eq 0 ] && has "remote:     s3 (env)"'
mkdir -p "$T/few-status"; for x in bash dirname basename readlink timeout jq git sha256sum cut cat sed awk grep; do ln -sf "$(command -v $x)" "$T/few-status/$x"; done
fresh; run env PATH="$T/few-status" TRACKER_REMOTE_KIND=dolthub "$B" status
check "status for a non-SSH kind exits 0 with ssh-add absent from PATH" '[ $rc -eq 0 ] && has "remote:     dolthub (creds)" && has "agent:" && ! has "ssh-add is not installed"'
fresh; agent off; TRACKER_REMOTE_KIND=dolthub run "$B" list
check "dolthub bd needs no agent" '[ $rc -eq 0 ] && [ "$(verbs)" = bd ] && no_log ssh-add'
fresh; agent off; TRACKER_REMOTE_KIND=dolthub run "$B" sync
check "dolthub sync needs no agent" '[ $rc -eq 0 ] && plogged "auth=creds" && no_log ssh-add'
fresh; agent off; TRACKER_REMOTE_KIND=dolthub run "$B" dashboard start
check "dolthub dashboard start needs no agent" '[ $rc -eq 0 ] && [ "$(runs)" -eq 1 ] && no_log ssh-add'

echo "== the image"
tagged() { grep -qE "^tag localhost/ouroboric-beads:bd1\.4\.2-[0-9a-f]{12} localhost/ouroboric-beads:current$" "$T/log/podman"; }
fresh; rm "$T/st/image"; run "$B" setup
check "setup gives the image it built the stable tag, after the build" '[ $rc -eq 0 ] && tagged && [ "$(grep -nE "^(build|tag) " "$T/log/podman" | tail -1 | cut -d: -f2 | cut -c1-4)" = "tag " ]'
fresh; run "$B" setup
check "setup moves the stable tag to an image that is there already" '[ $rc -eq 0 ] && tagged && ! logged "build "'
fresh; FAKE_TAG_FAILS=1 run "$B" setup
check "a stable tag that cannot be given is left to do, exit 3, and named" '[ $rc -eq 3 ] && has "left to do" && has "ouroboric-beads:current"'
fresh; rm "$T/st/image"; FAKE_BUILD_FAILS=1 run "$B" setup
check "a build that fails moves no tag" '! grep -q "^tag " "$T/log/podman"'
fresh; run "$B" status
check "status says nothing of current while it is the image of the recipe" '[ $rc -eq 0 ] && ! has "current"'
echo sha-old >"$T/st/current"; run "$B" status
check "status says that current is another image, and names setup: exit 3" '[ $rc -eq 3 ] && has "ouroboric-beads:current is another image: run: " && has "beads.sh setup"'
rm "$T/st/image"; run "$B" status
check "so it does when the image of the recipe is not built yet" '[ $rc -eq 3 ] && has "ouroboric-beads:current is another image: run: "'
fresh; rm "$T/st/current"; run "$B" status
check "status says that current is missing, and names setup: exit 3" '[ $rc -eq 3 ] && has "ouroboric-beads:current is missing: run: " && has "beads.sh setup"'
fresh; rm "$T/st/image"; run "$B" setup
check "the build: at most 4 CPUs and 4 GB, both steps" '[ "$(grep -c "^build " "$T/log/podman")" -eq 2 ] && [ "$(grep "^build " "$T/log/podman" | grep -c -- "--cpu-period 100000 --cpu-quota 400000 --memory 4g ")" -eq 2 ]'
check "the build never gets the socket" '! grep "^build " "$T/log/podman" | grep -qE "agent.sock|SSH_AUTH_SOCK|--ssh"'
check "the build gets the pins: node by digest, bd by version and checksum" 'logged "NODE_IMAGE=docker.io/library/node:26.4.0-slim@sha256:" && logged "BD_VERSION=1.4.2" && grep -qE "BD_SHA256_AMD64=[0-9a-f]{64} " "$T/log/podman" && grep -qE "BD_SHA256_ARM64=[0-9a-f]{64} " "$T/log/podman"'
check "the source is fetched at the pinned commit and both patches are applied" 'grep -q "fetch.*ab2fd9648d78c595399ba8caf023b6624899594d" "$T/log/git" && grep -q "apply.*scotty-local.patch" "$T/log/git" && grep -q "apply.*scotty-pins.patch" "$T/log/git"'
check "the build's folder is removed" '[ -z "$(ls -A "$T/tmp")" ]'
fresh; rm "$T/st/image"; FAKE_COMMIT=0000000000000000000000000000000000000000 run "$B" setup
check "another commit than the pinned one is never built" '[ $rc -eq 1 ] && ! logged "build "'
fresh; rm "$T/st/image"; FAKE_BUILD_FAILS=1 run "$B" setup
check "a build that fails is exit 1" '[ $rc -eq 1 ]'
check "the pins patch takes every FROM from the pinned image and checks bd's checksum" '[ "$(grep -c "^+FROM \${NODE_IMAGE}" "$RECIPE/scotty-pins.patch")" -eq 4 ] && grep -q "^+.*sha256sum -c" "$RECIPE/scotty-pins.patch"'
check "ssh in the image: only the pinned host key, never one accepted at first use" 'grep -qE "^ *StrictHostKeyChecking yes$" "$RECIPE/ssh_config" && grep -qE "^ *UserKnownHostsFile /dev/null$" "$RECIPE/ssh_config" && grep -qE "^ *UpdateHostKeys no$" "$RECIPE/ssh_config" && ! grep -rqiE "accept-new|StrictHostKeyChecking[ =]no|ssh-keyscan" "$RECIPE" "$B" && grep -q "^COPY known_hosts /etc/ssh/ssh_known_hosts$" "$RECIPE/Containerfile" && grep -q "^COPY ssh_config /etc/ssh/ssh_config.d/" "$RECIPE/Containerfile"'
check "ssh in the image: a sync shares one connection, whose socket is in the container's own /tmp" '[ "$(grep -E "^ *Control" "$RECIPE/ssh_config" | sed "s/^ *//")" = "$(printf "ControlMaster auto\nControlPath /tmp/cm-%%C\nControlPersist 60")" ]'
check "the pinned host key is one ed25519 line of github.com" '[ "$(wc -l <"$RECIPE/known_hosts")" -eq 1 ] && grep -q "^github.com ssh-ed25519 " "$RECIPE/known_hosts"'
before="$(cat "$RECIPE/known_hosts")"
printf '{"ssh_keys": ["ssh-rsa AAAA", "%s"]}' "$(cut -d' ' -f2- "$RECIPE/known_hosts")" >"$T/meta.json"
fresh; run "$B" setup --check-host-key
check "setup --check-host-key: the same key is exit 0" '[ $rc -eq 0 ] && grep -q "https://api.github.com/meta" "$T/log/curl" && no_log podman'
echo '{"ssh_keys": ["ssh-ed25519 OTHER"]}' >"$T/meta.json"; run "$B" setup --check-host-key
check "another key is exit 1, and the pinned file stays as it is" '[ $rc -eq 1 ] && [ "$(cat "$RECIPE/known_hosts")" = "$before" ]'
fresh; run "$B" setup; run "$B" list; run "$B" create x; run "$B" sync; run "$B" status
check "no other command asks GitHub for its host key" 'no_log curl'

echo "== the key stays where it is"
bare; tty $'y\ny\n' "$B" setup; cp "$T/out" "$T/all"
for c in "list" "create x" "sync" "dashboard start" "status" "agent status"; do
  # shellcheck disable=SC2086 # the words of the command
  run "$B" $c; cat "$T/out" >>"$T/all"
done
check "only ssh-keygen and ssh-add ever get the private key's path" '! grep -rE "$T/ssh/deploy( |:|$)" "$T/log" --exclude=ssh-add --exclude=ssh-keygen'
check "the key's text is in no output and no other file" '! grep -q PRIVATE-CANARY "$T/all" && [ "$(grep -rl PRIVATE-CANARY "$T" --exclude-dir=bin)" = "$T/ssh/deploy" ]'

echo "== status and settings"
fresh; run "$B" status
check "status: one screen, exit 0 when all is in place, no container" '[ $rc -eq 0 ] && has "agent" && has "image" && has "database" && has "last sync" && has "dashboard" && [ "$(runs)" -eq 0 ] && plogged "direct status"'
fresh; agent off; rm "$T/st/image"; run "$B" status
check "status: exit 3 when something is missing" '[ $rc -eq 3 ] && has "not running" && has missing'
fresh; FAKE_ENGINE_DOWN=1 run "$B" status
check "status works when the engine does not answer" '[ $rc -eq 3 ] && has "engine does not answer"'
check "status cannot check a sync without one, and says so" 'has "sync check: not known"'
fresh; mkdir -p "$T/env/.beads"; TRACKER_DATA="$T/env" run "$B" list
check "the environment wins over the config file" 'plogged "--scope $T/env "'
run env TRACKER_CONFIG="$T/none.json" "$B" list
check "a config file that is named but missing is refused" '[ $rc -eq 2 ]'
for j in '{"nope": 1}' 'not json' '{"repository": "no-slash"}' '{"socket": "relative/path"}' '{"data": "/a:b"}' '{"port": "x"}'; do
  echo "$j" >"$T/bad.json"; fresh; run env TRACKER_CONFIG="$T/bad.json" "$B" list
  check "config $j is refused with exit 2" '[ $rc -eq 2 ] && quiet'
done
check "the committed example is a config the script takes" 'fresh; run env TRACKER_CONFIG="$RECIPE/examples/beads.json" "$B" agent status; [ $rc -ne 2 ]'
check "git ignores an operator's config" 'grep -qx "/scripts/beads/local/\*" "$S/../.gitignore"'
run "$B"; one=$rc; run "$B" --help
check "no command is usage, exit 2; --help is exit 0" '[ $one -eq 2 ] && [ $rc -eq 0 ] && has "agent start"'
# The operator is who runs this: as root (also under `unshare -r`), the name that the login left in USER or LOGNAME. root
# itself names nobody, and the tracker's image says "USER root". The home folder is looked for whoever runs it.
who=(-e "${HOME%/}")
for me in "$(id -un)" "${USER:-}" "${LOGNAME:-}"; do
  case "$me" in "" | root) ;; *) who+=(-e "$me" -e "/home/$me") ;; esac
done
names_operator() { grep -rnIwF --exclude-dir=local "${who[@]}" "$@"; }
printf 'kept in %s/notes\n' "${HOME%/}" >"$T/planted"
check "a home path in a file is found" 'names_operator "$T/planted" >/dev/null'
check "no committed file of the tracker names an operator or a home" '! names_operator "$B" "$RECIPE" "$S/tests/beads.test.sh" "$S/../docs/2-engineering/task-tracker.md"'
hermetic_done
[ "$fail" -eq 0 ] && echo "all passed" || echo "some failed"
exit "$fail"
