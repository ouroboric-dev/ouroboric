#!/usr/bin/env bash
# Tests for ygg-gpu.sh.   scripts/tests/ygg-gpu.test.sh
# ygg-gpu.sh is a thin wrapper of `ygg gpu check|setup` (B-522, B-524); what the check and the setup do, with their
# messages and exit codes, is tested in odin. Here a fake ygg-engine.sh (YGG_ENGINE_SH) logs its arguments and runs the
# command it is given, and a fake ygg logs its own and exits FAKE_RC. The whole test runs under env -i (hermetic.sh):
# no real GPU, engine or sudo is ever reached.
# shellcheck disable=SC2329 # check calls has by name
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=hermetic.sh
. "$HERE/hermetic.sh"
hermetic_enter "$@"
S="$HERE/.."
trap 'rm -rf -- "$T"' EXIT
fail=0
check() {
  local d="$1"; shift
  if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/out"; fi
}
run() {
  hermetic_path_ok "$PATH" || { echo "FAIL the test's PATH leaves its folder: $PATH"; exit 3; }
  "$@" >"$T/out" 2>&1; rc=$?
}
has() { grep -q -F -- "$1" "$T/out"; }

LOG="$T/calls"
export YGG_FOLDER="$T/work" YGG_HOME="$T/yhome" FAKE_LOG="$LOG" YGG_CMD="$T/bin/ygg-fake"
mkdir -p "$T/work"
cat >"$T/bin/ygg-fake" <<'FAKE'
#!/bin/sh
echo "ygg $*" >>"$FAKE_LOG"
echo "gpu: fake 1 MiB"
exit "${FAKE_RC:-0}"
FAKE
cat >"$T/engine.sh" <<'FAKE'
#!/bin/bash
echo "engine $*" >>"$FAKE_LOG"
[ "$1" = run ] || exit 64
shift; [ "$1" = --folder ] && shift 2; [ "$1" = -- ] && shift
exec "$@"
FAKE
chmod +x "$T/bin/ygg-fake" "$T/engine.sh"
export YGG_ENGINE_SH="$T/engine.sh"
: >"$LOG"

run "$S/ygg-gpu.sh" check
check "check runs ygg gpu check in the engine's environment, with the folder" bash -c "[ $rc = 0 ] && grep -q -x 'engine run --folder $T/work -- $T/bin/ygg-fake gpu check --folder $T/work' '$LOG' && grep -q -x 'ygg gpu check --folder $T/work' '$LOG'"
check "what ygg prints is printed" has "gpu: fake 1 MiB"
: >"$LOG"
run "$S/ygg-gpu.sh" setup --folder "$T/other"
check "setup runs ygg gpu setup, and --folder wins over YGG_FOLDER" bash -c "grep -q -x 'ygg gpu setup --folder $T/other' '$LOG'"
for code in 1 2 3; do
  FAKE_RC=$code run "$S/ygg-gpu.sh" check
  check "ygg's exit code $code is the script's" test "$rc" -eq "$code"
done
: >"$LOG"
run env -u YGG_FOLDER "$S/ygg-gpu.sh" check
check "with no work folder anywhere it stops with exit 2 and names ygg init, calling nothing" bash -c "[ $rc = 2 ] && grep -q 'ygg init' '$T/out' && [ ! -s '$LOG' ]"
run "$S/ygg-gpu.sh" check --machine x
check "--machine is gone: a usage error" bash -c "[ $rc = 2 ] && grep -q usage '$T/out'"
run "$S/ygg-gpu.sh" frobnicate
check "an unknown mode prints usage and exits 2" bash -c "[ $rc = 2 ] && grep -q usage '$T/out'"
check "no WSL, no Podman machine, no package manager in the script" bash -c "! grep -v '^[[:space:]]*#' '$S/ygg-gpu.sh' | grep -q -i -E 'wsl|machine|dnf|apt-get|pacman|yum|zypper'"
check "the script sets no CONTAINER_HOST itself" bash -c "! grep -q CONTAINER_HOST '$S/ygg-gpu.sh'"

hermetic_done
echo; [ "$fail" -eq 0 ] && echo "ygg-gpu.test.sh: all ok" || echo "ygg-gpu.test.sh: FAILURES"
exit "$fail"
