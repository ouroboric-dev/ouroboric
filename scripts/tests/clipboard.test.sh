#!/usr/bin/env bash
# Tests for lib/clipboard.sh: ygg_clip_name and ygg_clip.   scripts/tests/clipboard.test.sh
# Fake wl-copy and xclip keep what they are given. The whole test runs under env -i (hermetic.sh).
# shellcheck disable=SC2329 # check calls the helpers by name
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
  if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi
}
# shellcheck source-path=SCRIPTDIR source=../lib/clipboard.sh
. "$S/lib/clipboard.sh"
mkdir -p "$T/off" "$T/only"
# a host may have the real wl-copy or xclip in /usr/bin: the functions see only $T/only
for t in cat date sleep bash grep; do ln -sf "$(command -v "$t")" "$T/only/$t"; done
cat >"$T/off/wl-copy" <<FAKE
#!/bin/sh
echo wl-copy >"$T/who"; cat >"$T/clipped"
FAKE
cat >"$T/off/xclip" <<FAKE
#!/bin/sh
echo "xclip \$*" >"$T/who"; cat >"$T/clipped"
FAKE
chmod +x "$T/off/wl-copy" "$T/off/xclip"
# the functions see only $T/only
name() { PATH="$T/only" ygg_clip_name; }
clip() { PATH="$T/only" ygg_clip; }
have() { for t in "$@"; do ln -sf "$T/off/$t" "$T/only/$t"; done; }
none() { rm -f "$T/only/wl-copy" "$T/only/xclip" "$T/who" "$T/clipped"; unset WAYLAND_DISPLAY DISPLAY; }

none; have wl-copy xclip; export WAYLAND_DISPLAY=wayland-0 DISPLAY=:0
check "a Wayland session with wl-copy uses wl-copy" test "$(name)" = wl-copy
printf 'the report\n' | clip; rc=$?
check "ygg_clip copies what it reads, and succeeds" bash -c "[ $rc = 0 ] && [ \"\$(cat '$T/clipped')\" = 'the report' ] && [ \"\$(cat '$T/who')\" = wl-copy ]"

none; have wl-copy xclip; export DISPLAY=:0
check "an X session (no WAYLAND_DISPLAY) uses xclip" test "$(name)" = xclip
printf 'x11\n' | clip
check "xclip is asked for the clipboard selection" grep -q -F -- 'xclip -selection clipboard' "$T/who"

none; have xclip; export WAYLAND_DISPLAY=wayland-0 DISPLAY=:0
check "Wayland without wl-copy falls back to xclip when DISPLAY is set (XWayland)" test "$(name)" = xclip

none; have wl-copy xclip
check "no session at all (no WAYLAND_DISPLAY, no DISPLAY) has no clipboard" bash -c ". '$S/lib/clipboard.sh'; ! PATH='$T/only' ygg_clip_name"

none; export DISPLAY=:0
check "a session with no tool has no clipboard" bash -c ". '$S/lib/clipboard.sh'; ! PATH='$T/only' ygg_clip_name"
printf 'lost\n' | clip; rc=$?
check "ygg_clip with no tool is rc 1, and still drains its input" test "$rc" = 1

none; have wl-copy; export WAYLAND_DISPLAY=wayland-0
cat >"$T/off/wl-copy" <<FAKE
#!/bin/sh
cat >"$T/clipped"; ( sleep 3 ) &   # like the real one: a child outlives it and keeps its stdout
FAKE
start=$(date +%s)
printf 'held\n' | clip | cat >/dev/null
check "a wl-copy that stays in the background does not hold the pipe" test $(( $(date +%s) - start )) -lt 3
check "ygg_clip prints nothing of its own to stdout or stderr (the callers say what they did)" test -z "$(printf x | clip 2>&1)"
check "the library names no Windows tool" bash -c "! grep -v '^[[:space:]]*#' '$S/lib/clipboard.sh' | grep -q -i -E 'clip\.exe|powershell|wsl'"

hermetic_done
echo; [ "$fail" -eq 0 ] && echo "clipboard.test.sh: all ok" || echo "clipboard.test.sh: FAILURES"
exit "$fail"
