#!/usr/bin/env bash
# Tests for ygg-clean.sh.   scripts/tests/ygg-clean.test.sh
# Made-up projects with run folders and a fake `ygg` that logs its calls. A live run is a real flock on its lock
# file (flock(1)), as ygg takes it, read back from /proc/locks. The whole test runs under env -i (hermetic.sh): no
# engine, no real ygg, nothing outside its folder is touched.
# shellcheck disable=SC2016,SC2329 # the $ in the patterns is literal; check calls has and hasnt by name
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
YGG_SCRIPTS_FROM="$HERE/.." # the umbrella's scripts folder
# shellcheck source-path=SCRIPTDIR/.. source=yggdrasil-scripts.sh
. "$HERE/../yggdrasil-scripts.sh" # sets YGG_SCRIPTS: the helpers moved to yggdrasil (B-541, B-567)
YT="$YGG_SCRIPTS/tests"
HERMETIC_PASS="${HERMETIC_PASS:+$HERMETIC_PASS }YGG_SCRIPTS" # the second, env -i run finds the helpers where the first did
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YT/hermetic.sh"
HERMETIC_TOOLS="python3" hermetic_enter "$@"
S="$HERE/.."
holders=()
trap 'for p in "${holders[@]}"; do kill "$p" 2>/dev/null; done; rm -rf -- "$T"' EXIT
fail=0
check() {
  local d="$1"; shift
  if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/out"; fi
}
# run CMD...: a case. Its PATH must stay in T (and /usr/bin:/bin), or the test stops before anything runs.
run() {
  hermetic_path_ok "$PATH" || { echo "FAIL the test's PATH leaves its folder: $PATH"; exit 3; }
  "$@" >"$T/out" 2>&1; rc=$?
}
has() { grep -q -F -- "$1" "$T/out"; }
hasnt() { ! grep -q -F -- "$1" "$T/out"; }
export YGG_ENGINE_CHECK=0 # the engine environment has its own test (ygg-engine.test.sh)

# The folder: factory.yaml, and projects. Each smoke folder has factory.yaml beside its project.
D="$T/it"; mkdir -p "$D"
printf 'engine: unix://%s/engine.sock\n' "$T" >"$D/factory.yaml"
mkproject() { # NAME RUNS...: DIR/NAME/project with those run folders, and a factory.yaml beside it
  local n="$1"; shift
  mkdir -p "$D/$n/project/.factory/runs"
  printf 'sandbox: {}\n' >"$D/$n/factory.yaml"
  for r in "$@"; do mkdir -p "$D/$n/project/.factory/runs/$r"; : >"$D/$n/project/.factory/runs/$r/lock"; printf '{}\n' >"$D/$n/project/.factory/runs/$r/run.json"; done
}
mkproject smoke-a 20261024-000001-aaaaaa
mkproject smoke-b 20261024-000002-bbbbbb
mkproject proof-keep 20261024-000003-cccccc
mkproject smoke-live 20261024-000004-dddddd 20261024-000005-eeeeee
mkproject smoke-busy 20261024-000008-222222
mkproject smoke-noconf 20261024-000006-ffffff; rm "$D/smoke-noconf/factory.yaml"
mkproject smoke-rec 20261024-000007-111111; rm "$D/smoke-rec/factory.yaml"
printf 'sandbox: {}\n' >"$T/recorded.yaml"
printf '{"id": "x", "config_path": "%s", "graph": "software"}\n' "$T/recorded.yaml" >"$D/smoke-rec/project/.factory/runs/20261024-000007-111111/run.json"
# A folder the script must not look into, and folders that are not projects.
mkdir -p "$D/hidden-suites/x/.factory/runs" "$D/dc/node_modules/.factory/runs" "$D/empty"

# A lock is held when /proc/locks has a FLOCK line for its device and inode, as odin's lock.Held reads it. The cases
# read a made-up /proc/locks (YGG_LOCKS_FILE): in a sandbox with its own PID namespace the kernel leaves this test's
# own locks out of /proc/locks. The last case takes a real lock and reads the real file, when the kernel shows it.
export YGG_LOCKS_FILE="$T/locks"; : >"$YGG_LOCKS_FILE"
hold() { # LOCKFILE: write the line the kernel would, from Python's own view of the device
  mkdir -p "$(dirname "$1")"; : >>"$1"
  python3 -I - "$1" >>"$YGG_LOCKS_FILE" <<'PY'
import os, sys
st = os.stat(sys.argv[1])
print(f"1: FLOCK  ADVISORY  WRITE 4242 {os.major(st.st_dev):02x}:{os.minor(st.st_dev):02x}:{st.st_ino} 0 EOF")
PY
}
printf '2: POSIX  ADVISORY  WRITE 4243 00:00:1 0 EOF\n' >>"$YGG_LOCKS_FILE"
hold "$D/smoke-live/project/.factory/runs/20261024-000005-eeeeee/lock"
hold "$D/smoke-busy/project/.factory/locks/runs.lock" # a ygg that advances some run of that project
# The second check does not need /proc/locks: a process with the lock file open, seen through PROC/PID/fd links.
# The cases read a made-up proc folder (YGG_PROC_DIR); a last case reads the real /proc.
export YGG_PROC_DIR="$T/proc"; mkdir -p "$YGG_PROC_DIR/1/fd"; ln -s /dev/null "$YGG_PROC_DIR/1/fd/0"
mkproject smoke-open 20261024-000010-444444
mkdir -p "$YGG_PROC_DIR/4244/fd"
ln -s "$D/smoke-open/project/.factory/runs/20261024-000010-444444/lock" "$YGG_PROC_DIR/4244/fd/7"

# Runs that work in a copy: DIR/runs/ID/NAME, with copy.json beside NAME. The project they are of has no .factory/runs.
CA=20261227-000001-aaaaaa CL=20261227-000002-bbbbbb CB=20261227-000003-cccccc CN=20261227-000004-dddddd
mkcopy() { # ID PROJECT: the copy of a run of PROJECT, with the config that the run recorded
  local c="$D/runs/$1/slotbook"
  mkdir -p "$c/.factory/runs/$1" "$c/.factory/locks"; : >"$c/.factory/runs/$1/lock"
  printf '{\n  "version": 1,\n  "run": "%s",\n  "project": "%s",\n  "name": "slotbook"\n}\n' "$1" "$2" >"$D/runs/$1/copy.json"
  printf '{\n  "id": "%s",\n  "config_path": "%s"\n}\n' "$1" "$T/recorded.yaml" >"$c/.factory/runs/$1/run.json"
}
mkdir -p "$D/first/project" "$D/second/project"
mkcopy "$CA" "$D/first/project"
mkcopy "$CL" "$D/first/project"; hold "$D/runs/$CL/slotbook/.factory/runs/$CL/lock"
mkcopy "$CB" "$D/first/project"; hold "$D/runs/$CB/slotbook/.factory/locks/runs.lock"
mkcopy "$CN" "$D/second/project"; printf '{}\n' >"$D/runs/$CN/slotbook/.factory/runs/$CN/run.json"; printf 'sandbox: {}\n' >"$D/runs/$CN/slotbook/factory.yaml"
CS=20261227-000006-ffffff; mkcopy "$CS" "$D/second/project"
ln -s slotbook "$D/runs/$CA/linked"; ln -s "$CA" "$D/runs/20261227-000007-aaaaaa" # links to a copy and to a run's folder
mkdir -p "$D/runs/20261227-000005-eeeeee/slotbook" "$D/runs/my notes" # a copy that is being made, and a person's folder

# The fake ygg: logs its arguments; doctor of smoke-b names an empty pod and a grader that a run left, and doctor of the
# copy CA a gateway, as odin's leftover.advice does; FAKE_DOCTOR_RC sets its exit.
FB="$T/fakebin"; mkdir -p "$FB"
cat >"$FB/ygg" <<'EOF2'
#!/usr/bin/env bash
echo "ygg $*" >>"$FAKE_LOG"
if [ "$1" = doctor ]; then
  echo "OK    config: fake"
  case "$*" in *smoke-b*)
    echo "WARN  pods: run 20261024-000002-bbbbbb left the empty pod pod_abc123 (Created); run: ygg run clean --project P"
    echo "WARN  graders: run 20261024-000002-bbbbbb left the grader container 0123456789ab (exited); run: ygg run clean --project P"
    echo "WARN  sandboxes: container 999999999999 of run 20261024-000099-999999 belongs to another project; ygg run clean in that project removes it"
    echo "OK    pods: 1 empty pod(s) of ygg runs" ;;
  *20261227-000006-ffffff*)
    echo "WARN  gateways: the gateway container ygg-gateway-z of run 20261227-000006-ffffff is running, so a ygg may be working on the run, and it is left alone. After a ygg that ended seconds ago: run this again" ;;
  *20261227-000001-aaaaaa*)
    echo "WARN  gateways: run 20261227-000001-aaaaaa left the gateway container ygg-gateway-x (exited); run: ygg run clean --project P"
    echo "WARN  gateways: run 20261227-000001-aaaaaa left the gateway network ygg-gw-x; run: ygg run clean --project P"
    echo "WARN  gateways: the gateway container ygg-gateway-y of run 20261227-000001-aaaaaa is running, so a ygg may be working on the run, and it is left alone. After a ygg that ended seconds ago: run this again" ;;
  esac
  exit "${FAKE_DOCTOR_RC:-0}"
fi
exit 0
EOF2
chmod +x "$FB/ygg"
export FAKE_LOG="$T/calls.log"
PATH="$FB:$BASEPATH"
: >"$FAKE_LOG"

check "the test's own PATH is only its folders and /usr/bin:/bin" hermetic_path_ok "$PATH"

# --- --dry-run: lists and changes nothing, and never reaches the engine (even with the engine check on)
snap() { find "$D" -printf '%p %s %T@\n' | sort | sha256sum; }
before="$(snap)"
YGG_ENGINE_CHECK=1 run "$S/ygg-clean.sh" --dry-run --folder "$D" --keep "$D/proof-keep"
check "a dry run exits 0" test "$rc" -eq 0
check "a dry run runs no ygg" bash -c "[ ! -s '$FAKE_LOG' ]"
check "a dry run changes no file or folder" test "$before" = "$(snap)"
check "it lists the doctor it would run" has "would run: ygg doctor --project $D/smoke-a/project --config $D/smoke-a/factory.yaml"
check "it lists the doctor of a copy that a run worked in, with the config of the run" has "would run: ygg doctor --project $D/runs/$CA/slotbook --config $T/recorded.yaml"
check "it says the summary is of a dry run" has "summary (dry run: nothing was changed)"
check "it never names hidden-suites" hasnt "hidden-suites"
check "it never takes a folder that is no project" bash -c "! grep -q -F '$D/empty' '$T/out' && ! grep -q -F '$D/dc/' '$T/out'"

# --- the real clean
: >"$FAKE_LOG"
run "$S/ygg-clean.sh" --folder "$D" --keep "$D/proof-keep"
check "a clean exits 0" test "$rc" -eq 0
check "doctor ran for a quiet project" grep -q -F "ygg doctor --project $D/smoke-a/project --config $D/smoke-a/factory.yaml" "$FAKE_LOG"
check "doctor ran for the project with pods" grep -q -F "ygg doctor --project $D/smoke-b/project --config $D/smoke-b/factory.yaml" "$FAKE_LOG"
check "--keep by path: the kept project is not cleaned" bash -c "! grep -q proof-keep '$FAKE_LOG'"
check "--keep is said in the summary" has "kept: $D/proof-keep/project"
check "a project with a live run is not cleaned" bash -c "! grep -q smoke-live '$FAKE_LOG'"
check "the live run is said in the summary" has "skipped: $D/smoke-live/project: run 20261024-000005-eeeeee is live (a process holds its lock)"
check "a project whose runs lock is held is not cleaned" bash -c "! grep -q smoke-busy '$FAKE_LOG'"
check "and the summary says why" has "skipped: $D/smoke-busy/project: a ygg process holds the project's runs lock"
check "a run whose lock a process has open (not in /proc/locks) is not cleaned" bash -c "! grep -q smoke-open '$FAKE_LOG'"
check "and the summary names the process" has "skipped: $D/smoke-open/project: run 20261024-000010-444444 is live (process 4244 has its lock open)"
check "a project with no config is skipped, with a message" has "skipped: $D/smoke-noconf/project: no config found"
check "the run's recorded config is used" grep -q -F "ygg doctor --project $D/smoke-rec/project --config $T/recorded.yaml" "$FAKE_LOG"
check "hidden-suites is never cleaned or named" bash -c "! grep -q hidden-suites '$FAKE_LOG' && ! grep -q hidden-suites '$T/out'"
check "the summary lists the projects doctor looked at" has "checked: $D/smoke-b/project"
check "the summary lists the pods that ended runs left" has "    $D/smoke-b/project: run 20261024-000002-bbbbbb left the empty pod pod_abc123 (Created)"
check "and the leftover containers" has "    $D/smoke-b/project: run 20261024-000002-bbbbbb left the grader container 0123456789ab (exited)"
check "but not those of another project" hasnt "    $D/smoke-b/project: container 999999999999"
check "it names the command that removes them, once a project, with the config" bash -c '[ "$(grep -c -F -x "    ygg run clean --project $1/smoke-b/project --config $1/smoke-b/factory.yaml --apply" "$2")" = 1 ]' _ "$D" "$T/out"
check "and not for a project with nothing left" hasnt "ygg run clean --project $D/smoke-a/project"
check "it says that nothing was removed" has "nothing was removed"
# --- the copies that runs work in
check "doctor ran for the copy of an ended run" grep -q -F -x "ygg doctor --project $D/runs/$CA/slotbook --config $T/recorded.yaml" "$FAKE_LOG"
check "a gateway container and its network that a killed ygg left are in the summary" bash -c 'grep -q -F -x "    $1: run $2 left the gateway container ygg-gateway-x (exited)" "$3" && grep -q -F -x "    $1: run $2 left the gateway network ygg-gw-x" "$3"' _ "$D/runs/$CA/slotbook" "$CA" "$T/out"
check "and one that still runs, with why it is left alone" has "    $D/runs/$CA/slotbook: the gateway container ygg-gateway-y of run $CA is running, so a ygg may be working on the run"
check "with the command that removes them" has "    ygg run clean --project $D/runs/$CA/slotbook --config $T/recorded.yaml --apply"
check "a gateway that still runs is named, and there is no command, since ygg run clean leaves it" bash -c 'grep -q -F "    $1: the gateway container ygg-gateway-z of run" "$2" && ! grep -q "^    ygg run clean --project $1 " "$2"' _ "$D/runs/$CS/slotbook" "$T/out"
check "a link in runs is passed over" bash -c '! grep -q "/linked\|20261227-000007-aaaaaa" "$1" "$2"' _ "$FAKE_LOG" "$T/out"
check "a copy whose run is live is not looked at" bash -c '! grep -q "$1" "$2"' _ "$CL" "$FAKE_LOG"
check "and the summary says why" has "skipped: $D/runs/$CL/slotbook: run $CL is live (a process holds its lock)"
check "a copy whose runs lock is held is not looked at" bash -c '! grep -q "$1" "$2"' _ "$CB" "$FAKE_LOG"
check "and the summary says why (runs lock)" has "skipped: $D/runs/$CB/slotbook: a ygg process holds the project's runs lock"
check "a copy whose run recorded no config is skipped: a factory.yaml in it is the run's work, not the operator's" bash -c '! grep -q "$1" "$2" && grep -q "skipped: .*/$1/slotbook: no config found" "$3"' _ "$CN" "$FAKE_LOG" "$T/out"
check "a folder under runs that holds no run is not named" bash -c '! grep -q "20261227-000005-eeeeee\|my notes" "$1"' _ "$T/out"
check "no ygg verb but doctor was called" bash -c "! grep -v '^ygg doctor ' '$FAKE_LOG' | grep -q ."
check "no run folder was deleted" bash -c "[ -d '$D/smoke-a/project/.factory/runs/20261024-000001-aaaaaa' ] && [ -d '$D/smoke-b/project/.factory/runs/20261024-000002-bbbbbb' ]"

# --- --keep by name (the folder name under DIR), more than once
: >"$FAKE_LOG"
run "$S/ygg-clean.sh" --folder "$D" --keep proof-keep --keep smoke-a
check "--keep by name works" bash -c "! grep -q 'proof-keep' '$FAKE_LOG' && ! grep -q 'smoke-a' '$FAKE_LOG'"
check "and the others are still cleaned" grep -q -F "smoke-b/project" "$FAKE_LOG"
: >"$FAKE_LOG"
run "$S/ygg-clean.sh" --folder "$D" --keep first
check "--keep of a project keeps the copies its runs work in" bash -c '! grep -q "$1" "$2" && grep -q -F "kept: $3" "$4"' _ "$CA" "$FAKE_LOG" "$D/runs/$CA/slotbook" "$T/out"
: >"$FAKE_LOG"
run "$S/ygg-clean.sh" --folder "$D" --keep "runs/$CA"
check "--keep of a run's folder keeps its copy" bash -c '! grep -q "$1" "$2"' _ "$CA" "$FAKE_LOG"
run "$S/ygg-clean.sh" --folder "$D" --keep nothing-here
check "a --keep that names no folder is a refusal" bash -c "[ $rc -eq 2 ] && grep -q 'nothing-here' '$T/out'"

# --- a bare name is a folder under DIR first, then one in the caller's folder
mkdir -p "$T/cwd/smoke-a"
: >"$FAKE_LOG"
(cd "$T/cwd" && run "$S/ygg-clean.sh" --folder "$D" --keep smoke-a; echo "$rc" >"$T/rc")
check "--keep smoke-a keeps DIR/smoke-a even when the caller's folder has a smoke-a" bash -c "[ \$(cat '$T/rc') -eq 0 ] && ! grep -q 'smoke-a' '$FAKE_LOG'"

# --- the locks file must be readable: without it the script cannot tell a live run, so it refuses
: >"$FAKE_LOG"
YGG_LOCKS_FILE="$T/no-locks" run "$S/ygg-clean.sh" --folder "$D" --dry-run
check "a locks file that is missing is a refusal (exit 2)" bash -c "[ $rc -eq 2 ] && grep -q -F 'cannot tell whether a run is live' '$T/out'"
check "and nothing ran" test ! -s "$FAKE_LOG"
cp "$YGG_LOCKS_FILE" "$T/locks-closed"; chmod 000 "$T/locks-closed"
YGG_LOCKS_FILE="$T/locks-closed" run "$S/ygg-clean.sh" --folder "$D" "$D/smoke-a/project"
check "a locks file that cannot be read is a refusal (exit 2)" bash -c "[ $rc -eq 2 ] && grep -q -F 'cannot tell whether a run is live' '$T/out' && [ ! -s '$FAKE_LOG' ]"
YGG_PROC_DIR="$T/no-proc" run "$S/ygg-clean.sh" --folder "$D" "$D/smoke-a/project"
check "a proc folder that cannot be read is a refusal (exit 2)" bash -c "[ $rc -eq 2 ] && grep -q -F 'cannot tell whether a run is live' '$T/out' && [ ! -s '$FAKE_LOG' ]"

# --- a project under DIR/hidden-suites is refused by its path, before it is entered
run "$S/ygg-clean.sh" --folder "$D" "$D/hidden-suites/x"
check "a named project under hidden-suites is refused (exit 2)" bash -c "[ $rc -eq 2 ] && grep -q -F 'is under $D/hidden-suites' '$T/out'"
run "$S/ygg-clean.sh" --folder "$D" hidden-suites/x
check "and so is its name under DIR" bash -c "[ $rc -eq 2 ] && grep -q -F 'is under $D/hidden-suites' '$T/out'"
run "$S/ygg-clean.sh" --folder "$D" "$D/smoke-a/../hidden-suites/x"
check "and a path that reaches it through .." bash -c "[ $rc -eq 2 ] && grep -q -F 'is under $D/hidden-suites' '$T/out'"
ln -s "$D/hidden-suites/x" "$T/sly"
run "$S/ygg-clean.sh" --folder "$D" "$T/sly"
check "and a link to it" bash -c "[ $rc -eq 2 ] && grep -q -F 'is under $D/hidden-suites' '$T/out'"

# --- named projects
: >"$FAKE_LOG"
run "$S/ygg-clean.sh" --folder "$D" "$D/smoke-a/project"
check "a named project is the only one cleaned" bash -c "[ \$(wc -l <'$FAKE_LOG') -eq 1 ] && grep -q smoke-a '$FAKE_LOG'"
: >"$FAKE_LOG"
run "$S/ygg-clean.sh" --folder "$D" "$D/smoke-live/project"
check "a named project with a live run is still skipped" bash -c "[ ! -s '$FAKE_LOG' ] && grep -q 'is live' '$T/out'"
: >"$FAKE_LOG"
run "$S/ygg-clean.sh" --folder "$D" "$D/first/project"
check "a named project whose runs all work in copies: its copies are looked at, with the same care, and no other's" bash -c '[ "$1" -eq 0 ] && [ "$(cat "$2")" = "ygg doctor --project $3 --config $4" ] && grep -q "run $5 is live" "$6" && ! grep -q "$7" "$6"' _ "$rc" "$FAKE_LOG" "$D/runs/$CA/slotbook" "$T/recorded.yaml" "$CL" "$T/out" "$CN"
: >"$FAKE_LOG"; mkdir -p "$T/other"; ln -s "$D/runs/$CN/slotbook" "$T/other/link"
run "$S/ygg-clean.sh" --folder "$T/other" "$D/runs/$CN/slotbook"
check "a copy under another --folder: its own factory.yaml is not used" bash -c '[ ! -s "$1" ] && grep -q "$2/slotbook: no config found" "$3"' _ "$FAKE_LOG" "$CN" "$T/out"
run "$S/ygg-clean.sh" --folder "$T/other" link
check "and so for a link to it" bash -c '[ ! -s "$1" ] && grep -q "$2/slotbook: no config found" "$3"' _ "$FAKE_LOG" "$CN" "$T/out"
mkproject "spa ced" 20261024-000012-666666
run "$S/ygg-clean.sh" --folder "$D" --dry-run "$D/spa ced/project"
check "a dry run quotes the command that it would run" has "would run: ygg doctor --project $D/spa\\ ced/project --config $D/spa\\ ced/factory.yaml"
printf 'not json\n' >"$D/runs/$CS/copy.json"
run "$S/ygg-clean.sh" --folder "$D" --dry-run --keep first
check "a copy.json that cannot be read is named" has "cannot tell which project the copy $D/runs/$CS/slotbook is of: $D/runs/$CS/copy.json cannot be read"
run "$S/ygg-clean.sh" --folder "$D" "$D/empty"
check "a named folder with no run in it and no copy is a refusal" bash -c '[ "$1" -eq 2 ] && grep -q "so it is not a project" "$2"' _ "$rc" "$T/out"
run "$S/ygg-clean.sh" --folder "$D" "$D/nothing/project"
check "a named folder that is no project is a refusal" test "$rc" -eq 2

# --- a doctor that fails
: >"$FAKE_LOG"
FAKE_DOCTOR_RC=1 run "$S/ygg-clean.sh" --folder "$D" "$D/smoke-a/project"
check "a failing doctor makes the exit 1" test "$rc" -eq 1
check "and is in the summary" has "failed: $D/smoke-a/project (ygg doctor exit 1)"

# --- YGG_CMD names how ygg runs; no ygg at all is a refusal
: >"$FAKE_LOG"
PATH="$BASEPATH" YGG_CMD="$FB/ygg" run "$S/ygg-clean.sh" --folder "$D" "$D/smoke-a/project"
check "YGG_CMD is the ygg that runs" bash -c "[ $rc -eq 0 ] && grep -q smoke-a '$FAKE_LOG'"
PATH="$BASEPATH" run "$S/ygg-clean.sh" --folder "$D"
check "no ygg on PATH is a refusal" bash -c "[ $rc -eq 2 ] && grep -q 'no ygg on the path' '$T/out'"

# --- the engine environment of a real clean comes from ygg-engine.sh; when it refuses, no doctor runs
: >"$FAKE_LOG"
YGG_ENGINE_CHECK=1 run "$S/ygg-clean.sh" --folder "$D" "$D/smoke-a/project"
check "a refusal of ygg-engine.sh (no socket) stops the clean (exit 2)" bash -c "[ $rc -eq 2 ] && grep -q 'ygg-engine:' '$T/out'"
check "and no doctor ran" test ! -s "$FAKE_LOG"

# --- bad flags
run "$S/ygg-clean.sh" --folder
check "a flag with no value is a usage error" test "$rc" -eq 2
run "$S/ygg-clean.sh" --nope
check "an unknown flag is a usage error" test "$rc" -eq 2

# --- a real lock, read from the real /proc/locks, when this kernel shows this test's locks there
mkproject real-live 20261024-000009-333333
real="$D/real-live/project/.factory/runs/20261024-000009-333333/lock"
# The subshell becomes the sleep, which keeps fd 9 and its lock: killing it frees the lock.
( exec 9>>"$real"; flock -x 9; exec sleep 300 ) & holders+=("$!")
for _ in $(seq 50); do flock -n "$real" true || break; sleep 0.1; done
if grep -q -E " FLOCK .*:$(stat -c %i "$real") " /proc/locks; then
  : >"$FAKE_LOG"
  YGG_LOCKS_FILE=/proc/locks run "$S/ygg-clean.sh" --folder "$D" "$D/real-live/project"
  check "a run whose lock a live process holds (the real /proc/locks) is skipped" bash -c "[ ! -s '$FAKE_LOG' ] && grep -q 'is live' '$T/out'"
  check "and the process that holds it still runs" kill -0 "${holders[0]}"
else
  echo "skip a real lock: this kernel leaves the test's own locks out of /proc/locks (another PID namespace)"
fi
for p in "${holders[@]}"; do kill "$p" 2>/dev/null; done

# --- a real process with a run's lock open, read from the real /proc, with nothing in the locks file
mkproject real-open 20261024-000011-555555
real2="$D/real-open/project/.factory/runs/20261024-000011-555555/lock"
( exec 9>>"$real2"; flock -x 9; exec sleep 300 ) & holders+=("$!")
for _ in $(seq 50); do flock -n "$real2" true || break; sleep 0.1; done
: >"$FAKE_LOG"; : >"$T/locks-empty"
YGG_PROC_DIR=/proc YGG_LOCKS_FILE="$T/locks-empty" run "$S/ygg-clean.sh" --folder "$D" "$D/real-open/project"
check "a run whose lock a real process has open is skipped (the real /proc fd links)" bash -c "[ ! -s '$FAKE_LOG' ] && grep -q -F 'run 20261024-000011-555555 is live (process ' '$T/out'"
check "and that process still runs" kill -0 "${holders[-1]}"
for p in "${holders[@]}"; do kill "$p" 2>/dev/null; done

# --- the signal of a live run (Odin's internal/lock): the lock file's `<pid> <start>`, the list of locks and the fd
# folders. A line with the file's inode and another device stands for a file system where the two differ. A fake dd
# and a fake sleep show how the list is read and what a second look after a moment finds.
cat >"$FB/dd" <<'EOF2'
#!/usr/bin/env bash
echo "$*" >>"$DD_LOG"
[ -z "${DD_FAIL:-}" ] || case "$*" in *"$DD_FAIL"*) exit 1 ;; esac
if [ -n "${DD_SERIES:-}" ]; then # reading N of the list is the file DD_SERIES.N, else DD_SERIES.rest
  f="$DD_SERIES.$(wc -l <"$DD_LOG")"
  [ -f "$f" ] || f="$DD_SERIES.rest"
  exec /usr/bin/dd if="$f" bs=65536 status=none
fi
exec /usr/bin/dd "$@"
EOF2
cat >"$FB/sleep" <<'EOF2'
#!/usr/bin/env bash
[ -z "${SLEEP_CLOSES:-}" ] || { rm -f -- "$SLEEP_CLOSES"; echo "$*" >>"$SLEEP_LOG"; }
exec /usr/bin/sleep "$@"
EOF2
# A fake stat: it starts a holder when the script first looks at START_AT (the holder's lines go into the list, its
# entry into its lock file, its open file into the fake proc), and with FAKE_LANG it says that a file is not there in
# another language, unless the caller asks for the C locale.
cat >"$FB/stat" <<'EOF2'
#!/usr/bin/env bash
last="${*: -1}"
if [ -n "${START_AT:-}" ] && [ "$last" = "$START_AT" ] && [ ! -e "$STARTED" ]; then
  : >"$STARTED"
  cat -- "$START_LINES" >>"$YGG_LOCKS_FILE"
  [ -z "${START_ENTRY:-}" ] || printf '%s\n' "$START_ENTRY" >"$START_LOCK"
  [ -z "${START_FD:-}" ] || ln -s "$START_LOCK" "$START_FD"
fi
if [ -n "${FAKE_LANG:-}" ] && [ "${LC_ALL:-}" != C ] && [ ! -e "$last" ]; then
  echo "stat: '$last': Datei oder Verzeichnis nicht gefunden" >&2; exit 1
fi
exec /usr/bin/stat "$@"
EOF2
chmod +x "$FB/dd" "$FB/sleep" "$FB/stat"
export DD_LOG="$T/dd.log" SLEEP_LOG="$T/sleep.log"
: >"$DD_LOG"
R=20261225-000001-abcdef
sig() { # NAME: a fresh project NAME with one run, its own list of locks and its own proc folder
  mkproject "$1" "$R"
  P="$D/$1/project"; LOCK="$P/.factory/runs/$R/lock"
  export YGG_LOCKS_FILE="$T/locks-$1" YGG_PROC_DIR="$T/proc-$1"
  : >"$YGG_LOCKS_FILE"; mkdir -p "$YGG_PROC_DIR/1/fd"
  : >"$FAKE_LOG"; : >"$DD_LOG"; : >"$SLEEP_LOG"
}
line() { printf '1: FLOCK  ADVISORY  WRITE %s fe:fe:%s 0 EOF\n' "$2" "$(stat -c %i "$1")"; } # FILE PID: its inode, another device
filler() { local i; for i in $(seq 60); do printf '%s: FLOCK  ADVISORY  WRITE 9000 00:01:%s 0 EOF\n' "$i" "$((100000000 + i))"; done; } # over 2048 bytes
proc_pid() { # PID START [STATE]: a process in the fake proc, with an empty fd folder
  mkdir -p "$YGG_PROC_DIR/$1/fd"
  printf '%s (y g g) %s%s %s 0 0\n' "$1" "${3:-S}" "$(printf ' 0%.0s' $(seq 18))" "$2" >"$YGG_PROC_DIR/$1/stat"
}
opens() { ln -s "$2" "$YGG_PROC_DIR/$1/fd/7"; } # PID FILE
closed() { chmod 000 "$YGG_PROC_DIR/$1/fd"; } # PID: its fd folder cannot be read
entry() { printf '%s %s\n' "$2" "$3" >"$1"; } # FILE PID START
clean() { run "$S/ygg-clean.sh" --folder "$D" "$@"; }
skipped_live() { [ ! -s "$FAKE_LOG" ] && has "skipped: $P: run $R is live (a process holds its lock)"; }
skipped_unsure() { [ ! -s "$FAKE_LOG" ] && has "skipped: $P: cannot tell whether run $R is live"; }
was_cleaned() { grep -q -F "ygg doctor --project $P " "$FAKE_LOG"; }
readings() { wc -l <"$DD_LOG"; }
mkdir -p "$T/noread"; chmod 000 "$T/noread"
if [ ! -r "$T/noread" ]; then
  sig sig-entry; entry "$LOCK" 500 77; line "$LOCK" 500 >"$YGG_LOCKS_FILE"; proc_pid 500 77; closed 500
  clean "$P"
  check "a lock file that names a live holder: skipped, with the inode alone in the list and no fd folder to read" skipped_live
  check "a short list is read once" test "$(readings)" -eq 1
  check "the list is read with a buffer larger than a page" grep -q -x -F "if=$YGG_LOCKS_FILE bs=65536 status=none" "$DD_LOG"

  sig sig-runs; mkdir -p "$P/.factory/locks"; RL="$P/.factory/locks/runs.lock"; entry "$RL" 500 77; line "$RL" 500 >"$YGG_LOCKS_FILE"; proc_pid 500 77; closed 500
  clean "$P"
  check "and so for the project's runs lock" has "skipped: $P: a ygg process holds the project's runs lock"

  sig sig-earlier; entry "$LOCK" 400 11; line "$LOCK" 500 >"$YGG_LOCKS_FILE"; proc_pid 500 77; opens 500 "$LOCK"
  clean "$P"
  check "an entry that an earlier holder left: the fd folder of the line's process tells that it holds the lock" skipped_live
  sig sig-earlier-free; entry "$LOCK" 400 11; line "$LOCK" 500 >"$YGG_LOCKS_FILE"; proc_pid 500 77
  clean "$P"
  check "and that it does not: the project is cleaned" was_cleaned

  sig sig-unsure; entry "$LOCK" 400 11; line "$LOCK" 500 >"$YGG_LOCKS_FILE"; proc_pid 500 77; closed 500
  U1="$P"
  mkproject sig-other "$R"
  clean "$U1" "$D/sig-other/project"
  check "when it cannot tell, the project is skipped, and the summary says why" has "skipped: $U1: cannot tell whether run $R is live: the open files of process 500 cannot be read"
  check "and the other projects are still cleaned" bash -c "[ $rc -eq 0 ] && grep -q sig-other '$FAKE_LOG' && ! grep -q 'sig-unsure' '$FAKE_LOG'"
  sig sig-noentry; line "$LOCK" 500 >"$YGG_LOCKS_FILE"; proc_pid 500 77; closed 500
  clean "$P"
  check "with no entry and no fd folder to read it cannot tell" skipped_unsure
  sig sig-reused; entry "$LOCK" 500 11; line "$LOCK" 500 >"$YGG_LOCKS_FILE"; proc_pid 500 77; closed 500
  clean "$P"
  check "an entry whose process id has another start time is not believed: cannot tell" skipped_unsure
  sig sig-bad; printf '500 77 x\n' >"$LOCK"; line "$LOCK" 500 >"$YGG_LOCKS_FILE"; proc_pid 500 77; closed 500
  clean "$P"
  check "a line that is not '<pid> <start>' is no entry" skipped_unsure
  sig sig-nul; printf '500 77\000\n' >"$LOCK"; line "$LOCK" 500 >"$YGG_LOCKS_FILE"; proc_pid 500 77; closed 500
  clean "$P"
  check "and so is one with a NUL byte" skipped_unsure

  sig sig-noruns; chmod 111 "$P/.factory/runs"
  clean "$P"
  check "a runs folder that cannot be listed: cannot tell" bash -c "[ ! -s '$FAKE_LOG' ] && grep -q -F 'skipped: $P: cannot tell whether a run is live: $P/.factory/runs cannot be read' '$T/out'"
  chmod 755 "$P/.factory/runs"

  sig sig-listfail
  U1="$P"
  DD_FAIL="locks-sig-listfail" clean "$P"
  check "a list of locks that cannot be read when a project is looked at skips it: cannot tell" bash -c "[ $rc -eq 0 ] && [ ! -s '$FAKE_LOG' ] && grep -q -F 'skipped: $U1: cannot tell' '$T/out' && grep -q 'the list of locks could not be read' '$T/out'"

  # A long list: the kernel gives it in pieces, and one reading of it can lack a lock that is held.
  sig sig-long; filler >"$T/series.rest"; cp "$T/series.rest" "$T/series.1"; { filler; line "$LOCK" 500; } >"$T/series.2"; proc_pid 500 77; opens 500 "$LOCK"
  DD_SERIES="$T/series" clean "$P"
  check "a long list that lacks a held lock once and shows it at the next reading skips the project" skipped_live
  rm -f "$T"/series.*
  sig sig-long-entry; filler >"$YGG_LOCKS_FILE"; entry "$LOCK" 500 77; proc_pid 500 77; opens 500 "$LOCK"
  clean "$P"
  check "a long list without the lock: the entry's live process has the file open, so it is held" skipped_live
  sig sig-long-closed; filler >"$YGG_LOCKS_FILE"; entry "$LOCK" 500 77; proc_pid 500 77; closed 500
  clean "$P"
  check "and when its fd folder cannot be read it cannot tell" skipped_unsure
  sig sig-long-zombie; filler >"$YGG_LOCKS_FILE"; entry "$LOCK" 500 77; proc_pid 500 77 Z; closed 500
  clean "$P"
  check "a process that ended and was not reaped is not asked" was_cleaned
  sig sig-long-free; filler >"$YGG_LOCKS_FILE"
  clean "$P"
  check "a long list that never shows the lock is read 20 times, and 20 times again before the answer" test "$(readings)" -eq 40
  check "and then the project is cleaned" was_cleaned
  sig sig-long-stays; { filler; line "$LOCK" 500; } >"$T/series.1"; filler >"$T/series.rest"; proc_pid 500 77; closed 500
  DD_SERIES="$T/series" clean "$P"
  check "a 'cannot tell' of one reading stays when the later ones merely lack the lock" skipped_unsure
  rm -f "$T"/series.*
else
  echo "skip the cases with an fd folder that cannot be read: this user reads every folder"
fi

# A run that starts while the script looks at the project: it takes the project's runs lock after the script judged
# that one quiet, and before it answers.
late() { # NAME short|long: a quiet project with a runs lock that an earlier run left; START_* describe no holder yet
  sig "$1"; mkdir -p "$P/.factory/locks"; RL="$P/.factory/locks/runs.lock"; : >"$RL"
  [ "$2" = short ] || filler >"$YGG_LOCKS_FILE"
  : >"$T/start-lines"; rm -f "$T/started"
  START_ENTRY="" START_FD=""
}
clean_late() {
  START_AT="$LOCK" STARTED="$T/started" START_LINES="$T/start-lines" START_LOCK="$RL" START_ENTRY="$START_ENTRY" START_FD="$START_FD" clean "$P"
}
late_skipped() { [ -e "$T/started" ] && [ ! -s "$FAKE_LOG" ] && has "skipped: $P: a ygg process holds the project's runs lock"; }
exact_line() { python3 -I -c 'import os, sys; s = os.stat(sys.argv[1]); print(f"1: FLOCK  ADVISORY  WRITE 4242 {os.major(s.st_dev):02x}:{os.minor(s.st_dev):02x}:{s.st_ino} 0 EOF")' "$1"; }
for len in short long; do
  late "late-$len" "$len"; exact_line "$RL" >"$T/start-lines"
  clean_late
  check "a run that starts meanwhile is seen ($len list, no entry)" late_skipped
done
late late-entry-short short; line "$RL" 500 >"$T/start-lines"; proc_pid 500 77; closed 500; START_ENTRY="500 77"
if [ ! -r "$YGG_PROC_DIR/500/fd" ]; then
  clean_late
  check "a run that starts meanwhile is seen (short list, with an entry)" late_skipped
fi
late late-entry-long long; proc_pid 500 77; START_ENTRY="500 77" START_FD="$YGG_PROC_DIR/500/fd/7"
clean_late
check "a run that starts meanwhile is seen (long list that lacks it, with an entry)" late_skipped
late late-unsure short; line "$RL" 500 >"$T/start-lines"; proc_pid 500 77; closed 500
if [ ! -r "$YGG_PROC_DIR/500/fd" ]; then
  clean_late
  check "when the second look cannot tell, the project is skipped and the summary says so" \
    has "skipped: $P: cannot tell whether a ygg holds the project's runs lock: the open files of process 500 cannot be read"
  check "and no doctor ran" test ! -s "$FAKE_LOG"
fi

# What stat says is read in the C locale, whatever the caller's language.
sig lang-quiet
FAKE_LANG=1 clean "$P"
check "under another language a quiet project is still cleaned" was_cleaned
sig lang-fd; filler >"$YGG_LOCKS_FILE"; entry "$LOCK" 500 77; proc_pid 500 77; opens 500 "$T/nothing-there"
FAKE_LANG=1 clean "$P"
check "and an fd that was closed meanwhile is still none" was_cleaned

# A run folder that cannot be entered.
sig sig-noenter; chmod 000 "$P/.factory/runs/$R"
if [ ! -x "$P/.factory/runs/$R" ]; then
  clean "$P"
  check "a run folder that cannot be entered: cannot tell" bash -c "[ ! -s '$FAKE_LOG' ] && grep -q -F 'skipped: $P: cannot tell whether run $R is live' '$T/out'"
fi
chmod 755 "$P/.factory/runs/$R"

# An open lock file alone: a reader of the entry has it open for a moment too.
sig sig-moment; proc_pid 600 88; opens 600 "$LOCK"
SLEEP_CLOSES="$YGG_PROC_DIR/600/fd/7" clean "$P"
check "a lock file open for a moment alone does not skip the project" was_cleaned
check "it looked again after a moment" test -s "$SLEEP_LOG"
sig sig-stays; proc_pid 600 88; opens 600 "$LOCK"
SLEEP_CLOSES="$T/nothing" clean "$P"
check "a lock file that is still open after the moment does" has "skipped: $P: run $R is live (process 600 has its lock open)"
export YGG_LOCKS_FILE="$T/locks" YGG_PROC_DIR="$T/proc"

hermetic_done
echo; [ "$fail" -eq 0 ] && echo "ygg-clean.test.sh: all ok" || echo "ygg-clean.test.sh: FAILURES"
exit "$fail"
