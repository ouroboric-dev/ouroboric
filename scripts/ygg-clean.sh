#!/usr/bin/env bash
# Find what runs that have ended left in the engine: `ygg doctor` on each project, which names the empty pods, the
# leftover containers and the gateways' containers and networks of that project's runs. It removes nothing: the summary
# gives the command that does, `ygg run clean --project P --config C --apply` (without --apply it prints its plan).
#   ygg-clean.sh [--dry-run] [--folder DIR] [--keep PROJECT]... [PROJECT...]
# The projects are the PROJECTs named, or every folder that holds .factory/runs at DIR, DIR/NAME or DIR/NAME/SUB
# (default: the work folder, as lib/ygg-home.sh resolves it), so DIR/smoke-real-TIME/project and DIR/proof-NAME-TIME/project. DIR/hidden-suites and
# DIR/dc are never entered. A run may work in a copy of its project, which holds the run's records:
# DIR/runs/ID/NAME, with DIR/runs/ID/copy.json, which names the project. Each copy is looked at as a project of its own,
# with the same care about a live run. A --keep of a project keeps its copies, and a PROJECT that has runs only in copies
# stands for them. A PROJECT (and a --keep) is a name under DIR, else a folder. --keep P also keeps every
# project inside the folder P, so `--keep DIR/proof-r1-X` keeps that proof run's project. A PROJECT or --keep under
# DIR/hidden-suites is refused by its path, before the folder is entered.
#   * A project is skipped when a run of it is live, or when the script cannot tell; the summary says which. For the
#     project's runs lock and each run's lock it reads the signal that Odin's internal/lock leaves, by the same rule:
#     the lock is held when a FLOCK line of /proc/locks has the file's device and inode, or has its inode and the
#     process id that the lock file names (`<pid> <start>`), for a process that started then; else when a process of a
#     line with that inode has the file open (/proc/PID/fd). It cannot tell when such an fd folder cannot be read.
#     A list over 2048 bytes can lack a held lock, so it is read up to 20 times, and when the lock file names a live
#     process, that process's open files are looked at too. The list is read with a 64 KiB buffer.
#   * A lock file that any process has open also speaks for a live run. When nothing else does, the script looks again
#     after a moment, since a reader has the file open for a moment too.
#   * The project's runs lock is looked at again, on fresh readings, before the answer: every run that starts or
#     resumes takes it, so one that started while the script looked at the project is seen. A run that was started in
#     another process id namespace, such as inside a container, is not seen.
#     The checks never take a lock and never signal a process. When the locks file or /proc cannot be read at the
#     start, the script refuses (exit 2) before any doctor runs; when the list cannot be read later, it skips the
#     project.
#   * The config is the one a run recorded (config_path in its run.json, newest run first), else PROJECT/factory.yaml
#     or factory.yaml beside the project. For a copy it is the recorded one alone, since the files in a copy are the
#     run's work. A project with no config is skipped with a message.
#   * It runs `ygg doctor --project P --config C` (YGG_CMD, default ygg), with the engine environment of
#     ygg-engine.sh (YGG_ENGINE_CHECK=0 skips it). The summary lists the projects checked, kept, skipped (and why)
#     and failed, what doctor said that their runs left, and for each project the command that removes it.
#   * --dry-run lists the doctor commands it would run and changes nothing; it does not call the engine.
# It never deletes a run folder, a project or an image, and never starts, stops or restarts the engine.
# Exit: 0 done, 1 a doctor failed, 2 a refusal. For tests: YGG_LOCKS_FILE (default /proc/locks) and YGG_PROC_DIR
# (default /proc).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=yggdrasil-scripts.sh
. "$HERE/yggdrasil-scripts.sh" # sets YGG_SCRIPTS: the helpers moved to yggdrasil (B-541, B-567)
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YGG_SCRIPTS/lib/ygg-home.sh"
dir="" dry=0
keeps=() named=()
usage() { echo "usage: ygg-clean.sh [--dry-run] [--folder DIR] [--keep PROJECT]... [PROJECT...]" >&2; exit 2; }
fail() { echo "ygg-clean: $*" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) dry=1; shift ;;
    --folder) [ $# -ge 2 ] || usage; dir="$2"; shift 2 ;;
    --keep) [ $# -ge 2 ] || usage; keeps+=("$2"); shift 2 ;;
    -*) usage ;;
    *) named+=("$1"); shift ;;
  esac
done
dir="$(ygg_folder "$dir")" || exit 2
[ -d "$dir" ] || fail "no folder at $dir (--folder)"
dir="$(cd -P "$dir" && pwd -P)"
ygg="${YGG_CMD:-ygg}"
read -r -a ygg_arr <<<"$ygg"
command -v -- "${ygg_arr[0]}" >/dev/null 2>&1 || fail "no ygg on the path (YGG_CMD names how it runs)"
locks="${YGG_LOCKS_FILE:-/proc/locks}" proc="${YGG_PROC_DIR:-/proc}"
{ [ -f "$locks" ] && [ -r "$locks" ]; } || fail "cannot tell whether a run is live: $locks cannot be read; nothing was run"
{ [ -d "$proc" ] && [ -r "$proc" ]; } || fail "cannot tell whether a run is live: $proc cannot be read; nothing was run"
hidden="$dir/hidden-suites"

# lexical PATH: PATH made absolute with . and .. removed, from its text alone (no folder is entered or read).
lexical() {
  local p="$1" part
  local -a parts segs=()
  case "$p" in /*) ;; *) p="$PWD/$p" ;; esac
  IFS=/ read -r -a parts <<<"$p"
  for part in "${parts[@]}"; do
    case "$part" in
      '' | .) ;;
      ..) [ "${#segs[@]}" -eq 0 ] || unset 'segs[${#segs[@]}-1]' ;;
      *) segs+=("$part") ;;
    esac
  done
  local IFS=/
  echo "/${segs[*]}"
}
under_hidden() { case "$1/" in "$hidden"/*) return 0 ;; esac; return 1; }
# abs ARG: a name under DIR, else a folder, as an absolute path without links; fails when neither exists. A path
# under DIR/hidden-suites is refused from its text before it is entered, and again once its links are resolved.
abs() {
  local c p
  local -a cands=("$dir/$1" "$1")
  case "$1" in /*) cands=("$1") ;; esac
  for c in "${cands[@]}"; do
    if under_hidden "$(lexical "$c")"; then fail "$1 is under $hidden, which this script never enters"; fi
  done
  for c in "${cands[@]}"; do
    [ -d "$c" ] || continue
    p="$(cd -P "$c" && pwd -P)"
    if under_hidden "$p"; then fail "$1 is under $hidden, which this script never enters"; fi
    echo "$p"; return 0
  done
  return 1
}
# The signal of a live run. lock.go of Odin (internal/lock, HeldOrUnknown) is the rule that this follows.
# A list of at most this many bytes lacks no lock; a longer one is read up to looks times, for each project.
short_list=2048 looks=20
# read_lists: the readings of the list for one project, in lists[]; list_failed is set when one could not be read.
read_lists() {
  local i list
  lists=() list_failed=0
  for ((i = 0; i < looks; i++)); do
    if ! list="$(dd if="$locks" bs=65536 status=none 2>/dev/null && printf x)"; then list_failed=1; return 0; fi
    list="${list%x}"
    lists+=("$list")
    [ "${#list}" -gt "$short_list" ] || return 0
  done
}
# proc_stat PID: sets pstate and pstart, the state and the start time of the process; both empty when it has none.
proc_stat() {
  local s="" f
  local -a a
  pstate="" pstart=""
  { IFS= read -r -d '' s <"$proc/$1/stat"; } 2>/dev/null || true
  [[ $s == *')'* ]] || return 0
  f="${s##*)}"
  read -r -d '' -a a <<<"$f" || true
  pstate="${a[0]:-}" pstart="${a[19]:-}"
}
# read_entry LOCKFILE: sets epid and estart from the one line `<pid> <start>` of the file; both empty when it has none.
read_entry() {
  local b
  epid="" estart=""
  [ -f "$1" ] || return 0
  b="$({ head -c 33 -- "$1" | tr '\0' x; } 2>/dev/null && printf x)" || return 0
  b="${b%x}"
  [[ $b =~ ^([1-9][0-9]{0,9})\ ([1-9][0-9]{0,19})$'\n'$ ]] || return 0
  epid="${BASH_REMATCH[1]}" estart="${BASH_REMATCH[2]}"
}
# has_open PID LOCKFILE: 0 when the process has the file open, 1 when it does not, 2 when that cannot be looked at. It
# stats what the fd links lead to and opens none of it.
has_open() {
  local fds="$proc/$1/fd" e out bad=0
  local -a entries
  out="$(find "$fds" -mindepth 1 -maxdepth 1 2>/dev/null)" || return 2
  [ -n "$out" ] || return 1
  mapfile -t entries <<<"$out"
  for e in "${entries[@]}"; do
    [ ! "$e" -ef "$2" ] || return 0
    [ ! -e "$e" ] || continue
    # one that was closed meanwhile says nothing; any other failure to look does
    out="$(LC_ALL=C stat -L -c '' -- "$e" 2>&1)" || [[ $out == *'No such file or directory'* ]] || bad=2
  done
  [ "$bad" -eq 0 ] && return 1
  return 2
}
# signal LOCKFILE: 0 when a process holds the lock, 1 when none does, 2 when it cannot tell (why says why). It never
# takes the lock.
signal() {
  local f="$1" out d ino maj min id list type pid lid r unsure=0 lives sure
  local -a pids
  why=""
  if ! out="$(LC_ALL=C stat -c '%d %i' -- "$f" 2>&1)"; then
    case "$out" in *'No such file or directory'* | *'Not a directory'*) return 1 ;; esac
    why="$f cannot be looked at"; return 2
  fi
  read -r d ino <<<"$out"
  maj=$(( ((d >> 8) & 0xfff) | ((d >> 32) & ~0xfff) ))
  min=$(( (d & 0xff) | ((d >> 12) & ~0xff) ))
  printf -v id '%02x:%02x:%d' "$maj" "$min" "$ino"
  read_entry "$f"
  for list in "${lists[@]}"; do
    pids=() sure=$(( ${#list} <= short_list ))
    # most lists hold no line of this inode, and reading each line of each takes long
    if [[ $list == *":$ino "* ]]; then
      while read -r _ type _ _ pid lid _; do
        [ "$type" = FLOCK ] || continue
        [ "$lid" != "$id" ] || return 0
        [ "${lid##*:}" = "$ino" ] || continue
        if [[ $pid =~ ^[1-9][0-9]*$ ]]; then pids+=("$pid")
        else unsure=1 why="a line of the list of locks names no process"; fi
      done <<<"$list"
    fi
    lives=0
    if [ -n "$epid" ]; then proc_stat "$epid"; [ "$pstart" != "$estart" ] || lives=1; fi
    if [ "$lives" = 1 ]; then
      case " ${pids[*]} " in *" $epid "*) return 0 ;; esac
      # a long list may lack the line: ask the process that the file names, unless it has ended
      [ "$sure" = 1 ] || [ "$pstate" = Z ] || pids+=("$epid")
    fi
    for pid in "${pids[@]}"; do
      r=0; has_open "$pid" "$f" || r=$?
      case "$r" in
        0) return 0 ;;
        2) unsure=1 why="the open files of process $pid cannot be read" ;;
      esac
    done
  done
  if [ "$list_failed" = 1 ]; then why="the list of locks could not be read"; return 2; fi
  [ "$unsure" = 0 ] || return 2
  return 1
}
# opened: the files the processes have open, one "PID TARGET" line each, from the PROC/PID/fd links. It is read
# again for each project, so it is current when that project's doctor is decided. A process this user cannot read
# is not listed; ygg runs as this user.
opened() {
  find "$proc"/[0-9]*/fd -mindepth 1 -maxdepth 1 -type l -printf '%h %l\n' 2>/dev/null |
    awk -v n="${#proc}" '{ h = $1; pid = substr(h, n + 2); sub(/\/fd$/, "", pid); t = substr($0, length(h) + 2)
      if (pid ~ /^[0-9]+$/ && t ~ /^\//) print pid, t }' || true
}
# open_by LOCKFILE: print the PID of a process that has LOCKFILE open, from $open_now; fails when none has.
open_by() {
  local f
  [ -e "$1" ] || return 1
  f="$(readlink -f -- "$1")"
  awk -v f="$f" 'substr($0, index($0, " ") + 1) == f { print $1; found = 1; exit } END { exit !found }' <<<"$open_now"
}
# still_open_by LOCKFILE: as open_by, and when a process has it open, it looks again after a moment: a reader of the
# file has it open for that moment only. The PID is of the second look.
still_open_by() {
  open_by "$1" >/dev/null || return 1
  sleep 0.5
  local open_now
  open_now="$(opened)"
  open_by "$1"
}
# lock_of LOCKFILE: judge one lock. It sets live when a process holds it or has it open (0), and else unsure, when it
# is the first that cannot tell (1).
lock_of() {
  local f="$1" r=0 pid run
  run="$(basename "${f%/lock}")"
  signal "$f" || r=$?
  if [ "$r" -eq 0 ]; then
    if [ "${f##*/}" = runs.lock ]; then live="a ygg process holds the project's runs lock"
    else live="run $run is live (a process holds its lock)"; fi
    return 0
  fi
  if pid="$(still_open_by "$f")"; then
    if [ "${f##*/}" = runs.lock ]; then live="a ygg process ($pid) has the project's runs lock open"
    else live="run $run is live (process $pid has its lock open)"; fi
    return 0
  fi
  if [ "$r" -eq 2 ] && [ -z "$unsure" ]; then
    if [ "${f##*/}" = runs.lock ]; then unsure="cannot tell whether a ygg holds the project's runs lock: $why"
    else unsure="cannot tell whether run $run is live: $why"; fi
  fi
  return 1
}
# live_of PROJECT: sets live, why a doctor must not run on it: a run of it is live, or it cannot tell. Empty when no
# run is. A lock that is held outweighs one that it cannot tell of.
live_of() {
  local p="$1" d runs_lock="$1/.factory/locks/runs.lock" unsure=""
  live=""
  open_now="$(opened)"
  read_lists
  if [ ! -r "$p/.factory/runs" ] || [ ! -x "$p/.factory/runs" ]; then
    live="cannot tell whether a run is live: $p/.factory/runs cannot be read"; return 0
  fi
  ! lock_of "$runs_lock" || return 0
  for d in "$p"/.factory/runs/*/; do
    [ -d "$d" ] || continue # the pattern itself, when there is no run
    ! lock_of "${d}lock" || return 0
  done
  # What was read above is from before the runs were looked at. A run that has started since holds the runs lock.
  open_now="$(opened)"
  read_lists
  ! lock_of "$runs_lock" || return 0
  live="$unsure"
}

# is_copy PROJECT: 0 when it is the copy of a project that a run works in: DIR/runs/ID/NAME, or a folder beside a
# copy.json, wherever its work folder is.
is_copy() { [ -e "${1%/*}/copy.json" ] || [[ $1 == "$dir"/runs/*/* && $1 != "$dir"/runs/*/*/* ]]; }
# project_of PROJECT: print the project that a copy is of, as its copy.json names it, else PROJECT itself.
project_of() {
  local of=""
  if is_copy "$1"; then
    of="$(python3 -I -c 'import json, sys; print(json.load(open(sys.argv[1], encoding="utf-8"))["project"])' "${1%/*}/copy.json" 2>/dev/null)" ||
      { of=""; echo "ygg-clean: cannot tell which project the copy $1 is of: ${1%/*}/copy.json cannot be read" >&2; }
    under_hidden "$(lexical "$of")" || [ ! -d "$of" ] || of="$(cd -P "$of" && pwd -P)"
  fi
  echo "${of:-$1}"
}
# The copies that hold a run's records. One that is being made holds none yet. ygg makes no link here, so none is followed.
copies=()
for sub in "$dir"/runs/*/*/; do
  sub="${sub%/}"
  if [ -L "$sub" ] || [ -L "${sub%/*}" ]; then continue; fi
  [ ! -d "$sub/.factory/runs" ] || copies+=("$sub")
done

# The projects. The folders under DIR are walked by name, so a folder that is skipped is never listed.
projects=()
if [ "${#named[@]}" -gt 0 ]; then
  for n in "${named[@]}"; do
    p="$(abs "$n")" || { r=$?; [ "$r" -ne 2 ] || exit 2; fail "no folder $dir/$n (nor $n)"; }
    if [ -d "$p/.factory/runs" ]; then projects+=("$p"); continue; fi
    found=0
    for c in "${copies[@]}"; do
      [ "$(project_of "$c")" = "$p" ] || continue
      projects+=("$c"); found=1
    done
    [ "$found" -eq 1 ] || fail "$p holds no .factory/runs, and no copy in $dir/runs is of it, so it is not a project"
  done
else
  [ ! -d "$dir/.factory/runs" ] || projects+=("$dir")
  for top in "$dir"/*/; do
    top="${top%/}"
    case "${top##*/}" in hidden-suites | dc | '*') continue ;; esac
    [ ! -d "$top/.factory/runs" ] || projects+=("$top")
    for sub in "$top"/*/; do
      sub="${sub%/}"
      [ ! -d "$sub/.factory/runs" ] || projects+=("$sub")
    done
  done
  projects+=("${copies[@]}")
fi
keep_abs=()
for k in "${keeps[@]}"; do
  ka="$(abs "$k")" || { r=$?; [ "$r" -ne 2 ] || exit 2; fail "no folder $dir/$k (nor $k) to keep"; }
  keep_abs+=("$ka")
done

# The engine environment: once, for the real clean. A dry run does not call the engine.
if [ "$dry" -eq 0 ] && [ "${YGG_ENGINE_CHECK:-1}" = 1 ]; then
  engine_env="$("$YGG_SCRIPTS/ygg-engine.sh" env --folder "$dir")" || exit 2
  eval "$engine_env"
fi

# config_of PROJECT: print the config a doctor of that project should read, or fail.
config_of() {
  local p="$1" i c
  local -a rs=("$p"/.factory/runs/*/) # run ids sort by time, so the last is the newest
  for ((i = ${#rs[@]} - 1; i >= 0; i--)); do
    [ -f "${rs[i]}run.json" ] || continue
    c="$(sed -n 's/^.*"config_path"[[:space:]]*:[[:space:]]*"\([^"]*\)".*$/\1/p' "${rs[i]}run.json" | head -n 1 || true)"
    if [ -n "$c" ] && [ -f "$c" ]; then echo "$c"; return 0; fi
  done
  ! is_copy "$p" || return 1
  for c in "$p/factory.yaml" "$(dirname "$p")/factory.yaml"; do
    if [ -f "$c" ]; then echo "$c"; return 0; fi
  done
  return 1
}

command_line() { local t; t="$(printf '%q ' "${ygg_arr[@]}" "$@")"; echo "${t% }"; } # the ygg command, to copy

checked=() kept=() skipped=() failed=() left=() commands=() rc=0
for p in "${projects[@]}"; do
  is_kept=0 of="$p"
  [ "${#keep_abs[@]}" -eq 0 ] || of="$(project_of "$p")"
  for k in "${keep_abs[@]}"; do
    case "$p" in "$k" | "$k"/*) is_kept=1 ;; esac
    case "$of" in "$k" | "$k"/*) is_kept=1 ;; esac
  done
  if [ "$is_kept" -eq 1 ]; then kept+=("$p"); echo "ygg-clean: keeping $p"; continue; fi
  live_of "$p"
  if [ -n "$live" ]; then
    skipped+=("$p: $live"); echo "ygg-clean: skipping $p: $live"; continue
  fi
  if ! conf="$(config_of "$p")"; then
    skipped+=("$p: no config found (no config_path of a run.json is there$(is_copy "$p" || echo ', no factory.yaml in or beside the project'))")
    echo "ygg-clean: skipping $p: no config found"; continue
  fi
  if [ "$dry" -eq 1 ]; then
    echo "ygg-clean: would run: $(command_line doctor --project "$p" --config "$conf")"; checked+=("$p (dry run)"); continue
  fi
  echo "ygg-clean: ygg doctor on $p"
  code=0
  out="$("${ygg_arr[@]}" doctor --project "$p" --config "$conf" 2>&1)" || code=$?
  printf '%s\n' "$out"
  # doctor says "WARN  pods: run ID left the empty pod NAME (STATE); run: ygg run clean --project P", and the same of a
  # container, a process and a gateway. Of a gateway that still runs or is paused it says why it is left alone.
  while IFS= read -r line; do left+=("$p: $line"); done < <(printf '%s\n' "$out" |
    sed -n -E -e 's/^WARN[[:space:]]+[^:]+: (.*); run: ygg run clean( .*)?$/\1/p' -e 's/^WARN[[:space:]]+gateways: (the gateway .* left alone.*)$/\1/p')
  # ygg run clean leaves such a gateway too, so its command is given only where doctor names it.
  ! grep -q -E '^WARN .*; run: ygg run clean( |$)' <<<"$out" || commands+=("$(command_line run clean --project "$p" --config "$conf" --apply)")
  if [ "$code" -ne 0 ]; then failed+=("$p (ygg doctor exit $code)"); rc=1; else checked+=("$p"); fi
done

echo "ygg-clean: summary$([ "$dry" -eq 1 ] && echo ' (dry run: nothing was changed)')"
for x in "${checked[@]}"; do echo "  checked: $x"; done
for x in "${kept[@]}"; do echo "  kept: $x"; done
for x in "${skipped[@]}"; do echo "  skipped: $x"; done
for x in "${failed[@]}"; do echo "  failed: $x"; done
if [ "${#left[@]}" -gt 0 ]; then
  echo "  left by runs that have ended (nothing was removed):"
  for x in "${left[@]}"; do echo "    $x"; done
  [ "${#commands[@]}" -eq 0 ] || echo "  to remove what they left (without --apply, ygg prints its plan and changes nothing):"
  for x in "${commands[@]}"; do echo "    $x"; done
elif [ "$dry" -eq 0 ]; then
  echo "  left by runs that have ended: nothing that doctor named"
fi
exit "$rc"
