#!/usr/bin/env bash
# The company's task tracker: Beads (bd) in a container, on a database that syncs with a GitHub repository over SSH.
# The page for operators is docs/2-engineering/task-tracker.md. bd runs and syncs through bifrost-beads, Bifrost's
# adapter for beads: it owns the containers, the checks of the data folder, the lock and the marks of unsent changes.
# It is BIFROST_BEADS_CMD, else bifrost-beads on PATH, by an absolute path. Before its first use in a call, its
# `version` must answer with the number of the interface that this script needs, or a higher one.
#   beads.sh setup [--autostart]        the first-time setup, safe to run again: checks the engine, makes the deploy key
#                                       when it is missing (ssh-keygen asks for the passphrase), starts the agent and
#                                       loads the key, asks GitHub whether it takes the key (when not, it prints the
#                                       `gh repo deploy-key add` command and runs it only on a yes, with your own gh
#                                       login), builds the image when its tag is missing, tags it
#                                       localhost/ouroboric-beads:current (what a factory.yaml names), clones the database when there
#                                       is none, and offers the autostart (--autostart: installs it without asking). It
#                                       prints what it did and what is left; exit 3 when a step is left to you. For a
#                                       remote_kind of dolthub or s3 there are no key, agent or GitHub steps: dolthub uses the
#                                       folder of `dolt login`, s3 the variable names of remote_env
#   beads.sh setup --check-host-key     only compare the pinned host key with https://api.github.com/meta (exit 1 when
#                                       they differ); it never changes the file
#   beads.sh agent start|stop|status    the SSH agent that holds the deploy key and nothing else; start asks for the
#                                       passphrase, so it needs a terminal
#   beads.sh agent autostart on|off     write or remove one systemd user unit that starts the agent, empty, at login
#   beads.sh sync                       pull, then push. bd merges most conflicts itself; for one that it does not, it
#                                       undoes the pull, nothing is pushed, and a person decides (see the page)
#   beads.sh dashboard start [--port N] [--write] | stop | status
#                                       the dashboard on http://127.0.0.1:N, read-only unless --write (a default of the
#                                       page, which a browser can switch off; not an access control)
#   beads.sh status                     agent, image, program, database, last sync and dashboard; exit 3 when something is
#                                       missing or wrong. It does not judge the data folder, which only a sync does. It
#                                       writes marks: it takes over an older script's, and holds or releases the
#                                       dashboard's
#   beads.sh [bd] ARGS...               anything else is bd's. `bd` first reaches a command of bd whose name is taken here
#                                       (setup, sync, status). A command that is not in the list of reading ones
#                                       (reads(), below) counts as changing, and a sync follows it. An argument `-`
#                                       passes standard input. bd sees no file of the host.
# No container starts, and no image is built, while the agent is not running, holds no key, or holds another key than
# the deploy key: on a terminal the script asks whether to start the agent and load the key; without one it exits 3 and
# prints the command.
# This script never reads, prints, copies or mounts the private key: ssh-keygen and ssh-add get its path, gh the .pub.
# The agent's socket is given only to bifrost-beads, which mounts it only into the containers that sync (pull, push,
# the first clone), the only ones of bd with a network. Any process that reaches the socket can push to the repository:
# never give it to another container.
# Settings, each from the environment, else from the config file, else the default:
#   TRACKER_REPO    repository   ouroboric-dev/task-tracker
#   TRACKER_KEY     key          ~/.ssh/task-tracker-deploy
#   TRACKER_SOCKET  socket       ~/.ssh/task-tracker-agent.sock
#   TRACKER_DATA    data         ${XDG_DATA_HOME:-~/.local/share}/ouroboric/beads (holds .beads/)
#   TRACKER_PORT    port         8930
#   TRACKER_REMOTE_KIND remote_kind ssh, dolthub or s3 (default ssh)
#   TRACKER_REMOTE  remote       for dolthub: https://doltremoteapi.dolthub.com/…; for s3: s3://bucket/path
#   TRACKER_CREDS   creds        ~/.dolt (the folder `dolt login` writes, for dolthub)
#   TRACKER_REMOTE_ENV remote_env comma-separated variable names for s3 (never values)
#   BEADS_ACTOR     actor        agent (the name bd records with a change; dashboard for the dashboard)
# The config file is JSON: TRACKER_CONFIG, else scripts/beads/local/beads.json of this checkout, else of the umbrella's
# main checkout (a worktree has none). Git ignores it; the example is scripts/beads/examples/beads.json.
# TRACKER_NO_SYNC=1 skips the sync after a changing command (for a batch: run `beads.sh sync` after it).
# TRACKER_LOCK_WAIT (60) is how many seconds a sync waits for changing commands that still run, and they for a sync.
# Exit codes: bd's own for a bd command, also when the sync after it fails (one line `NOT SYNCED:` on standard error).
# A bd command has 120 seconds, 600 when it reads standard input: one that is ended or killed (124, or 128 and higher)
# may have made its change, and nothing is synced in that call. 120 says that bifrost-beads refused, so it did not run.
# When bd could not be started, or the engine was lost, one line says so, nothing is synced, and the code is that of the
# failure (2 from ygg-engine.sh, 125 to 127 from podman). Else 0 done; 1 failed; 2 bad usage or config, or the engine
# does not answer; 3 blocked, or a step is left to you.
# Limits: each bd container and the dashboard 1 CPU and 1 GB, a build 4 CPUs and 4 GB. Every engine call goes through
# ygg-engine.sh (YGG_ENGINE_SH replaces it); this script never sets CONTAINER_HOST and never starts or stops the engine.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RECIPE="$HERE/beads"

# The pins of the image. NODE_IMAGE is the image the dashboard's Dockerfile names, by the digest of its index; the
# checksums are those of bd's release (checksums.txt). Change one, and the image gets a new tag and is built again.
SCOTTY_URL=https://github.com/brendan-appstart/bead-me-up-scotty
SCOTTY_COMMIT=ab2fd9648d78c595399ba8caf023b6624899594d # v0.5.0
NODE_IMAGE=docker.io/library/node:26.4.0-slim@sha256:a1d9d671994fc2d26e297ac56b4b1522a8bc7fa71c43b14cd1b1fe6c5116f7dc
BD_VERSION=1.4.2
BD_SHA256_AMD64=14b7d8edd3c45a1799f45bdfdfcf1a57dd85a83ec05432d9bcc8f4eb434d676b
BD_SHA256_ARM64=984bb87255cba294343b22cc2e783531edf2e08842a1eb4b5568313dd80f3318

NAME=ouroboric-beads
DASH="$NAME-dashboard" # the container and its internal network
UNIT=ouroboric-task-tracker-agent.service
MARK="# Written by scripts/beads.sh agent autostart on; autostart off removes it."

usage() {
  cat <<'EOT'
usage: beads.sh setup [--autostart | --check-host-key]
       beads.sh agent start|stop|status|autostart on|autostart off
       beads.sh dashboard start [--port N] [--write] | stop | status
       beads.sh sync | status | base-image
       beads.sh [bd] <bd arguments>
EOT
}
bad_usage() { usage >&2; exit 2; }
say() { echo "beads: $*"; }
warn() { echo "beads: $*" >&2; }
die() { warn "$1"; exit "${2:-1}"; }
self() { printf '%q' "$0"; }
terminal() { [ -t 0 ] && [ -t 2 ]; }
ask() { # QUESTION: true on a yes; no answer is a no
  local a=""
  printf '%s [y/N] ' "$1" >&2
  read -r a || true
  case "$a" in y | Y | yes | Yes) return 0 ;; *) return 1 ;; esac
}

case "${1:-}" in "") bad_usage ;; -h | --help) usage; exit 0 ;; esac
LOCK_WAIT="${TRACKER_LOCK_WAIT:-60}"
[[ "$LOCK_WAIT" =~ ^[0-9]{1,5}$ ]] || die "TRACKER_LOCK_WAIT is '$LOCK_WAIT', not a number of seconds (0 to 99999)" 2
LOCK_WAIT=$((10#$LOCK_WAIT)) # a leading 0 is not octal

# --- settings
# shellcheck source-path=SCRIPTDIR source=yggdrasil-scripts.sh
. "$HERE/yggdrasil-scripts.sh" # sets YGG_SCRIPTS: ygg-engine.sh lives in yggdrasil
engine_sh="${YGG_ENGINE_SH:-$YGG_SCRIPTS/ygg-engine.sh}"
config="${TRACKER_CONFIG:-}"
if [ -z "$config" ]; then
  config="$HERE/beads/local/beads.json"
  if [ ! -f "$config" ] && common="$(git -C "$HERE" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"; then
    config="${common%/.git}/scripts/beads/local/beads.json"
  fi
  [ -f "$config" ] || config=""
elif [ ! -f "$config" ]; then
  die "TRACKER_CONFIG is $config, which is not there" 2
fi
if [ -n "$config" ]; then
  command -v jq >/dev/null 2>&1 || die "jq is not installed; it reads $config" 2
  jq -e 'type == "object" and (keys - ["repository","key","socket","data","port","actor","remote_kind","remote","creds","remote_env"] == []) and all(.[]; type == "string" or type == "number")' \
    "$config" >/dev/null 2>&1 || die "$config must be one JSON object with only the keys repository, key, socket, data, port, actor, remote_kind, remote, creds and remote_env" 2
fi
setting() { # KEY DEFAULT: the config file's value, else DEFAULT; a leading ~/ is the home folder
  local v=""
  [ -z "$config" ] || v="$(jq -r --arg k "$1" '.[$k] // ""' "$config")"
  v="${v:-$2}"
  # shellcheck disable=SC2088 # a literal ~ of the file, replaced here
  case "$v" in "~/"*) v="$HOME/${v#"~/"}" ;; esac
  printf '%s\n' "$v"
}
REPO="${TRACKER_REPO:-$(setting repository ouroboric-dev/task-tracker)}"
KEY="${TRACKER_KEY:-$(setting key "$HOME/.ssh/task-tracker-deploy")}"
SOCK="${TRACKER_SOCKET:-$(setting socket "$HOME/.ssh/task-tracker-agent.sock")}"
DATA="${TRACKER_DATA:-$(setting data "${XDG_DATA_HOME:-$HOME/.local/share}/ouroboric/beads")}"
PORT="${TRACKER_PORT:-$(setting port 8930)}"
ACTOR="${BEADS_ACTOR:-$(setting actor "")}"
# The remote: ssh is the GitHub repository of REPO; dolthub and s3 name their own remote.
remote_kind() { # TRACKER_REMOTE_KIND, else the config key remote_kind, else ssh
  local v="${TRACKER_REMOTE_KIND:-}"
  [ -n "$v" ] || v="$(setting remote_kind ssh)"
  printf '%s\n' "$v"
}
remote_auth() { # the auth of the remote kind: ssh-agent, creds or env
  case "$(remote_kind)" in
    dolthub) echo creds ;; s3) echo env ;; *) echo ssh-agent ;;
  esac
}
KIND="$(remote_kind)"
case "$KIND" in
  ssh | dolthub | s3) ;;
  *) die "the remote kind '$KIND' is not ssh, dolthub or s3 (TRACKER_REMOTE_KIND, or remote_kind in the config file)" 2 ;;
esac
REMOTE_URL="${TRACKER_REMOTE:-$(setting remote "")}"
CREDS="${TRACKER_CREDS:-$(setting creds "$HOME/.dolt")}"
REMOTE_ENV="${TRACKER_REMOTE_ENV:-$(setting remote_env "")}"
if [ -n "$REMOTE_ENV" ]; then # names only: a value would carry an = or a control character, and must not be printed
  IFS=',' read -ra _env_names <<<"$REMOTE_ENV"
  for _env_name in "${_env_names[@]}"; do
    [[ "$_env_name" =~ ^[A-Z_][A-Z0-9_]*$ ]] || die "remote_env names a value, not an environment variable name (TRACKER_REMOTE_ENV, or remote_env in the config file)" 2
  done
  unset _env_names _env_name
fi
[[ "$REPO" =~ ^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9_.][A-Za-z0-9_.-]*$ ]] || die "the repository '$REPO' is not <owner>/<name>" 2
[[ "$ACTOR" != *$'\n'* ]] || die "the actor has a line break" 2
check_port() { [[ "$1" =~ ^[1-9][0-9]{0,4}$ ]] && [ "$1" -le 65535 ] || die "the port '$1' is not a number from 1 to 65535" 2; }
check_port "$PORT"
paths=("$KEY" "$SOCK" "$DATA")
[ "$KIND" = dolthub ] && paths+=("$CREDS") # the creds folder is a -v mount too
for p in "${paths[@]}"; do # a colon would split podman's -v; the others would need quotes in the systemd unit
  case "$p" in
    *[:\"\'\\%\$\`]* | *$'\n'*) die "the path '$p' has a character this script does not take (: \" ' \\ % \$ \` or a line break)" 2 ;;
    /*) ;;
    *) die "the path '$p' is not absolute" 2 ;;
  esac
done
recipe_id() { { cat "$RECIPE/Containerfile" "$RECIPE/known_hosts" "$RECIPE/ssh_config" "$RECIPE"/*.patch; echo "$SCOTTY_COMMIT $NODE_IMAGE $BD_VERSION $BD_SHA256_AMD64 $BD_SHA256_ARM64"; } | sha256sum | cut -c1-12; }
RECIPE_ID="$(recipe_id)"
IMAGE="localhost/$NAME:bd$BD_VERSION-$RECIPE_ID"
STABLE="localhost/$NAME:current" # setup moves it to IMAGE
UNIT_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/$UNIT"

# --- the agent
# agent_state: set AG to off, empty, ready or other (it holds more than the deploy key, or that cannot be checked) and WHY.
AG="" WHY=""
agent_state() {
  local keys rc=0 want
  command -v ssh-add >/dev/null 2>&1 || die "ssh-add is not installed"
  keys="$(SSH_AUTH_SOCK="$SOCK" ssh-add -l 2>/dev/null)" || rc=$?
  case "$rc" in
    0) ;;
    1) AG=empty WHY="the agent at $SOCK runs, but holds no key"; return ;;
    *) AG=off WHY="the agent at $SOCK is not running"; return ;;
  esac
  AG=other WHY="the agent at $SOCK holds another key; it must hold only the deploy key"
  [ "$(printf '%s\n' "$keys" | wc -l)" -eq 1 ] || return 0
  if [ ! -f "$KEY.pub" ]; then WHY="$KEY.pub is missing, so the agent's key cannot be checked; it must hold only the deploy key"; return; fi
  want="$(ssh-keygen -lf "$KEY.pub" | awk '{print $2}')" || true
  if [ -n "$want" ] && [ "$(awk '{print $2}' <<<"$keys")" = "$want" ]; then AG=ready WHY="the agent runs, with the deploy key loaded"; fi
}
has_systemd() { command -v systemctl >/dev/null 2>&1 && systemctl --user show-environment >/dev/null 2>&1; }
unit_current() { grep -qF -- " -D -a \"$SOCK\"" "$UNIT_FILE"; } # the unit is for the socket of now
our_unit() { [ -f "$UNIT_FILE" ] && grep -qxF -- "$MARK" "$UNIT_FILE"; }

agent_start() { # 0 when the agent holds the key; else says why and returns 1, or 3 when a person must act
  local out pid i
  agent_state
  if [ "$AG" = ready ]; then say "$WHY"; return 0; fi
  if [ "$AG" = other ]; then warn "$WHY (end that agent, or name another socket)"; return 3; fi
  if [ ! -e "$KEY" ]; then warn "there is no key at $KEY; run: $(self) setup (or start the agent that holds it)"; return 3; fi
  if ! terminal; then warn "loading the key asks for its passphrase, so run this in a terminal: $(self) agent start"; return 3; fi
  if [ "$AG" = off ]; then
    if our_unit && ! unit_current; then warn "the autostart is for another socket than $SOCK; renew it: $(self) agent autostart on"; return 3; fi
    if [ -S "$SOCK" ]; then # nothing answers on it. Only one that this script's agent left, as a reboot does, is removed
      if [ ! -f "$SOCK.pid" ] && ! our_unit; then
        warn "there is a socket at $SOCK that does not answer, and this script did not make it. If nothing uses it, remove it: rm $(printf '%q' "$SOCK")"
        return 1
      fi
      rm -f -- "$SOCK"
    elif [ -e "$SOCK" ]; then warn "$SOCK is there and is not a socket; move it away, or name another socket"; return 1; fi
    (umask 077; mkdir -p "$(dirname "$SOCK")")
    if our_unit && has_systemd; then
      systemctl --user restart "$UNIT" || { warn "systemd could not start $UNIT"; return 1; }
    else
      out="$(ssh-agent -s -a "$SOCK")" || { warn "ssh-agent did not start"; return 1; }
      pid="$(sed -n 's/^SSH_AGENT_PID=\([0-9]*\);.*/\1/p' <<<"$out")"
      printf '%s\n' "$pid" >"$SOCK.pid"
    fi
    for ((i = 0; i < 50; i++)); do agent_state; [ "$AG" = off ] || break; sleep 0.1; done
  fi
  if ! SSH_AUTH_SOCK="$SOCK" ssh-add "$KEY"; then warn "the key was not loaded"; return 1; fi
  agent_state
  if [ "$AG" != ready ]; then warn "$WHY"; return 1; fi
  say "$WHY"
}
agent_stop() {
  local pid=""
  if command -v systemctl >/dev/null 2>&1 && systemctl --user is-active --quiet "$UNIT" 2>/dev/null; then
    systemctl --user stop "$UNIT" || die "systemd could not stop $UNIT"
    say "the agent is stopped"
    return 0
  fi
  [ ! -f "$SOCK.pid" ] || read -r pid <"$SOCK.pid" || true
  # The process must still be the agent of this socket: a number may be another process by now.
  if [[ "$pid" =~ ^[0-9]+$ ]] && [[ "$(ps -p "$pid" -o args= 2>/dev/null)" == *ssh-agent*"$SOCK"* ]]; then
    SSH_AGENT_PID="$pid" SSH_AUTH_SOCK="$SOCK" ssh-agent -k >/dev/null || die "the agent (process $pid) could not be stopped"
    rm -f -- "$SOCK.pid"
    say "the agent is stopped"
    return 0
  fi
  agent_state
  [ "$AG" = off ] || die "the agent at $SOCK was not started by this script; stop it where it was started"
  rm -f -- "$SOCK.pid"
  say "the agent is not running"
}
need_agent() { # before anything that starts a container
  agent_state
  [ "$AG" != ready ] || return 0
  [ "$AG" != other ] || die "blocked: $WHY (end that agent, or name another socket)" 3
  if ! terminal; then die "blocked: $WHY. Start it in a terminal: $(self) agent start" 3; fi
  warn "$WHY, so nothing of the tracker can run."
  ask "Start it and load the key now?" || die "blocked. When you are ready: $(self) agent start" 3
  agent_start >&2 || exit $?
}
autostart_on() {
  local agent_bin
  agent_bin="$(command -v ssh-agent)" || die "ssh-agent is not installed"
  if ! has_systemd; then
    warn "there is no systemd user session here, so there is nothing to install."
    warn "By hand: have your login start this command: rm -f '$SOCK'; ssh-agent -D -a '$SOCK'"
    warn "Then load the key once per login: $(self) agent start"
    return 3
  fi
  if [ -e "$UNIT_FILE" ] && ! our_unit; then warn "$UNIT_FILE is there and this script did not write it; it is left alone"; return 1; fi
  mkdir -p "$(dirname "$UNIT_FILE")" "$(dirname "$SOCK")"
  # The socket is on a disk, so it survives a reboot, and ssh-agent refuses one that exists. ssh-agent exits 2 on a stop.
  cat >"$UNIT_FILE" <<EOT
$MARK
[Unit]
Description=SSH agent for the Ouroboric task tracker (it holds one deploy key)

[Service]
ExecStartPre=$(command -v rm) -f "$SOCK"
ExecStart=$agent_bin -D -a "$SOCK"
SuccessExitStatus=2

[Install]
WantedBy=default.target
EOT
  if ! systemctl --user daemon-reload || ! systemctl --user enable "$UNIT"; then warn "systemd did not enable $UNIT"; return 1; fi
  say "the agent starts at each login, from the next one on ($UNIT_FILE)"
  say "it starts empty: the key still needs its passphrase once per login ($(self) agent start, or answer yes when a command asks)"
}
autostart_off() {
  if [ ! -e "$UNIT_FILE" ]; then say "the autostart is not installed"; return 0; fi
  our_unit || { warn "$UNIT_FILE was not written by this script; it is left alone"; return 1; }
  systemctl --user disable "$UNIT" || warn "systemd did not disable $UNIT"
  rm -f -- "$UNIT_FILE"
  systemctl --user daemon-reload || true
  say "the autostart is removed; an agent that runs now goes on until you stop it or log out"
}

# --- bifrost-beads
PROGRAM="$(command -v -- "${BIFROST_BEADS_CMD:-bifrost-beads}" 2>/dev/null)" || PROGRAM=""
build_program() { # the command that builds it, from the checkout of yggdrasil whose scripts this one uses, to where ygg is
  local ygg out
  # shellcheck disable=SC2016 # the person's shell expands it
  if ygg="$(type -P ygg)"; then out="$(printf %q "$(dirname "$ygg")/bifrost-beads")"; else out='"$(go env GOPATH)/bin/bifrost-beads"'; fi
  printf 'go build -C %q -o %s ./trackers/beads/cmd/bifrost-beads' "$(dirname "$YGG_SCRIPTS")/integrations/bifrost" "$out"
}
NEED_INTERFACE=2 # of `bifrost-beads version` (2 adds the auth dispatch: creds and env)
PROGRAM_IS="" PROGRAM_NUMBER="" PROGRAM_WHY=""
have_program() { # true when PROGRAM is one that this script can use; else PROGRAM_WHY says why not
  local line rc=0
  if [ -z "$PROGRAM_IS" ]; then
    PROGRAM_IS=bad
    if [ -z "$PROGRAM" ]; then PROGRAM_WHY="bifrost-beads is not found (BIFROST_BEADS_CMD, else PATH); build it: $(build_program)"
    elif [[ "$PROGRAM" != /* ]]; then PROGRAM_WHY="bifrost-beads is named as $PROGRAM, which is not an absolute path (BIFROST_BEADS_CMD, else PATH)"
    elif line="$(timeout -k 1 5 "$PROGRAM" version </dev/null 2>/dev/null)" || { rc=$?; false; } && [[ "$line" =~ ^bifrost-beads\ ([1-9][0-9]{0,5})$ ]] &&
      [ "${BASH_REMATCH[1]}" -ge "$NEED_INTERFACE" ]; then PROGRAM_IS=good PROGRAM_NUMBER="$line"
    elif [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ]; then PROGRAM_WHY="$PROGRAM did not answer version in 5 seconds; see why, or build it: $(build_program)"
    else PROGRAM_WHY="$PROGRAM is too old for this script, or broken: its version does not say bifrost-beads $NEED_INTERFACE or higher; build it: $(build_program)"; fi
  fi
  [ "$PROGRAM_IS" = good ]
}
need_program() { have_program || die "$PROGRAM_WHY" 2; } # before anything that is touched or starts
# A tracker that syncs lies outside every repository, which bifrost-beads refuses at each command. A link is followed.
need_outside_repository() {
  local d
  for d in "$DATA" "$(readlink -m -- "$DATA")"; do
    while :; do
      [ ! -e "$d/.git" ] || die "the data folder $DATA lies in the repository $d, where a tracker cannot sync; choose another data folder (TRACKER_DATA, or data in the config file)" 2
      [ "$d" != / ] && [ -n "$d" ] || break
      d="$(dirname "$d")"
    done
  done
}
# The settings of an entry that syncs. PSET is for the containers; HSET only for the marks, which need no engine.
HSET=(--scope "$DATA" --set sync=yes)
PSET=()
container_settings() { # after need_agent, so the public key is there (ssh only; the other kinds need no agent)
  case "$KIND" in
    dolthub)
      PSET=(--scope "$DATA" --set run=container --set "image=$IMAGE" --set "name=$NAME" --set "actor=${ACTOR:-agent}"
        --set auth=creds --set "creds=$CREDS" --set "remote=$REMOTE_URL") ;;
    s3)
      PSET=(--scope "$DATA" --set run=container --set "image=$IMAGE" --set "name=$NAME" --set "actor=${ACTOR:-agent}"
        --set auth=env --set "env=$REMOTE_ENV" --set "remote=$REMOTE_URL") ;;
    *)
      local print
      print="$(ssh-keygen -lf "$KEY.pub" | awk '{print $2}')"
      PSET=(--scope "$DATA" --set run=container --set "image=$IMAGE" --set "name=$NAME" --set "actor=${ACTOR:-agent}"
        --set "socket=$SOCK" --set "remote=git+ssh://git@github.com/$REPO.git" --set "fingerprint=$print") ;;
  esac
}
program() { "$engine_sh" run -- "$PROGRAM" "$@"; } # COMMAND ARGS...: in the engine's environment
# An earlier version of this script marked an unsent change in the data folder, under a lock file there. Its files are
# removed only under that lock, and once the new mark is there. The lock file is never removed: an older script may hold
# it open.
old_mark() {
  [ -e "$DATA/not-sent" ] || return 0
  have_program || { warn "$DATA/not-sent says that a change may be unsent, and it cannot be taken over: $PROGRAM_WHY"; return 0; }
  local free=""
  { exec 8>>"$DATA/lock"; } 2>/dev/null && flock -n 8 && free=yes
  if "$PROGRAM" mark "${HSET[@]}" && "$PROGRAM" status "${HSET[@]}" | grep '^unsent change: yes' >/dev/null; then
    [ -z "$free" ] || rm -f -- "$DATA/not-sent" "$DATA/last-sync"
  else warn "$DATA/not-sent says that a change may be unsent, and it cannot be taken over; run: $(self) sync"; fi
  exec 8>&-
}
# A dashboard that writes is marked as held for as long as it runs; one that ended is released. One that runs with no
# hold was started by an older script, and gets its hold.
release() {
  [ -d "$DATA" ] && [ -n "$PROGRAM" ] || return 0
  have_program || { warn "the mark of the dashboard's edits was not released: $PROGRAM_WHY"; return 0; }
  "$PROGRAM" mark "${HSET[@]}" --release || warn "the mark of the dashboard's edits could not be released"
}
dash_state() { # none, ro or rw; nothing when the engine does not say
  local names env
  names="$(pm container ls -a --filter "name=^$DASH\$" --format '{{.Names}}' 2>/dev/null)" || return 0
  grep -qxF -- "$DASH" <<<"$names" || { echo none; return 0; }
  env="$(pm container inspect --format '{{range .Config.Env}}{{println .}}{{end}}' "$DASH" 2>/dev/null)" || env=""
  if grep -qx 'SCOTTY_READ_ONLY=1' <<<"$env"; then echo ro; else echo rw; fi
}
hold() {
  have_program && [ -d "$DATA" ] || return 0
  "$PROGRAM" status "${HSET[@]}" 2>/dev/null | grep '^unsent change: .*held' >/dev/null ||
    "$PROGRAM" mark "${HSET[@]}" --hold || warn "the edits of the dashboard that runs could not be marked"
}
tend_dashboard() {
  case "$(dash_state)" in none | ro) release ;; rw) hold ;; esac
}

# --- containers
pm() { "$engine_sh" run -- podman "$@"; }
engine_ok() { "$engine_sh" check >/dev/null 2>&1; }
LIMITS=(--cpus 1 --memory 1g --userns=keep-id --cap-drop=ALL --security-opt=no-new-privileges --pull=never)
# The environment of the dashboard's container, which runs bd; bifrost-beads sets its own containers' alike. bd runs no
# hook, takes no git repository of the data folder and sends no usage event, and neither does the Dolt engine in it. git and ssh use the image's own settings
# and no others, git speaks ssh only and runs no hook, and Dolt's own ssh transport starts nothing.
BD_ENV=(
  -e GIT_DIR=/dev/null -e BD_NO_HOOKS=1 -e BD_DISABLE_METRICS=1 -e DOLT_METRICS_DISABLED=1
  -e GIT_CONFIG_COUNT=1 -e GIT_CONFIG_KEY_0=core.hooksPath -e GIT_CONFIG_VALUE_0=/dev/null
  -e GIT_CONFIG_GLOBAL=/dev/null -e GIT_CONFIG_NOSYSTEM=1 -e GIT_ALLOW_PROTOCOL=ssh
  -e "GIT_SSH_COMMAND=ssh -F /etc/ssh/ssh_config.d/00-ouroboric.conf" -e DOLT_SSH_COMMAND=/bin/false
)
need_database() { [ -d "$DATA/.beads" ] || die "there is no database in $DATA; run: $(self) setup" 3; }

not_synced() { echo "NOT SYNCED: $1" >&2; }
sync_now() { # pull, then push, by bifrost-beads; on a failure one line that starts NOT SYNCED: and 1
  local out rc=0 why safe="your changes are safe on this machine"
  out="$(program sync "${PSET[@]}" --wait "$LOCK_WAIT" 2>&1)" || rc=$?
  grep '^Notice:' <<<"$out" >&2 || true # what bd merged by itself
  if [ "$rc" -eq 0 ]; then say "synced: pulled, then pushed" >&2; return 0; fi
  why="$(grep -m 1 -E '^(not synced|bifrost-beads): ' <<<"$out")" || why="$(tail -n 1 <<<"$out")"
  why="${why#not synced: }"; why="${why#bifrost-beads: }"; why="${why:-bifrost-beads ended with exit $rc}"
  [ "$rc" -ne 120 ] || why="the sync did not run: $why"
  # The program's own advice names its commands, which this script does not have.
  case "$why" in
    *"holds another tracker"*)
      not_synced "the repository $REPO holds another tracker than this machine's copy; nothing was changed there; a person must decide: see 'If two copies disagree' in docs/2-engineering/task-tracker.md" ;;
    *"holds no tracker data"* | *"with no commit"*)
      not_synced "the repository $REPO holds no tracker; check the repository's name (TRACKER_REPO, or repository in the config file); $safe" ;;
    *"a person must decide"*)
      not_synced "this machine's copy and the repository's disagree (${why#*must decide: }); nothing was changed on either side; a person must decide: see 'If two copies disagree' in docs/2-engineering/task-tracker.md" ;;
    *"No remote is configured"* | *"disabled"* | *"skipping"*)
      not_synced "$why; $safe, but this database does not sync with a repository: correct that, then run: $(self) sync" ;;
    *) not_synced "$why; $safe; run: $(self) sync" ;;
  esac
  return 1
}

# reads ARGS...: true only when the whole command line is known to read (bd 1.4.2's command reference). What is not known
# counts as changing, and only costs a sync.
only_flags() { # "FLAG FLAG..." ARGS...: true when each argument that starts with - is one of the flags (or FLAG=value)
  local known=" $1 --json -q --quiet -v --verbose --no-color " a; shift
  for a in "$@"; do case "$a" in -*) [[ "$known" == *" ${a%%=*} "* ]] || return 1 ;; esac; done
}
reads() {
  local a
  for a in "$@"; do case "$a" in --help | -h) return 0 ;; esac; done # help prints usage and changes nothing, whatever command precedes it
  while [ $# -gt 0 ]; do case "$1" in --json | -q | --quiet | -v | --verbose | --no-color) shift ;; *) break ;; esac; done
  a="${1:-}"; [ $# -eq 0 ] || shift
  case "$a" in
    # No flag and no subcommand of these writes to the tracker.
    list | show | blocked | search | query | count | graph | children | history | diff | stale | stats | status) return 0 ;;
    types | statuses | where | info | version | help | --help | -h | --version | prime | export | memories | recall | lint) return 0 ;;
    # These write with some flag (--claim, --auto-merge, --fix, --fix-child-parent, --clean): only the reading flags count.
    ready)
      only_flags "-a --assignee --brief --exclude-label --exclude-type --explain --flat --gated --has-metadata-key --include-deferred --include-ephemeral -l --label --label-any --label-pattern --label-regex -n --limit --max-rows --metadata-field --mol --mol-type --offset --parent --plain --pretty -p --priority -s --sort -t --type -u --unassigned" "$@" ;;
    duplicates) only_flags "--dry-run" "$@" ;;
    doctor) only_flags "--agent --check --check-health --deep --perf --server" "$@" ;;
    comments) # bd takes flags before the word add, so that word anywhere counts
      only_flags "--local-time" "$@" || return 1
      for a in "$@"; do [ "$a" != add ] || return 1; done ;;
    # Groups: the verb must come right after the group's name. No flag of these verbs writes.
    *)
      case "$a ${1:-}" in
        "dep list" | "dep tree" | "dep cycles" | "label list" | "label list-all" | "config get" | "config list" | "conflicts list" | "conflicts show") return 0 ;;
        "epic status" | "kv get" | "kv list") return 0 ;;
      esac
      [ "$a ${1:-} ${2:-}" = "dolt remote list" ] ;;
  esac
}
bd_command() {
  local rc=0 changes=() lost=""
  local first=() a skip="" limit=120
  for a in "$@"; do # bd's command, past its global flags
    if [ -n "$skip" ]; then skip=""; continue; fi
    case "$a" in
      -C | --directory | --db | --database | --actor | --format | --dolt-auto-commit | --mem-profile) [ "${#first[@]}" -gt 0 ] || skip=1 ;;
      -*) ;;
      *) first+=("$a"); [ "${#first[@]}" -lt 3 ] || break ;;
    esac
  done
  case "${first[*]-} " in
    "sync "* | "federation "* | "dolt push "* | "dolt pull "* | "dolt remote reset-data "*) die "a bd command has no network here; run: $(self) sync" 2 ;;
    "bootstrap "*) die "the first copy of the tracker is made by: $(self) setup" 2 ;;
  esac
  need_outside_repository
  need_program
  [ "$KIND" = ssh ] && need_agent # the other kinds need no agent
  need_database
  container_settings
  old_mark
  reads "$@" || changes=(--changes)
  for a in "$@"; do case "$a" in - | --stdin | *=-) limit=600 ;; esac; done # a person may be typing
  program bd "${PSET[@]}" --wait "$LOCK_WAIT" --limit "$limit" ${changes[@]+"${changes[@]}"} -- "$@" || rc=$?
  if [ "$rc" -eq 124 ] || [ "$rc" -ge 128 ]; then
    [ "${#changes[@]}" -gt 0 ] || die "the command was ended (exit $rc)" "$rc"
    local wait=""
    # podman was killed, so nothing removed the container: it runs until the engine ends it at its limit.
    [ "$rc" -ne 137 ] || wait=" The container may run for up to $limit seconds more: wait that long."
    die "the command was ended (exit $rc): it may have made its change, and nothing was synced; the change stays marked.$wait Look with $(self) list or show, then run: $(self) sync" "$rc"
  fi
  case "$rc" in
    0) ;;
    120)
      if ! pm image exists "$IMAGE" >/dev/null 2>&1; then die "the command did not run: the image $IMAGE is missing; run: $(self) setup" 3; fi
      die "the command did not run: see the line above" "$rc" ;;
    126 | 127) die "the command did not run: bd could not be started (podman exit $rc)" "$rc" ;;
    *) # podman's 125 or a refusal of bifrost-beads, or an engine that is gone: whether bd ran is not known
      if ! engine_ok; then lost="the engine does not answer"
      elif [ "$rc" -eq 125 ]; then
        if ! pm image exists "$IMAGE" >/dev/null 2>&1; then die "the command did not run: the image $IMAGE is missing; run: $(self) setup" 3; fi
        lost="bifrost-beads or podman failed (exit 125)"
      fi ;;
  esac
  if [ -n "$lost" ]; then
    [ "${#changes[@]}" -gt 0 ] || die "the command did not finish: $lost" "$rc"
    die "the command may not have run: $lost. When that is fixed, look with $(self) list or show before you repeat it" "$rc"
  fi
  if [ "${#changes[@]}" -gt 0 ] && [ -z "${TRACKER_NO_SYNC:-}" ]; then
    [ "$(dash_state)" != rw ] || hold # a sync removes the mark, and the dashboard's edits come after it
    sync_now || true
  fi
  exit "$rc"
}

# --- the dashboard
dash_running() { # an engine that does not answer ends the script with exit 2
  local names
  names="$(pm container ls -a --filter "name=^$DASH\$" --format '{{.Names}}')" || exit 2
  grep -qxF -- "$DASH" <<<"$names"
}
exists() { # KIND REF: podman's yes (0) or no (1); any other answer is an engine error, never a no
  local rc=0
  pm "$1" exists "$2" >/dev/null || rc=$?
  [ "$rc" -le 1 ] || die "podman $1 exists $2 failed (exit $rc)" 2
  return "$rc"
}
dash_start() { # PORT WRITE
  local mode=(-e SCOTTY_READ_ONLY=1)
  [ -z "$2" ] || mode=()
  need_outside_repository
  [ -z "$2" ] || need_program
  [ "$KIND" = ssh ] && need_agent # the other kinds need no agent
  need_database
  old_mark
  if dash_running; then tend_dashboard; say "the dashboard is already running on http://$(pm container port "$DASH" 3000); to change it, run $(self) dashboard stop first"; return 0; fi
  exists image "$IMAGE" || die "the image $IMAGE is missing; run: $(self) setup" 3
  exists network "$DASH" || pm network create --internal "$DASH" >/dev/null || die "the network $DASH could not be made"
  [ "$(pm network inspect --format '{{.Internal}}' "$DASH")" = true ] || die "the network $DASH is not internal, so the dashboard would have a route out; remove it, then start again"
  release
  # Held before it starts: an edit there is not seen here.
  [ -z "$2" ] || "$PROGRAM" mark "${HSET[@]}" --hold || die "the dashboard's edits cannot be marked, so it is not started"
  pm run -d --rm --name "$DASH" "${LIMITS[@]}" "${BD_ENV[@]}" --network "$DASH" -p "127.0.0.1:$1:3000" ${mode[@]+"${mode[@]}"} \
    -e "BEADS_ACTOR=${ACTOR:-dashboard}" -e BEADS_REPO=/ouroboric -e POSTHOG_KEY= \
    -v "$DATA:/ouroboric:z" "$IMAGE" >/dev/null || { [ -z "$2" ] || release; die "the dashboard did not start"; }
  say "the dashboard is on http://127.0.0.1:$1 ($([ -n "$2" ] && echo "you can edit; run $(self) sync to send the edits" || echo "read-only"))"
}

# --- setup
LEFT=()
left() { LEFT+=("$1"); }
host_key_check() {
  local pinned now
  pinned="$(cut -d' ' -f2- "$RECIPE/known_hosts")"
  now="$(curl -sSf --max-time 20 https://api.github.com/meta | jq -r '.ssh_keys[]')" || die "GitHub's meta page did not answer"
  if grep -qxF -- "$pinned" <<<"$now"; then say "the pinned host key is one that GitHub publishes"; return 0; fi
  die "GitHub does not publish the pinned host key ($RECIPE/known_hosts). Nothing was changed: check GitHub's page on its SSH key fingerprints, then change the file in a pull request"
}
# ask_github: set GH to tracker (GitHub takes the key, and the repository holds a tracker), none (it holds no tracker),
# denied, or unknown (with GH_WHY). It uses the host's git, the agent's key alone and the pinned host key, and shares no
# connection as the image does, so that no control socket is made on the host.
GH="" GH_WHY=""
ask_github() {
  local out rc=0 ssh
  ssh="ssh -o ControlMaster=no -o ControlPath=none -F $(printf '%q' "$RECIPE/ssh_config") -o GlobalKnownHostsFile=$(printf '%q' "\"$RECIPE/known_hosts\"") -o IdentityFile=none -o ConnectTimeout=20"
  out="$(SSH_AUTH_SOCK="$SOCK" GIT_SSH_COMMAND="$ssh" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0 \
    git ls-remote "ssh://git@github.com/$REPO.git" refs/dolt/data 2>&1)" || rc=$?
  if [ "$rc" -eq 0 ]; then
    if grep -q 'refs/dolt/data$' <<<"$out"; then GH=tracker; else GH=none; fi
  elif grep -q 'Host key verification failed' <<<"$out"; then
    GH=unknown GH_WHY="GitHub showed another host key than the pinned one; run: $(self) setup --check-host-key"
  elif grep -qE 'Permission denied|Repository not found' <<<"$out"; then GH=denied
  else GH=unknown GH_WHY="GitHub could not be asked: $(grep '[^[:space:]]' <<<"$out" | head -n 1)"; fi
}
build_image() {
  local src base="localhost/$NAME-base:$RECIPE_ID" p
  local limits=(--cpu-period 100000 --cpu-quota 400000 --memory 4g)
  [ "$KIND" = ssh ] && need_agent # a build runs containers too; the other kinds need no agent
  src="$(mktemp -d)"
  # shellcheck disable=SC2064 # the folder of now
  trap "rm -rf -- $(printf '%q' "$src")" EXIT
  g() { GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0 git -C "$src" "$@"; }
  say "the image: fetching the dashboard's source at $SCOTTY_COMMIT"
  if ! g init -q || ! g fetch -q --depth 1 "$SCOTTY_URL" "$SCOTTY_COMMIT" || ! g checkout -q --detach FETCH_HEAD; then
    die "the dashboard's source could not be fetched"
  fi
  [ "$(g rev-parse HEAD)" = "$SCOTTY_COMMIT" ] || die "the fetched source is not the pinned commit; nothing was built"
  for p in scotty-local.patch scotty-pins.patch; do g apply "$RECIPE/$p" || die "$p does not apply; nothing was built"; done
  say "the image: building it, which takes some minutes"
  pm build "${limits[@]}" -t "$base" --build-arg "NODE_IMAGE=$NODE_IMAGE" --build-arg "BD_VERSION=$BD_VERSION" \
    --build-arg "BD_SHA256_AMD64=$BD_SHA256_AMD64" --build-arg "BD_SHA256_ARM64=$BD_SHA256_ARM64" -f "$src/Dockerfile" "$src" || die "the build failed"
  pm build "${limits[@]}" --pull=never -t "$IMAGE" --build-arg "BASE=$base" -f "$RECIPE/Containerfile" "$RECIPE" || die "the build failed"
}
clone_database() { # REMOTE-LABEL: bifrost-beads moves the copy into place only when it is whole and a sync would run with it
  mkdir -p "$DATA"
  container_settings
  { program bootstrap "${PSET[@]}" 2>&1 | sed -u '/^bifrost-beads: /s/bootstrap/the first copy/g'; } >&2 ||
    die "the database could not be cloned from ${1:-$REPO}"
}
finish_setup() {
  [ "${#LEFT[@]}" -gt 0 ] || { say "setup is done; try: $(self) ready"; return 0; }
  say "left to do:"
  for x in "${LEFT[@]}"; do echo "  - $x"; done
  return 3
}
setup_remote() { # KIND: dolthub or s3. No key, no agent, no GitHub: the remote's own credential is the only one.
  local creds_ok=1 env_ok=1
  case "$1" in
    dolthub)
      if [ -d "$CREDS" ]; then say "credentials: $CREDS is there"
      else left "run dolt login, then: $(self) setup"; creds_ok=0; fi ;;
    s3)
      if [ -n "$REMOTE_ENV" ]; then say "credentials: the variable names of remote_env"
      else left "set remote_env (comma-separated variable names, no values) in the config file, then run: $(self) setup"; env_ok=0; fi ;;
  esac
  [ -n "$REMOTE_URL" ] || left "set the remote (TRACKER_REMOTE, or remote in the config file), then run: $(self) setup"

  # Build and tagging wait for the prerequisites above, as the SSH path waits for the agent: a first setup
  # with no credential or no remote reports what is left to do without building first.
  if [ "$creds_ok" -eq 0 ] || [ "$env_ok" -eq 0 ] || [ -z "$REMOTE_URL" ]; then
    if exists image "$IMAGE"; then say "image: $IMAGE is there"
    else left "build the image, when the steps above are done: $(self) setup"; fi
  elif exists image "$IMAGE"; then say "image: $IMAGE is there"
  else build_image; say "image: built $IMAGE"; fi
  if [ "$creds_ok" -eq 1 ] && [ "$env_ok" -eq 1 ] && [ -n "$REMOTE_URL" ] && exists image "$IMAGE"; then
    if pm tag "$IMAGE" "$STABLE"; then say "image: tagged $STABLE"
    else left "give the image its stable tag $STABLE: $(self) setup"; fi
  fi

  if [ -d "$DATA/.beads" ]; then say "database: $DATA is there"
  elif [ "$creds_ok" -eq 0 ] || [ "$env_ok" -eq 0 ] || [ -z "$REMOTE_URL" ]; then
    left "clone the database, when the steps above are done: $(self) setup"
  else clone_database "$REMOTE_URL"; say "database: cloned $REMOTE_URL into $DATA"; fi

  finish_setup
}
setup() { # AUTOSTART
  local add rc x
  need_outside_repository
  need_program
  "$engine_sh" check >/dev/null || die "the engine does not answer; nothing was changed" 2
  say "engine: it answers"

  rc=0
  case "$KIND" in
    dolthub | s3) setup_remote "$KIND" || rc=$?; return "$rc" ;;
    ssh) ;;
  esac

  if [ -e "$KEY" ]; then say "key: $KEY is there"
  elif [ -e "$KEY.pub" ]; then say "key: only $KEY.pub is here, so another agent must hold the key"
  elif terminal; then
    say "key: making $KEY. Type a passphrase: it protects the key when this machine is lost"
    (umask 077; mkdir -p "$(dirname "$KEY")")
    ssh-keygen -t ed25519 -C task-tracker-deploy -f "$KEY" || die "the key was not made"
  else left "make the deploy key, in a terminal: $(self) setup"; fi
  if [ -e "$KEY" ] && [ ! -f "$KEY.pub" ]; then left "write the public key again: ssh-keygen -y -f $(printf '%q' "$KEY") > $(printf '%q' "$KEY.pub")"; fi

  AG=off
  if [ -f "$KEY.pub" ]; then
    rc=0; agent_start || rc=$?
    [ "$rc" -eq 0 ] || left "have the agent hold the key: $(self) agent start"
  fi

  GH=""
  if [ "$AG" = ready ]; then
    ask_github
    if [ "$GH" = denied ]; then
      add=(repo deploy-key add "$KEY.pub" --repo "$REPO" --title "task-tracker $(uname -n)" -w)
      say "GitHub: it does not take this machine's key yet. This command registers it (it needs your admin rights on $REPO):"
      printf '  gh'; printf ' %q' "${add[@]}"; echo
      if terminal && command -v gh >/dev/null 2>&1 && ask "Run it now, with your own gh login?"; then
        # Without a token of the environment: that one may be the bot's.
        if env -u GH_TOKEN -u GITHUB_TOKEN gh "${add[@]}"; then ask_github; else warn "gh failed"; fi
      fi
    fi
    case "$GH" in
      denied) left "register the deploy key with the gh command above, then run: $(self) setup" ;;
      unknown) left "$GH_WHY" ;;
      *) say "GitHub: it takes the key for $REPO" ;;
    esac
  fi

  if exists image "$IMAGE"; then say "image: $IMAGE is there"
  elif [ "$AG" != ready ]; then left "build the image, when the agent holds the key: $(self) setup"
  else build_image; say "image: built $IMAGE"; fi
  # A factory.yaml names the image by this tag, which does not change with the recipe.
  if exists image "$IMAGE"; then
    if pm tag "$IMAGE" "$STABLE"; then say "image: tagged $STABLE"
    else left "give the image its stable tag $STABLE: $(self) setup"; fi
  fi

  if [ -d "$DATA/.beads" ]; then say "database: $DATA is there"
  elif [ "$GH" = tracker ]; then clone_database "$REPO"; say "database: cloned $REPO into $DATA"
  elif [ "$GH" = none ]; then left "$REPO holds no tracker (no refs/dolt/data): check the repository's name. This script does not start a new tracker"
  else left "clone the database, when the steps above are done: $(self) setup"; fi

  rc=0
  if our_unit && unit_current; then say "autostart: installed"
  elif our_unit && [ -z "$1" ]; then left "renew the autostart, which is for another socket: $(self) agent autostart on"
  elif [ -n "$1" ]; then autostart_on || rc=$?
  elif terminal && has_systemd && ask "Start the agent, empty, at login? You still type the passphrase once per login."; then autostart_on || rc=$?
  else say "autostart: not installed (optional: $(self) agent autostart on)"; fi
  [ "$rc" -eq 0 ] || left "the autostart, see above"

  finish_setup
}
# stable_status MISSING: says when the stable tag, which a factory.yaml names, is not the image of the recipe. MISSING
# is 1 when that image is not built.
stable_status() {
  local own="" tag
  tag="$(pm image inspect --format '{{.Id}}' "$STABLE" 2>/dev/null)" || tag=""
  if [ -z "$tag" ]; then
    [ "$1" -ne 0 ] || echo "            $STABLE is missing: run: $(self) setup"
  else
    [ "$1" -ne 0 ] || own="$(pm image inspect --format '{{.Id}}' "$IMAGE" 2>/dev/null)" || own=""
    [ "$tag" != "$own" ] || return 0
    echo "            $STABLE is another image: run: $(self) setup"
  fi
  [ "$1" -ne 0 ]
}
show_status() {
  local rc=0 last="never" img=0 out unsent
  need_outside_repository
  echo "remote:     $KIND ($(remote_auth))"
  if [ "$KIND" = ssh ]; then
    agent_state
    echo "agent:      $WHY"
    [ "$AG" != ready ] && rc=3
  else
    echo "agent:      n/a: $KIND needs no agent"
  fi
  pm image exists "$IMAGE" >/dev/null 2>&1 || img=$?
  case "$img" in
    0) echo "image:      $IMAGE" ;;
    1) echo "image:      missing (run: $(self) setup)"; rc=3 ;;
    *) echo "image:      the engine does not answer"; rc=3 ;;
  esac
  [ "$img" -gt 1 ] || stable_status "$img" || rc=3
  if [ -d "$DATA/.beads" ]; then echo "database:   $DATA"; else echo "database:   missing (run: $(self) setup)"; rc=3; fi
  if have_program; then echo "program:    $PROGRAM ($PROGRAM_NUMBER)"; else echo "program:    $PROGRAM_WHY"; rc=3; fi
  if have_program && [ -d "$DATA/.beads" ]; then
    old_mark
    [ "$img" -gt 1 ] || tend_dashboard
    echo "sync check: not known: bifrost-beads checks the data folder only when it syncs (run: $(self) sync)"
    if out="$("$PROGRAM" status "${HSET[@]}")"; then
      last="$(sed -n 's/^last sync: //p' <<<"$out")"
      unsent="$(sed -n 's/^unsent change: //p' <<<"$out")"
      [ "$unsent" = no ] || last="$last; there may be changes that are not sent (run: $(self) sync)"
    else last="not known"; rc=3; fi
    echo "last sync:  $last"
  fi
  if [ "$img" -gt 1 ]; then echo "dashboard:  the engine does not answer"
  elif dash_running; then echo "dashboard:  http://$(pm container port "$DASH" 3000)"
  else echo "dashboard:  not running"; fi
  return "$rc"
}

# --- commands
cmd="$1"
case "$cmd" in
  setup)
    [ $# -le 2 ] || bad_usage
    case "${2:-}" in "") setup "" ;; --autostart) setup yes ;; --check-host-key) host_key_check ;; *) bad_usage ;; esac ;;
  agent)
    case "$#:${2:-} ${3:-}" in
      "2:start ") agent_start ;;
      "2:stop ") agent_stop ;;
      "2:status ") agent_state; say "$WHY"; [ "$AG" = ready ] || exit 3 ;;
      "3:autostart on") autostart_on ;;
      "3:autostart off") autostart_off ;;
      *) bad_usage ;;
    esac ;;
  sync)
    [ $# -eq 1 ] || bad_usage
    need_outside_repository; need_program; [ "$KIND" = ssh ] && need_agent; need_database
    engine_ok || die "the engine does not answer; nothing was synced" 2
    container_settings; old_mark; tend_dashboard
    sync_now ;;
  status) [ $# -eq 1 ] || bad_usage; show_status ;;
  base-image)
    [ $# -eq 1 ] || bad_usage
    # The intermediate base image (build_image's first build), local
    # and as published to GHCR by scripts/publish-beads-base.sh.
    printf '%s\n' "localhost/$NAME-base:$RECIPE_ID" \
      "ghcr.io/ouroboric-dev/board-beads-base:bd$BD_VERSION-$RECIPE_ID" ;;
  dashboard)
    sub="${2:-}" write=""
    shift; [ $# -eq 0 ] || shift
    [ "$sub" = start ] || [ $# -eq 0 ] || bad_usage
    while [ $# -gt 0 ]; do
      case "$1" in
        --port) [ $# -ge 2 ] || bad_usage; PORT="$2"; shift 2 ;;
        --write) write=yes; shift ;;
        *) bad_usage ;;
      esac
    done
    case "$sub" in
      start) check_port "$PORT"; dash_start "$PORT" "$write" ;;
      stop)
        # Before it stops: the edits of one that an older script started are marked only by the hold made here.
        if dash_running; then tend_dashboard; pm stop -t 2 "$DASH" >/dev/null; say "the dashboard is stopped"; else say "the dashboard is not running"; fi
        release ;;
      status)
        if dash_running; then tend_dashboard; say "the dashboard is on http://$(pm container port "$DASH" 3000)"
        else release; say "the dashboard is not running"; exit 3; fi ;;
      *) bad_usage ;;
    esac ;;
  bd) shift; [ $# -gt 0 ] || bad_usage; bd_command "$@" ;;
  *) bd_command "$@" ;;
esac
