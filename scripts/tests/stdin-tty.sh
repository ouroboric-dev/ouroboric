# shellcheck shell=bash
# Sourced by the tests of the scripts that start or answer a run (change a-run-that-waits, T012). A ygg with a terminal
# on standard input leaves a process that waits for an answer; a script that nobody sits at must leave none. So each
# test runs its script with a terminal on standard input, and its fake ygg logs, for each call that starts or answers a run, whether it got one:
#   case "${1:-} ${2:-}" in "run --"* | "run approve" | "run reject" | "run resume" | "run retry") [ -z "${STDIN_LOG:-}" ] || { t=none; [ ! -t 0 ] || t=tty; echo "$2 $t" >>"$STDIN_LOG"; } ;; esac
# Needs T, the test's folder, and python3.
export STDIN_LOG="$T/stdin.log"
: >"$STDIN_LOG"
# with_tty CMD...: CMD with a terminal of its own on standard input; its exit code.
with_tty() {
  python3 -I -c 'import os, subprocess, sys
_, terminal = os.openpty()
rc = subprocess.call(sys.argv[1:], stdin=terminal)
sys.exit(rc if rc >= 0 else 128 - rc)' "$@"
}
# stdin_none CALL...: no logged call had a terminal, and each CALL (the word after `run`, --project for a start) was made.
stdin_none() {
  local call
  ! grep -q ' tty$' "$STDIN_LOG" || return 1
  for call in "$@"; do grep -q -x -F -- "$call none" "$STDIN_LOG" || return 1; done
}
