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
runs() { cat "$T/log/podman" 2>/dev/null | grep -c '^run ' || true; }            # containers started
nth() { grep '^run ' "$T/log/podman" | sed -n "$1p"; }                           # the Nth of them
every_run() { local l; [ "$(runs)" -gt 0 ] || return 1; while IFS= read -r l; do case "$l" in *"$1"*) ;; *) return 1 ;; esac; done < <(grep '^run ' "$T/log/podman"); }
no_log() { [ ! -s "$T/log/$1" ]; }
agent() { echo "$1" >"$T/st/agent"; rm -f "$T/ssh/agent.sock"; [ "$1" = off ] || mksock "$T/ssh/agent.sock"; } # off|empty|ready|other|two
mksock() { python3 -I -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$1"; }
fresh() { # a machine that is set up, with empty logs
  rm -rf "$T/log" "$T/st" "$T/ssh" "$T/data" "$T/home/.config"; mkdir -p "$T/log" "$T/st" "$T/ssh" "$T/data/.beads"
  echo PRIVATE-CANARY >"$T/ssh/deploy"; echo "ssh-ed25519 AAAA c" >"$T/ssh/deploy.pub"
  touch "$T/st/image" "$T/st/registered"; agent ready
}
bare() { fresh; rm -rf "$T/ssh" "$T/data" "$T/st/image" "$T/st/registered"; echo off >"$T/st/agent"; }   # nothing is there

export FAKE_T="$T" YGG_ENGINE_SH="$T/engine.sh" TRACKER_CONFIG="$T/beads.json" TMPDIR="$T/tmp"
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
[ "$2 $3" = "-- podman" ] || exit 64
shift 3; exec "$FAKE_T/podman" "$@"
FAKE
cat >"$T/podman" <<'FAKE'
#!/bin/bash
st="$FAKE_T/st"
echo "$*" >>"$FAKE_T/log/podman"
case "$1 $2" in
  "image exists") [ -e "$st/image" ] ;;
  "network exists") [ -e "$st/network" ] ;;
  "network create") touch "$st/network" ;;
  "network inspect") echo "${FAKE_INTERNAL:-true}" ;;
  "container ls") [ ! -e "$st/dash" ] || echo ouroboric-beads-dashboard ;;
  "container port") echo 127.0.0.1:8931 ;;
  "stop "*) rm -f "$st/dash" ;;
  "build "*) [ -z "$FAKE_BUILD_FAILS" ] || exit 1; touch "$st/image" ;;
  "run -d") [ -z "$FAKE_DASH_FAILS" ] || { echo "Error: address already in use" >&2; exit 126; }; touch "$st/dash" ;;
  "run "*)
    [ -e "$st/image" ] || { echo "Error: no such image" >&2; exit 125; }
    data=""; p=""
    for a in "$@"; do case "$p" in -v) case "$a" in *:/data:z) data="${a%:/data:z}" ;; esac ;; esac; p="$a"; done
    case "$*" in
      *" bootstrap --yes") [ -z "$FAKE_BOOT_FAILS" ] || { echo "clone failed" >&2; exit 1; }
        cp "$data/.beads/config.yaml" "$FAKE_T/log/bootstrap.yaml"; touch "$data/.beads/metadata.json" "$data/.beads.gate.lock" ;; # bd 1.4.2 leaves this lock beside .beads
      *" dolt pull") flock -n -s "$data/lock" true || touch "$st/sync-locked"
        [ -z "$FAKE_PULL" ] || { echo "$FAKE_PULL" >&2; exit 1; }
        [ -z "$FAKE_NOTICE" ] || echo "$FAKE_NOTICE"
        echo "${FAKE_PULL_SAYS:-Pull complete.}" ;;
      *" dolt push") [ -z "$FAKE_PUSH" ] || { echo "$FAKE_PUSH" >&2; exit 1; }; echo "${FAKE_PUSH_SAYS:-Push complete.}" ;;
      *) [ -z "$FAKE_DROPS" ] || { touch "$st/engine-down"; echo "Error: unexpected EOF" >&2; exit "$FAKE_DROPS"; }
        [ -z "$FAKE_START_FAILS" ] || { echo "Error: no container" >&2; exit "$FAKE_START_FAILS"; }
        [ ! -e "$FAKE_T/data/not-sent" ] || touch "$st/marked"
        [ ! -e "$data/lock" ] || flock -n -x "$data/lock" true || touch "$st/change-locked"
        echo "bd says hello"; [ "${FAKE_READ_STDIN:-}" = "" ] || cat; exit "${FAKE_BD_RC:-0}" ;;
    esac ;;
  *) echo "fake podman: unexpected $*" >&2; exit 65 ;;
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
chmod +x "$T/engine.sh" "$T/podman" "$T/bin/"{ssh-add,ssh-agent,ssh-keygen,gh,systemctl,git,ps,curl}

echo "== the agent gate"
for a in off empty; do
  for c in "list" "create x" "sync" "dashboard start" "some-unknown-command"; do
    fresh; agent "$a"
    # shellcheck disable=SC2086 # the words of the command
    run "$B" $c
    check "agent $a: '$c' refuses with exit 3, the start command, and no container" '[ $rc -eq 3 ] && has "beads.sh agent start" && [ "$(runs)" -eq 0 ]'
  done
done
for a in other two; do
  fresh; agent "$a"; run "$B" list
  check "an agent that holds $a key(s) than the deploy key alone is refused" '[ $rc -eq 3 ] && has "only the deploy key" && [ "$(runs)" -eq 0 ]'
done
fresh; rm "$T/ssh/deploy.pub"; run "$B" list
check "without the public key the loaded key cannot be checked, so it refuses" '[ $rc -eq 3 ] && has "deploy.pub" && [ "$(runs)" -eq 0 ]'
fresh; agent off; tty $'n\n' "$B" list
check "on a terminal it asks; no refuses with exit 3 and starts nothing" '[ $rc -eq 3 ] && has "[y/N]" && has "agent start" && no_log ssh-agent && [ "$(runs)" -eq 0 ]'
fresh; agent off; tty $'y\n' "$B" list
check "on a terminal yes starts the agent, loads the key and goes on" '[ $rc -eq 0 ] && grep -qx -- "-s -a $T/ssh/agent.sock" "$T/log/ssh-agent" && grep -qxF "[$T/ssh/agent.sock] $T/ssh/deploy" "$T/log/ssh-add" && has "bd says hello" && [ "$(runs)" -eq 1 ]'
fresh; agent empty; tty $'y\n' "$B" list
check "an agent that runs with no key gets the key only" '[ $rc -eq 0 ] && no_log ssh-agent && [ "$(runs)" -eq 1 ]'
fresh; agent off; export FAKE_ADD_FAILS=1; tty $'y\n' "$B" list; unset FAKE_ADD_FAILS
check "a passphrase that fails starts no container" '[ $rc -ne 0 ] && [ "$(runs)" -eq 0 ]'
fresh; agent off; mksock "$T/ssh/agent.sock"; echo 4242 >"$T/ssh/agent.sock.pid"; tty $'y\n' "$B" list
check "a stale socket left by a reboot is replaced" '[ $rc -eq 0 ] && [ "$(runs)" -eq 1 ]'
fresh; agent off; mksock "$T/ssh/agent.sock"; tty $'y\n' "$B" list
check "a socket that this script did not make is never removed" '[ $rc -ne 0 ] && [ -S "$T/ssh/agent.sock" ] && has "did not make" && [ "$(runs)" -eq 0 ]'
mkdir -p "$T/few"; for x in bash dirname basename jq git sha256sum cut cat sed awk grep; do ln -sf "$(command -v $x)" "$T/few/$x"; done
fresh; run env PATH="$T/few" "$B" list
check "a missing ssh-add is named, not taken for an agent that is off" '[ $rc -eq 1 ] && has "ssh-add is not installed" && ! has "not running"'
rm "$T/few/jq"; run env PATH="$T/few" "$B" list
check "a missing jq is named, not taken for a bad config" '[ $rc -eq 2 ] && has "jq is not installed"'
fresh; agent off; echo keep >"$T/ssh/agent.sock"; tty $'y\n' "$B" list
check "a socket path that is another file is never removed" '[ $rc -ne 0 ] && [ "$(cat "$T/ssh/agent.sock")" = keep ]'

echo "== bd: reading and changing"
for c in list show ready blocked search query count graph children history diff stale stats types statuses where info version help prime export duplicates memories recall lint \
  "comments x" "dep tree x" "dep list x" "dep cycles" "label list x" "label list-all" "config get x" "config list" "conflicts list" "conflicts show" "epic status" "dolt remote list" "kv get x" "dep cycles --json" "graph check" "conflicts show x" \
  "doctor" "doctor --check pollution" "doctor --check=pollution --json" "doctor --deep -v" "--json list" "-q ready" "ready --json -n 5" "ready --label=x --explain" "duplicates --json" "comments list" "comments --json x" "comments x --local-time"; do
  fresh
  # shellcheck disable=SC2086 # the words of the command
  run "$B" $c
  check "'$c' reads: one container, no network, no socket, no sync" '[ $rc -eq 0 ] && [ "$(runs)" -eq 1 ] && every_run " --network none " && ! nth 1 | grep -qE "agent.sock|SSH_AUTH_SOCK" && [ ! -e "$T/data/not-sent" ]'
done
for c in "create x" "update x" "close x" "comments add x" "dep add a b" "label add x y" "config set a b" "conflicts resolve --all" "ready --claim" "ready --json --claim=true" "ready --unknown-flag" \
  "doctor --fix" "doctor --fix=true" "doctor --fix-child-parent" "doctor --check=pollution --clean" "doctor --check pollution --clean --yes" "doctor -y" "doctor -i" "doctor --unknown-flag" \
  "duplicates --auto-merge" "duplicates --dry-run --auto-merge" "comments --json add x y" "comments -q add x y" "comments --actor me add x y" "--json comments add x y" "comments x add" \
  "config --json set a b" "config set-many a=b" "config unset a" "config apply" "conflicts --json resolve x" "dep --blocks a list" "dep --json add a b" "label --json add x y" "label propagate x y" "epic close-eligible" "kv set a b" "kv clear a" \
  "dolt set a b" "dolt remote add a b" "dolt remote --json remove a" "dolt remote reset-data a" "dolt start --force" "dolt clean-databases" "orphans --fix" "preflight --fix" "dolt commit" \
  "never-heard-of" "--actor list create" "import -"; do
  fresh
  # shellcheck disable=SC2086 # the words of the command
  run "$B" $c
  check "'$c' changes: the command with no network, then pull, then push" '[ $rc -eq 0 ] && [ "$(runs)" -eq 3 ] && nth 1 | grep -q -- "--network none" && nth 2 | grep -q " dolt pull$" && nth 3 | grep -q " dolt push$" && ! nth 2 | grep -q -- "--network" && ! nth 3 | grep -q -- "--network"'
done
fresh; run "$B" create x
check "only the sync containers get the socket and SSH_AUTH_SOCK" '! nth 1 | grep -qE "agent.sock|SSH_AUTH_SOCK" && [ "$(grep "^run " "$T/log/podman" | grep -cF -- "-e SSH_AUTH_SOCK=/agent.sock -v $T/ssh/agent.sock:/agent.sock")" -eq 2 ]'
check "each bd container: --rm, a prefixed name, 1 CPU, 1 GB, keep-id, no capability, no pull, no usage numbers" 'every_run " --rm " && every_run "--name ouroboric-beads-bd-" && every_run "--cpus 1 " && every_run "--memory 1g " && every_run "--userns=keep-id" && every_run "--cap-drop=ALL" && every_run "--security-opt=no-new-privileges" && every_run "--pull=never" && every_run "BD_DISABLE_METRICS=1"'
check "the mounts are the database and the socket, and nothing else" '[ "$(grep "^run " "$T/log/podman" | grep -oE -- "-v [^ ]+" | sort -u)" = "$(printf -- "-v %s\n" "$T/data:/data:z" "$T/ssh/agent.sock:/agent.sock" | sort -u)" ]'
check "the actor of the config is passed on" 'every_run "BEADS_ACTOR=tester"'
fresh; BEADS_ACTOR=me run "$B" list
check "BEADS_ACTOR wins over the config" 'every_run "BEADS_ACTOR=me"'
fresh; FAKE_READ_STDIN=1 bash -c 'echo piped-text | "$1" create x --body-file -' _ "$B" >"$T/out" 2>&1
check "a dash passes standard input to bd" 'nth 1 | grep -q -- "run -i " && has piped-text && ! nth 2 | grep -q -- " -i "'
fresh; FAKE_BD_RC=7 run "$B" list
check "a reading command keeps its exit code" '[ $rc -eq 7 ]'
fresh; FAKE_BD_RC=7 FAKE_PULL="no route" run "$B" create x
check "a failed sync never hides the command's own exit code" '[ $rc -eq 7 ] && [ "$(grep -c "^NOT SYNCED:" "$T/err")" -eq 1 ]'
fresh; FAKE_PULL="no route to host" run "$B" create x
check "a failed pull: exit 0 of the command, one NOT SYNCED line with the reason and what to do, and no push" '[ $rc -eq 0 ] && grep -q "^NOT SYNCED: no route to host; your changes are safe on this machine; run: .*beads.sh sync$" "$T/err" && ! logged "dolt push"'
fresh; FAKE_PUSH=denied run "$B" sync
check "sync itself fails with exit 1 when the push fails" '[ $rc -eq 1 ] && grep -q "^NOT SYNCED: denied" "$T/err"'
fresh; FAKE_PULL="Error: merge origin/main: merge conflicts in issues require operator resolution; merge aborted and working set restored" run "$B" sync
check "a conflict: one line, the copies disagree, nothing was changed on either side, a person decides; no push" '[ $rc -eq 1 ] && [ "$(grep -c "" "$T/err")" -eq 1 ] && grep -q "^NOT SYNCED: .*disagree.*nothing was changed on either side.*a person" "$T/err" && [ "$(runs)" -eq 1 ]'
check "it offers no command, so none that discards a side" '! has "run:" && ! has -- "--ours" && ! has -- "--theirs" && ! has strategy && ! has "beads.sh"'
for w in --ours --theirs --mine; do
  fresh; run "$B" sync $w
  check "sync takes no flag ($w)" '[ $rc -eq 2 ] && [ "$(runs)" -eq 0 ]'
done
fresh; FAKE_PULL=$'Error: no common ancestor\n\nA guide:\n  1. do this\n  https://example.org/guide' run "$B" sync
check "the reason is the error line, not the end of a guide" 'grep -q "^NOT SYNCED: no common ancestor; " "$T/err" && ! grep -q example.org "$T/err"'
fresh; FAKE_PULL_SAYS=$'Pulling from Dolt remote...\nNo remote is configured — skipping.\n\nFor solo use, pushing is optional' run "$B" sync
check "a database with no remote is NOT SYNCED, with that reason" '[ $rc -eq 1 ] && grep -q "^NOT SYNCED: No remote is configured" "$T/err" && ! has "beads: synced" && [ -e "$T/data/not-sent" ] && [ ! -e "$T/data/last-sync" ]'
fresh; FAKE_PULL_SAYS="Remote sync is disabled for this project (dolt.local-only=true)." run "$B" create x
check "a local-only database is NOT SYNCED, and the command keeps its exit code" '[ $rc -eq 0 ] && grep -q "^NOT SYNCED: Remote sync is disabled" "$T/err" && ! has "beads: synced"'
fresh; FAKE_PUSH_SAYS="skipping push: rig is local-only (no-push: true)" run "$B" sync
check "a push that bd skips is NOT SYNCED" '[ $rc -eq 1 ] && grep -q "^NOT SYNCED: skipping push" "$T/err" && [ -e "$T/data/not-sent" ]'
fresh; run "$B" create x
check "a change and a sync hold the lock, so a sync never clears the mark of a change that still runs" '[ -e "$T/st/change-locked" ] && [ -e "$T/st/sync-locked" ]'
fresh; touch "$T/data/not-sent"; flock -s "$T/data/lock" sleep 3 & sleep 0.5; TRACKER_LOCK_WAIT=1 run "$B" sync
check "a sync waits for a running change, then gives up and says so" '[ $rc -eq 1 ] && grep -q "^NOT SYNCED: another" "$T/err" && [ "$(runs)" -eq 0 ] && [ -e "$T/data/not-sent" ]'
wait
fresh; FAKE_NOTICE="Notice: auto-merged issue x; title settled last-write-wins" run "$B" sync
check "what bd merged by itself is shown" '[ $rc -eq 0 ] && has "Notice: auto-merged issue x"'
fresh; run "$B" sync
check "sync: only pull then push" '[ $rc -eq 0 ] && [ "$(runs)" -eq 2 ] && nth 1 | grep -q "dolt pull$" && nth 2 | grep -q "dolt push$" && [ -s "$T/data/last-sync" ]'
fresh; TRACKER_NO_SYNC=1 run "$B" create x
check "TRACKER_NO_SYNC=1 leaves the sync to you, and status says so" '[ "$(runs)" -eq 1 ] && [ $rc -eq 0 ] && run "$B" status && has "not sent"'
echo "== bd did not run"
fresh; touch "$T/st/engine-down"; run "$B" create x
check "engine down: a change may not have run; exit 2, no sync, marked, not called safe" '[ $rc -eq 2 ] && has "may not have run" && has "list" && ! has "did not run" && ! has "NOT SYNCED" && ! has safe && [ -e "$T/data/not-sent" ]'
for n in 1 125; do
  fresh; FAKE_DROPS=$n run "$B" create x
  check "the connection drops ($n): a change may have been made, so look first; no sync, marked" '[ $rc -eq $n ] && has "may not have run" && has "before you repeat" && ! has "NOT SYNCED" && ! has safe && [ "$(runs)" -eq 1 ] && [ -e "$T/data/not-sent" ]'
done
fresh; FAKE_START_FAILS=125 run "$B" create x
check "podman's 125 with the engine up is not known either" '[ $rc -eq 125 ] && has "may not have run" && ! has "did not run" && [ "$(runs)" -eq 1 ] && [ -e "$T/data/not-sent" ]'
for n in 126 127; do
  fresh; FAKE_START_FAILS=$n run "$B" create x
  check "bd could not be started ($n): that is known, and no sync follows" '[ $rc -eq $n ] && has "did not run" && ! has "NOT SYNCED" && [ "$(runs)" -eq 1 ]'
done
fresh; touch "$T/st/engine-down"; run "$B" list
check "engine down: a reading command did not finish, exit 2, no mark" '[ $rc -eq 2 ] && has "did not finish" && [ ! -e "$T/data/not-sent" ]'
fresh; touch "$T/data/not-sent"; FAKE_START_FAILS=125 run "$B" create x
check "an earlier change stays marked as not sent" '[ -e "$T/data/not-sent" ]'
fresh; FAKE_BD_RC=2 run "$B" create x
check "bd's own exit 2, with the engine up, is bd's: it is followed by a sync" '[ $rc -eq 2 ] && [ "$(runs)" -eq 3 ] && ! has "did not run"'
fresh; run "$B" create x
check "a change is marked before it runs, so an interrupted command shows; a good sync removes the mark" '[ -e "$T/st/marked" ] && [ ! -e "$T/data/not-sent" ]'
fresh; touch "$T/st/engine-down"; run "$B" sync
check "sync with the engine down is exit 2" '[ $rc -eq 2 ] && has "engine does not answer"'

fresh; run "$B" dolt push
check "bd's own dolt push has no network here: refused, naming sync" '[ $rc -eq 2 ] && has "beads.sh sync" && [ "$(runs)" -eq 0 ]'
fresh; run "$B" bd status
check "'bd' reaches a bd command whose name this script uses" '[ $rc -eq 0 ] && nth 1 | grep -q " status$" && [ "$(runs)" -eq 1 ]'
fresh; rm "$T/st/image"; run "$B" list
check "no image: exit 3 naming setup" '[ $rc -eq 3 ] && has "beads.sh setup"'
fresh; rm -r "$T/data/.beads"; run "$B" list
check "no database: exit 3 naming setup, no container" '[ $rc -eq 3 ] && has "beads.sh setup" && [ "$(runs)" -eq 0 ]'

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
run "$B" status
check "with --write, status says that edits may not be sent" 'has "not sent"'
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
check "bootstrap is a sync container on a new folder, with the repository as its remote" '[ "$(runs)" -eq 1 ] && nth 1 | grep -q "SSH_AUTH_SOCK=/agent.sock" && grep -q "remote: \"git+ssh://git@github.com/acme/tracker.git\"" "$T/log/bootstrap.yaml"'
check "the autostart is offered, and no leaves it out" 'has "at login" && [ ! -e "$unit" ]'
check "no folder of a half-made database stays" '[ -z "$(find "$T" -maxdepth 1 -name "data.new*")" ]'
: >"$T/log/podman"; : >"$T/log/ssh-keygen"; : >"$T/log/gh"; echo mark >"$T/data/.beads/mark"; run "$B" setup
check "setup a second time changes nothing" '[ $rc -eq 0 ] && [ "$(runs)" -eq 0 ] && ! logged "build " && ! grep -q -- "-t ed25519" "$T/log/ssh-keygen" && no_log gh && [ -e "$T/data/.beads/mark" ]'
bare; GH_TOKEN=bot GITHUB_TOKEN=bot tty $'y\nn\n' "$B" setup
check "a bot's token in the environment never reaches gh" 'grep -q "token=$" "$T/log/gh"'
bare; tty $'n\nn\n' "$B" setup
check "no to the registration: the command is printed, nothing is run, exit 3" '[ $rc -eq 3 ] && no_log gh && has "gh repo deploy-key add $T/ssh/deploy.pub --repo acme/tracker" && has " -w" && [ "$(runs)" -eq 0 ]'
for a in off empty other; do
  fresh; agent "$a"; rm -r "$T/st/image" "$T/data/.beads"; run "$B" setup
  check "setup with the agent $a: no build and no container, exit 3, both named as left" '[ $rc -eq 3 ] && ! logged "build " && [ "$(runs)" -eq 0 ] && has "build the image" && has "clone the database"'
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
check "a repository with no tracker in it: no new, unrelated one is made" '[ $rc -eq 3 ] && has "holds no tracker" && [ "$(runs)" -eq 0 ]'
fresh; rm -r "$T/data/.beads"; FAKE_BOOT_FAILS=1 run "$B" setup
check "a bootstrap that fails leaves no database behind" '[ $rc -eq 1 ] && [ ! -e "$T/data/.beads" ] && [ -z "$(find "$T" -maxdepth 1 -name "data.new*")" ]'
fresh; rm "$T/ssh/deploy"; tty $'n\n' "$B" setup
check "a key that another agent keeps (only the .pub is here): setup makes no key" '[ $rc -eq 0 ] && ! grep -q -- "-t ed25519" "$T/log/ssh-keygen" && [ ! -e "$T/ssh/deploy" ]'
fresh; rm "$T/ssh/deploy"; agent off; tty $'n\n' "$B" setup
check "only the .pub, and no agent that holds the key: setup never writes over it" '[ $rc -eq 3 ] && no_log ssh-keygen && has "left to do"'
bare; FAKE_ENGINE_DOWN=1 tty $'y\n' "$B" setup
check "an engine that does not answer stops setup before anything changes" '[ $rc -eq 2 ] && [ ! -e "$T/ssh" ] && no_log ssh-keygen'

echo "== the image"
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
check "status: one screen, exit 0 when all is in place, no container" '[ $rc -eq 0 ] && has "agent" && has "image" && has "database" && has "last sync" && has "dashboard" && [ "$(runs)" -eq 0 ]'
fresh; agent off; rm "$T/st/image"; run "$B" status
check "status: exit 3 when something is missing" '[ $rc -eq 3 ] && has "not running" && has missing'
fresh; FAKE_ENGINE_DOWN=1 run "$B" status
check "status works when the engine does not answer" '[ $rc -eq 3 ] && has "engine does not answer"'
fresh; mkdir -p "$T/env/.beads"; TRACKER_DATA="$T/env" run "$B" list
check "the environment wins over the config file" 'logged "$T/env:/data:z"'
run env TRACKER_CONFIG="$T/none.json" "$B" list
check "a config file that is named but missing is refused" '[ $rc -eq 2 ]'
for j in '{"nope": 1}' 'not json' '{"repository": "no-slash"}' '{"socket": "relative/path"}' '{"data": "/a:b"}' '{"port": "x"}'; do
  echo "$j" >"$T/bad.json"; fresh; run env TRACKER_CONFIG="$T/bad.json" "$B" list
  check "config $j is refused with exit 2" '[ $rc -eq 2 ] && [ "$(runs)" -eq 0 ]'
done
check "the committed example is a config the script takes" 'fresh; run env TRACKER_CONFIG="$RECIPE/examples/beads.json" "$B" agent status; [ $rc -ne 2 ]'
check "git ignores an operator's config" 'grep -qx "/scripts/beads/local/\*" "$S/../.gitignore"'
run "$B"; one=$rc; run "$B" --help
check "no command is usage, exit 2; --help is exit 0" '[ $one -eq 2 ] && [ $rc -eq 0 ] && has "agent start"'
me="$(id -un)"
check "no committed file of the tracker names an operator or a home" '! grep -rnIwF --exclude-dir=local -e "$me" -e "/home/$me" "$B" "$RECIPE" "$S/tests/beads.test.sh" "$S/../docs/2-engineering/task-tracker.md"'
hermetic_done
[ "$fail" -eq 0 ] && echo "all passed" || echo "some failed"
exit "$fail"
